extends Node3D
## v29 城市地标外观基类：博物馆 / 大学 / 美术馆 / 城市展览馆共用的建模工具、碰撞、招牌、夜间发光。
## 子类实现 _build()，用 box / cyl / glass / glow / solid / sign 拼装。正面朝本地 +Z（facing = S）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

var data: Dictionary
var w := 30.0
var d := 20.0
var h := 12.0
var _night_mats: Array = []
var _spin: Array = []            # [node, speed]  缓慢旋转的装置
var _pulse: Array = []           # [material, base]  呼吸发光


func setup(b: Dictionary) -> void:
	data = b
	# b 的 w / d 是世界 x / z 尺寸；本地坐标里 w = 正面宽度、d = 进深 → 朝东 / 西时互换
	var ew := str(b.get("facing", "S")) in ["E", "W"]
	w = float(b.get("d" if ew else "w", 30))
	d = float(b.get("w" if ew else "d", 20))
	h = float(b.get("h", 12))
	position = Vector3(float(b["x"]), 0, float(b["z"]))
	rotation.y = {"S": 0.0, "N": PI, "E": PI / 2, "W": -PI / 2}.get(str(b.get("facing", "S")), 0.0)
	_build()


func _build() -> void:
	pass


func mat(c: Color, r := 0.8, metal := 0.0, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func glass(c: Color = Color(0.55, 0.72, 0.85), a := 0.45) -> StandardMaterial3D:
	var m := mat(c, 0.05, 0.3)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a = a
	return m


## 夜间发光材质（set_night 统一调亮）
func glow(c: Color) -> StandardMaterial3D:
	var m := mat(c, 0.5)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 0.2
	_night_mats.append(m)
	return m


func box(size: Vector3, pos: Vector3, m: Material, shadow := true, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else self).add_child(mi)
	return mi


func cyl(rt: float, rb: float, height: float, pos: Vector3, m: Material, seg := 16, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = height
	c.radial_segments = seg
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	(parent if parent else self).add_child(mi)
	return mi


func sph(r: float, pos: Vector3, m: Material, scl := Vector3.ONE, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 20
	s.rings = 10
	mi.mesh = s
	mi.material_override = m
	mi.position = pos
	mi.scale = scl
	(parent if parent else self).add_child(mi)
	return mi


func solid(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.position = pos
	body.add_child(cs)
	add_child(body)


## 大招牌（正面，固定朝向）+ 可选悬浮图标
func big_sign(text: String, y: float, icon := "", size := 110) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UITheme.font_bold()
	l.font_size = size
	l.pixel_size = 0.018
	l.outline_size = 16
	l.outline_modulate = ArtStyle.sw("night_blue", 0.85)
	l.position = Vector3(0, y, d / 2 + 0.35)
	add_child(l)
	if icon != "":
		var ic := Label3D.new()
		ic.text = icon
		ic.font_size = 160
		ic.pixel_size = 0.016
		ic.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		ic.position = Vector3(0, h + 3.5, 0)
		add_child(ic)


## 广场地面 + 台阶 + 门口雨棚
func plaza(depth := 10.0, col: Color = Color(0.86, 0.84, 0.8)) -> void:
	box(Vector3(w + 8.0, 0.12, d + depth + 4.0), Vector3(0, 0.06, depth / 2.0), mat(col, 0.9), false)
	for i in 3:
		box(Vector3(10.0 - i * 1.2, 0.18, 1.0), Vector3(0, 0.12 + i * 0.18, d / 2 + 2.6 - i * 0.9), mat(ArtStyle.sw("silver"), 0.8), false)


## 一排窗（正面 / 侧面），夜里亮灯
func window_row(y: float, n: int, span: float, face_z: float, ww := 1.6, wh := 2.0) -> void:
	var gm := glow(ArtStyle.sw("lamp_warm"))
	for i in n:
		var x := -span / 2.0 + (i + 0.5) * span / n
		box(Vector3(ww, wh, 0.08), Vector3(x, y, face_z), gm, false)


## 缓慢旋转 / 呼吸发光（子类登记）
func spin(n: Node3D, speed: float) -> void:
	_spin.append([n, speed])


func pulse(m: StandardMaterial3D, base: float) -> void:
	_pulse.append([m, base])


func set_night(n: float) -> void:
	for m in _night_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = 0.2 + n * 2.6


func _process(delta: float) -> void:
	if _spin.is_empty() and _pulse.is_empty():
		return
	var t := Time.get_ticks_msec() / 1000.0
	for s in _spin:
		if is_instance_valid(s[0]):
			(s[0] as Node3D).rotation.y += float(s[1]) * delta
	for p in _pulse:
		(p[0] as StandardMaterial3D).emission_energy_multiplier = float(p[1]) * (0.7 + 0.3 * sin(t * 1.5))
