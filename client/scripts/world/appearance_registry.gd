extends RefCounted
## 外观注册表（v2.0 F8）：设施类型 → 构建函数。未注册的类型按 appearance.style / category 兜底为通用建筑。
## 新增设施类型时：服务器下发 facility_types（含 appearance），这里无需改代码即可显示；
## 想要专门的外观，在 BUILDERS 里注册一个函数即可。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const BuildingMesh := preload("res://scripts/world/building_mesh.gd")
const VillaScript := preload("res://scripts/world/villa.gd")
const ZooScript := preload("res://scripts/world/zoo.gd")
const FutureScript := preload("res://scripts/world/future_building.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

const BUILDERS := {
	"parking_lot": "_build_parking",
	"bus_stop": "_build_bus_stop",
	"sports_court": "_build_court",
	"pocket_park": "_build_garden",
	"metro_station": "_build_metro_entrance",
	"train_station": "_build_train_station",
}

# 风格 → 通用 BuildingMesh 使用的 kind（决定颜色、雨棚、玻璃等）
const STYLE_KIND := {"shop": "cafe", "market": "supermarket", "tower": "office", "civic": "community", "station": "convenience",
	"apartment": "apartment", "house": "house", "industrial": "office"}
const CATEGORY_STYLE := {"food": "shop", "retail": "shop", "service": "shop", "office": "tower", "finance": "tower", "public": "civic",
	"safety": "civic", "health": "civic", "education": "civic", "culture": "civic", "transport": "station", "utility": "industrial",
	"housing": "apartment", "media": "civic", "tourism": "shop"}


static func has_special(kind: String) -> bool:
	return BUILDERS.has(kind)


static func build(b: Dictionary, parent: Node3D) -> Node3D:
	var kind := str(b.get("kind", ""))
	# v10/v11：查找顺序 资产清单 → 专用外观 → 程序化兜底（在建中的建筑仍走程序化脚手架）
	if str(b.get("status", "open")) != "construction":
		var asset := preload("res://scripts/world/asset_library.gd").facility(b)
		if asset != null:
			asset.name = "B_" + str(b["id"])
			parent.add_child(asset)
			return asset
		# v26：CC0 城市套件（Kenney City Kit）拼装；不适用的类型（公园 / 专属外观 / 未来建筑）返回 null
		if Settings.kit_art:
			var kb := preload("res://scripts/world/kit_city.gd").building(b)
			if kb != null:
				parent.add_child(kb)
				add_collision(kb, b)
				return kb
	# v7：别墅 / 动物园有独立的外观脚本
	# v8：未来设施（appearance.style = future）
	var ftp: Dictionary = State.ftype(kind)
	if str((ftp.get("appearance", {}) as Dictionary).get("style", "")) == "future":
		var fb: Node3D = FutureScript.new()
		fb.name = "B_" + str(b["id"])
		parent.add_child(fb)
		fb.call("setup", b)
		return fb
	if kind in ["villa", "zoo"]:
		var sn: Node3D = VillaScript.new() if kind == "villa" else ZooScript.new()
		sn.name = "B_" + str(b["id"])
		parent.add_child(sn)
		sn.call("setup", b)
		return sn
	if BUILDERS.has(kind):
		var inst = load("res://scripts/world/appearance_registry.gd").new()
		var n: Node3D = inst.call(BUILDERS[kind], b)
		n.name = "B_" + str(b["id"])
		parent.add_child(n)
		add_collision(n, b)
		return n
	var bm := BuildingMesh.new()
	bm.name = "B_" + str(b["id"])
	parent.add_child(bm)
	var data := b.duplicate()
	# 未知类型：映射到已知风格
	if not (kind in BuildingMesh.KNOWN_KINDS):
		var ft: Dictionary = State.ftype(kind)
		var ap: Dictionary = ft.get("appearance", {})
		var style := str(ap.get("style", CATEGORY_STYLE.get(str(ft.get("category", "")), "shop")))
		data["kind"] = STYLE_KIND.get(style, "cafe")
		data["_color"] = ap.get("color", "")
		data["_icon"] = ap.get("icon", "")
	bm.setup(data)
	add_collision(bm, b)
	return bm


## 建筑碰撞（主人公与车辆不能穿墙）。户外设施不加。
static func add_collision(n: Node3D, b: Dictionary) -> void:
	var kind := str(b.get("kind", ""))
	if kind in ["park", "plaza", "parking_lot", "bus_stop", "sports_court", "pocket_park", "metro_station", "train_station", "zoo", "villa"]:
		return
	var h := float(b.get("h", 8))
	if h < 1.0:
		return
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(float(b["w"]) - 0.4, h, float(b["d"]) - 0.4)
	cs.shape = bx
	cs.position.y = h / 2
	body.add_child(cs)
	n.add_child(body)


# ------------------------------------------------------------ 专用外观 ----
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


func _label(p: Node3D, text: String, pos: Vector3, size := 64) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UITheme.font_bold()
	l.font_size = size
	l.pixel_size = 0.016
	l.outline_size = 12
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.position = pos
	p.add_child(l)


func _build_parking(b: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(float(b["x"]), 0, float(b["z"]))
	var w := float(b["w"])
	var d := float(b["d"])
	_box(n, Vector3(w, 0.12, d), Vector3(0, 0.06, 0), _m(ArtStyle.sw("charcoal"), 0.9))
	var line := _m(ArtStyle.sw("offwhite"), 0.7)
	var along_x := w >= d
	var L := w if along_x else d
	var cross := d if along_x else w
	var slots := int(L / 2.7)
	for i in slots + 1:
		var t := -L / 2 + i * L / slots
		for side in [-1, 1]:
			var pos := Vector3(t, 0.13, side * cross * 0.28) if along_x else Vector3(side * cross * 0.28, 0.13, t)
			var size := Vector3(0.12, 0.02, cross * 0.4) if along_x else Vector3(cross * 0.4, 0.02, 0.12)
			_box(n, size, pos, line)
	# P 标志
	var pole := _box(n, Vector3(0.15, 3.2, 0.15), Vector3(w / 2 - 0.5, 1.6, d / 2 - 0.5), _m(ArtStyle.sw("stone_dark")))
	pole.name = "Pole"
	var sign := _box(n, Vector3(1.1, 1.1, 0.1), Vector3(w / 2 - 0.5, 3.4, d / 2 - 0.5), _m(ArtStyle.sw("signal_blue"), 0.5))
	sign.name = "Sign"
	_label(n, "🅿 " + str(b.get("name", "停车场")), Vector3(0, 3.6, d / 2), 56)
	# 收费亭
	_box(n, Vector3(1.6, 2.4, 1.6), Vector3(-w / 2 + 1.2, 1.2, d / 2 - 1.2), _m(ArtStyle.sw("offwhite")))
	return n


func _build_bus_stop(b: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(float(b["x"]), 0.18, float(b["z"]))
	var frame := _m(ArtStyle.sw("charcoal"), 0.4)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = ArtStyle.sw("sky", 0.35)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_box(n, Vector3(5, 0.15, 1.8), Vector3(0, 2.7, 0), frame)
	for sx in [-2.3, 2.3]:
		_box(n, Vector3(0.12, 2.7, 0.12), Vector3(sx, 1.35, -0.8), frame)
	_box(n, Vector3(4.6, 2.1, 0.06), Vector3(0, 1.4, -0.85), glass)
	_box(n, Vector3(3.4, 0.12, 0.5), Vector3(0, 0.5, -0.5), _m(ArtStyle.sw("wood_light")))
	_label(n, "🚌 " + str(b.get("name", "公交站")), Vector3(0, 3.2, 0), 48)
	return n


func _build_metro_entrance(b: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(float(b["x"]), 0.18, float(b["z"]))
	var purple := _m(ArtStyle.sw("purple"), 0.5)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = ArtStyle.sw("fog_blue", 0.4)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_box(n, Vector3(5.0, 0.2, 4.0), Vector3(0, 3.0, 0), purple)
	for sx in [-2.3, 2.3]:
		_box(n, Vector3(0.15, 3.0, 0.15), Vector3(sx, 1.5, 1.8), _m(ArtStyle.sw("charcoal")))
		_box(n, Vector3(0.06, 2.6, 3.6), Vector3(sx, 1.4, 0), glass)
	_box(n, Vector3(4.0, 0.2, 3.0), Vector3(0, 0.1, -0.2), _m(ArtStyle.sw("slate")))
	_box(n, Vector3(1.0, 1.0, 0.12), Vector3(0, 3.8, 1.9), _m(ArtStyle.sw("white")))
	_label(n, "🚇 " + str(b.get("name", "地铁站")), Vector3(0, 4.6, 0), 52)
	return n


func _build_train_station(b: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(float(b["x"]), 0, float(b["z"]))
	var w := float(b["w"])
	var d := float(b["d"])
	var h := float(b.get("h", 16))
	var stone := _m(ArtStyle.sw("paper"), 0.7)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = ArtStyle.sw("glass", 0.55)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.3
	_box(n, Vector3(w, h * 0.6, d), Vector3(0, h * 0.3, 0), stone)
	_box(n, Vector3(w * 0.9, h * 0.45, 0.1), Vector3(0, h * 0.3, d / 2 + 0.05), glass)
	# 拱形屋顶（分段）
	for i in 7:
		var a := PI * i / 6.0
		var seg := _box(n, Vector3(w + 2, 0.4, d * 0.3), Vector3(0, h * 0.6 + sin(a) * 4.0, -cos(a) * d * 0.45), _m(ArtStyle.sw("steel_blue"), 0.4))
		seg.rotation.x = -cos(a) * 0.7
	_box(n, Vector3(8, 2.0, 0.3), Vector3(0, h * 0.6 + 5.0, d / 2 * 0.5), _m(ArtStyle.sw("navy")))
	_label(n, "🚆 星湾火车站  STARBAY STATION", Vector3(0, h * 0.6 + 6.6, 0), 90)
	var clock := _box(n, Vector3(3, 3, 0.3), Vector3(0, h * 0.45, d / 2 + 0.2), _m(ArtStyle.sw("white")))
	clock.name = "Clock"
	# 站前广场
	_box(n, Vector3(w, 0.1, 14), Vector3(0, 0.05, d / 2 + 7), _m(ArtStyle.sw("blush"), 0.9))
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, h * 0.6, d)
	cs.shape = bs
	cs.position.y = h * 0.3
	body.add_child(cs)
	n.add_child(body)
	return n


func _build_court(b: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(float(b["x"]), 0, float(b["z"]))
	var w := float(b["w"])
	var d := float(b["d"])
	_box(n, Vector3(w, 0.12, d), Vector3(0, 0.06, 0), _m(ArtStyle.sw("terracotta"), 0.8))
	_box(n, Vector3(w * 0.9, 0.02, 0.1), Vector3(0, 0.13, d * 0.45), _m(Color.WHITE))
	_box(n, Vector3(w * 0.9, 0.02, 0.1), Vector3(0, 0.13, -d * 0.45), _m(Color.WHITE))
	_box(n, Vector3(0.1, 0.02, d * 0.9), Vector3(0, 0.13, 0), _m(Color.WHITE))
	for sx in [-1, 1]:
		_box(n, Vector3(0.15, 3.0, 0.15), Vector3(sx * (w / 2 - 0.6), 1.5, 0), _m(ArtStyle.sw("stone_dark")))
		_box(n, Vector3(0.1, 1.0, 1.6), Vector3(sx * (w / 2 - 0.8), 3.2, 0), _m(ArtStyle.sw("white")))
	_label(n, "🏀 " + str(b.get("name", "")), Vector3(0, 4.2, 0), 48)
	return n


func _build_garden(b: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(float(b["x"]), 0, float(b["z"]))
	var w := float(b["w"])
	var d := float(b["d"])
	_box(n, Vector3(w, 0.15, d), Vector3(0, 0.07, 0), _m(ArtStyle.sw("leaf")))
	_box(n, Vector3(w * 0.9, 0.06, 2.0), Vector3(0, 0.17, 0), _m(ArtStyle.sw("sand")))
	var cols := [ArtStyle.sw("pink"), ArtStyle.sw("gold"), ArtStyle.sw("purple")]
	for i in 12:
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.5
		sm.height = 0.8
		s.mesh = sm
		s.material_override = _m(cols[i % 3])
		s.position = Vector3((i % 6 - 2.5) * w / 7, 0.4, (1 if i < 6 else -1) * d * 0.3)
		n.add_child(s)
	_label(n, "🌷 " + str(b.get("name", "")), Vector3(0, 2.2, 0), 44)
	return n
