extends Node
## 调试工具（Autoload: Debug，v11）：
##   F3  性能面板：帧率 / 帧时间 / 1% 低帧 / Draw Call / 物体数 / 显存 / 内存 + 画质建议；连续 10 秒 < 40 帧提示降档
##   F4  调参面板：content/tuning.yaml 所有参数滑块，实时生效，"保存"写回
##   F6  灰盒模式：所有 3D 材质替换为中灰，只看比例 / 光影（再按恢复）
## 命令行（-- 之后）：
##   --shot-tour[=run_name]  按 content/debug/shots.yaml 逐机位截图到 <repo>/shots/<run>/，完成后退出
##   --perf[=seconds]        沿固定路线飞行 N 秒（默认 60），输出 <repo>/shots/perf.json 后退出
##   --greybox               启动即灰盒

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Palette := preload("res://scripts/core/palette.gd")

var _layer: CanvasLayer
var _perf: PanelContainer
var _perf_lbl: RichTextLabel
var _tune: PanelContainer
var _frames: PackedFloat32Array = PackedFloat32Array()
var _low_t := 0.0
var _warned := false
var greybox := false
var _grey_mat: StandardMaterial3D
var _saved_mats: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 100
	add_child(_layer)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--shot-tour"):
			var run := a.substr(12) if a.length() > 12 else Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
			_start_tour.call_deferred(run)
		elif a == "--perf" or a.begins_with("--perf="):   # 不吃 --perf-list / --perf-off= 等子参数
			var secs := float(a.substr(7)) if a.length() > 7 else 60.0
			_start_perf.call_deferred(secs)
		elif a == "--greybox":
			get_tree().create_timer(4.0).timeout.connect(func(): set_greybox(true))
	Juice.hook_buttons()


static func repo_dir() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()


# ================================================================ 输入 ====
func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_F3:
			_toggle_perf()
		KEY_F4:
			_toggle_tune()
		KEY_F6:
			set_greybox(not greybox)


# ================================================================ 性能面板 ====
func _toggle_perf() -> void:
	if _perf == null:
		_perf = PanelContainer.new()
		_perf.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("black", 0.86), 10, Palette.BORDER, 10))
		_perf.position = Vector2(16, 16)
		_perf.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_perf_lbl = RichTextLabel.new()
		_perf_lbl.bbcode_enabled = true
		_perf_lbl.fit_content = true
		_perf_lbl.custom_minimum_size = Vector2(300, 0)
		_perf_lbl.add_theme_font_size_override("normal_font_size", 13)
		_perf_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_perf.add_child(_perf_lbl)
		_layer.add_child(_perf)
		_perf.visible = false
	_perf.visible = not _perf.visible


func stats() -> Dictionary:
	var arr := Array(_frames)
	arr.sort()
	var avg := 0.0
	for x in arr:
		avg += x
	avg = avg / maxf(1.0, arr.size())
	var low1 := 0.0
	if not arr.is_empty():
		# 1% 低帧：最慢 1% 帧的平均帧率
		var nslow := maxi(1, arr.size() / 100)
		var s := 0.0
		for i in nslow:
			s += arr[arr.size() - 1 - i]
		low1 = 1000.0 / maxf(0.001, s / nslow)
	return {
		"fps": Engine.get_frames_per_second(),
		"avg_fps": 1000.0 / maxf(0.001, avg) if avg > 0 else 0.0,
		"low1_fps": low1,
		"frame_ms": avg,
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"mem_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"quality": Settings.quality,
		"renderer": RenderingServer.get_current_rendering_method(),
		"gpu": RenderingServer.get_video_adapter_name(),
	}


func _process(delta: float) -> void:
	_frames.append(delta * 1000.0 / maxf(0.01, Engine.time_scale) if Engine.time_scale < 0.99 else delta * 1000.0)
	if _frames.size() > 600:
		_frames = _frames.slice(_frames.size() - 600)
	# 自动降档提示
	var fps := Engine.get_frames_per_second()
	if fps > 0 and fps < 40 and State.ready_world:
		_low_t += delta
		if _low_t > 10.0 and not _warned and Settings.quality > 0:
			_warned = true
			State.toast.emit("帧率偏低（%d 帧），可以在设置里把画质调低一档（F3 查看详情）" % fps, "info")
	else:
		_low_t = 0.0
	if _perf and _perf.visible and Engine.get_process_frames() % 15 == 0:
		var s := stats()
		var col := "#6fe0a0" if s["avg_fps"] >= 58 else ("#ffd166" if s["avg_fps"] >= 40 else "#ff7a7a")
		var tip := ""
		if s["draw_calls"] > 3000:
			tip = "Draw Call 过多：开启 MultiMesh / 合批，或降低画质"
		elif s["avg_fps"] < 45 and Settings.quality >= 2:
			tip = "建议降到「中」画质（关闭 SDFGI）"
		elif s["avg_fps"] > 90 and Settings.quality < 2:
			tip = "余量充足，可以尝试更高画质"
		_perf_lbl.text = ("[b]性能 F3[/b]   [color=%s]%d fps[/color]  (%.1f ms)\n" % [col, int(s["avg_fps"]), s["frame_ms"]]
			+ "1%% 低帧 %d fps\nDraw Call %d   物体 %d   三角面 %dk\n" % [int(s["low1_fps"]), s["draw_calls"], s["objects"], int(s["primitives"] / 1000)]
			+ "显存 %.0f MB   内存 %.0f MB   节点 %d\n" % [s["vram_mb"], s["mem_mb"], s["nodes"]]
			+ "[color=#8fa3b8]%s · %s · 画质 %s%s[/color]" % [s["gpu"], s["renderer"], Settings.QUALITY_NAMES[clampi(Settings.quality, 0, 2)],
				("\n[color=#ffd166]" + tip + "[/color]") if tip != "" else ""])


# ================================================================ 调参面板 ====
func _toggle_tune() -> void:
	if _tune and is_instance_valid(_tune):
		_tune.queue_free()
		_tune = null
		return
	_tune = PanelContainer.new()
	_tune.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("black", 0.92), 12, Palette.BORDER_HI, 12))
	_tune.anchor_left = 1.0
	_tune.anchor_right = 1.0
	_tune.offset_left = -380
	_tune.offset_right = -16
	_tune.offset_top = 16
	_tune.offset_bottom = 700
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var head := HBoxContainer.new()
	var t := Label.new()
	t.text = "调参 F4（实时生效）"
	t.add_theme_font_override("font", UITheme.font(700))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var save := Button.new()
	save.text = "保存"
	save.pressed.connect(func():
		State.toast.emit("已写回 content/tuning.yaml" if Tuning.save() else "保存失败", "ok"))
	head.add_child(save)
	var reload := Button.new()
	reload.text = "重载"
	reload.pressed.connect(func():
		Tuning.reload()
		_toggle_tune()
		_toggle_tune())
	head.add_child(reload)
	v.add_child(head)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sec in Tuning.data:
		var sl := Label.new()
		sl.text = str(sec)
		sl.add_theme_color_override("font_color", Palette.ACCENT)
		list.add_child(sl)
		for key in Tuning.data[sec]:
			var val = Tuning.data[sec][key]
			if val is bool:
				continue
			list.add_child(_slider_row(str(sec), str(key), float(val)))
	sc.add_child(list)
	v.add_child(sc)
	_tune.add_child(v)
	_layer.add_child(_tune)


func _slider_row(sec: String, key: String, val: float) -> Control:
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = key
	l.custom_minimum_size = Vector2(120, 0)
	l.add_theme_font_size_override("font_size", 12)
	h.add_child(l)
	var s := HSlider.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mag := maxf(absf(val), 0.1)
	s.min_value = -mag * 3.0 if val < 0 else 0.0
	s.max_value = mag * 3.0 if val > 0 else (0.0 if val < 0 else 1.0)
	s.step = mag / 200.0
	s.value = val
	var num := Label.new()
	num.custom_minimum_size = Vector2(52, 0)
	num.text = str(snappedf(val, 0.001))
	num.add_theme_font_size_override("font_size", 12)
	s.value_changed.connect(func(x):
		num.text = str(snappedf(x, 0.001))
		Tuning.set_value(sec, key, x))
	h.add_child(s)
	h.add_child(num)
	return h


# ================================================================ 灰盒 ====
func set_greybox(on: bool) -> void:
	greybox = on
	if _grey_mat == null:
		_grey_mat = StandardMaterial3D.new()
		_grey_mat.albedo_color = ArtStyle.sw("gray")
		_grey_mat.roughness = 0.9
	var root := get_tree().current_scene
	if root == null:
		return
	if on:
		for n in root.find_children("*", "GeometryInstance3D", true, false):
			var g := n as GeometryInstance3D
			if g is Label3D or g is Sprite3D or g is GPUParticles3D or g is CPUParticles3D:
				continue
			_saved_mats[g.get_instance_id()] = g.material_override
			g.material_override = _grey_mat
		State.toast.emit("灰盒模式：只看比例 / 光影（F6 恢复）", "info")
	else:
		for id in _saved_mats:
			var o = instance_from_id(id)
			if o is GeometryInstance3D:
				(o as GeometryInstance3D).material_override = _saved_mats[id]
		_saved_mats.clear()


# ================================================================ 截图巡检 ====
func _parse_shots() -> Array:
	var p := repo_dir() + "/content/debug/shots.yaml"
	var out: Array = []
	if not FileAccess.file_exists(p):
		return out
	for raw in FileAccess.get_file_as_string(p).split("\n"):
		var s := raw.strip_edges()
		if not s.begins_with("- {"):
			continue
		var body := s.substr(3, s.rfind("}") - 3)
		var d := {}
		for part in _split_top(body):
			var c: int = part.find(":")
			if c < 0:
				continue
			var k: String = part.substr(0, c).strip_edges()
			var v: String = part.substr(c + 1).strip_edges()
			if v.begins_with("["):
				var arr := []
				for x in v.substr(1, v.length() - 2).split(","):
					arr.append(float(x))
				d[k] = arr
			elif v.is_valid_float():
				d[k] = float(v)
			elif v in ["true", "false"]:
				d[k] = v == "true"
			else:
				d[k] = v
		out.append(d)
	return out


static func _split_top(s: String) -> Array:
	var parts := []
	var depth := 0
	var cur := ""
	for ch in s:
		if ch == "[":
			depth += 1
		elif ch == "]":
			depth -= 1
		if ch == "," and depth == 0:
			parts.append(cur)
			cur = ""
		else:
			cur += ch
	if cur.strip_edges() != "":
		parts.append(cur)
	return parts


func _wait_world(timeout := 40.0) -> bool:
	var t := 0.0
	while not State.ready_world and t < timeout:
		await get_tree().create_timer(0.5).timeout
		t += 0.5
	return State.ready_world


func _start_tour(run: String) -> void:
	var ok := await _wait_world()
	var out_dir := repo_dir() + "/shots/" + run
	DirAccess.make_dir_recursive_absolute(out_dir)
	if not ok:
		push_error("shot-tour：未连上服务器")
		get_tree().quit(2)
		return
	await get_tree().create_timer(3.0).timeout
	var main := get_tree().current_scene
	await _ensure_player(main)   # v82：截图巡检自动建角进城（否则停在创建界面，人物机位拍不到主角）
	var cam := Camera3D.new()
	cam.far = 1500.0
	main.add_child(cam)
	cam.current = true
	# 隐藏所有 CanvasLayer（除非机位要求显示 HUD）
	var layers := main.find_children("*", "CanvasLayer", true, false)
	var shots := _parse_shots()
	var log := []
	for sh in shots:
		var show_hud := bool(sh.get("hud", false))
		for l in layers:
			(l as CanvasLayer).visible = show_hud
		_layer.visible = false
		if sh.has("weather"):
			TownClient.send({"type": "god", "action": "set_weather", "kind": str(sh["weather"]), "hours": 2})
		if sh.has("hour"):
			State.set_meta("debug_hour", float(sh["hour"]))
		var p: Array = sh.get("pos", [0, 30, 30])
		var lk: Array = sh.get("look", [0, 0, 0])
		cam.fov = float(sh.get("fov", 60))
		cam.global_position = Vector3(p[0], p[1], p[2])
		cam.look_at(Vector3(lk[0], lk[1], lk[2]), Vector3.UP)
		if bool(sh.get("character", false)):   # v82：人物近景机位——把主角瞬移到注视点并面向相机
			_park_player_at(cam, Vector3(lk[0], lk[1], lk[2]))
		if main.get("env") and main.env.get("target") != null:
			main.env.target = cam
		# 等 GI / TAA / 天气过渡收敛
		await get_tree().create_timer(2.5).timeout
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path := "%s/%s.png" % [out_dir, str(sh.get("id", "shot"))]
		img.save_png(path)
		log.append({"id": sh.get("id"), "path": path, "stats": stats()})
		print("[shot] ", path)
	State.remove_meta("debug_hour")
	var fa := FileAccess.open(out_dir + "/shots.json", FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(log, "  "))
		fa.close()
	get_tree().quit(0)


func _ensure_player(main: Node) -> void:
	"""v82：与 smoke._do_life 同路——绕过角色创建界面直接 player_create + enter。"""
	var life = main.get("life")
	if life == null or life.player != null:
		return
	if life.creator:
		life.creator.queue_free()
		life.creator = null
	var done := {"v": false}
	TownClient.request("player_create", {"name": "巡检员", "gender": "男", "age": 26, "appearance": {}, "background": "graduate"}, func(m):
		if m.get("ok", false):
			State.player_id = str(m.get("id", "player"))
		done["v"] = true)
	var t := 0.0
	while not done["v"] and t < 10.0:
		await get_tree().create_timer(0.2, true, false, true).timeout
		t += 0.2
	await get_tree().create_timer(1.0, true, false, true).timeout
	life.enter()
	await get_tree().create_timer(2.0, true, false, true).timeout


func _park_player_at(cam: Camera3D, at: Vector3) -> void:
	"""v82：截图巡检人物近景——主角瞬移到注视点、停止移动并面向相机。
	朝向约定与 character.gd 一致（面朝 +Z，atan2(dir.x, dir.z)）；_heading 每帧会覆盖 rotation，需同步设。"""
	var main := get_tree().current_scene
	var life = main.get("life")
	var pl: Node = life.player if life != null else null
	if pl == null or not pl is Node3D:
		return
	(pl as Node3D).global_position = Vector3(at.x, (pl as Node3D).global_position.y, at.z)
	if "velocity" in pl:
		pl.velocity = Vector3.ZERO
	var to_cam: Vector3 = cam.global_position - (pl as Node3D).global_position
	var ang := atan2(to_cam.x, to_cam.z)
	pl.set("_heading", ang)
	(pl as Node3D).rotation.y = ang


# ================================================================ 性能巡航 ====
func _start_perf(seconds: float) -> void:
	var ok := await _wait_world()
	if not ok:
		get_tree().quit(2)
		return
	await get_tree().create_timer(3.0).timeout
	var main := get_tree().current_scene
	# 性能对分（v83，调试用）：--perf-list 打印主场景顶层节点；--perf-off=A,B,* 把这些顶层节点停更并隐藏后再测
	for a in OS.get_cmdline_user_args():
		if a == "--perf-novsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)   # 量真实帧时间（vsync 会把帧时间量化成 16.7 ms 的倍数）
		elif a == "--perf-list":
			print("[PERF-LIST] " + ",".join(main.get_children().map(func(n): return str(n.name))))
		elif a.begins_with("--perf-off="):
			var names := a.substr(11).split(",", false)
			var off := []
			for n in main.get_children():
				if n == self or not (str(n.name) in names or "*" in names):
					continue
				if n is Camera3D or str(n.name) in ["Env", "DebugTools", "TownClient"]:
					continue
				n.process_mode = Node.PROCESS_MODE_DISABLED
				if n is Node3D:
					(n as Node3D).visible = false
				elif n is CanvasLayer:
					(n as CanvasLayer).visible = false
				off.append(str(n.name))
			print("[PERF-OFF] %d 个：%s" % [off.size(), ",".join(off)])
	var cam := Camera3D.new()
	cam.far = 1500.0
	main.add_child(cam)
	cam.current = true
	# 固定路线：样板街低空环绕（人眼高度 ~ 25 米之间）
	var route := [Vector3(-40, 25, 20), Vector3(0, 6, -80), Vector3(60, 3, -90), Vector3(20, 2, -88), Vector3(-40, 12, -40), Vector3(-80, 30, 10)]
	_frames = PackedFloat32Array()
	var t := 0.0
	var samples := []
	while t < seconds:
		var u := t / seconds * (route.size() - 1)
		var i := mini(int(u), route.size() - 2)
		var f := u - i
		var pos: Vector3 = route[i].lerp(route[i + 1], f * f * (3.0 - 2.0 * f))
		cam.global_position = pos
		cam.look_at(Vector3(-10, 2, -70), Vector3.UP)
		await get_tree().process_frame
		t += get_process_delta_time()
		if Engine.get_process_frames() % 30 == 0:
			samples.append(stats())
	var s := stats()
	s["seconds"] = seconds
	s["pass"] = s["avg_fps"] >= 60.0 and s["low1_fps"] >= 45.0
	s["samples"] = samples.size()
	var peak_dc := 0.0
	for x in samples:
		peak_dc = maxf(peak_dc, float(x["draw_calls"]))
	s["peak_draw_calls"] = peak_dc
	DirAccess.make_dir_recursive_absolute(repo_dir() + "/shots")
	var fa := FileAccess.open(repo_dir() + "/shots/perf.json", FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(s, "  "))
		fa.close()
	print("[perf] ", JSON.stringify(s))
	get_tree().quit(0)


