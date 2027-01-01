extends Node3D
## 根据服务器地图数据程序化生成 3D 小镇：地面、道路、人行道、斑马线、建筑、公园、广场、树木、路灯、街道家具。
## 统一低多边形风格；大量重复物体使用 MultiMesh 批量绘制。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const BuildingMesh := preload("res://scripts/world/building_mesh.gd")
const Landmarks := preload("res://scripts/world/landmarks.gd")
const AppearanceRegistry := preload("res://scripts/world/appearance_registry.gd")

const GROUND_SHADER := preload("res://shaders/ground.gdshader")
const ROAD_SHADER := preload("res://shaders/road.gdshader")
const WATER_SHADER := preload("res://shaders/water.gdshader")
const FOLIAGE_SHADER := preload("res://shaders/foliage.gdshader")

var map: Dictionary = {}
var building_nodes: Dictionary = {}      # id -> Node3D (BuildingMesh)
var lamp_lights: Array[OmniLight3D] = []
var lamp_bulb_mat: StandardMaterial3D
var ground_mat: ShaderMaterial
var road_mat: ShaderMaterial
var foliage_mat: ShaderMaterial
var tree_count_scale: float = 1.0
var _rng := RandomNumberGenerator.new()
var _static_root: Node3D
var _tree_points: Array = []
var landmarks: Node3D
var scenery: Node3D
const Scenery := preload("res://scripts/world/scenery.gd")
const TexLib := preload("res://scripts/core/tex_lib.gd")
const KitLib := preload("res://scripts/world/kit_lib.gd")
const KitCity := preload("res://scripts/world/kit_city.gd")
const InteriorManager := preload("res://scripts/interior/interior_manager.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
var walk_mat: ShaderMaterial
var kit_art := true
var _forest_from := 0


func build(data: Dictionary, quality: int) -> void:
	map = data
	for c in get_children():
		c.queue_free()
	building_nodes.clear()
	lamp_lights.clear()
	_tree_points.clear()
	_rng.seed = 20260927
	tree_count_scale = [0.5, 0.8, 1.0][clampi(quality, 0, 2)]
	kit_art = Settings.kit_art
	KitLib.enabled = kit_art
	_static_root = Node3D.new()
	_static_root.name = "Static"
	add_child(_static_root)
	_make_materials()
	_build_ground()
	_build_roads()
	for b in data.get("buildings", []):
		add_or_update_building(b)
	for p in data.get("plots", []):
		if p.get("used_by") == null:
			_build_plot(p)
	_build_lamps(quality)
	landmarks = Landmarks.new()
	landmarks.name = "Landmarks"
	add_child(landmarks)
	landmarks.build(data, quality)
	_build_static_landmarks()
	# v7：远山 / 山溪 / 小动物 / 街道设施与可撞物体
	scenery = Scenery.new()
	scenery.name = "Scenery"
	add_child(scenery)
	scenery.build(data, quality)
	_build_trees()
	_build_props()


func _make_materials() -> void:
	ground_mat = ShaderMaterial.new()
	ground_mat.shader = GROUND_SHADER
	road_mat = ShaderMaterial.new()
	road_mat.shader = ROAD_SHADER
	# v26：PBR 贴图（ambientCG）——草地 / 泥土 / 沥青 / 铺路石；缺失时着色器走程序化
	if not Settings.kit_art:
		return
	if TexLib.has("ground_grass"):
		ground_mat.set_shader_parameter("use_tex", 1.0)
		TexLib.bind(ground_mat, "ground_grass", "grass_")
		TexLib.bind(ground_mat, "ground_dirt", "dirt_")
	if TexLib.has("asphalt"):
		road_mat.set_shader_parameter("use_tex", 1.0)
		TexLib.bind(road_mat, "asphalt")
	if TexLib.has("sidewalk"):
		walk_mat = ShaderMaterial.new()
		walk_mat.shader = ROAD_SHADER
		walk_mat.set_shader_parameter("use_tex", 1.0)
		walk_mat.set_shader_parameter("is_walk", 1.0)
		walk_mat.set_shader_parameter("tile", 0.45)
		walk_mat.set_shader_parameter("detail_k", 0.8)
		walk_mat.set_shader_parameter("color", Palette.SIDEWALK)
		TexLib.bind(walk_mat, "sidewalk")
	foliage_mat = ShaderMaterial.new()
	foliage_mat.shader = FOLIAGE_SHADER
	lamp_bulb_mat = StandardMaterial3D.new()
	lamp_bulb_mat.albedo_color = ArtStyle.sw("lamp_soft")
	lamp_bulb_mat.emission_enabled = true
	lamp_bulb_mat.emission = ArtStyle.sw("lamp_warm")
	lamp_bulb_mat.emission_energy_multiplier = 0.0


static func mat(color: Color, rough: float = 0.85, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material, cast_shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ----------------------------------------------------------------- 地面 ----
func _build_ground() -> void:
	var size := float(map.get("size", 400)) + 160.0
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	pm.subdivide_width = 8
	pm.subdivide_depth = 8
	mi.mesh = pm
	mi.material_override = ground_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, -0.02, 0)
	_static_root.add_child(mi)
	# 地面碰撞（主人公和车辆）：有限厚度的盒子，避免影响地下的室内空间（y = -500）；
	# 河道区域留空，由 Landmarks 提供河床 / 桥面碰撞
	var big := size + 900.0
	var rz0: float = Landmarks.RIVER_Z - Landmarks.RIVER_W / 2
	var rz1: float = Landmarks.RIVER_Z + Landmarks.RIVER_W / 2
	var north_d := (rz0 + big / 2)
	var south_d := (big / 2 - rz1)
	for part in [[north_d, -big / 2 + north_d / 2], [south_d, rz1 + south_d / 2]]:
		var fb := StaticBody3D.new()
		fb.collision_layer = 1
		var fcs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(big, 2.0, float(part[0]))
		fcs.shape = bs
		fb.add_child(fcs)
		fb.position = Vector3(0, 0.15 - 1.0, float(part[1]))
		_static_root.add_child(fb)
	# 区域底色：浅色铺装（居住/商业/办公）
	for z in map.get("zones", []):
		var r: Array = z["rect"]
		var zid := str(z["id"])
		if zid in ["park", "leisure", "reserve"]:
			continue
		var c := Palette.hexc(z.get("color", "#e0ddd4")).lerp(Palette.SIDEWALK, 0.5)
		var w := float(r[2]) - float(r[0])
		var d := float(r[3]) - float(r[1])
		var pad := 6.0
		_box(_static_root, Vector3(w - pad * 2, 0.06, d - pad * 2), Vector3((float(r[0]) + float(r[2])) / 2, 0.0, (float(r[1]) + float(r[3])) / 2),
			mat(c, 0.95), false)
	# 外围远景：低矮山丘
	for i in 26:
		var ang := TAU * i / 26.0 + _rng.randf() * 0.1
		var rad := size * 0.5 + _rng.randf_range(10, 80)
		var hill := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var hr := _rng.randf_range(40, 90)
		sm.radius = hr
		sm.height = hr * _rng.randf_range(0.5, 0.9)
		sm.radial_segments = 12
		sm.rings = 6
		hill.mesh = sm
		hill.material_override = mat(Palette.GRASS_DARK.lerp(ArtStyle.sw("slate"), _rng.randf() * 0.5), 1.0)
		hill.position = Vector3(cos(ang) * rad, -hr * 0.15, sin(ang) * rad)
		hill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_static_root.add_child(hill)


# ----------------------------------------------------------------- 道路 ----
func _build_roads() -> void:
	var roads: Dictionary = map.get("roads", {})
	var sidewalk_m: Material = walk_mat if walk_mat else mat(Palette.SIDEWALK, 0.9)
	var curb_m: Material = TexLib.material("concrete", Palette.CURB.lightened(0.1), 0.6) if TexLib.has("concrete") else mat(Palette.CURB, 0.9)
	var lane_m := mat(Palette.LANE, 0.7)
	var zebra_m := mat(ArtStyle.sw("offwhite"), 0.7)
	var root := Node3D.new()
	root.name = "Roads"
	_static_root.add_child(root)
	var verts: Array = roads.get("vertical", [])
	var hors: Array = roads.get("horizontal", [])
	var dash_transforms: Array[Transform3D] = []
	for r in verts:
		var x := float(r["x"])
		var w := float(r["width"])
		var s0 := float(r["span"][0]) - w / 2
		var s1 := float(r["span"][1]) + w / 2
		var len_ := s1 - s0
		var cz := (s0 + s1) / 2
		var road := _box(root, Vector3(w, 0.08, len_), Vector3(x, 0.03, cz), road_mat, false)
		road.name = "RoadV"
		for side in [-1, 1]:
			_box(root, Vector3(2.8, 0.18, len_), Vector3(x + side * (w / 2 + 1.4), 0.09, cz), sidewalk_m, false)
			_box(root, Vector3(0.25, 0.22, len_), Vector3(x + side * (w / 2 + 0.12), 0.11, cz), curb_m, false)
		var z := s0 + 3.0
		while z < s1 - 3.0:
			if not _near_cross(z, hors, "z"):
				dash_transforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.18, 1, 2.2)), Vector3(x, 0.08, z)))
			z += 6.0
	for r in hors:
		var zc := float(r["z"])
		var w := float(r["width"])
		var s0 := float(r["span"][0]) - w / 2
		var s1 := float(r["span"][1]) + w / 2
		var len_ := s1 - s0
		var cx := (s0 + s1) / 2
		_box(root, Vector3(len_, 0.081, w), Vector3(cx, 0.031, zc), road_mat, false)
		for side in [-1, 1]:
			_box(root, Vector3(len_, 0.18, 2.8), Vector3(cx, 0.09, zc + side * (w / 2 + 1.4)), sidewalk_m, false)
			_box(root, Vector3(len_, 0.22, 0.25), Vector3(cx, 0.11, zc + side * (w / 2 + 0.12)), curb_m, false)
		var x := s0 + 3.0
		while x < s1 - 3.0:
			if not _near_cross(x, verts, "x"):
				dash_transforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(2.2, 1, 0.18)), Vector3(x, 0.08, zc)))
			x += 6.0
	# 路口：铺满路面 + 斑马线
	var zebra_t: Array[Transform3D] = []
	for rv in verts:
		for rh in hors:
			var x := float(rv["x"])
			var z := float(rh["z"])
			var wv := float(rv["width"])
			var wh := float(rh["width"])
			_box(root, Vector3(wv + 5.6, 0.19, wh + 5.6), Vector3(x, 0.035, z), road_mat, false)
			# 四条斑马线
			for k in 5:
				var off := -wv / 2 + 1.0 + k * (wv - 2.0) / 4.0
				for sz in [-1, 1]:
					zebra_t.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.7, 1, 2.4)), Vector3(x + off, 0.14, z + sz * (wh / 2 + 1.6))))
				var off2 := -wh / 2 + 1.0 + k * (wh - 2.0) / 4.0
				for sx in [-1, 1]:
					zebra_t.append(Transform3D(Basis.IDENTITY.scaled(Vector3(2.4, 1, 0.7)), Vector3(x + sx * (wv / 2 + 1.6), 0.14, z + off2)))
	_multimesh(root, _unit_box(0.02), lane_m, dash_transforms, false)
	_multimesh(root, _unit_box(0.02), zebra_m, zebra_t, false)


func _near_cross(v: float, roads: Array, key: String) -> bool:
	for r in roads:
		if absf(float(r[key]) - v) < float(r["width"]) / 2 + 5.0:
			return true
	return false


func _unit_box(h: float) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = Vector3(1, h, 1)
	return bm


func _multimesh(parent: Node3D, mesh: Mesh, m: Material, xforms: Array, shadow: bool, colors: Array = []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi


# ----------------------------------------------------------------- 建筑 ----
func add_or_update_building(b: Dictionary) -> void:
	var bid := str(b["id"])
	var kind := str(b.get("kind", ""))
	if building_nodes.has(bid):
		var existing = building_nodes[bid]
		# v11：程序化脚手架 → 竣工：若资产清单有模型，换成模型
		if str(b.get("status", "open")) != "construction" and not existing.get_meta("from_asset", false) \
				and (preload("res://scripts/world/asset_library.gd").has_facility(b) \
				or (kit_art and not existing.get_meta("from_kit", false) and existing.get("_status") == "construction" \
					and KitCity.enabled() and not (kind in KitCity.SKIP))):
			existing.queue_free()
			building_nodes.erase(bid)
			add_or_update_building(b)
			return
		if "data" in existing and existing.data is Dictionary:
			existing.data = b
		if existing.has_method("apply_status"):
			existing.apply_status(str(b.get("status", "open")))
		return
	var node: Node3D
	if kind == "park":
		node = _build_park(b)
	elif kind == "plaza":
		node = _build_plaza(b)
	else:
		node = AppearanceRegistry.build(b, self)
	building_nodes[bid] = node
	# 占用了预留地块：移除空地围挡
	var plot_node := get_node_or_null("Plot_" + str(b.get("plot", "")))
	if plot_node:
		plot_node.queue_free()


## v29：城市地标（城堡 / 博物馆 / 大学 / 美术馆 / 城市展览馆），静态外观，不依赖服务器建筑数据
var static_landmarks: Array = []


func _build_static_landmarks() -> void:
	static_landmarks.clear()          # build() 会重建全部子节点：旧引用作废
	var root := Node3D.new()
	root.name = "StaticLandmarks"
	add_child(root)
	var scripts := {
		"castle_main": "res://scripts/world/castle.gd", "museum_main": "res://scripts/world/museum.gd",
		"university_main": "res://scripts/world/university.gd", "gallery_main": "res://scripts/world/gallery.gd",
		"expo_main": "res://scripts/world/city_expo.gd",
	}
	for bid in InteriorManager.STATIC_BUILDINGS:
		var b: Dictionary = InteriorManager.STATIC_BUILDINGS[bid]
		var n: Node3D = load(str(scripts[bid])).new()
		n.name = "B_" + bid
		root.add_child(n)
		n.call("setup", b)
		static_landmarks.append(n)
	# 入口步道：从 x=160 路东侧人行道（x≈167）铺到每座地标西门；门前立路牌
	var sm: Material = walk_mat if walk_mat else mat(Palette.SIDEWALK, 0.9)
	for bid in InteriorManager.STATIC_BUILDINGS:
		var b: Dictionary = InteriorManager.STATIC_BUILDINGS[bid]
		var door_x := float(b["x"]) - float(b["w"]) / 2.0
		var x0 := 167.0
		if door_x - x0 > 0.5:
			_box(root, Vector3(door_x - x0, 0.16, 5.0), Vector3((x0 + door_x) / 2.0, 0.08, float(b["z"])), sm, false)
		var post := Label3D.new()
		post.text = "%s %s →" % [InteriorManager.STATIC_ICONS.get(str(b["kind"]), ""), str(b["name"])]
		post.font = UITheme.font_bold()
		post.font_size = 56
		post.pixel_size = 0.012
		post.outline_size = 10
		post.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		post.position = Vector3(168.5, 3.2, float(b["z"]) + 3.2)
		root.add_child(post)
	var lbl := Label3D.new()
	lbl.text = "城市地标区 · 城堡 / 博物馆 / 展览馆 / 大学 / 美术馆"
	lbl.font = UITheme.font_bold()
	lbl.font_size = 64
	lbl.pixel_size = 0.016
	lbl.outline_size = 12
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(168.0, 6.0, 8.0)
	root.add_child(lbl)


var _night_sent := -1.0
var _night_t := 0.0


func set_night(night: float) -> void:
	# v77：main 每帧调用；夜晚值变化很慢 → 变化 > 0.01 或每 2 秒（窗灯按小时作息）才下发到全部建筑材质
	_night_t -= get_process_delta_time()
	if absf(night - _night_sent) < 0.01 and _night_t > 0.0:
		return
	_night_sent = night
	_night_t = 2.0
	for node in building_nodes.values():
		if node.has_method("set_night"):
			node.set_night(night)
	for node in static_landmarks:
		if is_instance_valid(node) and node.has_method("set_night"):
			node.set_night(night)


func _build_plot(p: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Plot_" + str(p["id"])
	add_child(root)
	var w := float(p["w"])
	var d := float(p["d"])
	root.position = Vector3(float(p["x"]), 0, float(p["z"]))
	_box(root, Vector3(w * 0.9, 0.08, d * 0.9), Vector3(0, 0.02, 0), mat(ArtStyle.sw("clay"), 1.0), false)
	# 围挡
	var fence_m := mat(ArtStyle.sw("offwhite"), 0.8)
	var stripe_m := mat(ArtStyle.sw("blue"), 0.8)
	for side in [-1, 1]:
		_box(root, Vector3(w * 0.9, 1.6, 0.12), Vector3(0, 0.8, side * d * 0.45), fence_m)
		_box(root, Vector3(0.12, 1.6, d * 0.9), Vector3(side * w * 0.45, 0.8, 0), fence_m)
		_box(root, Vector3(w * 0.9, 0.25, 0.14), Vector3(0, 1.3, side * d * 0.45), stripe_m, false)
		_box(root, Vector3(0.14, 0.25, d * 0.9), Vector3(side * w * 0.45, 1.3, 0), stripe_m, false)
	# 招牌
	var sign_lbl := Label3D.new()
	sign_lbl.text = "待开发地块"
	sign_lbl.font = preload("res://scripts/ui/ui_theme.gd").font_bold()
	sign_lbl.font_size = 64
	sign_lbl.pixel_size = 0.02
	sign_lbl.modulate = ArtStyle.sw("charcoal")
	sign_lbl.outline_size = 0
	sign_lbl.position = Vector3(0, 1.3, d * 0.45 + 0.1)
	root.add_child(sign_lbl)


func _build_park(b: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Park"
	add_child(root)
	var cx := float(b["x"])
	var cz := float(b["z"])
	var w := float(b["w"])
	var d := float(b["d"])
	root.position = Vector3(cx, 0, cz)
	# 草坪（更亮）
	var lawn := _box(root, Vector3(w, 0.1, d), Vector3(0, 0.02, 0), ground_mat, false)
	lawn.name = "Lawn"
	# 湖
	var lake := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = w * 0.18
	cm.bottom_radius = w * 0.18
	cm.height = 0.1
	cm.radial_segments = 40
	lake.mesh = cm
	var wm := ShaderMaterial.new()
	wm.shader = WATER_SHADER
	lake.material_override = wm
	lake.position = Vector3(w * 0.15, 0.08, -d * 0.12)
	lake.scale = Vector3(1.3, 1, 0.9)
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(lake)
	var rim := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = w * 0.19
	rm.bottom_radius = w * 0.195
	rm.height = 0.14
	rm.radial_segments = 40
	rim.mesh = rm
	rim.material_override = mat(ArtStyle.sw("silver"))
	rim.position = lake.position - Vector3(0, 0.02, 0)
	rim.scale = lake.scale
	root.add_child(rim)
	root.move_child(rim, 0)
	# 环形步道
	var path_m := mat(ArtStyle.sw("sand"), 0.95)
	var segs := 28
	for i in segs:
		var a0 := TAU * i / segs
		var r := w * 0.36
		var p := Vector3(cos(a0) * r, 0.1, sin(a0) * r * (d / w))
		var seg := _box(root, Vector3(3.2, 0.06, r * TAU / segs + 0.6), p, path_m, false)
		seg.rotation.y = -a0
	# 十字步道
	_box(root, Vector3(3.2, 0.06, d), Vector3(-w * 0.2, 0.09, 0), path_m, false)
	_box(root, Vector3(w, 0.06, 3.2), Vector3(0, 0.09, d * 0.25), path_m, false)
	# 凉亭
	var pav := Node3D.new()
	pav.position = Vector3(-w * 0.22, 0, d * 0.22)
	root.add_child(pav)
	var wood := mat(ArtStyle.sw("wood"))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(pav, Vector3(0.3, 3.0, 0.3), Vector3(sx * 2.2, 1.5, sz * 2.2), wood)
	var roof := MeshInstance3D.new()
	var roof_m := CylinderMesh.new()
	roof_m.top_radius = 0.2
	roof_m.bottom_radius = 4.0
	roof_m.height = 1.6
	roof_m.radial_segments = 4
	roof.mesh = roof_m
	roof.rotation.y = PI / 4
	roof.position = Vector3(0, 3.8, 0)
	roof.material_override = mat(ArtStyle.sw("brick"))
	pav.add_child(roof)
	# 花坛
	var flower_cols := [ArtStyle.sw("pink"), ArtStyle.sw("gold"), ArtStyle.sw("purple"), ArtStyle.sw("white")]
	var fl_t: Array[Transform3D] = []
	var fl_c: Array = []
	for i in 140:
		var ang := _rng.randf() * TAU
		var rr := _rng.randf_range(0.28, 0.46) * w
		var pp := Vector3(cos(ang) * rr, 0.25, sin(ang) * rr * (d / w))
		fl_t.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _rng.randf_range(0.3, 0.55)), pp))
		fl_c.append(flower_cols[_rng.randi() % flower_cols.size()])
	var flm := StandardMaterial3D.new()
	flm.vertex_color_use_as_albedo = true
	flm.roughness = 0.8
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 0.8
	sph.radial_segments = 6
	sph.rings = 3
	_multimesh(root, sph, flm, fl_t, false, fl_c)
	# 树点位
	for i in int(34 * tree_count_scale):
		var ang := _rng.randf() * TAU
		var rr := _rng.randf_range(0.2, 0.48)
		var px := cx + cos(ang) * rr * w
		var pz := cz + sin(ang) * rr * d
		var lake_c := Vector2(cx + w * 0.15, cz - d * 0.12)
		if Vector2(px, pz).distance_to(lake_c) < w * 0.26:
			continue
		_tree_points.append(Vector3(px, 0, pz))
	# 长椅
	for i in 8:
		var a := TAU * i / 8.0 + 0.2
		var bp := Vector3(cos(a) * w * 0.40, 0, sin(a) * d * 0.40)
		_bench(root, bp, -a + PI / 2)
	return root


func _build_plaza(b: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Plaza"
	add_child(root)
	var w := float(b["w"])
	var d := float(b["d"])
	root.position = Vector3(float(b["x"]), 0, float(b["z"]))
	# 铺地：两色棋盘
	var tile_a := mat(ArtStyle.sw("paper"), 0.8)
	var tile_b := mat(ArtStyle.sw("blush"), 0.8)
	_box(root, Vector3(w, 0.2, d), Vector3(0, 0.08, 0), tile_a, false)
	var ring := MeshInstance3D.new()
	var rc := CylinderMesh.new()
	rc.top_radius = w * 0.3
	rc.bottom_radius = w * 0.3
	rc.height = 0.22
	rc.radial_segments = 48
	ring.mesh = rc
	ring.material_override = tile_b
	ring.position.y = 0.09
	root.add_child(ring)
	# 喷泉
	var basin := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 6.0
	bc.bottom_radius = 6.3
	bc.height = 0.9
	bc.radial_segments = 32
	basin.mesh = bc
	basin.material_override = mat(ArtStyle.sw("paper"), 0.6)
	basin.position.y = 0.45
	root.add_child(basin)
	var water := MeshInstance3D.new()
	var wc := CylinderMesh.new()
	wc.top_radius = 5.6
	wc.bottom_radius = 5.6
	wc.height = 0.1
	wc.radial_segments = 32
	water.mesh = wc
	var wm := ShaderMaterial.new()
	wm.shader = WATER_SHADER
	water.material_override = wm
	water.position.y = 0.85
	root.add_child(water)
	var pillar := _box(root, Vector3(0.8, 2.6, 0.8), Vector3(0, 1.6, 0), mat(ArtStyle.sw("paper"), 0.5))
	pillar.name = "FountainPillar"
	# 水柱粒子
	var jet := GPUParticles3D.new()
	jet.amount = 60
	jet.lifetime = 1.2
	jet.position = Vector3(0, 2.9, 0)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 18.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 5.5
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.12
	pm.scale_max = 0.22
	jet.process_material = pm
	var drop := SphereMesh.new()
	drop.radius = 0.5
	drop.height = 1.0
	drop.radial_segments = 4
	drop.rings = 2
	var dm := StandardMaterial3D.new()
	dm.albedo_color = ArtStyle.sw("fog_blue", 0.7)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = dm
	jet.draw_pass_1 = drop
	root.add_child(jet)
	# 数字广告屏
	var screen_root := Node3D.new()
	screen_root.position = Vector3(-w * 0.38, 0, -d * 0.38)
	screen_root.rotation.y = PI / 4
	root.add_child(screen_root)
	_box(screen_root, Vector3(0.5, 6, 0.5), Vector3(0, 3, 0), mat(ArtStyle.sw("stone_dark"), 0.4, 0.6))
	var scr := _box(screen_root, Vector3(7, 4, 0.4), Vector3(0, 7, 0), mat(ArtStyle.sw("ink"), 0.3))
	var scr_face := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(6.6, 3.6)
	scr_face.mesh = qm
	var sm := StandardMaterial3D.new()
	sm.albedo_color = ArtStyle.sw("steel_blue")
	sm.emission_enabled = true
	sm.emission = ArtStyle.sw("cyan")
	sm.emission_energy_multiplier = 1.2
	scr_face.material_override = sm
	scr_face.position = Vector3(0, 7, 0.21)
	screen_root.add_child(scr_face)
	scr.name = "Screen"
	var txt := Label3D.new()
	txt.text = "星湾镇\nSTARBAY"
	txt.font = preload("res://scripts/ui/ui_theme.gd").font_bold()
	txt.font_size = 96
	txt.pixel_size = 0.012
	txt.modulate = ArtStyle.sw("white")
	txt.outline_size = 0
	txt.position = Vector3(0, 7, 0.24)
	screen_root.add_child(txt)
	# 长椅环绕 + 树点
	for i in 10:
		var a := TAU * i / 10.0
		_bench(root, Vector3(cos(a) * w * 0.34, 0.18, sin(a) * d * 0.34), -a + PI / 2)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_tree_points.append(Vector3(float(b["x"]) + sx * w * 0.44, 0.2, float(b["z"]) + sz * d * 0.44))
	return root


func _bench(parent: Node3D, p: Vector3, rot: float) -> void:
	# v26：KayKit 长椅（CC0）
	if kit_art:
		var kb := KitCity.prop("bench")
		if kb:
			kb.position = Vector3(p.x, maxf(p.y - 0.25, 0.1), p.z)
			kb.rotation.y = rot + PI
			parent.add_child(kb)
			return
	var n := Node3D.new()
	n.position = p
	n.rotation.y = rot
	parent.add_child(n)
	var wood := mat(ArtStyle.sw("wood_light"))
	var iron := mat(ArtStyle.sw("charcoal"), 0.5, 0.5)
	_box(n, Vector3(1.8, 0.1, 0.5), Vector3(0, 0.45, 0), wood)
	_box(n, Vector3(1.8, 0.45, 0.08), Vector3(0, 0.75, -0.22), wood)
	for sx in [-0.8, 0.8]:
		_box(n, Vector3(0.08, 0.45, 0.45), Vector3(sx, 0.22, 0), iron, false)


# ----------------------------------------------------------------- 路灯 ----
func _build_lamps(quality: int) -> void:
	var roads: Dictionary = map.get("roads", {})
	var poles: Array[Transform3D] = []
	var bulbs: Array[Transform3D] = []
	var light_every: int = [0, 3, 2][clampi(quality, 0, 2)]
	var n := 0
	var root := Node3D.new()
	root.name = "Lamps"
	add_child(root)
	for r in roads.get("vertical", []):
		var x := float(r["x"]) + float(r["width"]) / 2 + 2.4
		var z := float(r["span"][0]) + 14.0
		while z < float(r["span"][1]) - 8:
			if not _near_cross(z, roads.get("horizontal", []), "z"):
				poles.append(Transform3D(Basis(), Vector3(x, 2.4, z)))
				bulbs.append(Transform3D(Basis(), Vector3(x - 0.6, 4.8, z)))
				n += 1
				if light_every > 0 and n % light_every == 0:
					_lamp_light(root, Vector3(x - 0.6, 4.5, z))
			z += 26.0
	for r in roads.get("horizontal", []):
		var z := float(r["z"]) + float(r["width"]) / 2 + 2.4
		var x := float(r["span"][0]) + 14.0
		while x < float(r["span"][1]) - 8:
			if not _near_cross(x, roads.get("vertical", []), "x"):
				poles.append(Transform3D(Basis(), Vector3(x, 2.4, z)))
				bulbs.append(Transform3D(Basis(), Vector3(x, 4.8, z - 0.6)))
				n += 1
				if light_every > 0 and n % light_every == 0:
					_lamp_light(root, Vector3(x, 4.5, z - 0.6))
			x += 26.0
	# v26：Kenney 路灯模型（灯臂朝向道路）；发光灯泡仍用 MultiMesh（夜间统一调亮）
	var kit_posts: Array = []
	for i in poles.size():
		var pp: Vector3 = poles[i].origin
		var bp: Vector3 = bulbs[i].origin
		var dir := Vector3(bp.x - pp.x, 0, bp.z - pp.z)
		kit_posts.append(Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.z) - PI / 2), Vector3(pp.x, 0.18, pp.z)))
	if kit_art and KitCity.lamp_posts(root, kit_posts):
		pass
	else:
		var pole_mesh := CylinderMesh.new()
		pole_mesh.top_radius = 0.09
		pole_mesh.bottom_radius = 0.13
		pole_mesh.height = 4.8
		pole_mesh.radial_segments = 6
		_multimesh(root, pole_mesh, mat(ArtStyle.sw("charcoal"), 0.4, 0.7), poles, true)
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.32
	bulb_mesh.height = 0.5
	bulb_mesh.radial_segments = 8
	bulb_mesh.rings = 4
	_multimesh(root, bulb_mesh, lamp_bulb_mat, bulbs, false)


func _lamp_light(parent: Node3D, p: Vector3) -> void:
	var l := OmniLight3D.new()
	l.position = p
	l.omni_range = 14.0
	l.light_energy = 0.0
	l.light_color = ArtStyle.sw("lamp_warm")
	l.shadow_enabled = false
	l.omni_attenuation = 1.2
	l.visible = false
	parent.add_child(l)
	lamp_lights.append(l)


func set_lamps(on_amount: float) -> void:
	if lamp_bulb_mat == null:
		return
	lamp_bulb_mat.emission_energy_multiplier = on_amount * 3.0
	for l in lamp_lights:
		l.visible = on_amount > 0.02
		l.light_energy = on_amount * 1.6


# ----------------------------------------------------------------- 树木 ----
func _build_trees() -> void:
	# 行道树
	var roads: Dictionary = map.get("roads", {})
	for r in roads.get("vertical", []):
		var x := float(r["x"]) - float(r["width"]) / 2 - 2.2
		var z := float(r["span"][0]) + 8.0
		while z < float(r["span"][1]) - 4:
			if not _near_cross(z, roads.get("horizontal", []), "z") and _rng.randf() < 0.75 * tree_count_scale:
				_tree_points.append(Vector3(x, 0.18, z))
			z += 13.0
	for r in roads.get("horizontal", []):
		var z := float(r["z"]) - float(r["width"]) / 2 - 2.2
		var x := float(r["span"][0]) + 8.0
		while x < float(r["span"][1]) - 4:
			if not _near_cross(x, roads.get("vertical", []), "x") and _rng.randf() < 0.75 * tree_count_scale:
				_tree_points.append(Vector3(x, 0.18, z))
			x += 13.0
	# 小镇外围的树林（之后的点都算"树林"：针叶 / 深色品种；landmarks 的点也算）
	var forest_start := _tree_points.size()
	var size := float(map.get("size", 400))
	for i in int(160 * tree_count_scale):
		var side := _rng.randi() % 4
		var t := _rng.randf_range(-0.5, 0.5) * (size + 60)
		var off := size / 2 + _rng.randf_range(12, 60)
		var p := Vector3.ZERO
		match side:
			0: p = Vector3(t, 0, -off)
			1: p = Vector3(t, 0, off)
			2: p = Vector3(-off, 0, t)
			3: p = Vector3(off, 0, t)
		_tree_points.append(p)
	# 预留区零星的树
	for i in int(20 * tree_count_scale):
		_tree_points.append(Vector3(_rng.randf_range(-70, 150), 0, _rng.randf_range(90, 155)))
	if landmarks:
		_tree_points.append_array(landmarks.tree_points)
	# 过滤会删点：记住过滤后还剩多少行道树（行道树在前、过滤只删不重排）
	var before := _tree_points.duplicate()
	_filter_tree_points()
	var kept := {}
	for p in _tree_points:
		kept[p] = true
	_forest_from = 0
	for i in mini(forest_start, before.size()):
		if kept.has(before[i]):
			_forest_from += 1
	# v26：Kenney Nature 风格化树（多品种 + 秋季变体 + 风动）；缺模型时回落到程序化树
	if kit_art and KitCity.trees(self, _tree_points, _forest_from, _rng, int(State.time.get("season", 0))):
		_kit_undergrowth()
		return
	_make_tree_multimesh()


## v26：树下灌木 / 花丛 / 草簇 / 石块（MultiMesh，远处淡出）
func _kit_undergrowth() -> void:
	var root := Node3D.new()
	root.name = "Undergrowth"
	add_child(root)
	var by := {"bush": [], "bush2": [], "flower_r": [], "flower_y": [], "flower_p": [], "grass": [], "rock": [], "rock_l": []}
	var size := float(map.get("size", 400))
	for i in _tree_points.size():
		var p: Vector3 = _tree_points[i]
		var street := i < _forest_from
		var n := _rng.randi_range(0, 2) if street else _rng.randi_range(1, 4)
		for k in n:
			var a := _rng.randf() * TAU
			var r := _rng.randf_range(0.8, 2.6)
			var q := Vector3(p.x + cos(a) * r, 0.14, p.z + sin(a) * r)
			var kind: String = ["bush", "bush2", "grass", "grass", "flower_r", "flower_y", "flower_p", "rock"][_rng.randi() % 8]
			if not street and _rng.randf() < 0.12:
				kind = "rock_l"
			(by[kind] as Array).append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.8, 1.3)), q))
	# 公园外的草地零星野花
	for i in int(260 * tree_count_scale):
		var q := Vector3(_rng.randf_range(-size / 2, size / 2), 0.14, _rng.randf_range(-size / 2, size / 2))
		if _on_road_or_building(q):
			continue
		var kind: String = ["grass", "grass", "flower_y", "flower_p", "flower_r"][_rng.randi() % 5]
		(by[kind] as Array).append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), q))
	for kind in by:
		KitCity.scatter(root, kind, by[kind], kind in ["bush", "bush2", "rock_l"], 180.0 if kind.begins_with("flower") or kind == "grass" else 320.0)


func _on_road_or_building(p: Vector3) -> bool:
	var roads: Dictionary = map.get("roads", {})
	for r in roads.get("vertical", []):
		if absf(p.x - float(r["x"])) < float(r["width"]) / 2 + 3.5:
			return true
	for r in roads.get("horizontal", []):
		if absf(p.z - float(r["z"])) < float(r["width"]) / 2 + 3.5:
			return true
	for b in map.get("buildings", []):
		if absf(p.x - float(b["x"])) < float(b["w"]) / 2 + 1.5 and absf(p.z - float(b["z"])) < float(b["d"]) / 2 + 1.5:
			return true
	for sb in InteriorManager.STATIC_BUILDINGS.values():
		if absf(p.x - float(sb["x"])) < float(sb["w"]) / 2 + 8.0 and absf(p.z - float(sb["z"])) < float(sb["d"]) / 2 + 18.0:
			return true
	if absf(p.z - Landmarks.RIVER_Z) < Landmarks.RIVER_W / 2 + 2.0:
		return true
	return false


func _filter_tree_points() -> void:
	var out: Array = []
	for p in _tree_points:
		var ok := true
		if absf(p.z - Landmarks.RIVER_Z) < Landmarks.RIVER_W / 2 + 3.0:
			continue
		for b in map.get("buildings", []):
			if str(b.get("kind")) in ["park", "plaza", "zoo", "villa"]:
				continue
			var hw := float(b["w"]) / 2 + 2.0
			var hd := float(b["d"]) / 2 + 2.0
			if absf(p.x - float(b["x"])) < hw and absf(p.z - float(b["z"])) < hd:
				ok = false
				break
		if ok:
			# v29：静态地标（含前广场）范围内不种树
			for sb in InteriorManager.STATIC_BUILDINGS.values():
				if absf(p.x - float(sb["x"])) < float(sb["w"]) / 2 + 8.0 and absf(p.z - float(sb["z"])) < float(sb["d"]) / 2 + 18.0:
					ok = false
					break
		if ok:
			for pl in map.get("plots", []):
				if absf(p.x - float(pl["x"])) < float(pl["w"]) / 2 + 1 and absf(p.z - float(pl["z"])) < float(pl["d"]) / 2 + 1:
					ok = false
					break
		if ok:
			out.append(p)
	_tree_points = out


func _make_tree_multimesh() -> void:
	var root := Node3D.new()
	root.name = "Trees"
	add_child(root)
	var trunks: Array[Transform3D] = []
	var crowns_round: Array[Transform3D] = []
	var crowns_cone: Array[Transform3D] = []
	var col_round: Array = []
	var col_cone: Array = []
	var greens := [ArtStyle.sw("leaf"), ArtStyle.sw("leaf"), ArtStyle.sw("forest"), ArtStyle.sw("grass")]
	for p in _tree_points:
		var s := _rng.randf_range(0.8, 1.35)
		var th := 1.8 * s
		trunks.append(Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), p + Vector3(0, th / 2, 0)))
		var g: Color = greens[_rng.randi() % greens.size()]
		if _rng.randf() < 0.6:
			var b := Basis.IDENTITY.rotated(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.2), s))
			crowns_round.append(Transform3D(b, p + Vector3(0, th + 1.4 * s, 0)))
			col_round.append(g)
		else:
			var b := Basis.IDENTITY.scaled(Vector3(s, s * 1.1, s))
			crowns_cone.append(Transform3D(b, p + Vector3(0, th + 1.6 * s, 0)))
			col_cone.append(g.darkened(0.15))
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.16
	trunk_mesh.bottom_radius = 0.24
	trunk_mesh.height = 1.8
	trunk_mesh.radial_segments = 6
	trunk_mesh.rings = 1
	_multimesh(root, trunk_mesh, mat(ArtStyle.sw("rust")), trunks, true)
	var crown := SphereMesh.new()
	crown.radius = 1.8
	crown.height = 3.2
	crown.radial_segments = 8
	crown.rings = 5
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.7
	cone.height = 4.2
	cone.radial_segments = 7
	cone.rings = 2
	var fm: ShaderMaterial = foliage_mat
	var mmi1 := _multimesh(root, crown, fm, crowns_round, true, col_round)
	var mmi2 := _multimesh(root, cone, fm, crowns_cone, true, col_cone)
	for m in [mmi1, mmi2]:
		m.visibility_range_end = 520.0


func set_season(season: int, snow: float, wet: float, wind: float) -> void:
	if foliage_mat == null:
		return
	var tints := [Color(1.02, 1.04, 0.98), ArtStyle.sw("sage"), Color(1.18, 0.88, 0.62), ArtStyle.sw("mist")]
	var gtints := [Color(1.02, 1.05, 0.98), ArtStyle.sw("cream"), Color(1.08, 0.95, 0.72), ArtStyle.sw("mist")]
	var ti: Color = tints[clampi(season, 0, 3)]
	foliage_mat.set_shader_parameter("season_tint", ti)
	foliage_mat.set_shader_parameter("snow", snow)
	foliage_mat.set_shader_parameter("wind", wind)
	ground_mat.set_shader_parameter("season_tint", gtints[clampi(season, 0, 3)])
	ground_mat.set_shader_parameter("snow", snow)
	ground_mat.set_shader_parameter("wet", wet)
	road_mat.set_shader_parameter("wet", wet)
	road_mat.set_shader_parameter("snow", snow)
	if walk_mat:
		walk_mat.set_shader_parameter("wet", wet)
		walk_mat.set_shader_parameter("snow", snow)
	KitCity.set_wind(wind)
	for node in building_nodes.values():
		if is_instance_valid(node) and node.has_method("set_weather"):
			node.set_weather(wet, snow)
	KitCity.set_season(self, season, snow)


# ----------------------------------------------------------------- 街道家具 ----
func _build_props() -> void:
	var root := Node3D.new()
	root.name = "Props"
	add_child(root)
	var roads: Dictionary = map.get("roads", {})
	# 公交站（中山路两侧）
	for r in roads.get("horizontal", []):
		if str(r.get("name", "")) == "":
			continue
		for x in [-120.0, 40.0, 120.0]:
			_bus_stop(root, Vector3(x, 0.18, float(r["z"]) + float(r["width"]) / 2 + 2.2))
	# 共享单车 / 充电桩 / 垃圾桶 / 消防栓
	var bike_m := mat(ArtStyle.sw("amber"), 0.6, 0.3)
	var bin_m := mat(ArtStyle.sw("green"), 0.6)
	var hyd_m := mat(ArtStyle.sw("red"), 0.5)
	var bike_t: Array[Transform3D] = []
	var bin_t: Array[Transform3D] = []
	for i in 30:
		var r: Dictionary = roads.get("vertical", [])[_rng.randi() % roads.get("vertical", []).size()]
		var z := _rng.randf_range(-150, 150)
		if _near_cross(z, roads.get("horizontal", []), "z"):
			continue
		var x := float(r["x"]) + (float(r["width"]) / 2 + 1.0) * (1 if _rng.randf() < 0.5 else -1)
		if i % 3 == 0:
			for k in 3:
				bike_t.append(Transform3D(Basis.IDENTITY.rotated(Vector3.UP, PI / 2), Vector3(x, 0.55, z + k * 0.8)))
		else:
			bin_t.append(Transform3D(Basis(), Vector3(x, 0.6, z)))
	var bike := BoxMesh.new()
	bike.size = Vector3(1.6, 0.8, 0.12)
	_multimesh(root, bike, bike_m, bike_t, true)
	# v26：垃圾桶 / 消防栓 / 长椅 / 花箱换成套件模型（底座落地，原坐标是几何中心）
	var bin_k: Array = []
	for t in bin_t:
		bin_k.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(t.origin.x, 0.18, t.origin.z)))
	if not (kit_art and KitCity.scatter(root, "bin", bin_k)):
		var binm := CylinderMesh.new()
		binm.top_radius = 0.3
		binm.bottom_radius = 0.26
		binm.height = 0.9
		binm.radial_segments = 8
		_multimesh(root, binm, bin_m, bin_t, true)
	if kit_art:
		_kit_street_dressing(root)
	var hyd_t: Array[Transform3D] = []
	for rv in roads.get("vertical", []):
		for rh in roads.get("horizontal", []):
			if _rng.randf() < 0.35:
				hyd_t.append(Transform3D(Basis(), Vector3(float(rv["x"]) + float(rv["width"]) / 2 + 2.5, 0.5, float(rh["z"]) + float(rh["width"]) / 2 + 2.5)))
	var hyd_k: Array = []
	for t in hyd_t:
		hyd_k.append(Transform3D(Basis(), Vector3(t.origin.x, 0.18, t.origin.z)))
	if not (kit_art and KitCity.scatter(root, "hydrant", hyd_k, false)):
		var hyd := CylinderMesh.new()
		hyd.top_radius = 0.15
		hyd.bottom_radius = 0.2
		hyd.height = 0.7
		hyd.radial_segments = 8
		_multimesh(root, hyd, hyd_m, hyd_t, false)
	# 5G 基站（办公区）
	var tower := Node3D.new()
	tower.position = Vector3(150, 0, 75)
	root.add_child(tower)
	var steel := mat(ArtStyle.sw("silver"), 0.4, 0.8)
	_box(tower, Vector3(0.6, 24, 0.6), Vector3(0, 12, 0), steel)
	for k in 3:
		var pnl := _box(tower, Vector3(0.3, 1.8, 0.8), Vector3(0, 22, 0), mat(ArtStyle.sw("white")))
		pnl.rotation.y = TAU * k / 3.0
		pnl.position = Vector3(cos(TAU * k / 3.0) * 0.6, 22, sin(TAU * k / 3.0) * 0.6)
	var beacon := MeshInstance3D.new()
	var bs := SphereMesh.new()
	bs.radius = 0.25
	bs.height = 0.5
	beacon.mesh = bs
	var bm := StandardMaterial3D.new()
	bm.albedo_color = ArtStyle.sw("signal_red")
	bm.emission_enabled = true
	bm.emission = ArtStyle.sw("signal_red")
	bm.emission_energy_multiplier = 3.0
	beacon.material_override = bm
	beacon.position = Vector3(0, 24.4, 0)
	tower.add_child(beacon)


## v26：街道细节——人行道外侧花箱 / 灌木带、建筑门口的花丛、后巷垃圾箱与纸箱、路口路牌、外围电线杆
func _kit_street_dressing(root: Node3D) -> void:
	var roads: Dictionary = map.get("roads", {})
	var verts: Array = roads.get("vertical", [])
	var hors: Array = roads.get("horizontal", [])
	var planters: Array = []
	var bushes: Array = []
	var signs: Array = []
	# 人行道外沿：每 9 米一个花箱或灌木（避开路口）
	for r in verts:
		for side in [-1, 1]:
			var x: float = float(r["x"]) + side * (float(r["width"]) / 2 + 3.1)
			var z := float(r["span"][0]) + 6.0
			while z < float(r["span"][1]) - 6.0:
				if not _near_cross(z, hors, "z") and _rng.randf() < 0.55:
					var q := Vector3(x, 0.18, z + _rng.randf_range(-1.5, 1.5))
					if not _on_building(q, 0.6):
						(planters if _rng.randf() < 0.4 else bushes).append(Transform3D(Basis(Vector3.UP, PI / 2 if side > 0 else -PI / 2), q))
				z += 9.0
	for r in hors:
		for side in [-1, 1]:
			var z: float = float(r["z"]) + side * (float(r["width"]) / 2 + 3.1)
			var x := float(r["span"][0]) + 6.0
			while x < float(r["span"][1]) - 6.0:
				if not _near_cross(x, verts, "x") and _rng.randf() < 0.55:
					var q := Vector3(x + _rng.randf_range(-1.5, 1.5), 0.18, z)
					if not _on_building(q, 0.6):
						(planters if _rng.randf() < 0.4 else bushes).append(Transform3D(Basis(Vector3.UP, 0.0 if side > 0 else PI), q))
				x += 9.0
	# 路口路牌
	for rv in verts:
		for rh in hors:
			if _rng.randf() < 0.6:
				signs.append(Transform3D(Basis(Vector3.UP, _rng.randi_range(0, 3) * PI / 2),
					Vector3(float(rv["x"]) - float(rv["width"]) / 2 - 2.6, 0.18, float(rh["z"]) - float(rh["width"]) / 2 - 2.6)))
	KitCity.scatter(root, "planter", planters)
	KitCity.scatter(root, "bush", bushes)
	KitCity.scatter(root, "sign", signs)
	# 建筑门口：两侧花丛；商铺背后：垃圾箱 + 纸箱
	var flowers: Array = []
	var dumpsters: Array = []
	var boxes: Array = []
	var face := {"S": Vector3(0, 0, 1), "N": Vector3(0, 0, -1), "E": Vector3(1, 0, 0), "W": Vector3(-1, 0, 0)}
	for b in map.get("buildings", []):
		var kind := str(b.get("kind", ""))
		if kind in ["park", "plaza"]:
			continue
		var f: Vector3 = face.get(str(b.get("facing", "S")), Vector3(0, 0, 1))
		var half := (float(b["d"]) if absf(f.z) > 0.5 else float(b["w"])) / 2.0
		var side := Vector3(f.z, 0, f.x)
		var c := Vector3(float(b["x"]), 0.18, float(b["z"]))
		for s in [-1, 1]:
			for k in 2:
				flowers.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), c + f * (half + 0.9) + side * s * (2.2 + k * 0.6)))
		if kind in KitCity.SHOP_KINDS:
			var back := c - f * (half + 1.6) + side * _rng.randf_range(-3, 3)
			dumpsters.append(Transform3D(Basis(Vector3.UP, atan2(f.x, f.z)), back))
			for k in _rng.randi_range(1, 3):
				boxes.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), back + side * (1.6 + k * 0.7) + Vector3(0, 0, 0)))
	var fl_r: Array = []
	var fl_y: Array = []
	for i in flowers.size():
		(fl_r if i % 2 == 0 else fl_y).append(flowers[i])
	KitCity.scatter(root, "flower_r", fl_r, false, 160.0)
	KitCity.scatter(root, "flower_y", fl_y, false, 160.0)
	KitCity.scatter(root, "dumpster", dumpsters)
	KitCity.scatter(root, "box", boxes)


func _on_building(p: Vector3, pad: float) -> bool:
	for b in map.get("buildings", []):
		if absf(p.x - float(b["x"])) < float(b["w"]) / 2 + pad and absf(p.z - float(b["z"])) < float(b["d"]) / 2 + pad:
			return true
	return false


func _bus_stop(parent: Node3D, p: Vector3) -> void:
	var n := Node3D.new()
	n.position = p
	parent.add_child(n)
	var frame := mat(ArtStyle.sw("charcoal"), 0.4, 0.6)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = ArtStyle.sw("sky", 0.35)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	_box(n, Vector3(4.0, 0.12, 1.6), Vector3(0, 2.6, 0), frame)
	for sx in [-1.9, 1.9]:
		_box(n, Vector3(0.1, 2.6, 0.1), Vector3(sx, 1.3, 0.7), frame)
		_box(n, Vector3(0.1, 2.6, 0.1), Vector3(sx, 1.3, -0.7), frame)
	_box(n, Vector3(3.8, 2.0, 0.05), Vector3(0, 1.4, 0.75), glass, false)
	_box(n, Vector3(2.8, 0.1, 0.45), Vector3(0, 0.5, 0.45), mat(ArtStyle.sw("wood_light")))
	var sign_mesh := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	sign_mesh.mesh = qm
	var sm := StandardMaterial3D.new()
	sm.albedo_color = ArtStyle.sw("blue")
	sm.emission_enabled = true
	sm.emission = ArtStyle.sw("blue")
	sm.emission_energy_multiplier = 0.6
	sign_mesh.material_override = sm
	sign_mesh.position = Vector3(2.3, 2.3, 0)
	n.add_child(sign_mesh)
