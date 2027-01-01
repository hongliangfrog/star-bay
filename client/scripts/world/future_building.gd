extends Node3D
## 未来建筑外观（v8）：按 appearance.variant 生成——
##   green_tower 生态塔（错层阳台 + 垂直绿化）   twist_tower 扭转塔（逐层旋转的玻璃楼板）
##   spire 尖塔（收分塔身 + 发光尖顶）          pod 胶囊（圆润的玻璃胶囊）
##   sky_garden 空中花园（多层悬浮平台 + 树）   dome 穹顶（发光穹顶 + 环带）
##   pad 起降坪（无人机平台 + 盘旋无人机）      ring 磁悬浮环（悬浮光环站房）
##   space 航天港（发射塔 + 火箭 + 光环）
## 支持 set_night（发光带变亮）/ apply_status（施工时逐层长高 + 脚手架）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

var data: Dictionary
var _content: Node3D
var _glow: Array = []
var _spin: Array = []        # [node, speed]
var _drones: Array = []
var _scaffold: Node3D
var _t := 0.0


func setup(b: Dictionary) -> void:
	data = b
	position = Vector3(float(b["x"]), 0, float(b["z"]))
	_content = Node3D.new()
	add_child(_content)
	_build()
	apply_status(str(b.get("status", "open")))


func _m(c: Color, r := 0.4, metal := 0.3, e := 0.0, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c, alpha)
	m.roughness = r
	m.metallic = metal
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if e > 0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _mesh(p: Node3D, mesh: Mesh, m: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = s
	return _mesh(p, b, m, pos)


func _cyl(p: Node3D, r0: float, r1: float, h: float, pos: Vector3, m: Material, seg := 24) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r0
	c.bottom_radius = r1
	c.height = h
	c.radial_segments = seg
	return _mesh(p, c, m, pos)


func _torus(p: Node3D, r_in: float, r_out: float, pos: Vector3, m: Material) -> MeshInstance3D:
	var t := TorusMesh.new()
	t.inner_radius = r_in
	t.outer_radius = r_out
	t.rings = 32
	t.ring_segments = 8
	return _mesh(p, t, m, pos)


func _glow_mat(c: Color, e := 2.0) -> StandardMaterial3D:
	var m := _m(c, 0.3, 0.0, e)
	_glow.append([m, e])
	return m


func _variant() -> String:
	var ft: Dictionary = State.ftype(str(data.get("kind", "")))
	return str((ft.get("appearance", {}) as Dictionary).get("variant", "spire"))


func _color() -> Color:
	var ext = data.get("ext")
	if ext is Dictionary and str(ext.get("color", "")).begins_with("#"):
		return Color.html(str(ext["color"]))
	var ft: Dictionary = State.ftype(str(data.get("kind", "")))
	return Color.html(str((ft.get("appearance", {}) as Dictionary).get("color", "#7aa8ff")))


func _build() -> void:
	var w := float(data.get("w", 30))
	var d := float(data.get("d", 24))
	var h := maxf(6.0, float(data.get("h", 40)))
	var col := _color()
	var glass := _m(ArtStyle.sw("sky"), 0.05, 0.6, 0.0, 0.75)
	var white := _m(ArtStyle.sw("white"), 0.3, 0.2)
	var green := _m(ArtStyle.sw("leaf"), 0.9, 0.0)
	var r := minf(w, d) * 0.42
	var c := _content
	# 底座广场
	_box(c, Vector3(w + 1.0, 0.3, d + 1.0), Vector3(0, 0.15, 0), _m(ArtStyle.sw("silver"), 0.8, 0.0))
	match _variant():
		"green_tower":
			var floors := int(h / 4.0)
			for i in floors:
				var y := 0.3 + i * 4.0
				var off := Vector3(sin(i * 0.9) * 1.2, 0, cos(i * 0.9) * 1.2)
				_box(c, Vector3(w * 0.7, 3.6, d * 0.7), off + Vector3(0, y + 1.8, 0), glass)
				_box(c, Vector3(w * 0.78, 0.35, d * 0.78), off + Vector3(0, y + 3.8, 0), white)
				# 垂直绿化：每层阳台的绿植
				for k in 4:
					var a := TAU * k / 4.0 + i * 0.5
					_box(c, Vector3(2.4, 0.9, 1.2), off + Vector3(cos(a) * w * 0.36, y + 4.3, sin(a) * d * 0.36), green)
			_box(c, Vector3(w * 0.5, 0.3, d * 0.5), Vector3(0, h + 0.5, 0), _glow_mat(col, 2.0))
		"twist_tower":
			var n := int(h / 3.6)
			for i in n:
				var slab := _box(c, Vector3(w * 0.62, 3.2, d * 0.62), Vector3(0, 0.3 + i * 3.6 + 1.6, 0), glass)
				slab.rotation.y = i * 0.06
				var rim := _box(c, Vector3(w * 0.66, 0.25, d * 0.66), Vector3(0, 0.3 + i * 3.6 + 3.3, 0), white)
				rim.rotation.y = i * 0.06
				if i % 5 == 0:
					var band := _box(c, Vector3(w * 0.665, 0.18, d * 0.665), Vector3(0, 0.3 + i * 3.6 + 3.45, 0), _glow_mat(col, 2.2))
					band.rotation.y = i * 0.06
		"spire":
			_cyl(c, r * 0.35, r, h * 0.85, Vector3(0, h * 0.425 + 0.3, 0), glass)
			for i in 6:
				var y := h * (0.12 + i * 0.13)
				_cyl(c, r * (1.0 - i * 0.1) + 0.2, r * (1.0 - i * 0.1) + 0.2, 0.3, Vector3(0, y, 0), _glow_mat(col, 1.6))
			_cyl(c, 0.0, r * 0.35, h * 0.2, Vector3(0, h * 0.95 + 0.3, 0), white)
			var tip_mesh := SphereMesh.new()
			tip_mesh.radius = 0.8
			tip_mesh.height = 1.6
			_mesh(c, tip_mesh, _glow_mat(col, 4.0), Vector3(0, h * 1.06, 0))
		"pod":
			var s := SphereMesh.new()
			s.radius = r
			s.height = h * 1.6
			_mesh(c, s, glass, Vector3(0, h * 0.55, 0))
			_torus(c, r * 0.95, r * 1.05, Vector3(0, h * 0.3, 0), _glow_mat(col, 2.0))
			_box(c, Vector3(4, 3, 0.2), Vector3(0, 1.8, d * 0.46), _glow_mat(col, 1.2))
		"sky_garden":
			for i in 4:
				var y := h * (i + 1) / 4.0
				var pr := r * (1.25 - i * 0.12)
				_cyl(c, pr, pr * 0.9, 1.2, Vector3(0, y, 0), white)
				_cyl(c, pr * 0.95, pr * 0.95, 0.3, Vector3(0, y + 0.75, 0), green)
				_torus(c, pr * 0.98, pr * 1.02, Vector3(0, y - 0.4, 0), _glow_mat(col, 1.8))
				for k in 5:
					var a := TAU * k / 5.0 + i
					var tp := Vector3(cos(a) * pr * 0.6, y + 0.9, sin(a) * pr * 0.6)
					_cyl(c, 0.12, 0.15, 1.6, tp + Vector3(0, 0.8, 0), _m(ArtStyle.sw("wood"), 0.9, 0.0), 6)
					var crown := SphereMesh.new()
					crown.radius = 1.2
					crown.height = 2.2
					_mesh(c, crown, green, tp + Vector3(0, 2.2, 0))
			_cyl(c, r * 0.18, r * 0.2, h, Vector3(0, h / 2, 0), glass)
		"dome":
			var s2 := SphereMesh.new()
			s2.radius = r * 1.15
			s2.height = r * 1.15
			s2.is_hemisphere = true
			var dome := _mesh(c, s2, glass, Vector3(0, 0.3, 0))
			dome.scale = Vector3(1, maxf(1.0, h / (r * 1.15)), 1)
			for i in 3:
				var ring := _torus(c, r * (1.1 - i * 0.25), r * (1.14 - i * 0.25), Vector3(0, 0.6 + i * h * 0.28, 0), _glow_mat(col, 2.4))
				ring.scale = Vector3(1, 0.4, 1)
		"pad":
			_cyl(c, r * 0.5, r * 0.6, h, Vector3(0, h / 2, 0), white)
			_cyl(c, r * 1.2, r * 1.2, 0.6, Vector3(0, h + 0.3, 0), _m(ArtStyle.sw("charcoal"), 0.6, 0.2))
			_torus(c, r * 1.15, r * 1.22, Vector3(0, h + 0.7, 0), _glow_mat(col, 2.5))
			for i in 4:
				var dn := Node3D.new()
				_box(dn, Vector3(1.4, 0.3, 1.4), Vector3.ZERO, _m(ArtStyle.sw("graphite"), 0.4, 0.5))
				for sx in [-0.8, 0.8]:
					for sz in [-0.8, 0.8]:
						_cyl(dn, 0.35, 0.35, 0.05, Vector3(sx, 0.2, sz), _glow_mat(col, 1.5), 12)
				c.add_child(dn)
				_drones.append({"n": dn, "ph": TAU * i / 4.0, "r": r * 1.6 + i * 3.0, "y": h + 6.0 + i * 2.0})
		"ring":
			_box(c, Vector3(w * 0.8, h * 0.4, d * 0.5), Vector3(0, h * 0.2 + 0.3, 0), glass)
			var ring2 := _torus(c, r * 1.1, r * 1.3, Vector3(0, h * 0.7, 0), _glow_mat(col, 3.0))
			ring2.rotation.x = PI / 2
			_spin.append([ring2, 0.3])
			var inner := _torus(c, r * 0.8, r * 0.9, Vector3(0, h * 0.7, 0), _m(ArtStyle.sw("fog_blue"), 0.2, 0.8))
			inner.rotation.x = PI / 2
			_spin.append([inner, -0.5])
		"space":
			# 发射塔 + 火箭 + 巨型光环
			_box(c, Vector3(4, h, 4), Vector3(r * 0.9, h / 2, 0), _m(ArtStyle.sw("red"), 0.6, 0.4))
			for i in int(h / 8):
				_box(c, Vector3(6, 0.3, 0.3), Vector3(r * 0.9 - 2, 4 + i * 8, 0), white)
			_cyl(c, 3.0, 3.0, h * 0.8, Vector3(0, h * 0.4 + 0.3, 0), white)
			_cyl(c, 0.0, 3.0, h * 0.15, Vector3(0, h * 0.875 + 0.3, 0), _m(col, 0.4, 0.3))
			for k in 4:
				var fin := _box(c, Vector3(0.4, 8, 4), Vector3(0, 4.3, 0), _m(col, 0.4, 0.3))
				fin.rotation.y = TAU * k / 4.0
				fin.position = Vector3(cos(TAU * k / 4.0) * 3.2, 4.3, sin(TAU * k / 4.0) * 3.2)
			var halo := _torus(c, r * 1.6, r * 1.75, Vector3(0, h * 0.5, 0), _glow_mat(col, 2.5))
			halo.rotation.z = 0.35
			_spin.append([halo, 0.15])
		_:
			_box(c, Vector3(w * 0.8, h, d * 0.8), Vector3(0, h / 2, 0), glass)
	# 顶部灯带 + 名牌
	var lbl := Label3D.new()
	lbl.text = "%s %s" % [str((State.ftype(str(data.get("kind", ""))).get("appearance", {}) as Dictionary).get("icon", "✨")), str(data.get("name", ""))]
	lbl.font = UITheme.font_bold()
	lbl.font_size = 72
	lbl.pixel_size = 0.02
	lbl.outline_size = 12
	lbl.modulate = col.lightened(0.5)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(0, h + 5.0, 0)
	c.add_child(lbl)
	# 碰撞
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w * 0.7, minf(h, 40.0), d * 0.7)
	cs.shape = bs
	cs.position.y = minf(h, 40.0) / 2
	body.add_child(cs)
	add_child(body)


func _process(delta: float) -> void:
	_t += delta
	for s in _spin:
		(s[0] as Node3D).rotate_y(float(s[1]) * delta)
	for dr in _drones:
		var a := _t * 0.5 + float(dr["ph"])
		(dr["n"] as Node3D).position = Vector3(cos(a) * float(dr["r"]), float(dr["y"]) + sin(_t * 2.0 + a) * 1.0, sin(a) * float(dr["r"]))


func set_night(n: float) -> void:
	for g in _glow:
		(g[0] as StandardMaterial3D).emission_energy_multiplier = float(g[1]) * (0.5 + n * 1.5)


func apply_status(st: String) -> void:
	if st == "construction":
		var prog := 0.35
		if data.get("ext") is Dictionary:
			prog = float((data["ext"] as Dictionary).get("progress", 0.35))
		_content.scale = Vector3(1, clampf(0.06 + prog * 0.94, 0.06, 1.0), 1)
		if _scaffold == null:
			_scaffold = Node3D.new()
			add_child(_scaffold)
			var y := _m(ArtStyle.sw("amber"), 0.5, 0.3)
			var h := float(data.get("h", 40))
			var w := float(data.get("w", 30))
			_box(_scaffold, Vector3(0.8, h * 0.8 + 14, 0.8), Vector3(w / 2 + 4, (h * 0.8 + 14) / 2, 0), y)
			_box(_scaffold, Vector3(w + 12, 0.6, 0.6), Vector3(w / 2 - w / 2, h * 0.8 + 14, 0), y)
	else:
		_content.scale = Vector3.ONE
		if _scaffold:
			_scaffold.queue_free()
			_scaffold = null


