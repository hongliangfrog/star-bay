extends Node3D
## 精细环境（v7）：远山（多层山脉 + 雪顶）、山溪（从西北山谷流向西湖）、海鸥 / 鸽群、湖面野鸭、街巷小猫、
## 街道设施（长椅 / 垃圾桶 / 报刊亭 / 消防栓 / 花箱 / 自行车桩），以及可以被车撞飞的路锥 / 垃圾桶（RigidBody3D）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const WATER := preload("res://shaders/water.gdshader")

var _birds: Array = []
var _ducks: Array = []
var _cats: Array = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func build(map: Dictionary, quality: int) -> void:
	add_to_group("scenery")
	_rng.seed = 7707
	for c in get_children():
		c.queue_free()
	_birds.clear()
	_ducks.clear()
	_cats.clear()
	var size := float(map.get("size", 720))
	_mountains(size, quality)
	_stream()
	_street_props(map.get("roads", {}), quality)
	_wildlife(quality)


func _m(c: Color, r := 0.85, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	if e > 0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _mesh(p: Node3D, mesh: Mesh, m: Material, pos: Vector3, shadow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	return mi


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = s
	return _mesh(p, b, m, pos)


func _cyl(p: Node3D, r0: float, r1: float, h: float, pos: Vector3, m: Material, seg := 10) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r0
	c.bottom_radius = r1
	c.height = h
	c.radial_segments = seg
	return _mesh(p, c, m, pos)


# ================================================================ 远山 ====
func _mountains(size: float, quality: int) -> void:
	var root := Node3D.new()
	root.name = "Mountains"
	add_child(root)
	var layers := [[size * 0.95, ArtStyle.sw("moss"), 70.0, 34], [size * 1.25, ArtStyle.sw("metal"), 120.0, 26]]
	for li in layers.size():
		var L: Array = layers[li]
		var r: float = L[0]
		var n: int = int(L[3]) * (1 if quality > 0 else 1) / (1 if quality > 0 else 2)
		for i in n:
			var a := TAU * i / n + _rng.randf_range(-0.05, 0.05)
			# 南侧（河 / 动物园方向）留出一个开阔的河谷
			if li == 0 and absf(wrapf(a - PI / 2, -PI, PI)) < 0.35:
				continue
			var h: float = float(L[2]) * _rng.randf_range(0.6, 1.3)
			var base := h * _rng.randf_range(0.9, 1.4)
			var p := Vector3(cos(a) * r, h / 2 - 2, sin(a) * r)
			var col: Color = (L[1] as Color).darkened(_rng.randf_range(0.0, 0.15))
			var cone := _cyl(root, 0.0, base, h, p, _m(col, 0.95), 7)
			cone.rotation.y = _rng.randf() * TAU
			if h > 90:
				_cyl(root, 0.0, base * 0.22, h * 0.22, p + Vector3(0, h * 0.39, 0), _m(ArtStyle.sw("white"), 0.7), 7)


# ================================================================ 山溪 ====
func _stream() -> void:
	var root := Node3D.new()
	root.name = "Stream"
	add_child(root)
	# 西北山谷 → 西湖（湖心约 -345, 60）
	var pts := [Vector2(-560, -360), Vector2(-500, -290), Vector2(-450, -220), Vector2(-420, -140), Vector2(-390, -60), Vector2(-360, 10)]
	var wm := ShaderMaterial.new()
	wm.shader = WATER
	var bank := _m(ArtStyle.sw("slate"), 0.95)
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var mid := (a + b) / 2
		var L := a.distance_to(b)
		var pm := PlaneMesh.new()
		pm.size = Vector2(6.0, L + 3.0)
		var water := _mesh(root, pm, wm, Vector3(mid.x, 0.08, mid.y))
		water.rotation.y = atan2(b.x - a.x, b.y - a.y)
		for s in [-1, 1]:
			var side: Vector2 = Vector2(cos(water.rotation.y), -sin(water.rotation.y)) * 3.6 * float(s)
			var bk := _box(root, Vector3(1.4, 0.35, L + 3.0), Vector3(mid.x + side.x, 0.12, mid.y + side.y), bank)
			bk.rotation.y = water.rotation.y
		# 石头
		for k in 3:
			var q := a.lerp(b, _rng.randf())
			var s := SphereMesh.new()
			s.radius = _rng.randf_range(0.4, 1.0)
			s.height = s.radius * 1.2
			_mesh(root, s, _m(ArtStyle.sw("gray"), 0.9), Vector3(q.x + _rng.randf_range(-2.5, 2.5), 0.2, q.y))
	# 木桥
	var wood := _m(ArtStyle.sw("wood"), 0.8)
	var bp: Vector2 = pts[3].lerp(pts[4], 0.5)
	var br := _box(root, Vector3(8.5, 0.3, 2.4), Vector3(bp.x, 0.6, bp.y), wood)
	br.rotation.y = atan2(pts[4].x - pts[3].x, pts[4].y - pts[3].y) + PI / 2


# ================================================================ 街道设施 ====
func _street_props(roads: Dictionary, quality: int) -> void:
	var root := Node3D.new()
	root.name = "StreetProps"
	add_child(root)
	var step: float = [60.0, 42.0, 30.0][clampi(quality, 0, 2)]
	var bench_m := _m(ArtStyle.sw("wood"), 0.8)
	var iron := _m(ArtStyle.sw("charcoal"), 0.5)
	var red := _m(ArtStyle.sw("signal_red"), 0.5)
	var green := _m(ArtStyle.sw("forest"), 0.6)
	var n := 0
	for axis in ["vertical", "horizontal"]:
		for r in roads.get(axis, []):
			var c := float(r["x"] if axis == "vertical" else r["z"])
			var off := float(r.get("width", 9)) / 2 + 3.4
			var span: Array = r.get("span", [-160, 160])
			var t := float(span[0]) + 12.0
			while t < float(span[1]) - 12.0:
				var side := 1.0 if n % 2 == 0 else -1.0
				var p := Vector3(c + side * off, 0.2, t) if axis == "vertical" else Vector3(t, 0.2, c + side * off)
				var yaw := (PI / 2 if side > 0 else -PI / 2) if axis == "vertical" else (0.0 if side > 0 else PI)
				if absf(p.z - 222.0) < 34.0:       # 河道范围不放
					t += step
					continue
				match n % 6:
					0, 3:
						var b := Node3D.new()
						b.position = p
						b.rotation.y = yaw
						root.add_child(b)
						_box(b, Vector3(1.8, 0.08, 0.5), Vector3(0, 0.45, 0), bench_m)
						_box(b, Vector3(1.8, 0.45, 0.06), Vector3(0, 0.72, -0.22), bench_m)
						for sx in [-0.8, 0.8]:
							_box(b, Vector3(0.06, 0.45, 0.45), Vector3(sx, 0.22, 0), iron)
					1:
						_knockable(root, "bin", p)
					2:
						_cyl(root, 0.14, 0.18, 0.7, p + Vector3(0, 0.35, 0), red)
						_cyl(root, 0.2, 0.2, 0.1, p + Vector3(0, 0.72, 0), red)
					4:
						var box := _box(root, Vector3(1.4, 0.5, 0.5), p + Vector3(0, 0.25, 0), _m(ArtStyle.sw("wood")))
						box.rotation.y = yaw
						for k in 4:
							var s := SphereMesh.new()
							s.radius = 0.2
							s.height = 0.35
							_mesh(root, s, _m([ArtStyle.sw("red"), ArtStyle.sw("amber"), ArtStyle.sw("neon_violet"), ArtStyle.sw("white")][k], 0.9),
								p + Vector3(-0.5 + k * 0.33, 0.6, 0).rotated(Vector3.UP, yaw))
					5:
						_knockable(root, "cone", p)
						_knockable(root, "cone", p + Vector3(0.8, 0, 0.8))
				n += 1
				t += step
	# 报刊亭 + 自行车桩（广场与商业街）
	for p in [Vector3(-14, 0.2, -86), Vector3(86, 0.2, -86), Vector3(-86, 0.2, 14), Vector3(180, 0.2, -86)]:
		var k := Node3D.new()
		k.position = p
		root.add_child(k)
		_box(k, Vector3(2.4, 2.4, 1.8), Vector3(0, 1.2, 0), green)
		_box(k, Vector3(2.8, 0.15, 2.2), Vector3(0, 2.5, 0), _m(ArtStyle.sw("paper")))
		_box(k, Vector3(2.0, 1.0, 0.05), Vector3(0, 1.4, 0.92), _m(ArtStyle.sw("lamp_soft"), 0.7, 0.4))
		for i in 5:
			_cyl(k, 0.03, 0.03, 0.8, Vector3(-2.0 - i * 0.7, 0.4, 0), iron, 6)


## 可以被车辆撞飞的物体（RigidBody3D）
func _knockable(root: Node3D, kind: String, p: Vector3) -> void:
	var rb := RigidBody3D.new()
	rb.collision_layer = 1
	rb.collision_mask = 1 | 8
	rb.position = p + Vector3(0, 0.05, 0)
	rb.can_sleep = true
	rb.sleeping = true
	var cs := CollisionShape3D.new()
	if kind == "cone":
		rb.mass = 2.0
		var sh := CylinderShape3D.new()
		sh.radius = 0.25
		sh.height = 0.7
		cs.shape = sh
		cs.position.y = 0.35
		_cyl(rb, 0.04, 0.26, 0.7, Vector3(0, 0.35, 0), _m(ArtStyle.sw("orange"), 0.6))
		_cyl(rb, 0.13, 0.17, 0.1, Vector3(0, 0.4, 0), _m(ArtStyle.sw("white"), 0.6))
		_box(rb, Vector3(0.6, 0.05, 0.6), Vector3(0, 0.025, 0), _m(ArtStyle.sw("graphite")))
	else:
		rb.mass = 6.0
		var sh2 := BoxShape3D.new()
		sh2.size = Vector3(0.6, 0.9, 0.6)
		cs.shape = sh2
		cs.position.y = 0.45
		_box(rb, Vector3(0.6, 0.9, 0.6), Vector3(0, 0.45, 0), _m(ArtStyle.sw("forest"), 0.6))
		_box(rb, Vector3(0.66, 0.08, 0.66), Vector3(0, 0.92, 0), _m(ArtStyle.sw("moss")))
	rb.add_child(cs)
	rb.add_to_group("knockables")
	rb.body_entered.connect(_on_knock.bind(rb))
	rb.contact_monitor = true
	rb.max_contacts_reported = 2
	root.add_child(rb)


func _on_knock(body: Node, rb: RigidBody3D) -> void:
	if body is CharacterBody3D and rb.linear_velocity.length() > 2.0:
		var s = get_tree().get_first_node_in_group("sfx")
		if s:
			s.play("door", 1.6)


## 车辆撞击：由 vehicle_controller 在碰撞时调用，给附近的可撞物一个冲量
func knock_near(p: Vector3, vel: Vector3) -> int:
	var n := 0
	for rb in get_tree().get_nodes_in_group("knockables"):
		var r := rb as RigidBody3D
		if r.global_position.distance_to(p) < 2.6:
			r.sleeping = false
			r.apply_central_impulse((vel * 0.6 + Vector3(0, 3.5, 0)) * r.mass)
			r.apply_torque_impulse(Vector3(_rng.randf_range(-3, 3), _rng.randf_range(-2, 2), _rng.randf_range(-3, 3)) * r.mass)
			n += 1
	return n


# ================================================================ 小动物 ====
func _wildlife(quality: int) -> void:
	# 海鸥（河面上空盘旋）
	var gull_m := _m(ArtStyle.sw("white"), 0.7)
	var wing_m := _m(ArtStyle.sw("metal"), 0.7)
	for i in [4, 8, 12][clampi(quality, 0, 2)]:
		var b := Node3D.new()
		_box(b, Vector3(0.18, 0.16, 0.5), Vector3.ZERO, gull_m)
		for s in [-1, 1]:
			var wg := _box(b, Vector3(0.7, 0.04, 0.26), Vector3(s * 0.4, 0.02, 0), wing_m)
			wg.name = "W%d" % (s + 1)
		add_child(b)
		_birds.append({"n": b, "c": Vector3(_rng.randf_range(-250, 250), _rng.randf_range(18, 32), 222 + _rng.randf_range(-15, 15)),
			"r": _rng.randf_range(12, 30), "sp": _rng.randf_range(0.3, 0.6), "ph": _rng.randf() * TAU})
	# 鸽群（中心广场）
	var pig := _m(ArtStyle.sw("gray"), 0.8)
	for i in 8:
		var b2 := Node3D.new()
		_box(b2, Vector3(0.14, 0.14, 0.26), Vector3(0, 0.1, 0), pig)
		_box(b2, Vector3(0.08, 0.08, 0.08), Vector3(0, 0.2, 0.13), pig)
		b2.position = Vector3(-40 + _rng.randf_range(-12, 12), 0.2, -40 + _rng.randf_range(-12, 12))
		add_child(b2)
		_ducks.append({"n": b2, "home": b2.position, "r": 10.0, "sp": 0.6, "t": b2.position, "hop": true})
	# 野鸭（西湖）
	var duck := _m(ArtStyle.sw("wood"), 0.8)
	var head := _m(ArtStyle.sw("forest"), 0.6)
	for i in 6:
		var d := Node3D.new()
		_box(d, Vector3(0.3, 0.2, 0.5), Vector3(0, 0.1, 0), duck)
		_box(d, Vector3(0.14, 0.16, 0.14), Vector3(0, 0.28, 0.22), head)
		_box(d, Vector3(0.08, 0.04, 0.1), Vector3(0, 0.26, 0.33), _m(ArtStyle.sw("amber")))
		var home := Vector3(-345 + _rng.randf_range(-20, 20), 0.12, 60 + _rng.randf_range(-30, 30))
		d.position = home
		add_child(d)
		_ducks.append({"n": d, "home": home, "r": 18.0, "sp": 0.5, "t": home, "hop": false})
	# 小猫（居住区巷子）
	var cat_cols := [ArtStyle.sw("orange"), ArtStyle.sw("graphite"), ArtStyle.sw("offwhite"), ArtStyle.sw("slate")]
	for i in 5:
		var c := Node3D.new()
		var cm := _m(cat_cols[i % cat_cols.size()], 0.9)
		_box(c, Vector3(0.22, 0.2, 0.5), Vector3(0, 0.25, 0), cm)
		_box(c, Vector3(0.2, 0.18, 0.18), Vector3(0, 0.38, 0.3), cm)
		for s in [-0.06, 0.06]:
			_box(c, Vector3(0.05, 0.08, 0.03), Vector3(s, 0.5, 0.3), cm)
		var tail := _box(c, Vector3(0.04, 0.04, 0.35), Vector3(0, 0.38, -0.36), cm)
		tail.rotation.x = -0.7
		tail.name = "Tail"
		for sx in [-0.08, 0.08]:
			for sz in [-0.18, 0.18]:
				_box(c, Vector3(0.05, 0.16, 0.05), Vector3(sx, 0.08, sz), cm)
		var home2 := Vector3([-120, -60, -20, -100, 40][i] + _rng.randf_range(-6, 6), 0.2, [-118, -118, -118, -60, -245][i])
		c.position = home2
		add_child(c)
		_cats.append({"n": c, "home": home2, "r": 7.0, "sp": 0.7, "t": home2, "pause": 0.0})


func _process(delta: float) -> void:
	_t += delta
	var cam := get_viewport().get_camera_3d()
	var cp := cam.global_position if cam else Vector3.ZERO
	for b in _birds:
		var n: Node3D = b["n"]
		var a := _t * float(b["sp"]) + float(b["ph"])
		var c: Vector3 = b["c"]
		n.position = c + Vector3(cos(a) * float(b["r"]), sin(a * 2.3) * 1.5, sin(a) * float(b["r"]))
		n.rotation.y = -a
		var flap := sin(_t * 9.0 + float(b["ph"])) * 0.5
		var w0 = n.get_node_or_null("W0")
		var w2 = n.get_node_or_null("W2")
		if w0:
			w0.rotation.z = flap
		if w2:
			w2.rotation.z = -flap
	for group in [_ducks, _cats]:
		for d in group:
			var n: Node3D = d["n"]
			if n.global_position.distance_to(cp) > 200.0:
				continue
			if float(d.get("pause", 0.0)) > 0.0:
				d["pause"] = float(d["pause"]) - delta
				var tail = n.get_node_or_null("Tail")
				if tail:
					tail.rotation.y = sin(_t * 3.0) * 0.5
				continue
			var t: Vector3 = d["t"]
			var to := t - n.position
			to.y = 0
			if to.length() < 0.3:
				var home: Vector3 = d["home"]
				d["t"] = home + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)) * float(d["r"])
				if group == _cats:
					d["pause"] = _rng.randf_range(2.0, 8.0)
				continue
			# 小猫和鸽子：主人公靠近会跑开
			if group == _cats or d.get("hop", false):
				var pl := get_tree().get_first_node_in_group("player")
				if pl and (pl as Node3D).global_position.distance_to(n.global_position) < 3.0:
					var away: Vector3 = n.global_position - (pl as Node3D).global_position
					away.y = 0
					d["t"] = n.position + away.normalized() * 5.0
					d["pause"] = 0.0
			var dir := to.normalized()
			var sp := float(d["sp"]) * (2.5 if group == _cats and to.length() > 4 else 1.0)
			n.position += dir * sp * delta
			n.rotation.y = lerp_angle(n.rotation.y, atan2(dir.x, dir.z), clampf(delta * 5.0, 0, 1))
			if d.get("hop", false):
				n.position.y = 0.2 + absf(sin(_t * 10.0)) * 0.05


