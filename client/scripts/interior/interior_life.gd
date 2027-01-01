extends Node
## 室内生活（v24）：让室内的人"在过日子"，而不是摆拍。
##   · 寻路：AStarGrid2D（0.5 米一格），家具占地 + 墙 = 障碍，走路不再穿桌椅
##   · 点位：从家具推出"工位 / 座位 / 货架前 / 柜台前 / 床 / 诊疗床 / 讲台 / 器械"等点位
##   · 角色日常（每类一个小状态机）：
##       staff   店员：守工位 → 去制作点（冒蒸汽）→ 回工位；或补货 / 收桌 / 巡场
##       guest   顾客：进门 → 柜台排队点单 → 找座 → 吃喝聊天看书 → 留下碗碟 → 离开；零售：逛 2~4 个货架 → 结账 → 离开
##       worker  员工：工位打字 → 起身去打印 / 接水 / 找同事讨论 → 回工位
##       student 学生：上课时段坐着听讲、举手；课间离座聊天
##       patient 病人：候诊 → 叫号 → 走到诊疗床 → 回去 / 离开
##       kid     小朋友：在玩具 / 滑梯 / 积木之间跑来跑去
##   · 客流：按业态 × 时段的曲线维持顾客数，走的人从门口离开，新客从门口进来
##   · 环境反馈：制作 → 蒸汽；离座 → 桌上留碗碟（店员来收）；结账 → 提示音；进出门 → 门铃
##   · 对话中：被聊天的人暂停日常（meta "busy"）
## 性能：每人一帧只做一次状态推进；寻路结果缓存；同屏人数 ≤ 18。

const F := preload("res://scripts/interior/furniture.gd")
const Character := preload("res://scripts/world/character.gd")          # v82：取 SEAT_ANIMS 判定坐类动作
const SeatHeights := preload("res://scripts/interior/seat_heights.gd") # v82：座面 / 床面高度换算
const CELL := 0.5
const MAX_PEOPLE := 18
const WALK_SPEED := 1.25

## 业态 → 客流曲线 [[开始小时, 结束小时, 目标顾客数], ...]
const FLOW := {
	"cafe": [[7, 10, 6], [10, 14, 4], [14, 17, 5], [17, 21, 3]],
	"milk_tea": [[11, 14, 4], [14, 18, 5], [18, 22, 4]],
	"restaurant": [[11, 13.5, 8], [13.5, 17, 2], [17, 20.5, 9], [20.5, 22, 3]],
	"bar": [[18, 20, 3], [20, 24, 7], [0, 2, 4]],
	"supermarket": [[8, 12, 4], [12, 17, 3], [17, 21, 7]],
	"convenience": [[6, 9, 3], [9, 22, 2], [22, 24, 1]],
	"market": [[6, 10, 7], [10, 17, 3]],
	"boutique": [[10, 18, 3], [18, 21, 4]],
	"pharmacy": [[8, 20, 2]],
	"bank": [[9, 12, 5], [12, 17, 3]],
	"barber": [[9, 20, 2]],
	"clinic": [[8, 12, 4], [12, 18, 3]],
	"hospital": [[8, 12, 6], [12, 18, 4], [18, 24, 2]],
	"library": [[9, 12, 4], [12, 20, 6]],
	"gym": [[6, 9, 5], [9, 17, 2], [17, 22, 7]],
	"community": [[8, 11, 4], [14, 20, 5]],
	"express": [[9, 20, 2]],
	"car_dealer": [[10, 19, 2]],
	"robot_cafe": [[8, 21, 5]],
	"theater": [[14, 23, 6]],
}
## 业态 → 顾客行为模板
const GUEST_KIND := {
	"cafe": "dine", "milk_tea": "takeaway", "restaurant": "dine", "bar": "dine", "robot_cafe": "dine",
	"supermarket": "shop", "convenience": "shop", "market": "shop", "boutique": "shop", "pharmacy": "counter",
	"bank": "queue", "clinic": "patient", "hospital": "patient", "barber": "queue", "express": "counter",
	"library": "read", "gym": "train", "community": "hang", "car_dealer": "browse", "theater": "watch",
}
## 家具 → 点位类型
const SEAT := ["chair", "stool", "sofa", "bench", "bean_bag", "pod_seat"]
const WORK := {"counter": "counter", "cashier": "cashier", "reception": "counter", "bar": "counter", "espresso": "make", "stove": "make",
	"sink": "make", "grinder": "make", "oden": "make", "desk": "desk", "school_desk": "desk", "podium": "podium", "shelf": "shelf",
	"freezer": "shelf", "produce": "shelf", "rack": "shelf", "medicine_cabinet": "shelf", "bookshelf": "books", "magazine_rack": "books",
	"treadmill": "gear", "dumbbells": "gear", "yoga_mats": "gear", "exam_bed": "bed", "bed": "bed", "barber_chair": "chair_svc",
	"printer": "utility", "water_cooler": "utility", "water_heater": "utility", "tea_station": "utility", "blocks": "play", "slide": "play",
	"toy_box": "play", "easel": "play", "car_display": "display", "mannequin": "shelf", "atm": "utility", "locker": "utility",
	"holo_table": "desk", "robot_bench": "make", "grow_rack": "shelf", "control_desk": "desk", "server_rack": "utility", "chess": "play",
	"pingpong": "gear", "piano": "play", "table": "table", "table_round": "table", "meeting_table": "table", "coffee_table": "table"}

var room_root: Node3D           # 室内根节点（interior_manager._root）
var kind := ""
var w := 14.0
var d := 10.0
var grid: AStarGrid2D
var spots: Dictionary = {}      # 类型 → [{pos: Vector3(本地), face: float, node, taken: 人}]
var people: Array = []          # 受控的人（Character 节点）
var _spawn_npc: Callable        # (role, lp, rot, anim) -> Character
var _chime: Callable
var _flow_t := 0.0
var _rng := RandomNumberGenerator.new()
var _dirty_tables: Array = []   # 需要收拾的桌子节点


func setup(root: Node3D, k: String, width: float, depth: float, placed: Array, spawn_npc: Callable, chime: Callable, seed_: int) -> void:
	room_root = root
	kind = k
	w = width
	d = depth
	_spawn_npc = spawn_npc
	_chime = chime
	_rng.seed = seed_
	_build_grid(placed)
	_build_spots(placed)


# ================================================================ 寻路 ====
func _cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int((p.x + w / 2.0) / CELL), 0, grid.region.size.x - 1), clampi(int((p.z + d / 2.0) / CELL), 0, grid.region.size.y - 1))


func _pos(c: Vector2i) -> Vector3:
	return Vector3(-w / 2.0 + (c.x + 0.5) * CELL, 0, -d / 2.0 + (c.y + 0.5) * CELL)


func _build_grid(placed: Array) -> void:
	grid = AStarGrid2D.new()
	grid.region = Rect2i(0, 0, int(ceil(w / CELL)), int(ceil(d / CELL)))
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	# 墙：最外一圈（前墙门洞除外）
	for x in grid.region.size.x:
		grid.set_point_solid(Vector2i(x, 0), true)
		var door := absf(_pos(Vector2i(x, 0)).x) < 1.1
		if not door:
			grid.set_point_solid(Vector2i(x, grid.region.size.y - 1), true)
	for y in grid.region.size.y:
		grid.set_point_solid(Vector2i(0, y), true)
		grid.set_point_solid(Vector2i(grid.region.size.x - 1, y), true)
	# 家具：按旋转后的占地包围盒标记（座椅类不挡——人要走到上面去坐）
	for p in placed:
		var fk := str(p["fk"])
		if fk in SEAT or fk in ["rug", "painting", "pendant", "banner", "plant", "lamp", "mirror", "whiteboard", "blackboard", "menu_board",
				"screen", "flag", "ticket_screen", "desk_lamp", "yoga_mats", "floor_cushion"]:
			continue
		var nd: Node3D = p["node"]
		var fp: Vector3 = F.footprint(fk, p.get("opts", {}))
		var rot := nd.rotation.y
		var ex := absf(cos(rot)) * fp.x / 2.0 + absf(sin(rot)) * fp.z / 2.0
		var ez := absf(sin(rot)) * fp.x / 2.0 + absf(cos(rot)) * fp.z / 2.0
		var c0 := _cell(nd.position - Vector3(ex - 0.05, 0, ez - 0.05))
		var c1 := _cell(nd.position + Vector3(ex - 0.05, 0, ez - 0.05))
		for x in range(c0.x, c1.x + 1):
			for y in range(c0.y, c1.y + 1):
				grid.set_point_solid(Vector2i(x, y), true)


## 返回本地坐标路径（首点为起点附近）；到不了时返回 [终点]（直线走过去，至少不会卡死）
func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var a := _free_near(_cell(from))
	var b := _free_near(_cell(to))
	var out := PackedVector3Array()
	if a == Vector2i(-1, -1) or b == Vector2i(-1, -1):
		out.append(to)
		return out
	var ids := grid.get_id_path(a, b, true)
	# 路径平滑：只保留转角
	var prev_dir := Vector2i.ZERO
	for i in ids.size():
		if i == 0:
			continue
		var dir := ids[i] - ids[i - 1]
		if i == ids.size() - 1 or dir != prev_dir:
			out.append(_pos(ids[i - 1]) if i < ids.size() - 1 else to)
		prev_dir = dir
	if out.is_empty():
		out.append(to)
	return out


func _free_near(c: Vector2i) -> Vector2i:
	if not grid.is_point_solid(c):
		return c
	for r in range(1, 4):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var q := c + Vector2i(dx, dy)
				if grid.is_in_boundsv(q) and not grid.is_point_solid(q):
					return q
	return Vector2i(-1, -1)


# ================================================================ 点位 ====
func _build_spots(placed: Array) -> void:
	spots.clear()
	for p in placed:
		var fk := str(p["fk"])
		var nd: Node3D = p["node"]
		var fp: Vector3 = F.footprint(fk, p.get("opts", {}))
		var fwd := Vector3(sin(nd.rotation.y), 0, cos(nd.rotation.y))       # 家具"正面朝门口 +Z"方向（旋转 0 时朝 +Z）
		if fk in SEAT:
			_add("seat", nd.position, nd.rotation.y + PI, nd)
			continue
		var t: String = WORK.get(fk, "")
		if t == "":
			continue
		match t:
			"counter", "cashier":
				# 员工站在柜台后（-fwd），顾客站在柜台前（+fwd）
				_add("staff_" + t, nd.position - fwd * (fp.z / 2.0 + 0.45), nd.rotation.y, nd)
				_add("front_" + t, nd.position + fwd * (fp.z / 2.0 + 0.5), nd.rotation.y + PI, nd)
			"make":
				_add("make", nd.position + fwd * (fp.z / 2.0 + 0.4), nd.rotation.y + PI, nd)
			"desk":
				_add("desk", nd.position - fwd * (fp.z / 2.0 + 0.35), nd.rotation.y, nd)
			"table":
				_add("table", nd.position, 0.0, nd)
			_:
				_add(t, nd.position + fwd * (fp.z / 2.0 + 0.5), nd.rotation.y + PI, nd)
	# 门口 / 排队点
	_add("door", Vector3(0, 0, d / 2.0 - 0.6), PI, null)
	_add("door_out", Vector3(0, 0, d / 2.0 + 0.4), 0.0, null)


func _add(t: String, pos: Vector3, face: float, node: Node3D) -> void:
	if not spots.has(t):
		spots[t] = []
	(spots[t] as Array).append({"pos": Vector3(pos.x, 0, pos.z), "face": face, "node": node, "taken": null})


## 取一个空闲点位（near：优先离某点近的）
func take(t: String, who: Node, near := Vector3.INF) -> Dictionary:
	var arr: Array = spots.get(t, [])
	var best: Dictionary = {}
	var bd := 1e9
	for s in arr:
		if s["taken"] != null and is_instance_valid(s["taken"]) and s["taken"] != who:
			continue
		var dd := 0.0 if near == Vector3.INF else near.distance_to(s["pos"])
		dd += _rng.randf() * 1.5
		if dd < bd:
			bd = dd
			best = s
	if not best.is_empty():
		best["taken"] = who
	return best


func release(who: Node) -> void:
	for t in spots:
		for s in spots[t]:
			if s["taken"] == who:
				s["taken"] = null


# ================================================================ 人 ====
## 接管一个已生成的装饰 NPC：role、初始动画
func adopt(c: Node3D, role: String) -> void:
	if people.size() >= MAX_PEOPLE:
		return
	c.set_meta("life_role", role)
	c.set_meta("life_state", "init")
	c.set_meta("life_t", _rng.randf_range(0.5, 4.0))
	people.append(c)
	# 已经坐在座位上的顾客：占住最近的座位
	var s := take("seat", c, c.position)
	if not s.is_empty() and s["pos"].distance_to(c.position) < 1.2 and role in ["guest", "student", "patient"]:
		c.set_meta("spot", s)
		c.set_meta("life_state", "seated")
		_seat_at(c, s)   # v82：占到座位——按座面高度抬升、后退贴合椅背、朝向对齐（§4.2-3）
	else:
		release(c)
		# v82：没占到座位但初始动作是坐类 → 不允许空坐，改成站姿（kid → cheer）
		if str(c.get_meta("anim0", "idle")) in Character.SEAT_ANIMS:
			c.set_local_anim("cheer" if role == "kid" else "idle")
	# 员工默认占工位
	if role == "staff":
		var ws := take("staff_counter", c, c.position)
		if ws.is_empty():
			ws = take("staff_cashier", c, c.position)
		if not ws.is_empty():
			c.set_meta("home_spot", ws)
	if role == "worker":
		var ds := take("desk", c, c.position)
		if not ds.is_empty():
			c.set_meta("home_spot", ds)


func _walk_to(c: Node3D, to: Vector3, then_state: String, then_anim := "idle", face := INF) -> void:
	c.set_meta("path", path(c.position, to))
	c.set_meta("path_i", 0)
	c.set_meta("life_state", "walk")
	c.set_meta("after", then_state)
	c.set_meta("after_anim", then_anim)
	c.set_meta("after_face", face)
	c.set_local_anim("walk" if c.get("held_kind") not in ["tray", "plate", "parcel"] else "carry_tray")


func _process(delta: float) -> void:
	if room_root == null or not is_instance_valid(room_root):
		return
	var h := State.hour_f()
	for c in people.duplicate():
		if not is_instance_valid(c):
			people.erase(c)
			continue
		if c.get_meta("busy", false):
			continue                # 正在和玩家聊天 / 端餐（interior_manager 控制）
		_step(c, delta, h)
	# 客流：每 3 秒按曲线补人 / 送走
	_flow_t -= delta
	if _flow_t <= 0.0:
		_flow_t = 3.0
		_flow(h)


func _step(c: Node3D, delta: float, h: float) -> void:
	var st := str(c.get_meta("life_state", "init"))
	if st == "walk":
		_move(c, delta)
		return
	var t := float(c.get_meta("life_t", 0.0)) - delta
	c.set_meta("life_t", t)
	if t > 0.0:
		return
	var role := str(c.get_meta("life_role", "guest"))
	if st == "real":
		people.erase(c)       # 到位了，交还给 interior_manager
		return
	match role:
		"staff":
			_staff(c, st)
		"guest":
			_guest(c, st)
		"worker":
			_worker(c, st)
		"student":
			_student(c, st, h)
		"patient":
			_patient(c, st)
		"kid":
			_kid(c)
		_:
			c.set_meta("life_t", 5.0)


func _move(c: Node3D, delta: float) -> void:
	var pth: PackedVector3Array = c.get_meta("path", PackedVector3Array())
	var i := int(c.get_meta("path_i", 0))
	if i >= pth.size():
		_arrive(c)
		return
	var tgt := pth[i]
	var to := tgt - c.position
	to.y = 0
	var step := WALK_SPEED * delta * (1.25 if str(c.get_meta("life_role", "")) == "kid" else 1.0)
	if to.length() <= step:
		c.position = Vector3(tgt.x, c.position.y, tgt.z)
		c.set_meta("path_i", i + 1)
	else:
		c.position += to.normalized() * step
		c.rotation.y = lerp_angle(c.rotation.y, atan2(to.x, to.z), clampf(delta * 10.0, 0, 1))


func _arrive(c: Node3D) -> void:
	var st := str(c.get_meta("after", "idle"))
	c.set_meta("life_state", st)
	var face = c.get_meta("after_face", INF)
	if face != INF:
		c.rotation.y = float(face)
	var an := str(c.get_meta("after_anim", "idle"))
	c.set_local_anim(an)
	# v82：就座 / 躺卧到位后套用座面高度并贴合（§4.2-3）
	if st == "seated" or st == "served":
		_seat_at(c, c.get_meta("spot", {}))
	c.set_meta("life_t", _rng.randf_range(0.8, 1.6))
	if st == "gone":
		release(c)
		people.erase(c)
		c.queue_free()


# ---------------------------------------------------------------- 店员 ----
func _staff(c: Node3D, st: String) -> void:
	var home: Dictionary = c.get_meta("home_spot", {})
	# 有待收拾的桌子：去收
	if st != "clearing" and not _dirty_tables.is_empty() and kind in ["cafe", "restaurant", "milk_tea", "bar", "robot_cafe"] and _rng.randf() < 0.6:
		var tb: Node3D = _dirty_tables.pop_front()
		if is_instance_valid(tb):
			c.hold("rag")
			c.set_meta("clear_node", tb)
			_walk_to(c, tb.position + Vector3(0.7, 0, 0), "clearing", "work", -PI / 2)
			return
	if st == "clearing":
		var tb2 = c.get_meta("clear_node", null)
		if tb2 and is_instance_valid(tb2):
			for ch in (tb2 as Node3D).get_children():
				if ch.has_meta("dirty"):
					ch.queue_free()
		c.hold("")
		c.set_meta("clear_node", null)
		if not home.is_empty():
			_walk_to(c, home["pos"], "post", "work", home["face"])
		else:
			c.set_meta("life_state", "post")
		return
	var r := _rng.randf()
	if st in ["init", "post", "idle"]:
		if r < 0.45 and spots.has("make"):
			# 去制作点做东西（咖啡机 / 灶台 / 关东煮）
			var mk: Dictionary = spots["make"][_rng.randi() % spots["make"].size()]
			c.set_meta("make_spot", mk)
			_walk_to(c, mk["pos"], "making", "cook" if kind == "restaurant" else "work", mk["face"])
		elif r < 0.65 and spots.has("shelf") and kind in ["supermarket", "convenience", "boutique", "pharmacy", "library", "market", "vertical_farm"]:
			var sh: Dictionary = spots["shelf"][_rng.randi() % spots["shelf"].size()]
			c.hold("parcel" if kind != "boutique" else "")
			_walk_to(c, sh["pos"], "restock", "work", sh["face"])
		elif r < 0.75 and kind in ["school", "theater", "news", "cityhall"] and spots.has("podium"):
			var pd: Dictionary = spots["podium"][0]
			_walk_to(c, pd["pos"] + Vector3(_rng.randf_range(-1.5, 1.5), 0, 0), "post", "lecture", pd["face"])
		else:
			if not home.is_empty():
				c.position = c.position   # 守工位
				c.rotation.y = lerp_angle(c.rotation.y, float(home["face"]), 0.5)
			c.set_local_anim("work" if _rng.randf() < 0.7 else "idle")
			c.set_meta("life_state", "post")
			c.set_meta("life_t", _rng.randf_range(4.0, 9.0))
		return
	if st == "making":
		var mk2: Dictionary = c.get_meta("make_spot", {})
		if not mk2.is_empty() and mk2["node"]:
			_steam_at(mk2["node"])
		c.set_meta("life_state", "made")
		c.set_meta("life_t", _rng.randf_range(3.0, 6.0))
		return
	if st == "made" or st == "restock":
		c.hold("cup" if st == "made" and kind in ["cafe", "milk_tea", "bar"] else "")
		if not home.is_empty():
			_walk_to(c, home["pos"], "post", "work", home["face"])
		else:
			c.set_meta("life_state", "post")
		get_tree().create_timer(2.5).timeout.connect(func():
			if is_instance_valid(c) and c.get("held_kind") == "cup":
				c.hold(""))
		return
	c.set_meta("life_state", "post")


# ---------------------------------------------------------------- 顾客 ----
func _guest(c: Node3D, st: String) -> void:
	var gk: String = GUEST_KIND.get(kind, "hang")
	match st:
		"init", "enter":
			# 进门后的第一件事
			match gk:
				"dine", "takeaway", "counter":
					var f := take("front_counter", c, c.position)
					if f.is_empty():
						f = take("front_cashier", c, c.position)
					if not f.is_empty():
						c.set_meta("spot", f)
						_walk_to(c, f["pos"], "ordering", "talk", f["face"])
						return
					_find_seat(c)
				"shop", "browse":
					c.set_meta("browse_n", _rng.randi_range(2, 4))
					if gk == "shop" and kind in ["supermarket", "convenience", "market"]:
						c.hold("basket")
					_next_shelf(c)
				"queue", "patient":
					_find_seat(c, "waiting")
				"read":
					var b := take("books", c, c.position)
					if not b.is_empty():
						_walk_to(c, b["pos"], "picking", "read", b["face"])
					else:
						_find_seat(c)
				"train":
					var g := take("gear", c, c.position)
					if not g.is_empty():
						c.set_meta("spot", g)
						_walk_to(c, g["pos"], "training", "workout", g["face"])
					else:
						c.set_meta("life_t", 4.0)
				"watch":
					_find_seat(c)
				_:
					if _rng.randf() < 0.5:
						_find_seat(c)
					else:
						_wander(c)
		"ordering":
			if _chime.is_valid():
				_chime.call("coin")
			release(c)
			if gk == "takeaway":
				c.set_meta("life_state", "waiting_cup")
				c.set_local_anim("idle")
				c.set_meta("life_t", _rng.randf_range(5.0, 9.0))
			else:
				c.hold("cup" if kind in ["cafe", "bar", "robot_cafe"] else "")
				_find_seat(c)
		"waiting_cup":
			c.hold("cup")
			_leave(c)
		"seated":
			# 在座位上：吃 / 喝 / 聊 / 看书，时间到了离开
			var n := int(c.get_meta("seat_n", 0))
			c.set_meta("seat_n", n + 1)
			if n == 0:
				var s: Dictionary = c.get_meta("spot", {})
				_serve_table(c, s)
			var an := {"dine": ["eat", "drink", "talk", "eat"], "read": ["read"], "watch": ["sit", "cheer"], "queue": ["sit", "idle"],
				"patient": ["sit"], "hang": ["talk", "sit", "read"]}.get(gk, ["sit"]) as Array
			c.set_local_anim(str(an[_rng.randi() % an.size()]))
			c.set_meta("life_t", _rng.randf_range(8.0, 16.0))
			if n >= _rng.randi_range(3, 6):
				_leave_seat(c)
		"waiting":
			# 候诊 / 排队：等"叫号"（随机），然后去办理点
			if _rng.randf() < 0.35:
				var tgt := take("bed", c, c.position) if gk == "patient" else take("front_counter", c, c.position)
				if tgt.is_empty() and gk == "queue":
					tgt = take("chair_svc", c, c.position)
				if not tgt.is_empty():
					release_seat(c)
					c.set_meta("spot", tgt)
					if _chime.is_valid():
						_chime.call("bell")
					_walk_to(c, tgt["pos"], "served", "sleep" if gk == "patient" and tgt["node"] and str(tgt["node"].get_meta("fk", "")) == "exam_bed" else "talk", tgt["face"])
					return
			c.set_local_anim(["sit", "idle", "think"][_rng.randi() % 3] if gk != "patient" else "sit")
			c.set_meta("life_t", _rng.randf_range(5.0, 10.0))
		"served":
			c.set_meta("life_t", _rng.randf_range(8.0, 14.0))
			c.set_meta("life_state", "done")
		"done":
			_leave(c)
		"browsing":
			var left := int(c.get_meta("browse_n", 1)) - 1
			c.set_meta("browse_n", left)
			if left > 0:
				_next_shelf(c)
			else:
				release(c)
				var ck := take("front_cashier", c, c.position)
				if ck.is_empty():
					ck = take("front_counter", c, c.position)
				if not ck.is_empty() and kind != "car_dealer":
					c.set_meta("spot", ck)
					_walk_to(c, ck["pos"], "paying", "idle", ck["face"])
				else:
					_leave(c)
		"paying":
			if _chime.is_valid():
				_chime.call("coin")
			c.hold("bag" if kind in ["boutique", "pharmacy"] else c.get("held_kind"))
			_leave(c)
		"picking":
			c.hold("book")
			release(c)
			_find_seat(c)
		"training":
			var g2 := int(c.get_meta("train_n", 0)) + 1
			c.set_meta("train_n", g2)
			if g2 > 3:
				release(c)
				if _rng.randf() < 0.5:
					_leave(c)
				else:
					c.set_meta("train_n", 0)
					c.set_meta("life_state", "init")
			else:
				c.set_meta("life_t", _rng.randf_range(8.0, 14.0))
		"wander":
			if _rng.randf() < 0.3:
				_leave(c)
			elif _rng.randf() < 0.5:
				_find_seat(c)
			else:
				_wander(c)
		_:
			c.set_meta("life_state", "init")


func _find_seat(c: Node3D, then := "seated") -> void:
	var s := take("seat", c, c.position)
	if s.is_empty():
		_wander(c)
		return
	c.set_meta("spot", s)
	c.set_meta("seat_n", 0)
	_walk_to(c, s["pos"], then, "sit", s["face"])


func release_seat(c: Node3D) -> void:
	release(c)
	c.set_seat(0.0)      # v82：离开座位，取消坐 / 躺抬升


## v82：入座 / 躺卧到位——按座面或床面高度抬升；座椅后退贴合椅背，床则移到床中心并顺床朝向（§4.2-3）
func _seat_at(c: Node3D, s: Dictionary) -> void:
	if s.is_empty():
		return
	var nd: Node3D = s.get("node")
	if nd == null:
		return
	var fk := str(nd.get_meta("fk", ""))
	if fk in SEAT:
		c.set_seat(SeatHeights.sit_lift(fk))
		var sp: Vector3 = s["pos"]
		var fwd := Vector3(sin(nd.rotation.y), 0, cos(nd.rotation.y))
		c.position = sp - fwd * 0.08
	elif fk in ["exam_bed", "bed", "hospital_bed"]:
		c.set_seat(SeatHeights.lie_lift(fk))
		c.position = Vector3(nd.position.x, 0, nd.position.z)   # v82：躺下位置 = 床中心
		c.rotation.y = nd.rotation.y                            # v82：朝向 = 床长边方向


func _next_shelf(c: Node3D) -> void:
	release(c)
	var t := "display" if kind == "car_dealer" else "shelf"
	var s := take(t, c, c.position)
	if s.is_empty():
		_leave(c)
		return
	c.set_meta("spot", s)
	_walk_to(c, s["pos"], "browsing", "idle", s["face"])
	c.set_meta("after_anim", "work" if _rng.randf() < 0.5 else "idle")


func _wander(c: Node3D) -> void:
	var to := Vector3(_rng.randf_range(-w / 2 + 1, w / 2 - 1), 0, _rng.randf_range(-d / 2 + 1, d / 2 - 1.5))
	_walk_to(c, to, "wander", "idle")


## 入座后：餐饮业态在桌上放一份杯碟（有人在吃）；离座后变成"待收拾"
func _serve_table(c: Node3D, s: Dictionary) -> void:
	if not (kind in ["cafe", "restaurant", "milk_tea", "bar", "robot_cafe"]) or s.is_empty():
		return
	var tbl := _nearest_table(s["pos"])
	if tbl == null:
		return
	var PL = load("res://scripts/interior/props_lib.gd")
	var pk := "plate_set" if kind == "restaurant" else "cup"
	var it: Node3D = PL.make(pk, {}, Color.WHITE, _rng)[0]
	var lp: Vector3 = tbl.to_local(room_root.to_global(s["pos"])) * 0.45
	it.position = Vector3(clampf(lp.x, -0.5, 0.5), 0.78, clampf(lp.z, -0.3, 0.3))
	it.set_meta("guest_item", true)
	tbl.add_child(it)
	c.set_meta("table_item", it)
	c.set_meta("table", tbl)
	c.hold("")


func _nearest_table(p: Vector3) -> Node3D:
	var best: Node3D = null
	var bd := 1.6
	for s in spots.get("table", []):
		var dd: float = (s["pos"] as Vector3).distance_to(p)
		if dd < bd and s["node"]:
			bd = dd
			best = s["node"]
	return best


func _leave_seat(c: Node3D) -> void:
	var it = c.get_meta("table_item", null)
	if it and is_instance_valid(it):
		it.set_meta("dirty", true)
		# 吃完：盘子空了（缩小食物）
		for ch in (it as Node3D).get_children():
			if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is SphereMesh:
				ch.scale = Vector3.ONE * 0.3
		var tbl = c.get_meta("table", null)
		if tbl and is_instance_valid(tbl) and not _dirty_tables.has(tbl):
			_dirty_tables.append(tbl)
	release(c)
	_leave(c)


func _leave(c: Node3D) -> void:
	release(c)
	c.set_seat(0.0)      # v82：离开（含从床上起身离开）取消抬升
	var door: Dictionary = spots.get("door_out", [{}])[0]
	_walk_to(c, door.get("pos", Vector3(0, 0, d / 2.0 + 0.4)), "gone", "walk")
	if _chime.is_valid():
		get_tree().create_timer(2.0).timeout.connect(func(): _chime.call("door"))


# ---------------------------------------------------------------- 员工 ----
func _worker(c: Node3D, st: String) -> void:
	var home: Dictionary = c.get_meta("home_spot", {})
	match st:
		"init", "at_desk":
			var r := _rng.randf()
			if r < 0.7 or home.is_empty():
				c.set_local_anim("type" if not home.is_empty() else "work")
				c.set_meta("life_state", "at_desk")
				c.set_meta("life_t", _rng.randf_range(10.0, 20.0))
				if not home.is_empty():
					c.position = home["pos"]
					c.rotation.y = float(home["face"])
			elif r < 0.85 and spots.has("utility"):
				var u: Dictionary = spots["utility"][_rng.randi() % spots["utility"].size()]
				c.hold("cup" if _rng.randf() < 0.6 else "folder")
				_walk_to(c, u["pos"], "errand", "idle", u["face"])
			else:
				# 找同事讨论：走到另一个人的工位旁
				var others := people.filter(func(o): return is_instance_valid(o) and o != c and str(o.get_meta("life_role", "")) == "worker")
				if others.is_empty():
					c.set_meta("life_t", 5.0)
					return
				var o: Node3D = others[_rng.randi() % others.size()]
				c.hold("folder")
				_walk_to(c, o.position + Vector3(0.7, 0, 0.3), "discuss", "talk", -PI / 2)
		"errand", "discuss":
			c.set_meta("life_state", "back")
			c.set_meta("life_t", _rng.randf_range(4.0, 8.0))
		"back":
			if home.is_empty():
				c.hold("")
				c.set_meta("life_state", "init")
			else:
				_walk_to(c, home["pos"], "at_desk", "type", home["face"])
				get_tree().create_timer(3.0).timeout.connect(func():
					if is_instance_valid(c):
						c.hold(""))
		_:
			c.set_meta("life_state", "init")


# ---------------------------------------------------------------- 学生 ----
func _student(c: Node3D, st: String, h: float) -> void:
	var in_class := fmod(h * 60.0, 50.0) < 40.0          # 40 分钟一节，10 分钟课间
	if in_class:
		if st != "seated":
			var s: Dictionary = c.get_meta("spot", {})
			if s.is_empty():
				s = take("seat", c, c.position)
			if not s.is_empty():
				c.set_meta("spot", s)
				_walk_to(c, s["pos"], "seated", "read", PI)
				return
		c.set_local_anim(["read", "read", "raise_hand", "sit", "think"][_rng.randi() % 5])
		c.set_meta("life_state", "seated")
		c.set_meta("life_t", _rng.randf_range(4.0, 9.0))
	else:
		if st == "seated" and _rng.randf() < 0.6:
			_wander(c)
			c.set_meta("after", "recess")
			c.set_meta("after_anim", "talk")
		else:
			c.set_local_anim(["talk", "cheer", "idle"][_rng.randi() % 3])
			c.set_meta("life_state", "recess")
			c.set_meta("life_t", _rng.randf_range(3.0, 6.0))


# ---------------------------------------------------------------- 病人 ----
func _patient(c: Node3D, st: String) -> void:
	if st in ["init", "seated"]:
		c.set_meta("life_state", "waiting")
		_guest(c, "waiting")
		return
	_guest(c, st)


# ---------------------------------------------------------------- 小朋友 ----
func _kid(c: Node3D) -> void:
	var r := _rng.randf()
	if r < 0.55 and spots.has("play"):
		var p: Dictionary = spots["play"][_rng.randi() % spots["play"].size()]
		_walk_to(c, p["pos"] + Vector3(_rng.randf_range(-0.5, 0.5), 0, _rng.randf_range(-0.3, 0.3)), "playing", ["cheer", "work", "sit"][_rng.randi() % 3], p["face"])
	elif r < 0.85:
		_wander(c)
		c.set_meta("after", "playing")
		c.set_meta("after_anim", "cheer")
	else:
		c.set_local_anim("sit")
		c.set_meta("life_state", "playing")
	c.set_meta("life_t", _rng.randf_range(3.0, 7.0))


# ================================================================ 客流 ====
func _flow(h: float) -> void:
	var curve: Array = FLOW.get(kind, [])
	if curve.is_empty() or not _spawn_npc.is_valid():
		return
	var want := 0
	for seg in curve:
		if h >= float(seg[0]) and h < float(seg[1]):
			want = int(seg[2])
	var guests := people.filter(_is_active_guest)
	if guests.size() < want and people.size() < MAX_PEOPLE:
		var role := "patient" if kind in ["clinic", "hospital"] else "guest"
		var door: Dictionary = spots.get("door_out", [{}])[0]
		var p0: Vector3 = door.get("pos", Vector3(0, 0, d / 2.0))
		var c: Node3D = _spawn_npc.call(role, p0, PI, "walk")
		if c:
			adopt(c, role)
			c.set_meta("life_state", "enter")
			c.set_meta("life_t", 0.1)
			var door_in: Dictionary = spots.get("door", [{}])[0]
			_walk_to(c, door_in.get("pos", Vector3(0, 0, d / 2.0 - 0.6)), "enter", "idle", PI)
			if _chime.is_valid():
				_chime.call("chime")
	elif guests.size() > want + 1:
		# 多了：让一个坐得最久的人离开
		for g in guests:
			if str(g.get_meta("life_state", "")) in ["seated", "wander", "browsing", "waiting"]:
				if str(g.get_meta("life_state", "")) == "seated":
					_leave_seat(g)
				else:
					_leave(g)
				break


func _is_active_guest(c) -> bool:
	if not is_instance_valid(c):
		return false
	if not (str(c.get_meta("life_role", "")) in ["guest", "patient"]):
		return false
	return str(c.get_meta("life_state", "")) != "gone" and str(c.get_meta("after", "")) != "gone"


# ================================================================ 环境反馈 ====
func _steam_at(node: Node3D) -> void:
	if not is_instance_valid(node):
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 14
	p.lifetime = 1.6
	p.explosiveness = 0.2
	p.direction = Vector3.UP
	p.spread = 12.0
	p.gravity = Vector3(0, 0.4, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.6
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.5))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	var h: float = F.footprint(str(node.get_meta("fk", "")), {}).y
	p.position = Vector3(0, h + 0.3, 0)
	node.add_child(p)
	p.emitting = true
	get_tree().create_timer(2.5).timeout.connect(p.queue_free)


