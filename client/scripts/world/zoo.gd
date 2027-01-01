extends Node3D
## 动物园（v7）：入口牌坊 + 园路 + 6 个展区（长颈鹿 / 大象 / 熊猫 / 企鹅 / 狮子 / 火烈鸟），程序化动物带简单动画（踱步 / 低头 / 摇摆）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

var data: Dictionary
var _animals: Array = []      # [{node, home, r, speed, phase, kind}]
var _t := 0.0


func setup(b: Dictionary) -> void:
	data = b
	position = Vector3(float(b["x"]), 0, float(b["z"]))
	_build()


func _m(c: Color, r := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	return m


func _box(p: Node3D, size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _sph(p: Node3D, r: float, pos: Vector3, m: Material, sy := 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	s.radial_segments = 10
	s.rings = 6
	mi.mesh = s
	mi.material_override = m
	mi.position = pos
	mi.scale = Vector3(1, sy, 1)
	p.add_child(mi)
	return mi


func _cyl(p: Node3D, r: float, h: float, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 8
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _label(p: Node3D, text: String, pos: Vector3, size := 56) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UITheme.font_bold()
	l.font_size = size
	l.pixel_size = 0.014
	l.outline_size = 10
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.position = pos
	p.add_child(l)


func _build() -> void:
	var w := float(data.get("w", 150))
	var d := float(data.get("d", 70))
	_box(self, Vector3(w, 0.1, d), Vector3(0, 0.05, 0), _m(ArtStyle.sw("grass"), 0.95))
	# 园路（十字 + 环）
	var path_m := _m(ArtStyle.sw("wheat"), 0.9)
	_box(self, Vector3(w - 6, 0.06, 4), Vector3(0, 0.12, 0), path_m)
	_box(self, Vector3(4, 0.06, d - 6), Vector3(0, 0.12, 0), path_m)
	# 入口牌坊（北侧，朝河）
	var gate := Node3D.new()
	gate.position = Vector3(0, 0, -d / 2)
	add_child(gate)
	var red := _m(ArtStyle.sw("red"), 0.6)
	for sx in [-4.5, 4.5]:
		_box(gate, Vector3(1.0, 7, 1.0), Vector3(sx, 3.5, 0), red)
	_box(gate, Vector3(12, 1.4, 1.6), Vector3(0, 7.4, 0), _m(ArtStyle.sw("forest"), 0.6))
	_label(gate, "🦒 星湾动物园", Vector3(0, 9.2, 0), 90)
	# 围栏
	var fence := _m(ArtStyle.sw("wood"), 0.8)
	for sx in [-1, 1]:
		_box(self, Vector3(0.3, 1.6, d), Vector3(sx * w / 2, 0.8, 0), fence)
	_box(self, Vector3(w, 1.6, 0.3), Vector3(0, 0.8, d / 2), fence)
	# 展区：左右各 3 个
	var zones := [
		["giraffe", "长颈鹿", ArtStyle.sw("wheat")], ["elephant", "亚洲象", ArtStyle.sw("clay")], ["panda", "大熊猫", ArtStyle.sw("leaf")],
		["penguin", "企鹅馆", ArtStyle.sw("fog_blue")], ["lion", "狮子", ArtStyle.sw("wheat")], ["flamingo", "火烈鸟", ArtStyle.sw("glass")],
	]
	var zw := (w - 12) / 3.0
	var zd := (d - 10) / 2.0
	for i in zones.size():
		var col := i % 3
		var row := i / 3
		var c := Vector3(-w / 2 + 4 + zw * (col + 0.5), 0, (-1 if row == 0 else 1) * (zd / 2 + 2.5))
		var z: Array = zones[i]
		_enclosure(c, zw - 4, zd - 3, z[2], str(z[1]))
		var n: int = int({"giraffe": 2, "elephant": 2, "panda": 2, "penguin": 6, "lion": 2, "flamingo": 7}[z[0]])
		for k in n:
			var a := _animal(str(z[0]))
			a.position = c + Vector3(randf_range(-zw * 0.3, zw * 0.3), 0.1, randf_range(-zd * 0.25, zd * 0.25))
			a.rotation.y = randf() * TAU
			add_child(a)
			_animals.append({"node": a, "home": c, "r": Vector2((zw - 6) * 0.4, (zd - 5) * 0.4), "speed": randf_range(0.3, 0.9),
				"phase": randf() * TAU, "kind": z[0], "target": a.position})


func _enclosure(c: Vector3, w: float, d: float, ground: Color, name_: String) -> void:
	_box(self, Vector3(w, 0.14, d), c + Vector3(0, 0.08, 0), _m(ground, 0.95))
	var rail := _m(ArtStyle.sw("stone_dark"), 0.5)
	for sx in [-1, 1]:
		_box(self, Vector3(0.12, 1.2, d), c + Vector3(sx * w / 2, 0.6, 0), rail)
	for sz in [-1, 1]:
		_box(self, Vector3(w, 1.2, 0.12), c + Vector3(0, 0.6, sz * d / 2), rail)
	# 展区里的树 / 岩石 / 水池
	_sph(self, 1.4, c + Vector3(w * 0.3, 0.7, -d * 0.25), _m(ArtStyle.sw("slate"), 0.95), 0.6)
	_cyl(self, 0.2, 3, c + Vector3(-w * 0.32, 1.5, d * 0.25), _m(ArtStyle.sw("wood")))
	_sph(self, 1.8, c + Vector3(-w * 0.32, 3.8, d * 0.25), _m(ArtStyle.sw("leaf"), 0.9))
	var pond := _cyl(self, 2.2, 0.08, c + Vector3(w * 0.25, 0.18, d * 0.25), _m(ArtStyle.sw("water"), 0.1))
	pond.scale = Vector3(1, 1, 0.7)
	# 介绍牌
	_box(self, Vector3(1.6, 1.0, 0.1), c + Vector3(0, 1.4, -d / 2 - 0.6), _m(ArtStyle.sw("cream")))
	_label(self, name_, c + Vector3(0, 2.6, -d / 2 - 0.6), 64)


func _animal(kind: String) -> Node3D:
	var n := Node3D.new()
	match kind:
		"giraffe":
			var y := _m(ArtStyle.sw("gold"))
			_box(n, Vector3(0.9, 0.9, 1.8), Vector3(0, 2.0, 0), y)
			for sx in [-0.3, 0.3]:
				for sz in [-0.6, 0.6]:
					_box(n, Vector3(0.14, 1.6, 0.14), Vector3(sx, 0.8, sz), y)
			var neck := _box(n, Vector3(0.3, 2.4, 0.3), Vector3(0, 3.4, 0.8), y)
			neck.rotation.x = 0.35
			neck.name = "Neck"
			_box(n, Vector3(0.35, 0.35, 0.7), Vector3(0, 4.6, 1.3), y)
			for i in 6:
				_box(n, Vector3(0.2, 0.2, 0.02), Vector3(randf_range(-0.3, 0.3), randf_range(1.7, 2.3), 0.91), _m(ArtStyle.sw("wood")))
		"elephant":
			var g := _m(ArtStyle.sw("gray"))
			_box(n, Vector3(1.6, 1.5, 2.4), Vector3(0, 1.8, 0), g)
			for sx in [-0.5, 0.5]:
				for sz in [-0.8, 0.8]:
					_cyl(n, 0.28, 1.2, Vector3(sx, 0.6, sz), g)
			_box(n, Vector3(1.1, 1.1, 0.9), Vector3(0, 2.2, 1.5), g)
			for sx in [-0.75, 0.75]:
				_box(n, Vector3(0.1, 0.9, 0.8), Vector3(sx, 2.2, 1.3), g)
			var trunk := _box(n, Vector3(0.22, 1.2, 0.22), Vector3(0, 1.4, 2.0), g)
			trunk.name = "Trunk"
		"panda":
			var wh := _m(ArtStyle.sw("offwhite"))
			var bk := _m(ArtStyle.sw("ink"))
			_sph(n, 0.55, Vector3(0, 0.6, 0), wh, 0.9)
			_sph(n, 0.36, Vector3(0, 1.05, 0.35), wh)
			for sx in [-0.22, 0.22]:
				_sph(n, 0.1, Vector3(sx, 1.35, 0.3), bk)
				_sph(n, 0.08, Vector3(sx * 0.7, 1.08, 0.64), bk)
				_sph(n, 0.18, Vector3(sx * 1.6, 0.35, 0.3), bk)
		"penguin":
			_sph(n, 0.25, Vector3(0, 0.4, 0), _m(ArtStyle.sw("ink")), 1.5)
			_sph(n, 0.18, Vector3(0, 0.38, 0.1), _m(ArtStyle.sw("white")), 1.4)
			_box(n, Vector3(0.08, 0.05, 0.12), Vector3(0, 0.62, 0.22), _m(ArtStyle.sw("orange")))
		"lion":
			var t := _m(ArtStyle.sw("lamp_warm"))
			_box(n, Vector3(0.8, 0.8, 1.7), Vector3(0, 0.9, 0), t)
			for sx in [-0.28, 0.28]:
				for sz in [-0.6, 0.6]:
					_box(n, Vector3(0.18, 0.6, 0.18), Vector3(sx, 0.3, sz), t)
			_sph(n, 0.62, Vector3(0, 1.3, 0.9), _m(ArtStyle.sw("wood")))
			_sph(n, 0.38, Vector3(0, 1.3, 1.2), t)
		"flamingo":
			var p := _m(ArtStyle.sw("pink"))
			_sph(n, 0.28, Vector3(0, 1.15, 0), p, 0.8)
			_cyl(n, 0.025, 0.9, Vector3(0.05, 0.45, 0), p)
			var neck := _box(n, Vector3(0.06, 0.6, 0.06), Vector3(0, 1.5, 0.18), p)
			neck.rotation.x = 0.4
			_sph(n, 0.1, Vector3(0, 1.8, 0.3), p)
	return n


func _process(delta: float) -> void:
	_t += delta
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(global_position) > 260.0:
		return
	for a in _animals:
		var n: Node3D = a["node"]
		var tgt: Vector3 = a["target"]
		var to := tgt - n.position
		to.y = 0
		if to.length() < 0.3:
			var home: Vector3 = a["home"]
			var r: Vector2 = a["r"]
			a["target"] = home + Vector3(randf_range(-r.x, r.x), 0.1, randf_range(-r.y, r.y))
			if randf() < 0.5:
				a["pause"] = randf_range(2.0, 6.0)
			continue
		if float(a.get("pause", 0.0)) > 0.0:
			a["pause"] = float(a["pause"]) - delta
			var neck = n.get_node_or_null("Neck")
			if neck:
				neck.rotation.x = 0.35 + sin(_t * 1.5 + float(a["phase"])) * 0.25
			var trunk = n.get_node_or_null("Trunk")
			if trunk:
				trunk.rotation.x = sin(_t * 2.0 + float(a["phase"])) * 0.4
			continue
		var dir := to.normalized()
		n.position += dir * float(a["speed"]) * delta
		n.rotation.y = lerp_angle(n.rotation.y, atan2(dir.x, dir.z), clampf(delta * 3.0, 0, 1))
		# 走路的起伏
		n.position.y = 0.1 + absf(sin(_t * 4.0 * float(a["speed"]) + float(a["phase"]))) * (0.08 if a["kind"] != "penguin" else 0.04)
		if a["kind"] == "penguin":
			n.rotation.z = sin(_t * 8.0 + float(a["phase"])) * 0.15


func set_night(_n: float) -> void:
	pass


func apply_status(_st: String) -> void:
	pass


