extends RefCounted
## 室内布局配方：每种设施类型一份。坐标以房间中心为原点，-Z 为房间深处（后墙），+Z 为门口。
## items: [家具类型, x, z, 朝向(度，0 = 正面朝向门口 +Z), 参数{}]
## interact: 家具类型 → 服务器交互 id（与 content/facilities 中的 interactions.id 对应；"*" 表示弹出完整菜单）
## npcs: [角色, x, z, 朝向(度), 动画, 时段(可选 [开始小时, 结束小时])]，角色 staff / guest / kid / student / worker / patient

const L := {
	# ---------------------------------------------------------------- 居住 ----
	"apartment": {
		"size": [14, 11], "floor": "wood", "wall": "#efe6d8", "accent": "#7fa7c9", "light": "warm",
		"items": [
			["rug", -2.5, 1.0, 0, {"w": 3.4, "d": 2.4}], ["sofa", -2.5, 2.4, 180, {"w": 2.4}], ["coffee_table", -2.5, 1.0, 0],
			["tv", -2.5, -0.9, 0], ["lamp", -4.6, 2.6, 0], ["plant", -6.2, 4.4, 0], ["painting", -2.5, -5.35, 0],
			["bed", 4.2, -3.2, 0], ["wardrobe", 6.3, 0.2, -90], ["lamp", 2.8, -4.6, 0], ["rug", 4.2, -1.4, 0, {"w": 2.2, "d": 1.2}],
			["stove", -4.3, -4.7, 0], ["fridge", -6.3, -4.7, 0], ["sink", -2.8, -4.7, 0],
			["table", 0.5, -2.6, 0, {"w": 1.4, "d": 0.9, "dishes": true}], ["chair", 0.0, -1.9, 180], ["chair", 1.0, -1.9, 180], ["chair", 0.5, -3.3, 0],
			["desk", 4.4, 3.8, 180, {"w": 1.3}], ["chair", 4.4, 3.1, 0], ["bookshelf", 6.4, 3.5, -90, {"w": 1.4}], ["plant", 1.8, 4.6, 0, {"s": 0.8}],
		],
		"interact": {"bed": "sleep", "stove": "cook", "sink": "shower", "sofa": "relax", "tv": "relax", "desk": "*", "table": "cook"},
	},
	"house": {
		"size": [16, 12], "floor": "wood", "wall": "#f4ead8", "accent": "#c98a5a", "light": "warm",
		"items": [
			["rug", -3.0, 1.2, 0, {"w": 4.0, "d": 2.8}], ["sofa", -3.0, 3.0, 180, {"w": 2.8}], ["sofa", -5.6, 1.0, 90, {"w": 1.6}],
			["coffee_table", -3.0, 1.2, 0], ["tv", -3.0, -1.0, 0], ["piano", 0.6, 4.6, 180], ["plant", -7.2, 5.2, 0],
			["painting", -3.0, -5.85, 0], ["painting", 3.5, -5.85, 0],
			["bed", 5.0, -3.6, 0], ["crib", 7.2, -1.4, 0], ["wardrobe", 7.3, 1.8, -90], ["lamp", 3.4, -5.2, 0],
			["stove", -5.0, -5.2, 0], ["fridge", -7.2, -5.2, 0], ["sink", -3.3, -5.2, 0],
			["table", 0.5, -2.8, 0, {"w": 1.8, "d": 1.0, "dishes": true}], ["chair", -0.1, -2.0, 180], ["chair", 1.1, -2.0, 180], ["chair", -0.1, -3.6, 0], ["chair", 1.1, -3.6, 0],
			["blocks", 4.0, 3.2, 0], ["bookshelf", 7.4, 4.4, -90, {"w": 1.4}],
		],
		"interact": {"bed": "sleep", "stove": "cook", "sink": "shower", "sofa": "relax", "tv": "relax", "table": "cook", "blocks": "family", "crib": "family"},
	},
	# v7：别墅「云栖一号」—— 26×18 米，客厅 / 厨房吧台 / 餐厅 / 书房 / 主卧 / 健身区 / 浴室，约 70 件家具
	"villa": {
		"size": [26, 18], "floor": "wood", "wall": "#f6f1e8", "accent": "#b8925a", "light": "warm",
		"items": [
			# 客厅（前部左侧）：L 形沙发 + 地毯 + 电视墙 + 钢琴 + 书墙
			["rug", -7.0, 4.0, 0, {"w": 6.0, "d": 4.0}], ["sofa", -7.0, 6.6, 180, {"w": 4.0}], ["sofa", -10.6, 4.2, 90, {"w": 3.0}],
			["coffee_table", -7.0, 4.0, 0, {"w": 1.6}], ["tv", -7.0, 1.2, 0, {"w": 2.4}], ["lamp", -11.8, 7.6, 0], ["lamp", -3.6, 7.6, 0],
			["plant", -12.4, 8.2, 0], ["plant", -1.4, 8.2, 0, {"s": 1.2}], ["piano", -2.4, 3.0, -90],
			["bookshelf", -12.7, 1.0, 90, {"w": 2.4}], ["bookshelf", -12.7, -1.8, 90, {"w": 2.4}], ["painting", -7.0, -0.2, 0],
			# 厨房 + 中岛吧台（后部左侧）
			["stove", -11.0, -8.2, 0], ["stove", -9.4, -8.2, 0], ["sink", -7.6, -8.2, 0], ["fridge", -12.6, -8.2, 0], ["fridge", -5.8, -8.2, 0],
			["shelf", -9.0, -8.8, 0, {"w": 5.0, "h": 1.2, "color": "#6b4a36"}],
			["counter", -8.6, -5.6, 0, {"w": 4.2, "color": "#e8e2d6"}], ["stool", -10.0, -4.6, 0], ["stool", -8.6, -4.6, 0], ["stool", -7.2, -4.6, 0],
			["pendant", -8.6, -5.6, 0, {"n": 3}],
			# 餐厅（中部）：八人长桌
			["table", -1.0, -4.6, 0, {"w": 3.6, "d": 1.2, "dishes": true, "color": "#5a3e2a"}],
			["chair", -2.4, -3.6, 180], ["chair", -1.4, -3.6, 180], ["chair", -0.6, -3.6, 180], ["chair", 0.4, -3.6, 180],
			["chair", -2.4, -5.6, 0], ["chair", -1.4, -5.6, 0], ["chair", -0.6, -5.6, 0], ["chair", 0.4, -5.6, 0],
			["pendant", -1.0, -4.6, 0, {"n": 3}], ["plant", 2.4, -8.2, 0], ["painting", -1.0, -8.85, 0],
			# 隔断
			["partition", 3.6, -4.0, 90, {"w": 6.0, "color": "#8a6a4a"}],
			# 书房（后部右侧）
			["desk", 7.0, -7.6, 0, {"w": 2.0}], ["chair", 7.0, -6.8, 180], ["desk_lamp", 7.8, -7.8, 0], ["bookshelf", 5.0, -8.6, 0, {"w": 2.4}],
			["bookshelf", 9.2, -8.6, 0, {"w": 2.4}], ["sofa", 7.0, -4.4, 180, {"w": 2.0}], ["rug", 7.0, -5.8, 0, {"w": 3.0, "d": 2.0}], ["plant", 4.6, -5.2, 0, {"s": 0.8}],
			# 主卧（后部最右）
			["partition", 10.8, -5.6, 90, {"w": 6.4, "color": "#8a6a4a"}],
			["bed", 12.0, -3.6, 90], ["wardrobe", 12.6, -8.2, 0], ["mirror", 12.7, 0.0, -90], ["lamp", 12.6, -1.4, 0], ["rug", 11.4, -3.6, 0, {"w": 2.4, "d": 3.0}],
			# 健身区（前部右侧）
			["treadmill", 8.0, 4.8, 0], ["dumbbells", 10.4, 4.8, 0], ["pingpong", 8.8, 1.4, 0], ["water_cooler", 12.4, 7.8, 0], ["mirror", 12.7, 4.0, -90],
			# 浴室（前部中间）
			["partition", 3.6, 5.0, 90, {"w": 7.0, "color": "#d7e4ea"}],
			["bathtub", 1.2, 7.6, 0], ["sink", 1.2, 4.2, 180], ["toilet", 3.0, 7.8, 0], ["mirror", 1.2, 3.7, 0],
			# 装饰
			["painting", 6.0, -0.2, 0], ["plant", 5.0, 8.2, 0], ["banner", -7.0, -8.85, 0, {"w": 3.0}],
		],
		"interact": {"bed": "sleep", "stove": "cook", "counter": "cook", "table": "cook", "bathtub": "shower", "sofa": "relax",
			"tv": "relax", "treadmill": "*", "desk": "*"},
		"npcs": [],
	},
	# ---------------------------------------------------------------- 餐饮 ----
	"cafe": {
		"size": [14, 10], "floor": "wood", "wall": "#f1e4d0", "accent": "#e88c66", "light": "warm",
		"items": [
			["counter", 0, -3.4, 0, {"w": 5.0}], ["espresso", -1.4, -3.6, 0], ["menu_board", 0, -4.85, 0, {"w": 3.0}],
			["shelf", 4.8, -4.6, 0, {"w": 2.4, "h": 1.6, "color": "#6b4a36"}],
			["table_round", -4.2, 0.2, 0], ["chair", -5.1, 0.2, 90], ["chair", -3.3, 0.2, -90],
			["table_round", -4.2, 2.8, 0], ["chair", -5.1, 2.8, 90], ["chair", -3.3, 2.8, -90],
			["table_round", 0.4, 1.4, 0], ["chair", -0.5, 1.4, 90], ["chair", 1.3, 1.4, -90],
			["sofa", 4.8, 3.6, 180, {"w": 2.4}], ["coffee_table", 4.8, 2.4, 0], ["sofa", 6.1, 0.8, -90, {"w": 1.8}],
			["pendant", 0, 1.0, 0, {"n": 4}], ["plant", -6.3, -4.2, 0], ["plant", 6.3, 4.3, 0, {"s": 0.8}], ["painting", -4.5, -4.85, 0],
		],
		"interact": {"counter": "coffee", "table_round": "coffee", "sofa": "coffee", "coffee_table": "eat", "menu_board": "*"},
		"npcs": [["staff", 0.0, -2.6, 180, "work"], ["staff", -1.4, -2.7, 180, "cook", [7, 15]], ["guest", -5.1, 0.2, 90, "drink"],
			["guest", 4.8, 3.6, 180, "read"], ["guest", 1.3, 1.4, -90, "talk"], ["guest", -3.3, 2.8, -90, "eat", [11, 20]]],
	},
	"milk_tea": {
		"size": [10, 8], "floor": "tile", "wall": "#fbe7ee", "accent": "#f2a3bd", "light": "cool",
		"items": [
			["counter", 0, -2.6, 0, {"w": 4.0, "color": "#f2b8c6"}], ["menu_board", 0, -3.85, 0, {"w": 3.4}], ["fridge", 3.9, -3.2, 0],
			["stool", -3.2, 1.4, 0], ["stool", -2.2, 1.4, 0], ["table", -2.7, 2.2, 0, {"w": 2.4, "d": 0.5, "color": "#ffffff"}],
			["table_round", 2.4, 1.6, 0, {"color": "#ffe0ea"}], ["chair", 1.6, 1.6, 90], ["chair", 3.2, 1.6, -90],
			["plant", -4.3, -3.2, 0, {"s": 0.8}], ["pendant", 0, 0.5, 0, {"n": 2}],
		],
		"interact": {"counter": "coffee", "table_round": "coffee", "table": "coffee"},
		"npcs": [["staff", 0, -1.9, 180, "work"], ["guest", 1.6, 1.6, 90, "drink"], ["guest", -3.2, 1.4, 0, "talk"]],
	},
	"restaurant": {
		"size": [16, 12], "floor": "tile", "wall": "#f0dccb", "accent": "#c75c4d", "light": "warm",
		"items": [
			["partition", 0, -2.6, 0, {"w": 8.0, "color": "#8a4a3a"}],
			["stove", -4.5, -5.2, 0], ["stove", -2.3, -5.2, 0], ["sink", 0, -5.2, 0], ["fridge", 2.0, -5.2, 0], ["shelf", 5.0, -5.4, 0, {"w": 2.6, "h": 1.8}],
			["counter", 5.6, -1.6, -90, {"w": 2.4}],
			["table", -5.0, 0.6, 0, {"w": 1.6, "d": 0.9, "dishes": true, "color": "#6b4a36"}], ["chair", -5.4, 1.4, 180], ["chair", -4.6, 1.4, 180], ["chair", -5.4, -0.2, 0], ["chair", -4.6, -0.2, 0],
			["table", -1.4, 0.6, 0, {"w": 1.6, "d": 0.9, "dishes": true, "color": "#6b4a36"}], ["chair", -1.8, 1.4, 180], ["chair", -1.0, 1.4, 180], ["chair", -1.8, -0.2, 0], ["chair", -1.0, -0.2, 0],
			["table", 2.2, 0.6, 0, {"w": 1.6, "d": 0.9, "dishes": true, "color": "#6b4a36"}], ["chair", 1.8, 1.4, 180], ["chair", 2.6, 1.4, 180],
			["table_round", -4.0, 4.0, 0, {"r": 0.8}], ["chair", -5.1, 4.0, 90], ["chair", -2.9, 4.0, -90], ["chair", -4.0, 5.0, 180],
			["table_round", 1.2, 4.0, 0, {"r": 0.8}], ["chair", 0.1, 4.0, 90], ["chair", 2.3, 4.0, -90],
			["pendant", -1.4, 2.0, 0, {"n": 5}], ["plant", 7.2, 5.2, 0], ["painting", -7.85, 2.0, 90], ["banner", 0, -2.7, 0, {"w": 4.0}],
		],
		"interact": {"table": "eat", "table_round": "eat", "counter": "*"},
		"npcs": [["staff", -4.5, -4.5, 180, "cook"], ["staff", -2.3, -4.5, 180, "cook"], ["staff", 4.8, -1.6, 90, "work"],
			["guest", -5.4, 1.4, 180, "eat"], ["guest", -1.0, -0.2, 0, "eat"], ["guest", 2.3, 4.0, -90, "talk"], ["guest", -4.0, 5.0, 180, "eat"]],
	},
	"bar": {
		"size": [14, 10], "floor": "wood", "wall": "#2c2838", "accent": "#b07cf0", "light": "dim",
		"items": [
			["bar", 0, -2.8, 0, {"w": 6.0}], ["shelf", 0, -4.7, 0, {"w": 6.0, "h": 2.2, "color": "#1b1822"}],
			["stool", -2.4, -1.9, 0], ["stool", -1.2, -1.9, 0], ["stool", 0, -1.9, 0], ["stool", 1.2, -1.9, 0], ["stool", 2.4, -1.9, 0],
			["sofa", -5.2, 2.6, 90, {"w": 2.6, "color": "#5a2d4a"}], ["coffee_table", -4.0, 2.6, 90],
			["sofa", 5.2, 2.6, -90, {"w": 2.6, "color": "#5a2d4a"}], ["coffee_table", 4.0, 2.6, -90],
			["table_round", 0, 2.2, 0, {"color": "#1b1822"}], ["stool", -0.8, 2.2, 0], ["stool", 0.8, 2.2, 0],
			["pendant", 0, -1.0, 0, {"n": 3}], ["painting", -6.85, 0, 90], ["banner", 0, -4.85, 0, {"w": 5.0}],
		],
		"interact": {"bar": "drink", "stool": "drink", "sofa": "drink", "table_round": "drink"},
		"npcs": [["staff", 0, -3.6, 0, "work"], ["guest", -1.2, -1.9, 0, "drink"], ["guest", 1.2, -1.9, 0, "drink"],
			["guest", -5.2, 2.6, 90, "talk"], ["guest", 5.2, 2.6, -90, "drink"]],
	},
	# ---------------------------------------------------------------- 零售 ----
	"supermarket": {
		"size": [20, 14], "floor": "tile", "wall": "#eef3ee", "accent": "#66b38c", "light": "cool",
		"items": [
			["freezer", -8.0, -6.3, 0, {"w": 4.0}], ["freezer", -3.5, -6.3, 0, {"w": 4.0}], ["shelf", 2.0, -6.4, 0, {"w": 4.0, "h": 2.0}], ["shelf", 7.0, -6.4, 0, {"w": 4.0, "h": 2.0}],
			["shelf", -6.0, -2.6, 0, {"w": 5.0}], ["shelf", -6.0, -2.0, 180, {"w": 5.0}],
			["shelf", 0.0, -2.6, 0, {"w": 5.0}], ["shelf", 0.0, -2.0, 180, {"w": 5.0}],
			["shelf", 6.0, -2.6, 0, {"w": 5.0}], ["shelf", 6.0, -2.0, 180, {"w": 5.0}],
			["produce", -6.0, 1.8, 0], ["produce", -2.6, 1.8, 0],
			["cashier", 3.0, 3.6, 0], ["cashier", 6.4, 3.6, 0], ["cart", -8.4, 5.5, 0], ["cart", -7.8, 5.6, 0], ["banner", 0, -6.9, 0, {"w": 8.0}],
		],
		"interact": {"shelf": "buy", "freezer": "buy", "produce": "groceries", "cashier": "buy"},
		"npcs": [["staff", 3.0, 2.9, 180, "work"], ["staff", 6.4, 2.9, 180, "work"], ["worker", 0, -1.4, 180, "work"],
			["guest", -6.0, -1.3, 180, "idle"], ["guest", -4.2, 2.6, 0, "idle"], ["guest", 6.0, -1.3, 180, "idle"]],
	},
	"convenience": {
		"size": [11, 9], "floor": "tile", "wall": "#eef2f8", "accent": "#4d99d9", "light": "cool",
		"items": [
			["freezer", -3.2, -3.9, 0, {"w": 3.6}], ["shelf", 2.6, -4.0, 0, {"w": 3.4}],
			["shelf", -1.5, -0.6, 0, {"w": 3.6}], ["shelf", -1.5, 0.0, 180, {"w": 3.6}],
			["cashier", 3.4, 2.2, -90], ["shelf", -4.6, 2.4, 90, {"w": 2.0, "h": 1.4}], ["banner", 0, -4.35, 0, {"w": 4.0}],
		],
		"interact": {"shelf": "buy", "freezer": "snack", "cashier": "buy"},
		"npcs": [["staff", 4.2, 2.2, -90, "work"], ["guest", -1.5, 0.7, 180, "idle"]],
	},
	"market": {
		"size": [18, 14], "floor": "concrete", "wall": "#e8dcc4", "accent": "#d9a55a", "light": "warm",
		"items": [
			["produce", -5.5, -4.0, 0], ["produce", -2.0, -4.0, 0], ["produce", 1.5, -4.0, 0], ["produce", 5.0, -4.0, 0],
			["produce", -5.5, 0.6, 180], ["produce", -2.0, 0.6, 180], ["produce", 1.5, 0.6, 180], ["produce", 5.0, 0.6, 180],
			["freezer", 7.4, 3.6, -90, {"w": 3.0}], ["cart", -7.0, 5.6, 0], ["banner", 0, -6.9, 0, {"w": 10.0}],
		],
		"interact": {"produce": "groceries", "freezer": "buy"},
		"npcs": [["staff", -5.5, -4.9, 0, "work"], ["staff", 1.5, -4.9, 0, "work"], ["staff", -2.0, 1.5, 180, "work"],
			["guest", -2.0, -2.8, 180, "idle"], ["guest", 5.0, -2.8, 180, "talk"], ["guest", 1.5, 2.0, 0, "idle"]],
	},
	"boutique": {
		"size": [12, 10], "floor": "wood", "wall": "#f7ecf1", "accent": "#e080a8", "light": "warm",
		"items": [
			["rack", -3.6, -3.8, 0], ["rack", 0, -3.8, 0], ["rack", 3.6, -3.8, 0], ["rack", -3.6, 0.2, 90], ["rack", 3.6, 0.2, -90],
			["mirror", -5.8, 2.6, 90], ["mirror", -5.8, 0.6, 90], ["sofa", 0, 2.8, 180, {"w": 2.0, "color": "#e3a0bd"}],
			["cashier", 4.2, 3.0, -90], ["plant", 5.6, -4.4, 0], ["pendant", 0, -0.5, 0, {"n": 3}],
		],
		"interact": {"rack": "buy", "mirror": "shop", "cashier": "buy", "sofa": "shop"},
		"npcs": [["staff", 5.0, 3.0, -90, "work"], ["guest", 0, -3.0, 180, "idle"], ["guest", -5.2, 1.6, 90, "idle"]],
	},
	"pharmacy": {
		"size": [10, 8], "floor": "tile", "wall": "#f1f8f5", "accent": "#3fae8e", "light": "cool",
		"items": [
			["medicine_cabinet", -2.0, -3.6, 0], ["medicine_cabinet", 2.2, -3.6, 0], ["counter", 0, -1.4, 0, {"w": 4.0, "color": "#e6f2ee"}],
			["shelf", -4.4, 1.2, 90, {"w": 2.4, "h": 1.4}], ["bench", 2.8, 2.6, 180], ["plant", 4.3, 3.2, 0, {"s": 0.8}],
		],
		"interact": {"counter": "buy", "medicine_cabinet": "buy", "shelf": "buy"},
		"npcs": [["staff", 0, -2.2, 180, "work"], ["guest", 2.8, 2.6, 180, "idle"]],
	},
	"car_dealer": {
		"size": [22, 16], "floor": "tile", "wall": "#e9edf2", "accent": "#9aa7b8", "light": "cool",
		"items": [
			["car_display", -6.0, -2.0, 30, {"color": "#d94a4a"}], ["car_display", 0.0, -3.0, 0, {"color": "#3a6ed9"}],
			["car_display", 6.0, -2.0, -30, {"color": "#f2f2f2"}], ["car_display", 4.0, 4.0, -60, {"color": "#8ed1c6"}],
			["reception", -6.0, 5.0, 0], ["sofa", -8.6, 2.6, 90, {"w": 2.2}], ["coffee_table", -7.4, 2.6, 0], ["plant", 10.0, -7.0, 0], ["banner", 0, -7.9, 0, {"w": 10.0}],
		],
		"interact": {"car_display": "buy_car", "reception": "buy_car"},
		"npcs": [["staff", -6.0, 4.2, 180, "work"], ["staff", 1.8, -1.0, -90, "talk"], ["guest", 0.0, 0.2, 180, "idle"]],
	},
	# ---------------------------------------------------------------- 服务 ----
	"barber": {
		"size": [10, 8], "floor": "tile", "wall": "#eef1f7", "accent": "#5a7fd9", "light": "cool",
		"items": [
			["mirror", -2.4, -3.8, 0], ["mirror", 0.0, -3.8, 0], ["mirror", 2.4, -3.8, 0],
			["barber_chair", -2.4, -2.6, 0], ["barber_chair", 0.0, -2.6, 0], ["barber_chair", 2.4, -2.6, 0],
			["bench", -2.6, 2.6, 180], ["shelf", 4.4, 0.6, -90, {"w": 2.0, "h": 1.4}], ["plant", -4.3, 3.2, 0, {"s": 0.7}],
		],
		"interact": {"barber_chair": "haircut", "mirror": "haircut", "bench": "haircut"},
		"npcs": [["staff", -2.4, -1.8, 0, "work"], ["guest", -2.4, -2.6, 180, "sit"], ["guest", -2.6, 2.6, 180, "read"]],
	},
	"express": {
		"size": [10, 8], "floor": "concrete", "wall": "#f5efe4", "accent": "#f2a33a", "light": "cool",
		"items": [
			["locker", -1.8, -3.6, 0, {"w": 5.0}], ["counter", 2.8, -0.8, -90, {"w": 3.0, "color": "#f2c27a"}],
			["shelf", -3.8, 1.6, 90, {"w": 3.0, "h": 1.6, "color": "#c9a878"}], ["cart", 1.2, 2.4, 0],
		],
		"interact": {"locker": "parcel", "counter": "parcel"},
		"npcs": [["staff", 3.6, -0.8, -90, "work"], ["worker", -3.0, 1.6, 90, "work"], ["guest", -1.8, -2.6, 180, "idle"]],
	},
	"gas_station": {
		"size": [10, 8], "floor": "tile", "wall": "#f2f2f2", "accent": "#e04d4d", "light": "cool",
		"items": [["cashier", 0, -2.2, 0], ["shelf", -3.2, 1.0, 90, {"w": 3.0}], ["freezer", 3.8, 0.8, -90, {"w": 2.4}],
			["shelf", -3.2, -2.6, 90, {"w": 1.6, "h": 1.4, "color": "#3a3a40"}], ["espresso", 3.6, -3.2, 0], ["counter", 3.4, -3.2, 0, {"w": 1.4, "color": "#e04d4d"}],
			["table", 1.8, 2.8, 0, {"w": 1.6, "d": 0.5, "color": "#ffffff"}], ["stool", 1.4, 3.3, 180], ["stool", 2.2, 3.3, 180], ["banner", 0, -3.85, 0, {"w": 4.0}]],
		"interact": {"cashier": "refuel", "shelf": "refuel", "freezer": "refuel", "counter": "refuel"},
		"npcs": [["staff", 0, -2.9, 0, "work"], ["guest", -2.4, 1.0, -90, "idle"]],
	},
	"bank": {
		"size": [16, 12], "floor": "tile", "wall": "#eee9dd", "accent": "#b39a62", "light": "cool",
		"items": [
			["counter", -3.0, -3.6, 0, {"w": 5.0, "color": "#d9cfb5"}], ["counter", 3.0, -3.6, 0, {"w": 5.0, "color": "#d9cfb5"}],
			["partition", -3.0, -4.3, 0, {"w": 5.0, "color": "#c9bfa5"}], ["ticket_screen", 0, -5.8, 0],
			["bench", -4.0, 1.6, 180], ["bench", -1.2, 1.6, 180], ["bench", 1.6, 1.6, 180],
			["atm", -7.3, 3.6, 90], ["atm", -7.3, 2.2, 90], ["plant", 7.2, 5.2, 0], ["plant", -7.2, -5.2, 0], ["painting", 7.85, 0, -90],
		],
		"interact": {"counter": "*", "atm": "withdraw", "bench": "*"},
		"npcs": [["staff", -4.2, -4.4, 0, "work"], ["staff", 2.0, -4.4, 0, "work"], ["guest", -3.0, -2.6, 180, "talk"], ["guest", -1.2, 1.6, 180, "idle"]],
	},
	# ---------------------------------------------------------------- 办公 / 媒体 ----
	"office": {
		"size": [20, 14], "floor": "carpet", "wall": "#e8ecf1", "accent": "#5e7fa8", "light": "cool",
		"items": [
			["desk", -7.0, -3.6, 0], ["desk", -5.4, -3.6, 0], ["desk", -7.0, -1.6, 180], ["desk", -5.4, -1.6, 180],
			["desk", -2.0, -3.6, 0], ["desk", -0.4, -3.6, 0], ["desk", -2.0, -1.6, 180], ["desk", -0.4, -1.6, 180],
			["desk", -7.0, 1.6, 0], ["desk", -5.4, 1.6, 0], ["desk", -2.0, 1.6, 0], ["desk", -0.4, 1.6, 0],
			["chair", -7.0, -4.2, 0, {"color": "#2b2f36"}], ["chair", -5.4, -4.2, 0, {"color": "#2b2f36"}], ["chair", -2.0, -4.2, 0, {"color": "#2b2f36"}],
			["chair", -0.4, -4.2, 0, {"color": "#2b2f36"}], ["chair", -7.0, 1.0, 0, {"color": "#2b2f36"}], ["chair", -2.0, 1.0, 0, {"color": "#2b2f36"}],
			["partition", 3.0, 0, 90, {"w": 8.0, "color": "#aab6c4"}],
			["meeting_table", 6.4, -2.6, 90, {"w": 4.0}], ["chair", 5.4, -3.8, 90], ["chair", 5.4, -1.4, 90], ["chair", 7.4, -3.8, -90], ["chair", 7.4, -1.4, -90],
			["whiteboard", 6.4, -6.85, 0, {"w": 3.0}], ["printer", 4.2, 5.6, 180], ["water_cooler", 5.2, 5.8, 180],
			["sofa", 7.6, 3.6, -90, {"w": 2.2}], ["plant", -9.2, 6.2, 0], ["plant", 9.2, -6.2, 0], ["plant", 3.6, 6.2, 0, {"s": 0.8}],
		],
		"interact": {"desk": "work", "meeting_table": "work", "whiteboard": "work", "sofa": "*"},
		"npcs": [["worker", -7.0, -4.2, 0, "work"], ["worker", -5.4, -4.2, 0, "work"], ["worker", -2.0, -4.2, 0, "work"],
			["worker", -0.4, 1.0, 0, "work"], ["worker", -7.0, 1.0, 0, "work"], ["worker", 5.4, -3.8, 90, "talk"], ["worker", 7.4, -1.4, -90, "talk"],
			["worker", 5.2, 5.2, 180, "idle"]],
	},
	"incubator": {
		"size": [16, 12], "floor": "concrete", "wall": "#e4f1ef", "accent": "#5bb5ad", "light": "cool",
		"items": [
			["table", -4.0, -2.4, 0, {"w": 3.2, "d": 1.2, "color": "#f2f2f2"}], ["chair", -5.0, -1.6, 180], ["chair", -3.0, -1.6, 180], ["chair", -5.0, -3.2, 0], ["chair", -3.0, -3.2, 0],
			["table", 3.0, -2.4, 0, {"w": 3.2, "d": 1.2, "color": "#f2f2f2"}], ["chair", 2.0, -1.6, 180], ["chair", 4.0, -1.6, 180],
			["whiteboard", -4.0, -5.85, 0, {"w": 3.4}], ["screen", 3.0, -5.85, 0, {"w": 3.0}],
			["sofa", -5.6, 3.8, 180, {"w": 2.4, "color": "#f2a33a"}], ["coffee_table", -5.6, 2.6, 0], ["pingpong", 3.6, 3.0, 90],
			["water_cooler", 7.2, 5.4, 180], ["plant", -7.2, -5.2, 0], ["banner", 0, -5.9, 0, {"w": 4.0}],
		],
		"interact": {"table": "study", "whiteboard": "study", "sofa": "study", "pingpong": "study"},
		"npcs": [["worker", -5.0, -1.6, 180, "work"], ["worker", -3.0, -3.2, 0, "work"], ["worker", 2.0, -1.6, 180, "work"], ["worker", -4.0, -5.1, 0, "talk"]],
	},
	"news": {
		"size": [16, 12], "floor": "carpet", "wall": "#e6e8f3", "accent": "#6675b3", "light": "cool",
		"items": [
			["stage", 0, -4.2, 0, {"w": 6.0}], ["desk", 0, -4.0, 180, {"w": 2.4, "pc": false}], ["screen", 0, -5.85, 0, {"w": 5.0}],
			["desk", -5.6, 1.2, 0], ["desk", -3.8, 1.2, 0], ["desk", 3.8, 1.2, 0], ["desk", 5.6, 1.2, 0],
			["chair", -5.6, 0.6, 0], ["chair", -3.8, 0.6, 0], ["chair", 3.8, 0.6, 0], ["chair", 5.6, 0.6, 0],
			["printer", -7.2, 4.8, 90], ["bookshelf", 7.3, 4.0, -90, {"w": 2.0}], ["plant", -7.2, -5.2, 0],
		],
		"interact": {"desk": "*", "stage": "*"},
		"npcs": [["worker", 0, -3.4, 180, "talk"], ["worker", -5.6, 0.6, 0, "work"], ["worker", 3.8, 0.6, 0, "work"]],
	},
	# ---------------------------------------------------------------- 公共 ----
	"cityhall": {
		"size": [22, 16], "floor": "carpet", "wall": "#efe9df", "accent": "#b33a3a", "light": "warm",
		"items": [
			["stage", 0, -5.6, 0, {"w": 10.0}], ["podium", 0, -5.4, 0], ["flag", -3.0, -6.8, 0], ["flag", 3.0, -6.8, 0],
			["meeting_table", 0, -4.0, 0, {"w": 6.0}],
			["seats", 0, 0.2, 180, {"rows": 5, "cols": 12}],
			["painting", -10.85, -2.0, 90], ["painting", 10.85, -2.0, -90], ["plant", -10.0, 7.0, 0], ["plant", 10.0, 7.0, 0], ["banner", 0, -7.9, 0, {"w": 8.0}],
		],
		"interact": {"podium": "vote", "seats": "vote", "meeting_table": "vote"},
		"npcs": [["staff", 0, -5.0, 180, "talk"], ["staff", -2.0, -3.3, 180, "work"], ["guest", -2.0, 1.1, 180, "sit"], ["guest", 2.4, 2.0, 180, "sit"]],
	},
	"community": {
		"size": [18, 12], "floor": "wood", "wall": "#eef3df", "accent": "#8fae5a", "light": "warm",
		"items": [
			["chess", -5.4, -2.4, 0], ["stool", -6.2, -2.4, 0], ["stool", -4.6, -2.4, 0],
			["chess", -5.4, 1.2, 0], ["stool", -6.2, 1.2, 0], ["stool", -4.6, 1.2, 0],
			["pingpong", 1.4, -1.0, 90], ["bookshelf", 8.3, -2.0, -90, {"w": 3.0}], ["sofa", 6.4, 3.8, 180, {"w": 2.4}], ["coffee_table", 6.4, 2.6, 0],
			["table", 1.4, 4.0, 0, {"w": 3.0, "d": 1.0, "color": "#f2f2f2"}], ["chair", 0.4, 4.8, 180], ["chair", 2.4, 4.8, 180],
			["whiteboard", 0, -5.85, 0, {"w": 3.0}], ["piano", -7.6, 4.8, 90], ["banner", 5.0, -5.9, 0, {"w": 4.0}],
		],
		"interact": {"chess": "volunteer", "pingpong": "volunteer", "table": "volunteer", "sofa": "volunteer", "bookshelf": "volunteer"},
		"npcs": [["guest", -6.2, -2.4, 90, "sit"], ["guest", -4.6, -2.4, -90, "sit"], ["guest", -6.2, 1.2, 90, "sit"],
			["guest", 1.4, -2.3, 0, "workout"], ["guest", 1.4, 0.3, 180, "workout"], ["kid", 0.4, 4.8, 180, "read", [15, 20]]],
	},
	"police": {
		"size": [16, 12], "floor": "tile", "wall": "#e3e9f2", "accent": "#3a5a9c", "light": "cool",
		"items": [
			["reception", 0, -2.0, 0], ["screen", 0, -5.85, 0, {"w": 5.0}], ["desk", -5.0, -3.8, 0], ["desk", 5.0, -3.8, 0],
			["chair", -5.0, -4.4, 0], ["chair", 5.0, -4.4, 0], ["bench", -5.0, 3.0, 180], ["bench", -2.0, 3.0, 180],
			["locker", 6.6, 2.6, -90, {"w": 3.0}], ["flag", 7.2, -5.4, 0], ["plant", -7.2, 5.2, 0],
		],
		"interact": {"reception": "*", "bench": "*"},
		"npcs": [["staff", 0, -2.8, 0, "work"], ["staff", -5.0, -4.4, 0, "work"]],
	},
	"fire_station": {
		"size": [18, 14], "floor": "concrete", "wall": "#f2e4df", "accent": "#d94a3a", "light": "cool",
		"items": [["fire_truck", -3.0, -1.0, 0], ["locker", 6.0, -5.4, 0, {"w": 4.0}], ["bench", 6.0, -3.6, 180], ["table", 5.4, 3.0, 0, {"w": 2.4}], ["chair", 4.8, 3.8, 180], ["chair", 6.0, 3.8, 180]],
		"interact": {"table": "*"},
		"npcs": [["worker", 6.0, -3.6, 180, "sit"], ["worker", 0.4, -1.0, -90, "work"]],
	},
	# ---------------------------------------------------------------- 医疗 ----
	"clinic": {
		"size": [16, 12], "floor": "tile", "wall": "#f4f8fa", "accent": "#4ab0c9", "light": "cool",
		"items": [
			["reception", -3.6, -0.8, 0], ["bench", -5.8, 3.0, 180], ["bench", -3.0, 3.0, 180], ["plant", -7.2, 5.2, 0],
			["partition", 1.0, -1.0, 90, {"w": 9.0, "color": "#d7e6ec"}],
			["exam_bed", 4.6, -3.6, 90], ["desk", 5.8, 0.2, -90, {"w": 1.4}], ["chair", 5.2, 0.2, 90],
			["exam_bed", 4.6, 3.6, 90], ["medicine_cabinet", 7.3, 3.4, -90], ["ticket_screen", -3.6, -5.8, 0],
		],
		"interact": {"reception": "doctor", "exam_bed": "doctor", "desk": "doctor", "bench": "doctor"},
		"npcs": [["staff", -3.6, -1.6, 0, "work"], ["staff", 6.4, 0.2, -90, "work"], ["patient", 4.6, -3.6, 90, "sleep"], ["patient", -3.0, 3.0, 180, "sit"]],
	},
	"hospital": {
		"size": [22, 16], "floor": "tile", "wall": "#f3f7f9", "accent": "#3e9fd6", "light": "cool",
		"items": [
			["reception", 0, -3.0, 0], ["ticket_screen", 0, -7.8, 0], ["bench", -6.0, 2.0, 180], ["bench", -3.0, 2.0, 180], ["bench", 3.0, 2.0, 180], ["bench", 6.0, 2.0, 180],
			["partition", -6.0, -3.0, 90, {"w": 9.0, "color": "#d7e6ec"}], ["partition", 6.0, -3.0, 90, {"w": 9.0, "color": "#d7e6ec"}],
			["exam_bed", -9.0, -5.6, 90], ["exam_bed", -9.0, -2.4, 90], ["exam_bed", 9.0, -5.6, -90], ["exam_bed", 9.0, -2.4, -90],
			["medicine_cabinet", 0, -7.3, 0], ["plant", -10.2, 7.2, 0], ["plant", 10.2, 7.2, 0],
		],
		"interact": {"reception": "doctor", "exam_bed": "doctor", "bench": "doctor"},
		"npcs": [["staff", 0, -3.8, 0, "work"], ["staff", -8.0, -5.6, -90, "work"], ["staff", 8.0, -2.4, 90, "work"],
			["patient", -9.0, -2.4, 90, "sleep"], ["patient", 9.0, -5.6, -90, "sleep"], ["patient", -3.0, 2.0, 180, "sit"], ["patient", 3.0, 2.0, 180, "sit"]],
	},
	# ---------------------------------------------------------------- 教育 ----
	"school": {
		"size": [18, 14], "floor": "wood", "wall": "#f5eedd", "accent": "#e0a24a", "light": "cool",
		"items": [
			["blackboard", 0, -6.85, 0, {"w": 6.0}], ["podium", 0, -5.4, 0],
			["school_desk", -5.0, -2.8, 180], ["school_desk", -2.0, -2.8, 180], ["school_desk", 1.0, -2.8, 180], ["school_desk", 4.0, -2.8, 180],
			["school_desk", -5.0, -0.6, 180], ["school_desk", -2.0, -0.6, 180], ["school_desk", 1.0, -0.6, 180], ["school_desk", 4.0, -0.6, 180],
			["school_desk", -5.0, 1.6, 180], ["school_desk", -2.0, 1.6, 180], ["school_desk", 1.0, 1.6, 180], ["school_desk", 4.0, 1.6, 180],
			["stool", -5.0, -2.2, 0], ["stool", -2.0, -2.2, 0], ["stool", 1.0, -2.2, 0], ["stool", 4.0, -2.2, 0],
			["stool", -5.0, 0.0, 0], ["stool", -2.0, 0.0, 0], ["stool", 1.0, 0.0, 0], ["stool", 4.0, 0.0, 0],
			["stool", -5.0, 2.2, 0], ["stool", -2.0, 2.2, 0], ["stool", 1.0, 2.2, 0],
			["bookshelf", 8.3, 3.6, -90, {"w": 3.0}], ["plant", -8.2, 6.2, 0], ["painting", -8.85, -2.0, 90], ["flag", 7.6, -6.2, 0],
		],
		"interact": {"school_desk": "study", "stool": "study", "blackboard": "study", "podium": "study", "bookshelf": "study"},
		"npcs": [["staff", 0, -4.8, 180, "talk", [8, 16]], ["student", -5.0, -2.2, 180, "read", [8, 16]], ["student", -2.0, -2.2, 180, "read", [8, 16]],
			["student", 1.0, 0.0, 180, "read", [8, 16]], ["student", 4.0, -2.2, 180, "read", [8, 16]], ["student", -5.0, 2.2, 180, "read", [8, 16]],
			["student", -2.0, 0.0, 180, "read", [8, 16]], ["student", 1.0, 2.2, 180, "read", [8, 16]]],
	},
	"kindergarten": {
		"size": [16, 12], "floor": "soft", "wall": "#fff3e6", "accent": "#f7a8b8", "light": "warm",
		"items": [
			["slide", -4.4, -2.6, 30], ["blocks", 0.6, -1.0, 0], ["blocks", 3.4, 2.0, 0],
			["table", -3.6, 3.0, 0, {"w": 2.4, "d": 1.0, "color": "#ffd166"}], ["stool", -4.4, 3.8, 0], ["stool", -2.8, 3.8, 0], ["stool", -4.4, 2.2, 0],
			["bookshelf", 7.4, -2.0, -90, {"w": 2.4, "h": 1.2}], ["crib", 6.4, 3.4, 0], ["crib", 5.4, 3.4, 0],
			["painting", -7.85, 0, 90], ["painting", 0, -5.85, 0], ["plant", 7.2, -5.2, 0, {"s": 0.7}], ["banner", 0, -5.9, 0, {"w": 5.0}],
		],
		"interact": {"blocks": "pickup", "slide": "pickup", "table": "pickup", "crib": "pickup"},
		"npcs": [["staff", 0.6, 0.2, 180, "talk"], ["kid", 0.1, -1.4, 0, "cheer"], ["kid", 1.2, -0.6, 90, "sit"], ["kid", -4.4, -1.2, 180, "cheer"],
			["kid", -4.4, 3.8, 0, "sit"], ["kid", 3.8, 2.6, 0, "cheer"], ["kid", -2.8, 3.8, 0, "sit"]],
	},
	# ---------------------------------------------------------------- 文体 ----
	"theater": {
		"size": [22, 18], "floor": "carpet", "wall": "#2e2436", "accent": "#b83a4a", "light": "stage",
		"items": [
			["stage", 0, -6.8, 0, {"w": 14.0}], ["seats", 0, -1.8, 180, {"rows": 7, "cols": 16}],
			["lamp", -10.0, 7.4, 0], ["lamp", 10.0, 7.4, 0], ["banner", 0, -8.9, 0, {"w": 10.0}],
		],
		"interact": {"seats": "movie", "stage": "movie"},
		"npcs": [["staff", -2.0, -6.4, 180, "talk", [14, 23]], ["staff", 2.0, -6.4, 180, "cheer", [14, 23]], ["guest", -2.1, -1.4, 180, "sit"],
			["guest", 0.3, -0.5, 180, "sit"], ["guest", 3.3, 0.4, 180, "sit"], ["guest", -3.9, 1.3, 180, "sit"]],
	},
	"gym": {
		"size": [18, 12], "floor": "concrete", "wall": "#eef0f2", "accent": "#f29e40", "light": "cool",
		"items": [
			["treadmill", -6.0, -3.6, 0], ["treadmill", -4.4, -3.6, 0], ["treadmill", -2.8, -3.6, 0], ["treadmill", -1.2, -3.6, 0],
			["mirror", 3.0, -5.85, 0], ["mirror", 4.2, -5.85, 0], ["mirror", 5.4, -5.85, 0], ["dumbbells", 4.2, -4.6, 0],
			["rug", 4.2, 0.6, 0, {"w": 5.0, "d": 3.0}], ["bench", 6.8, 3.6, 180], ["water_cooler", -8.2, 4.8, 90], ["locker", -6.0, 5.6, 180, {"w": 3.0}],
			["banner", -3.4, -5.9, 0, {"w": 5.0}],
		],
		"interact": {"treadmill": "workout", "dumbbells": "workout", "rug": "workout", "mirror": "workout"},
		"npcs": [["guest", -6.0, -3.4, 180, "jog"], ["guest", -2.8, -3.4, 180, "jog"], ["guest", 4.2, -3.8, 180, "workout"],
			["staff", 4.2, 0.6, 180, "workout"], ["guest", 3.2, 1.4, 180, "workout"], ["guest", 5.2, 1.4, 180, "workout"]],
	},
	# ---------------------------------------------------------------- v24：未来城设施 ----
	"eco_tower": {
		"size": [16, 12], "floor": "wood", "wall": "#eef4ee", "accent": "#5fae7f", "light": "warm",
		"items": [
			["green_wall", -3.0, -5.85, 0, {"w": 5.0}], ["rug", -3.0, 1.2, 0, {"w": 4.0, "d": 2.6}], ["sofa", -3.0, 2.8, 180, {"w": 2.8, "color": "#cfe3d4"}],
			["coffee_table", -3.0, 1.2, 0], ["tv", -3.0, -1.0, 0], ["smart_panel", -7.85, 0.5, 90],
			["bed", 5.0, -3.6, 0], ["wardrobe", 7.3, 1.2, -90], ["nightstand", 6.3, -4.6, 0],
			["counter", -5.0, -3.8, 0, {"w": 3.0, "color": "#f2f2ee"}], ["stool", -5.8, -2.9, 0], ["stool", -4.2, -2.9, 0], ["stove", -1.8, -5.2, 0], ["fridge", -0.2, -5.2, 0],
			["planter_box", 2.0, 5.2, 0, {"w": 2.4}], ["aquarium", 7.2, 4.4, -90], ["plant", -7.2, 5.2, 0, {"s": 1.3}],
		],
		"interact": {"bed": "sleep", "sofa": "relax", "tv": "relax", "stove": "sleep", "counter": "relax"},
		"npcs": [],
	},
	"robot_cafe": {
		"size": [14, 10], "floor": "tile", "wall": "#e6eef6", "accent": "#5ab4e0", "light": "cool",
		"items": [
			["counter", 0, -3.4, 0, {"w": 5.0, "color": "#d7e6f2"}], ["robot_arm", -1.4, -4.2, 0], ["robot_arm", 1.4, -4.2, 0], ["screen", 0, -4.85, 0, {"w": 3.0}],
			["pod_seat", -4.2, 0.4, 180], ["pod_seat", -4.2, 3.0, 180], ["pod_seat", 4.2, 0.4, 180], ["pod_seat", 4.2, 3.0, 180],
			["table_round", 0, 1.6, 0, {"color": "#e8f2fa"}], ["stool", -0.9, 1.6, 0], ["stool", 0.9, 1.6, 0], ["holo_table", 0, 4.0, 0],
			["pendant", 0, 1.0, 0, {"n": 3}], ["plant", 6.2, -4.2, 0],
		],
		"interact": {"counter": "coffee", "pod_seat": "coffee", "table_round": "eat", "holo_table": "coffee"},
		"npcs": [["guest", -4.2, 0.4, 180, "drink"], ["guest", 0.9, 1.6, -90, "eat"], ["guest", 4.2, 3.0, 180, "read"]],
	},
	"innovation_hub": {
		"size": [18, 12], "floor": "concrete", "wall": "#e8eef4", "accent": "#7f8fe0", "light": "cool",
		"items": [
			["holo_table", -4.0, -1.6, 0], ["stool", -5.4, -1.6, 0], ["stool", -2.6, -1.6, 0], ["stool", -4.0, -0.2, 0],
			["table", 3.0, -2.4, 0, {"w": 3.6, "d": 1.2, "color": "#f2f2f2"}], ["chair", 1.8, -1.6, 180], ["chair", 3.0, -1.6, 180], ["chair", 4.2, -1.6, 180],
			["robot_bench", 5.6, 3.0, -90], ["whiteboard", -4.0, -5.85, 0, {"w": 3.4}], ["screen", 3.0, -5.85, 0, {"w": 3.4}],
			["bean_bag", -6.4, 3.6, 0], ["bean_bag", -5.0, 4.2, 0], ["water_cooler", 8.2, -4.8, -90], ["plant", -8.2, -5.2, 0],
		],
		"interact": {"holo_table": "study", "table": "study", "whiteboard": "study", "robot_bench": "study"},
		"npcs": [["worker", -5.4, -1.6, 90, "work"], ["worker", 1.8, -1.6, 180, "type"], ["worker", 5.0, 3.0, 90, "work"]],
	},
	"ai_lab": {
		"size": [18, 14], "floor": "tile", "wall": "#1f2a36", "accent": "#3fd0e0", "light": "dim",
		"items": [
			["server_rack", -7.8, -5.6, 0], ["server_rack", -6.8, -5.6, 0], ["server_rack", -5.8, -5.6, 0], ["server_rack", -4.8, -5.6, 0],
			["server_rack", 4.8, -5.6, 0], ["server_rack", 5.8, -5.6, 0], ["server_rack", 6.8, -5.6, 0], ["server_rack", 7.8, -5.6, 0],
			["control_desk", 0, -2.0, 0, {"w": 4.0}], ["chair", -1.2, -1.2, 180, {"color": "#2b2f36"}], ["chair", 1.2, -1.2, 180, {"color": "#2b2f36"}],
			["holo_table", 0, 2.4, 0], ["robot_bench", -5.6, 2.6, 90], ["robot_arm", -5.6, 4.6, 0], ["screen", 0, -6.85, 0, {"w": 5.0}],
		],
		"interact": {"control_desk": "study", "holo_table": "study", "robot_bench": "study"},
		"npcs": [["worker", -1.2, -1.2, 180, "type"], ["worker", 1.2, -1.2, 180, "type"], ["worker", 0.8, 2.4, -90, "talk"]],
	},
	"vertical_farm": {
		"size": [18, 14], "floor": "concrete", "wall": "#eef4ea", "accent": "#e06ab0", "light": "cool",
		"items": [
			["grow_rack", -5.0, -3.6, 0, {"w": 4.0}], ["grow_rack", 0.0, -3.6, 0, {"w": 4.0}], ["grow_rack", 5.0, -3.6, 0, {"w": 4.0}],
			["grow_rack", -5.0, 0.4, 0, {"w": 4.0}], ["grow_rack", 5.0, 0.4, 0, {"w": 4.0}],
			["cashier", 0, 4.2, 0], ["cart", -6.6, 4.8, 0], ["cart", -6.0, 5.0, 0], ["produce", 4.0, 4.4, 0], ["scale", 0.6, 4.2, 0],
		],
		"interact": {"grow_rack": "groceries", "produce": "groceries", "cashier": "groceries"},
		"npcs": [["staff", 0, 3.5, 180, "work"], ["worker", 0.0, -2.8, 180, "work"], ["guest", 4.0, 3.4, 180, "idle"]],
	},
	"holo_theater": {
		"size": [22, 18], "floor": "carpet", "wall": "#1a1830", "accent": "#a06ae0", "light": "stage",
		"items": [
			["holo_table", 0, -5.6, 0], ["stage", 0, -6.8, 0, {"w": 12.0}], ["seats", 0, -1.8, 180, {"rows": 6, "cols": 14}],
			["spotlight", -9.0, 6.4, 180], ["spotlight", 9.0, 6.4, 180], ["snack_counter", 8.6, 7.4, 180],
		],
		"interact": {"seats": "movie", "stage": "movie", "holo_table": "movie"},
		"npcs": [["guest", -1.5, -1.4, 180, "sit"], ["guest", 1.8, -0.5, 180, "sit"], ["guest", -3.0, 0.4, 180, "cheer"]],
	},
	"sky_garden": {
		"size": [20, 14], "floor": "wood", "wall": "#e8f4ec", "accent": "#5fb86a", "light": "warm",
		"items": [
			["green_wall", -5.0, -6.85, 0, {"w": 6.0}], ["green_wall", 5.0, -6.85, 0, {"w": 6.0}],
			["planter_box", -6.0, -2.0, 0, {"w": 3.0}], ["planter_box", 6.0, -2.0, 0, {"w": 3.0}], ["planter_box", 0, 2.0, 0, {"w": 4.0}],
			["bench", -6.0, 1.0, 180], ["bench", 6.0, 1.0, 180], ["aquarium", -8.6, 4.6, 90], ["tea_station", 8.4, 4.8, -90],
			["plant", -9.2, 6.2, 0, {"s": 1.4}], ["plant", 9.2, 6.2, 0, {"s": 1.4}], ["plant", 0, -4.8, 0, {"s": 1.2}],
		],
		"interact": {"bench": "*", "planter_box": "*", "tea_station": "*"},
		"npcs": [["guest", -6.0, 1.0, 180, "sit"], ["guest", 0.6, 3.0, 180, "idle"]],
	},
	"maglev_station": {
		"size": [22, 14], "floor": "tile", "wall": "#e6ecf2", "accent": "#3e8fd6", "light": "cool",
		"items": [
			["ticket_gate", -3.0, 0.4, 0], ["ticket_gate", 0.0, 0.4, 0], ["ticket_gate", 3.0, 0.4, 0],
			["screen", 0, -6.85, 0, {"w": 6.0}], ["bench", -6.0, -3.6, 0], ["bench", -2.0, -3.6, 0], ["bench", 2.0, -3.6, 0], ["bench", 6.0, -3.6, 0],
			["reception", -7.0, 4.4, 0], ["snack_counter", 7.2, 4.6, 0],
		],
		"interact": {"ticket_gate": "*", "reception": "*", "bench": "*"},
		"npcs": [["staff", -7.0, 3.6, 180, "work"], ["guest", -2.0, -3.6, 0, "sit"], ["guest", 2.4, -2.4, 180, "idle"]],
	},
	"space_port": {
		"size": [24, 16], "floor": "tile", "wall": "#dde4ee", "accent": "#e0903e", "light": "cool",
		"items": [
			["control_desk", 0, -5.6, 0, {"w": 6.0}], ["screen", 0, -7.85, 0, {"w": 8.0}], ["chair", -2.0, -4.8, 180], ["chair", 0, -4.8, 180], ["chair", 2.0, -4.8, 180],
			["ticket_gate", -4.0, 2.0, 0], ["ticket_gate", 4.0, 2.0, 0], ["bench", -8.0, 5.0, 180], ["bench", -4.0, 5.0, 180], ["bench", 4.0, 5.0, 180],
			["capsule_bed", 10.0, -3.0, -90], ["capsule_bed", 10.0, 0.0, -90], ["holo_table", -8.0, -1.0, 0],
		],
		"interact": {"control_desk": "*", "ticket_gate": "*", "bench": "*", "capsule_bed": "*"},
		"npcs": [["worker", -2.0, -4.8, 180, "type"], ["worker", 2.0, -4.8, 180, "type"], ["guest", -4.0, 5.0, 180, "sit"], ["guest", -7.2, -1.0, -90, "talk"]],
	},
	"drone_port": {
		"size": [18, 14], "floor": "concrete", "wall": "#e8e8ec", "accent": "#f2b33a", "light": "cool",
		"items": [
			["drone_dock", -5.0, -3.0, 0], ["drone_dock", -1.6, -3.0, 0], ["drone_dock", 1.8, -3.0, 0], ["drone_dock", 5.2, -3.0, 0],
			["parcel_pile", -5.0, 2.6, 0], ["pack_table", 0, 2.6, 0], ["control_desk", 5.6, 3.4, -90, {"w": 2.4}], ["screen", 0, -6.85, 0, {"w": 5.0}],
		],
		"interact": {"drone_dock": "*", "pack_table": "*", "control_desk": "*"},
		"npcs": [["worker", 0, 3.4, 180, "work"], ["worker", 4.8, 3.4, 90, "type"]],
	},
	"fusion_plant": {
		"size": [22, 18], "floor": "concrete", "wall": "#1e2630", "accent": "#3fe0d0", "light": "dim",
		"items": [
			["reactor_core", 0, -3.0, 0], ["control_desk", 0, 4.6, 180, {"w": 6.0}], ["chair", -2.0, 5.6, 0], ["chair", 0, 5.6, 0], ["chair", 2.0, 5.6, 0],
			["server_rack", -9.8, -7.0, 0], ["server_rack", -8.8, -7.0, 0], ["server_rack", 8.8, -7.0, 0], ["server_rack", 9.8, -7.0, 0],
			["screen", 0, -8.85, 0, {"w": 8.0}], ["locker", -9.6, 6.0, 90, {"w": 3.0}],
		],
		"interact": {"control_desk": "*", "reactor_core": "*"},
		"npcs": [["worker", -2.0, 5.6, 180, "type"], ["worker", 2.0, 5.6, 180, "type"], ["worker", -4.4, -2.0, 90, "work"]],
	},
	# ---------------------------------------------------------------- v29：城市地标 ----
	"castle": {
		"size": [40, 26], "floor": "tile", "wall": "#8a7a68", "accent": "#c9a34a", "light": "warm",
		"items": [
			# 大厅：长桌宴会区 + 壁炉 + 盔甲展示 + 挂毯 + 王座台
			["table", 0, -6.4, 0, {"w": 6.0, "d": 1.3, "dishes": true, "color": "#5a3e2a"}],
			["chair", -2.4, -5.4, 180], ["chair", -1.2, -5.4, 180], ["chair", 0, -5.4, 180], ["chair", 1.2, -5.4, 180], ["chair", 2.4, -5.4, 180],
			["chair", -2.4, -7.4, 0], ["chair", -1.2, -7.4, 0], ["chair", 0, -7.4, 0], ["chair", 1.2, -7.4, 0], ["chair", 2.4, -7.4, 0],
			["pendant", 0, -6.4, 0, {"n": 5}], ["painting", -9.0, -9.85, 0], ["painting", -4.0, -9.85, 0], ["painting", 4.0, -9.85, 0], ["painting", 9.0, -9.85, 0],
			["exhibit_pedestal", -12.0, -3.0, 0, {"d": 1.0, "text": "中世纪骑士全甲复原"}], ["exhibit_pedestal", 12.0, -3.0, 0, {"d": 1.0, "text": "星湾开镇纪功剑"}],
			# 王座台
			["stage", 0, -10.4, 0, {"w": 6.0}], ["armchair", 0, -9.4, 180], ["banner", -6.0, -10.6, 0, {"w": 2.4}], ["banner", 6.0, -10.6, 0, {"w": 2.4}],
			# 婚礼草坪（一角）
			["rug", 12.0, 4.0, 0, {"w": 6.0, "d": 4.0}], ["bench", 9.0, 6.4, 90], ["bench", 15.0, 6.4, -90], ["plant", 9.0, 1.6, 0, {"s": 1.2}], ["plant", 15.0, 1.6, 0, {"s": 1.2}],
			["painting", 12.0, 6.6, 180],
			# 地牢展区（历史科普）：兵器架 + 地图桌
			["bookshelf", -15.0, 5.0, 90, {"w": 2.0}], ["table_round", -12.0, 6.0, 0, {"r": 0.7}], ["chair", -12.0, 7.2, 180], ["chair", -13.2, 6.0, 90],
			["exhibit_pedestal", -15.0, 2.0, 0, {"d": 0.9, "text": "护城河吊桥模型"}],
			["plant", -3.0, 9.4, 0], ["plant", 3.0, 9.4, 0], ["banner", 0, -0.15, 180, {"w": 4.0}],
		],
		"interact": {"table": "*", "stage": "*", "exhibit_pedestal": "*", "armchair": "*"},
		"npcs": [["staff", -12.0, -7.4, 0, "talk"], ["staff", 12.0, -7.4, 0, "idle"], ["guest", 9.0, 6.4, 90, "sit"], ["guest", -12.0, 7.2, 180, "read"]],
	},
	"museum": {
		"size": [36, 26], "floor": "tile", "wall": "#eef0ec", "accent": "#8a6a4a", "light": "cool",
		"items": [
			# 大厅：化石骨架 + 迎宾台
			["reception", 0, -10.4, 0, {"w": 3.0}], ["exhibit_pedestal", 0, -5.0, 0, {"d": 2.2, "text": "星湾巨齿鲨化石复原"}],
			["bench", -6.0, -8.0, 180], ["bench", 6.0, -8.0, 180],
			# 自然史厅（左侧）
			["display_case", -13.0, -2.0, 90, {"w": 1.6}], ["display_case", -13.0, 0.4, 90, {"w": 1.6}], ["display_case", -13.0, 2.8, 90, {"w": 1.6}],
			["exhibit_pedestal", -9.0, 3.0, 0, {"d": 0.8, "text": "深海矿石标本"}], ["painting", -15.85, 0, 0],
			# 星湾历史厅（右侧）：老照片墙 + 微缩沙盘
			["whiteboard", 15.85, -3.0, 180, {"w": 3.0}], ["painting", 15.85, 0, 180], ["painting", 15.85, 2.0, 180],
			["table", 10.0, 5.0, 0, {"w": 3.0, "d": 1.6, "color": "#c9c2b4"}], ["exhibit_pedestal", 10.0, 5.0, 0, {"d": 1.2, "text": "星湾镇微缩沙盘（1998→2056）"}],
			# 机器人厅（后部，六个展台，呼应 2056 人机共生）
			["banner", 0, 7.0, 180, {"w": 5.0}],
			["exhibit_pedestal", -10.0, 9.5, 0, {"d": 0.9, "text": "家庭陪伴型 · 二十一世纪中期家庭伙伴"}], ["bot_companion", -10.0, 9.5, 180, {"y": 0.56}],
			["exhibit_pedestal", -6.0, 9.5, 0, {"d": 0.9, "text": "产业协作型 · 智能制造协作单元"}], ["bot_industrial", -6.0, 9.5, 180, {"y": 0.56}],
			["exhibit_pedestal", -2.0, 9.5, 0, {"d": 0.9, "text": "医疗看护型 · 精密看护辅助系统"}], ["bot_medic", -2.0, 9.5, 180, {"y": 0.56}],
			["exhibit_pedestal", 2.0, 9.5, 0, {"d": 0.9, "text": "城市服务型 · 街道巡检与配送单元"}], ["bot_service", 2.0, 9.5, 180, {"y": 0.56}],
			["exhibit_pedestal", 6.0, 9.5, 0, {"d": 0.9, "text": "教育伴学型 · 校园学习陪伴单元"}], ["bot_tutor", 6.0, 9.5, 180, {"y": 0.56}],
			["exhibit_pedestal", 10.0, 9.5, 0, {"d": 0.9, "text": "探索应急型 · 灾害现场搜救单元"}], ["bot_rescue", 10.0, 9.5, 180, {"y": 0.56}],
			["plant", -15.0, 8.0, 0], ["plant", 15.0, 8.0, 0],
		],
		"interact": {"reception": "*", "display_case": "*", "exhibit_pedestal": "*", "whiteboard": "*"},
		"npcs": [["staff", 0, -9.4, 180, "talk"], ["guest", -6.0, -8.0, 180, "sit"], ["guest", 10.0, 4.0, 180, "talk"], ["staff", 0, 8.4, 180, "lecture"]],
	},
	"university": {
		"size": [56, 40], "floor": "tile", "wall": "#eef2f6", "accent": "#4a76b8", "light": "cool",
		"items": [
			# 中庭广场（前部）：喷泉 + 长椅 + 公告栏
			["exhibit_pedestal", 0, -16.0, 0, {"d": 2.0, "text": "星湾大学 · 中央喷泉广场"}],
			["bench", -6.0, -13.0, 180], ["bench", 6.0, -13.0, 180], ["bench", -10.0, -16.0, 90], ["bench", 10.0, -16.0, -90],
			["notice_board", -18.85, -14.0, 0], ["plant", -18.0, -18.0, 0], ["plant", 18.0, -18.0, 0],
			# 阶梯教室（左侧）：讲台 + 阶梯座位 + 投影幕
			["stage", -18.0, -2.0, 90, {"w": 5.0}], ["screen", -19.85, -2.0, 90, {"w": 4.0}],
			["school_desk", -14.0, -5.0, -90], ["school_desk", -14.0, -3.4, -90], ["school_desk", -14.0, -1.8, -90], ["school_desk", -14.0, -0.2, -90], ["school_desk", -14.0, 1.4, -90],
			["school_desk", -10.0, -5.0, -90], ["school_desk", -10.0, -3.4, -90], ["school_desk", -10.0, -1.8, -90], ["school_desk", -10.0, -0.2, -90], ["school_desk", -10.0, 1.4, -90],
			# AI 实验室（右侧，呼应主题）：机械臂 + 全息工作台 + 服务器墙 + 协作工位
			["server_rack", 18.0, -8.0, -90], ["server_rack", 18.0, -6.5, -90], ["server_rack", 18.0, -5.0, -90],
			["holo_table", 12.0, -8.0, 0], ["robot_arm", 8.0, -8.0, 0], ["robot_bench", 8.0, -4.0, 90],
			["control_desk", 12.0, -2.0, 180, {"w": 3.0}], ["chair", 11.0, -1.0, 0], ["chair", 13.0, -1.0, 0],
			["exhibit_pedestal", 18.0, -1.0, 0, {"d": 0.9, "text": "教育伴学型样机（校友捐赠）"}], ["bot_tutor", 18.0, -1.0, 180, {"y": 0.56}],
			# 图书分馆（后左）：书架墙 + 学习卡座
			["bookshelf", -18.0, 8.0, 90, {"w": 2.4}], ["bookshelf", -18.0, 11.0, 90, {"w": 2.4}], ["bookshelf", -18.0, 14.0, 90, {"w": 2.4}],
			["desk", -12.0, 8.0, 0, {"w": 1.2}], ["chair", -12.0, 8.8, 180], ["desk", -12.0, 11.0, 0, {"w": 1.2}], ["chair", -12.0, 11.8, 180],
			["desk_lamp", -12.4, 8.0, 0], ["desk_lamp", -12.4, 11.0, 0],
			# 学生活动室（后右）：沙发 + 乒乓 + 布告栏
			["sofa", 8.0, 8.0, 180, {"w": 2.4}], ["coffee_table", 8.0, 6.4, 0], ["sofa", 14.0, 8.0, 180, {"w": 2.0}],
			["pingpong", 16.0, 13.0, 0], ["notice_board", 4.15, 10.0, 90], ["plant", 4.0, 14.0, 0],
			["painting", 0, -19.85, 0], ["banner", -6.0, -19.85, 0, {"w": 3.0}], ["banner", 6.0, -19.85, 0, {"w": 3.0}],
		],
		"interact": {"stage": "*", "holo_table": "study", "control_desk": "study", "bookshelf": "*", "notice_board": "*"},
		"npcs": [["staff", -18.0, -3.0, 90, "lecture"], ["student", -14.0, -5.6, 180, "sit"], ["student", -10.0, -3.4, 180, "sit"],
			["student", -14.0, -0.2, 180, "sit"], ["worker", 12.0, -8.6, 180, "type"], ["worker", 8.0, -4.6, 180, "work"],
			["student", -12.0, 8.8, 180, "read"], ["student", 8.0, 8.0, 180, "talk"], ["student", 14.0, 8.0, 180, "read"]],
	},
	"gallery": {
		"size": [30, 20], "floor": "tile", "wall": "#f5f5f2", "accent": "#c04a4a", "light": "cool",
		"items": [
			# 中央大厅：镶嵌地板花纹（用地毯近似）+ 悬挂装置
			["rug", 0, 0, 0, {"w": 6.0, "d": 6.0}], ["exhibit_pedestal", 0, 0, 0, {"d": 1.4, "text": "《潮汐之环》· 悬挂动态装置"}],
			# 环形展廊：油画 / 雕塑交替，逐幅打光
			["painting", -13.85, -6.0, 0], ["spotlight", -12.5, -6.0, 0], ["painting", -13.85, -2.0, 0], ["spotlight", -12.5, -2.0, 0],
			["painting", -13.85, 2.0, 0], ["spotlight", -12.5, 2.0, 0], ["painting", -13.85, 6.0, 0], ["spotlight", -12.5, 6.0, 0],
			["exhibit_pedestal", 13.0, -6.0, 0, {"d": 0.8, "text": "《风的形状》· 抽象雕塑"}], ["spotlight", 12.0, -6.5, 0],
			["exhibit_pedestal", 13.0, -1.0, 0, {"d": 0.8, "text": "《共生》· 人与机器主题雕塑"}], ["spotlight", 12.0, -1.5, 0],
			["exhibit_pedestal", 13.0, 4.0, 0, {"d": 0.8, "text": "《星湾往事》· 装置艺术"}], ["spotlight", 12.0, 3.5, 0],
			["painting", 0, -9.85, 0], ["painting", -4.0, -9.85, 0], ["painting", 4.0, -9.85, 0],
			# 互动艺术区（后部）：光影投影墙 + 儿童创作角
			["smart_panel", 0, 8.85, 180, {"w": 4.0}], ["easel", -6.0, 7.0, 0], ["easel", -4.0, 7.0, 0], ["floor_cushion", -5.0, 8.0, 0],
			# 咖啡角
			["counter", 8.0, 7.0, 180, {"w": 2.4}], ["table_round", 6.0, 5.0, 0], ["chair", 6.8, 5.0, -90], ["chair", 5.2, 5.0, 90],
			["plant", -8.0, 8.4, 0], ["plant", 8.0, 8.4, 0],
		],
		"interact": {"exhibit_pedestal": "*", "smart_panel": "*", "counter": "coffee"},
		"npcs": [["staff", -6.0, -8.4, 180, "talk"], ["guest", -12.5, -2.0, 0, "read"], ["guest", 12.0, -1.5, 0, "talk"],
			["student", -5.0, 7.6, 180, "work"], ["guest", 6.8, 5.0, -90, "drink"]],
	},
	"expo": {
		"size": [32, 24], "floor": "tile", "wall": "#e4ecf2", "accent": "#3fc7d6", "light": "cool",
		"items": [
			# 序厅：巨大城市沙盘全息投影台 + 发展年表墙
			["holo_table", 0, -8.0, 0, {"w": 2.4}], ["exhibit_pedestal", 0, -8.0, 0, {"d": 2.4, "text": "星湾城市发展沙盘（全息）"}],
			["whiteboard", 0, -11.85, 0, {"w": 6.0}], ["bench", -6.0, -6.0, 180], ["bench", 6.0, -6.0, 180],
			# 2056 人机共生展区：六个生态位 + 沉浸影院
			["banner", 0, -1.0, 0, {"w": 6.0}],
			["exhibit_pedestal", -12.0, 2.0, 0, {"d": 0.9, "text": "① 家庭陪伴型 bot_companion"}], ["bot_companion", -12.0, 2.0, 180, {"y": 0.56}],
			["exhibit_pedestal", -7.2, 2.0, 0, {"d": 0.9, "text": "② 产业协作型 bot_industrial"}], ["bot_industrial", -7.2, 2.0, 180, {"y": 0.56}],
			["exhibit_pedestal", -2.4, 2.0, 0, {"d": 0.9, "text": "③ 医疗看护型 bot_medic"}], ["bot_medic", -2.4, 2.0, 180, {"y": 0.56}],
			["exhibit_pedestal", 2.4, 2.0, 0, {"d": 0.9, "text": "④ 城市服务型 bot_service"}], ["bot_service", 2.4, 2.0, 180, {"y": 0.56}],
			["exhibit_pedestal", 7.2, 2.0, 0, {"d": 0.9, "text": "⑤ 教育伴学型 bot_tutor"}], ["bot_tutor", 7.2, 2.0, 180, {"y": 0.56}],
			["exhibit_pedestal", 12.0, 2.0, 0, {"d": 0.9, "text": "⑥ 探索应急型 bot_rescue"}], ["bot_rescue", 12.0, 2.0, 180, {"y": 0.56}],
			# 沉浸影院（环形座位 + 大屏）
			["screen", 0, 9.85, 180, {"w": 7.0}], ["seats", 0, 6.0, 180, {"w": 8.0}],
			# 未来交通 + 能源展区
			["exhibit_pedestal", -14.0, -3.0, 0, {"d": 0.8, "text": "磁悬浮列车模型"}], ["exhibit_pedestal", 14.0, -3.0, 0, {"d": 0.8, "text": "无人机配送网络模型"}],
			["reactor_core", 0, 5.0, 0], ["server_rack", -14.0, 8.0, 90], ["server_rack", 14.0, 8.0, -90],
			["smart_panel", -15.85, 3.0, 90, {"w": 2.4}],
		],
		"interact": {"holo_table": "study", "exhibit_pedestal": "*", "smart_panel": "*", "whiteboard": "*", "reactor_core": "*"},
		"npcs": [["staff", 0, -6.0, 180, "lecture"], ["guest", -6.0, -6.0, 180, "talk"], ["guest", 6.0, -6.0, 180, "talk"],
			["guest", -12.0, 4.0, 180, "read"], ["guest", 7.2, 4.0, 180, "talk"]],
	},
	# ---------------------------------------------------------------- v29：图书馆升级（外观不变，内部重做） ----
	"library": {
		"size": [30, 20], "floor": "tile", "wall": "#f0ece0", "accent": "#8a6a4a", "light": "warm",
		"items": [
			# 借还书台（门口）
			["reception", 0, -8.4, 0, {"w": 3.0}], ["book_cart", -3.0, -7.6, 90], ["notice_board", -14.85, -8.0, 0],
			# 开放书架墙（两侧多组）
			["bookshelf", -13.0, -3.0, 90, {"w": 2.4}], ["bookshelf", -13.0, 0.0, 90, {"w": 2.4}], ["bookshelf", -13.0, 3.0, 90, {"w": 2.4}], ["bookshelf", -13.0, 6.0, 90, {"w": 2.4}],
			["bookshelf", 13.0, -3.0, -90, {"w": 2.4}], ["bookshelf", 13.0, 0.0, -90, {"w": 2.4}], ["bookshelf", 13.0, 3.0, -90, {"w": 2.4}], ["bookshelf", 13.0, 6.0, -90, {"w": 2.4}],
			["bookshelf", -6.0, 8.85, 180, {"w": 2.4}], ["bookshelf", 0, 8.85, 180, {"w": 2.4}], ["bookshelf", 6.0, 8.85, 180, {"w": 2.4}],
			# 阅览区（长桌 + 台灯）
			["table", -4.0, -1.0, 0, {"w": 3.0, "d": 1.2, "color": "#8a6a4a"}], ["chair", -5.2, -0.2, 180], ["chair", -4.0, -0.2, 180], ["chair", -2.8, -0.2, 180],
			["chair", -5.2, -1.8, 0], ["chair", -4.0, -1.8, 0], ["chair", -2.8, -1.8, 0], ["desk_lamp", -5.2, -1.0, 0], ["desk_lamp", -2.8, -1.0, 0],
			["table", 4.0, -1.0, 0, {"w": 3.0, "d": 1.2, "color": "#8a6a4a"}], ["chair", 2.8, -0.2, 180], ["chair", 4.0, -0.2, 180], ["chair", 5.2, -0.2, 180],
			["chair", 2.8, -1.8, 0], ["chair", 4.0, -1.8, 0], ["chair", 5.2, -1.8, 0], ["desk_lamp", 2.8, -1.0, 0], ["desk_lamp", 5.2, -1.0, 0],
			# 儿童绘本角
			["rug", 0, 4.0, 0, {"w": 3.0, "d": 2.4}], ["shelf", -1.6, 5.6, 0, {"w": 1.6, "h": 1.0, "color": "#e8b45a"}], ["floor_cushion", 0.6, 4.4, 0], ["blocks", 1.6, 3.4, 0],
			# 自习卡座 + 期刊架
			["desk", 9.0, 5.0, 180, {"w": 1.0}], ["chair", 9.0, 4.2, 0], ["desk", 9.0, 7.0, 180, {"w": 1.0}], ["chair", 9.0, 6.2, 0],
			["magazine_rack", -9.0, 5.6, 0],
			# 静音研讨间（隔断出一角）
			["partition", -9.0, 8.0, 90, {"w": 4.0, "color": "#c9beac"}], ["table_round", -10.4, 7.5, 0], ["chair", -11.2, 7.5, 90], ["chair", -9.6, 7.5, -90],
			["plant", -14.0, 8.4, 0], ["plant", 14.0, 8.4, 0], ["painting", 0, -9.85, 0],
		],
		"interact": {"reception": "*", "table": "read", "desk": "study", "bookshelf": "*"},
		"npcs": [["staff", 0, -7.4, 180, "work"], ["student", -5.2, -0.2, 180, "read"], ["student", 4.0, -1.8, 0, "type"],
			["guest", 9.0, 4.2, 0, "read"], ["kid", 0.6, 4.4, 180, "sit"]],
	},
	"_default": {
		"size": [14, 10], "floor": "tile", "wall": "#eeeeea", "accent": "#7fa7c9", "light": "cool",
		"items": [["reception", 0, -2.0, 0], ["bench", -3.6, 2.4, 180], ["bench", -1.2, 2.4, 180], ["plant", -6.2, -4.2, 0], ["plant", 6.2, -4.2, 0],
			["painting", 0, -4.85, 0], ["water_cooler", 6.2, 2.8, -90], ["magazine_rack", -6.2, 0.6, 90]],
		"interact": {"reception": "*"},
		"npcs": [["staff", 0, -2.8, 0, "work"], ["guest", -3.6, 2.4, 180, "sit"]],
	},
}

## 不可进入（本身就是户外空间）
const OUTDOOR := ["park", "plaza", "parking_lot", "bus_stop", "sports_court", "pocket_park", "zoo", "metro_station", "train_station"]


static func get_layout(kind: String) -> Dictionary:
	return L.get(kind, L["_default"])


static func enterable(kind: String) -> bool:
	return not (kind in OUTDOOR)
