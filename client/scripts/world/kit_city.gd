extends RefCounted
## v26 城市套件装配：用 CC0 模型（Kenney City / Nature、KayKit City）替换程序化方块。
##   building(b)      按业态 / 尺寸挑模型并拼装（主楼 + 裙楼 / 连排），保留招牌、碰撞、夜间窗灯、施工状态接口
##   trees(...)       风格化树（Kenney Nature 多种 × 季节变体）MultiMesh + 风动
##   street_props(...)路灯 / 长椅 / 垃圾桶 / 消防栓 / 灌木 / 花丛
## 每个入口在模型缺失时返回 false / null，调用方保留原程序化实现（不会出现空洞）。

const KitLib := preload("res://scripts/world/kit_lib.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const KIT_SHADER := preload("res://shaders/kit.gdshader")
const FOLIAGE_KIT := preload("res://shaders/foliage_kit.gdshader")

const COM := "kenney_commercial"
const SUB := "kenney_suburban"
const NAT := "kenney_nature"

# 业态 → 候选模型（Kenney 建筑正面朝 -Z，已用 tools/blender/front.py 核对）
const KIND_MODELS := {
	"house": [[SUB, "building-type-a"], [SUB, "building-type-c"], [SUB, "building-type-e"], [SUB, "building-type-i"], [SUB, "building-type-k"],
		[SUB, "building-type-l"], [SUB, "building-type-o"], [SUB, "building-type-p"], [SUB, "building-type-s"], [SUB, "building-type-t"]],
	"apartment": [[COM, "building-l"], [COM, "building-m"], [COM, "building-g"], [COM, "building-f"], [COM, "building-skyscraper-a"]],
	"office": [[COM, "building-skyscraper-b"], [COM, "building-skyscraper-c"], [COM, "building-skyscraper-d"], [COM, "building-skyscraper-e"]],
	"bank": [[COM, "building-skyscraper-a"], [COM, "building-skyscraper-e"]],
	"news": [[COM, "building-skyscraper-c"], [COM, "building-m"]],
	"incubator": [[COM, "building-k"], [COM, "building-i"]],
	"shop": [[COM, "building-a"], [COM, "building-b"], [COM, "building-c"], [COM, "building-d"], [COM, "building-e"], [COM, "building-h"]],
	"civic": [[COM, "building-i"], [COM, "building-k"], [COM, "building-j"], [COM, "building-n"]],
}
const KIND_GROUP := {"cafe": "shop", "restaurant": "shop", "convenience": "shop", "boutique": "shop", "bar": "shop", "supermarket": "shop",
	"gym": "civic", "theater": "civic", "community": "civic", "cityhall": "civic", "police": "civic", "school": "civic", "library": "civic",
	"clinic": "civic", "pharmacy": "shop", "barber": "shop"}
const SHOP_KINDS := ["cafe", "restaurant", "supermarket", "convenience", "boutique", "bar", "gym", "theater", "clinic", "pharmacy", "barber"]
# 不替换的类型（有专属外观 / 户外设施）
const SKIP := ["park", "plaza", "villa", "zoo", "parking_lot", "bus_stop", "sports_court", "pocket_park", "metro_station", "train_station"]

static var _kit_mats: Dictionary = {}
static var _foliage_mats: Array = []


static func enabled() -> bool:
	return KitLib.has(KitLib.path(COM, "building-a"))


# ================================================================ 材质 ====
## 把模型的所有表面换成 kit 着色器（共享 colormap；按墙色 / 窗灯参数区分实例）
static func kit_material(src: Material, wall: Color, wall_k: float, windows: bool, seed: float, shop: bool) -> ShaderMaterial:
	var tex: Texture2D = null
	if src is BaseMaterial3D:
		tex = (src as BaseMaterial3D).albedo_texture
	var key := "%s|%s|%.2f|%s|%.2f|%s" % [str(tex.get_rid()) if tex else "-", wall.to_html(), wall_k, windows, seed, shop]
	if _kit_mats.has(key):
		return _kit_mats[key]
	var m := ShaderMaterial.new()
	m.shader = KIT_SHADER
	if tex:
		m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("wall_tint", wall)
	m.set_shader_parameter("wall_k", wall_k)
	m.set_shader_parameter("windows", 1.0 if windows else 0.0)
	m.set_shader_parameter("seed", seed)
	m.set_shader_parameter("shop_lit", 1.0 if shop else 0.0)
	_kit_mats[key] = m
	return m


static func retint(n: Node, wall: Color, wall_k: float, windows: bool, seed: float, shop: bool, out: Array) -> void:
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if not (src is BaseMaterial3D) or (src as BaseMaterial3D).albedo_texture == null:
				continue
			var m := kit_material(src, wall, wall_k, windows, seed, shop)
			mi.set_surface_override_material(i, m)
			if not out.has(m):
				out.append(m)


# ================================================================ 建筑 ====
## 返回建筑节点（脚本 KitBuilding，接口同 BuildingMesh），不适用时返回 null
static func building(b: Dictionary) -> Node3D:
	if not enabled():
		return null
	var kind := str(b.get("kind", ""))
	if kind in SKIP or str(b.get("status", "open")) == "construction":
		return null
	var ftp: Dictionary = State.ftype(kind)
	if str((ftp.get("appearance", {}) as Dictionary).get("style", "")) == "future":
		return null
	var group := kind if KIND_MODELS.has(kind) else str(KIND_GROUP.get(kind, ""))
	if group == "":
		var cat := str(ftp.get("category", ""))
		group = {"food": "shop", "retail": "shop", "service": "shop", "office": "office", "finance": "bank", "housing": "apartment"}.get(cat, "civic")
	var cands: Array = KIND_MODELS.get(group, [])
	if cands.is_empty():
		return null
	var node: Node3D = load("res://scripts/world/kit_building.gd").new()
	if not node.call("setup", b, cands, kind in SHOP_KINDS):
		node.free()
		return null
	return node


# ================================================================ 树木 ====
const TREE_SETS := {
	# 季节变体：[普通, 秋]；深色版用于外围树林
	"street": [["tree_oak", "tree_oak_fall"], ["tree_default", "tree_default_fall"], ["tree_detailed", "tree_detailed_fall"], ["tree_fat", "tree_fat_fall"]],
	"forest": [["tree_pineRoundA", "tree_pineRoundA"], ["tree_pineRoundB", "tree_pineRoundB"], ["tree_pineTallA", "tree_pineTallA"],
		["tree_cone_dark", "tree_cone_fall"], ["tree_oak_dark", "tree_oak_fall"], ["tree_plateau_dark", "tree_plateau_fall"], ["tree_tall_dark", "tree_tall_fall"]],
}


static func foliage_mat(src: Material) -> Material:
	if not (src is BaseMaterial3D):
		return src
	var sm := src as BaseMaterial3D
	var nm := String(sm.resource_name).to_lower()
	var is_leaf := nm.begins_with("leaf") or nm == "grass" or nm.begins_with("color")
	var m := ShaderMaterial.new()
	m.shader = FOLIAGE_KIT
	m.set_shader_parameter("base_color", sm.albedo_color)
	m.set_shader_parameter("sway_k", 1.0 if is_leaf else 0.15)
	m.set_shader_parameter("leaf", 1.0 if is_leaf else 0.0)
	_foliage_mats.append(m)
	return m


## 按点位批量种树（MultiMesh，每种模型一组）；返回是否成功
static func trees(parent: Node3D, pts: Array, forest_from: int, rng: RandomNumberGenerator, season: int) -> bool:
	if not KitLib.has(KitLib.path(NAT, "tree_oak")):
		return false
	var root := Node3D.new()
	root.name = "KitTrees"
	parent.add_child(root)
	var groups := {}
	for i in pts.size():
		var p: Vector3 = pts[i]
		var set_name := "forest" if i >= forest_from else "street"
		var sets: Array = TREE_SETS[set_name]
		var pick: Array = sets[rng.randi() % sets.size()]
		var h := rng.randf_range(5.5, 8.5) if set_name == "street" else rng.randf_range(7.0, 13.0)
		for v in 2:
			var key := KitLib.path(NAT, str(pick[v]))
			if not groups.has(key):
				groups[key] = [[], [], v]
			(groups[key][0] as Array).append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * (h / 1.5)), Vector3(p.x, 0.15, p.z)))
	# 普通 / 秋季两套 MultiMesh，按季节切换可见性
	for key in groups:
		var xs: Array = groups[key][0]
		var v: int = groups[key][2]
		var base := KitLib.fit_xform(key, Vector3(0, 1.5, 0), "height")
		var made := KitLib.multimesh(root, key, base, xs, true, foliage_mat, 600.0)
		for mmi in made:
			mmi.set_meta("season_variant", v)
			mmi.add_to_group("kit_trees")
	set_season(parent, season, 0.0)
	return true


static func set_season(town: Node, season: int, snow: float) -> void:
	if town == null or not town.is_inside_tree():
		return
	for mmi in town.get_tree().get_nodes_in_group("kit_trees"):
		var v := int(mmi.get_meta("season_variant", 0))
		# 秋天（2）用秋色变体；普通变体在秋天隐藏（避免重叠）
		(mmi as Node3D).visible = (v == 1) == (season == 2)
	var tint: Color = [Color(1.0, 1.04, 0.96), Color(0.95, 1.0, 0.9), Color(1.0, 1.0, 1.0), Color(0.82, 0.86, 0.9)][clampi(season, 0, 3)]
	for m in _foliage_mats:
		(m as ShaderMaterial).set_shader_parameter("season_tint", tint)
		(m as ShaderMaterial).set_shader_parameter("snow", snow)


static func set_wind(w: float) -> void:
	for m in _foliage_mats:
		(m as ShaderMaterial).set_shader_parameter("wind", w)


# ================================================================ 街道家具 ====
## 路灯：返回 true 表示已用模型替换灯杆（发光灯泡 / 灯光仍由 town_builder 管理）
static func lamp_posts(parent: Node3D, posts: Array) -> bool:
	var p := KitLib.path("kenney_roads", "light-square")
	if not KitLib.has(p):
		return false
	var base := KitLib.fit_xform(p, Vector3(0, 5.2, 0), "height")
	KitLib.multimesh(parent, p, base, posts, true, Callable(), 420.0)
	return true


## 散布型街道家具：kind → 模型、目标高度
const PROP_MODELS := {
	"bench": ["kaykit_city", "bench", 0.9],
	"bin": ["kaykit_city", "trash_A", 1.0],
	"hydrant": ["kaykit_city", "firehydrant", 0.8],
	"dumpster": ["kaykit_city", "dumpster", 1.4],
	"box": ["kaykit_city", "box_A", 0.7],
	"cone": ["kenney_roads", "construction-cone", 0.7],
	"sign": ["kenney_roads", "road-sign-street", 2.6],
	"pole": ["kenney_roads", "electricity-pole", 9.0],
	"bush": [NAT, "plant_bushLarge", 1.1],
	"bush2": [NAT, "plant_bushDetailed", 1.3],
	"flower_r": [NAT, "flower_redA", 0.5],
	"flower_y": [NAT, "flower_yellowA", 0.45],
	"flower_p": [NAT, "flower_purpleA", 0.5],
	"grass": [NAT, "grass_large", 0.5],
	"rock": [NAT, "rock_smallA", 0.5],
	"rock_l": [NAT, "rock_largeB", 1.6],
	"planter": [SUB, "planter", 0.9],
	"fence": [SUB, "fence", 1.0],
}


static func prop_path(kind: String) -> String:
	var e: Array = PROP_MODELS.get(kind, [])
	return KitLib.path(str(e[0]), str(e[1])) if not e.is_empty() else ""


## 批量放置同类家具（xforms 为世界变换）；返回是否成功
static func scatter(parent: Node3D, kind: String, xforms: Array, shadow := true, vis := 260.0) -> bool:
	var p := prop_path(kind)
	if p == "" or not KitLib.has(p) or xforms.is_empty():
		return false
	var e: Array = PROP_MODELS[kind]
	var base := KitLib.fit_xform(p, Vector3(0, float(e[2]), 0), "height")
	var fn := foliage_mat if str(e[0]) == NAT else Callable()
	KitLib.multimesh(parent, p, base, xforms, shadow, fn, vis)
	return true


## 单件（需要单独碰撞 / 交互时）
static func prop(kind: String, h_override := 0.0) -> Node3D:
	var p := prop_path(kind)
	if p == "":
		return null
	var e: Array = PROP_MODELS[kind]
	return KitLib.make(p, Vector3(0, h_override if h_override > 0 else float(e[2]), 0), "height")
