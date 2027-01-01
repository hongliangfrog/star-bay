extends Node3D
## 城市地形与地标：星湾河（河道 + 水面 + 堤岸 + 滨河步道 + 栏杆）、可攀登的山丘（带步道和观景台）、西郊湖泊、
## 星湾大桥（双塔斜拉桥，可通行）、石拱步行桥、钟楼（时间同步）、摩天轮（旋转）、电视塔、灯塔（旋转光束）、城门拱门。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const WATER_SHADER := preload("res://shaders/water.gdshader")

const RIVER_Z := 222.0       # 河道中心线（城市南侧）
const RIVER_W := 44.0        # 水面宽
const RIVER_DEPTH := 3.2
const BANK_W := 8.0          # 堤岸 + 步道宽

var tree_points: Array = []  # 交给 TownBuilder 统一种树
var _clock_hands: Array = []
var _wheel: Node3D
var _beam: Node3D
var _night_mats: Array = []  # 夜间发光的材质
var _rng := RandomNumberGenerator.new()
var _span := 560.0


static func _m(c: Color, rough := 0.8, metal := 0.0, emit := 0.0) -> StandardMaterial3D:
	var x := StandardMaterial3D.new()
	x.albedo_color = c
	x.roughness = rough
	x.metallic = metal
	if emit > 0:
		x.emission_enabled = true
		x.emission = c
		x.emission_energy_multiplier = emit
	return x


func _box(p: Node3D, size: Vector3, pos: Vector3, m: Material, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	return mi


func _cyl(p: Node3D, rt: float, rb: float, h: float, pos: Vector3, m: Material, seg := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = seg
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _solid(p: Node3D, size: Vector3, pos: Vector3, rot := Vector3.ZERO) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	b.position = pos
	b.rotation = rot
	p.add_child(b)


func _label(p: Node3D, text: String, pos: Vector3, size := 96, col := Color.WHITE, billboard := false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UITheme.font(900)
	l.font_size = size
	l.pixel_size = 0.03
	l.modulate = col
	l.outline_size = 16
	l.outline_modulate = ArtStyle.sw("deep_navy", 0.8)
	l.position = pos
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	p.add_child(l)
	return l


func build(map: Dictionary, quality: int) -> void:
	_rng.seed = 20260928
	_span = float(map.get("size", 400)) + 160.0
	tree_points.clear()
	_build_river()
	_build_hills(quality)
	_build_lake()
	_build_bridge()
	_build_arch_bridge()
	_build_clock_tower()
	_build_ferris_wheel()
	_build_tv_tower()
	_build_lighthouse()
	_build_gate()


# ================================================================ 河流 ====
func _build_river() -> void:
	var root := Node3D.new()
	root.name = "River"
	add_child(root)
	var len_ := _span + 400.0
	var z0 := RIVER_Z - RIVER_W / 2
	var z1 := RIVER_Z + RIVER_W / 2
	# 河床（带碰撞：掉下去能走回来）
	_box(root, Vector3(len_, 0.4, RIVER_W + 2), Vector3(0, -RIVER_DEPTH - 0.2, RIVER_Z), _m(ArtStyle.sw("moss"), 1.0), false)
	_solid(root, Vector3(len_, 0.4, RIVER_W + 2), Vector3(0, -RIVER_DEPTH - 0.2, RIVER_Z))
	# 水面
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(len_, RIVER_W)
	pm.subdivide_width = 32
	pm.subdivide_depth = 4
	water.mesh = pm
	var wm := ShaderMaterial.new()
	wm.shader = WATER_SHADER
	water.material_override = wm
	water.position = Vector3(0, -0.9, RIVER_Z)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(water)
	# 堤岸：石砌斜墙 + 顶部步道 + 栏杆
	var stone := _m(ArtStyle.sw("gray"), 0.9)
	var walk := _m(ArtStyle.sw("sand"), 0.9)
	var rail := _m(ArtStyle.sw("charcoal"), 0.4, 0.6)
	for side in [-1, 1]:
		var zb: float = z0 if side < 0 else z1
		_box(root, Vector3(len_, RIVER_DEPTH + 0.3, 1.2), Vector3(0, -RIVER_DEPTH / 2 + 0.1, zb - side * 0.6), stone)
		_solid(root, Vector3(len_, RIVER_DEPTH + 0.3, 1.2), Vector3(0, -RIVER_DEPTH / 2 + 0.1, zb - side * 0.6))
		# 步道
		var wz: float = zb - side * (1.2 + BANK_W / 2)
		_box(root, Vector3(len_, 0.25, BANK_W), Vector3(0, 0.1, wz + side * 0), walk, false)
		# 栏杆：立柱 MultiMesh + 扶手
		var posts := MultiMesh.new()
		posts.transform_format = MultiMesh.TRANSFORM_3D
		var pmh := BoxMesh.new()
		pmh.size = Vector3(0.12, 1.0, 0.12)
		posts.mesh = pmh
		var n := int(len_ / 3.0)
		posts.instance_count = n
		for i in n:
			posts.set_instance_transform(i, Transform3D(Basis(), Vector3(-len_ / 2 + i * 3.0, 0.7, zb - side * 0.2)))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = posts
		mmi.material_override = rail
		root.add_child(mmi)
		_box(root, Vector3(len_, 0.08, 0.1), Vector3(0, 1.2, zb - side * 0.2), rail, false)
		# 柳树与路灯（步道外侧）
		var x := -len_ / 2 + 10.0
		while x < len_ / 2:
			if absf(x) > 16 and absf(x - 120) > 10:
				tree_points.append(Vector3(x + _rng.randf_range(-2, 2), 0.2, wz - side * (BANK_W / 2 - 1.0)))
			x += 18.0
	# 南岸地面（城市地面只到 +280，南岸延伸出去）
	var south := MeshInstance3D.new()
	var sp := PlaneMesh.new()
	sp.size = Vector2(len_, 400)
	south.mesh = sp
	south.material_override = _m(Palette.GRASS_DARK, 1.0)
	south.position = Vector3(0, -0.05, z1 + 200 + BANK_W)
	south.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(south)
	# 河上的小船
	for i in 5:
		var boat := Node3D.new()
		boat.position = Vector3(_rng.randf_range(-250, 250), -0.8, RIVER_Z + _rng.randf_range(-12, 12))
		boat.rotation.y = _rng.randf() * TAU
		_box(boat, Vector3(1.6, 0.5, 4.2), Vector3(0, 0.1, 0), _m(ArtStyle.sw("offwhite")))
		_box(boat, Vector3(1.2, 0.8, 1.4), Vector3(0, 0.7, -0.4), _m([ArtStyle.sw("red"), ArtStyle.sw("blue"), ArtStyle.sw("amber")][i % 3]))
		root.add_child(boat)


# ================================================================ 山丘 ====
func _build_hills(quality: int) -> void:
	var root := Node3D.new()
	root.name = "Hills"
	add_child(root)
	var hills := [
		[Vector3(310, 0, -250), 95.0, 34.0, true],    # 东北主峰（观景台）
		[Vector3(215, 0, -300), 60.0, 20.0, false],
		[Vector3(-300, 0, -270), 80.0, 26.0, false],   # 西北
		[Vector3(-360, 0, -150), 55.0, 16.0, false],
	]
	var grass := _m(ArtStyle.sw("leaf"), 1.0)
	var rock := _m(ArtStyle.sw("gray"), 0.95)
	for h in hills:
		var c: Vector3 = h[0]
		var r: float = h[1]
		var ht: float = h[2]
		# 分层台地堆叠出缓坡（每层都有碰撞，可以走上去）
		var layers := 8
		for i in layers:
			var t := float(i) / layers
			var rr := r * (1.0 - t * 0.92)
			var hh := ht / layers
			var y := hh * i
			var mi := _cyl(root, rr * 0.93, rr, hh + 0.05, c + Vector3(0, y + hh / 2, 0), grass if i < layers - 1 or not h[3] else rock, 28)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			var body := StaticBody3D.new()
			body.collision_layer = 1
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = rr * 0.96
			cyl.height = hh
			cs.shape = cyl
			body.add_child(cs)
			body.position = c + Vector3(0, y + hh / 2, 0)
			root.add_child(body)
			# 松树
			if i < layers - 2:
				for k in int((6 + i) * (0.6 + quality * 0.2)):
					var a := _rng.randf() * TAU
					var d := rr * _rng.randf_range(0.82, 0.95)
					tree_points.append(c + Vector3(cos(a) * d, y + hh, sin(a) * d))
		# 登山步道（螺旋木栈道 = 一串斜坡板）
		var steps := 36
		var wood := _m(ArtStyle.sw("wood"), 0.8)
		for s in steps:
			var t := float(s) / steps
			var a := t * TAU * 1.2 + 0.4
			var rr := r * (1.0 - t * 0.9) * 0.98
			var y := ht * t
			var p := c + Vector3(cos(a) * rr, y + 0.2, sin(a) * rr)
			var plank := _box(root, Vector3(3.0, 0.2, 5.0), p, wood, false)
			plank.rotation.y = -a
		if h[3]:
			_observation_deck(root, c + Vector3(0, ht, 0))


func _observation_deck(root: Node3D, top: Vector3) -> void:
	var n := Node3D.new()
	n.position = top
	root.add_child(n)
	var wood := _m(ArtStyle.sw("wood"), 0.8)
	_cyl(n, 7.0, 7.0, 0.4, Vector3(0, 0.2, 0), wood, 24)
	_solid(n, Vector3(13, 0.4, 13), Vector3(0, 0.2, 0))
	for i in 12:
		var a := TAU * i / 12
		_box(n, Vector3(0.15, 1.1, 0.15), Vector3(cos(a) * 6.8, 0.95, sin(a) * 6.8), _m(ArtStyle.sw("cocoa")))
	# 亭子
	for i in 4:
		var a := TAU * i / 4 + PI / 4
		_box(n, Vector3(0.3, 3.2, 0.3), Vector3(cos(a) * 2.4, 2.0, sin(a) * 2.4), wood)
	var roof := _cyl(n, 0.2, 3.8, 1.6, Vector3(0, 4.3, 0), _m(ArtStyle.sw("brick")), 4)
	roof.rotation.y = PI / 4
	# 望远镜
	var tel := Node3D.new()
	tel.position = Vector3(4.5, 0.4, 0)
	n.add_child(tel)
	_cyl(tel, 0.05, 0.05, 1.1, Vector3(0, 0.55, 0), _m(Palette.GOLD, 0.3, 0.8))
	var tube := _cyl(tel, 0.12, 0.16, 0.9, Vector3(0.2, 1.2, 0), _m(Palette.GOLD, 0.3, 0.8))
	tube.rotation.z = PI / 2.4
	_label(n, "星湾观景台", Vector3(0, 6.2, 0), 80, Palette.GOLD, true)


# ================================================================ 湖 ====
func _build_lake() -> void:
	var root := Node3D.new()
	root.name = "Lake"
	add_child(root)
	var c := Vector3(-345, 0, 60)
	var lake := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 42
	cm.bottom_radius = 42
	cm.height = 0.2
	cm.radial_segments = 48
	lake.mesh = cm
	var wm := ShaderMaterial.new()
	wm.shader = WATER_SHADER
	lake.material_override = wm
	lake.position = c + Vector3(0, 0.06, 0)
	lake.scale = Vector3(1.0, 1.0, 1.5)
	root.add_child(lake)
	_cyl(root, 43.5, 44.0, 0.18, c + Vector3(0, 0.02, 0), _m(ArtStyle.sw("blush")), 48).scale = Vector3(1, 1, 1.5)
	# 木栈道
	var wood := _m(ArtStyle.sw("wood"), 0.8)
	_box(root, Vector3(3.0, 0.3, 36.0), c + Vector3(24, 0.3, 0), wood)
	_box(root, Vector3(14.0, 0.3, 3.0), c + Vector3(17, 0.3, 18), wood)
	# 小船
	for i in 3:
		var boat := Node3D.new()
		boat.position = c + Vector3(_rng.randf_range(-20, 10), 0.2, _rng.randf_range(-35, 35))
		boat.rotation.y = _rng.randf() * TAU
		_box(boat, Vector3(1.4, 0.4, 3.2), Vector3(0, 0.1, 0), _m(ArtStyle.sw("offwhite")))
		_cyl(boat, 1.1, 1.1, 0.05, Vector3(0, 1.4, 0), _m([ArtStyle.sw("pink"), ArtStyle.sw("blue"), ArtStyle.sw("gold")][i]), 6)
		_cyl(boat, 0.04, 0.04, 1.4, Vector3(0, 0.7, 0), _m(ArtStyle.sw("mist")))
		root.add_child(boat)
	for i in 30:
		var a := _rng.randf() * TAU
		tree_points.append(c + Vector3(cos(a) * _rng.randf_range(48, 62), 0, sin(a) * _rng.randf_range(48, 62) * 1.5))


# ================================================================ 星湾大桥 ====
func _build_bridge() -> void:
	var root := Node3D.new()
	root.name = "StarBayBridge"
	add_child(root)
	var x := 0.0
	var span_z := RIVER_W + 2 * BANK_W + 30.0
	var deck_y := 3.0
	var z0 := RIVER_Z - span_z / 2
	var z1 := RIVER_Z + span_z / 2
	var concrete := _m(ArtStyle.sw("silver"), 0.8)
	var asphalt := _m(Palette.ROAD, 0.9)
	var white := _m(ArtStyle.sw("white"), 0.5)
	# 引桥斜坡（两端）+ 桥面
	var ramp_l := 22.0
	for s in [-1, 1]:
		var zc: float = (z0 - ramp_l / 2) if s < 0 else (z1 + ramp_l / 2)
		var ramp := _box(root, Vector3(18, 0.6, ramp_l + 1), Vector3(x, deck_y / 2 - 0.2, zc), asphalt)
		var ang: float = atan2(deck_y, ramp_l) * (-s)
		ramp.rotation.x = ang
		_solid(root, Vector3(18, 0.6, ramp_l + 1), Vector3(x, deck_y / 2 - 0.2, zc), Vector3(ang, 0, 0))
	_box(root, Vector3(18, 0.8, span_z), Vector3(x, deck_y, RIVER_Z), concrete)
	_box(root, Vector3(16, 0.1, span_z), Vector3(x, deck_y + 0.42, RIVER_Z), asphalt, false)
	_solid(root, Vector3(18, 0.8, span_z), Vector3(x, deck_y, RIVER_Z))
	# 车道线与护栏
	var zz := z0 + 2
	while zz < z1 - 2:
		_box(root, Vector3(0.2, 0.02, 2.4), Vector3(x, deck_y + 0.48, zz), _m(Palette.LANE, 0.6), false)
		zz += 6
	for s in [-1, 1]:
		_box(root, Vector3(0.3, 1.1, span_z), Vector3(x + s * 8.8, deck_y + 0.95, RIVER_Z), white)
		_solid(root, Vector3(0.3, 1.4, span_z), Vector3(x + s * 8.8, deck_y + 1.1, RIVER_Z))
	# 桥墩
	for zp in [RIVER_Z - 10, RIVER_Z + 10]:
		_box(root, Vector3(14, RIVER_DEPTH + deck_y, 3), Vector3(x, (deck_y - RIVER_DEPTH) / 2 - 0.4, zp), concrete)
	# 双塔（H 型）+ 斜拉索
	var tower_h := 38.0
	var towers := [RIVER_Z - 16, RIVER_Z + 16]
	var cable_m := _m(ArtStyle.sw("white"), 0.3, 0.6)
	var glow := _m(ArtStyle.sw("cyan"), 0.4, 0.0, 2.5)
	_night_mats.append(glow)
	for tz in towers:
		for s in [-1, 1]:
			_box(root, Vector3(1.6, tower_h, 2.2), Vector3(x + s * 9.6, deck_y + tower_h / 2 - 1, tz), concrete)
			_box(root, Vector3(0.3, tower_h - 4, 0.3), Vector3(x + s * 9.6, deck_y + tower_h / 2, tz - 1.15), glow, false)
		_box(root, Vector3(20.8, 2.0, 2.0), Vector3(x, deck_y + tower_h - 3, tz), concrete)
		_box(root, Vector3(20.8, 1.4, 1.6), Vector3(x, deck_y + tower_h * 0.45, tz), concrete)
		# 斜拉索：塔顶 → 桥面两侧的扇形
		for s in [-1, 1]:
			for k in 8:
				for dir in [-1, 1]:
					var top := Vector3(x + s * 9.6, deck_y + tower_h - 4 - k * 0.8, tz)
					var bot := Vector3(x + s * 8.6, deck_y + 0.6, tz + dir * (4 + k * 2.6))
					_cable(root, top, bot, cable_m)
	# 桥头灯柱
	for s in [-1, 1]:
		for zp in [z0 + 1, RIVER_Z, z1 - 1]:
			_cyl(root, 0.12, 0.16, 5.0, Vector3(x + s * 8.8, deck_y + 3.0, zp), _m(ArtStyle.sw("charcoal"), 0.4, 0.6), 8)
			var bulb := _cyl(root, 0.3, 0.3, 0.3, Vector3(x + s * 8.8, deck_y + 5.6, zp), _m(ArtStyle.sw("lamp_warm"), 0.5, 0.0, 3.0), 8)
			_night_mats.append(bulb.material_override)
	_label(root, "星 湾 大 桥", Vector3(x, deck_y + tower_h + 1.5, towers[0]), 120, Palette.GOLD)
	# 南岸的连接道路
	_box(root, Vector3(14, 0.1, 60), Vector3(x, 0.05, z1 + ramp_l + 30), asphalt, false)


func _cable(p: Node3D, a: Vector3, b: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.06
	cm.height = a.distance_to(b)
	cm.radial_segments = 4
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	mi.position = (a + b) / 2
	var up := (a - b).normalized()
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	mi.basis = Basis(side, up, side.cross(up).normalized() * -1)


# ================================================================ 石拱桥 ====
func _build_arch_bridge() -> void:
	var root := Node3D.new()
	root.name = "ArchBridge"
	add_child(root)
	var x := -150.0
	var stone := _m(ArtStyle.sw("blush"), 0.9)
	var span := RIVER_W + 6
	var n := 20
	var rise := 5.0
	for i in n:
		var t0 := float(i) / n
		var t1 := float(i + 1) / n
		var z_a := RIVER_Z - span / 2 + t0 * span
		var z_b := RIVER_Z - span / 2 + t1 * span
		var y_a := sin(t0 * PI) * rise
		var y_b := sin(t1 * PI) * rise
		var seg_len := Vector2(z_b - z_a, y_b - y_a).length()
		var ang := atan2(y_b - y_a, z_b - z_a)
		var c := Vector3(x, (y_a + y_b) / 2 + 0.3, (z_a + z_b) / 2)
		var seg := _box(root, Vector3(5.0, 0.6, seg_len + 0.1), c, stone)
		seg.rotation.x = -ang
		_solid(root, Vector3(5.0, 0.6, seg_len + 0.1), c, Vector3(-ang, 0, 0))
		for s in [-1, 1]:
			var r := _box(root, Vector3(0.4, 0.9, seg_len + 0.1), c + Vector3(s * 2.3, 0.7, 0), stone)
			r.rotation.x = -ang
		# 灯笼
		if i % 4 == 2:
			for s in [-1, 1]:
				var lan := _cyl(root, 0.25, 0.25, 0.5, c + Vector3(s * 2.3, 1.6, 0), _m(ArtStyle.sw("signal_red"), 0.6, 0.0, 2.0), 8)
				_night_mats.append(lan.material_override)
	# 拱洞下方的拱圈
	for i in 12:
		var a := PI * (i + 0.5) / 12
		var r := span / 2 - 4
		_box(root, Vector3(5.2, 1.0, 1.6), Vector3(x, -1.5 + sin(a) * (rise + 1.0) - 1.0, RIVER_Z - cos(a) * r), stone)


# ================================================================ 钟楼 ====
func _build_clock_tower() -> void:
	var root := Node3D.new()
	root.name = "ClockTower"
	add_child(root)
	root.position = Vector3(-6, 0, -76)
	var brick := _m(ArtStyle.sw("wood_light"), 0.9)
	var trim := _m(ArtStyle.sw("paper"), 0.7)
	_box(root, Vector3(6, 26, 6), Vector3(0, 13, 0), brick)
	_solid(root, Vector3(6, 26, 6), Vector3(0, 13, 0))
	for y in [6.0, 13.0, 20.0]:
		_box(root, Vector3(6.5, 0.5, 6.5), Vector3(0, y, 0), trim)
	_box(root, Vector3(7, 4, 7), Vector3(0, 28, 0), trim)
	var spire := _cyl(root, 0.1, 5.0, 8, Vector3(0, 34, 0), _m(ArtStyle.sw("roof_slate"), 0.6, 0.3), 4)
	spire.rotation.y = PI / 4
	_cyl(root, 0.05, 0.05, 3, Vector3(0, 39.5, 0), _m(Palette.GOLD, 0.3, 0.9))
	# 四面钟盘
	for i in 4:
		var face := Node3D.new()
		face.rotation.y = PI / 2 * i
		root.add_child(face)
		var dial := _cyl(face, 2.3, 2.3, 0.2, Vector3(0, 28, 3.55), _m(ArtStyle.sw("offwhite"), 0.5, 0.0, 0.3), 32)
		dial.rotation.x = PI / 2
		_night_mats.append(dial.material_override)
		for k in 12:
			var a := TAU * k / 12
			_box(face, Vector3(0.12, 0.35, 0.05), Vector3(sin(a) * 1.95, 28 + cos(a) * 1.95, 3.68), _m(ArtStyle.sw("ink")), false)
		var hp := Node3D.new()
		hp.position = Vector3(0, 28, 3.72)
		face.add_child(hp)
		_box(hp, Vector3(0.18, 1.2, 0.05), Vector3(0, 0.5, 0), _m(ArtStyle.sw("ink")), false)
		var mp := Node3D.new()
		mp.position = Vector3(0, 28, 3.76)
		face.add_child(mp)
		_box(mp, Vector3(0.1, 1.8, 0.05), Vector3(0, 0.8, 0), _m(ArtStyle.sw("ink")), false)
		_clock_hands.append([hp, mp])


# ================================================================ 摩天轮 ====
func _build_ferris_wheel() -> void:
	var root := Node3D.new()
	root.name = "FerrisWheel"
	add_child(root)
	root.position = Vector3(120, 0, RIVER_Z - RIVER_W / 2 - BANK_W - 20)
	var steel := _m(ArtStyle.sw("mist"), 0.3, 0.7)
	var r := 22.0
	var hub_y := r + 4.0
	for s in [-1, 1]:
		for k in [-1, 1]:
			var leg := _box(root, Vector3(0.8, hub_y + 2, 0.8), Vector3(s * 1.8, hub_y / 2, k * 7.5), steel)
			leg.rotation.x = -k * 0.28
	_box(root, Vector3(10, 0.6, 18), Vector3(0, 0.3, 0), _m(ArtStyle.sw("silver")))
	_wheel = Node3D.new()
	_wheel.position = Vector3(0, hub_y, 0)
	root.add_child(_wheel)
	var hub := _cyl(_wheel, 1.2, 1.2, 4.2, Vector3.ZERO, steel, 16)
	hub.rotation.z = PI / 2
	var n := 16
	var rim_glow := _m(ArtStyle.sw("pink"), 0.4, 0.0, 2.2)
	_night_mats.append(rim_glow)
	for i in n:
		var a := TAU * i / n
		for s in [-1, 1]:
			var spoke := _box(_wheel, Vector3(0.25, r, 0.25), Vector3(s * 1.8, sin(a) * r / 2, cos(a) * r / 2), steel, false)
			spoke.rotation.x = -a
			var a2 := TAU * (i + 1) / n
			var p1 := Vector3(s * 1.8, sin(a) * r, cos(a) * r)
			var p2 := Vector3(s * 1.8, sin(a2) * r, cos(a2) * r)
			var rim := _box(_wheel, Vector3(0.35, 0.35, p1.distance_to(p2) + 0.1), (p1 + p2) / 2, rim_glow, false)
			rim.rotation.x = -(a + a2) / 2 + PI / 2
		# 吊舱：挂在轮缘上，由 _process 保持竖直
		var cab := Node3D.new()
		cab.position = Vector3(0, sin(a) * r, cos(a) * r)
		_wheel.add_child(cab)
		var col := Color.from_hsv(float(i) / n, 0.55, 0.95)
		_box(cab, Vector3(2.2, 1.8, 2.0), Vector3(0, -1.4, 0), _m(col, 0.5), false)
		_box(cab, Vector3(2.3, 0.3, 2.1), Vector3(0, -0.4, 0), _m(col.darkened(0.3), 0.5), false)
		cab.set_meta("cab", true)
	_label(root, "星湾之眼", Vector3(0, 3.2, 9.5), 80, Palette.LOVE)


# ================================================================ 电视塔 ====
func _build_tv_tower() -> void:
	var root := Node3D.new()
	root.name = "TVTower"
	add_child(root)
	root.position = Vector3(245, 0, 20)
	var m := _m(ArtStyle.sw("mist"), 0.4, 0.3)
	_cyl(root, 1.4, 3.2, 70, Vector3(0, 35, 0), m, 12)
	_solid(root, Vector3(5, 70, 5), Vector3(0, 35, 0))
	for s in 3:
		var a := TAU * s / 3
		var leg := _box(root, Vector3(1.2, 26, 1.2), Vector3(cos(a) * 5, 12, sin(a) * 5), m)
		leg.rotation = Vector3(sin(a) * 0.3, 0, -cos(a) * 0.3)
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 7
	sm.height = 12
	ball.mesh = sm
	ball.material_override = _m(ArtStyle.sw("pink"), 0.25, 0.3)
	ball.position = Vector3(0, 58, 0)
	root.add_child(ball)
	var ring := _cyl(root, 7.6, 7.6, 1.0, Vector3(0, 58, 0), _m(ArtStyle.sw("cyan"), 0.4, 0.0, 2.2), 32)
	_night_mats.append(ring.material_override)
	_cyl(root, 0.3, 0.8, 18, Vector3(0, 79, 0), m, 8)
	var beacon := _cyl(root, 0.5, 0.5, 0.6, Vector3(0, 88.5, 0), _m(ArtStyle.sw("signal_red"), 0.3, 0.0, 4.0), 8)
	_night_mats.append(beacon.material_override)


# ================================================================ 灯塔 ====
func _build_lighthouse() -> void:
	var root := Node3D.new()
	root.name = "Lighthouse"
	add_child(root)
	root.position = Vector3(292, 0, RIVER_Z)
	_cyl(root, 9, 10, 2, Vector3(0, -1, 0), _m(ArtStyle.sw("gray"), 0.95), 16)
	for i in 6:
		_cyl(root, 2.8 - i * 0.18, 3.0 - i * 0.18, 3.0, Vector3(0, 1.5 + i * 3.0, 0),
			_m(ArtStyle.sw("signal_red") if i % 2 == 0 else ArtStyle.sw("white"), 0.6), 16)
	_solid(root, Vector3(5, 18, 5), Vector3(0, 9, 0))
	_cyl(root, 2.4, 2.4, 0.4, Vector3(0, 18.2, 0), _m(ArtStyle.sw("graphite"), 0.4, 0.6), 16)
	var lamp := _cyl(root, 1.4, 1.4, 2.0, Vector3(0, 19.4, 0), _m(ArtStyle.sw("lamp_soft"), 0.2, 0.0, 3.5), 12)
	_night_mats.append(lamp.material_override)
	_cyl(root, 0.2, 2.0, 1.6, Vector3(0, 21.2, 0), _m(ArtStyle.sw("graphite"), 0.4, 0.6), 12)
	_beam = Node3D.new()
	_beam.position = Vector3(0, 19.4, 0)
	root.add_child(_beam)
	var bm := StandardMaterial3D.new()
	bm.albedo_color = ArtStyle.sw("lamp_soft", 0.18)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := _cyl(_beam, 0.6, 5.0, 70, Vector3(0, 0, 35), bm, 12)
	beam.rotation.x = PI / 2
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ================================================================ 城门 ====
func _build_gate() -> void:
	var root := Node3D.new()
	root.name = "Gate"
	add_child(root)
	root.position = Vector3(0, 0, -178)
	var m := _m(ArtStyle.sw("paper"), 0.6)
	for s in [-1, 1]:
		_box(root, Vector3(2.2, 12, 2.2), Vector3(s * 11, 6, 0), m)
		_solid(root, Vector3(2.2, 12, 2.2), Vector3(s * 11, 6, 0))
		_box(root, Vector3(3.0, 0.8, 3.0), Vector3(s * 11, 12.2, 0), _m(Palette.GOLD, 0.4, 0.6))
	_box(root, Vector3(26, 2.4, 1.6), Vector3(0, 11, 0), m)
	var glow := _m(ArtStyle.sw("cyan"), 0.4, 0.0, 2.0)
	_night_mats.append(glow)
	_box(root, Vector3(24, 0.2, 1.7), Vector3(0, 9.8, 0), glow, false)
	var l := _label(root, "欢 迎 来 到 星 湾 镇", Vector3(0, 11, 0.85), 110, Color.WHITE)
	l.rotation.y = PI
	var l2 := _label(root, "STARBAY", Vector3(0, 11, -0.85), 110, Palette.GOLD)
	l2.rotation.y = 0


# ================================================================ 每帧 ====
func update(delta: float, hour: float, night: float) -> void:
	# 钟楼指针与游戏时间同步
	for pair in _clock_hands:
		(pair[0] as Node3D).rotation.z = -TAU * fmod(hour, 12.0) / 12.0
		(pair[1] as Node3D).rotation.z = -TAU * fmod(hour * 60.0, 60.0) / 60.0
	if _wheel:
		_wheel.rotation.x += delta * 0.05
		for c in _wheel.get_children():
			if c.has_meta("cab"):
				(c as Node3D).rotation.x = -_wheel.rotation.x
	if _beam:
		_beam.rotation.y += delta * 0.9
		_beam.visible = night > 0.3
	for m in _night_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = 0.3 + night * 2.8
