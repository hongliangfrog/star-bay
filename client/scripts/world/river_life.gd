extends Node3D
## v38 河畔生活：鸭子家族（河 / 湖）、湖面睡莲、E 放纸船 / 喂鸭、跃鱼水花。只发 progress_ping。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const Landmarks := preload("res://scripts/world/landmarks.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")
const SAVE := "user://river.json"

const WATER_Y := -0.9
const LAKE_C := Vector3(-345, 0.16, 60)
const LAKE_R := 42.0

var main: Node
var _families: Array = []      # [{center, rx, rz, ang, speed, nodes:[Node3D], y}]
var _pads: Array = []          # [Node3D]
var _boats: Array = []         # [{node, t}]
var _fish_t := 4.0
var _splash: GPUParticles3D
var _label: Label3D
var _rng := RandomNumberGenerator.new()
var _built := false
var _feed_t := 0.0
var _feed_pos := Vector3.ZERO
var _save: Dictionary = {}


func setup(m: Node) -> void:
	main = m
	name = "RiverLife"
	_rng.seed = 3801
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


# ================================================================ 构建 ====
func _duck(parent: Node3D, s: float, adult: bool) -> Node3D:
	var n := Node3D.new()
	parent.add_child(n)
	var mdl := ModelCache.make("props_v46", "duck")
	if mdl:
		mdl.scale = Vector3.ONE * s
		n.add_child(mdl)
		return n
	var body_c := ArtStyle.sw("offwhite") if adult else Color(1.0, 0.86, 0.35)
	var body := FX.sphere(n, 0.22 * s, Vector3(0, 0.1 * s, 0), FX.mat(body_c, 0.8), 10)
	body.scale = Vector3(1.0, 0.75, 1.4)
	var head := FX.sphere(n, 0.12 * s, Vector3(0, 0.32 * s, 0.2 * s), FX.mat(ArtStyle.sw("leaf") if adult else body_c, 0.7), 8)
	head.name = "Head"
	var beak := FX.box(n, Vector3(0.08, 0.04, 0.1) * s, Vector3(0, 0.3 * s, 0.33 * s), FX.mat(Color(1.0, 0.6, 0.15), 0.6), false)
	beak.name = "Beak"
	FX.box(n, Vector3(0.1, 0.06, 0.12) * s, Vector3(0, 0.2 * s, -0.3 * s), FX.mat(body_c.darkened(0.1), 0.8), false).rotation.x = -0.5
	return n


func _wake() -> MeshInstance3D:
	## 身后的 V 形水纹（两片加法混合细条）
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.8, 1.6)
	q.orientation = PlaneMesh.FACE_Y
	mi.mesh = q
	var m := FX.glow_mat(Color(1, 1, 1, 0.18), null, false)
	mi.material_override = m
	mi.position = Vector3(0, 0.02, -0.9)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _build() -> void:
	_built = true
	# 鸭子：河 3 组、湖 2 组
	var groups := [
		[Vector3(-120, WATER_Y, Landmarks.RIVER_Z), 22.0, 8.0], [Vector3(40, WATER_Y, Landmarks.RIVER_Z + 4), 26.0, 7.0],
		[Vector3(190, WATER_Y, Landmarks.RIVER_Z - 3), 20.0, 6.0],
		[LAKE_C + Vector3(-10, 0, -20), 16.0, 20.0], [LAKE_C + Vector3(12, 0, 25), 14.0, 16.0],
	]
	for g in groups:
		var fam := {"center": g[0], "rx": g[1], "rz": g[2], "ang": _rng.randf() * TAU,
			"speed": _rng.randf_range(0.04, 0.07) * (1 if _rng.randf() < 0.5 else -1), "nodes": [], "y": (g[0] as Vector3).y}
		var n := 1 + _rng.randi_range(3, 4)
		for i in n:
			var d := _duck(self, 1.6 if i == 0 else 0.8, i == 0)
			if i == 0:
				d.add_child(_wake())
			fam["nodes"].append(d)
		_families.append(fam)
	# 睡莲
	var pad_m := FX.mat(ArtStyle.sw("leaf").darkened(0.15), 0.7)
	var flower_m := FX.mat(Color(1.0, 0.7, 0.82), 0.6, 0.15)
	var summer := int(State.time.get("season", 0)) == 1
	for i in 40:
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf()) * (LAKE_R - 6.0)
		var p := LAKE_C + Vector3(cos(a) * r, 0.03, sin(a) * r * 1.5)
		var pn := Node3D.new()
		add_child(pn)
		pn.position = p
		pn.rotation.y = _rng.randf() * TAU
		var pad := FX.cyl(pn, 0.7, 0.7, 0.03, Vector3.ZERO, pad_m, 14)
		pad.scale = Vector3.ONE * _rng.randf_range(0.6, 1.3)
		pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _rng.randf() < (0.35 if summer else 0.12):
			for k in 5:
				var pt := FX.box(pn, Vector3(0.12, 0.02, 0.28), Vector3(0, 0.12, 0), flower_m, false)
				pt.rotation = Vector3(-0.7, TAU * k / 5.0, 0)
				pt.position = Vector3(sin(TAU * k / 5.0) * 0.1, 0.12, cos(TAU * k / 5.0) * 0.1)
			FX.sphere(pn, 0.06, Vector3(0, 0.16, 0), FX.mat(Color(1.0, 0.9, 0.3), 0.5, 0.4), 6)
		_pads.append(pn)
	# 跃鱼水花
	_splash = GPUParticles3D.new()
	_splash.amount = 24
	_splash.lifetime = 0.8
	_splash.one_shot = true
	_splash.explosiveness = 0.9
	_splash.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 35.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	_splash.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	q.material = FX.glow_mat(Color(0.85, 0.95, 1.0, 0.9))
	_splash.draw_pass_1 = q
	add_child(_splash)


# ================================================================ 交互 ====
func _near_river(p: Vector3) -> bool:
	return absf(p.z - Landmarks.RIVER_Z) < Landmarks.RIVER_W / 2 + 8.0


func _near_lake(p: Vector3) -> bool:
	var d := Vector2((p.x - LAKE_C.x) / LAKE_R, (p.z - LAKE_C.z) / (LAKE_R * 1.5))
	return d.length() < 1.2 and d.length() > 0.85


func try_interact() -> bool:
	var p := FX.player(main)
	if p == null or not _built:
		return false
	var pp := p.global_position
	if _near_river(pp):
		# 有鸭子在 12m 内 → 喂鸭；否则放纸船
		for fam in _families:
			var lead: Node3D = fam["nodes"][0]
			if lead.global_position.distance_to(pp) < 12.0:
				_feed_t = 12.0
				_feed_pos = Vector3(pp.x, WATER_Y, Landmarks.RIVER_Z - signf(Landmarks.RIVER_Z - pp.z) * (Landmarks.RIVER_W / 2 - 3.0))
				State.toast.emit("🦆 你撒了些面包屑，鸭子一家游过来了", "ok")
				_count("feeds", "duck_feed")
				return true
		_launch_boat(pp)
		return true
	if _near_lake(pp):
		_feed_t = 12.0
		_feed_pos = LAKE_C + (Vector3(pp.x, 0, pp.z) - Vector3(LAKE_C.x, 0, LAKE_C.z)).normalized() * (LAKE_R - 4.0)
		_feed_pos.y = LAKE_C.y
		State.toast.emit("🦆 湖边撒面包屑，鸭子们嘎嘎地游过来", "ok")
		_count("feeds", "duck_feed")
		return true
	return false


func _launch_boat(pp: Vector3) -> void:
	var n := Node3D.new()
	add_child(n)
	var mdl := ModelCache.make("props_v46", "paper_boat")
	if mdl:
		n.add_child(mdl)
	else:
		var paper := FX.mat(ArtStyle.sw("paper"), 0.9)
		var hull := FX.box(n, Vector3(0.3, 0.08, 0.6), Vector3(0, 0.04, 0), paper, false)
		hull.scale = Vector3(1, 1, 1)
		var sail := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(0.02, 0.35, 0.4)
		sail.mesh = pr
		sail.material_override = paper
		sail.position = Vector3(0, 0.25, 0)
		n.add_child(sail)
	var edge := Landmarks.RIVER_Z - signf(Landmarks.RIVER_Z - pp.z) * (Landmarks.RIVER_W / 2 - 1.5)
	n.global_position = Vector3(pp.x, WATER_Y + 0.02, edge)
	_boats.append({"node": n, "t": 60.0, "drift": _rng.randf_range(-0.3, 0.3)})
	State.toast.emit("⛵ 你折了一只纸船放进星湾河，它慢慢漂向大海……", "ok")
	FX.sfx(self, "chime", 1.3)
	_count("boats", "paper_boat")


func _count(key: String, what: String) -> void:
	_save[key] = int(_save.get(key, 0)) + 1
	FX.write_json(SAVE, _save)
	FX.ping(main, what)
	FX.stamp_check(main)


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	var t := Time.get_ticks_msec() / 1000.0
	var cp := FX.cam_pos(self)
	_feed_t = maxf(0.0, _feed_t - delta)
	# 鸭子：领头鸭沿椭圆，小鸭依次跟随上一只；喂食时领头鸭游向投喂点
	for fam in _families:
		var nodes: Array = fam["nodes"]
		var c: Vector3 = fam["center"]
		var far := cp.distance_to(c) > 220.0
		for d in nodes:
			(d as Node3D).visible = not far
		if far:
			continue
		var lead: Node3D = nodes[0]
		var target: Vector3
		if _feed_t > 0.0 and lead.global_position.distance_to(_feed_pos) < 40.0:
			target = _feed_pos + Vector3(sin(t * 0.8) * 1.5, 0, cos(t * 0.8) * 1.5)
		else:
			fam["ang"] = float(fam["ang"]) + float(fam["speed"]) * delta
			var a: float = fam["ang"]
			target = c + Vector3(cos(a) * float(fam["rx"]), 0, sin(a * 2.0) * float(fam["rz"]) * 0.5)
		target.y = float(fam["y"])
		_follow(lead, target, 0.9, delta, t)
		for i in range(1, nodes.size()):
			var prev: Node3D = nodes[i - 1]
			var back := prev.global_position - prev.global_basis.z * 0.9
			_follow(nodes[i], back, 1.2, delta, t + i)
	# 睡莲：轻轻起伏
	for i in _pads.size():
		var pn: Node3D = _pads[i]
		pn.position.y = LAKE_C.y + 0.03 + sin(t * 0.9 + i) * 0.02
		pn.rotation.z = sin(t * 0.6 + i * 1.7) * 0.03
	# 纸船：顺流向东（河口）漂
	for i in range(_boats.size() - 1, -1, -1):
		var b: Dictionary = _boats[i]
		var n: Node3D = b["node"]
		b["t"] = float(b["t"]) - delta
		n.global_position += Vector3(0.9, 0, float(b["drift"])) * delta
		n.global_position.z = clampf(n.global_position.z, Landmarks.RIVER_Z - Landmarks.RIVER_W / 2 + 1.0, Landmarks.RIVER_Z + Landmarks.RIVER_W / 2 - 1.0)
		n.rotation = Vector3(sin(t * 2.0 + i) * 0.08, PI / 2 + sin(t * 0.5 + i) * 0.2, cos(t * 1.7 + i) * 0.06)
		if float(b["t"]) < 3.0:
			n.scale = Vector3.ONE * maxf(0.01, float(b["t"]) / 3.0)
		if float(b["t"]) <= 0.0:
			n.queue_free()
			_boats.remove_at(i)
	# 跃鱼：镜头附近的河面
	_fish_t -= delta
	if _fish_t <= 0.0:
		_fish_t = _rng.randf_range(5.0, 14.0)
		if absf(cp.z - Landmarks.RIVER_Z) < 90.0:
			_splash.global_position = Vector3(cp.x + _rng.randf_range(-30, 30), WATER_Y, Landmarks.RIVER_Z + _rng.randf_range(-15, 15))
			_splash.restart()
	# 提示
	_label.visible = false
	var p := FX.player(main)
	if p and (_near_river(p.global_position) or _near_lake(p.global_position)):
		_label.text = "E 喂鸭子 / 放纸船" if _near_river(p.global_position) else "E 喂鸭子"
		_label.global_position = p.global_position + Vector3(0, 2.6, 0)
		_label.visible = true


func _follow(n: Node3D, target: Vector3, speed: float, delta: float, t: float) -> void:
	var to := target - n.global_position
	to.y = 0
	var d := to.length()
	if d > 0.05:
		var step := minf(d, speed * delta * (1.0 + clampf(d - 1.0, 0.0, 3.0)))
		n.global_position += to / d * step
		var want := atan2(to.x, to.z)
		n.rotation.y = lerp_angle(n.rotation.y, want, clampf(delta * 3.0, 0.0, 1.0))
	n.global_position.y = target.y + sin(t * 2.2) * 0.015
	var head := n.get_node_or_null("Head") as Node3D
	if head:
		head.rotation.x = sin(t * 3.1) * 0.12          # 点头
