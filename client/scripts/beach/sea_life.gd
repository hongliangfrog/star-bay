extends Node3D
## v27 海洋生物：鲸鱼（巡游 → 浮出喷水 → 甩尾下潜）、鲨鱼（背鳍绕圈，游艇靠近会跟随）、海豚群（跳跃弧线）、
## 海龟（慢游）、水母（脉动，夜里发光）、鱼群（MultiMesh + 简化 boids）、海鸥（盘旋 / 落沙滩）、海星 / 贝壳 / 螃蟹（沙滩上）。
## 全部程序化低模。beach.gd 负责创建与休眠（玩家远离时 set_process(false)）。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var beach: Node3D                  # 提供 wave_height(x, z) / shore_x / sea_top
var rng := RandomNumberGenerator.new()
var whales: Array = []             # {node, tail, center, radius, ang, speed, state, t, spout}
var sharks: Array = []             # {node, center, radius, ang, speed, follow}
var dolphins: Array = []           # {node, base, dir, phase, speed}
var turtles: Array = []
var jellies: Array = []            # {node, mat, base, phase}
var gulls: Array = []              # {node, wing_l, wing_r, center, radius, ang, h, state, t}
var crabs: Array = []              # {node, x0, z0, phase, dir}
var _fish_mm: MultiMesh
var _fish: Array = []              # {p: Vector3, v: Vector3}
var _fish_center := Vector3.ZERO
var _glow_mats: Array = []
var night := 0.0


func _m(c: Color, r := 0.6, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos := Vector3.ZERO, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


func _sphere(r: float, h: float, seg := 12) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = h
	s.radial_segments = seg
	s.rings = maxi(4, seg / 2)
	return s


func _cone(r: float, h: float, seg := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c


func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func setup(b: Node3D, quality: int) -> void:
	beach = b
	rng.seed = 27027
	var sx: float = beach.shore_x
	for i in 2:
		_make_whale(Vector3(sx + 180 + i * 140, 0, -60 + i * 120), 45.0 + i * 20.0)
	for i in 3:
		_make_shark(Vector3(sx + 90 + i * 50, 0, -120 + i * 110), 18.0 + i * 5.0)
	for i in 5:
		_make_dolphin(Vector3(sx + 60, 0, 40), i)
	for i in 3:
		_make_turtle(Vector3(sx + rng.randf_range(20, 60), -1.2, rng.randf_range(-150, 150)))
	for i in 10 + quality * 4:
		_make_jelly(Vector3(sx + rng.randf_range(15, 80), -rng.randf_range(0.6, 2.5), rng.randf_range(-180, 180)))
	_make_fish_school(Vector3(sx + 40, -1.5, -20), 60 + quality * 40)
	for i in 8:
		_make_gull(Vector3(rng.randf_range(sx - 30, sx + 60), 0, rng.randf_range(-160, 160)))
	for i in 10:
		_make_crab(Vector3(sx - rng.randf_range(1, 10), 0.08, rng.randf_range(-180, 180)))
	_make_starfish_shells(28 + quality * 10)


# ================================================================ 鲸鱼 ====
func _make_whale(center: Vector3, radius: float) -> void:
	var n := Node3D.new()
	n.name = "Whale"
	add_child(n)
	var body_m := _m(ArtStyle.sw("slate").darkened(0.3), 0.45)
	var belly_m := _m(ArtStyle.sw("mist"), 0.6)
	# 身体：拉长的椭球（头部粗、尾部细），腹部浅色
	_mesh(n, _sphere(2.2, 4.4, 16), body_m, Vector3(0, 0, 2.0), Vector3.ZERO, Vector3(1.0, 0.85, 2.2))
	_mesh(n, _sphere(1.6, 3.2, 12), body_m, Vector3(0, 0.1, -3.2), Vector3.ZERO, Vector3(0.9, 0.75, 1.8))
	_mesh(n, _sphere(2.0, 4.0, 12), belly_m, Vector3(0, -0.5, 1.8), Vector3.ZERO, Vector3(0.85, 0.5, 2.0))
	# 胸鳍
	for s in [-1, 1]:
		_mesh(n, _box(Vector3(2.8, 0.18, 0.9)), body_m, Vector3(s * 2.3, -0.6, 2.2), Vector3(0, s * 0.4, s * -0.35))
	# 尾巴（独立节点，上下甩）
	var tail := Node3D.new()
	tail.position = Vector3(0, 0.2, -6.2)
	n.add_child(tail)
	_mesh(tail, _sphere(0.8, 1.6, 8), body_m, Vector3(0, 0, -0.8), Vector3.ZERO, Vector3(0.7, 0.6, 1.8))
	for s in [-1, 1]:
		_mesh(tail, _box(Vector3(2.4, 0.15, 1.1)), body_m, Vector3(s * 1.1, 0, -2.2), Vector3(0, s * 0.5, 0))
	# 喷水（向上的粒子柱）
	var sp := CPUParticles3D.new()
	sp.emitting = false
	sp.one_shot = true
	sp.amount = 60
	sp.lifetime = 1.6
	sp.explosiveness = 0.7
	sp.direction = Vector3(0, 1, 0)
	sp.spread = 12.0
	sp.initial_velocity_min = 9.0
	sp.initial_velocity_max = 13.0
	sp.gravity = Vector3(0, -9.8, 0)
	sp.scale_amount_min = 0.4
	sp.scale_amount_max = 0.9
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.4)
	var qm := StandardMaterial3D.new()
	qm.albedo_color = Color(0.92, 0.97, 1.0, 0.7)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = qm
	sp.mesh = q
	sp.position = Vector3(0, 1.8, 3.2)
	n.add_child(sp)
	n.scale = Vector3.ONE * rng.randf_range(1.0, 1.3)
	whales.append({"node": n, "tail": tail, "center": center, "radius": radius, "ang": rng.randf() * TAU,
		"speed": rng.randf_range(0.05, 0.08), "state": "swim", "t": rng.randf_range(8, 20), "spout": sp, "depth": -4.0})


func _tick_whale(w: Dictionary, delta: float) -> void:
	var n: Node3D = w["node"]
	w["ang"] = float(w["ang"]) + float(w["speed"]) * delta
	var a: float = w["ang"]
	var c: Vector3 = w["center"]
	var r: float = w["radius"]
	var p := c + Vector3(cos(a) * r, 0, sin(a) * r)
	var tangent := Vector3(-sin(a), 0, cos(a))
	w["t"] = float(w["t"]) - delta
	var target_depth := -4.5
	match str(w["state"]):
		"swim":
			if float(w["t"]) <= 0.0:
				w["state"] = "surface"
				w["t"] = 9.0
		"surface":
			target_depth = -0.9
			if float(w["t"]) < 7.5 and not bool(w.get("spouted", false)):
				(w["spout"] as CPUParticles3D).restart()
				w["spouted"] = true
				beach.call("sfx_at", "splash", p, 0.5)
			if float(w["t"]) <= 0.0:
				w["state"] = "dive"
				w["t"] = 3.5
				w["spouted"] = false
		"dive":
			target_depth = -6.0
			if float(w["t"]) <= 0.0:
				w["state"] = "swim"
				w["t"] = rng.randf_range(14, 30)
	w["depth"] = lerpf(float(w["depth"]), target_depth, clampf(delta * 0.6, 0, 1))
	var wave: float = beach.call("wave_height", p.x, p.z)
	p.y = wave + float(w["depth"])
	n.global_position = p
	n.look_at(p + tangent, Vector3.UP)
	n.rotate_object_local(Vector3.UP, PI)      # 模型头部朝 +Z
	# 下潜时低头、浮出时抬头
	var pitch := 0.0
	if str(w["state"]) == "dive":
		pitch = 0.35
	elif str(w["state"]) == "surface" and float(w["t"]) > 7.0:
		pitch = -0.15
	n.rotation.x = lerpf(n.rotation.x, pitch, clampf(delta * 2.0, 0, 1))
	# 尾巴上下甩；下潜时尾巴高高翘起
	var tail: Node3D = w["tail"]
	var ta := sin(Time.get_ticks_msec() / 1000.0 * 1.2 + a * 10.0) * 0.25
	if str(w["state"]) == "dive":
		ta -= 0.6 * clampf(float(w["t"]) / 3.5, 0, 1)
	tail.rotation.x = ta


# ================================================================ 鲨鱼 ====
func _make_shark(center: Vector3, radius: float) -> void:
	var n := Node3D.new()
	n.name = "Shark"
	add_child(n)
	var gray := _m(ArtStyle.sw("stone_dark"), 0.5)
	var white := _m(ArtStyle.sw("offwhite"), 0.6)
	_mesh(n, _sphere(0.55, 1.1, 12), gray, Vector3(0, 0, 0), Vector3.ZERO, Vector3(1.0, 0.8, 3.2))
	_mesh(n, _sphere(0.5, 1.0, 10), white, Vector3(0, -0.2, 0.2), Vector3.ZERO, Vector3(0.85, 0.5, 2.8))
	# 背鳍（露出水面的标志）
	var fin := _mesh(n, _box(Vector3(0.08, 0.9, 0.7)), gray, Vector3(0, 0.75, 0.1), Vector3(-0.35, 0, 0))
	fin.name = "Fin"
	for s in [-1, 1]:
		_mesh(n, _box(Vector3(0.9, 0.06, 0.4)), gray, Vector3(s * 0.6, -0.25, 0.4), Vector3(0, 0, s * -0.3))
	var tail := _mesh(n, _box(Vector3(0.08, 1.0, 0.5)), gray, Vector3(0, 0.15, -1.9), Vector3(0.3, 0, 0))
	tail.name = "Tail"
	sharks.append({"node": n, "center": center, "radius": radius, "ang": rng.randf() * TAU, "speed": rng.randf_range(0.25, 0.4), "follow": 0.0})


func _tick_shark(s: Dictionary, delta: float, boat_pos: Vector3) -> void:
	var n: Node3D = s["node"]
	var p: Vector3
	var fwd: Vector3
	# 游艇在 35 米内 → 跟随游艇（在船尾附近绕）
	var near := boat_pos != Vector3.INF and boat_pos.distance_to(n.global_position) < 35.0
	s["follow"] = move_toward(float(s["follow"]), 1.0 if near else 0.0, delta * 0.3)
	s["ang"] = float(s["ang"]) + float(s["speed"]) * delta * (1.0 + float(s["follow"]))
	var a: float = s["ang"]
	var c: Vector3 = s["center"]
	if float(s["follow"]) > 0.01 and boat_pos != Vector3.INF:
		c = c.lerp(Vector3(boat_pos.x, 0, boat_pos.z), float(s["follow"]))
	var r: float = lerpf(float(s["radius"]), 7.0, float(s["follow"]))
	p = c + Vector3(cos(a) * r, 0, sin(a) * r)
	fwd = Vector3(-sin(a), 0, cos(a))
	var wave: float = beach.call("wave_height", p.x, p.z)
	p.y = wave - 0.55
	n.global_position = n.global_position.lerp(p, clampf(delta * 3.0, 0, 1)) if n.global_position.distance_to(p) < 20.0 else p
	n.look_at(n.global_position + fwd, Vector3.UP)
	n.rotate_object_local(Vector3.UP, PI)
	var tail: Node3D = n.get_node("Tail")
	tail.rotation.y = sin(Time.get_ticks_msec() / 1000.0 * 5.0 + a) * 0.4


# ================================================================ 海豚 ====
func _make_dolphin(base: Vector3, i: int) -> void:
	var n := Node3D.new()
	n.name = "Dolphin"
	add_child(n)
	var body := _m(ArtStyle.sw("steel_blue").lightened(0.1), 0.35)
	_mesh(n, _sphere(0.4, 0.8, 12), body, Vector3.ZERO, Vector3.ZERO, Vector3(0.9, 0.9, 2.8))
	_mesh(n, _cone(0.12, 0.5, 6), body, Vector3(0, 0, 1.25), Vector3(PI / 2, 0, 0))            # 吻
	_mesh(n, _box(Vector3(0.06, 0.45, 0.4)), body, Vector3(0, 0.45, -0.1), Vector3(-0.4, 0, 0))  # 背鳍
	_mesh(n, _box(Vector3(0.8, 0.05, 0.3)), body, Vector3(0, 0, -1.2))                        # 尾
	dolphins.append({"node": n, "base": base + Vector3(i * 2.5, 0, i * 1.8), "phase": i * 0.35, "speed": 6.0, "dist": rng.randf() * 300.0})


func _tick_dolphin(d: Dictionary, delta: float, t: float) -> void:
	var n: Node3D = d["node"]
	# 沿着与海岸平行的长路线往返（z -180 ~ 180），跳跃周期 2.4 秒
	d["dist"] = fmod(float(d["dist"]) + float(d["speed"]) * delta, 720.0)
	var s: float = d["dist"]
	var going := s < 360.0
	var z := -180.0 + (s if going else 720.0 - s)
	var base: Vector3 = d["base"]
	var x := base.x + sin(s * 0.02) * 12.0
	var ph := fmod(t / 2.4 + float(d["phase"]), 1.0)
	var jump := sin(ph * PI) if ph < 0.55 else -0.4
	z += base.z - 40.0          # 每只海豚在队形里的前后错位
	var y: float = beach.call("wave_height", x, z) + jump * 2.2 - 0.6
	var prev := n.global_position
	n.global_position = Vector3(x, y, z)
	var v := n.global_position - prev
	if v.length() > 0.001:
		n.look_at(n.global_position + v, Vector3.UP)
		n.rotate_object_local(Vector3.UP, PI)
	# 入水那一刻溅水花
	if ph > 0.53 and ph < 0.53 + delta / 2.4 * 1.5:
		beach.call("splash", Vector3(x, 0.1, z), 0.6)


# ================================================================ 海龟 / 水母 ====
func _make_turtle(p: Vector3) -> void:
	var n := Node3D.new()
	n.name = "Turtle"
	add_child(n)
	var shell := _m(ArtStyle.sw("forest").darkened(0.1), 0.7)
	var skin := _m(ArtStyle.sw("sage"), 0.7)
	_mesh(n, _sphere(0.6, 0.5, 12), shell, Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.7, 1.2))
	_mesh(n, _sphere(0.18, 0.3, 8), skin, Vector3(0, 0, 0.75))
	var fl: Array = []
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			fl.append(_mesh(n, _box(Vector3(0.45, 0.05, 0.2)), skin, Vector3(sx * 0.55, -0.05, sz * 0.35)))
	n.global_position = p
	turtles.append({"node": n, "flip": fl, "dir": rng.randf() * TAU, "t": 0.0})


func _tick_turtle(tt: Dictionary, delta: float) -> void:
	var n: Node3D = tt["node"]
	tt["t"] = float(tt["t"]) + delta
	if rng.randf() < delta * 0.1:
		tt["dir"] = float(tt["dir"]) + rng.randf_range(-0.8, 0.8)
	var d := Vector3(sin(float(tt["dir"])), 0, cos(float(tt["dir"])))
	var p := n.global_position + d * 0.8 * delta
	# 保持在浅海（离岸 12 ~ 70 米）
	var sx: float = beach.shore_x
	if p.x < sx + 12 or p.x > sx + 70 or absf(p.z) > 190:
		# 掉头朝向海域中心，并把位置拉回边界内（避免在边界来回抖）
		tt["dir"] = atan2(sx + 40.0 - p.x, -p.z * 0.3)
		p.x = clampf(p.x, sx + 12.0, sx + 70.0)
		p.z = clampf(p.z, -190.0, 190.0)
	p.y = float(beach.call("wave_height", p.x, p.z)) - 1.3
	n.global_position = p
	n.rotation.y = float(tt["dir"])
	var k := sin(float(tt["t"]) * 2.2) * 0.5
	for i in (tt["flip"] as Array).size():
		(tt["flip"][i] as Node3D).rotation.y = k * (1 if i % 2 == 0 else -1)


func _make_jelly(p: Vector3) -> void:
	var n := Node3D.new()
	n.name = "Jelly"
	add_child(n)
	var col: Color = [ArtStyle.sw("pink"), ArtStyle.sw("purple"), ArtStyle.sw("cyan")][rng.randi() % 3]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 0.3
	m.roughness = 0.2
	var bell := SphereMesh.new()
	bell.radius = 0.35
	bell.height = 0.35
	bell.is_hemisphere = true
	_mesh(n, bell, m)
	for i in 5:
		var a := TAU * i / 5.0
		_mesh(n, _box(Vector3(0.02, 0.7, 0.02)), m, Vector3(cos(a) * 0.18, -0.35, sin(a) * 0.18))
	n.global_position = p
	_glow_mats.append(m)
	jellies.append({"node": n, "base": p, "phase": rng.randf() * TAU})


func _tick_jelly(j: Dictionary, t: float) -> void:
	var n: Node3D = j["node"]
	var ph := t * 1.3 + float(j["phase"])
	var pulse := 1.0 + sin(ph) * 0.12
	n.scale = Vector3(pulse, 2.0 - pulse, pulse)
	var b: Vector3 = j["base"]
	n.global_position = b + Vector3(sin(t * 0.1 + float(j["phase"])) * 3.0, maxf(0.0, sin(ph)) * 0.3, cos(t * 0.08 + float(j["phase"])) * 3.0)


# ================================================================ 鱼群 ====
func _make_fish_school(center: Vector3, count: int) -> void:
	_fish_center = center
	var mesh := _sphere(0.12, 0.2, 6)
	var mat := _m(ArtStyle.sw("gold"), 0.3)
	mat.metallic = 0.5
	mesh.material = mat
	_fish_mm = MultiMesh.new()
	_fish_mm.transform_format = MultiMesh.TRANSFORM_3D
	_fish_mm.mesh = mesh
	_fish_mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _fish_mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	for i in count:
		var p := center + Vector3(rng.randf_range(-4, 4), rng.randf_range(-1, 1), rng.randf_range(-4, 4))
		_fish.append({"p": p, "v": Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * 2.0})


func _tick_fish(delta: float, t: float) -> void:
	if _fish_mm == null:
		return
	# 鱼群中心沿一个大椭圆移动；每条鱼：趋向中心 + 与邻近方向对齐（用群体平均速度近似）+ 随机扰动
	var goal := _fish_center + Vector3(sin(t * 0.05) * 25.0, sin(t * 0.3) * 0.5, cos(t * 0.04) * 60.0)
	var avg_v := Vector3.ZERO
	for f in _fish:
		avg_v += f["v"]
	avg_v /= maxf(1.0, _fish.size())
	var boat: Vector3 = beach.call("boat_position")
	for i in _fish.size():
		var f: Dictionary = _fish[i]
		var p: Vector3 = f["p"]
		var v: Vector3 = f["v"]
		v += (goal - p).normalized() * 2.5 * delta
		v = v.lerp(avg_v, 0.8 * delta)
		v += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)) * 1.5 * delta
		# 船来了四散
		if boat != Vector3.INF and boat.distance_to(p) < 8.0:
			v += (p - boat).normalized() * 12.0 * delta
		v = v.limit_length(4.0)
		p += v * delta
		p.y = clampf(p.y, -3.0, -0.6)
		f["p"] = p
		f["v"] = v
		var b := Basis.looking_at(v.normalized() if v.length() > 0.01 else Vector3.FORWARD, Vector3.UP).scaled(Vector3(0.6, 0.8, 2.0))
		_fish_mm.set_instance_transform(i, Transform3D(b, p))


# ================================================================ 海鸥 ====
func _make_gull(center: Vector3) -> void:
	var n := Node3D.new()
	n.name = "Gull"
	add_child(n)
	var white := _m(ArtStyle.sw("white"), 0.7)
	var gray := _m(ArtStyle.sw("silver"), 0.7)
	_mesh(n, _sphere(0.16, 0.3, 8), white, Vector3.ZERO, Vector3.ZERO, Vector3(1, 1, 2.2))
	_mesh(n, _cone(0.04, 0.14, 5), _m(ArtStyle.sw("amber")), Vector3(0, 0.03, 0.4), Vector3(PI / 2, 0, 0))
	var wl := Node3D.new()
	var wr := Node3D.new()
	n.add_child(wl)
	n.add_child(wr)
	_mesh(wl, _box(Vector3(0.7, 0.03, 0.22)), gray, Vector3(-0.35, 0, 0))
	_mesh(wr, _box(Vector3(0.7, 0.03, 0.22)), gray, Vector3(0.35, 0, 0))
	gulls.append({"node": n, "wl": wl, "wr": wr, "center": center, "radius": rng.randf_range(8, 22), "ang": rng.randf() * TAU,
		"h": rng.randf_range(9, 18), "state": "fly", "t": rng.randf_range(10, 30), "land": Vector3.ZERO})


func _tick_gull(g: Dictionary, delta: float, t: float) -> void:
	var n: Node3D = g["node"]
	g["t"] = float(g["t"]) - delta
	var wl: Node3D = g["wl"]
	var wr: Node3D = g["wr"]
	match str(g["state"]):
		"fly":
			g["ang"] = float(g["ang"]) + delta * 0.35
			var a: float = g["ang"]
			var c: Vector3 = g["center"]
			var p := c + Vector3(cos(a) * float(g["radius"]), float(g["h"]) + sin(t * 0.7 + a) * 1.2, sin(a) * float(g["radius"]))
			n.global_position = p
			n.look_at(p + Vector3(-sin(a), 0, cos(a)), Vector3.UP)
			n.rotate_object_local(Vector3.UP, PI)
			n.rotation.z = -0.35
			var flap := sin(t * 7.0 + a * 3.0) * 0.6 if fmod(t + a, 4.0) < 2.2 else 0.15   # 扇几下再滑翔
			wl.rotation.z = flap
			wr.rotation.z = -flap
			if float(g["t"]) <= 0.0:
				g["state"] = "land"
				g["land"] = Vector3(beach.shore_x - rng.randf_range(4, 25), 0.1, n.global_position.z + rng.randf_range(-10, 10))
		"land":
			var tgt: Vector3 = g["land"]
			n.global_position = n.global_position.move_toward(tgt, delta * 7.0)
			n.rotation.z = 0.0
			wl.rotation.z = sin(t * 10.0) * 0.5
			wr.rotation.z = -wl.rotation.z
			if n.global_position.distance_to(tgt) < 0.1:
				g["state"] = "ground"
				g["t"] = rng.randf_range(6, 16)
		"ground":
			wl.rotation.z = 0.0
			wr.rotation.z = 0.0
			# 小跳步 + 啄地
			n.rotation.x = 0.4 if fmod(t * 1.5 + float(g["ang"]), 3.0) < 0.3 else 0.0
			var pl: Vector3 = beach.call("player_position")
			if float(g["t"]) <= 0.0 or (pl != Vector3.INF and pl.distance_to(n.global_position) < 4.0):
				g["state"] = "fly"
				g["t"] = rng.randf_range(15, 35)
				g["center"] = n.global_position
				if pl != Vector3.INF and (pl as Vector3).distance_to(n.global_position) < 4.0:
					beach.call("sfx_at", "chirp", n.global_position, 0.6)


# ================================================================ 螃蟹 / 海星 / 贝壳 ====
func _make_crab(p: Vector3) -> void:
	var n := Node3D.new()
	n.name = "Crab"
	add_child(n)
	var red := _m(ArtStyle.sw("coral"), 0.6)
	_mesh(n, _sphere(0.16, 0.14, 8), red, Vector3(0, 0.08, 0), Vector3.ZERO, Vector3(1.4, 1, 1))
	for s in [-1, 1]:
		_mesh(n, _sphere(0.06, 0.08, 6), red, Vector3(s * 0.2, 0.1, 0.12))
		for k in 3:
			_mesh(n, _box(Vector3(0.14, 0.02, 0.02)), red, Vector3(s * 0.2, 0.04, -0.06 + k * 0.06), Vector3(0, 0, s * 0.4))
	n.global_position = p
	crabs.append({"node": n, "x0": p.x, "z0": p.z, "phase": rng.randf() * TAU, "dir": 1.0})


func _tick_crab(c: Dictionary, delta: float, t: float) -> void:
	var n: Node3D = c["node"]
	# 横着来回爬（沿 z），偶尔停下；玩家靠近 → 飞快横跑躲开
	var pl: Vector3 = beach.call("player_position")
	var flee: bool = pl != Vector3.INF and pl.distance_to(n.global_position) < 3.0
	var sp := 2.8 if flee else (0.6 if sin(t * 0.5 + float(c["phase"])) > 0.0 else 0.0)
	var p := n.global_position
	p.z += float(c["dir"]) * sp * delta
	if absf(p.z - float(c["z0"])) > 6.0:
		c["dir"] = -float(c["dir"])
	n.global_position = p
	n.rotation.y = PI / 2
	n.position.y = 0.08 + absf(sin(t * 18.0)) * 0.02 * (1.0 if sp > 0 else 0.0)


func _make_starfish_shells(count: int) -> void:
	var star := _m(ArtStyle.sw("orange"), 0.8)
	var star2 := _m(ArtStyle.sw("coral"), 0.8)
	var shell := _m(ArtStyle.sw("cream"), 0.5)
	for i in count:
		var p := Vector3(beach.shore_x - rng.randf_range(0.5, 14.0), 0.06, rng.randf_range(-190, 190))
		var n := Node3D.new()
		add_child(n)
		n.global_position = p
		n.rotation.y = rng.randf() * TAU
		if i % 3 != 2:
			# 海星：5 个扁平锥臂
			var m := star if i % 2 == 0 else star2
			for k in 5:
				var a := TAU * k / 5.0
				var arm := _mesh(n, _box(Vector3(0.07, 0.03, 0.2)), m, Vector3(sin(a) * 0.1, 0, cos(a) * 0.1), Vector3(0, a, 0))
				arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.set_meta("pick", "starfish")
		else:
			var s := _mesh(n, _sphere(0.08, 0.06, 8), shell, Vector3.ZERO, Vector3.ZERO, Vector3(1, 0.6, 1.3))
			s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.set_meta("pick", "shell")
		beach.call("register_pick", n)


# ================================================================ 每帧 ====
func tick(delta: float, n_val: float) -> void:
	night = n_val
	var t := Time.get_ticks_msec() / 1000.0
	var boat: Vector3 = beach.call("boat_position")
	for w in whales:
		_tick_whale(w, delta)
	for s in sharks:
		_tick_shark(s, delta, boat)
	for d in dolphins:
		_tick_dolphin(d, delta, t)
	for tt in turtles:
		_tick_turtle(tt, delta)
	for j in jellies:
		_tick_jelly(j, t)
	for g in gulls:
		_tick_gull(g, delta, t)
	for c in crabs:
		_tick_crab(c, delta, t)
	_tick_fish(delta, t)
	for m in _glow_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = 0.3 + night * 2.5
