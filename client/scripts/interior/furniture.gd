extends RefCounted
## 程序化家具库与房间生成：地板 / 墙 / 踢脚线 / 窗 / 灯 + 约 45 件家具。
## 所有家具以 (0,0,0) 为底面中心、朝 -Z 为正面生成；由调用方旋转摆放。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")

static var _mats: Dictionary = {}


static func m(c: Color, rough := 0.8, metal := 0.0, emit := 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [c.to_html(), rough, metal, emit]
	if _mats.has(key):
		return _mats[key]
	var x := StandardMaterial3D.new()
	x.albedo_color = c
	x.roughness = rough
	x.metallic = metal
	if emit > 0:
		x.emission_enabled = true
		x.emission = c
		x.emission_energy_multiplier = emit
	if c.a < 0.99:
		x.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = x
	return x


const WOOD := ArtStyle.SW["wood"]
const WOOD_LIGHT := ArtStyle.SW["clay"]
const WOOD_DARK := ArtStyle.SW["wood_dark"]
const METAL := ArtStyle.SW["silver"]
const DARK := ArtStyle.SW["graphite"]
const WHITE := ArtStyle.SW["offwhite"]
const FABRIC := ArtStyle.SW["steel_blue"]
const GLASS := Color(0.70, 0.85, 0.95, 0.35)
const SCREEN := ArtStyle.SW["blue"]


static func box(p: Node3D, size: Vector3, pos: Vector3, mat: Material, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	return mi


static func cyl(p: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, seg := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	p.add_child(mi)
	return mi


static func sph(p: Node3D, r: float, pos: Vector3, mat: Material, seg := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2
	sm.radial_segments = seg
	sm.rings = int(seg / 2.0)
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	p.add_child(mi)
	return mi


static func collider(p: Node3D, size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)
	p.add_child(body)


# ================================================================ 房间 ====
## 生成房间：地板、四面墙（前墙中间留门洞）、踢脚线、腰线、窗户、天花板灯带；返回房间节点
static func room(w: float, d: float, h: float, floor_style: String, wall_col: Color, accent: Color, light: String, rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	root.name = "Room"
	# 地板
	var fl := Node3D.new()
	root.add_child(fl)
	# v26：PBR 地板（ambientCG：木地板 / 瓷砖 / 地毯 / 水泥）——整块一个网格，贴图提供缝隙与纹理
	var TexLib = load("res://scripts/core/tex_lib.gd")
	var floor_key: String = {"wood": "wood_floor", "tile": "tiles_white", "carpet": "carpet", "concrete": "concrete"}.get(floor_style, "")
	var fmat: Material = null
	if Settings.kit_art and floor_key != "":
		var tint: Color = Color.WHITE
		if floor_style == "carpet":
			tint = accent.lerp(Color.WHITE, 0.45)
		elif floor_style == "tile":
			tint = Color(1.25, 1.25, 1.25)
		fmat = TexLib.material(floor_key, tint, 0.5 if floor_style != "tile" else 0.6)
	if fmat != null:
		box(fl, Vector3(w, 0.1, d), Vector3(0, -0.05, 0), fmat, false)
		floor_style = "_done"
	match floor_style:
		"_done":
			pass
		"wood":
			var n := int(w / 0.9)
			for i in n:
				var c := WOOD_LIGHT.lerp(WOOD, rng.randf() * 0.5)
				box(fl, Vector3(w / n - 0.02, 0.1, d), Vector3(-w / 2 + (i + 0.5) * w / n, -0.05, 0), m(c, 0.6), false)
		"tile":
			var nx := int(w / 1.2)
			var nz := int(d / 1.2)
			for i in nx:
				for j in nz:
					var c := ArtStyle.sw("offwhite") if (i + j) % 2 == 0 else ArtStyle.sw("chrome")
					box(fl, Vector3(w / nx - 0.03, 0.1, d / nz - 0.03), Vector3(-w / 2 + (i + 0.5) * w / nx, -0.05, -d / 2 + (j + 0.5) * d / nz), m(c, 0.3), false)
		"carpet":
			box(fl, Vector3(w, 0.1, d), Vector3(0, -0.05, 0), m(accent.darkened(0.45), 0.95), false)
		"concrete":
			box(fl, Vector3(w, 0.1, d), Vector3(0, -0.05, 0), m(ArtStyle.sw("gray"), 0.85), false)
		"soft":
			var cols := [ArtStyle.sw("pink"), ArtStyle.sw("lamp_cool"), ArtStyle.sw("yellow"), ArtStyle.sw("mint")]
			var nx := int(w / 1.5)
			var nz := int(d / 1.5)
			for i in nx:
				for j in nz:
					box(fl, Vector3(w / nx - 0.02, 0.12, d / nz - 0.02), Vector3(-w / 2 + (i + 0.5) * w / nx, -0.04, -d / 2 + (j + 0.5) * d / nz), m(cols[(i + j * 3) % 4], 0.9), false)
		_:
			box(fl, Vector3(w, 0.1, d), Vector3(0, -0.05, 0), m(ArtStyle.sw("silver"), 0.6), false)
	collider(root, Vector3(w + 2, 0.2, d + 2), Vector3(0, -0.1, 0))
	# 墙（v26：乳胶漆墙面 PBR——细微的滚刷纹理与法线，颜色仍由布局决定）
	var wm: Material = m(wall_col, 0.9)
	if Settings.kit_art:
		var pm: Material = TexLib.material("plaster", wall_col.lerp(Color.WHITE, 0.0) * 1.12, 0.35, 0.95)
		if pm:
			wm = pm
	var trim := m(wall_col.darkened(0.25), 0.7)
	var t := 0.2
	# 后墙、左右墙
	box(root, Vector3(w, h, t), Vector3(0, h / 2, -d / 2), wm)
	box(root, Vector3(t, h, d), Vector3(-w / 2, h / 2, 0), wm)
	box(root, Vector3(t, h, d), Vector3(w / 2, h / 2, 0), wm)
	collider(root, Vector3(w, h, t), Vector3(0, h / 2, -d / 2 - 0.05))
	collider(root, Vector3(t, h, d), Vector3(-w / 2 - 0.05, h / 2, 0))
	collider(root, Vector3(t, h, d), Vector3(w / 2 + 0.05, h / 2, 0))
	# 前墙（门洞宽 2.4）：做成矮墙，便于镜头看进来（剖面感）
	var door_w := 2.4
	var side := (w - door_w) / 2
	var front_h := 1.0
	for s in [-1, 1]:
		box(root, Vector3(side, front_h, t), Vector3(s * (door_w / 2 + side / 2), front_h / 2, d / 2), wm)
		collider(root, Vector3(side, h, t), Vector3(s * (door_w / 2 + side / 2), h / 2, d / 2 + 0.05))
	# 踢脚线 + 腰线
	for z in [-d / 2 + t / 2 + 0.03]:
		box(root, Vector3(w - 0.1, 0.14, 0.05), Vector3(0, 0.07, z + 0.1), trim, false)
		box(root, Vector3(w - 0.1, 0.06, 0.04), Vector3(0, 1.0, z + 0.1), m(accent, 0.6), false)
	for s in [-1, 1]:
		box(root, Vector3(0.05, 0.14, d - 0.1), Vector3(s * (w / 2 - t / 2 - 0.1), 0.07, 0), trim, false)
		box(root, Vector3(0.04, 0.06, d - 0.1), Vector3(s * (w / 2 - t / 2 - 0.1), 1.0, 0), m(accent, 0.6), false)
	# 窗户（后墙 + 左右墙），白天发出天光
	var sky := ArtStyle.sw("lamp_cool")
	var nwin := maxi(1, int(w / 5.0))
	for i in nwin:
		var x := -w / 2 + (i + 0.5) * w / nwin
		_window(root, Vector3(x, h * 0.58, -d / 2 + 0.12), 0.0, minf(2.2, w / nwin * 0.6), sky)
	for s in [-1, 1]:
		var nw2 := maxi(1, int(d / 5.0))
		for i in nw2:
			var z := -d / 2 + (i + 0.5) * d / nw2
			_window(root, Vector3(s * (w / 2 - 0.12), h * 0.58, z), s * PI / 2, minf(2.2, d / nw2 * 0.6), sky)
	# 天花板灯带（发光条）
	var lc: Color = {"warm": ArtStyle.sw("lamp_soft"), "cool": ArtStyle.sw("white"), "stage": ArtStyle.sw("lamp_warm"), "dim": ArtStyle.sw("skin_mid")}.get(light, ArtStyle.sw("cream"))
	var strips := maxi(1, int(d / 4.0))
	for i in strips:
		box(root, Vector3(w * 0.6, 0.05, 0.25), Vector3(0, h - 0.05, -d / 2 + (i + 0.5) * d / strips), m(lc, 0.5, 0.0, 2.2), false)
	# 点光源
	var energy: float = {"warm": 1.6, "cool": 1.8, "stage": 1.2, "dim": 0.9}.get(light, 1.5)
	var nl := clampi(int(w * d / 50.0), 2, 4)
	for i in nl:
		var ol := OmniLight3D.new()
		ol.light_color = lc
		ol.light_energy = energy
		ol.omni_range = maxf(w, d) * 0.75
		ol.omni_attenuation = 0.8
		ol.shadow_enabled = i == 0
		var fx := (i % 2 - 0.5) * w * 0.45 if nl > 1 else 0.0
		var fz := (float(i / 2) - (nl / 2 - 1) * 0.5) * d * 0.4 if nl > 2 else 0.0
		ol.position = Vector3(fx, h - 0.6, fz)
		root.add_child(ol)
	return root


## v26：窗景材质（HDRI 全景，按视线采样有视差）；按窗朝向缓存。缺 HDRI 时返回 null
static var _view_mats: Dictionary = {}


static func window_view_mat(rot: float) -> ShaderMaterial:
	if not Settings.kit_art:
		return null
	var k := snappedf(rot, 0.01)
	if _view_mats.has(k):
		return _view_mats[k]
	var p := "res://assets/hdri/day.hdr"
	if not ResourceLoader.exists(p):
		return null
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/window_view.gdshader")
	sm.set_shader_parameter("view_tex", load(p))
	sm.set_shader_parameter("yaw", rot)
	_view_mats[k] = sm
	return sm


## 按时段更新所有窗景（interior_ambience 每几秒调用一次）
static func set_window_time(hour: float) -> void:
	var day := clampf(sin((hour - 6.0) / 12.0 * PI), 0.0, 1.0)
	for m in _view_mats.values():
		(m as ShaderMaterial).set_shader_parameter("energy", 0.25 + day * 1.1)
		(m as ShaderMaterial).set_shader_parameter("night", 1.0 - smoothstep(0.0, 0.25, day))


static func _window(p: Node3D, pos: Vector3, rot: float, width: float, sky: Color) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = rot
	p.add_child(n)
	var frame := m(ArtStyle.sw("offwhite"), 0.5)
	var glass_m: Material = window_view_mat(rot)
	if glass_m == null:
		glass_m = m(sky, 0.2, 0.0, 1.2)
	var gl := box(n, Vector3(width, 1.6, 0.04), Vector3(0, 0, 0), glass_m, false)
	gl.name = "WindowView"
	box(n, Vector3(width + 0.14, 0.08, 0.1), Vector3(0, 0.84, 0), frame, false)
	box(n, Vector3(width + 0.14, 0.1, 0.16), Vector3(0, -0.84, 0.03), frame, false)
	box(n, Vector3(0.06, 1.6, 0.08), Vector3(0, 0, 0.01), frame, false)
	for s in [-1, 1]:
		box(n, Vector3(0.07, 1.7, 0.1), Vector3(s * width / 2, 0, 0), frame, false)


# ================================================================ 家具 ====
## 生成一件家具；返回节点（带 meta "solid" 表示是否加碰撞）
## v26：家具 → KayKit Furniture / Restaurant 模型（CC0）。
## [包, [候选模型...], 目标尺寸 w/h/d（0 = 不约束）, 适配方式, 是否碰撞]
## KayKit 模型正面朝 +Z，程序化家具正面朝 -Z（靠背在 +Z）→ 统一转 180°。
const KIT_FURN := {
	"chair": ["kaykit_furniture", ["chair_A_wood", "chair_B_wood", "chair_A", "chair_C"], Vector3(0, 0.95, 0), "height", false],
	"stool": ["kaykit_furniture", ["chair_stool_wood", "chair_stool"], Vector3(0, 0.72, 0), "height", false],
	"sofa": ["kaykit_furniture", ["couch_pillows", "couch"], Vector3(2.0, 0, 0.9), "fitw", true],
	"armchair": ["kaykit_furniture", ["armchair_pillows", "armchair"], Vector3(0, 0.9, 0), "height", true],
	"table_round": ["kaykit_restaurant", ["table_round_A_small", "table_round_A"], Vector3(1.0, 0.78, 1.0), "stretch", true],
	"table": ["kaykit_furniture", ["table_medium_long", "table_medium"], Vector3(1.4, 0.76, 0.8), "stretch", true],
	"coffee_table": ["kaykit_furniture", ["table_low"], Vector3(1.1, 0.42, 0.6), "stretch", true],
	"bed": ["kaykit_furniture", ["bed_double_A", "bed_double_B"], Vector3(1.7, 0, 2.1), "fitwd", true],
	"bed_single": ["kaykit_furniture", ["bed_single_A", "bed_single_B"], Vector3(1.1, 0, 2.1), "fitwd", true],
	"bookshelf": ["kaykit_furniture", ["shelf_B_large_decorated", "cabinet_medium_decorated"], Vector3(2.0, 0, 0.45), "fitwd", true],
	"wardrobe": ["kaykit_furniture", ["cabinet_medium", "cabinet_small"], Vector3(1.2, 2.0, 0.6), "stretch", true],
	"lamp": ["kaykit_furniture", ["lamp_standing"], Vector3(0, 1.7, 0), "height", false],
	"rug": ["kaykit_furniture", ["rug_rectangle_stripes_A", "rug_rectangle_A", "rug_oval_A", "rug_rectangle_stripes_B", "rug_oval_B"], Vector3(2.4, 0.02, 1.6), "rugfit", false],
	"fridge": ["kaykit_restaurant", ["fridge_A_decorated", "fridge_A", "fridge_B"], Vector3(0.9, 1.9, 0.75), "stretch", true],
	"stove": ["kaykit_restaurant", ["stove_multi_decorated", "stove_multi"], Vector3(1.8, 0, 0.7), "fitwd", true],
	"sink": ["kaykit_restaurant", ["kitchencounter_sink_backsplash", "kitchencounter_sink"], Vector3(0.9, 0, 0.6), "fitwd", true],
	"counter": ["kaykit_restaurant", ["kitchencounter_straight_A_decorated", "kitchencounter_straight_decorated", "kitchencounter_straight_A"], Vector3(3.0, 1.05, 0.7), "tile_x", true],
	"plant": ["kaykit_furniture", ["cactus_medium_A", "cactus_medium_B", "cactus_small_A"], Vector3(0, 0.9, 0), "height", false],
	"painting": ["kaykit_furniture", ["pictureframe_large_A", "pictureframe_large_B", "pictureframe_medium"], Vector3(1.0, 0.75, 0), "fitwh", false],
}
const KIT_EXTRA_Y := {"painting": 1.35}


## KayKit 套件家具；不适用 / 缺模型时返回 null
static func _kit(kind: String, opts: Dictionary, rng: RandomNumberGenerator) -> Node3D:
	if not KIT_FURN.has(kind) or not Settings.kit_art or opts.get("proc", false):
		return null
	# 带特殊外观参数的保持程序化（彩色沙发 / 空货架 / 冰柜等）
	if kind == "counter" and opts.has("color"):
		return null
	var KitLib = load("res://scripts/world/kit_lib.gd")
	var e: Array = KIT_FURN[kind]
	var list: Array = e[1]
	var p: String = KitLib.path(str(e[0]), str(list[rng.randi() % list.size()]))
	if not KitLib.has(p):
		p = KitLib.path(str(e[0]), str(list[0]))
		if not KitLib.has(p):
			return null
	var size: Vector3 = e[2]
	var mode: String = e[3]
	# 尺寸跟随 opts（沙发 / 桌子 / 书架 / 柜台宽度）
	if opts.has("w"):
		size.x = float(opts["w"])
	if opts.has("d") and kind in ["table", "rug"]:
		size.z = float(opts["d"])
	if opts.has("h") and kind == "bookshelf":
		size.y = float(opts["h"])
	var a: AABB = KitLib.aabb(p)
	var n: Node3D
	match mode:
		"fitw":
			n = KitLib.make(p, Vector3(size.x, 0, 0), "fit")
		"fitwd":
			n = KitLib.make(p, Vector3(size.x, 0, size.z), "fit")
		"fitwh":
			n = KitLib.make(p, Vector3(size.x, size.y, 0), "fit")
		"rugfit":
			n = KitLib.make(p, Vector3(size.x, size.y, size.z), "stretch")
		"tile_x":
			# 按宽度平铺若干节柜台
			n = Node3D.new()
			var unit: Node3D = KitLib.make(p, Vector3(0, size.y, 0), "height")
			if unit == null:
				return null
			var uw: float = (unit.get_meta("kit_size") as Vector3).x
			var cnt := maxi(1, int(round(size.x / maxf(uw, 0.1))))
			var sx := size.x / (cnt * uw)
			unit.free()
			for i in cnt:
				var u: Node3D = KitLib.make(p, Vector3(0, size.y, 0), "height")
				u.scale.x = sx
				u.position.x = -size.x / 2 + (i + 0.5) * size.x / cnt
				n.add_child(u)
		_:
			n = KitLib.make(p, size, mode)
	if n == null:
		return null
	var wrap := Node3D.new()
	wrap.name = kind
	n.rotation.y = PI
	n.position.y = float(KIT_EXTRA_Y.get(kind, 0.0))
	wrap.add_child(n)
	wrap.set_meta("solid", bool(e[4]))
	wrap.set_meta("kit", true)
	for c in n.find_children("*", "GeometryInstance3D", true, false):
		(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind not in ["rug", "painting"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return wrap


static func make(kind: String, opts: Dictionary, accent: Color, rng: RandomNumberGenerator) -> Node3D:
	var kn := _kit(kind, opts, rng)
	if kn != null:
		return kn
	var n := Node3D.new()
	n.name = kind
	var solid := true
	match kind:
		"chair":
			var c := Palette.hexc(opts.get("color", ""), WOOD)
			box(n, Vector3(0.48, 0.06, 0.48), Vector3(0, 0.46, 0), m(c))
			box(n, Vector3(0.48, 0.5, 0.05), Vector3(0, 0.74, 0.22), m(c))
			for sx in [-0.2, 0.2]:
				for sz in [-0.2, 0.2]:
					box(n, Vector3(0.04, 0.46, 0.04), Vector3(sx, 0.23, sz), m(DARK, 0.4, 0.6))
			solid = false
		"stool":
			cyl(n, 0.2, 0.2, 0.06, Vector3(0, 0.75, 0), m(accent, 0.7))
			cyl(n, 0.03, 0.03, 0.75, Vector3(0, 0.37, 0), m(METAL, 0.3, 0.8))
			cyl(n, 0.18, 0.18, 0.03, Vector3(0, 0.02, 0), m(METAL, 0.3, 0.8))
			solid = false
		"sofa":
			var c := Palette.hexc(opts.get("color", ""), accent.darkened(0.2))
			var w := float(opts.get("w", 2.0))
			box(n, Vector3(w, 0.42, 0.85), Vector3(0, 0.25, 0), m(c, 0.95))
			box(n, Vector3(w, 0.55, 0.22), Vector3(0, 0.7, 0.32), m(c, 0.95))
			for s in [-1, 1]:
				box(n, Vector3(0.2, 0.62, 0.85), Vector3(s * (w / 2 - 0.1), 0.35, 0), m(c.darkened(0.1), 0.95))
			for i in int(w / 0.7):
				box(n, Vector3(0.62, 0.12, 0.6), Vector3(-w / 2 + 0.45 + i * 0.7, 0.5, -0.05), m(c.lightened(0.12), 0.95))
		"bench":
			box(n, Vector3(1.8, 0.08, 0.45), Vector3(0, 0.45, 0), m(WOOD))
			for s in [-0.75, 0.75]:
				box(n, Vector3(0.06, 0.45, 0.4), Vector3(s, 0.22, 0), m(DARK, 0.4, 0.5))
			solid = false
		"barber_chair":
			box(n, Vector3(0.6, 0.12, 0.6), Vector3(0, 0.55, 0), m(ArtStyle.sw("red"), 0.4))
			box(n, Vector3(0.6, 0.8, 0.12), Vector3(0, 1.0, 0.25), m(ArtStyle.sw("red"), 0.4))
			cyl(n, 0.08, 0.08, 0.5, Vector3(0, 0.27, 0), m(METAL, 0.2, 0.9))
			cyl(n, 0.3, 0.3, 0.04, Vector3(0, 0.02, 0), m(METAL, 0.2, 0.9))
		"table_round":
			var r := float(opts.get("r", 0.55))
			cyl(n, r, r, 0.05, Vector3(0, 0.75, 0), m(Palette.hexc(opts.get("color", ""), WHITE), 0.5), 24)
			cyl(n, 0.05, 0.05, 0.72, Vector3(0, 0.37, 0), m(DARK, 0.3, 0.7))
			cyl(n, 0.3, 0.3, 0.03, Vector3(0, 0.02, 0), m(DARK, 0.3, 0.7))
			if rng.randf() < 0.7:
				cyl(n, 0.05, 0.04, 0.1, Vector3(0.15, 0.83, 0.05), m(WHITE, 0.3))
			if rng.randf() < 0.4:
				cyl(n, 0.12, 0.12, 0.02, Vector3(-0.15, 0.79, -0.08), m(ArtStyle.sw("paper"), 0.4))
		"table":
			var w := float(opts.get("w", 1.4))
			var d := float(opts.get("d", 0.8))
			var c := Palette.hexc(opts.get("color", ""), WOOD)
			box(n, Vector3(w, 0.06, d), Vector3(0, 0.75, 0), m(c, 0.55))
			for sx in [-1, 1]:
				for sz in [-1, 1]:
					box(n, Vector3(0.06, 0.72, 0.06), Vector3(sx * (w / 2 - 0.08), 0.36, sz * (d / 2 - 0.08)), m(c.darkened(0.2)))
			if opts.get("dishes", false):
				for i in int(w / 0.6):
					cyl(n, 0.13, 0.13, 0.02, Vector3(-w / 2 + 0.35 + i * 0.6, 0.79, 0), m(WHITE, 0.3))
		"coffee_table":
			box(n, Vector3(1.1, 0.05, 0.6), Vector3(0, 0.42, 0), m(WOOD_DARK, 0.5))
			box(n, Vector3(1.0, 0.03, 0.5), Vector3(0, 0.15, 0), m(WOOD_DARK, 0.5))
			for sx in [-0.5, 0.5]:
				box(n, Vector3(0.05, 0.42, 0.5), Vector3(sx, 0.21, 0), m(WOOD_DARK))
			box(n, Vector3(0.25, 0.04, 0.18), Vector3(0.2, 0.47, 0), m(accent, 0.6))
		"desk":
			var w := float(opts.get("w", 1.4))
			box(n, Vector3(w, 0.05, 0.7), Vector3(0, 0.74, 0), m(WHITE, 0.4))
			box(n, Vector3(0.05, 0.72, 0.66), Vector3(-w / 2 + 0.03, 0.36, 0), m(METAL, 0.4, 0.5))
			box(n, Vector3(0.05, 0.72, 0.66), Vector3(w / 2 - 0.03, 0.36, 0), m(METAL, 0.4, 0.5))
			if opts.get("pc", true):
				box(n, Vector3(0.6, 0.38, 0.03), Vector3(0, 1.0, -0.2), m(DARK, 0.3))
				box(n, Vector3(0.55, 0.33, 0.01), Vector3(0, 1.0, -0.185), m(SCREEN.lerp(accent, rng.randf() * 0.4), 0.3, 0.0, 1.4))
				box(n, Vector3(0.05, 0.14, 0.05), Vector3(0, 0.83, -0.2), m(DARK))
				box(n, Vector3(0.45, 0.02, 0.15), Vector3(0, 0.78, 0.08), m(DARK, 0.4))
			if rng.randf() < 0.5:
				cyl(n, 0.04, 0.035, 0.1, Vector3(w / 2 - 0.2, 0.82, 0.1), m(accent, 0.4))
		"school_desk":
			box(n, Vector3(1.1, 0.04, 0.5), Vector3(0, 0.7, 0), m(WOOD_LIGHT, 0.5))
			for sx in [-0.5, 0.5]:
				box(n, Vector3(0.04, 0.68, 0.46), Vector3(sx, 0.34, 0), m(METAL, 0.4, 0.5))
			box(n, Vector3(0.3, 0.02, 0.22), Vector3(-0.2, 0.73, 0), m(ArtStyle.sw("offwhite")))
		"meeting_table":
			var w := float(opts.get("w", 4.0))
			box(n, Vector3(w, 0.07, 1.4), Vector3(0, 0.76, 0), m(WOOD_DARK, 0.35))
			box(n, Vector3(w * 0.8, 0.7, 0.3), Vector3(0, 0.37, 0), m(WOOD_DARK.darkened(0.2)))
		"counter":
			var w := float(opts.get("w", 3.0))
			var c := Palette.hexc(opts.get("color", ""), accent)
			box(n, Vector3(w, 1.05, 0.7), Vector3(0, 0.52, 0), m(c.darkened(0.15), 0.6))
			box(n, Vector3(w + 0.1, 0.06, 0.8), Vector3(0, 1.08, 0), m(WOOD_DARK, 0.3))
			box(n, Vector3(w - 0.1, 0.5, 0.02), Vector3(0, 0.55, -0.36), m(c.lightened(0.15), 0.5))
			box(n, Vector3(0.35, 0.25, 0.3), Vector3(w / 2 - 0.35, 1.24, 0.05), m(DARK, 0.3))
			box(n, Vector3(0.3, 0.2, 0.01), Vector3(w / 2 - 0.35, 1.26, -0.1), m(SCREEN, 0.3, 0.0, 1.2))
		"cashier":
			box(n, Vector3(1.6, 0.95, 0.6), Vector3(0, 0.47, 0), m(WHITE, 0.4))
			box(n, Vector3(1.7, 0.05, 0.7), Vector3(0, 0.97, 0), m(DARK, 0.3))
			box(n, Vector3(0.4, 0.3, 0.35), Vector3(0.4, 1.15, 0), m(DARK, 0.3))
			box(n, Vector3(0.34, 0.24, 0.01), Vector3(0.4, 1.18, -0.18), m(ArtStyle.sw("neon_green"), 0.3, 0.0, 1.3))
			box(n, Vector3(0.8, 0.02, 0.4), Vector3(-0.35, 1.0, 0), m(DARK.lightened(0.2), 0.8))
		"bar":
			var w := float(opts.get("w", 4.0))
			box(n, Vector3(w, 1.1, 0.6), Vector3(0, 0.55, 0), m(WOOD_DARK, 0.5))
			box(n, Vector3(w + 0.2, 0.06, 0.8), Vector3(0, 1.12, 0), m(ArtStyle.sw("ink"), 0.1, 0.3))
			box(n, Vector3(w, 0.05, 0.05), Vector3(0, 0.2, -0.32), m(METAL, 0.2, 0.9))
			box(n, Vector3(w - 0.2, 0.04, 0.04), Vector3(0, 1.0, -0.31), m(Palette.ACCENT_2, 0.3, 0.0, 2.0), false)
		"espresso":
			box(n, Vector3(0.7, 0.45, 0.45), Vector3(0, 1.32, 0), m(METAL, 0.2, 0.9))
			box(n, Vector3(0.6, 0.08, 0.5), Vector3(0, 1.58, 0), m(DARK, 0.3))
			for i in 2:
				cyl(n, 0.04, 0.04, 0.12, Vector3(-0.15 + i * 0.3, 1.05, -0.2), m(DARK, 0.3, 0.6))
			solid = false
		"shelf":
			var w := float(opts.get("w", 2.4))
			var h := float(opts.get("h", 1.9))
			var c := Palette.hexc(opts.get("color", ""), WHITE)
			box(n, Vector3(w, h, 0.08), Vector3(0, h / 2, 0.22), m(c, 0.6))
			for s in [-1, 1]:
				box(n, Vector3(0.06, h, 0.5), Vector3(s * w / 2, h / 2, 0), m(c.darkened(0.1)))
			var levels := int(h / 0.45)
			var goods := [ArtStyle.sw("red"), ArtStyle.sw("amber"), ArtStyle.sw("leaf"), ArtStyle.sw("blue"), ArtStyle.sw("pink"), ArtStyle.sw("white")]
			for L in levels:
				var y := 0.1 + L * (h - 0.1) / levels
				box(n, Vector3(w, 0.04, 0.5), Vector3(0, y, 0), m(c.darkened(0.05)))
				if opts.get("empty", false):
					continue
				var x := -w / 2 + 0.12
				while x < w / 2 - 0.12:
					var bw := rng.randf_range(0.12, 0.28)
					var bh := rng.randf_range(0.16, 0.34)
					box(n, Vector3(bw - 0.02, bh, 0.28), Vector3(x + bw / 2, y + 0.02 + bh / 2, -0.02), m(goods[rng.randi() % goods.size()], 0.6), false)
					x += bw
		"bookshelf":
			var w := float(opts.get("w", 2.0))
			var h := float(opts.get("h", 2.3))
			box(n, Vector3(w, h, 0.06), Vector3(0, h / 2, 0.18), m(WOOD_DARK))
			for s in [-1, 1]:
				box(n, Vector3(0.06, h, 0.4), Vector3(s * w / 2, h / 2, 0), m(WOOD_DARK))
			var levels := int(h / 0.38)
			for L in levels:
				var y := 0.05 + L * (h - 0.05) / levels
				box(n, Vector3(w, 0.04, 0.4), Vector3(0, y, 0), m(WOOD))
				var x := -w / 2 + 0.06
				while x < w / 2 - 0.08:
					var bw := rng.randf_range(0.04, 0.09)
					var bh := rng.randf_range(0.22, 0.32)
					var bc := Color.from_hsv(rng.randf(), rng.randf_range(0.3, 0.6), rng.randf_range(0.4, 0.8))
					var bk := box(n, Vector3(bw - 0.005, bh, 0.24), Vector3(x + bw / 2, y + 0.02 + bh / 2, 0), m(bc, 0.8), false)
					if rng.randf() < 0.08:
						bk.rotation.z = 0.25
					x += bw
		"fridge", "freezer":
			var w := float(opts.get("w", 0.8 if kind == "fridge" else 2.2))
			box(n, Vector3(w, 1.9, 0.7), Vector3(0, 0.95, 0), m(WHITE if kind == "fridge" else ArtStyle.sw("fog_blue"), 0.3, 0.2))
			if kind == "freezer":
				for i in int(w / 0.7):
					box(n, Vector3(0.62, 1.5, 0.02), Vector3(-w / 2 + 0.38 + i * 0.7, 1.0, -0.36), m(GLASS, 0.05), false)
					for k in 4:
						box(n, Vector3(0.5, 0.2, 0.2), Vector3(-w / 2 + 0.38 + i * 0.7, 0.4 + k * 0.38, -0.15),
							m([ArtStyle.sw("blue"), ArtStyle.sw("yellow"), ArtStyle.sw("coral")][(i + k) % 3], 0.6), false)
				box(n, Vector3(w - 0.1, 0.04, 0.04), Vector3(0, 1.82, -0.37), m(ArtStyle.sw("fog_blue"), 0.3, 0.0, 2.0), false)
			else:
				box(n, Vector3(0.04, 0.5, 0.04), Vector3(w / 2 - 0.1, 1.2, -0.37), m(METAL, 0.2, 0.9))
				box(n, Vector3(w - 0.02, 0.02, 0.01), Vector3(0, 1.3, -0.355), m(DARK))
		"stove":
			box(n, Vector3(1.8, 0.9, 0.65), Vector3(0, 0.45, 0), m(WHITE, 0.4))
			box(n, Vector3(1.85, 0.05, 0.7), Vector3(0, 0.92, 0), m(ArtStyle.sw("graphite"), 0.2, 0.5))
			for i in 2:
				cyl(n, 0.13, 0.13, 0.02, Vector3(-0.5 + i * 0.4, 0.96, 0), m(DARK, 0.3, 0.6))
			cyl(n, 0.16, 0.13, 0.14, Vector3(-0.5, 1.04, 0), m(METAL, 0.3, 0.8))
			box(n, Vector3(0.5, 0.2, 0.4), Vector3(0.55, 0.9, 0), m(METAL.darkened(0.2), 0.2, 0.9))
			box(n, Vector3(1.8, 0.5, 0.4), Vector3(0, 2.0, 0.12), m(METAL, 0.3, 0.8))
		"sink":
			box(n, Vector3(0.9, 0.9, 0.55), Vector3(0, 0.45, 0), m(WHITE, 0.3))
			box(n, Vector3(0.6, 0.05, 0.4), Vector3(0, 0.91, 0), m(METAL, 0.2, 0.9))
			cyl(n, 0.02, 0.02, 0.3, Vector3(0, 1.05, 0.18), m(METAL, 0.2, 0.9))
		"tv":
			box(n, Vector3(1.8, 0.5, 0.45), Vector3(0, 0.25, 0), m(WOOD_DARK, 0.5))
			box(n, Vector3(1.4, 0.8, 0.05), Vector3(0, 1.0, 0.1), m(DARK, 0.2))
			box(n, Vector3(1.32, 0.72, 0.01), Vector3(0, 1.0, 0.07), m(ArtStyle.sw("navy"), 0.2, 0.0, 1.0))
		"bed", "bed_single":
			var w := 1.6 if kind == "bed" else 1.0
			var c := Palette.hexc(opts.get("color", ""), accent.lightened(0.2))
			box(n, Vector3(w + 0.1, 0.35, 2.1), Vector3(0, 0.18, 0), m(WOOD, 0.6))
			box(n, Vector3(w, 0.22, 2.0), Vector3(0, 0.46, 0), m(WHITE, 0.95))
			box(n, Vector3(w + 0.02, 0.1, 1.3), Vector3(0, 0.6, -0.3), m(c, 0.95))
			box(n, Vector3(w + 0.1, 0.9, 0.08), Vector3(0, 0.6, 1.02), m(WOOD_DARK))
			for i in (2 if kind == "bed" else 1):
				box(n, Vector3(0.55, 0.14, 0.35), Vector3((i - 0.5) * 0.7 if kind == "bed" else 0.0, 0.64, 0.75), m(WHITE.lightened(0.05), 0.95))
		"crib":
			box(n, Vector3(0.7, 0.3, 1.2), Vector3(0, 0.45, 0), m(WHITE))
			for i in 7:
				box(n, Vector3(0.03, 0.5, 0.03), Vector3(-0.35, 0.8, -0.55 + i * 0.18), m(WOOD_LIGHT))
				box(n, Vector3(0.03, 0.5, 0.03), Vector3(0.35, 0.8, -0.55 + i * 0.18), m(WOOD_LIGHT))
		"exam_bed":
			box(n, Vector3(0.8, 0.12, 1.9), Vector3(0, 0.75, 0), m(ArtStyle.sw("glass"), 0.5))
			box(n, Vector3(0.7, 0.7, 1.7), Vector3(0, 0.35, 0), m(WHITE, 0.4))
			box(n, Vector3(0.05, 1.9, 1.9), Vector3(-0.8, 0.95, 0), m(ArtStyle.sw("fog_blue", 0.7), 0.9), false)
		"wardrobe":
			box(n, Vector3(1.2, 2.1, 0.6), Vector3(0, 1.05, 0), m(WOOD_LIGHT, 0.6))
			box(n, Vector3(0.01, 1.9, 0.01), Vector3(0, 1.05, -0.305), m(WOOD_DARK))
			for s in [-0.08, 0.08]:
				box(n, Vector3(0.03, 0.2, 0.03), Vector3(s, 1.1, -0.32), m(METAL, 0.2, 0.9))
		"rack":
			var w := float(opts.get("w", 1.6))
			box(n, Vector3(w, 0.04, 0.04), Vector3(0, 1.6, 0), m(METAL, 0.2, 0.9))
			for s in [-1, 1]:
				box(n, Vector3(0.04, 1.6, 0.04), Vector3(s * w / 2, 0.8, 0), m(METAL, 0.2, 0.9))
			var cols := [ArtStyle.sw("rose"), ArtStyle.sw("blue"), ArtStyle.sw("paper"), ArtStyle.sw("stone_dark"), ArtStyle.sw("mint")]
			var x := -w / 2 + 0.15
			while x < w / 2 - 0.1:
				box(n, Vector3(0.05, 0.75, 0.45), Vector3(x, 1.18, 0), m(cols[rng.randi() % cols.size()], 0.9), false)
				x += 0.12
			solid = false
		"mirror":
			box(n, Vector3(1.0, 1.6, 0.05), Vector3(0, 1.3, 0), m(ArtStyle.sw("fog_blue"), 0.02, 1.0))
			box(n, Vector3(1.1, 1.7, 0.04), Vector3(0, 1.3, -0.03), m(WOOD_DARK))
			solid = false
		"plant":
			var s := float(opts.get("s", 1.0))
			cyl(n, 0.22 * s, 0.17 * s, 0.4 * s, Vector3(0, 0.2 * s, 0), m(ArtStyle.sw("paper"), 0.8))
			for i in 5:
				var a := TAU * i / 5 + rng.randf()
				sph(n, rng.randf_range(0.2, 0.3) * s, Vector3(cos(a) * 0.14 * s, (0.62 + rng.randf() * 0.4) * s, sin(a) * 0.14 * s), m(ArtStyle.sw("leaf").lerp(ArtStyle.sw("grass"), rng.randf()), 0.9), 8)
			solid = false
		"rug":
			var w := float(opts.get("w", 2.4))
			var d := float(opts.get("d", 1.6))
			box(n, Vector3(w, 0.02, d), Vector3(0, 0.01, 0), m(accent.lerp(ArtStyle.sw("cream"), 0.3), 0.98), false)
			box(n, Vector3(w - 0.3, 0.021, d - 0.3), Vector3(0, 0.012, 0), m(accent.darkened(0.2), 0.98), false)
			solid = false
		"painting":
			var c1 := Color.from_hsv(rng.randf(), 0.5, 0.8)
			box(n, Vector3(1.0, 0.7, 0.04), Vector3(0, 1.7, 0), m(WOOD_DARK))
			box(n, Vector3(0.9, 0.6, 0.02), Vector3(0, 1.7, 0.03), m(c1, 0.8), false)
			sph(n, 0.12, Vector3(0.18, 1.8, 0.04), m(ArtStyle.sw("yellow"), 0.8), 8)
			box(n, Vector3(0.9, 0.2, 0.02), Vector3(0, 1.5, 0.035), m(c1.darkened(0.3), 0.8), false)
			solid = false
		"pendant":
			var k := int(opts.get("n", 1))
			for i in k:
				var x := (i - (k - 1) / 2.0) * 1.6
				cyl(n, 0.01, 0.01, 0.9, Vector3(x, 2.75, 0), m(DARK))
				cyl(n, 0.05, 0.25, 0.25, Vector3(x, 2.2, 0), m(accent, 0.5))
				sph(n, 0.08, Vector3(x, 2.07, 0), m(ArtStyle.sw("lamp_soft"), 0.5, 0.0, 3.0), 8)
			solid = false
		"lamp":
			cyl(n, 0.15, 0.15, 0.03, Vector3(0, 0.02, 0), m(DARK, 0.3, 0.7))
			cyl(n, 0.02, 0.02, 1.5, Vector3(0, 0.77, 0), m(DARK, 0.3, 0.7))
			cyl(n, 0.12, 0.22, 0.3, Vector3(0, 1.6, 0), m(ArtStyle.sw("sand"), 0.8, 0.0, 1.6))
			solid = false
		"desk_lamp":
			cyl(n, 0.08, 0.08, 0.02, Vector3(0, 0.78, 0), m(DARK, 0.3, 0.7))
			cyl(n, 0.012, 0.012, 0.35, Vector3(0, 0.95, 0), m(DARK, 0.3, 0.7))
			cyl(n, 0.04, 0.1, 0.1, Vector3(0, 1.12, 0), m(ArtStyle.sw("lamp_warm"), 0.6, 0.0, 2.0))
			solid = false
		"whiteboard", "blackboard", "menu_board", "screen":
			var w := float(opts.get("w", 2.4))
			var c: Color = {"whiteboard": WHITE, "blackboard": ArtStyle.sw("charcoal"), "menu_board": ArtStyle.sw("ink"), "screen": ArtStyle.sw("navy")}[kind]
			var e := 1.2 if kind == "screen" else 0.0
			box(n, Vector3(w + 0.1, 1.3, 0.06), Vector3(0, 1.7, 0), m(DARK if kind != "whiteboard" else METAL))
			box(n, Vector3(w, 1.2, 0.02), Vector3(0, 1.7, 0.035), m(c, 0.7, 0.0, e), false)
			if kind in ["blackboard", "whiteboard", "menu_board"]:
				var lc := ArtStyle.sw("offwhite") if kind != "whiteboard" else ArtStyle.sw("navy")
				for i in 4:
					box(n, Vector3(rng.randf_range(0.6, w * 0.8), 0.04, 0.005), Vector3(rng.randf_range(-0.2, 0.2), 2.1 - i * 0.22, 0.048), m(lc, 0.8), false)
			solid = false
		"podium":
			box(n, Vector3(0.9, 1.1, 0.6), Vector3(0, 0.55, 0), m(WOOD_DARK, 0.5))
			box(n, Vector3(1.0, 0.05, 0.7), Vector3(0, 1.12, 0), m(WOOD, 0.4))
			cyl(n, 0.01, 0.01, 0.35, Vector3(0, 1.3, -0.15), m(DARK))
		"stage":
			var w := float(opts.get("w", 8.0))
			box(n, Vector3(w, 0.8, 3.5), Vector3(0, 0.4, 0), m(WOOD_DARK, 0.4))
			box(n, Vector3(w + 0.4, 5.0, 0.2), Vector3(0, 2.5, 1.9), m(ArtStyle.sw("crimson"), 0.9))
			for s in [-1, 1]:
				box(n, Vector3(1.4, 4.6, 0.3), Vector3(s * (w / 2 - 0.5), 3.1, -1.5), m(ArtStyle.sw("crimson"), 0.95))
			box(n, Vector3(w + 0.4, 0.8, 0.3), Vector3(0, 4.9, -1.5), m(ArtStyle.sw("velvet"), 0.95))
			for i in 4:
				sph(n, 0.18, Vector3(-w / 2 + 1 + i * (w - 2) / 3.0, 5.2, -2.0), m(ArtStyle.sw("gold"), 0.5, 0.0, 3.0), 8)
		"seats":
			var rows := int(opts.get("rows", 5))
			var cols := int(opts.get("cols", 8))
			for r in rows:
				box(n, Vector3(cols * 0.6 + 0.4, 0.3, 0.9), Vector3(0, r * 0.3 + 0.15, r * 0.9), m(ArtStyle.sw("stone_dark")), false)
				for c in cols:
					var x := -cols * 0.3 + 0.3 + c * 0.6
					box(n, Vector3(0.5, 0.1, 0.45), Vector3(x, r * 0.3 + 0.48, r * 0.9), m(ArtStyle.sw("crimson"), 0.9), false)
					box(n, Vector3(0.5, 0.5, 0.08), Vector3(x, r * 0.3 + 0.75, r * 0.9 + 0.25), m(ArtStyle.sw("crimson"), 0.9), false)
		"treadmill":
			box(n, Vector3(0.8, 0.2, 1.8), Vector3(0, 0.1, 0), m(DARK, 0.4))
			box(n, Vector3(0.6, 0.02, 1.5), Vector3(0, 0.21, 0.05), m(ArtStyle.sw("ink"), 0.9))
			for s in [-0.38, 0.38]:
				box(n, Vector3(0.05, 1.1, 0.05), Vector3(s, 0.7, -0.8), m(METAL, 0.3, 0.8))
			box(n, Vector3(0.8, 0.3, 0.2), Vector3(0, 1.3, -0.85), m(DARK))
			box(n, Vector3(0.5, 0.15, 0.01), Vector3(0, 1.35, -0.96), m(SCREEN, 0.3, 0.0, 1.5), false)
		"dumbbells":
			box(n, Vector3(1.6, 0.7, 0.5), Vector3(0, 0.35, 0), m(DARK, 0.4, 0.5))
			for i in 6:
				for s in [-0.12, 0.12]:
					cyl(n, 0.06, 0.06, 0.05, Vector3(-0.65 + i * 0.26 + s, 0.8, 0), m(ArtStyle.sw("graphite"), 0.3, 0.8), 10)
		"chess":
			box(n, Vector3(0.8, 0.05, 0.8), Vector3(0, 0.72, 0), m(WOOD_LIGHT, 0.5))
			for i in 4:
				for j in 4:
					if (i + j) % 2 == 0:
						box(n, Vector3(0.18, 0.005, 0.18), Vector3(-0.3 + i * 0.2, 0.75, -0.3 + j * 0.2), m(WOOD_DARK), false)
			for i in 6:
				cyl(n, 0.03, 0.04, 0.08, Vector3(rng.randf_range(-0.3, 0.3), 0.79, rng.randf_range(-0.3, 0.3)), m(DARK if i % 2 else WHITE, 0.3), 8)
			cyl(n, 0.06, 0.06, 0.7, Vector3(0, 0.35, 0), m(WOOD_DARK))
		"pingpong":
			box(n, Vector3(1.5, 0.05, 2.7), Vector3(0, 0.76, 0), m(ArtStyle.sw("forest"), 0.5))
			box(n, Vector3(1.55, 0.15, 0.02), Vector3(0, 0.86, 0), m(WHITE, 0.9), false)
			box(n, Vector3(0.02, 0.051, 2.7), Vector3(0, 0.765, 0), m(WHITE), false)
			for sx in [-0.65, 0.65]:
				for sz in [-1.2, 1.2]:
					box(n, Vector3(0.05, 0.74, 0.05), Vector3(sx, 0.37, sz), m(DARK))
		"blocks":
			var cols := [ArtStyle.sw("red"), ArtStyle.sw("blue"), ArtStyle.sw("gold"), ArtStyle.sw("grass")]
			for i in 10:
				var bb := box(n, Vector3(0.22, 0.22, 0.22), Vector3(rng.randf_range(-0.6, 0.6), 0.11 + (i % 3) * 0.22 * float(i < 3), rng.randf_range(-0.6, 0.6)), m(cols[i % 4], 0.6))
				bb.rotation.y = rng.randf() * TAU
			solid = false
		"slide":
			box(n, Vector3(0.9, 1.2, 0.9), Vector3(0, 0.6, 0.8), m(ArtStyle.sw("amber"), 0.6))
			var sl := box(n, Vector3(0.6, 0.05, 2.0), Vector3(0, 0.6, -0.5), m(ArtStyle.sw("red"), 0.3))
			sl.rotation.x = -0.55
			for i in 4:
				box(n, Vector3(0.6, 0.05, 0.15), Vector3(0, 0.25 + i * 0.3, 1.3), m(ArtStyle.sw("blue")), false)
		"ticket_screen":
			box(n, Vector3(1.4, 0.6, 0.08), Vector3(0, 2.3, 0), m(DARK))
			box(n, Vector3(1.3, 0.5, 0.01), Vector3(0, 2.3, 0.045), m(ArtStyle.sw("red"), 0.3, 0.0, 1.8), false)
			cyl(n, 0.02, 0.02, 1.0, Vector3(0, 2.8, 0), m(DARK))
			solid = false
		"atm":
			box(n, Vector3(0.8, 1.7, 0.6), Vector3(0, 0.85, 0), m(ArtStyle.sw("blue"), 0.4, 0.3))
			box(n, Vector3(0.5, 0.3, 0.02), Vector3(0, 1.3, -0.31), m(SCREEN, 0.3, 0.0, 1.5), false)
			box(n, Vector3(0.5, 0.15, 0.15), Vector3(0, 1.0, -0.33), m(DARK))
		"locker":
			var w := float(opts.get("w", 3.0))
			box(n, Vector3(w, 2.0, 0.5), Vector3(0, 1.0, 0), m(ArtStyle.sw("amber"), 0.5))
			var cols_ := int(w / 0.4)
			for i in cols_:
				for j in 5:
					box(n, Vector3(0.36, 0.36, 0.01), Vector3(-w / 2 + 0.2 + i * 0.4, 0.2 + j * 0.39, -0.255), m(ArtStyle.sw("gold"), 0.4), false)
					box(n, Vector3(0.04, 0.04, 0.02), Vector3(-w / 2 + 0.33 + i * 0.4, 0.2 + j * 0.39, -0.265), m(DARK), false)
		"flag":
			cyl(n, 0.02, 0.02, 2.4, Vector3(0, 1.2, 0), m(METAL, 0.2, 0.9))
			box(n, Vector3(0.9, 0.6, 0.01), Vector3(0.45, 2.1, 0), m(ArtStyle.sw("signal_red"), 0.8), false)
			solid = false
		"car_display":
			var c := Palette.hexc(opts.get("color", ""), ArtStyle.sw("red"))
			cyl(n, 2.2, 2.2, 0.1, Vector3(0, 0.05, 0), m(ArtStyle.sw("mist"), 0.1, 0.4), 32)
			box(n, Vector3(1.8, 0.6, 4.2), Vector3(0, 0.55, 0), m(c, 0.15, 0.5))
			box(n, Vector3(1.6, 0.5, 2.2), Vector3(0, 1.1, 0.2), m(c, 0.15, 0.5))
			box(n, Vector3(1.55, 0.42, 2.1), Vector3(0, 1.12, 0.2), m(ArtStyle.sw("charcoal", 0.7), 0.05, 0.2), false)
			for sx in [-0.85, 0.85]:
				for sz in [-1.4, 1.4]:
					var wh := cyl(n, 0.34, 0.34, 0.24, Vector3(sx, 0.34, sz), m(DARK, 0.6), 16)
					wh.rotation.z = PI / 2
		"fire_truck":
			box(n, Vector3(2.4, 1.2, 7.0), Vector3(0, 1.1, 0), m(ArtStyle.sw("signal_red"), 0.3, 0.3))
			box(n, Vector3(2.4, 1.1, 2.0), Vector3(0, 2.2, -2.4), m(ArtStyle.sw("signal_red"), 0.3, 0.3))
			box(n, Vector3(2.3, 0.6, 1.9), Vector3(0, 2.3, -2.45), m(ArtStyle.sw("charcoal", 0.7), 0.05), false)
			box(n, Vector3(0.3, 0.3, 5.0), Vector3(0, 1.9, 0.8), m(METAL, 0.2, 0.9))
			for i in 2:
				box(n, Vector3(0.4, 0.2, 0.3), Vector3(-0.5 + i, 2.85, -2.4), m(ArtStyle.sw("signal_blue") if i else ArtStyle.sw("signal_red"), 0.3, 0.0, 3.0), false)
			for sx in [-1.1, 1.1]:
				for sz in [-2.4, 0.5, 2.4]:
					var wh := cyl(n, 0.5, 0.5, 0.3, Vector3(sx, 0.5, sz), m(DARK, 0.6), 16)
					wh.rotation.z = PI / 2
		"printer":
			box(n, Vector3(0.6, 0.9, 0.5), Vector3(0, 0.45, 0), m(ArtStyle.sw("mist"), 0.4))
			box(n, Vector3(0.5, 0.05, 0.35), Vector3(0, 0.92, 0), m(DARK))
		"water_cooler":
			box(n, Vector3(0.35, 1.0, 0.35), Vector3(0, 0.5, 0), m(WHITE, 0.4))
			cyl(n, 0.16, 0.16, 0.45, Vector3(0, 1.22, 0), m(ArtStyle.sw("lamp_cool", 0.6), 0.1), 16)
		"produce":
			# 菜市场摊位：木台 + 顶棚 + 一堆彩色果蔬
			box(n, Vector3(2.4, 0.8, 1.0), Vector3(0, 0.4, 0), m(WOOD, 0.8))
			var cols := [ArtStyle.sw("red"), ArtStyle.sw("amber"), ArtStyle.sw("grass"), ArtStyle.sw("purple"), ArtStyle.sw("yellow")]
			for i in 30:
				sph(n, rng.randf_range(0.07, 0.12), Vector3(rng.randf_range(-1.1, 1.1), 0.9, rng.randf_range(-0.4, 0.4)), m(cols[i % 5], 0.7), 6)
			for s in [-1.15, 1.15]:
				box(n, Vector3(0.05, 2.2, 0.05), Vector3(s, 1.1, 0.45), m(WOOD_DARK))
			box(n, Vector3(2.6, 0.05, 1.3), Vector3(0, 2.2, 0.2), m(accent, 0.8))
		"medicine_cabinet":
			box(n, Vector3(2.4, 2.0, 0.4), Vector3(0, 1.0, 0), m(WHITE, 0.4))
			for L in 5:
				for i in 10:
					box(n, Vector3(0.16, 0.22, 0.2), Vector3(-1.05 + i * 0.23, 0.25 + L * 0.37, -0.05),
						m([ArtStyle.sw("offwhite"), ArtStyle.sw("cyan"), ArtStyle.sw("coral"), ArtStyle.sw("green")][(i + L) % 4], 0.5), false)
			box(n, Vector3(0.3, 0.3, 0.02), Vector3(0, 2.2, 0), m(ArtStyle.sw("green"), 0.4, 0.0, 1.5), false)
		"reception":
			box(n, Vector3(3.0, 1.1, 0.8), Vector3(0, 0.55, 0), m(WHITE, 0.3))
			box(n, Vector3(3.1, 0.06, 0.9), Vector3(0, 1.12, 0), m(accent, 0.3))
			box(n, Vector3(3.0, 0.25, 0.02), Vector3(0, 0.7, -0.41), m(accent, 0.4, 0.0, 0.8), false)
			box(n, Vector3(0.5, 0.35, 0.03), Vector3(0.8, 1.35, 0.1), m(DARK))
		"cart":
			box(n, Vector3(0.55, 0.45, 0.8), Vector3(0, 0.6, 0), m(ArtStyle.sw("red"), 0.4, 0.4))
			box(n, Vector3(0.55, 0.04, 0.04), Vector3(0, 0.95, 0.45), m(DARK))
			for sx in [-0.22, 0.22]:
				for sz in [-0.35, 0.35]:
					cyl(n, 0.06, 0.06, 0.04, Vector3(sx, 0.06, sz), m(DARK), 8).rotation.z = PI / 2
			solid = false
		"piano":
			box(n, Vector3(1.5, 1.2, 0.6), Vector3(0, 0.6, 0), m(ArtStyle.sw("deep_navy"), 0.15, 0.3))
			box(n, Vector3(1.4, 0.05, 0.3), Vector3(0, 0.75, -0.4), m(WHITE, 0.3))
			solid = true
		"bathtub":
			box(n, Vector3(0.8, 0.55, 1.7), Vector3(0, 0.28, 0), m(WHITE, 0.2))
			box(n, Vector3(0.65, 0.05, 1.5), Vector3(0, 0.5, 0), m(ArtStyle.sw("lamp_cool", 0.8), 0.05), false)
		"toilet":
			box(n, Vector3(0.4, 0.4, 0.55), Vector3(0, 0.2, 0), m(WHITE, 0.2))
			box(n, Vector3(0.45, 0.5, 0.2), Vector3(0, 0.55, 0.25), m(WHITE, 0.2))
		"partition":
			var w := float(opts.get("w", 3.0))
			box(n, Vector3(w, 1.2, 0.06), Vector3(0, 0.6, 0), m(Palette.hexc(opts.get("color", ""), ArtStyle.sw("metal")), 0.9))
			solid = true
		"banner":
			box(n, Vector3(float(opts.get("w", 3.0)), 0.6, 0.02), Vector3(0, 2.4, 0), m(accent, 0.8, 0.0, 0.4), false)
			solid = false
		_:
			# v24：细节物件 / 未来设施家具交给 props_lib（不再是一个方块）
			var PL = load("res://scripts/interior/props_lib.gd")
			if PL.has_kind(kind):
				var r: Array = PL.make(kind, opts, accent, rng)
				var pn: Node3D = r[0]
				pn.name = kind
				pn.set_meta("solid", bool(r[1]))
				n.free()
				return pn
			box(n, Vector3(0.8, 0.8, 0.8), Vector3(0, 0.4, 0), m(accent))
	n.set_meta("solid", solid)
	return n


## 家具的大致占地（用于碰撞）
static func footprint(kind: String, opts: Dictionary) -> Vector3:
	match kind:
		"sofa": return Vector3(float(opts.get("w", 2.0)), 0.9, 0.85)
		"table": return Vector3(float(opts.get("w", 1.4)), 0.8, float(opts.get("d", 0.8)))
		"table_round": return Vector3(0.9, 0.8, 0.9)
		"desk": return Vector3(float(opts.get("w", 1.4)), 0.8, 0.7)
		"school_desk": return Vector3(1.1, 0.75, 0.5)
		"meeting_table": return Vector3(float(opts.get("w", 4.0)), 0.8, 1.4)
		"counter", "bar": return Vector3(float(opts.get("w", 3.0)), 1.1, 0.8)
		"cashier": return Vector3(1.7, 1.0, 0.7)
		"shelf": return Vector3(float(opts.get("w", 2.4)), float(opts.get("h", 1.9)), 0.5)
		"bookshelf": return Vector3(float(opts.get("w", 2.0)), float(opts.get("h", 2.3)), 0.4)
		"fridge": return Vector3(float(opts.get("w", 0.8)), 1.9, 0.7)
		"freezer": return Vector3(float(opts.get("w", 2.2)), 1.9, 0.7)
		"stove": return Vector3(1.8, 0.9, 0.65)
		"bed": return Vector3(1.7, 0.7, 2.1)
		"bed_single": return Vector3(1.1, 0.7, 2.1)
		"stage": return Vector3(float(opts.get("w", 8.0)), 0.8, 3.5)
		"car_display": return Vector3(1.9, 1.3, 4.3)
		"fire_truck": return Vector3(2.4, 2.8, 7.0)
		"pingpong": return Vector3(1.5, 0.8, 2.7)
		"treadmill": return Vector3(0.8, 1.4, 1.8)
		"partition": return Vector3(float(opts.get("w", 3.0)), 1.2, 0.06)
		"produce": return Vector3(2.4, 0.9, 1.0)
		"reception": return Vector3(3.0, 1.1, 0.8)
		"locker": return Vector3(float(opts.get("w", 3.0)), 2.0, 0.5)
		"medicine_cabinet": return Vector3(2.4, 2.0, 0.4)
	var PL = load("res://scripts/interior/props_lib.gd")
	if PL.has_kind(kind):
		return PL.footprint(kind, opts)
	return Vector3(0.8, 0.8, 0.8)
