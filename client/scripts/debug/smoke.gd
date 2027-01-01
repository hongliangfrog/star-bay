extends Node
## 冒烟测试（v23，阶段 0 · 稳定）：命令行 `-- --smoke`，自动走一遍各个模式，记录错误与帧率，写报告后退出。
##   1 生活模式（没有主人公时自动创建）→ 走动 10 秒
##   2 滑板 5 秒
##   3 冒险飞车（rush 类挑战，如可用）15 秒：油门 + 转向 + 手刹漂移
##   4 星湾保卫战 40 秒：自动开第一潮，上突击赛车绕圈撞怪；记录同屏怪兽数与帧率
##   5 山海界（夜间才开，白天记为 skip）
##   6 F9 观察台 / F1 按键速查 / 暂停菜单存档页 各打开一次
## 报告：<repo>/shots/smoke.json（每步：ok / 错误信息 / 平均帧率 / 1% 低帧 / 最大怪兽数）
## 引擎级错误（SCRIPT ERROR）由外部脚本 tools/smoke.sh 从 stdout 里收集。

const STEPS := ["life", "skate", "rush", "invasion", "realm", "ui"]

var main: Node
var report: Array = []
var _frames: PackedFloat32Array = PackedFloat32Array()
var _max_mon := 0
var _keys: Dictionary = {}


func start(m: Node) -> void:
	main = m
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


## 分区计时报告（需要 tools/instrument.py on）
func _zones() -> void:
	var P = load("res://scripts/core/perf.gd")
	P.enabled = true
	P.reset()
	await _wait(4.0)
	for r in P.report().slice(0, 25):
		print("[ZONE] %-40s avg %.2f ms  peak %.2f ms  calls/frame %.1f" % [r[0], r[1], r[2], r[3]])
	var sum := 0.0
	for r in P.report():
		sum += float(r[1])
	print("[ZONE] total instrumented %.1f ms/frame | process %.1f ms | physics %.1f ms" % [sum,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	P.enabled = false
	# 节点类型统计 + 引擎子系统耗时
	var cnt: Dictionary = {}
	for n in get_tree().root.find_children("*", "", true, false):
		var c := n.get_class()
		cnt[c] = int(cnt.get(c, 0)) + 1
	var rows := []
	for k in cnt:
		rows.append([cnt[k], k])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	print("[TYPES] " + ", ".join(rows.slice(0, 18).map(func(r): return "%s=%d" % [r[1], r[0]])))
	print("[MS] physics_3d_active=%d collision_pairs=%d islands=%d | objects=%d | audio_latency=%.1f | msg_buf=%d" % [
		Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS),
		Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.AUDIO_OUTPUT_LATENCY) * 1000.0, Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
	# 帧时间拆解：只跑空帧（冻结全部脚本） vs 隐藏全部 3D vs 隐藏全部 UI
	var base := await _median(0.6)
	var ui_hidden: Array = []
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if (n as CanvasLayer).visible:
			(n as CanvasLayer).visible = false
			ui_hidden.append(n)
	var ms_ui := await _median(0.6)
	for n in ui_hidden:
		if is_instance_valid(n):
			(n as CanvasLayer).visible = true
	print("[MS] base %.1f | hide_all_UI saves %.1f" % [base, base - ms_ui])
	var l3 := get_tree().root.find_children("*", "Label3D", true, false)
	for n in l3:
		if is_instance_valid(n):
			(n as Label3D).visible = false
	var ms_l3 := await _median(0.6)
	for n in l3:
		if is_instance_valid(n):
			(n as Label3D).visible = true
	print("[MS] hide_Label3D(%d) saves %.1f" % [l3.size(), base - ms_l3])
	var parts := get_tree().root.find_children("*", "CPUParticles3D", true, false)
	for n in parts:
		if is_instance_valid(n):
			(n as CPUParticles3D).visible = false
	var ms_p := await _median(0.6)
	for n in parts:
		if is_instance_valid(n):
			(n as CPUParticles3D).visible = true
	print("[MS] hide_CPUParticles(%d) saves %.1f" % [parts.size(), base - ms_p])
	await _profile_freeze(base)


## 逐个冻结主场景下的顶层系统节点（process_mode = DISABLED），看帧时间省多少——找出脚本 _process 的大头。
## 只在 --smoke-profile 时跑；冻结后立即恢复。
func _render_split(sec: float) -> Dictionary:
	# 引擎自己的计时：渲染线程 CPU（提交 draw call）、GPU；帧时间取中位数和 p95（尖峰单列，不让它污染均值）
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var cpu := 0.0
	var gpu := 0.0
	var frames: Array = []
	var t_end := Time.get_ticks_msec() + int(sec * 1000)
	var last := Time.get_ticks_usec()
	while Time.get_ticks_msec() < t_end:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	frames.sort()
	var n := maxi(frames.size(), 1)
	var mean := 0.0
	for f in frames:
		mean += f
	return {"frame": frames[n / 2] if frames.size() > 0 else 0.0, "p95": frames[mini(n - 1, int(n * 0.95))] if frames.size() > 0 else 0.0,
		"mean": mean / n, "render_cpu": cpu / n, "gpu": gpu / n}


func _ab(apply: Callable, undo: Callable, sec := 0.8) -> Array:
	# 交替测量 A B A：省下的 = 两次 A 的均值 − B；返回 [中位帧省多少, p95 省多少]
	var a: Dictionary = await _render_split(sec)
	apply.call()
	var b: Dictionary = await _render_split(sec)
	undo.call()
	var c: Dictionary = await _render_split(sec)
	return [(a["frame"] + c["frame"]) / 2.0 - b["frame"], (a["p95"] + c["p95"]) / 2.0 - b["p95"]]


func _set_proc(ns: Array, on: bool) -> void:
	for n in ns:
		if is_instance_valid(n):
			n.set_process(on)


func _set_prop(ns: Array, prop: String, v) -> void:
	for n in ns:
		if is_instance_valid(n):
			n.set(prop, v)


func _profile_freeze(_base: float) -> void:
	# 关垂直同步再量：开着时帧时间被量化成 16.7 ms 的整数倍，A/B 对比全是台阶噪声
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _wait(1.0)
	print("[ENGINE] physics_ticks=%d max_steps=%d" % [Engine.physics_ticks_per_second, Engine.max_physics_steps_per_frame])
	var sp: Dictionary = await _render_split(4.0)
	print("[MON2] process=%.1f physics=%.1f navigation=%.1f ms | nav_agents=%d nav_maps=%d | physics_active=%d pairs=%d" % [
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0, Performance.get_monitor(Performance.NAVIGATION_AGENT_COUNT),
		Performance.get_monitor(Performance.NAVIGATION_ACTIVE_MAPS), Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)])
	print("[SPLIT] 中位帧 %.1f ms | p95 %.1f | 均值 %.1f | 渲染 CPU %.1f | GPU %.1f" % [sp["frame"], sp["p95"], sp["mean"], sp["render_cpu"], sp["gpu"]])
	print("[MON] draw_calls=%d objects=%d prims=%dk nodes=%d" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	# 直接计时：先停掉节点自己的 _process，再由这里连续调用它 N 次，用微秒时钟量每次的 CPU 开销（确定、无噪声）。
	# 每帧调用一次、跨 60 帧（保留节点的帧间节流逻辑），记均值与最大值。
	var targets: Array = []
	for n in get_tree().root.find_children("*", "", true, false):
		if n != self and n.get_script() != null and n.is_processing() and n.has_method("_process"):
			targets.append(n)
	# 定向 A/B：动画求值、各 UI 层、阴影、点光源、物理
	var anims := get_tree().root.find_children("*", "AnimationPlayer", true, false).filter(func(a): return is_instance_valid(a) and (a as AnimationPlayer).is_playing())
	var r_an: Array = await _ab(_set_prop.bind(anims, "active", false), _set_prop.bind(anims, "active", true), 1.2)
	print("[AB] 暂停 %d 个在播的 AnimationPlayer：中位省 %.1f ms，p95 省 %.1f" % [anims.size(), r_an[0], r_an[1]])
	var trees := get_tree().root.find_children("*", "AnimationTree", true, false)
	if trees.size() > 0:
		var r_t: Array = await _ab(_set_prop.bind(trees, "active", false), _set_prop.bind(trees, "active", true), 1.2)
		print("[AB] 停 %d 个 AnimationTree：中位省 %.1f ms" % [trees.size(), r_t[0]])
	for cl in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var c := cl as CanvasLayer
		if not c.visible:
			continue
		var cnt := c.find_children("*", "Control", true, false).size()
		if cnt < 15:
			continue
		var r_ui: Array = await _ab(_set_prop.bind([c], "visible", false), _set_prop.bind([c], "visible", true), 0.8)
		var owner_s: String = str(c.get_parent().get_script().resource_path).get_file() if c.get_parent() and c.get_parent().get_script() else "-"
		print("[AB-UI] %-35s 父=%-22s 控件 %-4d 中位省 %.1f ms" % [str(c.get_path()).trim_prefix("/root/"), owner_s, cnt, r_ui[0]])
		if r_ui[0] < 3.0:
			continue
		for ch in c.get_children():
			if not (ch is CanvasItem) or not (ch as CanvasItem).visible:
				continue
			var r_c: Array = await _ab(_set_prop.bind([ch], "visible", false), _set_prop.bind([ch], "visible", true), 0.6)
			if r_c[0] >= 1.5:
				var sc: String = str(ch.get_script().resource_path).get_file() if ch.get_script() else ch.get_class()
				print("[AB-UI]    └ %-30s %-24s 控件 %-4d 中位省 %.1f ms" % [ch.name, sc, ch.find_children("*", "Control", true, false).size(), r_c[0]])
	var dl := get_tree().root.find_children("*", "DirectionalLight3D", true, false).filter(func(l): return (l as Light3D).shadow_enabled)
	var r_sh: Array = await _ab(_set_prop.bind(dl, "shadow_enabled", false), _set_prop.bind(dl, "shadow_enabled", true), 1.2)
	print("[AB] 关太阳阴影：中位省 %.1f ms" % r_sh[0])
	var om := get_tree().root.find_children("*", "OmniLight3D", true, false).filter(func(l): return (l as Light3D).visible)
	var r_om: Array = await _ab(_set_prop.bind(om, "visible", false), _set_prop.bind(om, "visible", true), 1.2)
	print("[AB] 关 %d 个点光源：中位省 %.1f ms" % [om.size(), r_om[0]])
	var bodies := get_tree().root.find_children("*", "CollisionObject3D", true, false).filter(func(b): return not (b is StaticBody3D))
	var r_ph: Array = await _ab(_set_prop.bind(bodies, "process_mode", Node.PROCESS_MODE_DISABLED), _set_prop.bind(bodies, "process_mode", Node.PROCESS_MODE_INHERIT), 1.2)
	print("[AB] 停 %d 个非静态碰撞体：中位省 %.1f ms" % [bodies.size(), r_ph[0]])
	for n in targets:
		n.set_process(false)
	var cost: Dictionary = {}
	var peak: Dictionary = {}
	var count: Dictionary = {}
	for _f in 60:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		for n in targets:
			if not is_instance_valid(n):
				continue
			var k := str(n.get_script().resource_path).get_file()
			var t0 := Time.get_ticks_usec()
			n._process(dt)
			var us := Time.get_ticks_usec() - t0
			cost[k] = float(cost.get(k, 0.0)) + us
			peak[k] = maxf(float(peak.get(k, 0.0)), us)
			count[k] = int(count.get(k, 0)) + 1
	for n in targets:
		if is_instance_valid(n):
			n.set_process(true)
	# _physics_process 同样直接计时（每物理帧一次）
	var ptargets: Array = []
	for n in get_tree().root.find_children("*", "", true, false):
		if n != self and n.get_script() != null and n.is_physics_processing() and n.has_method("_physics_process"):
			ptargets.append(n)
	for n in ptargets:
		n.set_physics_process(false)
	var pcost: Dictionary = {}
	for _f in 60:
		await get_tree().physics_frame
		var pdt := get_physics_process_delta_time()
		for n in ptargets:
			if not is_instance_valid(n):
				continue
			var k := str(n.get_script().resource_path).get_file()
			var t0 := Time.get_ticks_usec()
			n._physics_process(pdt)
			pcost[k] = float(pcost.get(k, 0.0)) + (Time.get_ticks_usec() - t0)
	for n in ptargets:
		if is_instance_valid(n):
			n.set_physics_process(true)
	var ptot := 0.0
	var prow := []
	for k in pcost:
		ptot += pcost[k] / 60.0 / 1000.0
		prow.append([pcost[k] / 60.0 / 1000.0, k])
	prow.sort_custom(func(a, b): return a[0] > b[0])
	print("[PHYS] %d 个节点的 _physics_process 合计 %.2f ms/物理帧" % [ptargets.size(), ptot])
	for r in prow.slice(0, 8):
		print("[PHYS] %-34s %.2f ms" % [r[1], r[0]])
	var rows := []
	var total := 0.0
	for k in cost:
		var per_frame: float = cost[k] / 60.0 / 1000.0
		total += per_frame
		rows.append([per_frame, peak[k] / 1000.0, k, int(count[k]) / 60])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	print("[CPU] %d 个节点的 _process 合计 %.1f ms/帧" % [targets.size(), total])
	for r in rows.slice(0, 30):
		print("[CPU] %-34s ×%-4d 每帧 %.2f ms  最大一次 %.1f ms" % [r[2], r[3], r[0], r[1]])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	for r in rows.slice(0, 12):
		print("[CPU-PEAK] %-34s 最大一次 %.1f ms  每帧 %.2f ms" % [r[2], r[1], r[0]])


func _process(delta: float) -> void:
	load("res://scripts/core/perf.gd").frame()
	_frames.append(delta / maxf(Engine.time_scale, 0.05))
	_max_mon = maxi(_max_mon, get_tree().get_node_count_in_group("monsters"))


# ------------------------------------------------------------ 工具 ----
func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _press(k: Key, on: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = on
	Input.parse_input_event(ev)
	_keys[k] = on


func _tap(k: Key) -> void:
	_press(k, true)
	await get_tree().process_frame
	_press(k, false)


func _release_all() -> void:
	for k in _keys.keys():
		if _keys[k]:
			_press(k, false)


func _stats() -> Dictionary:
	var arr := Array(_frames)
	_frames = PackedFloat32Array()
	if arr.size() < 5:
		return {"avg_fps": 0, "low1_fps": 0}
	var avg := 0.0
	for x in arr:
		avg += x
	avg /= arr.size()
	arr.sort()
	var k := maxi(1, arr.size() / 100)
	var worst := 0.0
	for i in k:
		worst += arr[arr.size() - 1 - i]
	worst /= k
	return {"avg_fps": snappedf(1.0 / maxf(avg, 1e-4), 0.1), "low1_fps": snappedf(1.0 / maxf(worst, 1e-4), 0.1), "frames": arr.size()}


func _step(name: String, ok: bool, note := "") -> void:
	var r := {"step": name, "ok": ok, "note": note, "max_monsters": _max_mon,
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"prims_k": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"lights": get_tree().root.find_children("*", "Light3D", true, false).size(),
		"process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.1),
		"physics_ms": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.1)}
	r.merge(_stats())
	report.append(r)
	print("[SMOKE] %s %s %s fps=%s low1=%s mon=%d dc=%d obj=%d prims=%dk nodes=%d lights=%d proc=%sms phys=%sms" % [name, "OK" if ok else "FAIL", note,
		str(r.get("avg_fps")), str(r.get("low1_fps")), _max_mon, int(r["draw_calls"]), int(r["objects"]), int(r["prims_k"]), int(r["nodes"]),
		int(r["lights"]), str(r["process_ms"]), str(r["physics_ms"])])
	_max_mon = 0


func _life():
	return main.get("life")


# ------------------------------------------------------------ 流程 ----
func _run() -> void:
	# 等世界就绪
	var t0 := Time.get_ticks_msec()
	while not State.ready_world and Time.get_ticks_msec() - t0 < 30000:
		await _wait(0.5)
	if not State.ready_world:
		_step("connect", false, "30 秒内没有连上服务器")
		_finish()
		return
	_step("connect", true)
	await _do_life()
	if "--smoke-profile" in OS.get_cmdline_user_args():
		await _zones()
	# 1.2：冒险线停放时这 4 步属冒险套（tools/smoke.sh adventure），默认套记为 skipped，不算通过也不算失败
	if Tuning.feature("adventure"):
		await _do_skate()
		await _do_rush()
		await _do_invasion()
		await _do_realm()
	else:
		for sn in ["skate", "rush", "invasion", "realm"]:
			print("[SMOKE] %s SKIP（冒险线停放，见 tools/smoke.sh adventure）" % sn)
			report.append({"step": sn, "ok": true, "skipped": true, "note": "features.adventure=false"})
	await _do_ui()
	await _do_social()
	_finish()


func _do_life() -> void:
	var life = _life()
	if life.player == null:
		# 没有主人公：直接调用创建接口（绕过角色创建界面）
		if life.creator:
			life.creator.queue_free()
			life.creator = null
		var done := {"v": false}
		TownClient.request("player_create", {"name": "冒烟测试", "gender": "男", "age": 26, "appearance": {}, "background": "graduate"}, func(m):
			if m.get("ok", false):
				State.player_id = str(m.get("id", "player"))
			done["v"] = true)
		var t := 0.0
		while not done["v"] and t < 10.0:
			await _wait(0.2)
			t += 0.2
		await _wait(1.0)
		life.enter()
		await _wait(2.0)
	if life.player == null:
		_step("life", false, "没有进入生活模式")
		return
	_frames = PackedFloat32Array()
	_press(KEY_W, true)
	await _wait(4.0)
	_press(KEY_SHIFT, true)
	_press(KEY_A, true)
	await _wait(3.0)
	_release_all()
	await _tap(KEY_SPACE)
	await _wait(3.0)
	var p: Node3D = life.player
	_step("life", p != null and p.global_position.y > -20.0, "y=%.1f" % (p.global_position.y if p else 0.0))


## 逐个关闭 main 的子节点 / Autoload 的处理，测量平均帧时间的下降 → 各子系统的 CPU 成本
func _profile() -> void:
	var cands: Array = []
	for c in main.get_children():
		if c != self:
			cands.append(c)
	for a in ["State", "TownClient", "Juice", "Music", "Debug", "CrashLog", "Tuning"]:
		var n := get_tree().root.get_node_or_null(a)
		if n:
			cands.append(n)
	var base := await _median(0.8)
	# 大块开关：隐藏整个 3D 世界 / 隐藏小镇 / 隐藏 UI / 冻结全部脚本，定位是渲染还是脚本
	var town: Node3D = main.get("town")
	for it in [["town_hidden", town], ["chars_hidden", main.get("chars_root")], ["cityprops_hidden", main.get("city_props")],
			["rooftops_hidden", main.get("rooftops")], ["scenery", main.find_child("Scenery", true, false)]]:
		var nd = it[1]
		if nd == null or not (nd is Node3D):
			continue
		(nd as Node3D).visible = false
		var ms := await _median(0.6)
		(nd as Node3D).visible = true
		print("[BIG] %-18s saves %.1f ms" % [it[0], base - ms])
	# 世界全部隐藏（只剩天空）
	var hidden: Array = []
	for c in main.get_children():
		if c is Node3D and (c as Node3D).visible:
			(c as Node3D).visible = false
			hidden.append(c)
	var ms_all := await _median(0.6)
	for c in hidden:
		(c as Node3D).visible = true
	print("[BIG] all_3d_hidden      saves %.1f ms (剩余 = 脚本 + UI + 天空)" % (base - ms_all))
	# 冻结除本节点外的全部 process
	get_tree().root.process_mode = Node.PROCESS_MODE_DISABLED
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms_fz := await _median(0.6)
	get_tree().root.process_mode = Node.PROCESS_MODE_INHERIT
	print("[BIG] all_scripts_frozen saves %.1f ms" % (base - ms_fz))
	print("[BIG] baseline %.1f ms" % base)
	# 小镇内部：按子节点
	if town:
		var rows := []
		for c in town.get_children():
			if c is Node3D and (c as Node3D).visible:
				(c as Node3D).visible = false
				var ms2 := await _measure(0.5)
				(c as Node3D).visible = true
				rows.append([base - ms2, str(c.name), c.get_child_count()])
		rows.sort_custom(func(a, b): return a[0] > b[0])
		for r in rows.slice(0, 10):
			print("[TOWN] %-24s children=%-4d saves %.1f ms" % [r[1], r[2], r[0]])
	return
	# 渲染 vs 脚本：分项计时
	print("[PROFILE] process=%.1fms physics=%.1fms nav=%.1fms | draw=%d obj=%d prims=%dk | lights=%d shadows_omni=%d" % [
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000),
		get_tree().root.find_children("*", "Light3D", true, false).size(),
		get_tree().root.find_children("*", "Light3D", true, false).filter(func(l): return l.shadow_enabled and l.visible).size()])
	# 环境特效逐项关闭测帧时间（只影响本次测量，结束恢复）
	var env: Environment = null
	var we := get_tree().root.find_children("*", "WorldEnvironment", true, false)
	if not we.is_empty():
		env = (we[0] as WorldEnvironment).environment
	if env:
		for prop in ["sdfgi_enabled", "ssao_enabled", "ssil_enabled", "ssr_enabled", "glow_enabled", "volumetric_fog_enabled", "fog_enabled"]:
			var old = env.get(prop)
			if not old:
				continue
			env.set(prop, false)
			var ms := await _measure(1.2)
			env.set(prop, old)
			print("[PROFILE] env.%-24s saves %.1f ms/frame" % [prop, base - ms])
	var vp := get_viewport()
	for it in [["msaa_3d", Viewport.MSAA_DISABLED], ["use_taa", false], ["screen_space_aa", Viewport.SCREEN_SPACE_AA_DISABLED]]:
		var old2 = vp.get(it[0])
		if old2 == it[1]:
			continue
		vp.set(it[0], it[1])
		var ms2 := await _measure(1.2)
		vp.set(it[0], old2)
		print("[PROFILE] vp.%-25s saves %.1f ms/frame" % [it[0], base - ms2])
	var sun := get_tree().root.find_children("*", "DirectionalLight3D", true, false)
	for s in sun:
		if (s as Light3D).shadow_enabled:
			s.shadow_enabled = false
			var ms3 := await _measure(1.2)
			s.shadow_enabled = true
			print("[PROFILE] sun_shadow %-20s saves %.1f ms/frame" % [s.name, base - ms3])
	# 所有点光阴影
	var om := get_tree().root.find_children("*", "OmniLight3D", true, false).filter(func(l): return l.shadow_enabled)
	for l in om:
		l.shadow_enabled = false
	var ms4 := await _measure(1.2)
	for l in om:
		l.shadow_enabled = true
	print("[PROFILE] omni_shadows(%d)             saves %.1f ms/frame" % [om.size(), base - ms4])
	var rows := []
	for c in cands:
		if not is_instance_valid(c):
			continue
		var nm := str(c.name)
		var pm: int = c.process_mode
		c.process_mode = Node.PROCESS_MODE_DISABLED
		var ms := await _measure(1.0)
		if is_instance_valid(c):
			c.process_mode = pm
		rows.append([base - ms, nm])
		await _wait(0.2)
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for r in rows.slice(0, 12):
		print("[PROFILE] %-24s saves %.1f ms/frame" % [r[1], r[0]])
	print("[PROFILE] baseline %.1f ms/frame" % base)


## 逐个节点计时：对所有有 _process 的节点，临时关掉它的 process（只关它自己，不影响子节点），测平均帧时间差
## 为降低噪声：每项测 3 次取中位数
func _script_hotspots() -> void:
	var nodes: Array = []
	for n in get_tree().root.find_children("*", "", true, false):
		if n == self or not is_instance_valid(n):
			continue
		if n.is_processing() or n.is_physics_processing():
			nodes.append(n)
	print("[HOT] processing nodes: %d" % nodes.size())
	# 按脚本分组（同一脚本的上百个实例一起关）
	var by_script: Dictionary = {}
	for n in nodes:
		var sc = n.get_script()
		var key: String = (str(sc.resource_path).get_file() if sc else n.get_class())
		if not by_script.has(key):
			by_script[key] = []
		by_script[key].append(n)
	var base := await _median(0.8)
	var rows := []
	for key in by_script:
		var arr: Array = by_script[key]
		for n in arr:
			if is_instance_valid(n):
				n.set_process(false)
				n.set_physics_process(false)
		var ms := await _median(0.6)
		for n in arr:
			if is_instance_valid(n):
				n.set_process(true)
				n.set_physics_process(true)
		rows.append([base - ms, key, arr.size()])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for r in rows.slice(0, 15):
		print("[HOT] %-32s x%-4d saves %.1f ms/frame" % [r[1], r[2], r[0]])
	print("[HOT] baseline %.1f ms" % base)


func _median(s: float) -> float:
	var v := []
	for i in 3:
		v.append(await _measure(s))
	v.sort()
	return v[1]


func _measure(s: float) -> float:
	await _wait(0.3)
	_frames = PackedFloat32Array()
	await _wait(s)
	var arr := Array(_frames)
	_frames = PackedFloat32Array()
	if arr.is_empty():
		return 0.0
	var sum := 0.0
	for x in arr:
		sum += x
	return sum / arr.size() * 1000.0


func _do_skate() -> void:
	var life = _life()
	if life.player == null:
		_step("skate", false, "no player")
		return
	var sk = life.player.get("skateboard")
	if sk == null:
		_step("skate", false, "no skateboard")
		return
	sk.toggle()
	_press(KEY_W, true)
	await _wait(4.0)
	_release_all()
	var on := bool(sk.get("active"))
	if on:
		sk.toggle()
	_step("skate", on)


func _do_rush() -> void:
	var adv = main.get("adventure")
	if adv == null or not adv.has_method("_spawn_car"):
		_step("rush", false, "no adventure runner")
		return
	# 不走委托流程：直接生成一辆挑战车并驾驶（验证车辆物理 / 擦地 / 镜头）
	var life = _life()
	var p: Node3D = life.player
	var car := preload("res://scripts/adventure/rush_car.gd").new()
	main.add_child(car)
	car.setup(p.global_position + Vector3(0, 1.5, 6), 0.0)
	await _wait(0.5)
	_press(KEY_W, true)
	await _wait(3.0)
	_press(KEY_A, true)
	_press(KEY_SPACE, true)
	await _wait(2.5)
	var drift_seen := float(car._phys.drift_deg)
	_press(KEY_SPACE, false)
	await _wait(3.0)
	_release_all()
	var spd := absf(float(car.speed))
	car.queue_free()
	if p.has_method("make_current"):
		p.make_current()
	_step("rush", true, "drift=%.0f° speed=%.1f" % [drift_seen, spd])


func _do_invasion() -> void:
	var inv = main.get("invasion")
	if inv == null:
		_step("invasion", false, "no invasion")
		return
	inv.start("")
	var t := 0.0
	while not inv.active and t < 10.0:
		await _wait(0.3)
		t += 0.3
	if not inv.active:
		_step("invasion", false, "没有开始（服务器拒绝或无主人公）")
		return
	await _wait(6.0)
	# 上最近的载具（第一潮有突击赛车）
	var entered: bool = inv._try_enter_vehicle()
	await _wait(0.5)
	_frames = PackedFloat32Array()
	_press(KEY_W, true)
	for i in 8:
		_press(KEY_A if i % 2 == 0 else KEY_D, true)
		await _wait(2.0)
		_press(KEY_A, false)
		_press(KEY_D, false)
		if i == 3:
			_press(KEY_SPACE, true)
		if i == 5:
			_press(KEY_SPACE, false)
	_release_all()
	var kills := int(inv._kills)
	var mons := get_tree().get_node_count_in_group("monsters")
	inv._finish(false)
	await _wait(3.0)
	_step("invasion", true, "entered=%s kills=%d alive=%d" % [str(entered), kills, mons])
	Juice.reset_time()


func _do_realm() -> void:
	var realm = main.get("realm")
	if realm == null:
		_step("realm", false, "no realm")
		return
	var h := float(State.time.get("hour", 12.0))
	if h > 6.0 and h < 19.0:
		_step("realm", true, "skip（白天裂隙关闭，hour=%.1f）" % h)
		return
	realm.enter()
	await _wait(8.0)
	var ok := bool(realm.get("active"))
	if ok and realm.has_method("leave"):
		realm.leave()
		await _wait(3.0)
	_step("realm", ok)


func _do_ui() -> void:
	var errs := []
	var sp := main.find_child("SandboxPanel", true, false)
	if sp:
		sp.toggle()
		await _wait(2.5)
		sp.toggle()
	else:
		errs.append("no sandbox panel")
	var kh := main.find_child("KeysHelp", true, false)
	if kh:
		kh.toggle()
		await _wait(0.8)
		kh.toggle()
	else:
		errs.append("no keys help")
	var life = _life()
	var pm = life.get("pause_menu")
	if pm:
		pm.open()
		pm._set_tab("saves")
		await _wait(1.5)
		pm._set_tab("settings")
		await _wait(0.5)
		pm.close()
	else:
		errs.append("no pause menu")
	_step("ui", errs.is_empty(), ", ".join(errs))


## 1.2：社交账本三页（晨报 / 关系 / 约定）能打开、有内容或空态，并截图到 shots/smoke_<页>.png 供目检
func _do_social() -> void:
	var life = _life()
	var ph = life.get("phone") if life else null
	if ph == null:
		_step("social", false, "no phone")
		return
	var errs := []
	if not ph.visible:
		ph.toggle()
	var dir: String = preload("res://scripts/debug/debug_tools.gd").repo_dir().path_join("shots")
	DirAccess.make_dir_recursive_absolute(dir)
	for t in ["paper", "people", "promises"]:
		ph._set_tab(t)
		await _wait(1.5)
		var n: int = ph._body.get_child_count()
		if n == 0:
			errs.append("%s 页为空" % t)
		get_viewport().get_texture().get_image().save_png(dir.path_join("smoke_%s.png" % t))
		print("[SMOKE] social.%s children=%d" % [t, n])
	ph._set_tab("home")
	ph.toggle()
	_step("social", errs.is_empty(), ", ".join(errs))


func _finish() -> void:
	_release_all()
	var path: String = preload("res://scripts/debug/debug_tools.gd").repo_dir().path_join("shots")
	DirAccess.make_dir_recursive_absolute(path)
	var f := FileAccess.open(path.path_join("smoke.json"), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"steps": report, "time": Time.get_datetime_string_from_system()}, "  "))
		f.close()
	var fails := report.filter(func(r): return not r["ok"])
	print("[SMOKE] DONE %d steps, %d failed" % [report.size(), fails.size()])
	await _wait(0.5)
	get_tree().quit(1 if not fails.is_empty() else 0)
