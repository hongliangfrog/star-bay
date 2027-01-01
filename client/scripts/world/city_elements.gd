extends Node3D
## v82 城市元素系统（§9.3 I6）：读 elements_v82.yaml 表（读不到回落 .gd 常量，以 .gd 为准），
## 按 4 种摆放规则（near / road / at / zone）生成 60 种城市元素实例；
## 64 米网格分块、相机 220 米外隐藏；solid → StaticBody3D layer1；同模型 ≥8 无交互无动画 → MultiMesh。
## 模型经 ModelCache.make("city_v82", model)，缺失时用 FX 画同尺寸占位简模。
## I7 已在文件后半追加：交互分发（kite / sit / atm / food）与动画（风筝飘动 / 风车叶片 / 大屏文字 / Glow 夜亮）。高架细化与机场跑道/起降属 I8。
## 注册：fx_util EXTRA_SYSTEMS / OUTDOOR_ONLY / E_CHAIN 由 I9 完成，节点名 CityElements。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")
const ALib := preload("res://scripts/world/asset_library.gd")
const Data := preload("res://scripts/world/city_elements_data.gd")
const Interact := preload("res://scripts/world/city_elements_interact.gd")   # v82：I7 交互分发拆出（超 800 行拆分）
const ZonesFx := preload("res://scripts/world/city_elements_zones.gd")       # v82：I8 跑道/引道区块增建拆出

const MODEL_DIR := "city_v82"          # v82：glb 目录 client/assets/models/city_v82/
const CHUNK := 64.0                    # v82：分块格边长（米）
const HIDE_DIST := 220.0               # v82：相机超过该距离隐藏整块
const MM_MIN := 8                      # v82：同模型实例数 ≥8 且可合批时用 MultiMesh
const ROAD_CAP := 64                   # v82：road 规则单模型上限（世界变大时兜底）
# v82：有动画的模型不合批（I7 逐实例驱动）
const NO_BATCH := ["kite_flying", "wind_turbine", "plaza_screen"]
# v82：占位简模的语义色板角色（ArtStyle PALETTE 真实 key，避免硬编码颜色）
const CAT_ROLE := {
	"休闲": "accent", "公园": "leaf", "广场": "pave", "美食街": "accent",
	"商业": "glass", "交通": "metal", "市政": "pave", "自然": "grass",
}
# v82：I7 广场大屏滚动字幕（每 4 秒换一条；交互常量 SIT_FK 在 city_elements_interact.gd）
const SCREEN_LINES := [
	"📺 星湾新闻：小吃街夜市全新升级，欢迎品尝",
	"🏦 星湾银行：ATM 全天服务，存取款免手续费",
	"🪁 本周末公园风筝节，全家一起来放风筝",
	"✈️ 星湾通用机场航班信息：今日晴，风缓",
	"🌃 夜间提醒：北环高架桥面照明已开启，减速慢行",
]

var main: Node
var _root: Node3D
var _built := false
var _lod_t := 0.0
var _rng := RandomNumberGenerator.new()
var _elements: Array = []
var _zones: Dictionary = {}
var _roads: Array = []                 # v82：{axis "v"/"h", c, hw, a, b}（State.map.roads 预计算）
var _taken: Array = []                 # v82：已占用点位（避免实例重叠）
var _chunks: Dictionary = {}           # chunk key -> Node3D
var _chunk_ctr: Dictionary = {}        # chunk key -> 块中心 Vector3（LOD 距离用）
var _interactables: Array = []         # v82：{id, interact, pos, node}，供 I7 的 try_interact
var _extra_block: Array = []           # v82：I8 跑道等游戏端增建体的排除矩形 {x0,z0,x1,z1}，摆放避让
var _mm_cache: Dictionary = {}         # v82：model -> 合批模板 Mesh（bake 一次）
var _anim_items: Array = []            # v82：I7 动画实例 {kind, node/label, ...}
var _glow_mats: Array = []             # v82：I7 各 glb 的 Glow 材质（夜间增亮）
var _interact                            # v82：I7 交互分发组件（city_elements_interact.gd）
var _zones_fx                            # v82：I8 区块增建组件（city_elements_zones.gd）


func setup(m: Node) -> void:
	main = m
	name = "CityElements"
	_rng.seed = 8212                   # v82：固定种子，摆放可复现
	_interact = Interact.new()         # v82：I7 交互组件（kite/sit/atm/food 分发）
	_interact.setup(self, m)
	_zones_fx = ZonesFx.new()          # v82：I8 区块组件（机场跑道 / 高架引道 / 跑道灯整齐化）
	_zones_fx.setup(self, m)
	_load_data()


# ================================================================ 读表 ====
func _load_data() -> void:
	# v82：参照 asset_library 的 content 读法（工程目录上级 content/）；
	# 读不到或解析不完整 → 回落 city_elements_data.gd 常量（设计 §9.3："以 .gd 常量为准"）
	_elements = []
	_zones = {}
	var base := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var p := base + "/content/city/elements_v82.yaml"
	if FileAccess.file_exists(p):
		var mode := ""
		for raw in FileAccess.get_file_as_string(p).split("\n"):
			var line := raw
			var h := line.find("#")
			if h >= 0:
				line = line.substr(0, h)
			var s := line.strip_edges()
			if s == "":
				continue
			if s == "elements:":
				mode = "e"
				continue
			if s == "zones:":
				mode = "z"
				continue
			if mode == "e" and s.begins_with("- {"):
				var d = ALib._value(s.substr(2))   # v82：复用极简 flow 解析（行内 {..}/[..]）
				if d is Dictionary and d.has("model"):
					_elements.append(d)
			elif mode == "z" and s.find(":") > 0:
				var c: int = s.find(":")
				var v = ALib._value(s.substr(c + 1))
				if v is Dictionary:
					_zones[s.substr(0, c).strip_edges()] = v
	if _elements.size() < Data.ELEMENTS.size() or _zones.is_empty():
		_elements = Data.ELEMENTS      # v82：以 .gd 为准
		_zones = Data.ZONES


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	# v82：懒构建（等世界数据就绪）+ 分块显隐（fun_park 范式）
	if not _built:
		if not State.ready_world or State.buildings.is_empty():
			return
		_built = true
		_build()
		return
	_tick_anim(delta)            # v82：I7 动画逐帧驱动（实例少，开销可忽略）
	_lod_t -= delta
	if _lod_t <= 0.0:
		_lod_t = 0.5
		_update_lod()


# ================================================================ 构建 ====
func _build() -> void:
	_collect_roads()
	_root = Node3D.new()
	_root.name = "CityElementsDecor"
	add_child(_root)
	# v82：I8 区块级增建（机场跑道 / 高架接地引道）——先建并登记跑道排除矩形，再展开元素清单，
	# 避免 terminal/客机随机摆到跑道上
	if _zones_fx != null:
		_zones_fx.build_extras()
	# 1) 摆放规划：4 种规则展开为实例列表
	var plan: Array = []
	for e in _elements:
		var ed: Dictionary = e
		var pl = ed.get("place", {})
		if not (pl is Dictionary):
			continue
		if pl.has("near"):
			_rule_near(ed, pl, plan)
		elif pl.has("road"):
			_rule_road(ed, pl, plan)
		elif pl.has("at"):
			_rule_at(ed, pl, plan)
		elif pl.has("zone"):
			_rule_zone(ed, pl, plan)
	# 1.2 修复：实心元素按实际占地（半径 = 最长水平边 / 2）检查门前通道，大件中心在外、占地伸进来的也挪掉
	plan = plan.filter(func(it): return not (bool(it["solid"]) and not it.has("deck") and _covers_door(it["pos"], maxf((it["size"] as Vector3).x, (it["size"] as Vector3).z) / 2.0)))
	if plan.is_empty():
		return
	# 2) 按模型分组：≥MM_MIN 且无交互无动画 → MultiMesh，其余逐实例
	var groups: Dictionary = {}
	for it in plan:
		var mk: String = it["model"]
		if not groups.has(mk):
			groups[mk] = []
		groups[mk].append(it)
	for model in groups:
		var items: Array = groups[model]
		var animatable: bool = model in NO_BATCH
		if items.size() >= MM_MIN and not animatable and not _any_interact(items):
			_build_multimesh(str(model), items)
		else:
			for it in items:
				_build_instance(it)


func _any_interact(items: Array) -> bool:
	for it in items:
		if str(it["interact"]) != "":
			return true
	return false


# ------------------------------------------------------------ 规则 1 near ----
func _rule_near(e: Dictionary, pl: Dictionary, plan: Array) -> void:
	# v82：在该 kind 建筑门口 6~12 米，避开道路/建筑/已放点；跨多栋轮转
	var kind := str(pl.get("near", ""))
	var count := int(pl.get("count", 1))
	var spots: Array = []
	for bid in State.buildings:
		var b: Dictionary = State.buildings[bid]
		if str(b.get("kind", "")) == kind:
			spots.append(b)
	if spots.is_empty() or count <= 0:
		return
	spots.sort_custom(func(a, b): return str(a.get("id", "")) < str(b.get("id", "")))
	for i in count:
		var b: Dictionary = spots[i % spots.size()]
		var bx := float(b.get("x", 0.0))
		var bz := float(b.get("z", 0.0))
		var dir := _face_dir(str(b.get("facing", "S")))
		var perp := Vector3(-dir.z, 0, dir.x)
		var half := float(b.get("d", 10)) / 2.0 if dir.z != 0.0 else float(b.get("w", 10)) / 2.0
		var pos := Vector3.ZERO
		var ok := false
		for _try in 6:
			# v82：门口外法线方向 6~12 米 + 侧向 ±3 米抖动；被占则重试
			var dist := half + _rng.randf_range(6.0, 12.0)
			var off := _rng.randf_range(-3.0, 3.0)
			pos = Vector3(bx + dir.x * dist + perp.x * off, 0, bz + dir.z * dist + perp.z * off)
			if not _blocked(pos):
				ok = true
				break
		if not ok:
			continue
		# v82：天上的风筝挂 3 米（飘动动画属 I7）
		var fly_y := 3.0 if str(e.get("model", "")) == "kite_flying" else 0.0
		plan.append(_mk_item(e, pos, _face_y(pos, Vector3(bx, 0, bz)), fly_y))


func _face_dir(f: String) -> Vector3:
	# v82：town.yaml 约定 facing = 门朝的路方向（N=-z, S=+z, E=+x, W=-x）
	match f:
		"N":
			return Vector3(0, 0, -1)
		"E":
			return Vector3(1, 0, 0)
		"W":
			return Vector3(-1, 0, 0)
		_:
			return Vector3(0, 0, 1)


func _face_y(from: Vector3, to: Vector3) -> float:
	# v82：模型正面 = Godot 局部 -Z（glTF -Z 约定）；返回让正面朝 to 的 rotation_y
	var d := to - from
	return atan2(-d.x, -d.z)


# ------------------------------------------------------------ 规则 2 road ----
func _rule_road(e: Dictionary, pl: Dictionary, plan: Array) -> void:
	# v82：沿道路两侧人行道每隔 every 米一个（两侧交替），跳过建筑与占用点
	var every := maxf(20.0, float(pl.get("every", 60.0)))
	var n := 0
	var idx := 0
	for r in _roads:
		var ro: Dictionary = r
		var a := float(ro["a"])
		var b := float(ro["b"])
		var t := a + every * 0.5
		while t <= b and n < ROAD_CAP:
			var side := 1.0 if idx % 2 == 0 else -1.0
			idx += 1
			var off: float = float(ro["hw"]) + 1.6
			var p := Vector3.ZERO
			var road_pt := Vector3.ZERO
			if str(ro["axis"]) == "v":
				p = Vector3(float(ro["c"]) + side * off, 0, t)
				road_pt = Vector3(float(ro["c"]), 0, t)
			else:
				p = Vector3(t, 0, float(ro["c"]) + side * off)
				road_pt = Vector3(t, 0, float(ro["c"]))
			t += every
			if _blocked(p):
				continue
			# v82：正面朝路（设施背对建筑）
			plan.append(_mk_item(e, p, _face_y(p, road_pt)))
			n += 1


func _collect_roads() -> void:
	# v82：State.map.roads = 服务器 all_roads()（town.yaml + metro 延长/新增，均含 width/span）
	_roads = []
	var rd = State.map.get("roads", {})
	if not (rd is Dictionary):
		return
	for side in ["vertical", "horizontal"]:
		var arr = rd.get(side, [])
		if not (arr is Array):
			continue
		for r in arr:
			if not (r is Dictionary):
				continue
			var sp = r.get("span", [])
			if not (sp is Array) or sp.size() < 2:
				continue
			var c := float(r.get("x", r.get("z", 0.0)))
			_roads.append({
				"axis": "v" if side == "vertical" else "h",
				"c": c,
				"hw": float(r.get("width", 9.0)) / 2.0,
				"a": minf(float(sp[0]), float(sp[1])),
				"b": maxf(float(sp[0]), float(sp[1])),
			})


# ------------------------------------------------------------- 规则 3 at ----
func _rule_at(e: Dictionary, pl: Dictionary, plan: Array) -> void:
	# v82：固定坐标 [x, z, 朝向度]（设计者定值，不做避让，只按世界边界收拢）
	var pts = pl.get("at", [])
	if not (pts is Array):
		return
	var hw := _world_half()
	for p in pts:
		if not (p is Array) or p.size() < 2:
			continue
		var x := clampf(float(p[0]), -hw, hw)
		var z := clampf(float(p[1]), -hw, hw)
		var rot := deg_to_rad(float(p[2])) if p.size() >= 3 else 0.0
		plan.append(_mk_item(e, Vector3(x, 0, z), rot))


# ------------------------------------------------------------ 规则 4 zone ----
func _rule_zone(e: Dictionary, pl: Dictionary, plan: Array) -> void:
	# v82：区块内均匀散布；path 型区块的高架三件套按 §9.3 结构化摆放
	var zn = _zones.get(str(pl.get("zone", "")))
	if not (zn is Dictionary):
		return
	var model := str(e.get("model", ""))
	var zd: Dictionary = zn
	if zd.has("path"):
		if model in ["viaduct_straight", "viaduct_pier", "viaduct_ramp"]:
			_rule_viaduct(e, pl, zd, plan)
		return
	var rect = zd.get("rect", [])
	if not (rect is Array) or rect.size() < 4:
		return
	if model == "runway_light" and _zones_fx != null:
		# v82：I8 跑道灯沿跑道两侧两排整齐化（§9.3 L684，委托 zones 组件）
		_zones_fx.place_runway_lights(e, pl, plan)
		return
	var count := int(pl.get("count", 1))
	var hw := _world_half()
	# v82：airport 西界 -420 超出 ±(size/2)（I1 ⚠a）→ 收拢进世界边界
	var x0 := clampf(minf(float(rect[0]), float(rect[2])), -hw, hw)
	var x1 := clampf(maxf(float(rect[0]), float(rect[2])), -hw, hw)
	var z0 := clampf(minf(float(rect[1]), float(rect[3])), -hw, hw)
	var z1 := clampf(maxf(float(rect[1]), float(rect[3])), -hw, hw)
	if x1 - x0 < 2.0 or z1 - z0 < 2.0:
		return
	var s = e.get("size", [1, 1, 1])
	var sw := 1.0
	var sd := 1.0
	if s is Array and s.size() >= 3:
		sw = float(s[0])
		sd = float(s[2])
	var min_gap: float = maxf(1.6, maxf(sw, sd) * 0.6 + 1.0)
	for _k in count:
		var pos := Vector3.ZERO
		var ok := false
		for _try in 10:
			pos = Vector3(_rng.randf_range(x0 + 1.0, x1 - 1.0), 0, _rng.randf_range(z0 + 1.0, z1 - 1.0))
			if not _blocked(pos, min_gap):
				ok = true
				break
		if not ok:
			continue
		plan.append(_mk_item(e, pos, _rng.randf_range(0.0, TAU)))


func _rule_viaduct(e: Dictionary, pl: Dictionary, zn: Dictionary, plan: Array) -> void:
	# v82：§9.3 L683 沿 path 每 20 米放 straight+pier、两端 ramp 接地；桥面碰撞 layer1（可走/开车，I8 验收）
	# 模型长边 20 米在 Godot 局部 Z（Blender y 长边 → export_yup），故 rotation_y = atan2(dir.x, dir.z) 使长边沿路
	var pts = zn.get("path", [])
	if not (pts is Array) or pts.size() < 2:
		return
	var a := Vector3(float(pts[0][0]), 0, float(pts[0][1]))
	var b := Vector3(float(pts[1][0]), 0, float(pts[1][1]))
	var seg := b - a
	var L := seg.length()
	if L < 20.0:
		return
	var dir := seg / L
	var rot := atan2(dir.x, dir.z)
	var h := float(zn.get("height", 9))
	var model := str(e.get("model", ""))
	if model == "viaduct_ramp":
		# v82：两端各一，高端朝桥（模型局部 -Z 端为高端）；匝道内置 8.3 米抬升与 3.44° 倾角
		var pa := a - dir * 10.0
		var pb := b + dir * 10.0
		var it1 := _mk_item(e, pa, atan2(-dir.x, -dir.z))
		it1["deck"] = {"size": Vector3(12, 0.5, 20.04), "y": 8.3, "tilt": 3.44}
		var it2 := _mk_item(e, pb, atan2(dir.x, dir.z))
		it2["deck"] = {"size": Vector3(12, 0.5, 20.04), "y": 8.3, "tilt": -3.44}
		plan.append(it1)
		plan.append(it2)
		return
	var count := mini(int(pl.get("count", 16)), int(L / 20.0))
	for i in count:
		var tt := (i + 0.5) * 20.0
		var p := a + dir * tt
		if model == "viaduct_straight":
			# v82：桥面板底面拾到 height=9（city_v82.py 直段注释约定）；碰撞只桥面薄板不吃全尺寸
			var it := _mk_item(e, p, rot, h)
			it["deck"] = {"size": Vector3(12, 0.5, 20), "y": 0.25}
			plan.append(it)
		else:
			# viaduct_pier：落地，横梁顶 9.2 正好托住桥面（I4 建模约定）
			plan.append(_mk_item(e, p, rot))


func _mk_item(e: Dictionary, pos: Vector3, rot: float, y := 0.0) -> Dictionary:
	# v82：规划条目统一结构；_taken 登记防重叠。size 异常（缺/非数组）回退 1×1×1，不报错
	var s = e.get("size", [1, 1, 1])
	if not (s is Array) or s.size() < 3:
		s = [1, 1, 1]
	var it := {
		"id": str(e.get("id", "")),
		"name": str(e.get("name", "")),   # v82：I7 toast 文案用中文名
		"model": str(e.get("model", "")),
		"cat": str(e.get("cat", "")),
		"size": Vector3(float(s[0]), float(s[1]), float(s[2])),
		"solid": bool(e.get("solid", false)),
		"interact": str(e.get("interact", "")),
		"pos": Vector3(pos.x, y, pos.z),
		"rot": rot,
	}
	_taken.append(Vector3(pos.x, 0, pos.z))
	return it


# ---------------------------------------------------------------- 避让 ----
func _world_half() -> float:
	# v82：世界半宽（metro 已把 map_size 扩到 720 → ±360），内缩 6 米摆放
	return maxf(120.0, float(State.map.get("size", 400)) / 2.0 - 6.0)


func _covers_door(p: Vector3, r: float) -> bool:
	for bid in State.buildings:
		var b: Dictionary = State.buildings[bid]
		var fv: Vector2 = {"N": Vector2(0, -1), "S": Vector2(0, 1), "E": Vector2(1, 0), "W": Vector2(-1, 0)}.get(str(b.get("facing", "S")), Vector2(0, 1))
		var door := Vector2(float(b.get("x", 0.0)) + fv.x * float(b.get("w", 0.0)) / 2.0, float(b.get("z", 0.0)) + fv.y * float(b.get("d", 0.0)) / 2.0)
		var rel := Vector2(p.x, p.z) - door
		if rel.dot(fv) > -1.0 - r and rel.dot(fv) < 12.0 + r and absf(rel.dot(Vector2(-fv.y, fv.x))) < 2.5 + r:
			return true
	return false


func _blocked(p: Vector3, min_gap := 1.6) -> bool:
	# v82：世界边界 / 已占用点 / 建筑占地 / 车行道 均视为不可放
	var hw := _world_half()
	if absf(p.x) > hw or absf(p.z) > hw:
		return true
	for t in _taken:
		var tp: Vector3 = t
		if tp.distance_to(p) < min_gap:
			return true
	for rb in _extra_block:
		# v82：I8 游戏端增建体（跑道）占地内不摆元素
		var rbd: Dictionary = rb
		if p.x > float(rbd["x0"]) and p.x < float(rbd["x1"]) and p.z > float(rbd["z0"]) and p.z < float(rbd["z1"]):
			return true
	for bid in State.buildings:
		var b: Dictionary = State.buildings[bid]
		# v82：建筑占地（外扩 0.8 米）内不可放
		var inx := absf(p.x - float(b.get("x", 0.0))) <= float(b.get("w", 0.0)) / 2.0 + 0.8
		var inz := absf(p.z - float(b.get("z", 0.0))) <= float(b.get("d", 0.0)) / 2.0 + 0.8
		if inx and inz:
			return true
		# 1.2 修复：门前留一条 5 米宽、12 米深的通道（走路试玩：晨曦公寓 / 银行 / 市政厅等 7 栋楼门口被摊位、雕塑挡住）
		var fv: Vector2 = {"N": Vector2(0, -1), "S": Vector2(0, 1), "E": Vector2(1, 0), "W": Vector2(-1, 0)}.get(str(b.get("facing", "S")), Vector2(0, 1))
		var door := Vector2(float(b.get("x", 0.0)) + fv.x * float(b.get("w", 0.0)) / 2.0, float(b.get("z", 0.0)) + fv.y * float(b.get("d", 0.0)) / 2.0)
		var rel := Vector2(p.x, p.z) - door
		var along := rel.dot(fv)
		var side := absf(rel.dot(Vector2(-fv.y, fv.x)))
		if along > -1.0 and along < 12.0 and side < 2.5:
			return true
	for r in _roads:
		var ro: Dictionary = r
		var lim: float = float(ro["hw"]) + 0.8
		if str(ro["axis"]) == "v":
			if absf(p.x - float(ro["c"])) < lim and p.z > float(ro["a"]) - 1.0 and p.z < float(ro["b"]) + 1.0:
				return true
		elif absf(p.z - float(ro["c"])) < lim and p.x > float(ro["a"]) - 1.0 and p.x < float(ro["b"]) + 1.0:
			return true
	return false


# ---------------------------------------------------------------- 分块 ----
func _chunk_node(p: Vector3) -> Node3D:
	# v82：64 米网格块；块内实例用相对坐标
	var cx := floori(p.x / CHUNK)
	var cz := floori(p.z / CHUNK)
	var key := "%d_%d" % [cx, cz]
	if not _chunks.has(key):
		var n := Node3D.new()
		n.name = "CEChunk" + key
		n.position = Vector3(cx * CHUNK, 0, cz * CHUNK)
		_root.add_child(n)
		_chunks[key] = n
		_chunk_ctr[key] = n.position + Vector3(CHUNK / 2.0, 0, CHUNK / 2.0)
	return _chunks[key]


func _update_lod() -> void:
	# v82：相机 220 米外的块隐藏（§9.3，按块中心距离判定）
	var cp := FX.cam_pos(self)
	for key in _chunks:
		var ctr: Vector3 = _chunk_ctr[key]
		var n: Node3D = _chunks[key]
		n.visible = cp.distance_to(ctr) <= HIDE_DIST
	# v82：I7 Glow 材质夜间增亮（season_decor 同款曲线；0.5 秒节奏足够）
	if not _glow_mats.is_empty():
		var env = main.get("env")
		var night: float = float(env.night) if env else 0.0
		for m in _glow_mats:
			(m as StandardMaterial3D).emission_energy_multiplier = 0.3 + night * 2.7


# ---------------------------------------------------------------- 实例 ----
func _build_instance(it: Dictionary) -> void:
	# v82：逐实例（有交互 / 有动画 / 数量不足合批线）
	var wp: Vector3 = it["pos"]
	var cn := _chunk_node(wp)
	var node := Node3D.new()
	cn.add_child(node)
	node.position = wp - cn.position     # v82：入树后再定位
	node.rotation.y = float(it["rot"])
	var inst = ModelCache.make(MODEL_DIR, str(it["model"]))
	if inst != null:
		node.add_child(inst)
		for gm in inst.get_meta("glow_mats", []):
			_glow_mats.append(gm)          # v82：I7 Glow 材质夜间增亮（§9.3 L682）
	else:
		_placeholder(node, it)
	_register_anim(node, it, inst != null)  # v82：I7 动画实例登记
	if bool(it["solid"]):
		if it.has("deck"):
			_add_deck_collision(node, it["deck"])
		else:
			_add_collision(node, it["size"])
	if str(it["interact"]) != "":
		# v82：可交互缓存（2.5 米分发 try_interact 属 I7）
		_interactables.append({"id": it["id"], "name": it["name"], "interact": it["interact"], "pos": wp, "node": node})


func _placeholder(parent: Node3D, it: Dictionary) -> void:
	# v82：模型缺失时按 size 画同尺寸占位简模（细长 → 圆柱，其余 → 盒）
	var s: Vector3 = it["size"]
	var m := ArtStyle.mat(str(CAT_ROLE.get(str(it["cat"]), "pave")), hash(str(it["model"])))
	var w := s.x
	var d := s.z
	if str(it["model"]).begins_with("viaduct"):
		w = s.z
		d = s.x                     # v82：高架表 size 的 20 米为长边；模型局部长边在 z
	if s.x <= 1.0 and s.z <= 1.0 and s.y >= 2.0:
		FX.cyl(parent, s.x * 0.4, s.x * 0.5, s.y, Vector3(0, s.y / 2.0, 0), m, 8)
	else:
		FX.box(parent, Vector3(w, s.y, d), Vector3(0, s.y / 2.0, 0), m)


func _add_collision(node: Node3D, size: Vector3) -> void:
	# v82：solid → StaticBody3D layer1 + BoxShape（尺寸取表，底面对齐）
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	node.add_child(sb)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	sb.add_child(cs)
	cs.position = Vector3(0, size.y / 2.0, 0)


func _add_deck_collision(node: Node3D, deck: Dictionary) -> void:
	# v82：高架碰撞只桥面薄板（§9.3"桥面带碰撞可走车"），全尺寸立方体会挡住上桥
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	node.add_child(sb)
	sb.position = Vector3(0, float(deck.get("y", 0.25)), 0)
	if deck.has("tilt"):
		sb.rotation_degrees.x = float(deck["tilt"])   # v82：匝道 6%≈3.44°；坡向反了留 I8 实机修正
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	var dsz: Vector3 = deck["size"]
	sh.size = dsz
	cs.shape = sh
	sb.add_child(cs)


# ---------------------------------------------------------------- 合批 ----
func _build_multimesh(model: String, items: Array) -> void:
	# v82：同模型 ≥8 且无交互无动画 → 按块 MultiMesh；solid 仍逐实例不可见碰撞
	var mesh := _batch_mesh(model, items[0])
	if mesh == null:
		for it in items:
			_build_instance(it)        # v82：模板烘焙失败回退逐实例
		return
	var byc: Dictionary = {}
	for it in items:
		var wp: Vector3 = it["pos"]
		var key := "%d_%d" % [floori(wp.x / CHUNK), floori(wp.z / CHUNK)]
		if not byc.has(key):
			byc[key] = []
		byc[key].append(it)
	for key in byc:
		var g: Array = byc[key]
		var first: Dictionary = g[0]
		var cn := _chunk_node(first["pos"])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = g.size()
		for i in g.size():
			var it: Dictionary = g[i]
			var wp: Vector3 = it["pos"]
			var rel: Vector3 = wp - cn.position   # v82：烘焙网格底面已在原点（glb 对齐 z=0 / 占位简模同）
			var b := Basis(Vector3.UP, float(it["rot"]))   # v82：同 town_builder.gd 合批惯用写法
			mm.set_instance_transform(i, Transform3D(b, rel))
			if bool(it["solid"]):
				_add_mm_collision(cn, it, rel)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		cn.add_child(mmi)


func _add_mm_collision(cn: Node3D, it: Dictionary, rel: Vector3) -> void:
	# v82：合批实例的碰撞独立成不可见 StaticBody
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	cn.add_child(sb)
	sb.position = rel
	if it.has("deck"):
		var deck: Dictionary = it["deck"]
		sb.position.y += float(deck.get("y", 0.25))
		if deck.has("tilt"):
			sb.rotation_degrees.x = float(deck["tilt"])
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	var ssz: Vector3 = it["size"]
	if it.has("deck"):
		var dsz: Vector3 = (it["deck"] as Dictionary)["size"]
		sh.size = dsz
	else:
		sh.size = ssz
	cs.shape = sh
	sb.add_child(cs)
	cs.position = Vector3.ZERO if it.has("deck") else Vector3(0, ssz.y / 2.0, 0)


func _batch_mesh(model: String, it: Dictionary) -> Mesh:
	# v82：合批模板：glb 优先烘焙为单一多表面 ArrayMesh；缺模型用占位简模同样烘焙（底面在原点）
	if _mm_cache.has(model):
		return _mm_cache[model]
	var root := Node3D.new()
	var inst = ModelCache.make(MODEL_DIR, model)
	if inst != null:
		root.add_child(inst)
		for gm in inst.get_meta("glow_mats", []):
			_glow_mats.append(gm)          # v82：I7 合批模板的 Glow 材质也夜间增亮
	else:
		_placeholder(root, it)
	var mesh := _bake(root)
	root.free()                        # v82：孤儿节点即时释放（不在树中，queue_free 不会触发）
	_mm_cache[model] = mesh
	return mesh


func _bake(root: Node3D) -> Mesh:
	# v82：把 root 下所有 MeshInstance3D 的表面（应用局部变换）合并为一个 ArrayMesh，供 MultiMesh
	var am := ArrayMesh.new()
	for c in root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		# v82：占位简模是 PrimitiveMesh；4.7 其公开 API 有 surface_get_arrays 但无 surface_get_primitive_type
		#   （仅私有 _ 版本）。占位图元与 glTF 烘焙面全部为三角形，类型检查只对 ArrayMesh 做。
		var amq := mi.mesh as ArrayMesh
		var x := _rel_xform(mi, root)
		for s in mi.mesh.get_surface_count():
			if amq != null and amq.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr: Array = mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[ArrayMesh.ARRAY_VERTEX]
			if verts.size() == 0:
				continue
			for i in verts.size():
				verts[i] = x * verts[i]
			arr[ArrayMesh.ARRAY_VERTEX] = verts
			var norms: PackedVector3Array = arr[ArrayMesh.ARRAY_NORMAL]
			if norms.size() == verts.size():
				for i in norms.size():
					norms[i] = (x.basis * norms[i]).normalized()
				arr[ArrayMesh.ARRAY_NORMAL] = norms
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var si := am.get_surface_count() - 1
			var mt = mi.mesh.surface_get_material(s)
			if mt == null:
				mt = mi.material_override   # v82：占位简模材质走 material_override
			if mt != null:
				am.surface_set_material(si, mt)
	if am.get_surface_count() == 0:
		return null
	return am


func _rel_xform(n: Node3D, upto: Node) -> Transform3D:
	# v82：累加从 n 到 upto（不含）的局部变换（模板未入树，用局部坐标）
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != upto:
		var c3 := cur as Node3D
		if c3 == null:
			break
		t = c3.transform * t
		cur = cur.get_parent()
	return t


# ============================================================ I7 动画登记 ====
func _register_anim(node: Node3D, it: Dictionary, has_glb: bool) -> void:
	# v82：§9.3 L682 动画——风筝飘动 / 风机叶片 / 大屏文字（均逐实例，NO_BATCH 保证未合批）
	var mdl := str(it["model"])
	if mdl == "kite_flying":
		_anim_items.append({"kind": "kite", "node": node, "base": node.position, "ph": _rng.randf() * TAU})
	elif mdl == "wind_turbine":
		var bl := node.find_child("turbine_blades", true, false) as Node3D
		if bl == null and not has_glb:
			bl = _placeholder_blades(node)   # v82：占位风机自造三叶转子
		_anim_items.append({"kind": "turbine", "node": node, "blades": bl})
	elif mdl == "plaza_screen":
		_anim_items.append({"kind": "screen", "label": _add_screen_label(node), "idx": 0, "next": 0.0})


func _placeholder_blades(node: Node3D) -> Node3D:
	# v82：缺模型时的风机转子：塔顶前侧三叶，绕自身局部 Z（机头朝 -Z）旋转
	var r := Node3D.new()
	r.name = "V82Blades"
	node.add_child(r)
	r.position = Vector3(0, 27.0, 0.8)
	var m := ArtStyle.mat("metal")
	for i in 3:
		var a := TAU * float(i) / 3.0
		var b := FX.box(r, Vector3(0.25, 5.6, 0.08), Vector3(-sin(a) * 2.8, cos(a) * 2.8, 0), m, false)
		b.rotation.z = a
	return r


func _add_screen_label(node: Node3D) -> Label3D:
	# v82：大屏面板文字（正面局部 -Z 前 0.5 米）；滚动由 _tick_anim 驱动
	var l := FX.label(node, str(SCREEN_LINES[0]), Vector3(0, 2.0, -0.5), 48, ArtStyle.sw("gold"), false)
	l.pixel_size = 0.006
	return l


func _tick_anim(delta: float) -> void:
	# v82：I7 逐帧动画 + 坐姿标志同步（自动起身由 player_controller 内置）
	var t := Time.get_ticks_msec() / 1000.0
	if _interact != null:
		_interact.sync_lock()          # v82：setup 前不入树（EXTRA_SYSTEMS 先 setup），此判空为双保险
	for a in _anim_items:
		match str(a["kind"]):
			"kite":
				# v82：飘动（参照 kites.gd _sway 的正弦风格，幅度小一档）
				var n: Node3D = a["node"]
				var ph: float = a["ph"]
				var base: Vector3 = a["base"]
				n.position = base + Vector3(sin(t * 0.5 + ph) * 0.6, sin(t * 0.8 + ph) * 0.35, cos(t * 0.4 + ph) * 0.5)
				n.rotation = Vector3(sin(t * 1.3 + ph) * 0.15, t * 0.2 + ph, sin(t * 1.9 + ph) * 0.2)
			"turbine":
				var bl: Node3D = a["blades"]
				if bl != null:
					var w := float(State.weather.get("wind", 0.2))
					bl.rotate_object_local(Vector3(0, 0, -1), (0.5 + w * 1.5) * delta)   # v82：风速驱动；轴留 I8 实机校正
			"screen":
				var l: Label3D = a["label"]
				if t >= float(a["next"]):
					a["next"] = t + 4.0
					a["idx"] = (int(a["idx"]) + 1) % SCREEN_LINES.size()
					l.text = str(SCREEN_LINES[int(a["idx"])])


# ============================================================ I7 交互分发 ====
func try_interact() -> bool:
	# v82：§9.3 L681 交互分发实现在 city_elements_interact.gd（超 800 行拆分）；I9 的 E_CHAIN 调本入口
	if _interact == null:
		return false
	return _interact.try_interact()
