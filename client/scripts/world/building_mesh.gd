extends Node3D
## 单个建筑的程序化外观：主体（窗格 Shader）、屋顶、檐口、雨棚、招牌、门、屋顶设备、施工状态。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const BUILDING_SHADER := preload("res://shaders/building.gdshader")
const ArtStyle := preload("res://scripts/core/art_style.gd")

const FACING := {"N": Vector3(0, 0, -1), "S": Vector3(0, 0, 1), "E": Vector3(1, 0, 0), "W": Vector3(-1, 0, 0)}
const KNOWN_KINDS := ["apartment", "house", "cafe", "restaurant", "supermarket", "convenience", "boutique", "theater", "bar", "gym",
	"community", "news", "cityhall", "police", "school", "library", "clinic", "office", "incubator", "bank"]
const GLASS_KINDS := ["office", "bank", "news", "incubator"]
const SHOP_KINDS := ["cafe", "restaurant", "supermarket", "convenience", "boutique", "bar", "gym", "theater", "clinic"]
const PITCHED_KINDS := ["house"]

var data: Dictionary
var body_mats: Array[ShaderMaterial] = []
var sign_mat: StandardMaterial3D
var _status := "open"
var _content: Node3D
var _scaffold: Node3D
var _closed_tag: Label3D
var _rng := RandomNumberGenerator.new()


func setup(b: Dictionary) -> void:
	data = b
	_rng.seed = hash(str(b["id"]))
	position = Vector3(float(b["x"]), 0, float(b["z"]))
	_content = Node3D.new()
	add_child(_content)
	_build()
	apply_status(str(b.get("status", "open")))


func _mat(c: Color, r := 0.85, m := 0.0) -> StandardMaterial3D:
	var x := StandardMaterial3D.new()
	x.albedo_color = c
	x.roughness = r
	x.metallic = m
	return x


func _box(size: Vector3, pos: Vector3, m: Material, parent: Node3D = null, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else _content).add_child(mi)
	return mi


func _body_mat(wall: Color, trim: Color, h: float, base_y: float, glass: float, shop: float, floor_h: float, win_w: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = BUILDING_SHADER
	# v11：墙色拉回统一色板（保持原有色相倾向，降低杂乱感）
	if glass < 0.5:
		wall = ArtStyle.harmonize(wall, "wall", 0.4)
	m.set_shader_parameter("wall_color", wall)
	m.set_shader_parameter("trim_color", trim)
	m.set_shader_parameter("half_w", float(data.get("w", 10)) / 2.0)
	m.set_shader_parameter("half_d", float(data.get("d", 10)) / 2.0)
	# 商铺按营业时间整体亮灯（关闭作息随机）
	m.set_shader_parameter("use_schedule", 0.0 if shop > 0.5 else 1.0)
	m.set_shader_parameter("building_height", h)
	m.set_shader_parameter("base_y", base_y)
	m.set_shader_parameter("glass", glass)
	m.set_shader_parameter("ground_floor_shop", shop)
	m.set_shader_parameter("floor_h", floor_h)
	m.set_shader_parameter("win_w", win_w)
	m.set_shader_parameter("seed", _rng.randf() * 10.0)
	m.set_shader_parameter("lit_ratio", _rng.randf_range(0.4, 0.7))
	if glass > 0.5:
		m.set_shader_parameter("window_day", ArtStyle.sw("water"))
	body_mats.append(m)
	return m


func _build() -> void:
	var kind := str(data.get("kind", "office"))
	var w := float(data["w"])
	var d := float(data["d"])
	var h := maxf(4.0, float(data.get("h", 8)))
	var style := int(data.get("style", 0))
	var cols: Array = Palette.KIND_COLORS.get(kind, [ArtStyle.sw("chrome")])
	var wall: Color = cols[style % cols.size()]
	if str(data.get("_color", "")) != "":
		wall = Color.html(str(data["_color"]))
	var trim := wall.darkened(0.18)
	var glass := 1.0 if kind in GLASS_KINDS else 0.0
	var shop := 1.0 if kind in SHOP_KINDS else 0.0
	var face: Vector3 = FACING.get(str(data.get("facing", "S")), Vector3(0, 0, 1))

	# 地基 / 台阶
	_box(Vector3(w + 1.2, 0.3, d + 1.2), Vector3(0, 0.15, 0), _mat(ArtStyle.sw("silver")), null, false)

	if kind in PITCHED_KINDS:
		_build_house(w, d, h, wall, trim, face)
	elif kind in GLASS_KINDS and h > 18:
		# 退台式高层：底座 + 塔楼
		var podium_h := 7.0
		_box(Vector3(w, podium_h, d), Vector3(0, podium_h / 2 + 0.3, 0),
			_body_mat(wall.lightened(0.1), trim, podium_h, 0.3, 1.0, 1.0, 3.5, 2.6))
		var tw := w * 0.72
		var td := d * 0.72
		var th := h - podium_h
		_box(Vector3(tw, th, td), Vector3(0, podium_h + th / 2 + 0.3, 0),
			_body_mat(wall, trim, th, podium_h + 0.3, 1.0, 0.0, 3.4, 1.8))
		_box(Vector3(tw + 0.4, 0.5, td + 0.4), Vector3(0, h + 0.55, 0), _mat(trim))
		_roof_equipment(tw, td, h + 0.8)
		# 顶部发光带
		var band := _box(Vector3(tw + 0.1, 0.25, td + 0.1), Vector3(0, h + 0.1, 0), _mat(Palette.ACCENT), null, false)
		band.material_override = _emissive(Palette.ACCENT, 0.8)
	else:
		_box(Vector3(w, h, d), Vector3(0, h / 2 + 0.3, 0),
			_body_mat(wall, trim, h, 0.3, glass, shop, 3.3 if h > 8 else 3.6, 2.4 if shop > 0 else 2.2))
		# 檐口
		_box(Vector3(w + 0.6, 0.45, d + 0.6), Vector3(0, h + 0.5, 0), _mat(trim))
		if kind in ["cityhall", "school", "library"]:
			_build_civic(kind, w, d, h, wall, trim, face)
		else:
			_roof_equipment(w, d, h + 0.7)
	# 门
	var door_pos := face * (Vector3(w, 0, d) / 2.0)
	var door_w := 2.4 if kind not in ["supermarket", "theater", "cityhall"] else 4.0
	var door := _box(Vector3(door_w if absf(face.z) > 0.5 else 0.2, 2.6, 0.2 if absf(face.z) > 0.5 else door_w),
		door_pos + Vector3(0, 1.6, 0) + face * 0.06, _mat(ArtStyle.sw("cocoa"), 0.3, 0.3))
	door.name = "Door"
	# 商店：雨棚 + 招牌 + 户外座位
	if shop > 0 or kind in ["community", "news", "police"]:
		_awning(w, d, face, wall)
	_signboard(w, d, h, face, kind)
	if kind in ["cafe", "restaurant", "bar"]:
		_terrace(w, d, face)
	if kind == "police":
		_police_light(w, d, h)
	if kind == "clinic":
		_cross(w, d, h, face)


func _emissive(c: Color, e: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	return m


func _build_house(w: float, d: float, h: float, wall: Color, trim: Color, face: Vector3) -> void:
	var body_h := h * 0.62
	_box(Vector3(w, body_h, d), Vector3(0, body_h / 2 + 0.3, 0), _body_mat(wall, trim, body_h, 0.3, 0.0, 0.0, 3.0, 2.6))
	# 双坡屋顶：用棱柱
	var roof := MeshInstance3D.new()
	var pm := PrismMesh.new()
	var along_x := absf(face.z) > 0.5
	pm.size = Vector3(w + 1.2 if along_x else d + 1.2, h - body_h, d + 1.2 if along_x else w + 1.2)
	roof.mesh = pm
	var rc: Color = Palette.ROOF_COLORS[int(data.get("style", 0)) % Palette.ROOF_COLORS.size()]
	roof.material_override = _mat(rc, 0.7)
	roof.position = Vector3(0, body_h + 0.3 + (h - body_h) / 2, 0)
	if not along_x:
		roof.rotation.y = PI / 2
	_content.add_child(roof)
	# 烟囱
	_box(Vector3(0.8, 2.0, 0.8), Vector3(w * 0.25, body_h + (h - body_h) * 0.7, d * 0.1), _mat(ArtStyle.sw("rust")))
	# 小院围栏 + 花
	var fence := _mat(ArtStyle.sw("offwhite"))
	var fz := face * (Vector3(w, 0, d) / 2.0 + Vector3(3, 0, 3))
	if along_x:
		_box(Vector3(w + 4, 0.8, 0.12), Vector3(0, 0.4, fz.z), fence)
	else:
		_box(Vector3(0.12, 0.8, d + 4), Vector3(fz.x, 0.4, 0), fence)


func _build_civic(kind: String, w: float, d: float, h: float, wall: Color, trim: Color, face: Vector3) -> void:
	# 立柱门廊 + 三角山花（市政厅）或 钟楼（学校）
	var along_x := absf(face.z) > 0.5
	var porch_w := minf(w, d) * 0.6 if not along_x else w * 0.5
	var pc := face * ((d if along_x else w) / 2.0 + 2.0)
	var col_m := _mat(ArtStyle.sw("offwhite"), 0.6)
	var n := 6
	for i in n:
		var t := -porch_w / 2 + porch_w * i / float(n - 1)
		var p := pc + (Vector3(t, 0, 0) if along_x else Vector3(0, 0, t))
		var col := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.35
		cm.bottom_radius = 0.4
		cm.height = h * 0.7
		cm.radial_segments = 10
		col.mesh = cm
		col.material_override = col_m
		col.position = p + Vector3(0, h * 0.35 + 0.3, 0)
		_content.add_child(col)
	_box(Vector3(porch_w + 2 if along_x else 4.4, 0.8, 4.4 if along_x else porch_w + 2), pc + Vector3(0, h * 0.7 + 0.7, 0), col_m)
	if kind == "cityhall":
		var ped := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(porch_w + 2, 3.0, 4.4)
		ped.mesh = pm
		ped.material_override = col_m
		ped.position = pc + Vector3(0, h * 0.7 + 2.6, 0)
		if not along_x:
			ped.rotation.y = PI / 2
		_content.add_child(ped)
		# 旗杆
		_box(Vector3(0.15, 8, 0.15), Vector3(0, h + 4.5, 0), _mat(ArtStyle.sw("silver"), 0.3, 0.8))
		var flag := _box(Vector3(2.4, 1.4, 0.05), Vector3(1.2, h + 7.6, 0), _mat(ArtStyle.sw("red")), null, false)
		flag.name = "Flag"
	elif kind == "school":
		var tower_h := 8.0
		_box(Vector3(5, tower_h, 5), Vector3(0, h + tower_h / 2 + 0.3, 0), _mat(wall))
		var clock := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.6
		cm.bottom_radius = 1.6
		cm.height = 0.2
		clock.mesh = cm
		clock.material_override = _mat(ArtStyle.sw("white"))
		clock.rotation.x = PI / 2
		clock.position = Vector3(0, h + tower_h * 0.6, 0) + face * 2.55
		if not along_x:
			clock.rotation = Vector3(0, 0, PI / 2)
		_content.add_child(clock)
		var cap := MeshInstance3D.new()
		var cc := CylinderMesh.new()
		cc.top_radius = 0.0
		cc.bottom_radius = 3.8
		cc.height = 3.5
		cc.radial_segments = 4
		cap.mesh = cc
		cap.rotation.y = PI / 4
		cap.material_override = _mat(Palette.ROOF_COLORS[0])
		cap.position = Vector3(0, h + tower_h + 2.0, 0)
		_content.add_child(cap)


func _roof_equipment(w: float, d: float, y: float) -> void:
	var metal := _mat(ArtStyle.sw("silver"), 0.5, 0.6)
	var n := _rng.randi_range(1, 3)
	for i in n:
		var s := Vector3(_rng.randf_range(1.5, 3.0), _rng.randf_range(0.8, 1.6), _rng.randf_range(1.5, 3.0))
		_box(s, Vector3(_rng.randf_range(-w, w) * 0.3, y + s.y / 2, _rng.randf_range(-d, d) * 0.3), metal)
	if _rng.randf() < 0.5 and w > 14:
		# 太阳能板
		var sp := _mat(ArtStyle.sw("navy"), 0.2, 0.5)
		for k in 3:
			var p := _box(Vector3(w * 0.25, 0.1, 1.6), Vector3(-w * 0.1, y + 0.5, -d * 0.25 + k * 2.0), sp, null, false)
			p.rotation.x = -0.35


func _awning(w: float, d: float, face: Vector3, wall: Color) -> void:
	var along_x := absf(face.z) > 0.5
	var len_ := (w if along_x else d) * 0.8
	var col := wall.darkened(0.25) if wall.v > 0.6 else wall.lightened(0.3)
	var stripes := 7
	for i in stripes:
		var c := col if i % 2 == 0 else ArtStyle.sw("offwhite")
		var t := -len_ / 2 + len_ * (i + 0.5) / stripes
		var p := face * ((d if along_x else w) / 2.0 + 1.0) + Vector3(0, 3.9, 0)
		p += Vector3(t, 0, 0) if along_x else Vector3(0, 0, t)
		var seg := _box(Vector3(len_ / stripes if along_x else 2.0, 0.12, 2.0 if along_x else len_ / stripes), p, _mat(c, 0.8), null, false)
		if along_x:
			seg.rotation.x = 0.28 * face.z
		else:
			seg.rotation.z = -0.28 * face.x


func _signboard(w: float, d: float, h: float, face: Vector3, kind: String) -> void:
	var along_x := absf(face.z) > 0.5
	var lbl := Label3D.new()
	var icon: String = str(data.get("_icon", "")) if str(data.get("_icon", "")) != "" else Palette.KIND_ICONS.get(kind, "")
	lbl.text = str(data.get("name", ""))
	lbl.font = UITheme.font_bold()
	lbl.font_size = 96
	lbl.pixel_size = 0.018 if h > 10 else 0.014
	lbl.outline_size = 18
	lbl.outline_modulate = ArtStyle.sw("night_blue", 0.85)
	lbl.modulate = ArtStyle.sw("white")
	lbl.double_sided = false
	lbl.shaded = false
	var sy := 4.9 if kind in SHOP_KINDS else minf(h - 1.0, 6.0)
	if kind in GLASS_KINDS and h > 18:
		sy = 7.8
	lbl.position = face * ((d if along_x else w) / 2.0 + 0.16) + Vector3(0, sy, 0)
	lbl.rotation.y = atan2(face.x, face.z)
	_content.add_child(lbl)
	# 竖向图标灯箱（商店）
	if icon != "" and kind in SHOP_KINDS:
		var box := Label3D.new()
		box.text = icon
		box.font_size = 128
		box.pixel_size = 0.012
		box.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		box.position = Vector3(0, h + 2.2, 0)
		box.no_depth_test = false
		_content.add_child(box)


func _terrace(w: float, d: float, face: Vector3) -> void:
	var along_x := absf(face.z) > 0.5
	var table_m := _mat(ArtStyle.sw("offwhite"), 0.6)
	var umb_m := _mat(ArtStyle.sw("coral") if _rng.randf() < 0.5 else ArtStyle.sw("water"), 0.8)
	for i in 3:
		var t := (i - 1) * 4.2
		var p := face * ((d if along_x else w) / 2.0 + 3.5) + (Vector3(t, 0, 0) if along_x else Vector3(0, 0, t))
		var tb := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.6
		cm.bottom_radius = 0.6
		cm.height = 0.08
		tb.mesh = cm
		tb.material_override = table_m
		tb.position = p + Vector3(0, 0.78, 0)
		_content.add_child(tb)
		_box(Vector3(0.08, 0.78, 0.08), p + Vector3(0, 0.39, 0), table_m, null, false)
		_box(Vector3(0.06, 2.4, 0.06), p + Vector3(0, 1.2, 0), table_m, null, false)
		var umb := MeshInstance3D.new()
		var um := CylinderMesh.new()
		um.top_radius = 0.05
		um.bottom_radius = 1.5
		um.height = 0.6
		um.radial_segments = 8
		umb.mesh = um
		umb.material_override = umb_m
		umb.position = p + Vector3(0, 2.5, 0)
		_content.add_child(umb)


func _police_light(w: float, d: float, h: float) -> void:
	for i in 2:
		var c := ArtStyle.sw("signal_red") if i == 0 else ArtStyle.sw("signal_blue")
		var l := _box(Vector3(0.6, 0.4, 0.6), Vector3(-0.5 + i, h + 1.0, 0), _emissive(c, 2.0), null, false)
		l.name = "Siren%d" % i


func _cross(w: float, d: float, h: float, face: Vector3) -> void:
	var along_x := absf(face.z) > 0.5
	var p := face * ((d if along_x else w) / 2.0 + 0.2) + Vector3((w * 0.35 if along_x else 0), h - 1.5, (0 if along_x else d * 0.35))
	var red := _emissive(ArtStyle.sw("signal_red"), 1.2)
	var a := _box(Vector3(0.5 if along_x else 0.2, 2.0, 0.2 if along_x else 0.5), p, red, null, false)
	var b := _box(Vector3(2.0 if along_x else 0.2, 0.5, 0.2 if along_x else 2.0), p, red, null, false)
	a.name = "CrossV"
	b.name = "CrossH"


func set_night(n: float) -> void:
	var h := State.hour_f()
	for m in body_mats:
		m.set_shader_parameter("night", n if _status == "open" else n * 0.15)
		m.set_shader_parameter("hour", h)


func apply_status(st: String) -> void:
	_status = st
	if st == "construction":
		_content.visible = true
		# v7：按施工进度逐层长高
		var prog := float((data.get("ext", {}) as Dictionary).get("progress", 0.35)) if data.get("ext") is Dictionary else 0.35
		_content.scale = Vector3(1, clampf(0.08 + prog * 0.92, 0.08, 1.0), 1)
		if _scaffold == null:
			_scaffold = _make_scaffold()
	else:
		_content.scale = Vector3.ONE
		if _scaffold:
			_scaffold.queue_free()
			_scaffold = null
	if st == "closed":
		if _closed_tag == null:
			_closed_tag = Label3D.new()
			_closed_tag.text = "暂停营业"
			_closed_tag.font = UITheme.font_bold()
			_closed_tag.font_size = 72
			_closed_tag.pixel_size = 0.02
			_closed_tag.modulate = ArtStyle.sw("coral")
			_closed_tag.outline_size = 14
			_closed_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			_closed_tag.position = Vector3(0, float(data.get("h", 8)) + 3.5, 0)
			add_child(_closed_tag)
	elif _closed_tag:
		_closed_tag.queue_free()
		_closed_tag = null


func _make_scaffold() -> Node3D:
	var s := Node3D.new()
	add_child(s)
	var w := float(data["w"])
	var d := float(data["d"])
	var h := float(data.get("h", 10)) * 0.6
	var pole := _mat(ArtStyle.sw("amber"), 0.6, 0.4)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(Vector3(0.2, h, 0.2), Vector3(sx * (w / 2 + 0.6), h / 2, sz * (d / 2 + 0.6)), pole, s)
	var k := 0.0
	while k < h:
		_box(Vector3(w + 1.4, 0.12, 0.12), Vector3(0, k, d / 2 + 0.6), pole, s, false)
		_box(Vector3(w + 1.4, 0.12, 0.12), Vector3(0, k, -d / 2 - 0.6), pole, s, false)
		k += 2.5
	# 塔吊
	var crane := Node3D.new()
	crane.position = Vector3(w / 2 + 4, 0, 0)
	s.add_child(crane)
	var yellow := _mat(ArtStyle.sw("amber"), 0.5, 0.3)
	_box(Vector3(0.8, h + 14, 0.8), Vector3(0, (h + 14) / 2, 0), yellow, crane)
	var jib := _box(Vector3(w + 12, 0.6, 0.6), Vector3(-w / 2, h + 14, 0), yellow, crane)
	jib.name = "Jib"
	var tag := Label3D.new()
	tag.text = "🚧 施工中 · " + str(data.get("name", ""))
	tag.font = UITheme.font_bold()
	tag.font_size = 64
	tag.pixel_size = 0.02
	tag.outline_size = 14
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, h + 3, 0)
	s.add_child(tag)
	return s
