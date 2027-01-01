extends Node3D
## v64 观星台：电视塔脚下 + 山丘上各一台望远镜。夜里晴天 E 观星：进入望远镜视角（窄 FOV），
## A/D 左右转、W/S 俯仰，找到星座（星点连线亮起）→ 收录星图 user://stars.json。Esc / E 退出。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")
const SAVE := "user://stars.json"

## 星座：[id, 名字, 方位角(度), 仰角(度), 星点(相对偏移, 度), 连线索引对, 小故事]
const CONSTELLATIONS := [
	["dipper", "北斗七星", 10.0, 40.0, [[0, 0], [4, -1], [8, -1], [11, 1], [13, 5], [18, 6], [21, 3]], [[0, 1], [1, 2], [2, 3], [3, 4], [4, 5], [5, 6]], "勺子柄指向的方向会随季节转动"],
	["orion", "猎户座", 150.0, 30.0, [[0, 8], [8, 8], [2, 3], [4, 3], [6, 3], [0, -2], [8, -2]], [[0, 2], [1, 4], [2, 3], [3, 4], [2, 5], [4, 6]], "腰带上的三颗星几乎排成一条直线"],
	["cassiopeia", "仙后座", 330.0, 45.0, [[0, 0], [3, 3], [6, 0], [9, 3], [12, 0]], [[0, 1], [1, 2], [2, 3], [3, 4]], "像一个大大的 W"],
	["swan", "天鹅座", 70.0, 55.0, [[0, 0], [0, 5], [0, 10], [-5, 6], [5, 6]], [[0, 1], [1, 2], [3, 1], [1, 4]], "夏夜银河里展翅的大鸟"],
	["xiaowan", "小湾座", 250.0, 35.0, [[0, 0], [3, 2], [6, 0], [3, -3], [3, 5]], [[0, 1], [1, 2], [2, 3], [3, 0], [1, 4]], "外公和深湾计划的研究员一起命名的星座——传说是一台圆滚滚的小机器人"],
	["whale", "鲸鱼座", 200.0, 22.0, [[0, 0], [5, 2], [10, 1], [14, 3], [17, 0], [12, -2]], [[0, 1], [1, 2], [2, 3], [3, 4], [2, 5]], "星湾的渔民说，鲸鱼座升起时适合出海"],
]

var main: Node
var _scopes: Array = []          # [{pos, node, tube}]
var _using := -1
var _cam: Camera3D
var _yaw := 0.0
var _pitch := 30.0
var _sky: Node3D                 # 观星时才显示的星点 / 连线
var _groups: Array = []          # [{id, name, story, center(Vector3 dir), lines: MeshInstance3D, mat}]
var _found_t := 0.0
var _label: Label3D
var _hud: Label
var _layer: CanvasLayer
var _save: Dictionary = {}


func setup(m: Node) -> void:
	main = m
	name = "Stargazing"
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
	_hud.anchor_top = 0.86
	_hud.offset_left = -360
	_hud.offset_right = 360
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.add_theme_font_size_override("font_size", 20)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.add_theme_constant_override("outline_size", 6)
	_hud.visible = false
	_layer.add_child(_hud)
	_build_scopes()


func _build_scopes() -> void:
	for pos in [Vector3(236, 0.2, 8), Vector3(-252, 0.2, -110)]:
		var n := Node3D.new()
		add_child(n)
		n.position = pos
		var tube: Node3D
		var mdl := ModelCache.make("props_v53", "telescope")
		if mdl:
			n.add_child(mdl)
			tube = mdl.find_child("Tube", true, false) as Node3D
		else:
			var brass := FX.mat(Color(0.8, 0.62, 0.3), 0.3, 0.0, 0.9)
			for k in 3:
				var a := TAU * k / 3.0
				var leg := FX.cyl(n, 0.03, 0.04, 1.4, Vector3(cos(a) * 0.3, 0.65, sin(a) * 0.3), FX.mat(ArtStyle.sw("charcoal"), 0.4), 6)
				leg.rotation = Vector3(sin(a) * 0.25, 0, -cos(a) * 0.25)
			tube = Node3D.new()
			tube.position.y = 1.35
			n.add_child(tube)
			var body := FX.cyl(tube, 0.1, 0.14, 1.2, Vector3.ZERO, brass, 12)
			body.rotation.x = PI / 2 - 0.5
			FX.cyl(n, 0.4, 0.4, 0.05, Vector3(0, 0.03, 0), FX.mat(ArtStyle.sw("gray"), 0.8), 12)
		FX.label(n, "🔭 星空望远镜", Vector3(0, 2.3, 0), 44, Color(0.9, 1.0, 1.3))
		_scopes.append({"pos": pos, "node": n, "tube": tube})


func _dir(az: float, el: float) -> Vector3:
	var a := deg_to_rad(az)
	var e := deg_to_rad(el)
	return Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))


func _build_sky() -> void:
	_sky = Node3D.new()
	add_child(_sky)
	var star_m := StandardMaterial3D.new()
	star_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_m.albedo_color = Color(1.4, 1.4, 1.6)
	star_m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	star_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	star_m.albedo_texture = FX.radial_tex()
	var q := QuadMesh.new()
	q.size = Vector2(3.0, 3.0)
	q.material = star_m
	for c in CONSTELLATIONS:
		var pts: Array = []
		for off in c[4]:
			pts.append(_dir(float(c[2]) + float(off[0]), float(c[3]) + float(off[1])) * 400.0)
		for pp in pts:
			var s := MeshInstance3D.new()
			s.mesh = q
			s.position = pp
			_sky.add_child(s)
		var lines := MeshInstance3D.new()
		var im := ImmediateMesh.new()
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		for pr in c[5]:
			im.surface_add_vertex(pts[pr[0]])
			im.surface_add_vertex(pts[pr[1]])
		im.surface_end()
		lines.mesh = im
		var lm := StandardMaterial3D.new()
		lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		lm.albedo_color = Color(0.5, 0.8, 1.4, 0.0)
		lines.material_override = lm
		_sky.add_child(lines)
		var lbl := Label3D.new()
		lbl.text = str(c[1])
		lbl.font_size = 64
		lbl.pixel_size = 0.12
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.modulate = Color(0.7, 0.9, 1.4, 0.0)
		lbl.position = _dir(float(c[2]) + 6.0, float(c[3]) - 5.0) * 400.0
		_sky.add_child(lbl)
		_groups.append({"id": c[0], "name": c[1], "story": c[6], "dir": _dir(float(c[2]) + 6.0, float(c[3]) + 2.0), "mat": lm, "lbl": lbl})
	_sky.visible = false


# ================================================================ 使用 ====
func _can_observe() -> bool:
	var env = main.get("env")
	var night: float = float(env.night) if env else 0.0
	return night > 0.5 and str(State.weather.get("kind", "sunny")) in ["sunny", "cloudy"]


func try_interact() -> bool:
	if _using >= 0:
		_leave()
		return true
	var p := FX.player(main)
	if p == null:
		return false
	for i in _scopes.size():
		if p.global_position.distance_to(_scopes[i]["pos"]) < 2.2:
			if not _can_observe():
				State.toast.emit("🔭 要等晴朗的夜晚才能看到星星哦", "info")
				return true
			_enter(i)
			return true
	return false


func _enter(i: int) -> void:
	if _sky == null:
		_build_sky()
	_using = i
	var life = main.get("life")
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 28.0
		_cam.far = 1200.0
		add_child(_cam)
	_cam.global_position = (_scopes[i]["pos"] as Vector3) + Vector3(0, 1.6, 0)
	_yaw = 0.0
	_pitch = 30.0
	_cam.current = true
	_sky.global_position = _cam.global_position
	_sky.visible = true
	if life and life.player:
		life.player.set_physics_process(false)
	_hud.visible = true
	State.toast.emit("🔭 A/D 转向 · W/S 俯仰 · 对准星座停留一会儿 · E / Esc 退出", "info")


func _leave() -> void:
	_using = -1
	_sky.visible = false
	_hud.visible = false
	var life = main.get("life")
	if life and life.player:
		life.player.set_physics_process(true)
		life.player.make_current()


func using() -> bool:
	return _using >= 0


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	var t := Time.get_ticks_msec() / 1000.0
	for s in _scopes:
		var tube = s["tube"]
		if tube and _using < 0:
			(tube as Node3D).rotation.y = sin(t * 0.1) * 0.6
	if _using >= 0:
		_observe(delta)
		return
	_label.visible = false
	var p := FX.player(main)
	if p:
		for s in _scopes:
			if p.global_position.distance_to(s["pos"]) < 2.2:
				_label.text = "🔭 E 观星（%d / %d 星座）" % [_save.size(), CONSTELLATIONS.size()]
				_label.global_position = (s["pos"] as Vector3) + Vector3(0, 2.8, 0)
				_label.visible = true


func _observe(delta: float) -> void:
	if Input.is_key_pressed(KEY_ESCAPE):
		_leave()
		return
	var yv := float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
	var pv := float(Input.is_key_pressed(KEY_W)) - float(Input.is_key_pressed(KEY_S))
	_yaw = fmod(_yaw + yv * 40.0 * delta + 360.0, 360.0)
	_pitch = clampf(_pitch + pv * 25.0 * delta, 5.0, 80.0)
	var fwd := _dir(_yaw, _pitch)
	_cam.look_at(_cam.global_position + fwd, Vector3.UP)
	var best: Dictionary = {}
	var bd := 0.0
	for g in _groups:
		var d := fwd.dot(g["dir"])
		if d > bd:
			bd = d
			best = g
	for g in _groups:
		var known := _save.has(str(g["id"]))
		var aim: bool = g == best and bd > 0.985
		var a: float = 0.9 if (known or aim) else 0.0
		var lm: StandardMaterial3D = g["mat"]
		lm.albedo_color.a = move_toward(lm.albedo_color.a, a, delta * 2.0)
		(g["lbl"] as Label3D).modulate.a = lm.albedo_color.a
	if not best.is_empty() and bd > 0.985 and not _save.has(str(best["id"])):
		_found_t += delta
		_hud.text = "🔭 正在辨认…… %d%%" % int(clampf(_found_t / 1.5, 0.0, 1.0) * 100)
		if _found_t >= 1.5:
			_found_t = 0.0
			_save[str(best["id"])] = State.game_t
			FX.write_json(SAVE, _save)
			State.toast.emit("✨ 发现星座「%s」：%s（%d / %d）" % [str(best["name"]), str(best["story"]), _save.size(), CONSTELLATIONS.size()], "ok")
			Juice.play("achievement")
			FX.ping(main, "stargaze")
			FX.stamp_check(main)
			var bud = main.get_node_or_null("RobotBuddy")
			if bud and bud.get("active") and str(best["id"]) == "xiaowan":
				bud._say_text("那……那是我吗？！外公给我起了一个星座！", 5.0)
	else:
		_found_t = 0.0
		_hud.text = "🔭 %s · 已收录 %d / %d" % [("正对：" + str(best["name"])) if not best.is_empty() and bd > 0.985 else "慢慢移动镜头寻找星座", _save.size(), CONSTELLATIONS.size()]


static func total() -> int:
	return CONSTELLATIONS.size()
