extends RefCounted
## 程序化低多边形车辆外观：车身、车舱、车窗、车轮、车灯。参数来自 content/vehicles。


const ArtStyle := preload("res://scripts/core/art_style.gd")
static func _m(c: Color, rough := 0.4, metal := 0.3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi


## v26：车型 → Kenney Car Kit 模型（CC0）
const KIT_MODELS := {
	"compact": ["sedan", "hatchback-sports"], "suv": ["suv", "suv-luxury"], "ev_mini": ["hatchback-sports"], "van": ["van", "delivery"],
	"taxi": ["taxi"], "police": ["police"], "ambulance": ["ambulance"], "truck": ["truck", "garbage-truck"], "sports": ["sedan-sports", "race"],
	"race": ["race", "race-future"], "fire": ["firetruck"],
}


static var _paint_cache: Dictionary = {}


## 用套件模型拼车：车身按规格长度等比缩放，四个轮子拆出来放进 "Wheels"（可转动），加车灯。失败返回 null。
static func _build_kit(car: Dictionary, spec: Dictionary) -> Node3D:
	if not Settings.kit_art:
		return null
	var KitLib = load("res://scripts/world/kit_lib.gd")
	var KitCity = load("res://scripts/world/kit_city.gd")
	var model := str(car.get("model", spec.get("id", "compact")))
	var list: Array = KIT_MODELS.get(model, KIT_MODELS["compact"])
	var name: String = list[absi(hash(str(car.get("id", car.get("color", ""))))) % list.size()]
	var p: String = KitLib.path("kenney_cars", name)
	var ps: PackedScene = KitLib.scene(p)
	if ps == null:
		return null
	var body: Dictionary = spec.get("body", {"len": 4.2, "wid": 1.8, "hgt": 1.45})
	var L := float(body.get("len", 4.2))
	var a: AABB = KitLib.aabb(p)
	var k := L / maxf(a.size.z, 0.01)
	var root := Node3D.new()
	root.name = "Car"
	var inst: Node3D = ps.instantiate()
	inst.scale = Vector3.ONE * k
	inst.position = Vector3(-(a.position.x + a.size.x / 2) * k, -a.position.y * k + 0.02, -(a.position.z + a.size.z / 2) * k)
	root.add_child(inst)
	# 车漆重着色（Kenney 车身色是图集里的高饱和色）
	var col := Color.html(str(car.get("color", "#d94a4a")))
	var mats: Array = []
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		for i in (mi as MeshInstance3D).mesh.get_surface_count():
			var src: Material = (mi as MeshInstance3D).mesh.surface_get_material(i)
			if src is BaseMaterial3D and (src as BaseMaterial3D).albedo_texture:
				var repaint := model not in ["taxi", "police", "ambulance", "fire"]
				var ck := "%s|%s" % [col.to_html() if repaint else "-", str((src as BaseMaterial3D).albedo_texture.get_rid())]
				var m: ShaderMaterial = _paint_cache.get(ck)
				if m == null:
					m = (KitCity.kit_material(src, Color.WHITE, 0.0, false, 0.0, false) as ShaderMaterial).duplicate()
					if repaint:
						m.set_shader_parameter("paint", col)
						m.set_shader_parameter("paint_k", 1.0)
					m.set_shader_parameter("rough", 0.45)
					_paint_cache[ck] = m
				(mi as MeshInstance3D).set_surface_override_material(i, m)
				mats.append(m)
	# 轮子：移到 Wheels 下（保持世界位置），原地绕本地 X 轴转动 → 这里包一层枢轴
	var wheels := Node3D.new()
	wheels.name = "Wheels"
	root.add_child(wheels)
	for w in inst.find_children("wheel*", "Node3D", true, false):
		var wn := w as Node3D
		var gx := inst.transform * wn.transform
		var pivot := Node3D.new()
		pivot.transform = Transform3D(Basis(), gx.origin)
		wheels.add_child(pivot)
		wn.get_parent().remove_child(wn)
		wn.owner = null  # 4.7：改父前清 owner，避免 packed-scene owner 不一致警告刷屏
		pivot.add_child(wn)
		wn.transform = Transform3D(gx.basis, Vector3.ZERO)
		pivot.set_meta("kit_wheel", true)
	# 车灯（发光块贴在车头 / 车尾）
	var W := a.size.x * k
	var H := a.size.y * k
	var lights := Node3D.new()
	lights.name = "Lights"
	root.add_child(lights)
	var head := StandardMaterial3D.new()
	head.albedo_color = ArtStyle.sw("cream")
	head.emission_enabled = true
	head.emission = ArtStyle.sw("lamp_soft")
	head.emission_energy_multiplier = 0.4
	var tail := StandardMaterial3D.new()
	tail.albedo_color = ArtStyle.sw("signal_red")
	tail.emission_enabled = true
	tail.emission = Color(1, 0.1, 0.05)
	tail.emission_energy_multiplier = 0.6
	for sx in [-1, 1]:
		_box(lights, Vector3(W * 0.16, H * 0.07, 0.04), Vector3(sx * W * 0.32, H * 0.42, L / 2 + 0.02), head).name = "Head"
		_box(lights, Vector3(W * 0.16, H * 0.07, 0.04), Vector3(sx * W * 0.32, H * 0.45, -L / 2 - 0.02), tail).name = "Tail"
	root.set_meta("head_mat", head)
	root.set_meta("tail_mat", tail)
	root.set_meta("kit", true)
	return root


## 返回车辆节点；子节点 "Lights" 可切换车灯、"Wheels" 可旋转
static func build(car: Dictionary, spec: Dictionary) -> Node3D:
	var kit := _build_kit(car, spec)
	if kit != null:
		return kit
	var body: Dictionary = spec.get("body", {"len": 4.2, "wid": 1.8, "hgt": 1.45, "cabin": 0.55})
	var L := float(body.get("len", 4.2))
	var Wd := float(body.get("wid", 1.8))
	var H := float(body.get("hgt", 1.45))
	var cabin := float(body.get("cabin", 0.55))
	var col := Color.html(str(car.get("color", "#d94a4a")))
	var root := Node3D.new()
	root.name = "Car"
	var paint := _m(col, 0.25, 0.5)
	var dark := _m(ArtStyle.sw("ink"), 0.6, 0.1)
	var glass := _m(ArtStyle.sw("roof_slate"), 0.05, 0.6)
	# 车身（前后分开：车头略低）
	var base_h := H * 0.45
	_box(root, Vector3(Wd, base_h, L), Vector3(0, 0.35 + base_h / 2, 0), paint)
	# 车舱
	var cab_len := L * cabin
	var cab := _box(root, Vector3(Wd * 0.88, H - base_h - 0.05, cab_len), Vector3(0, 0.35 + base_h + (H - base_h) / 2 - 0.03, -L * 0.04), paint)
	# 车窗（四周贴一层玻璃）
	_box(root, Vector3(Wd * 0.9, (H - base_h) * 0.62, cab_len * 0.92), cab.position + Vector3(0, 0.02, 0), glass)
	# 保险杠
	_box(root, Vector3(Wd * 1.02, 0.18, 0.22), Vector3(0, 0.45, L / 2), dark)
	_box(root, Vector3(Wd * 1.02, 0.18, 0.22), Vector3(0, 0.45, -L / 2), dark)
	# 车轮
	var wheels := Node3D.new()
	wheels.name = "Wheels"
	root.add_child(wheels)
	var tire := CylinderMesh.new()
	tire.top_radius = 0.36
	tire.bottom_radius = 0.36
	tire.height = 0.26
	tire.radial_segments = 12
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var wmi := MeshInstance3D.new()
			wmi.mesh = tire
			wmi.material_override = dark
			wmi.rotation.z = PI / 2
			wmi.position = Vector3(sx * (Wd / 2 - 0.08), 0.36, sz * (L / 2 - 0.75))
			wheels.add_child(wmi)
	# 车灯
	var lights := Node3D.new()
	lights.name = "Lights"
	root.add_child(lights)
	var head := StandardMaterial3D.new()
	head.albedo_color = ArtStyle.sw("cream")
	head.emission_enabled = true
	head.emission = ArtStyle.sw("lamp_soft")
	head.emission_energy_multiplier = 0.4
	var tail := StandardMaterial3D.new()
	tail.albedo_color = ArtStyle.sw("signal_red")
	tail.emission_enabled = true
	tail.emission = Color(1, 0.1, 0.05)
	tail.emission_energy_multiplier = 0.6
	for sx in [-1, 1]:
		_box(lights, Vector3(0.35, 0.14, 0.06), Vector3(sx * Wd * 0.34, 0.35 + base_h * 0.7, L / 2 + 0.01), head).name = "Head"
		_box(lights, Vector3(0.35, 0.14, 0.06), Vector3(sx * Wd * 0.34, 0.35 + base_h * 0.7, -L / 2 - 0.01), tail).name = "Tail"
	root.set_meta("head_mat", head)
	root.set_meta("tail_mat", tail)
	return root


static func set_lights(car_node: Node3D, night: float, braking: bool) -> void:
	var head: StandardMaterial3D = car_node.get_meta("head_mat", null)
	var tail: StandardMaterial3D = car_node.get_meta("tail_mat", null)
	if head:
		head.emission_energy_multiplier = 0.3 + night * 3.0
	if tail:
		tail.emission_energy_multiplier = (2.5 if braking else 0.4 + night * 1.2)
