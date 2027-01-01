extends Node3D
## v29 星湾城堡：城墙 + 4 座圆塔 + 主塔（瞭望台）+ 护城河 + 吊桥 + 旗帜（随风）+ 夜间投光。
## 静态地标（不依赖服务器 buildings），走 InteriorManager.STATIC_BUILDINGS 注册表进入。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const WATER := preload("res://shaders/water.gdshader")

var data: Dictionary
var _night_mats: Array = []
var _flags: Array = []


func setup(b: Dictionary) -> void:
	data = b
	position = Vector3(float(b["x"]), 0, float(b["z"]))
	rotation.y = {"S": 0.0, "N": PI, "E": PI / 2, "W": -PI / 2}.get(str(b.get("facing", "S")), 0.0)
	_build()


func _m(c: Color, r := 0.85, metal := 0.0, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _box(size: Vector3, pos: Vector3, m: Material, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _cyl(rt: float, rb: float, h: float, pos: Vector3, m: Material, seg := 14) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = seg
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	return mi


func _cone(r: float, h: float, pos: Vector3, m: Material) -> MeshInstance3D:
	return _cyl(0.02, r, h, pos, m, 12)


func _solid(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.position = pos
	body.add_child(cs)
	add_child(body)


func _build() -> void:
	# 本地坐标：正面（大门 / 吊桥）朝 +Z；朝东 / 西时世界 w / d 互换
	var ew := str(data.get("facing", "S")) in ["E", "W"]
	var w := float(data.get("d" if ew else "w", 40))
	var d := float(data.get("w" if ew else "d", 40))
	var stone := _m(ArtStyle.sw("stone_dark").lightened(0.05), 0.9)
	var stone2 := _m(ArtStyle.sw("gray"), 0.9)
	var roof := _m(ArtStyle.sw("navy"), 0.5, 0.2)
	var wood := _m(ArtStyle.sw("wood_dark"), 0.8)
	var warm := _m(ArtStyle.sw("lamp_warm"), 0.5, 0.0, 0.0)
	_night_mats.append(warm)
	# 护城河：城墙外一圈 4 米宽的水带（四条平面，略高于地面，不被草坪盖住），外侧石砌河岸
	var moat_w := 4.0
	var wm := ShaderMaterial.new()
	wm.shader = WATER
	var strips := [
		[Vector2(w + moat_w * 2, moat_w), Vector3(0, 0.12, -d / 2 - moat_w / 2)],
		[Vector2(w + moat_w * 2, moat_w), Vector3(0, 0.12, d / 2 + moat_w / 2)],
		[Vector2(moat_w, d), Vector3(-w / 2 - moat_w / 2, 0.12, 0)],
		[Vector2(moat_w, d), Vector3(w / 2 + moat_w / 2, 0.12, 0)],
	]
	for s in strips:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = s[0]
		mi.mesh = pm
		mi.material_override = wm
		mi.position = s[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	for s in [-1, 1]:
		_box(Vector3(w + moat_w * 2 + 2, 0.5, 0.6), Vector3(0, 0.25, s * (d / 2 + moat_w + 0.3)), stone2)
		_box(Vector3(0.6, 0.5, d + moat_w * 2 + 2), Vector3(s * (w / 2 + moat_w + 0.3), 0.25, 0), stone2)
	# 城墙内的场地
	_box(Vector3(w, 0.15, d), Vector3(0, 0.08, 0), stone2, false)
	# 城墙（四边，正面 +Z 中间留 8 米吊桥缺口）
	var wall_h := 8.0
	_box(Vector3(w, wall_h, 1.6), Vector3(0, wall_h / 2, -d / 2), stone)
	for sx in [-1, 1]:
		_box(Vector3(w / 2 - 4.0, wall_h, 1.6), Vector3(sx * (w / 4 + 2.0), wall_h / 2, d / 2), stone)
	for sx in [-1, 1]:
		_box(Vector3(1.6, wall_h, d), Vector3(sx * w / 2, wall_h / 2, 0), stone)
	# 城墙垛口（顶部锯齿）
	for side in range(4):
		var along := side < 2
		var base_x := 0.0 if along else (w / 2 - 0.8) * (1 if side == 2 else -1)
		var base_z := (d / 2 - 0.8) * (1 if side == 0 else -1) if along else 0.0
		var len_ := w if along else d
		var n := int(len_ / 3.0)
		for i in n:
			var t := -len_ / 2 + (i + 0.5) * len_ / n
			var pos := Vector3(base_x + t, wall_h + 0.4, base_z) if along else Vector3(base_x, wall_h + 0.4, base_z + t)
			if i % 2 == 0:
				_box(Vector3(1.4, 0.8, 1.4) if along else Vector3(1.4, 0.8, 1.4), pos, stone, false)
	# 4 座圆塔（角楼）
	var corners := [Vector3(-w / 2, 0, -d / 2), Vector3(w / 2, 0, -d / 2), Vector3(-w / 2, 0, d / 2), Vector3(w / 2, 0, d / 2)]
	for c in corners:
		_cyl(2.6, 2.8, 12.0, c + Vector3(0, 6.0, 0), stone)
		_cone(3.2, 3.5, c + Vector3(0, 13.75, 0), roof)
		for k in 3:
			var a := TAU * k / 3.0
			var win := _box(Vector3(0.4, 0.7, 0.05), c + Vector3(cos(a) * 2.55, 8.0, sin(a) * 2.55), warm)
			win.rotation.y = a
	# 主塔（瞭望台，后部 -Z，比角楼更高）
	var keep := Vector3(0, 0, -d / 2 + 8.0)
	_cyl(4.2, 4.6, 20.0, keep + Vector3(0, 10.0, 0), stone)
	_cone(5.0, 5.0, keep + Vector3(0, 22.5, 0), roof)
	for k in 4:
		var a2 := TAU * k / 4.0 + 0.4
		_box(Vector3(0.5, 0.9, 0.05), keep + Vector3(cos(a2) * 4.15, 14.0, sin(a2) * 4.15), warm).rotation.y = a2
	var tower_light := OmniLight3D.new()
	tower_light.light_color = ArtStyle.sw("lamp_warm")
	tower_light.omni_range = 20.0
	tower_light.light_energy = 0.0
	tower_light.position = keep + Vector3(0, 20.5, 0)
	add_child(tower_light)
	set_meta("tower_light", tower_light)
	# 大厅主体（中部偏前，供进入）
	_box(Vector3(w * 0.7, 9.0, d * 0.4), Vector3(0, 4.5, d * 0.08), stone2)
	_box(Vector3(w * 0.7 + 0.4, 0.4, d * 0.4 + 0.4), Vector3(0, 9.2, d * 0.08), roof, false)
	# 大门（正面城墙缺口，+Z）+ 吊桥（跨护城河）
	var gate := _box(Vector3(6.0, 6.0, 1.6), Vector3(0, 3.0, d / 2), _m(ArtStyle.sw("ink"), 0.8), false)
	gate.name = "Gate"
	var arch := _box(Vector3(8.0, 1.6, 2.0), Vector3(0, 7.2, d / 2), stone, true)
	arch.name = "GateArch"
	_box(Vector3(5.4, 0.25, 6.0), Vector3(0, 0.3, d / 2 + 3.0), wood, false)
	for i in 4:
		_box(Vector3(5.4, 0.03, 0.15), Vector3(0, 0.44, d / 2 + 1.0 + i * 1.4), _m(ArtStyle.sw("graphite"), 0.5, 0.6), false)
	for s in [-1, 1]:
		_cyl(0.05, 0.05, 7.0, Vector3(s * 2.6, 3.6, d / 2 + 3.0), _m(ArtStyle.sw("graphite"), 0.5, 0.6), 6).rotation.x = 0.8
	# 碰撞：城墙（三面 + 正面两段）、角楼、主塔、大厅；护城河外沿有矮墙挡人（吊桥处留口）
	_solid(Vector3(w, wall_h, 1.6), Vector3(0, wall_h / 2, -d / 2))
	for sx in [-1, 1]:
		_solid(Vector3(w / 2 - 4.0, wall_h, 1.6), Vector3(sx * (w / 4 + 2.0), wall_h / 2, d / 2))
		_solid(Vector3(1.6, wall_h, d), Vector3(sx * w / 2, wall_h / 2, 0))
	for c in corners:
		_solid(Vector3(5.2, 12.0, 5.2), c + Vector3(0, 6.0, 0))
	_solid(Vector3(8.6, 20.0, 8.6), keep + Vector3(0, 10.0, 0))
	_solid(Vector3(w * 0.7, 9.0, d * 0.4), Vector3(0, 4.5, d * 0.08))
	var ring := d / 2 + moat_w + 0.3
	_solid(Vector3(w + moat_w * 2 + 2, 1.2, 0.6), Vector3(0, 0.6, -ring))
	for sx in [-1, 1]:
		_solid(Vector3(0.6, 1.2, d + moat_w * 2 + 2), Vector3(sx * (w / 2 + moat_w + 0.3), 0.6, 0))
		_solid(Vector3((w + moat_w * 2 + 2) / 2 - 3.0, 1.2, 0.6), Vector3(sx * ((w + moat_w * 2 + 2) / 4 + 1.5), 0.6, ring))
	# 旗帜（主塔顶 + 正面两座角楼）
	for p in [keep + Vector3(0, 25.5, 0), corners[2] + Vector3(0, 16.0, 0), corners[3] + Vector3(0, 16.0, 0)]:
		var pole := _cyl(0.04, 0.05, 2.2, p, _m(ArtStyle.sw("silver"), 0.4, 0.6), 6)
		var flag := _box(Vector3(1.2, 0.8, 0.02), p + Vector3(0.6, 0.7, 0), _m(ArtStyle.sw("gold"), 0.6), false)
		flag.name = "Flag"
		_flags.append(flag)
	var sign := Label3D.new()
	sign.text = "🏰 星 湾 城 堡"
	sign.font = UITheme.font_bold()
	sign.font_size = 110
	sign.pixel_size = 0.02
	sign.outline_size = 16
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign.position = Vector3(0, 10.5, d / 2 + 1.2)
	add_child(sign)


func set_night(n: float) -> void:
	for m in _night_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = 0.3 + n * 3.0
	var tl = get_meta("tower_light", null)
	if tl:
		(tl as OmniLight3D).light_energy = n * 1.5


func _process(delta: float) -> void:
	var wind := float(State.weather.get("wind", 0.2))
	for f in _flags:
		if is_instance_valid(f):
			(f as Node3D).rotation.y = sin(Time.get_ticks_msec() / 1000.0 * (2.0 + wind * 3.0)) * (0.15 + wind * 0.3)
