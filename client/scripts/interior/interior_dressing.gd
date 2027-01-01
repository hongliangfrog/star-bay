extends RefCounted
## 室内布置（v24）：在布局配方之上自动加"生活细节"，让每个房间看起来有人在用。
##   1) 通用：挂钟、空调、开关、垃圾桶、吊扇 / 风口，公共场所加安全出口和灭火器
##   2) 按家具：桌面小物（杯碟 / 笔记本 / 纸张 / 花瓶 / 纸巾 / 键盘……），按业态挑选
##   3) 按业态：招牌物件（蛋糕柜、霓虹、价签、叫号屏、课程表、输液架、便利贴墙……）
## 摆放用"墙面槽位"（后墙 / 左右墙，避开窗户高度与已有家具）和"家具槽位"。全部确定性（按建筑 id 做种子）。

const F := preload("res://scripts/interior/furniture.gd")
const PL := preload("res://scripts/interior/props_lib.gd")

const PUBLIC := ["cafe", "milk_tea", "restaurant", "bar", "supermarket", "convenience", "market", "boutique", "pharmacy", "car_dealer",
	"barber", "express", "gas_station", "bank", "office", "incubator", "news", "cityhall", "community", "police", "fire_station",
	"clinic", "hospital", "school", "kindergarten", "library", "theater", "gym", "robot_cafe", "innovation_hub", "ai_lab",
	"vertical_farm", "holo_theater", "maglev_station", "space_port", "drone_port", "fusion_plant", "sky_garden"]
const HOME := ["apartment", "house", "villa", "eco_tower"]

## 桌面物件池：家具 → 业态 → [物件...]（"_" 为兜底）
const TABLETOP := {
	"table_round": {"cafe": ["cup", "cup", "napkin", "menu_stand", "vase"], "milk_tea": ["cup", "napkin"], "restaurant": ["plate_set", "chopsticks", "napkin"],
		"bar": ["cup", "napkin"], "_": ["cup", "vase"]},
	"table": {"restaurant": ["plate_set", "plate_set", "chopsticks", "napkin", "menu_stand"], "apartment": ["fruit_bowl", "cup", "vase"],
		"house": ["fruit_bowl", "plate_set", "vase"], "villa": ["vase", "fruit_bowl"], "library": ["books_stack", "papers", "books_stack"],
		"incubator": ["laptop", "mug", "papers", "laptop"], "community": ["papers", "cup", "books_stack"], "kindergarten": ["books_stack"],
		"fire_station": ["mug", "papers"], "_": ["cup", "papers"]},
	"coffee_table": {"_": ["remote", "cup", "books_stack", "vase", "tissue"]},
	"desk": {"office": ["keyboard_set", "mug", "papers", "photo_frame", "pen_cup"], "news": ["keyboard_set", "papers", "mug"],
		"apartment": ["laptop", "mug", "pen_cup", "books_stack"], "villa": ["laptop", "globe", "pen_cup"], "police": ["keyboard_set", "papers", "mug"],
		"clinic": ["bp_monitor", "papers", "hand_sanitizer"], "_": ["keyboard_set", "mug", "papers"]},
	"school_desk": {"_": ["books_stack", "pen_cup"]},
	"meeting_table": {"_": ["papers", "mug", "laptop", "cup", "papers"]},
	"counter": {"cafe": ["cake_display", "tip_jar", "cup_tower", "grinder"], "milk_tea": ["cup_tower", "menu_stand", "tip_jar"],
		"pharmacy": ["hand_sanitizer", "bp_monitor"], "express": ["scale", "papers"], "restaurant": ["menu_stand", "napkin"],
		"bank": ["papers", "pen_cup"], "villa": ["fruit_bowl", "kettle"], "_": ["papers"]},
	"reception": {"clinic": ["hand_sanitizer", "papers", "pen_cup"], "hospital": ["hand_sanitizer", "papers"], "library": ["books_stack", "papers"],
		"_": ["papers", "phone", "pen_cup"]},
	"cashier": {"_": ["price_tag", "papers"]},
	"bar": {"_": ["cup", "cup", "napkin", "tip_jar"]},
}
## 家具桌面高度
const TOP_H := {"table_round": 0.78, "table": 0.78, "coffee_table": 0.445, "desk": 0.765, "school_desk": 0.72, "meeting_table": 0.8,
	"counter": 1.11, "reception": 1.15, "cashier": 1.0, "bar": 1.15}

## 业态招牌物件：[物件, 位置规则, 参数]
## 位置规则：back / left / right（墙面，自动找空位）、floor（贴墙地面）、corner（角落）、door（门口两侧）
const SIGNATURE := {
	"apartment": [["shoe_cabinet", "door"], ["coat_rack", "door"], ["rice_cooker", "on:stove"], ["kettle", "on:stove"], ["microwave", "on:fridge"],
		["cutting_board", "on:sink"], ["nightstand", "by:bed"], ["laundry_basket", "corner"], ["photo_frame", "on:bookshelf"], ["calendar", "left"],
		["floor_cushion", "by:sofa"], ["tv_wall", "none"]],
	"house": [["shoe_cabinet", "door"], ["coat_rack", "door"], ["rice_cooker", "on:stove"], ["kettle", "on:stove"], ["microwave", "on:fridge"],
		["nightstand", "by:bed"], ["toy_box", "corner"], ["photo_frame", "on:bookshelf"], ["calendar", "left"], ["laundry_basket", "corner"], ["aquarium", "floor"]],
	"villa": [["coat_rack", "door"], ["kettle", "on:stove"], ["nightstand", "by:bed"], ["towel_rack", "right"], ["aquarium", "floor"], ["globe", "on:desk"]],
	"cafe": [["chalk_menu", "door"], ["poster", "left"], ["poster", "right"], ["side_table", "corner"], ["umbrella_stand", "door"], ["trash_bin", "corner"]],
	"milk_tea": [["chalk_menu", "door"], ["poster", "left"], ["tv_wall", "right"]],
	"restaurant": [["poster", "right"], ["tea_station", "floor"], ["chalk_menu", "door"], ["umbrella_stand", "door"]],
	"bar": [["neon_sign", "left", {"text": "CHEERS"}], ["neon_sign", "right", {"text": "星湾"}], ["speaker", "corner"], ["speaker", "corner"], ["poster", "left"]],
	"supermarket": [["basket_stack", "door"], ["promo_stand", "floor", {"text": "特价"}], ["promo_stand", "floor", {"text": "新品"}], ["poster", "left"], ["trash_bin", "door"]],
	"convenience": [["oden", "by:cashier"], ["hotdog", "on:cashier"], ["magazine_rack", "floor"], ["umbrella_stand", "door"], ["basket_stack", "door"]],
	"market": [["scale", "on:produce"], ["basket_stack", "door"], ["poster", "left"]],
	"boutique": [["mannequin", "floor"], ["mannequin", "floor"], ["shoe_rack", "floor"], ["fitting_room", "corner"], ["promo_stand", "door", {"text": "新款"}]],
	"pharmacy": [["bp_monitor", "on:counter"], ["poster", "left"], ["poster", "right"], ["hand_sanitizer", "on:counter"]],
	"car_dealer": [["promo_stand", "floor", {"text": "0 首付"}], ["poster", "left", {"w": 1.4, "h": 0.9}], ["tea_station", "floor"]],
	"barber": [["wash_basin", "floor"], ["shampoo_row", "right"], ["poster", "left"], ["coat_rack", "door"]],
	"express": [["parcel_pile", "floor"], ["parcel_pile", "floor"], ["pack_table", "floor"], ["scale", "on:counter"], ["notice_board", "left"]],
	"gas_station": [["hotdog", "on:cashier"], ["magazine_rack", "floor"], ["promo_stand", "door", {"text": "洗车"}]],
	"bank": [["promo_stand", "floor", {"text": "理财"}], ["notice_board", "left"], ["water_heater", "corner"], ["poster", "right"]],
	"office": [["file_cabinet", "floor"], ["file_cabinet", "floor"], ["notice_board", "left"], ["coat_rack", "door"], ["trash_bin", "corner"], ["tea_station", "floor"]],
	"incubator": [["sticky_wall", "left"], ["bean_bag", "floor"], ["bean_bag", "floor"], ["poster", "right"]],
	"news": [["camera_rig", "by:stage"], ["softbox", "by:stage"], ["softbox", "by:stage"], ["tv_wall", "left"], ["tv_wall", "right"], ["file_cabinet", "floor"]],
	"cityhall": [["notice_board", "left", {"w": 1.8}], ["promo_stand", "door", {"text": "办事指南"}], ["water_heater", "corner"]],
	"community": [["notice_board", "left", {"w": 1.6}], ["tea_station", "floor"], ["magazine_rack", "floor"], ["poster", "right"]],
	"police": [["notice_board", "left", {"w": 1.6}], ["file_cabinet", "floor"], ["file_cabinet", "floor"], ["water_heater", "corner"]],
	"fire_station": [["hose_rack", "right"], ["helmet_rack", "left"], ["schedule_board", "back"], ["coat_rack", "floor"]],
	"clinic": [["iv_stand", "by:exam_bed"], ["wheelchair", "corner"], ["xray_box", "right"], ["poster", "left"], ["hand_sanitizer", "on:reception"]],
	"hospital": [["iv_stand", "by:exam_bed"], ["iv_stand", "by:exam_bed"], ["wheelchair", "corner"], ["xray_box", "left"], ["poster", "right"], ["water_heater", "corner"]],
	"school": [["globe", "on:podium"], ["schedule_board", "right"], ["poster", "left"], ["notice_board", "left"], ["trash_bin", "corner"]],
	"kindergarten": [["toy_box", "floor"], ["toy_box", "floor"], ["easel", "floor"], ["kid_drawings", "left"], ["kid_drawings", "right"], ["floor_cushion", "floor"]],
	"library": [["book_cart", "floor"], ["book_cart", "floor"], ["magazine_rack", "floor"], ["globe", "on:reception"], ["notice_board", "right"]],
	"theater": [["speaker", "by:stage"], ["speaker", "by:stage"], ["spotlight", "floor"], ["spotlight", "floor"], ["snack_counter", "floor"], ["poster", "left", {"w": 1.0, "h": 1.4}]],
	"gym": [["yoga_mats", "floor"], ["ball_rack", "floor"], ["towel_rack", "right"], ["poster", "left"], ["speaker", "corner"]],
}


static func _wall(slots: Dictionary, side: String, span: float) -> Variant:
	## 墙面槽位：每面墙一个"已占用区间"列表；返回沿墙坐标或 null
	var arr: Array = slots[side]["used"]
	var half: float = slots[side]["half"]
	var tries := [0.0, -0.3, 0.3, -0.55, 0.55, -0.75, 0.75, -0.15, 0.15, -0.4, 0.4, -0.65, 0.65]
	for t in tries:
		var x: float = t * (half - span)
		var ok := true
		for u in arr:
			if absf(x - float(u[0])) < (span + float(u[1])) / 2.0 + 0.2:
				ok = false
				break
		if ok:
			arr.append([x, span])
			return x
	return null


## 入口：root = 房间节点（本地坐标，房间中心原点），items = 布局家具列表（已生成的节点数组 [{node, fk, opts}]）
static func dress(root: Node3D, kind: String, w: float, d: float, h: float, placed: Array, accent: Color, rng: RandomNumberGenerator) -> Array:
	var extra: Array = []          # 新增的实心物件 [{node, fk}]（供碰撞 / 寻路）
	var slots := {"back": {"used": [], "half": w / 2.0}, "left": {"used": [], "half": d / 2.0}, "right": {"used": [], "half": d / 2.0}}
	# 墙边已有家具占位（避免把海报挂在书架后面）
	for p in placed:
		var nd: Node3D = p["node"]
		var fp: Vector3 = F.footprint(str(p["fk"]), p["opts"])
		if fp.y < 1.2:
			continue
		var lp := nd.position
		if lp.z < -d / 2.0 + 1.0:
			(slots["back"]["used"] as Array).append([lp.x, maxf(fp.x, fp.z)])
		if lp.x < -w / 2.0 + 1.0:
			(slots["left"]["used"] as Array).append([lp.z, maxf(fp.x, fp.z)])
		if lp.x > w / 2.0 - 1.0:
			(slots["right"]["used"] as Array).append([lp.z, maxf(fp.x, fp.z)])
	# ---------------- 1 通用 ----------------
	_on_wall(root, slots, "back", "wall_clock", {}, 0.4, 2.55, w, d, accent, rng)
	_on_wall(root, slots, "left", "ac_unit", {}, 0.9, h - 0.55, w, d, accent, rng)
	# 门边开关
	var sw_node: Node3D = PL.make("switch", {}, accent, rng)[0]
	sw_node.position = Vector3(1.5, 1.35, d / 2.0 - 0.12)
	sw_node.rotation.y = 0.0
	root.add_child(sw_node)
	if kind in PUBLIC:
		var ex: Node3D = PL.make("exit_sign", {}, accent, rng)[0]
		ex.position = Vector3(0, 2.95, d / 2.0 - 0.14)
		root.add_child(ex)
		var fe: Node3D = PL.make("extinguisher", {}, accent, rng)[0]
		fe.position = Vector3(-w / 2.0 + 0.35, 0, d / 2.0 - 0.6)
		fe.rotation.y = -PI / 2
		root.add_child(fe)
	# 天花：公共大空间用风口，住宅 / 小店用吊扇
	if w * d > 180.0:
		for i in 2:
			var v: Node3D = PL.make("vent", {}, accent, rng)[0]
			v.position = Vector3((i - 0.5) * w * 0.5, h - 0.02, -d * 0.15)
			root.add_child(v)
	elif kind in HOME or kind in ["cafe", "restaurant", "barber", "community", "kindergarten"]:
		var fan: Node3D = PL.make("ceiling_fan", {}, accent, rng)[0]
		fan.position = Vector3(-w * 0.2, h, d * 0.1)
		root.add_child(fan)
	# 垃圾桶
	var tb: Node3D = PL.make("trash_bin", {}, accent, rng)[0]
	tb.position = Vector3(w / 2.0 - 0.45, 0, d / 2.0 - 0.9)
	root.add_child(tb)
	# ---------------- 2 桌面 ----------------
	for p in placed:
		var fk := str(p["fk"])
		if not TABLETOP.has(fk):
			continue
		var pool_d: Dictionary = TABLETOP[fk]
		var pool: Array = pool_d.get(kind, pool_d["_"])
		var nd: Node3D = p["node"]
		var fp: Vector3 = F.footprint(fk, p["opts"])
		var top: float = TOP_H.get(fk, 0.78)
		var n_items := clampi(int(fp.x / 0.45), 1, 5)
		if fk in ["table_round"]:
			n_items = 2
		# 住宅 / 公共桌面不是每张都放满：35% 的桌子是空的（更真实）
		if fk in ["table", "table_round"] and kind in ["cafe", "restaurant", "milk_tea", "bar"] and rng.randf() < 0.35:
			nd.set_meta("clean", true)
			continue
		for i in n_items:
			var pk := str(pool[(i + rng.randi()) % pool.size()])
			var r: Array = PL.make(pk, {}, accent, rng)
			var it: Node3D = r[0]
			var lx := -fp.x / 2.0 + (i + 0.5) * fp.x / n_items + rng.randf_range(-0.06, 0.06)
			var lz := rng.randf_range(-fp.z * 0.2, fp.z * 0.2)
			if fk == "table_round":
				var a := TAU * i / 2.0 + rng.randf()
				lx = cos(a) * 0.25
				lz = sin(a) * 0.25
			if fk in ["counter", "cashier", "reception", "bar"]:
				lz = fp.z * 0.2                # 放在客人一侧（正面朝 -Z → 客人在 +Z 本地前方？柜台正面朝门）
			it.position = Vector3(lx, top, lz)
			it.rotation.y = rng.randf_range(-0.5, 0.5)
			nd.add_child(it)
			if it.get_meta("steam", null) != null:
				it.add_to_group("interior_steam")
	# ---------------- 3 业态招牌物件 ----------------
	for sig in SIGNATURE.get(kind, []):
		var pk := str(sig[0])
		var rule := str(sig[1])
		var opts: Dictionary = sig[2] if sig.size() > 2 else {}
		if rule == "none":
			continue
		var r: Array = PL.make(pk, opts, accent, rng)
		var it: Node3D = r[0]
		var solid: bool = r[1]
		var ok := true
		if rule in ["back", "left", "right"]:
			ok = _place_wall(root, slots, rule, it, pk, opts, w, d)
		elif rule == "door":
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			it.position = Vector3(side * rng.randf_range(1.7, minf(3.2, w / 2.0 - 0.6)), 0, d / 2.0 - 0.55)
			it.rotation.y = 0.0
			root.add_child(it)
		elif rule == "corner":
			var cx := (-1.0 if rng.randf() < 0.5 else 1.0) * (w / 2.0 - 0.55)
			var cz := (-1.0 if rng.randf() < 0.6 else 0.5) * (d / 2.0 - 0.6)
			it.position = Vector3(cx, 0, cz)
			it.rotation.y = rng.randf() * TAU if not solid else (-PI / 2 if cx < 0 else PI / 2)
			root.add_child(it)
		elif rule == "floor":
			ok = _place_floor(root, it, pk, opts, w, d, placed, extra, rng)
		elif rule.begins_with("on:") or rule.begins_with("by:"):
			var host := _find(placed, rule.substr(3), rng)
			if host == null:
				ok = false
			else:
				var hfk := rule.substr(3)
				var hfp: Vector3 = F.footprint(hfk, {})
				if rule.begins_with("on:"):
					it.position = Vector3(rng.randf_range(-hfp.x * 0.3, hfp.x * 0.3), hfp.y + 0.01, 0)
					host.add_child(it)
				else:
					it.position = host.position + Vector3(hfp.x / 2.0 + 0.45, 0, 0).rotated(Vector3.UP, host.rotation.y)
					it.rotation.y = host.rotation.y
					root.add_child(it)
		if not ok:
			it.queue_free()
			continue
		if it.get_meta("steam", null) != null:
			it.add_to_group("interior_steam")
		if solid and it.get_parent() == root:
			extra.append({"node": it, "fk": pk, "opts": opts})
	return extra


static func _find(placed: Array, fk: String, rng: RandomNumberGenerator) -> Node3D:
	var c := placed.filter(func(p): return str(p["fk"]) == fk)
	if c.is_empty():
		return null
	return c[rng.randi() % c.size()]["node"]


static func _on_wall(root: Node3D, slots: Dictionary, side: String, pk: String, opts: Dictionary, span: float, y: float, w: float, d: float, accent: Color, rng: RandomNumberGenerator) -> void:
	var it: Node3D = PL.make(pk, opts, accent, rng)[0]
	var x = _wall(slots, side, span)
	if x == null:
		it.free()
		return
	_put_on_wall(root, it, side, float(x), y, w, d)


static func _put_on_wall(root: Node3D, it: Node3D, side: String, x: float, y: float, w: float, d: float) -> void:
	match side:
		"back":
			it.position = Vector3(x, y, -d / 2.0 + 0.13)
			it.rotation.y = PI          # 正面（-Z）转向房间内（+Z）
		"left":
			it.position = Vector3(-w / 2.0 + 0.13, y, x)
			it.rotation.y = -PI / 2
		"right":
			it.position = Vector3(w / 2.0 - 0.13, y, x)
			it.rotation.y = PI / 2
	root.add_child(it)


static func _place_wall(root: Node3D, slots: Dictionary, side: String, it: Node3D, pk: String, opts: Dictionary, w: float, d: float) -> bool:
	var span := float(opts.get("w", 0.7))
	match pk:
		"notice_board", "schedule_board", "sticky_wall", "shampoo_row": span = maxf(span, 1.2)
		"kid_drawings": span = 2.0
		"hose_rack", "helmet_rack": span = 1.2
		"neon_sign": span = 1.4
		"tv_wall": span = 1.4
		"xray_box": span = 0.8
	var y := 1.55
	match pk:
		"hose_rack", "helmet_rack": y = 1.1
		"towel_rack", "shampoo_row": y = 1.3
		"neon_sign": y = 2.2
		"tv_wall": y = 1.8
	var x = _wall(slots, side, span)
	if x == null:
		return false
	# 墙面物件的 y 以中心为准（props_lib 中墙面件以中心为原点）
	_put_on_wall(root, it, side, float(x), y, w, d)
	return true


## 地面贴墙摆放：沿三面墙找一个不和已有家具重叠的位置
static func _place_floor(root: Node3D, it: Node3D, pk: String, opts: Dictionary, w: float, d: float, placed: Array, extra: Array, rng: RandomNumberGenerator) -> bool:
	var fp: Vector3 = PL.footprint(pk, opts)
	var cands := []
	for i in 16:
		var side := rng.randi() % 3
		var along := rng.randf_range(-0.85, 0.85)
		var p: Vector3
		var rot := 0.0
		match side:
			0:
				p = Vector3(along * (w / 2.0 - fp.x), 0, -d / 2.0 + fp.z / 2.0 + 0.25)
				rot = PI
			1:
				p = Vector3(-w / 2.0 + fp.z / 2.0 + 0.25, 0, along * (d / 2.0 - fp.x) * 0.9)
				rot = -PI / 2
			2:
				p = Vector3(w / 2.0 - fp.z / 2.0 - 0.25, 0, along * (d / 2.0 - fp.x) * 0.9)
				rot = PI / 2
		if p.z > d / 2.0 - 1.4 and absf(p.x) < 1.6:
			continue                   # 门口通道
		cands.append([p, rot])
	for c in cands:
		var p: Vector3 = c[0]
		var r := maxf(fp.x, fp.z) / 2.0 + 0.35
		var clash := false
		for q in placed + extra:
			var qn: Node3D = q["node"]
			var qfp: Vector3 = F.footprint(str(q["fk"]), q.get("opts", {}))
			if Vector2(qn.position.x - p.x, qn.position.z - p.z).length() < r + maxf(qfp.x, qfp.z) / 2.0:
				clash = true
				break
		if not clash:
			it.position = p
			it.rotation.y = float(c[1])
			root.add_child(it)
			return true
	return false
