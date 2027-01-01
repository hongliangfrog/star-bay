extends Node3D
## 别墅外观（v7）：两层现代别墅——落地玻璃、挑空阳台、屋顶露台、泳池（水面 Shader）、躺椅、花园、树、围墙、大门、车库、庭院灯。
## 本节点作为 building 节点返回，支持 set_night / apply_status。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const WATER := preload("res://shaders/water.gdshader")

var data: Dictionary
var _night_mats: Array = []
var _lights: Array = []


func setup(b: Dictionary) -> void:
	data = b
	position = Vector3(float(b["x"]), 0, float(b["z"]))
	var f := str(b.get("facing", "S"))
	rotation.y = {"S": 0.0, "N": PI, "E": PI / 2, "W": -PI / 2}.get(f, 0.0)
	_build()


func _m(c: Color, r := 0.8, metal := 0.0, e := 0.0) -> StandardMaterial3D:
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


func _cyl(r: float, h: float, pos: Vector3, m: Material, seg := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = seg
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	return mi


func _build() -> void:
	var w := float(data.get("w", 30))
	var d := float(data.get("d", 22))
	var white := _m(ArtStyle.sw("offwhite"), 0.7)
	var stone := _m(ArtStyle.sw("gray"), 0.9)
	var wood := _m(ArtStyle.sw("wood"), 0.7)
	var dark := _m(ArtStyle.sw("graphite"), 0.5, 0.4)
	var glass := _m(ArtStyle.sw("glass"), 0.05, 0.3)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color.a = 0.55
	var warm := _m(ArtStyle.sw("lamp_warm"), 0.5, 0.0, 0.0)
	_night_mats.append(warm)
	# 地块：草坪 + 石板小路 + 围墙
	_box(Vector3(w, 0.1, d), Vector3(0, 0.05, 0), _m(ArtStyle.sw("leaf"), 0.95), false)
	for sx in [-1, 1]:
		_box(Vector3(0.4, 1.4, d), Vector3(sx * w / 2, 0.7, 0), stone)
	_box(Vector3(w, 1.4, 0.4), Vector3(0, 0.7, -d / 2), stone)
	for sx in [-1, 1]:
		_box(Vector3(w / 2 - 3.0, 1.4, 0.4), Vector3(sx * (w / 4 + 1.5), 0.7, d / 2), stone)
	# 大门（铁艺）
	for i in 7:
		_box(Vector3(0.06, 1.8, 0.06), Vector3(-1.4 + i * 0.47, 0.9, d / 2), dark, false)
	_box(Vector3(3.0, 0.1, 0.1), Vector3(0, 1.7, d / 2), dark, false)
	for i in 6:
		_box(Vector3(1.2, 0.05, 0.9), Vector3(0, 0.12, d / 2 - 1.5 - i * 1.3), stone, false)
	# 主体：一层（大落地窗）+ 二层（悬挑）
	var hx := -w * 0.12
	var hz := -d * 0.18
	var bw := w * 0.55
	var bd := d * 0.42
	_box(Vector3(bw, 3.4, bd), Vector3(hx, 1.8, hz), white)
	_box(Vector3(bw - 0.6, 2.6, 0.08), Vector3(hx, 1.6, hz + bd / 2 + 0.02), glass, false)
	_box(Vector3(bw - 0.6, 2.4, 0.06), Vector3(hx, 1.5, hz + bd / 2 - 0.1), warm, false)   # 室内暖光（夜里亮）
	_box(Vector3(bw * 0.8, 3.0, bd + 2.0), Vector3(hx + bw * 0.18, 5.0, hz + 0.6), white)
	_box(Vector3(bw * 0.8 - 0.6, 2.2, 0.08), Vector3(hx + bw * 0.18, 5.0, hz + bd / 2 + 1.62), glass, false)
	# 阳台 + 玻璃栏板
	_box(Vector3(bw * 0.8, 0.2, 2.0), Vector3(hx + bw * 0.18, 3.5, hz + bd / 2 + 2.6), white)
	_box(Vector3(bw * 0.8, 1.0, 0.06), Vector3(hx + bw * 0.18, 4.1, hz + bd / 2 + 3.58), glass, false)
	# 屋顶露台 + 木格栅
	_box(Vector3(bw * 0.8 + 0.4, 0.3, bd + 2.4), Vector3(hx + bw * 0.18, 6.65, hz + 0.6), dark)
	for i in 5:
		_box(Vector3(0.12, 1.8, 0.12), Vector3(hx - bw * 0.2 + i * 1.2, 7.7, hz - bd / 2 + 1.0), wood, false)
	_box(Vector3(5.0, 0.1, 3.0), Vector3(hx - bw * 0.2 + 2.4, 8.6, hz - bd / 2 + 2.2), wood, false)
	# 入户门 + 门廊
	_box(Vector3(1.4, 2.4, 0.1), Vector3(hx + bw / 2 - 1.8, 1.3, hz + bd / 2 + 0.05), wood)
	_box(Vector3(3.2, 0.15, 2.0), Vector3(hx + bw / 2 - 1.8, 3.2, hz + bd / 2 + 1.0), white)
	# 车库
	var gx := hx + bw / 2 + 3.2
	_box(Vector3(6.0, 3.2, bd), Vector3(gx, 1.6, hz), white)
	_box(Vector3(5.0, 2.6, 0.08), Vector3(gx, 1.4, hz + bd / 2 + 0.02), _m(ArtStyle.sw("stone_dark"), 0.4, 0.5))
	for i in 5:
		_box(Vector3(5.0, 0.03, 0.03), Vector3(gx, 0.4 + i * 0.5, hz + bd / 2 + 0.07), dark, false)
	_box(Vector3(6.0, 0.08, 6.0), Vector3(gx, 0.12, hz + bd / 2 + 3.0), stone, false)   # 车道
	# 泳池
	var px := w * 0.18
	var pz := d * 0.22
	_box(Vector3(9.2, 0.5, 5.2), Vector3(px, 0.25, pz), _m(ArtStyle.sw("paper"), 0.6))
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8.4, 4.4)
	water.mesh = pm
	var wm := ShaderMaterial.new()
	wm.shader = WATER
	water.material_override = wm
	water.position = Vector3(px, 0.46, pz)
	add_child(water)
	var pool_light := OmniLight3D.new()
	pool_light.light_color = ArtStyle.sw("lamp_cool")
	pool_light.light_energy = 0.0
	pool_light.omni_range = 7.0
	pool_light.position = Vector3(px, 0.8, pz)
	add_child(pool_light)
	_lights.append([pool_light, 1.4])
	# 躺椅 + 遮阳伞
	for i in 2:
		var lx := px - 3.0 + i * 2.2
		_box(Vector3(0.8, 0.12, 2.0), Vector3(lx, 0.45, pz + 3.8), white, false)
		var back := _box(Vector3(0.8, 0.9, 0.1), Vector3(lx, 0.8, pz + 4.7), white, false)
		back.rotation.x = -0.6
	_cyl(0.05, 2.4, Vector3(px + 2.2, 1.2, pz + 4.2), dark, 6)
	var umb := MeshInstance3D.new()
	var um := CylinderMesh.new()
	um.top_radius = 0.05
	um.bottom_radius = 1.4
	um.height = 0.5
	umb.mesh = um
	umb.material_override = _m(ArtStyle.sw("cream"))
	umb.position = Vector3(px + 2.2, 2.5, pz + 4.2)
	add_child(umb)
	# 花园：树 + 花坛 + 庭院灯
	var leaf := _m(ArtStyle.sw("leaf"), 0.9)
	for p in [Vector3(-w / 2 + 2.5, 0, d / 2 - 3.0), Vector3(-w / 2 + 2.5, 0, -d / 2 + 2.5), Vector3(w / 2 - 2.5, 0, -d / 2 + 2.5)]:
		_cyl(0.18, 2.2, p + Vector3(0, 1.1, 0), wood, 6)
		var crown := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 1.6
		s.height = 3.0
		crown.mesh = s
		crown.material_override = leaf
		crown.position = p + Vector3(0, 3.0, 0)
		add_child(crown)
	var flowers := [ArtStyle.sw("red"), ArtStyle.sw("gold"), ArtStyle.sw("neon_violet"), ArtStyle.sw("white")]
	for i in 10:
		var fx := -w / 2 + 1.5 + i * 1.0
		_box(Vector3(0.5, 0.35, 0.5), Vector3(fx, 0.25, d / 2 - 1.2), _m(flowers[i % flowers.size()], 0.9), false)
	for p in [Vector3(-1.8, 0, d / 2 - 1.0), Vector3(1.8, 0, d / 2 - 1.0), Vector3(px - 4.8, 0, pz), Vector3(hx - bw / 2 - 1.0, 0, hz + bd / 2 + 1.0)]:
		_cyl(0.05, 1.2, p + Vector3(0, 0.6, 0), dark, 6)
		var bulb := _box(Vector3(0.25, 0.25, 0.25), p + Vector3(0, 1.3, 0), warm, false)
		bulb.name = "Lamp"
		var l := OmniLight3D.new()
		l.light_color = ArtStyle.sw("lamp_warm")
		l.light_energy = 0.0
		l.omni_range = 5.0
		l.position = p + Vector3(0, 1.4, 0)
		add_child(l)
		_lights.append([l, 0.9])
	# 门牌
	var lbl := Label3D.new()
	lbl.text = "🏡 " + str(data.get("name", "别墅"))
	lbl.font = UITheme.font_bold()
	lbl.font_size = 56
	lbl.pixel_size = 0.012
	lbl.outline_size = 10
	lbl.position = Vector3(2.6, 1.9, d / 2 + 0.3)
	add_child(lbl)
	# 碰撞：主体 + 车库 + 围墙
	_solid(Vector3(bw, 7, bd), Vector3(hx, 3.5, hz))
	_solid(Vector3(6, 3.2, bd), Vector3(gx, 1.6, hz))
	for sx in [-1, 1]:
		_solid(Vector3(0.4, 1.4, d), Vector3(sx * w / 2, 0.7, 0))
	_solid(Vector3(w, 1.4, 0.4), Vector3(0, 0.7, -d / 2))


func _solid(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)
	add_child(body)


func set_night(n: float) -> void:
	for m in _night_mats:
		(m as StandardMaterial3D).emission_enabled = n > 0.3
		(m as StandardMaterial3D).emission = (m as StandardMaterial3D).albedo_color
		(m as StandardMaterial3D).emission_energy_multiplier = 1.8 * n
	for pair in _lights:
		(pair[0] as OmniLight3D).light_energy = float(pair[1]) * clampf((n - 0.3) / 0.4, 0, 1)


func apply_status(_st: String) -> void:
	pass
