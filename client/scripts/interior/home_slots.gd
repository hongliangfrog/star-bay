extends RefCounted
## v82 家具摆放槽位坐标（R1 人生经营 · 设计 §5.4）
##
## 坐标参照 client/scripts/interior/interior_layouts.gd：原点 = 房间中心，单位米，
## +Z 朝门口、-Z 朝后墙；pos = Vector3(x, 0, z)，y 为地面高度；rot 为朝向（度，0 = 正面朝门 +Z）。
## 槽位顺序即服务器 home_place 的 slot 索引（apartment 0~4，house/villa 0~7），
## 与 server/town/systems/homestead.py 的 SLOT_LIMIT 对应。
##
## ⚠ 待确认：以下坐标是对照 interior_layouts.gd 现有家具位置估算的"空位"（多取墙边 / 角落 / 房间之间空地），
##   未实机运行核验，可能需要微调 ±0.5~1.0 米以完全避开已有家具与通行路径。

const SLOTS := {
	"apartment": [
		{"slot": "deco",  "pos": Vector3(-6.2, 0.0, 2.6),  "rot": 0},    # 左墙前段
		{"slot": "floor", "pos": Vector3(0.2, 0.0, 4.9),   "rot": 0},    # 前中开门侧空地
		{"slot": "tv",    "pos": Vector3(6.2, 0.0, -4.8),  "rot": 180},  # 右后角（床 4.2,-3.2 之外）
		{"slot": "sofa",  "pos": Vector3(5.8, 0.0, 5.2),   "rot": 180},  # 右前角
		{"slot": "desk",  "pos": Vector3(-6.4, 0.0, -1.2), "rot": 90},   # 左墙中段（厨房在后墙 -4.7）
	],
	"house": [
		{"slot": "deco",  "pos": Vector3(-7.4, 0.0, 3.2),  "rot": 0},    # 左墙前
		{"slot": "floor", "pos": Vector3(2.6, 0.0, 5.2),   "rot": 0},    # 前中（钢琴 0.6,4.6 之右）
		{"slot": "tv",    "pos": Vector3(7.4, 0.0, -5.2),  "rot": 180},  # 右后角
		{"slot": "sofa",  "pos": Vector3(-7.4, 0.0, -2.6), "rot": 90},   # 左墙中
		{"slot": "desk",  "pos": Vector3(5.2, 0.0, 5.4),   "rot": 180},  # 右前（书架 7.4,4.4 之左）
		{"slot": "deco",  "pos": Vector3(-1.6, 0.0, -4.2), "rot": 0},    # 中部空地
		{"slot": "table", "pos": Vector3(5.2, 0.0, -1.2),  "rot": 180},  # 右墙中
		{"slot": "deco",  "pos": Vector3(2.8, 0.0, -4.6),  "rot": 0},    # 后中偏右
	],
	"villa": [
		{"slot": "deco",  "pos": Vector3(-12.6, 0.0, 6.4), "rot": 0},    # 客厅左墙
		{"slot": "sofa",  "pos": Vector3(-4.2, 0.0, 7.4),  "rot": 180},  # 客厅前右空地
		{"slot": "tv",    "pos": Vector3(12.8, 0.0, 6.2),  "rot": 180},  # 健身区右墙
		{"slot": "floor", "pos": Vector3(4.6, 0.0, 1.6),   "rot": 0},    # 餐桌与隔断之间空地
		{"slot": "desk",  "pos": Vector3(11.6, 0.0, 7.0),  "rot": 0},    # 前右角
		{"slot": "deco",  "pos": Vector3(-2.4, 0.0, -8.4), "rot": 0},    # 后墙空地
		{"slot": "table", "pos": Vector3(3.0, 0.0, -7.2),  "rot": 0},    # 厨房与书房之间
		{"slot": "deco",  "pos": Vector3(-0.2, 0.0, 8.4),  "rot": 0},    # 前中偏左空地
	],
}

const DEFAULT_LIMIT := {"apartment": 5, "house": 8, "villa": 8}


## 返回某住宅类型的槽位坐标数组（未知类型返回空数组）。
static func list_for(kind: String) -> Array:
	var arr: Array = SLOTS.get(kind, [])
	return arr


## 按索引取一个槽位 {slot, pos, rot}；越界 / 未知类型返回空字典。
static func at(kind: String, idx: int) -> Dictionary:
	var arr: Array = SLOTS.get(kind, [])
	if idx < 0 or idx >= arr.size():
		return {}
	return arr[idx]


## 某住宅类型的槽位上限（与服务器 SLOT_LIMIT 对齐）。
static func limit(kind: String) -> int:
	return int(DEFAULT_LIMIT.get(kind, 5))
