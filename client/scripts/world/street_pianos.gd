extends Node3D
## v67 街头钢琴：广场 / 车站 / 大学门口 3 架彩绘钢琴。E 坐下 → 数字键 1~8 弹 C 大调音阶，
## 弹出乐谱中的旋律片段即"解锁乐谱"（user://pianos.json），路人围过来鼓掌。E 起身。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")
const SAVE := "user://pianos.json"

const SCALE := [0, 2, 4, 5, 7, 9, 11, 12]          # 1~8 → C D E F G A B C'
## 乐谱：[名字, 数字谱（1~8）]
const SCORES := [
	["小星星", [1, 1, 5, 5, 6, 6, 5]],
	["欢乐颂", [3, 3, 4, 5, 5, 4, 3, 2]],
	["两只老虎", [1, 2, 3, 1, 1, 2, 3, 1]],
	["生日快乐", [5, 5, 6, 5, 8, 7]],
	["星湾晚风", [1, 3, 5, 8, 7, 5, 6, 5]],
	["小湾的歌", [5, 5, 6, 5, 8, 7, 5]],
]

var main: Node
var _pianos: Array = []        # [{pos, node, keys:[MeshInstance3D]}]
var _using := -1
var _recent: Array = []
var _label: Label3D
var _hud: Label
var _layer: CanvasLayer
var _cam: Camera3D
var _notes: GPUParticles3D
var _save: Dictionary = {}
var _built := false


func setup(m: Node) -> void:
	main = m
	name = "Pianos"
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false
	_layer = CanvasLayer.new()
	_layer.layer = 6
	add_child(_layer)
	_hud = Label.new()
	_hud.anchor_left = 0.5
	_hud.anchor_right = 0.5
	_hud.anchor_top = 0.8
	_hud.offset_left = -420
	_hud.offset_right = 420
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.autowrap_mode = TextServer.AUTOWRAP_WORD
	_hud.add_theme_font_size_override("font_size", 20)
	_hud.add_theme_constant_override("outline_size", 6)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.visible = false
	_layer.add_child(_hud)


func _spots() -> Array:
	var out: Array = [FX.plaza_center() + Vector3(-10, 0.2, -18)]
	for b in FX.buildings(["metro_station", "train_station"]).slice(0, 1):
		out.append(Vector3(float(b["x"]), 0.2, float(b["z"])) + FX.facing_vec(b) * (float(b["d"]) / 2 + 4.0) + Vector3(4, 0, 0))
	out.append(Vector3(180, 0.2, 58))     # 大学门前广场
	return out


func _build() -> void:
	_built = true
	var cols := [ArtStyle.sw("coral"), ArtStyle.sw("sky"), ArtStyle.sw("mint")]
	var i := 0
	for pos in _spots():
		var n := Node3D.new()
		add_child(n)
		n.global_position = pos
		n.rotation.y = PI * 0.25 * i
		var keys: Array = []
		var mdl := ModelCache.make("props_v53", "piano")
		if mdl:
			n.add_child(mdl)
		else:
			var body := FX.mat(cols[i % 3], 0.4)
			FX.box(n, Vector3(1.5, 1.2, 0.6), Vector3(0, 0.75, 0), body)
			FX.box(n, Vector3(1.5, 0.06, 0.3), Vector3(0, 0.78, 0.42), body)
			# 彩绘花纹
			for k in 5:
				FX.sphere(n, 0.1, Vector3(-0.55 + k * 0.28, 1.05, 0.31), FX.mat(Color.from_hsv(k * 0.2, 0.6, 1.0), 0.5), 6).scale = Vector3(1, 1, 0.2)
			FX.box(n, Vector3(0.9, 0.08, 0.35), Vector3(0, 0.45, 0.95), FX.mat(ArtStyle.sw("wood_dark"), 0.7))     # 琴凳
		for k in 8:
			var key := FX.box(n, Vector3(0.15, 0.04, 0.22), Vector3(-0.56 + k * 0.16, 0.83, 0.42), FX.mat(ArtStyle.sw("white"), 0.3), false)
			keys.append(key)
		FX.label(n, "🎹 随便弹弹", Vector3(0, 1.9, 0), 44, Color(1.2, 1.1, 1.3))
		_pianos.append({"pos": pos + n.global_basis * Vector3(0, 0, 1.0), "node": n, "keys": keys})
		i += 1
	_notes = GPUParticles3D.new()
	_notes.amount = 16
	_notes.lifetime = 1.8
	_notes.one_shot = true
	_notes.explosiveness = 0.0
	_notes.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3(0, 0.2, 0)
	pm.color = Color(1.0, 0.85, 0.4)
	_notes.process_material = pm
	var tm := TextMesh.new()
	tm.text = "♪"
	tm.font_size = 48
	tm.pixel_size = 0.008
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	tm.material = m
	_notes.draw_pass_1 = tm
	add_child(_notes)


func using() -> bool:
	return _using >= 0


func try_interact() -> bool:
	if _using >= 0:
		_stand()
		return true
	var p := FX.player(main)
	if p == null or not _built:
		return false
	for i in _pianos.size():
		if p.global_position.distance_to(_pianos[i]["pos"]) < 1.8:
			_sit(i)
			return true
	return false


func _sit(i: int) -> void:
	_using = i
	_recent.clear()
	var life = main.get("life")
	if life and life.player:
		life.player.set_physics_process(false)
		if life.player.get("avatar"):
			life.player.avatar.set_local_anim("sit")
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 55.0
		add_child(_cam)
	var n: Node3D = _pianos[i]["node"]
	_cam.global_position = n.global_position + n.global_basis * Vector3(1.6, 1.9, 2.6)
	_cam.look_at(n.global_position + Vector3(0, 0.9, 0), Vector3.UP)
	_cam.current = true
	_hud.visible = true
	_refresh_hud("")


func _stand() -> void:
	_using = -1
	_hud.visible = false
	var life = main.get("life")
	if life and life.player:
		life.player.set_physics_process(true)
		life.player.make_current()
		if life.player.get("avatar"):
			life.player.avatar.set_local_anim("idle")


func _refresh_hud(extra: String) -> void:
	var todo: Array = []
	for s in SCORES:
		if not _save.has(str(s[0])):
			todo.append("%s：%s" % [str(s[0]), "".join(PackedStringArray((s[1] as Array).map(func(x): return str(x))))])
	_hud.text = "🎹 数字键 1~8 弹奏 · E 起身   %s\n📜 待解锁乐谱：%s" % [extra, " · ".join(PackedStringArray(todo.slice(0, 3))) if not todo.is_empty() else "全部解锁！"]


## 由 life_mode 在坐下期间转交数字键
func key(k: int) -> bool:
	if _using < 0:
		return false
	if k == KEY_E or k == KEY_ESCAPE:
		_stand()
		return true
	if k < KEY_1 or k > KEY_8:
		return true
	var idx := k - KEY_1
	var sfx = get_tree().get_first_node_in_group("sfx")
	if sfx and sfx.has_method("play_melody"):
		sfx.play_melody([SCALE[idx]], 0.2)
	var key_mi: MeshInstance3D = _pianos[_using]["keys"][idx]
	var tw := create_tween()
	tw.tween_property(key_mi, "position:y", 0.8, 0.05)
	tw.tween_property(key_mi, "position:y", 0.83, 0.12)
	_notes.global_position = (_pianos[_using]["node"] as Node3D).global_position + Vector3(0, 1.4, 0)
	_notes.restart()
	_recent.append(idx + 1)
	if _recent.size() > 12:
		_recent.pop_front()
	_check_scores()
	return true


func _check_scores() -> void:
	for s in SCORES:
		var seq: Array = s[1]
		if _recent.size() < seq.size():
			continue
		if _recent.slice(_recent.size() - seq.size()) == seq:
			var first := not _save.has(str(s[0]))
			if first:
				_save[str(s[0])] = State.game_t
				FX.write_json(SAVE, _save)
				Juice.play("achievement")
				FX.stamp_check(main)
			State.toast.emit("🎼 你弹出了《%s》！%s路人纷纷鼓掌 👏" % [str(s[0]), "（新乐谱解锁）" if first else ""], "ok")
			FX.ping(main, "street_piano")
			_recent.clear()
			_refresh_hud("✨《%s》" % str(s[0]))
			var bud = main.get_node_or_null("RobotBuddy")
			if bud and bud.get("active") and str(s[0]) == "小湾的歌":
				bud._say_text("这首……外公以前常哼！", 4.0)
			return


static func total() -> int:
	return SCORES.size()


func _process(_delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	_label.visible = false
	if _using >= 0:
		return
	var p := FX.player(main)
	if p:
		for pn in _pianos:
			if p.global_position.distance_to(pn["pos"]) < 1.8:
				_label.text = "🎹 E 坐下弹琴（乐谱 %d / %d）" % [_save.size(), SCORES.size()]
				_label.global_position = (pn["node"] as Node3D).global_position + Vector3(0, 2.4, 0)
				_label.visible = true
