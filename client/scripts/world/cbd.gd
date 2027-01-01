extends Node3D
## v81 星湾 CBD 中央商务区：城市北门外东侧的摩天楼群（玻璃幕墙塔 / 扭转塔 / 双子塔+空中连廊 / 云帆大厦 / 金融中心 / 传媒大厦楼顶 LED 巨屏），
## 中央下沉广场（喷泉 + 不锈钢雕塑"星环"）、地铁口、共享单车、行道树、端咖啡的白领路人。
## 交互：E 乘观光电梯上"星湾之巅"（8 秒上升 + 12 秒环视）/ 咖啡车买咖啡 / 金融大屏"看盘" / 地铁口开始小游戏"白领冲刺打卡"。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const SAVE := "user://cbd.json"

const CENTER := Vector3(90, 0, -215)
const PLAZA_HX := 14.0             # 下沉广场内场半宽（x）
const PLAZA_HZ := 13.0             # 下沉广场内场半深（z）
const POOL_R := 6.2
const TOWER_C := Vector3(134, 0, -232)     # 最高塔"星湾中心"
const TOWER_W := 18.0
const TOWER_H := 122.0             # 主体高度；122~130 为观景层，130~140 为塔冠尖塔
const DECK_Y := 128.0              # 观景台镜头高度
const LED_C := Vector3(118, 0, -192)       # 传媒大厦（楼顶 LED 巨屏）
const LED_H := 62.0
const RISE_T := 8.0
const ORBIT_T := 12.0
const RUSH_LIMIT := 45.0
const RUSH_POINTS := [Vector3(100, 0.2, -224), Vector3(118, 0.2, -214), Vector3(114, 0.2, -234),
	Vector3(78, 0.2, -238), Vector3(52, 0.2, -214)]

const ADS := ["星湾 CBD · 让梦想准时打卡", "今日宜：升职加薪  忌：开会", "上班摸鱼一时爽 · 一直摸鱼一直爽",
	"本楼招租 · 风水宝地 · 电梯不排队", "星湾咖啡 · 续命第二杯半价", "周五了！下班去江边撸串"]
const COFFEES := ["冰美式", "燕麦拿铁", "生椰拿铁", "澳白", "双份浓缩", "桂花拿铁"]
const JOKES_UP := ["隔壁工位的老王已经在看保时捷了", "基金经理在朋友圈连发三条'稳'", "楼下煎饼摊老板说今天加两个蛋",
	"同事们的午饭从沙县升级成了日料", "电梯里的人都在偷偷笑"]
const JOKES_DOWN := ["没关系，基金经理说这是'黄金坑'", "老王默默把保时捷换回了共享单车", "今天的咖啡格外苦",
	"群里有人发了句'只要我不卖就不算亏'", "楼下煎饼摊老板说：要不来个不加蛋的？"]

var main: Node
var _root: Node3D
var _label: Label3D
var _cam: Camera3D
var _built := false
var _save: Dictionary = {}
var _rng := RandomNumberGenerator.new()

# 共享资源 / 材质
var _ubox: BoxMesh
var _ucyl: CylinderMesh
var _m_line: StandardMaterial3D
var _m_silver: StandardMaterial3D
var _m_win_warm: StandardMaterial3D
var _m_win_cool: StandardMaterial3D
var _m_red: StandardMaterial3D
var _m_screen: StandardMaterial3D
var _m_deck: StandardMaterial3D
var _win_nodes: Array = []         # 夜间窗带 MultiMeshInstance3D
var _neons: Array = []             # 夜间发光材质（路灯 / 招牌）
var _lights: Array = []            # OmniLight3D

# 动态部件
var _ring_outer: Node3D
var _ring_inner: Node3D
var _jets: Array = []
var _walkers: Array = []
var _cab: Node3D
var _screen_lbl: Label3D
var _board_lbl: Label3D
var _screen_i := 0
var _screen_t := 0.0
var _index := 3000.0
var _index_chg := 0.0

# 乘坐 / 小游戏
var _ride := ""                    # "" / "skydeck"
var _ride_t := 0.0
var _glare_said := false
var _rush := false
var _rush_t := 0.0
var _rush_i := 0
var _mark: Node3D
var _mark_lbl: Label3D

var lobby_pos: Vector3:
	get:
		return Vector3(TOWER_C.x - TOWER_W / 2 - 2.5, 0.2, TOWER_C.z + 4.0)
var coffee_pos: Vector3:
	get:
		return Vector3(84, 0.2, -194.5)
var stock_pos: Vector3:
	get:
		return Vector3(102, 0.2, -193)
var metro_pos: Vector3:
	get:
		return Vector3(66, 0.2, -184.8)


func setup(m: Node) -> void:
	main = m
	name = "CBD"
	_rng.seed = 8105
	_save = FX.read_json(SAVE)
	_index = 3000.0 + _rng.randf_range(80.0, 900.0)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


# ================================================================ 工具 ====
func _solid(center: Vector3, size: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	_root.add_child(sb)
	sb.global_position = center


## 批量盒子 / 圆柱：用 MultiMesh 合成一个绘制对象
func _mm(parent: Node, mesh: Mesh, m: Material, xforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = m
	parent.add_child(mi)
	return mi


func _node_at(pos: Vector3, rot_y := 0.0) -> Node3D:
	var n := Node3D.new()
	_root.add_child(n)
	n.global_position = pos
	n.rotation.y = rot_y
	return n


func _neon(c: Color) -> StandardMaterial3D:
	var m := FX.mat(c, 0.4, 0.5)
	_neons.append(m)
	return m


func _omni(parent: Node3D, pos: Vector3, c: Color, r: float) -> void:
	var l := OmniLight3D.new()
	l.omni_range = r
	l.light_color = c
	l.shadow_enabled = false
	l.light_energy = 0.0
	l.position = pos
	parent.add_child(l)
	_lights.append(l)


## 航空障碍灯（红色闪烁，材质共享）
func _red_light(parent: Node3D, pos: Vector3) -> void:
	FX.sphere(parent, 0.35, pos, _m_red, 8).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 夜间随机亮窗：每层每面 3 段，随机点亮，暖 / 冷两种色温各一个 MultiMesh
func _window_bands(n: Node3D, w: float, d: float, y0: float, y1: float, chance := 0.38) -> void:
	var warm: Array = []
	var cool: Array = []
	var y := y0
	while y < y1:
		for face in 4:
			var along := w if face < 2 else d
			var seg := along / 3.0
			for s in 3:
				if _rng.randf() > chance:
					continue
				var off := -along / 2 + seg * (s + 0.5)
				var pos: Vector3
				var size: Vector3
				match face:
					0:
						pos = Vector3(off, y, d / 2 + 0.06)
						size = Vector3(seg * 0.9, 1.5, 0.08)
					1:
						pos = Vector3(off, y, -d / 2 - 0.06)
						size = Vector3(seg * 0.9, 1.5, 0.08)
					2:
						pos = Vector3(w / 2 + 0.06, y, off)
						size = Vector3(0.08, 1.5, seg * 0.9)
					_:
						pos = Vector3(-w / 2 - 0.06, y, off)
						size = Vector3(0.08, 1.5, seg * 0.9)
				var xf := Transform3D(Basis.from_scale(size), pos)
				if _rng.randf() < 0.7:
					warm.append(xf)
				else:
					cool.append(xf)
		y += 4.0
	if not warm.is_empty():
		_win_nodes.append(_mm(n, _ubox, _m_win_warm, warm))
	if not cool.is_empty():
		_win_nodes.append(_mm(n, _ubox, _m_win_cool, cool))


## 玻璃幕墙塔：主体 + 转角竖梃 + 横向楼层线 + 夜间亮窗 + 女儿墙 + 屋顶机房
func _glass_tower(c: Vector3, w: float, d: float, h: float, col: Color) -> Node3D:
	var n := _node_at(c)
	FX.box(n, Vector3(w, h, d), Vector3(0, h / 2, 0), FX.mat(col, 0.08, 0.0, 0.85))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			FX.box(n, Vector3(0.6, h + 0.8, 0.6), Vector3(sx * w / 2, (h + 0.8) / 2, sz * d / 2), _m_silver)
	var lines: Array = []
	var y := 4.0
	while y < h - 1.0:
		lines.append(Transform3D(Basis.from_scale(Vector3(w + 0.3, 0.22, d + 0.3)), Vector3(0, y, 0)))
		y += 4.0
	_mm(n, _ubox, _m_line, lines)
	_window_bands(n, w, d, 6.0, h - 2.0)
	FX.box(n, Vector3(w + 0.4, 1.2, d + 0.4), Vector3(0, h + 0.6, 0), _m_line)
	FX.box(n, Vector3(w * 0.55, 3.0, d * 0.55), Vector3(0, h + 1.5, 0), FX.mat(ArtStyle.sw("graphite"), 0.7))
	_solid(c + Vector3(0, h / 2, 0), Vector3(w, h, d))
	return n


# ================================================================ 构建 ====
func _build() -> void:
	_built = true
	_root = Node3D.new()
	_root.name = "CBDDecor"
	add_child(_root)
	_ubox = BoxMesh.new()
	_ubox.size = Vector3.ONE
	_ucyl = CylinderMesh.new()
	_ucyl.top_radius = 1.0
	_ucyl.bottom_radius = 1.0
	_ucyl.height = 1.0
	_ucyl.radial_segments = 8
	_ucyl.rings = 1
	_m_line = FX.mat(ArtStyle.sw("offwhite"), 0.4, 0.0, 0.3)
	_m_silver = FX.mat(ArtStyle.sw("silver"), 0.25, 0.0, 0.8)
	_m_win_warm = FX.mat(ArtStyle.sw("lamp_warm"), 0.5, 0.01)
	_m_win_cool = FX.mat(ArtStyle.sw("lamp_cool"), 0.5, 0.01)
	_m_red = FX.mat(ArtStyle.sw("signal_red"), 0.3, 2.0)
	_m_screen = FX.mat(ArtStyle.sw("deep_navy"), 0.3, 0.8)
	_m_deck = FX.mat(ArtStyle.sw("sky"), 0.08, 0.05, 0.6)
	_build_ground()
	_build_towers()
	_build_led_screen()
	_build_plaza()
	_build_street()
	_build_walkers()
	_build_rush_marker()


func _build_ground() -> void:
	# CBD 整体铺装（x 30~150, z -250~-178）
	FX.box(_root, Vector3(120, 0.1, 72), Vector3(CENTER.x, 0.05, -214), FX.mat(ArtStyle.sw("pave"), 0.85))
	_solid(Vector3(CENTER.x, 0.05, -214), Vector3(120, 0.1, 72))
	# 南侧林荫大道（沥青带 + 中线）
	FX.box(_root, Vector3(120, 0.02, 5.0), Vector3(CENTER.x, 0.11, -181), FX.mat(ArtStyle.sw("charcoal"), 0.9), false)
	FX.box(_root, Vector3(118, 0.01, 0.15), Vector3(CENTER.x, 0.125, -181), FX.mat(ArtStyle.sw("wheat"), 0.6), false)
	# 塔楼间人行道
	FX.box(_root, Vector3(4.0, 0.02, 60), Vector3(118.5, 0.11, -220), FX.mat(ArtStyle.sw("stone_dark"), 0.85), false)
	FX.box(_root, Vector3(70, 0.02, 4.0), Vector3(86, 0.11, -236), FX.mat(ArtStyle.sw("stone_dark"), 0.85), false)


func _build_towers() -> void:
	# ---- 1. 星湾中心（最高塔，玻璃幕墙 + 观景层 + 尖塔 + 外挂观光电梯）----
	var t1 := _glass_tower(TOWER_C, TOWER_W, TOWER_W, TOWER_H, ArtStyle.sw("steel_blue"))
	FX.box(t1, Vector3(TOWER_W + 1.5, 8.0, TOWER_W + 1.5), Vector3(0, TOWER_H + 4.0, 0), _m_deck)          # 观景层
	_neons.append(_m_deck)
	for k in 3:
		FX.box(t1, Vector3(TOWER_W + 1.8, 0.3, TOWER_W + 1.8), Vector3(0, TOWER_H + 0.3 + k * 3.8, 0), _m_silver)
	FX.box(t1, Vector3(TOWER_W - 2.0, 2.0, TOWER_W - 2.0), Vector3(0, TOWER_H + 9.0, 0), _m_line)
	FX.cyl(t1, 1.4, 2.4, 1.2, Vector3(0, TOWER_H + 10.6, 0), _m_silver, 12)
	FX.cyl(t1, 0.08, 1.0, 8.0, Vector3(0, TOWER_H + 14.0, 0), _m_silver, 10)                                  # 尖塔 → 140m
	_red_light(t1, Vector3(0, TOWER_H + 18.2, 0))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_red_light(t1, Vector3(sx * (TOWER_W / 2 + 0.6), TOWER_H + 8.4, sz * (TOWER_W / 2 + 0.6)))
	# 外挂观光电梯（西立面）：导轨 + 轿厢
	var ex := -TOWER_W / 2 - 0.9
	for dz in [-1.3, 1.3]:
		FX.box(t1, Vector3(0.18, TOWER_H + 6.0, 0.18), Vector3(ex - 0.6, (TOWER_H + 6.0) / 2, dz), _m_silver)
	_cab = Node3D.new()
	t1.add_child(_cab)
	_cab.position = Vector3(ex, 0.2, 0)
	FX.box(_cab, Vector3(1.4, 2.6, 2.2), Vector3(0, 1.3, 0), FX.mat(ArtStyle.sw("glass"), 0.05, 0.0, 0.5))
	FX.box(_cab, Vector3(1.6, 0.2, 2.4), Vector3(0, 2.7, 0), _neon(ArtStyle.sw("lamp_warm")))
	# 大堂入口：雨棚 + 旋转门 + 招牌
	var door := Vector3(-TOWER_W / 2, 0, 4.0)
	FX.box(t1, Vector3(4.0, 0.3, 6.0), door + Vector3(-2.0, 4.4, 0), _m_line)
	for dz in [-2.6, 2.6]:
		FX.cyl(t1, 0.12, 0.12, 4.3, door + Vector3(-3.7, 2.2, dz), _m_silver, 8)
	FX.cyl(t1, 1.2, 1.2, 3.0, door + Vector3(-0.4, 1.6, 0), FX.mat(ArtStyle.sw("glass"), 0.05, 0.0, 0.6), 16)
	FX.box(t1, Vector3(0.1, 2.8, 0.1), door + Vector3(-0.4, 1.6, 0), _m_silver).rotation.y = 0.6
	FX.box(t1, Vector3(0.3, 1.0, 5.0), door + Vector3(-0.2, 5.4, 0), _neon(ArtStyle.sw("gold")))
	FX.label(t1, "星湾中心 · 星湾之巅观景台 ↑", door + Vector3(-1.0, 6.6, 0), 72, ArtStyle.sw("lamp_warm"))
	_omni(t1, door + Vector3(-3.0, 3.5, 0), ArtStyle.sw("lamp_warm"), 12.0)

	# ---- 2. 扭转塔"螺旋塔"：每层旋转 4°的堆叠盒子 ----
	var tc := Vector3(64, 0, -240)
	var t2 := _node_at(tc)
	var tw := 12.0
	var fh := 3.0
	var floors := 33
	var glass: Array = []
	var plates: Array = []
	var lit: Array = []
	for i in floors:
		var b := Basis(Vector3.UP, deg_to_rad(4.0 * i))
		var y := i * fh
		glass.append(Transform3D(b * Basis.from_scale(Vector3(tw, fh - 0.4, tw)), Vector3(0, y + 0.4 + (fh - 0.4) / 2, 0)))
		plates.append(Transform3D(b * Basis.from_scale(Vector3(tw + 0.8, 0.4, tw + 0.8)), Vector3(0, y + 0.2, 0)))
		if i > 1 and _rng.randf() < 0.42:
			lit.append(Transform3D(b * Basis.from_scale(Vector3(tw + 0.06, 1.2, tw + 0.06)), Vector3(0, y + fh * 0.55, 0)))
	_mm(t2, _ubox, FX.mat(ArtStyle.sw("glass"), 0.08, 0.0, 0.85), glass)
	_mm(t2, _ubox, _m_line, plates)
	if not lit.is_empty():
		_win_nodes.append(_mm(t2, _ubox, _m_win_cool, lit))
	var top_y := floors * fh
	var crown := FX.box(t2, Vector3(tw + 1.0, 0.6, tw + 1.0), Vector3(0, top_y + 0.3, 0), _m_silver)
	crown.rotation.y = deg_to_rad(4.0 * floors)
	FX.cyl(t2, 0.1, 0.6, 10.0, Vector3(0, top_y + 5.6, 0), _m_silver, 8)
	_red_light(t2, Vector3(0, top_y + 10.8, 0))
	FX.label(t2, "螺旋塔", Vector3(0, 9.0, tw / 2 + 1.0), 96, ArtStyle.sw("neon_cyan"))
	_solid(tc + Vector3(0, top_y / 2, 0), Vector3(tw * 0.7, top_y, tw * 0.7))

	# ---- 3. 双子塔"双子星" + 空中连廊 ----
	var tr := 5.5
	var th := 85.0
	for zc in [-200.0, -226.0]:
		var c := Vector3(40, 0, zc)
		var n := _node_at(c)
		FX.cyl(n, tr, tr, th, Vector3(0, th / 2, 0), FX.mat(ArtStyle.sw("steel_blue"), 0.1, 0.0, 0.85), 8)
		var rings: Array = []
		var rlit: Array = []
		var y := 4.0
		while y < th - 1.0:
			rings.append(Transform3D(Basis.from_scale(Vector3(tr + 0.25, 0.25, tr + 0.25)), Vector3(0, y, 0)))
			if y > 6.0 and _rng.randf() < 0.4:
				rlit.append(Transform3D(Basis.from_scale(Vector3(tr + 0.05, 1.4, tr + 0.05)), Vector3(0, y + 2.0, 0)))
			y += 4.0
		_mm(n, _ucyl, _m_silver, rings)
		if not rlit.is_empty():
			_win_nodes.append(_mm(n, _ucyl, _m_win_warm, rlit))
		FX.cyl(n, tr * 0.72, tr, 6.0, Vector3(0, th + 3.0, 0), FX.mat(ArtStyle.sw("glass"), 0.1, 0.0, 0.8), 8)
		FX.cyl(n, tr * 0.4, tr * 0.72, 4.0, Vector3(0, th + 8.0, 0), _m_silver, 8)
		FX.cyl(n, 0.05, 0.6, 14.0, Vector3(0, th + 17.0, 0), _m_silver, 8)
		_red_light(n, Vector3(0, th + 24.2, 0))
		_solid(c + Vector3(0, th / 2, 0), Vector3(tr * 1.7, th, tr * 1.7))
	var br := _node_at(Vector3(40, 52, -213))
	FX.box(br, Vector3(4.0, 4.0, 16.0), Vector3.ZERO, FX.mat(ArtStyle.sw("glass"), 0.05, 0.0, 0.7))
	FX.box(br, Vector3(4.4, 0.4, 16.0), Vector3(0, -2.1, 0), _m_line)
	FX.box(br, Vector3(4.4, 0.3, 16.0), Vector3(0, 2.1, 0), _m_line)
	for k in 7:
		var tb := FX.box(br, Vector3(4.3, 0.2, 0.2), Vector3(0, 0, -7.0 + k * 2.33), _m_silver)
		tb.rotation.x = 0.9 if k % 2 == 0 else -0.9
	FX.box(br, Vector3(3.6, 0.3, 15.0), Vector3(0, 1.6, 0), _neon(ArtStyle.sw("lamp_soft")), false)
	FX.label(br, "双子星 · 空中连廊", Vector3(2.6, 3.4, 0), 120, ArtStyle.sw("lamp_cool"))

	# ---- 4. 星湾金融中心（板式玻璃塔 + 屋顶霓虹字）----
	var t4 := _glass_tower(Vector3(100, 0, -244), 20.0, 10.0, 75.0, ArtStyle.sw("glass"))
	var sign4 := FX.label(t4, "星湾金融中心", Vector3(0, 80.0, 0), 220, ArtStyle.sw("neon_cyan"))
	sign4.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	for sx in [-1, 1]:
		_red_light(t4, Vector3(sx * 9.6, 76.8, 0))
	for k in 4:
		FX.box(t4, Vector3(2.2, 0.8, 1.6), Vector3(-6.0 + k * 4.0, 75.6, 3.6), FX.mat(ArtStyle.sw("leaf"), 0.9))   # 屋顶花园

	# ---- 5. 云帆大厦（阶梯退台式石材塔 + 金色竖线 + 天线）----
	var t5 := _node_at(Vector3(144, 0, -200))
	var stone := FX.mat(ArtStyle.sw("offwhite"), 0.6)
	var gold := FX.mat(ArtStyle.sw("gold"), 0.3, 0.0, 0.8)
	var tiers := [[10.0, 12.0, 0.0, 30.0], [8.0, 10.0, 30.0, 48.0], [6.0, 7.0, 48.0, 62.0]]
	for tdef in tiers:
		var w: float = tdef[0]
		var d: float = tdef[1]
		var y0: float = tdef[2]
		var y1: float = tdef[3]
		FX.box(t5, Vector3(w, y1 - y0, d), Vector3(0, (y0 + y1) / 2, 0), stone)
		FX.box(t5, Vector3(w + 0.5, 0.6, d + 0.5), Vector3(0, y1, 0), gold)
		for k in 4:
			FX.box(t5, Vector3(0.25, y1 - y0, 0.25), Vector3(-w / 2 + w * (k + 0.5) / 4.0, (y0 + y1) / 2, d / 2 + 0.1), gold)
		var wn := Node3D.new()
		t5.add_child(wn)
		_window_bands(wn, w, d, y0 + 3.0, y1 - 1.0, 0.45)
	FX.cyl(t5, 0.12, 0.4, 12.0, Vector3(0, 68.0, 0), _m_silver, 8)
	_red_light(t5, Vector3(0, 74.3, 0))
	FX.label(t5, "云帆大厦", Vector3(0, 7.0, 6.6), 96, ArtStyle.sw("gold"))
	_solid(Vector3(144, 15, -200), Vector3(10, 30, 12))
	_solid(Vector3(144, 46, -200), Vector3(8, 32, 10))

	# ---- 6. 星湾传媒大厦（楼顶 LED 巨屏）----
	var t6 := _glass_tower(LED_C, 16.0, 12.0, LED_H, ArtStyle.sw("fog_blue"))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_red_light(t6, Vector3(sx * 7.6, LED_H + 1.6, sz * 5.6))
	FX.label(t6, "星湾传媒大厦", Vector3(0, 7.5, 6.6), 96, ArtStyle.sw("lamp_cool"))


func _build_led_screen() -> void:
	# 巨屏朝向广场 / 城门方向（西南偏西）
	var dir := Vector3(-48, 0, -18).normalized()
	var sn := _node_at(LED_C + Vector3(0, LED_H + 1.2, 0) + dir * 3.0, atan2(dir.x, dir.z))
	for sx in [-10.0, 0.0, 10.0]:
		FX.box(sn, Vector3(0.5, 6.0, 0.5), Vector3(sx, 3.0, -0.8), _m_silver)
	FX.box(sn, Vector3(28.0, 10.0, 0.8), Vector3(0, 10.5, -0.5), FX.mat(ArtStyle.sw("charcoal"), 0.5))
	FX.box(sn, Vector3(27.0, 9.0, 0.1), Vector3(0, 10.5, -0.05), _m_screen, false)
	for k in 28:
		var bm := _neon(Color.from_hsv(fmod(k * 0.07, 1.0), 0.7, 1.0))
		FX.sphere(sn, 0.16, Vector3(-13.8 + k * 1.02, 15.6, 0), bm, 6).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_screen_lbl = FX.label(sn, "", Vector3(0, 10.5, 0.05), 128, ArtStyle.sw("red"))
	_screen_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_screen_lbl.pixel_size = 0.012
	_screen_lbl.outline_size = 4
	# 地面金融大屏（看盘点）
	var gn := _node_at(Vector3(102, 0, -195.2))
	for sx in [-2.6, 2.6]:
		FX.box(gn, Vector3(0.25, 2.2, 0.25), Vector3(sx, 1.2, 0), _m_silver)
	FX.box(gn, Vector3(6.4, 3.6, 0.4), Vector3(0, 3.8, 0), FX.mat(ArtStyle.sw("charcoal"), 0.5))
	FX.box(gn, Vector3(6.0, 3.2, 0.05), Vector3(0, 3.8, 0.21), _m_screen, false)
	_board_lbl = FX.label(gn, "", Vector3(0, 3.8, 0.26), 64, ArtStyle.sw("red"))
	_board_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_board_lbl.pixel_size = 0.008
	_board_lbl.outline_size = 4
	FX.label(gn, "📈 星湾金融大屏", Vector3(0, 6.2, 0), 48, ArtStyle.sw("lamp_cool"))
	_solid(Vector3(102, 1.2, -195.2), Vector3(6.0, 2.4, 0.5))
	_update_screen()


func _build_plaza() -> void:
	var c := CENTER
	# 广场铺装 + 地面星环纹
	FX.box(_root, Vector3(34, 0.04, 32), Vector3(c.x, 0.12, c.z), FX.mat(ArtStyle.sw("stone"), 0.8), false)
	FX.cyl(_root, 10.5, 10.5, 0.01, Vector3(c.x, 0.145, c.z), FX.mat(ArtStyle.sw("mist"), 0.6), 40).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	FX.cyl(_root, 9.6, 9.6, 0.012, Vector3(c.x, 0.15, c.z), FX.mat(ArtStyle.sw("stone"), 0.8), 40).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 下沉广场：四周三级台阶看台（每边中间留 6m 入口）
	var step_mat := FX.mat(ArtStyle.sw("offwhite"), 0.7)
	var seat_mat := FX.mat(ArtStyle.sw("wood_light"), 0.8)
	for k in 3:
		var hgt := 0.2 * (k + 1)
		var off := k * 1.0 + 0.5
		for sgn in [-1, 1]:
			for half in [-1, 1]:
				# 南 / 北边（沿 x）
				var len_x := PLAZA_HX + 3.0 - 3.0
				var px := Vector3(c.x + half * (3.0 + len_x / 2), 0.1 + hgt / 2, c.z + sgn * (PLAZA_HZ + off))
				FX.box(_root, Vector3(len_x, hgt, 1.0), px, step_mat if k < 2 else seat_mat)
				_solid(px, Vector3(len_x, hgt, 1.0))
				# 东 / 西边（沿 z）
				var len_z := PLAZA_HZ + 3.0 - 3.0
				var pz := Vector3(c.x + sgn * (PLAZA_HX + off), 0.1 + hgt / 2, c.z + half * (3.0 + len_z / 2))
				FX.box(_root, Vector3(1.0, hgt, len_z), pz, step_mat if k < 2 else seat_mat)
				_solid(pz, Vector3(1.0, hgt, len_z))
	# 喷泉水池：石材池壁 + 满池水面 + 压顶环
	var pool := _node_at(c)
	FX.cyl(pool, POOL_R, POOL_R + 0.2, 0.5, Vector3(0, 0.37, 0), FX.mat(ArtStyle.sw("stone_dark"), 0.7), 40)
	var wc := ArtStyle.sw("water")
	wc.a = 0.82
	var wm := FX.mat(wc, 0.05, 0.0, 0.2)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	FX.cyl(pool, POOL_R - 0.45, POOL_R - 0.45, 0.04, Vector3(0, 0.64, 0), wm, 40)
	var cope := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = POOL_R - 0.5
	tor.outer_radius = POOL_R + 0.05
	tor.rings = 48
	tor.ring_segments = 6
	cope.mesh = tor
	cope.material_override = FX.mat(ArtStyle.sw("offwhite"), 0.5)
	cope.position = Vector3(0, 0.64, 0)
	cope.scale = Vector3(1, 0.4, 1)
	pool.add_child(cope)
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var cyl_shape := CylinderShape3D.new()
	cyl_shape.radius = POOL_R + 0.1
	cyl_shape.height = 0.9
	cs.shape = cyl_shape
	sb.add_child(cs)
	pool.add_child(sb)
	sb.position = Vector3(0, 0.45, 0)
	# 水柱：中心一束 + 环形 8 束
	var jc := ArtStyle.sw("water").lightened(0.6)
	jc.a = 0.55
	var jm := FX.mat(jc, 0.1, 0.3)
	jm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for k in 8:
		var a := TAU * k / 8.0
		var jn := Node3D.new()
		pool.add_child(jn)
		jn.position = Vector3(cos(a) * (POOL_R - 1.4), 0.66, sin(a) * (POOL_R - 1.4))
		jn.rotation = Vector3(0, -a, 0)
		var jet := FX.cyl(jn, 0.05, 0.1, 2.2, Vector3(0, 1.1, 0), jm, 6)
		jet.rotation.z = 0.35          # 向池心倾斜
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_jets.append(jn)
	# 不锈钢雕塑"星环"：底座 + 两道互扣圆环 + 金色星核
	FX.cyl(pool, 0.9, 1.2, 1.6, Vector3(0, 1.4, 0), FX.mat(ArtStyle.sw("graphite"), 0.4, 0.0, 0.4), 16)
	var chrome := FX.mat(ArtStyle.sw("chrome"), 0.05, 0.0, 1.0)
	_ring_outer = Node3D.new()
	pool.add_child(_ring_outer)
	_ring_outer.position = Vector3(0, 4.6, 0)
	var r1 := MeshInstance3D.new()
	var t1 := TorusMesh.new()
	t1.inner_radius = 2.2
	t1.outer_radius = 2.6
	t1.rings = 40
	t1.ring_segments = 10
	r1.mesh = t1
	r1.material_override = chrome
	r1.rotation.x = PI / 2
	_ring_outer.add_child(r1)
	_ring_inner = Node3D.new()
	_ring_outer.add_child(_ring_inner)
	var r2 := MeshInstance3D.new()
	var t2 := TorusMesh.new()
	t2.inner_radius = 1.5
	t2.outer_radius = 1.8
	t2.rings = 32
	t2.ring_segments = 10
	r2.mesh = t2
	r2.material_override = chrome
	r2.rotation.z = PI / 2
	_ring_inner.add_child(r2)
	FX.sphere(_ring_outer, 0.55, Vector3.ZERO, _neon(ArtStyle.sw("gold")), 14)
	FX.cyl(pool, 0.12, 0.12, 1.4, Vector3(0, 2.9, 0), chrome, 8)
	FX.label(pool, "✦ 星环", Vector3(0, 8.0, 0), 64, ArtStyle.sw("lamp_warm"))
	_omni(pool, Vector3(0, 2.0, 0), ArtStyle.sw("neon_cyan"), 16.0)
	# 广场四角路灯
	var pole := FX.mat(ArtStyle.sw("charcoal"), 0.4, 0.0, 0.5)
	var lamp := _neon(ArtStyle.sw("lamp_soft"))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var lp := Vector3(c.x + sx * 12.0, 0, c.z + sz * 11.0)
			FX.cyl(_root, 0.08, 0.12, 4.2, lp + Vector3(0, 2.2, 0), pole, 8)
			FX.box(_root, Vector3(0.9, 0.12, 0.3), lp + Vector3(0, 4.3, 0), pole)
			FX.sphere(_root, 0.22, lp + Vector3(0, 4.15, 0), lamp, 8)
	FX.label(_root, "星湾 CBD · 下沉广场", Vector3(c.x, 2.8, c.z + PLAZA_HZ + 3.6), 64, ArtStyle.sw("white"))


func _build_street() -> void:
	# ---- 地铁口 ----
	var mn := _node_at(Vector3(66, 0, -188))
	var wall := FX.mat(ArtStyle.sw("slate"), 0.6)
	for sx in [-2.3, 2.3]:
		FX.box(mn, Vector3(0.4, 1.2, 5.0), Vector3(sx, 0.7, 0), wall)
		FX.box(mn, Vector3(0.1, 1.6, 5.0), Vector3(sx, 2.1, 0), FX.mat(ArtStyle.sw("glass"), 0.05, 0.0, 0.5))
		_solid(Vector3(66 + sx, 1.5, -188), Vector3(0.4, 3.0, 5.0))
	FX.box(mn, Vector3(5.0, 3.2, 0.4), Vector3(0, 1.7, -2.5), wall)
	_solid(Vector3(66, 1.6, -190.5), Vector3(5.0, 3.2, 0.4))
	var roof := FX.box(mn, Vector3(5.4, 0.15, 5.8), Vector3(0, 3.25, 0), FX.mat(ArtStyle.sw("sky"), 0.1, 0.0, 0.5))
	roof.rotation.x = -0.1
	FX.box(mn, Vector3(5.6, 0.3, 0.3), Vector3(0, 3.0, 2.8), _m_silver)
	FX.box(mn, Vector3(4.2, 0.02, 4.6), Vector3(0, 0.115, 0), FX.mat(ArtStyle.sw("black"), 0.9), false)
	for k in 7:
		FX.box(mn, Vector3(4.2, 0.02, 0.1), Vector3(0, 0.13, 1.8 - k * 0.6), FX.mat(ArtStyle.sw("graphite"), 0.8), false)
	FX.box(mn, Vector3(4.6, 0.6, 0.15), Vector3(0, 3.7, 2.6), FX.mat(ArtStyle.sw("navy"), 0.5))
	FX.label(mn, "Ⓜ 地铁 · 星湾CBD站", Vector3(0, 3.7, 2.7), 56, ArtStyle.sw("white")).billboard = BaseMaterial3D.BILLBOARD_DISABLED
	FX.cyl(mn, 0.08, 0.08, 3.6, Vector3(3.2, 1.8, 2.4), _m_silver, 8)
	FX.box(mn, Vector3(0.9, 0.9, 0.15), Vector3(3.2, 4.0, 2.4), _neon(ArtStyle.sw("signal_red")))
	FX.label(mn, "M", Vector3(3.2, 4.0, 2.5), 72, ArtStyle.sw("white")).billboard = BaseMaterial3D.BILLBOARD_DISABLED
	FX.label(mn, "🏃 白领冲刺打卡", Vector3(0, 5.0, 2.0), 44, ArtStyle.sw("gold"))
	_omni(mn, Vector3(0, 2.6, 1.0), ArtStyle.sw("lamp_cool"), 8.0)

	# ---- 共享单车桩 ----
	var bn := _node_at(Vector3(48, 0, -186))
	FX.box(bn, Vector3(9.0, 0.12, 0.3), Vector3(0, 0.16, 0.95), FX.mat(ArtStyle.sw("graphite"), 0.6))
	var wheel_mesh := TorusMesh.new()
	wheel_mesh.inner_radius = 0.26
	wheel_mesh.outer_radius = 0.32
	wheel_mesh.rings = 16
	wheel_mesh.ring_segments = 6
	var tire := FX.mat(ArtStyle.sw("ink"), 0.8)
	var frame := FX.mat(ArtStyle.sw("yellow"), 0.5)
	var dock := FX.mat(ArtStyle.sw("mint"), 0.5)
	for k in 6:
		var b := Node3D.new()
		bn.add_child(b)
		b.position = Vector3(-3.75 + k * 1.5, 0.1, 0)
		for wz in [-0.5, 0.5]:
			var wh := MeshInstance3D.new()
			wh.mesh = wheel_mesh
			wh.material_override = tire
			wh.position = Vector3(0, 0.32, wz)
			wh.rotation.z = PI / 2
			b.add_child(wh)
		FX.box(b, Vector3(0.06, 0.06, 1.0), Vector3(0, 0.55, 0), frame).rotation.x = 0.15
		FX.box(b, Vector3(0.06, 0.5, 0.06), Vector3(0, 0.6, -0.3), frame)
		FX.box(b, Vector3(0.16, 0.06, 0.26), Vector3(0, 0.88, -0.32), tire)
		FX.box(b, Vector3(0.5, 0.05, 0.05), Vector3(0, 0.95, 0.45), tire)
		FX.box(b, Vector3(0.14, 0.8, 0.14), Vector3(0, 0.4, 0.95), dock)
	FX.label(bn, "🚲 共享单车 · 扫码即骑", Vector3(0, 2.0, 0.8), 44, ArtStyle.sw("mint"))

	# ---- 写字楼咖啡车 ----
	var cn := _node_at(Vector3(84, 0, -196.2))
	FX.box(cn, Vector3(2.4, 1.1, 1.2), Vector3(0, 0.75, 0), FX.mat(ArtStyle.sw("cocoa"), 0.6))
	FX.box(cn, Vector3(2.5, 0.08, 1.3), Vector3(0, 1.34, 0), FX.mat(ArtStyle.sw("wood_light"), 0.7))
	FX.box(cn, Vector3(0.6, 0.5, 0.4), Vector3(-0.6, 1.62, -0.2), _m_silver)          # 咖啡机
	for k in 3:
		FX.cyl(cn, 0.06, 0.05, 0.16, Vector3(0.3 + k * 0.22, 1.46, 0.3), FX.mat(ArtStyle.sw("white"), 0.5), 8)
	for sx in [-1.25, 1.25]:
		FX.cyl(cn, 0.3, 0.3, 0.12, Vector3(sx, 0.3, 0.62), tire, 10).rotation.x = PI / 2
	FX.cyl(cn, 0.04, 0.04, 2.2, Vector3(0.9, 2.2, -0.3), _m_silver, 6)
	FX.cyl(cn, 0.05, 1.5, 0.5, Vector3(0.9, 3.3, -0.3), FX.mat(ArtStyle.sw("cream"), 0.7), 10)
	FX.label(cn, "☕ 星湾咖啡 · 打工人续命站", Vector3(0, 2.4, 0.7), 44, ArtStyle.sw("lamp_warm"))
	_solid(Vector3(84, 0.75, -196.2), Vector3(2.4, 1.5, 1.2))

	# ---- 行道树（MultiMesh）----
	var trunks: Array = []
	var crowns_a: Array = []
	var crowns_b: Array = []
	var spots: Array = []
	var x := 34.0
	while x < 150.0:
		if absf(x - 66.0) > 5.0 and absf(x - 48.0) > 6.0 and absf(x - 84.0) > 3.0 and absf(x - 102.0) > 4.0:
			spots.append(Vector3(x, 0, -185.0))
		x += 9.0
	for zz in [-228.0, -220.0, -210.0, -202.0]:
		spots.append(Vector3(70.0, 0, zz))
		spots.append(Vector3(110.0, 0, zz))
	for p in spots:
		var pv: Vector3 = p
		var s := _rng.randf_range(0.85, 1.15)
		trunks.append(Transform3D(Basis.from_scale(Vector3(0.18, 2.4 * s, 0.18)), pv + Vector3(0, 0.1 + 1.2 * s, 0)))
		var cx := Transform3D(Basis.from_scale(Vector3(1.6, 1.9, 1.6) * s), pv + Vector3(0, 3.4 * s, 0))
		if _rng.randf() < 0.5:
			crowns_a.append(cx)
		else:
			crowns_b.append(cx)
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 10
	sph.rings = 6
	_mm(_root, _ucyl, FX.mat(ArtStyle.sw("wood_dark"), 0.9), trunks)
	if not crowns_a.is_empty():
		_mm(_root, sph, FX.mat(ArtStyle.sw("leaf"), 0.85), crowns_a)
	if not crowns_b.is_empty():
		_mm(_root, sph, FX.mat(ArtStyle.sw("sage"), 0.85), crowns_b)


## 白领路人：西装 + 衬衫领带 + 手持咖啡，沿广场椭圆环路走动
func _build_walkers() -> void:
	var suits := [ArtStyle.sw("charcoal"), ArtStyle.sw("navy"), ArtStyle.sw("graphite"), ArtStyle.sw("slate"), ArtStyle.sw("deep_navy")]
	var skins := [ArtStyle.sw("sand"), ArtStyle.sw("cream"), ArtStyle.sw("wheat")]
	var shirt := FX.mat(ArtStyle.sw("white"), 0.6)
	var hair := FX.mat(ArtStyle.sw("ink"), 0.8)
	var cup := FX.mat(ArtStyle.sw("paper"), 0.6)
	var lid := FX.mat(ArtStyle.sw("cocoa"), 0.6)
	var ties := [FX.mat(ArtStyle.sw("crimson"), 0.5), FX.mat(ArtStyle.sw("blue"), 0.5), FX.mat(ArtStyle.sw("gold"), 0.5)]
	for i in 10:
		var n := Node3D.new()
		_root.add_child(n)
		var sm := FX.mat(suits[i % suits.size()], 0.7)
		var legs: Array = []
		for lx in [-0.11, 0.11]:
			var hip := Node3D.new()
			n.add_child(hip)
			hip.position = Vector3(lx, 0.82, 0)
			FX.box(hip, Vector3(0.13, 0.7, 0.15), Vector3(0, -0.35, 0), sm)
			legs.append(hip)
		FX.box(n, Vector3(0.44, 0.62, 0.26), Vector3(0, 1.14, 0), sm)
		FX.box(n, Vector3(0.12, 0.4, 0.01), Vector3(0, 1.22, 0.135), shirt, false)
		FX.box(n, Vector3(0.05, 0.32, 0.012), Vector3(0, 1.2, 0.142), ties[i % ties.size()], false)
		FX.sphere(n, 0.17, Vector3(0, 1.63, 0), FX.mat(skins[i % skins.size()], 0.7), 10)
		FX.box(n, Vector3(0.3, 0.1, 0.3), Vector3(0, 1.77, -0.02), hair)
		FX.box(n, Vector3(0.1, 0.5, 0.12), Vector3(-0.27, 1.12, 0), sm).rotation.x = 0.1
		FX.box(n, Vector3(0.1, 0.12, 0.38), Vector3(0.27, 1.05, 0.12), sm)              # 端咖啡的右臂
		FX.cyl(n, 0.055, 0.045, 0.16, Vector3(0.27, 1.16, 0.32), cup, 8)
		FX.cyl(n, 0.06, 0.06, 0.03, Vector3(0.27, 1.255, 0.32), lid, 8)
		var dirn := 1.0 if i % 2 == 0 else -1.0
		_walkers.append({"node": n, "legs": legs, "th": TAU * i / 10.0 + _rng.randf() * 0.3,
			"rx": 9.2 + _rng.randf_range(-0.4, 0.8), "rz": 8.4 + _rng.randf_range(-0.4, 0.6),
			"spd": _rng.randf_range(1.0, 1.5) * dirn, "ph": _rng.randf() * TAU})


func _build_rush_marker() -> void:
	_mark = Node3D.new()
	_root.add_child(_mark)
	_mark.visible = false
	FX.cyl(_mark, 1.3, 1.3, 0.06, Vector3(0, 0.18, 0), FX.mat(ArtStyle.sw("gold"), 0.3, 2.5), 24).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pc := ArtStyle.sw("amber")
	pc.a = 0.35
	pm.albedo_color = pc
	FX.cyl(_mark, 0.9, 1.1, 30.0, Vector3(0, 15.2, 0), pm, 16).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(4.0, 4.0)
	halo.mesh = q
	halo.material_override = FX.glow_mat(ArtStyle.sw("gold"))
	halo.position = Vector3(0, 1.5, 0)
	_mark.add_child(halo)
	_mark_lbl = FX.label(_mark, "", Vector3(0, 3.6, 0), 56, ArtStyle.sw("gold"), false)
	_mark_lbl.no_depth_test = true


# ================================================================ 大屏 ====
func _fmt_index(v: float) -> String:
	var i := int(v)
	var frac := int(round((v - i) * 100.0))
	if frac >= 100:
		i += 1
		frac -= 100
	var s := str(i)
	if i >= 1000:
		s = str(i / 1000) + "," + ("%03d" % (i % 1000))
	return s + "." + ("%02d" % frac)


func _index_text() -> String:
	var up := _index_chg >= 0.0
	return "星湾指数 %s %s %+.2f%%" % [_fmt_index(_index), "▲" if up else "▼", _index_chg]


func _time_text() -> String:
	var env = main.get("env") if main else null
	var hf := fmod(Time.get_ticks_msec() / 60000.0, 24.0)
	if env and "hour" in env:
		hf = float(env.hour)
	var hh := int(hf) % 24
	var mm := int((hf - floor(hf)) * 60.0) % 60
	return "🕐 星湾时间 %02d:%02d" % [hh, mm]


func _update_screen() -> void:
	if _screen_lbl == null:
		return
	var up_col := ArtStyle.sw("red")
	var dn_col := ArtStyle.sw("green")
	match _screen_i:
		0:
			_screen_lbl.text = _index_text()
			_screen_lbl.modulate = up_col if _index_chg >= 0.0 else dn_col
		1:
			_screen_lbl.text = ADS[_rng.randi() % ADS.size()]
			_screen_lbl.modulate = ArtStyle.sw("lamp_warm")
		_:
			_screen_lbl.text = _time_text()
			_screen_lbl.modulate = ArtStyle.sw("neon_cyan")
	if _board_lbl:
		_board_lbl.text = _index_text() + "\n" + _time_text()
		_board_lbl.modulate = up_col if _index_chg >= 0.0 else dn_col


# ================================================================ 乘坐 ====
func _life():
	return main.get("life") if main else null


func _busy() -> bool:
	var sd = main.get_node_or_null("StoryDirector")
	var inv = main.get("invasion")
	if (sd and sd.has_method("active") and sd.active()) or (inv and inv.active):
		State.toast.emit("现在有更要紧的事……", "info")
		return true
	return false


func _start_skydeck() -> void:
	var life = _life()
	if life == null or life.player == null:
		return
	if _busy():
		return
	_ride = "skydeck"
	_ride_t = 0.0
	_glare_said = false
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 64.0
		_cam.far = 2000.0
		add_child(_cam)
	_cam.current = true
	life.player.visible = false
	life.player.set_physics_process(false)
	State.toast.emit("🛗 观光电梯启动，直达「星湾之巅」……（E 提前下来）", "info")
	var sfx = get_tree().get_first_node_in_group("sfx")
	if sfx and sfx.has_method("play_melody"):
		sfx.play_melody([0, 4, 7, 12, 16, 19, 24], 0.22)
	FX.sfx(self, "whoosh")
	_save["skydeck"] = int(_save.get("skydeck", 0)) + 1
	FX.write_json(SAVE, _save)
	FX.ping(main, "cbd_skydeck")
	FX.stamp_check(main)


func _end_ride() -> void:
	var life = _life()
	_ride = ""
	if _cab:
		_cab.position.y = 0.2
	if life and life.player:
		life.player.visible = true
		life.player.set_physics_process(true)
		life.player.place_safely(lobby_pos + Vector3(-2.5, 0.5, 0))
		life.player.make_current()
	State.toast.emit("🛗 叮——已回到地面，欢迎再来「星湾之巅」", "info")


func _update_skydeck(delta: float, t: float) -> void:
	_ride_t += delta
	var tower_top := TOWER_C + Vector3(0, DECK_Y, 0)
	if _ride_t < RISE_T:
		# 上升段：沿西立面玻璃电梯从地面升到观景层，俯看广场与城门
		var u := smoothstep(0.0, 1.0, _ride_t / RISE_T)
		var y := lerpf(1.8, DECK_Y, u)
		if _cab:
			_cab.position.y = y - 1.6
		var cp := Vector3(TOWER_C.x - TOWER_W / 2 - 0.9, y, TOWER_C.z)
		_cam.global_position = cp
		_cam.look_at(cp + Vector3(-60.0, -y * 0.45 - 2.0, 6.0 + sin(t * 0.3) * 4.0), Vector3.UP)
	else:
		# 环视段：观景层内 360° 慢转，视线朝外
		if not _glare_said:
			_glare_said = true
			State.toast.emit("☀️ 阳光打在玻璃幕墙上有点晃眼……眯起眼，整座星湾尽收眼底", "ok")
			FX.sfx(self, "cheer")
		var u2 := clampf((_ride_t - RISE_T) / ORBIT_T, 0.0, 1.0)
		var a := PI + TAU * u2
		var dir := Vector3(cos(a), 0, sin(a))
		var cp2 := tower_top + dir * 7.5
		_cam.global_position = cp2
		_cam.look_at(cp2 + dir * 100.0 + Vector3(0, -38.0, 0), Vector3.UP)
		if _ride_t >= RISE_T + ORBIT_T:
			_end_ride()


# ============================================================ 冲刺打卡 ====
func _start_rush() -> void:
	if _busy():
		return
	_rush = true
	_rush_t = 0.0
	_rush_i = 0
	_place_mark()
	State.toast.emit("🏃 白领冲刺打卡！45 秒内依次跑到 5 个发光打卡点（地铁口 E 放弃）", "info")
	FX.sfx(self, "whoosh")


func _place_mark() -> void:
	_mark.visible = true
	_mark.global_position = RUSH_POINTS[_rush_i]


func _stop_rush(msg: String, kind: String) -> void:
	_rush = false
	if _mark:
		_mark.visible = false
	if msg != "":
		State.toast.emit(msg, kind)


func _update_rush(delta: float, t: float) -> void:
	var p := FX.player(main)
	var life = _life()
	if p == null or (life and life.interior and life.interior.inside):
		_stop_rush("", "info")
		return
	_rush_t += delta
	var left := RUSH_LIMIT - _rush_t
	if left <= 0.0:
		_stop_rush("⏰ 打卡失败！考勤机冷冷地显示：迟到（%d/5）" % _rush_i, "warn")
		return
	_mark_lbl.text = "📍 打卡 %d/5 · 剩 %ds" % [_rush_i + 1, int(ceil(left))]
	_mark.position.y = 0.0
	_mark.rotation.y = t * 1.5
	var tgt: Vector3 = RUSH_POINTS[_rush_i]
	var pp := p.global_position
	if Vector2(pp.x - tgt.x, pp.z - tgt.z).length() < 2.0 and absf(pp.y - tgt.y) < 3.0:
		_rush_i += 1
		FX.sfx(self, "coin", 1.0 + _rush_i * 0.08)
		if _rush_i >= RUSH_POINTS.size():
			var tm := _rush_t
			var best := float(_save.get("rush_best", 0.0))
			var msg := "✅ 打卡成功！用时 %.1f 秒" % tm
			if best <= 0.0 or tm < best:
				_save["rush_best"] = tm
				FX.write_json(SAVE, _save)
				msg += " · 🏆 新纪录！"
			else:
				msg += "（最佳 %.1f 秒）" % best
			_stop_rush(msg, "ok")
			FX.sfx(self, "cheer")
			if p.get("avatar"):
				p.avatar.set_local_anim("cheer")
			FX.ping(main, "cbd_rush")
			FX.stamp_check(main)
		else:
			_place_mark()


# ================================================================ 交互 ====
func riding() -> bool:
	return _ride != ""


func try_interact() -> bool:
	if _ride != "":
		_end_ride()
		return true
	var life = _life()
	if life and life.interior and life.interior.inside:
		return false
	var p := FX.player(main)
	if p == null or not _built:
		return false
	var pp := p.global_position
	if _rush:
		if pp.distance_to(metro_pos) < 2.5:
			_stop_rush("🏃 放弃打卡……今天就算调休吧", "info")
			return true
		return false
	if pp.distance_to(lobby_pos) < 3.0:
		_start_skydeck()
		return true
	if pp.distance_to(coffee_pos) < 2.2:
		var cf: String = COFFEES[_rng.randi() % COFFEES.size()]
		State.toast.emit("☕ 一杯%s下肚，打工人的灵魂回来了" % cf, "ok")
		if p.get("avatar"):
			p.avatar.set_local_anim("drink")
		FX.sfx(self, "pop")
		_save["coffee"] = int(_save.get("coffee", 0)) + 1
		FX.write_json(SAVE, _save)
		FX.ping(main, "cbd_coffee")
		FX.stamp_check(main)
		return true
	if pp.distance_to(stock_pos) < 2.5:
		_index_chg = snappedf(_rng.randf_range(-3.5, 3.5), 0.01)
		if absf(_index_chg) < 0.05:
			_index_chg = 0.12
		_index = maxf(3000.0, minf(3999.0, _index * (1.0 + _index_chg / 100.0)))
		var joke: String
		if _index_chg >= 0.0:
			joke = "📈 星湾指数今日 %+.2f%%！%s" % [_index_chg, JOKES_UP[_rng.randi() % JOKES_UP.size()]]
		else:
			joke = "📉 星湾指数今日 %+.2f%%……%s" % [_index_chg, JOKES_DOWN[_rng.randi() % JOKES_DOWN.size()]]
		_screen_i = 0
		_screen_t = 0.0
		_update_screen()
		State.toast.emit(joke, "ok" if _index_chg >= 0.0 else "info")
		FX.sfx(self, "click")
		if p.get("avatar"):
			p.avatar.set_local_anim("read")
		FX.ping(main, "cbd_stock")
		FX.stamp_check(main)
		return true
	if pp.distance_to(metro_pos) < 2.5:
		_start_rush()
		return true
	return false


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	var t := Time.get_ticks_msec() / 1000.0
	if _ride == "skydeck":
		var lf = _life()
		if lf == null or lf.player == null:
			_ride = ""
		else:
			_update_skydeck(delta, t)
	if _rush:
		_update_rush(delta, t)
	var cp := FX.cam_pos(self)
	var near := cp.distance_to(CENTER) < 220.0 or _ride != "" or _rush
	_root.visible = near
	if not near:
		_label.visible = false
		return
	var env = main.get("env")
	var night: float = float(env.night) if env and "night" in env else 0.0
	# 夜间：亮窗 / 霓虹 / 灯光
	for wn in _win_nodes:
		(wn as Node3D).visible = night > 0.05
	_m_win_warm.emission_energy_multiplier = night * 2.4
	_m_win_cool.emission_energy_multiplier = night * 2.0
	for i in _neons.size():
		var m: StandardMaterial3D = _neons[i]
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 0.3 + night * (2.2 + 0.4 * sin(t * 2.0 + i * 0.7))
	for l in _lights:
		(l as OmniLight3D).light_energy = night * 1.8
	_m_screen.emission_energy_multiplier = 0.6 + night * 1.4
	# 航空障碍灯：1.5 秒一闪
	_m_red.emission_energy_multiplier = (4.0 if fmod(t, 1.5) < 0.35 else 0.15) * (0.5 + night * 0.8)
	# 星环雕塑缓慢旋转
	if _ring_outer:
		_ring_outer.rotation.y += delta * 0.3
		_ring_inner.rotation.x += delta * 0.45
	# 喷泉水柱起伏
	for i in _jets.size():
		var jn: Node3D = _jets[i]
		jn.scale = Vector3(1, 0.7 + 0.35 * sin(t * 2.2 + i * 0.8), 1)
	# 白领路人
	for w in _walkers:
		var spd: float = w["spd"]
		var rx: float = w["rx"]
		var rz: float = w["rz"]
		var th: float = float(w["th"]) + delta * spd / ((rx + rz) * 0.5)
		w["th"] = th
		var n: Node3D = w["node"]
		n.global_position = Vector3(CENTER.x + cos(th) * rx, 0.14, CENTER.z + sin(th) * rz)
		var vel := Vector3(-sin(th) * rx, 0, cos(th) * rz) * signf(spd)
		n.rotation.y = atan2(vel.x, vel.z)
		var sw := sin(t * 6.0 * absf(spd) + float(w["ph"])) * 0.45
		var legs: Array = w["legs"]
		(legs[0] as Node3D).rotation.x = sw
		(legs[1] as Node3D).rotation.x = -sw
	# 大屏轮播（4 秒一条）
	_screen_t += delta
	if _screen_t > 4.0:
		_screen_t = 0.0
		_screen_i = (_screen_i + 1) % 3
		if _screen_i == 0:
			var d := _rng.randf_range(-6.0, 7.0)
			_index = clampf(_index + d, 3000.0, 3999.0)
			_index_chg = clampf(_index_chg + d / 40.0, -9.9, 9.9)
		_update_screen()
	# 提示
	_label.visible = false
	var p := FX.player(main)
	if p and _ride == "":
		var pp := p.global_position
		var txt := ""
		var at := Vector3.ZERO
		if _rush:
			if pp.distance_to(metro_pos) < 2.5:
				txt = "🏃 E 放弃打卡"
				at = metro_pos
		elif pp.distance_to(lobby_pos) < 3.0:
			txt = "🛗 E 乘观光电梯上「星湾之巅」"
			at = lobby_pos
		elif pp.distance_to(coffee_pos) < 2.2:
			txt = "☕ E 买咖啡"
			at = coffee_pos
		elif pp.distance_to(stock_pos) < 2.5:
			txt = "📈 E 看盘"
			at = stock_pos
		elif pp.distance_to(metro_pos) < 2.5:
			var best := float(_save.get("rush_best", 0.0))
			txt = "🏃 E 白领冲刺打卡" + ("（最佳 %.1f 秒）" % best if best > 0.0 else "（45 秒）")
			at = metro_pos
		if txt != "":
			_label.text = txt
			_label.global_position = at + Vector3(0, 2.8, 0)
			_label.visible = true
