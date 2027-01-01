extends RefCounted
## v82：城市元素 60 种常量表（§9.3 I6）。content/city/elements_v82.yaml 的 .gd 转写，
## 客户端读不到 content 目录或 yaml 解析不完整时的权威数据源（设计："以 .gd 常量为准"）。
## 字段与 I1 数据表逐行一致：id/name/cat/model/size[w,h,d]/solid/interact/place。

const ELEMENTS: Array = [
	# ---------- 1~2 休闲 ----------
	{"id": "kite_stall", "name": "风筝摊", "cat": "休闲", "model": "kite_stall", "size": [3, 3, 2], "solid": true, "interact": "kite", "place": {"near": "park", "count": 3}},
	{"id": "kite_flying", "name": "天上的风筝", "cat": "休闲", "model": "kite_flying", "size": [1.5, 0.5, 1.5], "solid": false, "place": {"near": "park", "count": 6}},
	# ---------- 3~12 公园 ----------
	{"id": "park_gazebo", "name": "凉亭", "cat": "公园", "model": "park_gazebo", "size": [4, 3.5, 4], "solid": true, "interact": "sit", "place": {"near": "park", "count": 2}},
	{"id": "park_fountain", "name": "公园喷泉", "cat": "公园", "model": "park_fountain", "size": [6, 2.5, 6], "solid": true, "place": {"near": "park", "count": 1}},
	{"id": "park_slide", "name": "滑梯", "cat": "公园", "model": "park_slide", "size": [3, 2.5, 5], "solid": true, "place": {"near": "park", "count": 1}},
	{"id": "park_swing", "name": "秋千", "cat": "公园", "model": "park_swing", "size": [4, 2.5, 3], "solid": true, "place": {"near": "park", "count": 1}},
	{"id": "park_seesaw", "name": "跷跷板", "cat": "公园", "model": "park_seesaw", "size": [4, 1.2, 1], "solid": true, "place": {"near": "park", "count": 1}},
	{"id": "park_sandbox", "name": "沙池", "cat": "公园", "model": "park_sandbox", "size": [4, 0.5, 4], "solid": false, "place": {"near": "park", "count": 1}},
	{"id": "park_fitness", "name": "户外健身器", "cat": "公园", "model": "park_fitness", "size": [3, 1.6, 2], "solid": true, "place": {"near": "apartment", "count": 3}},
	{"id": "park_flowerbed", "name": "花坛", "cat": "公园", "model": "park_flowerbed", "size": [3, 0.4, 3], "solid": false, "place": {"near": "park", "count": 4}},
	{"id": "park_lamp", "name": "公园灯", "cat": "公园", "model": "park_lamp", "size": [0.6, 4, 0.6], "solid": true, "place": {"near": "park", "count": 6}},
	{"id": "park_bin", "name": "分类垃圾桶", "cat": "公园", "model": "park_bin", "size": [1.2, 1.2, 0.8], "solid": true, "place": {"road": true, "every": 60}},
	# ---------- 13~17 广场 ----------
	{"id": "plaza_statue", "name": "广场雕塑", "cat": "广场", "model": "plaza_statue", "size": [3, 6, 3], "solid": true, "place": {"at": [[-40, -40, 0]]}},
	{"id": "plaza_clock", "name": "钟楼", "cat": "广场", "model": "plaza_clock", "size": [3, 8, 3], "solid": true, "place": {"near": "plaza", "count": 1}},
	{"id": "plaza_stage", "name": "露天舞台", "cat": "广场", "model": "plaza_stage", "size": [8, 5, 6], "solid": true, "place": {"near": "plaza", "count": 1}},
	{"id": "plaza_screen", "name": "户外大屏", "cat": "广场", "model": "plaza_screen", "size": [6, 4, 0.8], "solid": true, "place": {"near": "plaza", "count": 1}},
	{"id": "plaza_musicfountain", "name": "音乐喷泉", "cat": "广场", "model": "plaza_musicfountain", "size": [8, 1, 8], "solid": false, "place": {"near": "plaza", "count": 1}},
	# ---------- 18~26 美食街 ----------
	{"id": "food_skewer", "name": "烤串摊", "cat": "美食街", "model": "food_skewer", "size": [3, 2.5, 2], "solid": true, "interact": "food", "place": {"zone": "food_street", "count": 2}},
	{"id": "food_noodle", "name": "面馆摊", "cat": "美食街", "model": "food_noodle", "size": [3, 2.5, 2], "solid": true, "interact": "food", "place": {"zone": "food_street", "count": 2}},
	{"id": "food_tea", "name": "奶茶车", "cat": "美食街", "model": "food_tea", "size": [3.5, 2.5, 2], "solid": true, "interact": "food", "place": {"zone": "food_street", "count": 2}},
	{"id": "food_icecream", "name": "冰淇淋车", "cat": "美食街", "model": "food_icecream", "size": [4, 2.8, 2], "solid": true, "interact": "food", "place": {"zone": "food_street", "count": 1}},
	{"id": "food_dumpling", "name": "包子铺", "cat": "美食街", "model": "food_dumpling", "size": [3, 2.5, 2], "solid": true, "interact": "food", "place": {"zone": "food_street", "count": 1}},
	{"id": "food_fruit", "name": "水果摊", "cat": "美食街", "model": "food_fruit", "size": [3, 2, 2], "solid": true, "interact": "food", "place": {"zone": "food_street", "count": 2}},
	{"id": "food_lantern", "name": "灯笼串", "cat": "美食街", "model": "food_lantern", "size": [1, 4, 1], "solid": false, "place": {"zone": "food_street", "count": 8}},
	{"id": "food_table", "name": "夜市桌椅", "cat": "美食街", "model": "food_table", "size": [2.5, 0.75, 2.5], "solid": false, "interact": "sit", "place": {"zone": "food_street", "count": 6}},
	{"id": "food_arch", "name": "美食街牌坊", "cat": "美食街", "model": "food_arch", "size": [8, 6, 1], "solid": true, "place": {"at": [[-120, 166, 0]]}},
	# ---------- 27~33 商业 ----------
	{"id": "mall_entrance", "name": "商场入口", "cat": "商业", "model": "mall_entrance", "size": [6, 4, 3], "solid": false, "place": {"at": [[-90, -178, 0], [90, -178, 0]]}},
	{"id": "mall_kiosk", "name": "商场中岛", "cat": "商业", "model": "mall_kiosk", "size": [2, 1, 2], "solid": true, "place": {"at": [[-90, -200, 0], [90, -200, 0]]}},
	{"id": "shop_neon", "name": "霓虹招牌", "cat": "商业", "model": "shop_neon", "size": [3, 1.5, 0.4], "solid": false, "place": {"near": "boutique", "count": 3}},
	{"id": "shop_awning", "name": "店铺遮阳篷", "cat": "商业", "model": "shop_awning", "size": [3, 1.2, 1.5], "solid": false, "place": {"near": "cafe", "count": 4}},
	{"id": "atm", "name": "ATM 机", "cat": "商业", "model": "atm", "size": [1.2, 2.2, 1], "solid": true, "interact": "atm", "place": {"near": "bank", "count": 2}},
	{"id": "vending", "name": "自动售货机", "cat": "商业", "model": "vending", "size": [1.2, 2, 0.8], "solid": true, "place": {"near": "apartment", "count": 4}},
	{"id": "billboard", "name": "立式广告牌", "cat": "商业", "model": "billboard", "size": [4, 5, 0.6], "solid": true, "place": {"road": true, "every": 100}},
	# ---------- 34~41 交通·铁路 / 机场 ----------
	{"id": "train_platform", "name": "火车站台", "cat": "交通", "model": "train_platform", "size": [40, 4, 6], "solid": true, "place": {"near": "train_station", "count": 1}},
	{"id": "train_car", "name": "火车车厢", "cat": "交通", "model": "train_car", "size": [20, 4, 3.5], "solid": true, "place": {"near": "train_station", "count": 2}},
	{"id": "train_signal", "name": "铁路信号灯", "cat": "交通", "model": "train_signal", "size": [0.5, 4, 0.5], "solid": true, "place": {"near": "train_station", "count": 3}},
	{"id": "heli_pad", "name": "直升机坪", "cat": "交通", "model": "heli_pad", "size": [12, 0.2, 12], "solid": false, "place": {"zone": "airport", "count": 1}},
	{"id": "airport_terminal", "name": "机场航站楼", "cat": "交通", "model": "airport_terminal", "size": [40, 10, 20], "solid": true, "place": {"zone": "airport", "count": 1}},
	{"id": "airport_tower", "name": "机场塔台", "cat": "交通", "model": "airport_tower", "size": [6, 18, 6], "solid": true, "place": {"zone": "airport", "count": 1}},
	{"id": "airplane_parked", "name": "停机坪客机", "cat": "交通", "model": "airplane_parked", "size": [20, 5, 22], "solid": true, "place": {"zone": "airport", "count": 2}},
	{"id": "runway_light", "name": "跑道灯", "cat": "交通", "model": "runway_light", "size": [0.2, 0.4, 0.2], "solid": false, "place": {"zone": "airport", "count": 24}},
	# ---------- 42~44 交通·北环高架 ----------
	{"id": "viaduct_straight", "name": "高架桥直段", "cat": "交通", "model": "viaduct_straight", "size": [20, 9, 12], "solid": true, "place": {"zone": "viaduct", "count": 16}},
	{"id": "viaduct_pier", "name": "高架桥墩", "cat": "交通", "model": "viaduct_pier", "size": [2, 9, 2], "solid": true, "place": {"zone": "viaduct", "count": 16}},
	{"id": "viaduct_ramp", "name": "高架匝道", "cat": "交通", "model": "viaduct_ramp", "size": [20, 5, 12], "solid": true, "place": {"zone": "viaduct", "count": 2}},
	# ---------- 45~49 交通·街道设施 ----------
	{"id": "bus_shelter", "name": "公交候车亭", "cat": "交通", "model": "bus_shelter", "size": [4, 2.8, 1.5], "solid": true, "place": {"road": true, "every": 120}},
	{"id": "bike_share", "name": "共享单车桩", "cat": "交通", "model": "bike_share", "size": [3, 1.2, 1], "solid": true, "place": {"near": "metro_station", "count": 6}},
	{"id": "traffic_light", "name": "红绿灯", "cat": "交通", "model": "traffic_light", "size": [0.5, 5, 0.5], "solid": true, "place": {"road": true, "every": 110}},
	{"id": "crosswalk_sign", "name": "人行横道牌", "cat": "交通", "model": "crosswalk_sign", "size": [0.8, 2.5, 0.3], "solid": false, "place": {"road": true, "every": 80}},
	{"id": "parking_meter", "name": "停车咪表", "cat": "交通", "model": "parking_meter", "size": [0.4, 1.5, 0.4], "solid": true, "place": {"road": true, "every": 50}},
	# ---------- 50~57 市政 ----------
	{"id": "fire_hydrant", "name": "消防栓", "cat": "市政", "model": "fire_hydrant", "size": [0.6, 0.9, 0.6], "solid": true, "place": {"road": true, "every": 130}},
	{"id": "mailbox", "name": "邮筒", "cat": "市政", "model": "mailbox", "size": [0.8, 1.4, 0.6], "solid": true, "place": {"road": true, "every": 150}},
	{"id": "phone_booth", "name": "电话亭", "cat": "市政", "model": "phone_booth", "size": [1.2, 2.4, 1.2], "solid": true, "place": {"near": "plaza", "count": 2}},
	{"id": "newsstand", "name": "报刊亭", "cat": "市政", "model": "newsstand", "size": [3, 2.5, 2], "solid": true, "place": {"near": "library", "count": 1}},
	{"id": "public_toilet", "name": "公共厕所", "cat": "市政", "model": "public_toilet", "size": [4, 3, 4], "solid": true, "place": {"near": "park", "count": 2}},
	{"id": "water_tower", "name": "水塔", "cat": "市政", "model": "water_tower", "size": [8, 20, 8], "solid": true, "place": {"at": [[-300, -60, 0]]}},
	{"id": "wind_turbine", "name": "风力发电机", "cat": "市政", "model": "wind_turbine", "size": [3, 30, 3], "solid": true, "place": {"at": [[-280, -120, 0], [-280, -20, 0]]}},
	{"id": "solar_bench", "name": "太阳能座椅", "cat": "市政", "model": "solar_bench", "size": [2.5, 1.2, 1], "solid": true, "interact": "sit", "place": {"near": "office", "count": 3}},
	# ---------- 58~60 自然 ----------
	{"id": "cherry_tree", "name": "樱花树", "cat": "自然", "model": "cherry_tree", "size": [4, 6, 4], "solid": true, "place": {"near": "park", "count": 8}},
	{"id": "lotus_pond", "name": "荷花池", "cat": "自然", "model": "lotus_pond", "size": [8, 0.5, 6], "solid": false, "place": {"at": [[-40, 58, 0]]}},
	{"id": "rock_garden", "name": "假山", "cat": "自然", "model": "rock_garden", "size": [6, 2.5, 4], "solid": true, "place": {"at": [[-120, 14, 0]]}},
]

# v82：新区块（与 elements_v82.yaml 底部一致；airport 西界超出世界半宽，摆放端按 ±世界边界收拢，见 I1 ⚠a）
const ZONES: Dictionary = {
	"food_street": {"rect": [-158, 169, -85, 188], "name": "星湾小吃街"},
	"airport": {"rect": [-420, -320, -300, -200], "name": "星湾通用机场"},
	"viaduct": {"path": [[-160, -330], [160, -330]], "height": 9, "name": "北环高架"},
}
