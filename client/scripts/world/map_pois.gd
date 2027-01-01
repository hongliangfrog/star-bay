extends RefCounted
## v29.1 客户端兴趣点（不在服务器 State.buildings 里的地点）：静态地标 + 海滨场景各功能点。
## 供小地图、手机地图导航、出行面板（J）统一查询。所有坐标为世界坐标。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Interior := preload("res://scripts/interior/interior_manager.gd")

const LANDMARK_COLORS := {"castle": "#8a7a68", "museum": "#e8e2d4", "expo": "#3fc7d6", "university": "#a85a44", "gallery": "#f2f2ee"}

## 海滨各功能点（与 beach.gd 布局一致；beach.gd 运行时位置会有潮汐偏移，但入口坐标固定）
## v82：海滨整体东移 128 米，各 x 均 +128
const BEACH_POIS := [
	{"id": "beach_gate", "name": "星湾海岸（沙滩入口）", "icon": "🌊", "x": 358.0, "z": 0.0, "cat": "海滨"},
	{"id": "beach_dock", "name": "游艇码头（星湾号 / 钓鱼）", "icon": "🛥", "x": 408.0, "z": -60.0, "cat": "海滨"},
	{"id": "beach_volley", "name": "沙滩排球场", "icon": "🏐", "x": 382.0, "z": 30.0, "cat": "海滨"},
	{"id": "beach_icecream", "name": "冰淇淋车", "icon": "🍦", "x": 369.0, "z": -20.0, "cat": "海滨"},
	{"id": "beach_stalls", "name": "海滨小吃街", "icon": "🍢", "x": 355.0, "z": 26.0, "cat": "海滨"},
	{"id": "beach_surf", "name": "冲浪板架", "icon": "🏄", "x": 371.0, "z": 50.0, "cat": "海滨"},
	{"id": "beach_bonfire", "name": "篝火营地（19~23 点）", "icon": "🔥", "x": 380.0, "z": 100.0, "cat": "海滨"},
	{"id": "beach_reef", "name": "珊瑚礁浮潜区（需开游艇）", "icon": "🤿", "x": 448.0, "z": -120.0, "cat": "海滨"},
]

## v81 城市扩建区（与各系统脚本 CENTER 一致；目前已接入 CBD）
const CITY_POIS := [
	{"id": "cbd", "name": "星湾 CBD（观景台 / 咖啡 / 股市屏）", "icon": "🏙", "x": 90.0, "z": -186.0, "cat": "城市扩建"},
	# v82：I9 城市元素新区块 POI（§9.3，坐标与 city_elements_data.gd ZONES 一致；机场按世界边界收拢后中心）
	{"id": "food_street", "name": "星湾小吃街（夜市摊 / 长桌座椅）", "icon": "🍜", "x": -121.5, "z": 178.5, "cat": "城市扩建"},
	{"id": "airport", "name": "星湾通用机场（跑道 / 塔台 / 直升机坪）", "icon": "✈️", "x": -327.0, "z": -260.0, "cat": "城市扩建"},
	{"id": "viaduct", "name": "北环高架（引道上桥 / 观景）", "icon": "🌉", "x": -200.0, "z": -330.0, "cat": "城市扩建"},
]


static func landmarks() -> Array:
	var out: Array = []
	for bid in Interior.STATIC_BUILDINGS:
		var b: Dictionary = Interior.STATIC_BUILDINGS[bid]
		var door := Interior.static_door_world(bid)
		out.append({"id": bid, "name": str(b["name"]), "icon": str(Interior.STATIC_ICONS.get(str(b["kind"]), "📍")),
			"x": float(b["x"]), "z": float(b["z"]), "w": float(b["w"]), "d": float(b["d"]),
			"door": door, "cat": "城市地标", "color": Color.html(str(LANDMARK_COLORS.get(str(b["kind"]), "#c0c0c0")))})
	return out


## 小地图底色区块（海堤 / 沙滩 / 海面）
static func areas() -> Array:
	return [
		# v82：海滨东移 128 米；新增海堤色带（石灰色）
		{"x0": 348.0, "x1": 360.0, "z0": -200.0, "z1": 200.0, "color": Color(0.44, 0.47, 0.5, 0.85)},
		{"x0": 366.0, "x1": 400.0, "z0": -200.0, "z1": 200.0, "color": Color(0.93, 0.84, 0.64, 0.85)},
		{"x0": 400.0, "x1": 458.0, "z0": -200.0, "z1": 200.0, "color": Color(0.2, 0.5, 0.72, 0.85)},
	]


## 统一的目的地列表：[{id, name, icon, cat, pos: Vector3}]
static func destinations() -> Array:
	var out: Array = []
	for l in landmarks():
		var d: Vector3 = l["door"]
		out.append({"id": l["id"], "name": l["name"], "icon": l["icon"], "cat": l["cat"], "pos": Vector3(d.x - 2.0, 0, d.z)})
	for p in BEACH_POIS + CITY_POIS:
		out.append({"id": p["id"], "name": p["name"], "icon": p["icon"], "cat": p["cat"], "pos": Vector3(float(p["x"]), 0, float(p["z"]))})
	return out


static func find(id: String) -> Dictionary:
	for d in destinations():
		if str(d["id"]) == id:
			return d
	return {}
