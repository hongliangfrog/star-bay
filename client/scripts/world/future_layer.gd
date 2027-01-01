extends Node3D
## 城市未来感表现层（v8）：随纪元逐级出现——
##   纪元 1 繁华都市：高楼顶部航空警示灯、夜空探照灯
##   纪元 2 智慧城市：主干道上空的数据光带、悬浮广告屏
##   纪元 3 未来之城：无人机群穿梭、磁悬浮光轨
##   纪元 4 星际港湾：飞行汽车车流、天空中的轨道光环
## 纪元跃迁时播放全城光效（evolution_event kind=era）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
var era := 0
var _root: Node3D
var _drones: Array = []
var _cars: Array = []
var _beams: Array = []
var _t := 0.0
var _flash := 0.0
var _flash_col := Color.WHITE
var _map: Dictionary = {}


func _ready() -> void:
	State.server_msg.connect(_on_msg)


func setup(map: Dictionary, e: int) -> void:
	_map = map
	era = e
	_rebuild()


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) == "evolution_event" and str(m.get("kind", "")) == "era":
		era = int(m.get("era", era))
		_flash = 1.0
		_flash_col = Color.html(str(m.get("color", "#ffffff")))
		_rebuild()


func _m(c: Color, e := 2.0, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c, alpha)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	return mi


func _rebuild() -> void:
	if _root:
		_root.queue_free()
	_root = Node3D.new()
	add_child(_root)
	_drones.clear()
	_cars.clear()
	_beams.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 8808
	var roads: Dictionary = _map.get("roads", {})
	# 纪元 1：高楼警示灯 + 探照灯
	if era >= 1:
		for b in State.buildings.values():
			var h := float(b.get("h", 0))
			if h >= 50:
				_box(_root, Vector3(0.6, 0.6, 0.6), Vector3(float(b["x"]), h + 1.2, float(b["z"])), _m(ArtStyle.sw("signal_red"), 4.0))
		for p in [Vector3(-40, 0, -40), Vector3(230, 0, -80), Vector3(0, 0, -270)]:
			var beam := _box(_root, Vector3(1.2, 260, 1.2), p + Vector3(0, 130, 0), _m(ArtStyle.sw("lamp_cool"), 1.2, 0.18))
			_beams.append(beam)
	# 纪元 2：主干道上空的数据光带 + 悬浮广告屏
	if era >= 2:
		for axis in ["vertical", "horizontal"]:
			for r in roads.get(axis, []):
				if float(r.get("width", 9)) < 12:
					continue
				var c := float(r["x"] if axis == "vertical" else r["z"])
				var span: Array = r.get("span", [-160, 160])
				var L := float(span[1]) - float(span[0])
				var mid := (float(span[0]) + float(span[1])) / 2
				var pos := Vector3(c, 22, mid) if axis == "vertical" else Vector3(mid, 22, c)
				var size := Vector3(0.4, 0.15, L) if axis == "vertical" else Vector3(L, 0.15, 0.4)
				_box(_root, size, pos, _m(ArtStyle.sw("neon_cyan"), 3.0, 0.8))
		for i in 6:
			var ad := Node3D.new()
			ad.position = Vector3(rng.randf_range(-150, 320), rng.randf_range(35, 60), rng.randf_range(-300, 150))
			var cols := [ArtStyle.sw("neon_pink"), ArtStyle.sw("neon_cyan"), ArtStyle.sw("amber")]
			_box(ad, Vector3(12, 6.5, 0.3), Vector3.ZERO, _m(cols[i % 3], 2.2, 0.85))
			var l := Label3D.new()
			l.text = ["星湾 · 未来已来", "SMART STARBAY", "城市大脑 在线", "星湾 AI 规划院", "明天会更好", "STARBAY 2050"][i]
			l.font_size = 120
			l.pixel_size = 0.03
			l.position = Vector3(0, 0, 0.3)
			l.modulate = ArtStyle.sw("white")
			ad.add_child(l)
			_root.add_child(ad)
			_drones.append({"n": ad, "base": ad.position, "ph": rng.randf() * TAU, "kind": "ad"})
	# 纪元 3：无人机群 + 磁悬浮光轨
	if era >= 3:
		for i in 24:
			var dn := _box(_root, Vector3(1.0, 0.25, 1.0), Vector3.ZERO, _m(ArtStyle.sw("amber"), 3.0))
			_drones.append({"n": dn, "base": Vector3(rng.randf_range(-300, 400), rng.randf_range(30, 70), rng.randf_range(-400, 250)),
				"ph": rng.randf() * TAU, "kind": "drone", "r": rng.randf_range(20, 80), "sp": rng.randf_range(0.2, 0.5)})
		var ring_pts := [Vector3(-200, 30, -300), Vector3(350, 30, -300), Vector3(350, 30, 150), Vector3(-200, 30, 150)]
		for i in 4:
			var a: Vector3 = ring_pts[i]
			var b: Vector3 = ring_pts[(i + 1) % 4]
			var seg := _box(_root, Vector3(0.8, 0.5, a.distance_to(b)), (a + b) / 2, _m(ArtStyle.sw("neon_cyan"), 3.5))
			seg.look_at_from_position((a + b) / 2, b, Vector3.UP)
	# 纪元 4：飞行汽车车流 + 轨道光环
	if era >= 4:
		for i in 30:
			var car := Node3D.new()
			_box(car, Vector3(1.8, 0.8, 3.6), Vector3.ZERO, _m(ArtStyle.sw("fog_blue"), 0.6))
			_box(car, Vector3(1.6, 0.2, 0.2), Vector3(0, 0, 1.9), _m(ArtStyle.sw("lamp_soft"), 5.0))
			_box(car, Vector3(1.6, 0.2, 0.2), Vector3(0, 0, -1.9), _m(ArtStyle.sw("signal_red"), 5.0))
			_root.add_child(car)
			var lane := i % 3
			_cars.append({"n": car, "y": 45 + lane * 12, "z": -250 + (i % 6) * 70, "x0": rng.randf_range(-400, 400),
				"sp": rng.randf_range(18, 32) * (1 if i % 2 == 0 else -1)})
		var halo := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 480
		t.outer_radius = 486
		t.rings = 96
		t.ring_segments = 6
		halo.mesh = t
		halo.material_override = _m(ArtStyle.sw("neon_pink"), 2.5, 0.6)
		halo.position = Vector3(50, 260, -80)
		halo.rotation.x = 0.4
		_root.add_child(halo)
		_beams.append(halo)


func _process(delta: float) -> void:
	_t += delta
	for d in _drones:
		var n: Node3D = d["n"]
		var base: Vector3 = d["base"]
		if d["kind"] == "ad":
			n.position = base + Vector3(0, sin(_t * 0.6 + float(d["ph"])) * 1.5, 0)
			n.rotation.y = _t * 0.1 + float(d["ph"])
		else:
			var a := _t * float(d["sp"]) + float(d["ph"])
			n.position = base + Vector3(cos(a) * float(d["r"]), sin(a * 2.0) * 4.0, sin(a) * float(d["r"]))
	for c in _cars:
		var n2: Node3D = c["n"]
		var x := wrapf(float(c["x0"]) + _t * float(c["sp"]), -450, 450)
		n2.position = Vector3(x, float(c["y"]), float(c["z"]))
		n2.rotation.y = PI / 2 if float(c["sp"]) > 0 else -PI / 2
	for i in _beams.size():
		var b: Node3D = _beams[i]
		if b is MeshInstance3D and (b as MeshInstance3D).mesh is BoxMesh:
			b.rotation.z = sin(_t * 0.4 + i) * 0.35
			b.rotation.x = cos(_t * 0.3 + i) * 0.2
		else:
			b.rotation.y += delta * 0.02
	# 纪元跃迁光效：探照灯与光带短暂增亮（全屏闪光由 EvolutionUI 负责）
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 0.35)


