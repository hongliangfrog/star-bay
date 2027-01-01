extends Node3D
## 城市生活层：纯客户端的背景人群，让城市"看得见在运转"。
## 13 类人群（通勤、慢跑、遛狗、外卖骑手、环卫工、建筑工人、孩子、学生、读书、广场舞、下棋、夜市摊贩、露台顾客），
## 活动点从地图自动推导；每 2 秒按游戏时间调度，只在镜头 180 m 内生成，对象池复用。不参与服务器模拟。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Character := preload("res://scripts/world/character.gd")
const Landmarks := preload("res://scripts/world/landmarks.gd")

const RADIUS := 180.0
const DESPAWN := 210.0
const Y := 0.2

## 各类人群占总预算的份额
const SHARE := {
	"commuter": 0.26, "jogger": 0.07, "dog": 0.05, "rider": 0.06, "sweeper": 0.03,
	"worker": 0.06, "kid": 0.09, "student": 0.08, "reader": 0.05, "dancer": 0.1,
	"chess": 0.04, "vendor": 0.04, "diner": 0.07,
}
const MOVING := ["commuter", "jogger", "dog", "rider", "sweeper", "student", "kid_run"]
const SPEED := {"commuter": 1.4, "jogger": 3.0, "dog": 1.0, "rider": 6.5, "sweeper": 0.7, "student": 2.8, "kid_run": 2.4, "worker": 1.2}

var _budget := 70
var _roads: Dictionary = {}
var _spots: Dictionary = {}       # kind -> Array[{pos, heading, anim, used}]
var _loops: Dictionary = {}       # kind -> Array[Array[Vector3]]（闭合路线）
var _worker_sites: Array = []     # [{a: Vector3, b: Vector3}]
var _actors: Array = []           # 活跃个体
var _pool := {"adult": [], "child": []}
var _props: Node3D
var _stalls: Array = []           # 夜市摊位节点
var _sched_t := 0.0
var _seq := 0
var _rng := RandomNumberGenerator.new()
var _sig := ""
var _frame := 0
var _sig_t := 0.0


func setup(quality: int) -> void:
	_budget = [24, 48, 80][clampi(quality, 0, 2)]       # v77：40/90/150 → 24/48/80（每人都是完整 Character，CPU 主要开销）
	_rng.seed = 7788


## 地图或建筑变化后重新推导活动点
func rebuild() -> void:
	for a in _actors.duplicate():
		_release(a)
	if _props:
		_props.queue_free()
	_props = Node3D.new()
	_props.name = "LifeProps"
	add_child(_props)
	_stalls.clear()
	_spots.clear()
	_loops.clear()
	_worker_sites.clear()
	_roads = State.map.get("roads", {})
	for b in State.buildings.values():
		_spots_for(b)
	for pl in State.map.get("plots", []):
		_add_site(Vector3(float(pl["x"]), Y, float(pl["z"])), float(pl["w"]), float(pl["d"]))
	# v7：在建工程也有工人
	for b in State.buildings.values():
		if str(b.get("status", "")) == "construction":
			_add_site(Vector3(float(b["x"]), Y, float(b["z"]) + float(b.get("d", 20)) / 2 + 3.0), float(b.get("w", 20)), 6.0)
	# 滨河步道（北岸 / 南岸）
	var wz := Landmarks.RIVER_W / 2 + 1.2 + Landmarks.BANK_W / 2
	var span := float(State.map.get("size", 400)) / 2
	for side in [-1, 1]:
		var z: float = Landmarks.RIVER_Z + side * wz
		_add_loop("jogger", [Vector3(-span, 0.28, z - 1.2), Vector3(span, 0.28, z - 1.2), Vector3(span, 0.28, z + 1.2), Vector3(-span, 0.28, z + 1.2)])
	_sig = _signature()


func _signature() -> String:
	return "%d|%d|%d" % [State.buildings.size(), State.map.get("plots", []).size(), hash(State.map.get("roads", {}))]


func _add_spot(kind: String, pos: Vector3, heading: float, anim: String) -> void:
	if not _spots.has(kind):
		_spots[kind] = []
	_spots[kind].append({"pos": pos, "heading": heading, "anim": anim, "used": false})


func _add_loop(kind: String, pts: Array) -> void:
	if not _loops.has(kind):
		_loops[kind] = []
	_loops[kind].append(pts)


func _rect(c: Vector3, hw: float, hd: float) -> Array:
	return [c + Vector3(-hw, 0, -hd), c + Vector3(hw, 0, -hd), c + Vector3(hw, 0, hd), c + Vector3(-hw, 0, hd)]


func _front(b: Dictionary, out: float) -> Vector3:
	var x := float(b["x"])
	var z := float(b["z"])
	var w := float(b.get("w", 10))
	var d := float(b.get("d", 10))
	match str(b.get("facing", "S")):
		"N":
			return Vector3(x, Y, z - d / 2 - out)
		"E":
			return Vector3(x + w / 2 + out, Y, z)
		"W":
			return Vector3(x - w / 2 - out, Y, z)
	return Vector3(x, Y, z + d / 2 + out)


func _facing_yaw(b: Dictionary) -> float:
	return {"N": PI, "E": PI / 2, "W": -PI / 2}.get(str(b.get("facing", "S")), 0.0)


func _spots_for(b: Dictionary) -> void:
	var kind := str(b.get("kind", ""))
	var c := Vector3(float(b["x"]), Y, float(b["z"]))
	var w := float(b.get("w", 10))
	var d := float(b.get("d", 10))
	match kind:
		"park":
			_add_loop("jogger", _rect(c, w / 2 - 2.5, d / 2 - 2.5))
			_add_loop("dog", _rect(c, w / 2 - 4.0, d / 2 - 4.0))
			# 游乐区：孩子追逐（小圈）+ 荡秋千（原地欢呼）
			var pg := c + Vector3(-w * 0.22, 0, d * 0.2)
			for i in 3:
				var a := TAU * i / 3.0
				var r := 2.5 + i
				var loop := []
				for k in 8:
					var t := a + TAU * k / 8.0
					loop.append(pg + Vector3(cos(t) * r, 0, sin(t) * r))
				_add_loop("kid_run", loop)
			for i in 4:
				_add_spot("kid", pg + Vector3(4.0 + i * 1.3, 0, -3.0), 0.0, "cheer")
			# 长椅读书
			for i in 4:
				var p := c + Vector3(-w * 0.3 + i * w * 0.2, 0, -d * 0.3)
				_add_spot("reader", p, 0.0, "read")
			# 凉亭下棋
			_chess_table(c + Vector3(w * 0.25, 0, d * 0.22))
		"plaza":
			# 广场舞：方阵
			for ix in 5:
				for iz in 4:
					_add_spot("dancer", c + Vector3((ix - 2) * 1.8, 0, (iz - 1.5) * 1.8), PI, "cheer")
			_speaker(c + Vector3(0, 0, -5.0))
			# 夜市摊位：广场两侧
			for i in 4:
				var sp := c + Vector3(-w / 2 + 3.0, 0, (i - 1.5) * 5.0)
				_stall(sp, PI / 2, i)
				_add_spot("vendor", sp + Vector3(-1.0, 0, 0), PI / 2, "work")
				var sp2 := c + Vector3(w / 2 - 3.0, 0, (i - 1.5) * 5.0)
				_stall(sp2, -PI / 2, i + 4)
				_add_spot("vendor", sp2 + Vector3(1.0, 0, 0), -PI / 2, "work")
			for i in 3:
				_add_spot("kid", c + Vector3(w * 0.3, 0, d * 0.3 - i * 1.5), 0.0, "cheer")
		"school":
			_add_loop("student", _rect(c, w / 2 + 3.0, d / 2 + 3.0))
		"community":
			_chess_table(_front(b, 3.0) + Vector3(3.0, 0, 0))
		"library":
			var f := _front(b, 2.5)
			for i in 2:
				_add_spot("reader", f + Vector3(-3.0 + i * 6.0, 0, 0), _facing_yaw(b), "read")
		"cafe", "restaurant", "bar":
			# 露台：门口两侧的小桌
			var f := _front(b, 3.0)
			var yaw := _facing_yaw(b)
			var side := Vector3(cos(yaw), 0, -sin(yaw))
			for i in 4:
				var p := f + side * ((i - 1.5) * 2.4)
				_table(p)
				_add_spot("diner", p + Vector3(0, 0, 0.7).rotated(Vector3.UP, yaw), yaw + PI, "eat" if i % 2 == 0 else "drink")
		"development":
			_add_site(c, w, d)


func _add_site(c: Vector3, w: float, d: float) -> void:
	for i in 2:
		_worker_sites.append({"a": c + Vector3(-w * 0.3, 0, (i - 0.5) * d * 0.4), "b": c + Vector3(w * 0.3, 0, (i - 0.5) * d * 0.4)})
		_add_spot("worker", c + Vector3((i - 0.5) * w * 0.3, 0, 0), 0.0, "work")
	# 材料堆
	_prop_box(c + Vector3(-w * 0.35, 0.5, 0), Vector3(1.6, 1.0, 1.2), ArtStyle.sw("terracotta"))
	_prop_box(c + Vector3(w * 0.35, 0.4, 0), Vector3(1.2, 0.8, 1.2), ArtStyle.sw("gray"))


# ================================================================ 调度 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	# v77：签名里有 hash(整张道路字典)，原先每帧算一次 → 改为每 2 秒检查
	_sig_t -= delta
	if _props == null or (_sig_t <= 0.0 and _sig != _signature()):
		rebuild()
	if _sig_t <= 0.0:
		_sig_t = 2.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	_sched_t -= delta
	if _sched_t <= 0.0:
		_sched_t = 2.0
		_schedule(cp)
	# v77：远处（>90m）的个体每 3 帧移动一次（步长补偿），近处每帧
	_frame += 1
	for a in _actors.duplicate():
		var n: Node3D = a["node"]
		if n.global_position.distance_squared_to(cp) > 8100.0:
			if (_frame + int(a.get("slot", 0))) % 3 != 0:
				continue
			_step(a, delta * 3.0, cp)
		else:
			_step(a, delta, cp)


func _density(kind: String, h: float, weekend: bool) -> float:
	match kind:
		"commuter":
			if (h >= 7 and h < 10) or (h >= 17 and h < 20):
				return 1.0
			if h >= 23 or h < 5:
				return 0.08
			return 0.5
		"jogger":
			return 1.0 if (h >= 6 and h < 9) or (h >= 18 and h < 21) else 0.15 if h >= 9 and h < 18 else 0.0
		"dog":
			return 1.0 if (h >= 7 and h < 9) or (h >= 18 and h < 21) else 0.2 if h >= 9 and h < 18 else 0.0
		"rider":
			return 1.0 if (h >= 10 and h < 14) or (h >= 17 and h < 21) else 0.3 if h >= 8 and h < 23 else 0.05
		"sweeper":
			return 1.0 if h >= 5 and h < 9 else 0.15 if h >= 9 and h < 18 else 0.0
		"worker":
			return 1.0 if h >= 8 and h < 18 and not weekend else 0.0
		"kid":
			if weekend:
				return 1.0 if h >= 9 and h < 19 else 0.0
			return 1.0 if h >= 15 and h < 19 else 0.0
		"student":
			return 1.0 if h >= 8 and h < 16 and not weekend else 0.0
		"reader":
			return 1.0 if h >= 9 and h < 18 else 0.0
		"dancer":
			return 1.0 if h >= 19 and h < 21 else 0.0
		"chess":
			return 1.0 if h >= 9 and h < 17 else 0.0
		"vendor":
			return 1.0 if h >= 17 and h < 22 else 0.0
		"diner":
			return 1.0 if (h >= 11 and h < 14) or (h >= 17 and h < 22) else 0.35 if h >= 8 and h < 23 else 0.0
	return 0.0


func _schedule(cp: Vector3) -> void:
	var h := State.hour_f()
	var weekend := int(State.game_t / 1440.0) % 7 >= 5
	var wk := str(State.weather.get("kind", "sunny"))
	var wet := wk in ["rain", "storm", "snow"]
	# 夜市摊位显隐
	var market := h >= 17 and h < 22
	for s in _stalls:
		s.visible = market
	# 回收：太远 / 超额
	var counts := {}
	for a in _actors.duplicate():
		var n: Node3D = a["node"]
		if n.global_position.distance_to(cp) > DESPAWN:
			_release(a)
			continue
		counts[a["kind"]] = int(counts.get(a["kind"], 0)) + 1
	var spawned := 0
	for kind in SHARE:
		var dens := _density(kind, h, weekend)
		if wet and kind not in ["rider", "commuter", "diner", "vendor"]:
			dens *= 0.15
		var want := int(round(_budget * float(SHARE[kind]) * dens))
		var have := int(counts.get(kind, 0))
		while have > want:
			for a in _actors:
				if a["kind"] == kind:
					_release(a)
					break
			have -= 1
		while have < want and spawned < 8:
			if not _spawn(kind, cp):
				break
			have += 1
			spawned += 1


func _near(p: Vector3, cp: Vector3) -> bool:
	return Vector2(p.x - cp.x, p.z - cp.z).length() < RADIUS


func _spawn(kind: String, cp: Vector3) -> bool:
	match kind:
		"commuter", "dog", "rider", "sweeper":
			if kind == "dog" and _rng.randf() < 0.5 and _spawn_loop("dog", kind, cp):
				return true
			var path := _street_path(kind, cp)
			if path.is_empty():
				return false
			_make(kind, path, false, "sit" if kind == "rider" else "walk", false)
			return true
		"jogger", "student":
			return _spawn_loop(kind, kind, cp)
		"kid":
			if _rng.randf() < 0.5 and _spawn_loop("kid_run", kind, cp):
				return true
			return _spawn_spot(kind, cp)
		"worker":
			var sites := _worker_sites.filter(func(s): return _near(s["a"], cp))
			if not sites.is_empty() and _rng.randf() < 0.6:
				var s: Dictionary = sites[_rng.randi() % sites.size()]
				_make(kind, [s["a"], s["b"]], true, "walk", false)
				return true
			return _spawn_spot(kind, cp)
		_:
			return _spawn_spot(kind, cp)


func _spawn_loop(loop_kind: String, kind: String, cp: Vector3) -> bool:
	var loops: Array = _loops.get(loop_kind, [])
	var cand := loops.filter(func(l): return _near(_closest(l, cp), cp))
	if cand.is_empty():
		return false
	var loop: Array = cand[_rng.randi() % cand.size()]
	var a := _make(kind, loop, true, "jog" if kind in ["jogger", "student", "kid"] else "walk", kind == "kid")
	a["seg"] = _rng.randi() % loop.size()
	a["node"].position = loop[a["seg"]]
	return true


func _closest(pts: Array, cp: Vector3) -> Vector3:
	var best: Vector3 = pts[0]
	for p in pts:
		if (p as Vector3).distance_to(cp) < best.distance_to(cp):
			best = p
	return best


func _spawn_spot(kind: String, cp: Vector3) -> bool:
	var free: Array = _spots.get(kind, []).filter(func(s): return not s["used"] and _near(s["pos"], cp))
	if free.is_empty():
		return false
	var s: Dictionary = free[_rng.randi() % free.size()]
	s["used"] = true
	var a := _make(kind, [s["pos"]], false, str(s["anim"]), kind == "kid")
	a["spot"] = s
	var n: Node3D = a["node"]
	n.rotation.y = float(s["heading"]) + _rng.randf_range(-0.2, 0.2)
	return true


## 人行道路径：选镜头附近的一条道路，在其一侧人行道走一段
func _street_path(kind: String, cp: Vector3) -> Array:
	var lanes := []
	for rv in _roads.get("vertical", []):
		if absf(float(rv["x"]) - cp.x) < RADIUS:
			lanes.append({"axis": "z", "c": float(rv["x"]), "w": float(rv["width"]), "span": rv.get("span", [-160, 160])})
	for rh in _roads.get("horizontal", []):
		if absf(float(rh["z"]) - cp.z) < RADIUS:
			lanes.append({"axis": "x", "c": float(rh["z"]), "w": float(rh["width"]), "span": rh.get("span", [-160, 160])})
	if lanes.is_empty():
		return []
	var l: Dictionary = lanes[_rng.randi() % lanes.size()]
	var side := -1.0 if _rng.randf() < 0.5 else 1.0
	# 行人走人行道；骑手走车道边缘
	var off: float = float(l["w"]) / 2 + 1.6
	if kind == "rider":
		off = float(l["w"]) / 2 - 1.0
	var s0 := float(l["span"][0])
	var s1 := float(l["span"][1])
	var ref: float = cp.z if l["axis"] == "z" else cp.x
	var a := clampf(ref + _rng.randf_range(-RADIUS * 0.7, RADIUS * 0.7), s0, s1)
	var length := _rng.randf_range(60.0, 160.0) * (2.0 if kind == "rider" else 1.0)
	var dir := -1.0 if _rng.randf() < 0.5 else 1.0
	var b := clampf(a + dir * length, s0, s1)
	if absf(b - a) < 15.0:
		b = clampf(a - dir * length, s0, s1)
	var c: float = float(l["c"]) + side * off
	if l["axis"] == "z":
		return [Vector3(c, Y, a), Vector3(c, Y, b)]
	return [Vector3(a, Y, c), Vector3(b, Y, c)]


# ================================================================ 个体 ====
func _make(kind: String, path: Array, loop: bool, anim: String, child: bool) -> Dictionary:
	var n := _get_char(child, kind)
	n.position = path[0]
	n.visible = true
	n.add_to_group("pedestrian")     # v82：背景路人加入行人组（与 character.setup 一致，池化复用兜底）
	n.set_local_anim(anim)
	var a := {"kind": kind, "node": n, "path": path, "loop": loop, "seg": 0, "anim": anim,
		"speed": float(SPEED.get(kind if kind != "kid" else "kid_run", 1.3)) * _rng.randf_range(0.85, 1.15),
		"pause": 0.0, "prop": _make_prop(kind, n), "slot": _actors.size() % 3}
	_actors.append(a)
	return a


func _release(a: Dictionary) -> void:
	_actors.erase(a)
	var s = a.get("spot")
	if s is Dictionary:
		s["used"] = false
	var p = a.get("prop")
	if p is Node and is_instance_valid(p):
		p.queue_free()
	var n: Node3D = a["node"]
	n.visible = false
	n.set_process(false)
	_pool["child" if bool(n.get_meta("child", false)) else "adult"].append(n)


func _step(a: Dictionary, delta: float, cp: Vector3) -> void:
	var n: Node3D = a["node"]
	var far := n.global_position.distance_to(cp) > 110.0
	n.set_process(not far)   # 远处停掉逐帧骨骼动画
	var path: Array = a["path"]
	if path.size() < 2:
		return
	if float(a["pause"]) > 0.0:
		a["pause"] = float(a["pause"]) - delta
		if float(a["pause"]) <= 0.0:
			n.set_local_anim(str(a["anim"]))
		return
	var nxt: int = int(a["seg"]) + 1
	if nxt >= path.size():
		if a["loop"]:
			nxt = 0
		else:
			_release(a)
			return
	var target: Vector3 = path[nxt]
	var to := target - n.position
	to.y = 0
	var step := float(a["speed"]) * delta
	if to.length() <= step:
		n.position = Vector3(target.x, n.position.y, target.z)
		a["seg"] = nxt
		# 偶尔停下：通勤看手机、工人干活
		if a["kind"] == "commuter" and _rng.randf() < 0.1:
			a["pause"] = _rng.randf_range(2.0, 5.0)
			n.set_local_anim("idle")
		elif a["kind"] == "worker":
			a["pause"] = _rng.randf_range(3.0, 7.0)
			n.set_local_anim("work")
		return
	var dir := to.normalized()
	n.position += dir * step
	n.rotation.y = lerp_angle(n.rotation.y, atan2(dir.x, dir.z), clampf(delta * 8.0, 0, 1))


func _get_char(child: bool, kind: String) -> Node3D:
	var key := "child" if child else "adult"
	var n: Node3D
	if not _pool[key].is_empty():
		n = _pool[key].pop_back()
	else:
		_seq += 1
		n = Character.new()
		add_child(n)
		var info := {"id": "bg%d" % _seq, "name": "", "pos": [0, 0], "anim": "idle", "stage": "child" if child else "adult"}
		var lk := _random_look(child, kind)
		n.setup(info, lk)
		n.set_show_name(false)
		n.set_meta("child", child)
		if not child:
			n.add_to_group("passersby")     # v7：可以和路人聊天（升格为 AI 居民）
		# 背景人不可点选
		var pick = n.get("_pick_area")
		if pick is Area3D:
			pick.input_ray_pickable = false
			pick.collision_layer = 0
	n.set_process(true)
	return n


const TOPS := ["#e0574f", "#4f7fe0", "#3fae7a", "#f0b43c", "#8a5fd0", "#f2f2f2", "#2c3440", "#d9774a", "#5fb8d6", "#c94f86"]
const BOTTOMS := ["#2a3140", "#3b4c6b", "#5a4a3a", "#1f1f24", "#6b6f78", "#8c7b63"]
const SKINS := ["#f5d6bf", "#eac3a2", "#d9a883", "#b98563", "#8d5d40"]
const HAIRS := ["#1a1410", "#3a2616", "#6b4a2b", "#b88a4a", "#8a8a8a", "#d8d2c8"]


func _random_look(child: bool, kind: String) -> Dictionary:
	var top: String = TOPS[_rng.randi() % TOPS.size()]
	var acc: String = ["none", "none", "glasses", "backpack", "cap"][_rng.randi() % 5]
	match kind:
		"sweeper":
			top = "#f07a1c"
			acc = "cap"
		"worker":
			top = "#f0a020"
		"rider":
			top = "#f5c518" if _rng.randf() < 0.5 else "#2f8fe8"
			acc = "backpack"
		"vendor":
			acc = "apron"
		"student":
			top = "#f2f2f2"
		"chess":
			acc = "glasses"
	return {
		"skin": SKINS[_rng.randi() % SKINS.size()],
		"hair": HAIRS[(_rng.randi() % 4) if kind != "chess" else 4 + _rng.randi() % 2],
		"top": top,
		"bottom": BOTTOMS[_rng.randi() % BOTTOMS.size()],
		"shoes": "#1a1a1a",
		"build": ["slim", "normal", "normal", "stout"][_rng.randi() % 4],
		"hair_style": ["short", "long", "ponytail", "bun", "short", "bald"][_rng.randi() % 6],
		"accessory": acc,
		"height": _rng.randf_range(0.55, 0.7) if child else _rng.randf_range(0.92, 1.08),
	}


# ================================================================ 道具 ====
func _mat(c: Color, emissive := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if emissive > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emissive
	return m


func _mesh(parent: Node3D, mesh: Mesh, c: Color, pos: Vector3, emissive := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(c, emissive)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _bx(parent: Node3D, size: Vector3, pos: Vector3, c: Color, emissive := 0.0) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(parent, b, c, pos, emissive)


func _cy(parent: Node3D, r: float, h: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 10
	return _mesh(parent, m, c, pos)


func _prop_box(pos: Vector3, size: Vector3, c: Color) -> void:
	_bx(_props, size, pos, c)


## 跟随个体的随身道具（小狗、电动车、推车、安全帽、书、长椅、餐桌）
func _make_prop(kind: String, n: Node3D) -> Node3D:
	var p := Node3D.new()
	match kind:
		"dog":
			var fur: Color = [ArtStyle.sw("wheat"), ArtStyle.sw("graphite"), ArtStyle.sw("offwhite")][_rng.randi() % 3]
			var dog := Node3D.new()
			dog.position = Vector3(0.7, 0, 0.6)
			p.add_child(dog)
			_bx(dog, Vector3(0.24, 0.22, 0.55), Vector3(0, 0.38, 0), fur)
			_bx(dog, Vector3(0.2, 0.2, 0.22), Vector3(0, 0.55, 0.32), fur)
			_bx(dog, Vector3(0.06, 0.06, 0.2), Vector3(0, 0.5, -0.32), fur)
			for sx in [-1, 1]:
				for sz in [-1, 1]:
					_bx(dog, Vector3(0.07, 0.26, 0.07), Vector3(sx * 0.08, 0.13, sz * 0.2), fur.darkened(0.1))
			# 牵绳
			var leash := _bx(p, Vector3(0.02, 0.02, 0.9), Vector3(0.45, 0.75, 0.35), ArtStyle.sw("red"))
			leash.rotation.y = 0.85
		"rider":
			var body := ArtStyle.sw("amber") if _rng.randf() < 0.5 else ArtStyle.sw("blue")
			_bx(p, Vector3(0.3, 0.18, 1.2), Vector3(0, 0.42, 0), body)
			_bx(p, Vector3(0.08, 0.7, 0.08), Vector3(0, 0.75, 0.52), ArtStyle.sw("graphite"))
			_bx(p, Vector3(0.6, 0.05, 0.05), Vector3(0, 1.1, 0.52), ArtStyle.sw("graphite"))
			for z in [-0.45, 0.5]:
				var w := _cy(p, 0.22, 0.1, Vector3(0, 0.24, z), ArtStyle.sw("black"))
				w.rotation.z = PI / 2
			_bx(p, Vector3(0.5, 0.45, 0.45), Vector3(0, 1.45, -0.35), body.lightened(0.1))   # 外卖箱
			var lamp := _bx(p, Vector3(0.12, 0.08, 0.04), Vector3(0, 0.9, 0.6), ArtStyle.sw("lamp_soft"), 3.0)
			lamp.visible = true
		"sweeper":
			var cart := Node3D.new()
			cart.position = Vector3(0, 0, 0.9)
			p.add_child(cart)
			_bx(cart, Vector3(0.6, 0.6, 0.7), Vector3(0, 0.55, 0), ArtStyle.sw("leaf"))
			for sx in [-1, 1]:
				var w := _cy(cart, 0.14, 0.06, Vector3(sx * 0.32, 0.16, 0), ArtStyle.sw("ink"))
				w.rotation.z = PI / 2
			var broom := _cy(p, 0.025, 1.4, Vector3(0.35, 0.8, 0.35), ArtStyle.sw("wood_light"))
			broom.rotation.x = 0.5
		"worker":
			_mesh(p, _helmet(), ArtStyle.sw("amber"), Vector3(0, 2.02 * float(n.get("scale_h")), 0))
			_bx(p, Vector3(0.5, 0.3, 0.4), Vector3(0, 1.25, 0.4), ArtStyle.sw("terracotta"))
		"reader":
			_bx(p, Vector3(1.6, 0.08, 0.5), Vector3(0, 0.5, -0.1), ArtStyle.sw("wood"))
			_bx(p, Vector3(1.6, 0.5, 0.08), Vector3(0, 0.8, -0.35), ArtStyle.sw("wood"))
			for sx in [-0.7, 0.7]:
				_bx(p, Vector3(0.08, 0.5, 0.45), Vector3(sx, 0.25, -0.1), ArtStyle.sw("charcoal"))
			_bx(p, Vector3(0.3, 0.04, 0.22), Vector3(0, 1.15, 0.38), ArtStyle.sw("red"))   # 书
		"chess", "diner":
			_bx(p, Vector3(0.45, 0.06, 0.45), Vector3(0, 0.46, -0.05), ArtStyle.sw("stone_dark"))   # 凳子
			_cy(p, 0.05, 0.44, Vector3(0, 0.22, -0.05), ArtStyle.sw("stone_dark"))
		"student", "kid":
			pass
	n.add_child(p)
	return p


func _helmet() -> Mesh:
	var s := SphereMesh.new()
	s.radius = 0.23
	s.height = 0.26
	s.is_hemisphere = true
	return s


func _chess_table(pos: Vector3) -> void:
	var t := Node3D.new()
	t.position = pos
	_props.add_child(t)
	_cy(t, 0.5, 0.06, Vector3(0, 0.78, 0), ArtStyle.sw("clay"))
	_cy(t, 0.1, 0.75, Vector3(0, 0.38, 0), ArtStyle.sw("slate"))
	_bx(t, Vector3(0.5, 0.01, 0.5), Vector3(0, 0.82, 0), ArtStyle.sw("lamp_warm"))
	for i in 4:
		var a := TAU * i / 4.0
		var off := Vector3(sin(a), 0, cos(a)) * 1.0
		_add_spot("chess", pos + off, a + PI, "sit" if i < 2 else "idle")


func _table(pos: Vector3) -> void:
	var t := Node3D.new()
	t.position = pos
	_props.add_child(t)
	_cy(t, 0.4, 0.05, Vector3(0, 0.75, 0), ArtStyle.sw("offwhite"))
	_cy(t, 0.05, 0.72, Vector3(0, 0.37, 0), ArtStyle.sw("charcoal"))
	var um := CylinderMesh.new()
	um.top_radius = 0.05
	um.bottom_radius = 1.2
	um.height = 0.4
	_mesh(t, um, ArtStyle.sw("red"), Vector3(0, 2.3, 0))
	_cy(t, 0.03, 1.6, Vector3(0, 1.5, 0), ArtStyle.sw("stone_dark"))
	_cy(t, 0.05, 0.1, Vector3(0.12, 0.83, 0.05), ArtStyle.sw("white"))


func _speaker(pos: Vector3) -> void:
	var t := Node3D.new()
	t.position = pos
	_props.add_child(t)
	_bx(t, Vector3(0.5, 0.8, 0.4), Vector3(0, 0.4, 0), ArtStyle.sw("ink"))
	var cone := _cy(t, 0.15, 0.05, Vector3(0, 0.5, 0.21), ArtStyle.sw("stone_dark"))
	cone.rotation.x = PI / 2


func _stall(pos: Vector3, yaw: float, i: int) -> void:
	var t := Node3D.new()
	t.position = pos
	t.rotation.y = yaw
	_props.add_child(t)
	var cols := [ArtStyle.sw("red"), ArtStyle.sw("blue"), ArtStyle.sw("amber"), ArtStyle.sw("green")]
	var c: Color = cols[i % cols.size()]
	_bx(t, Vector3(2.2, 0.9, 1.0), Vector3(0, 0.45, 0), ArtStyle.sw("wood"))
	_bx(t, Vector3(2.0, 0.12, 0.8), Vector3(0, 0.96, 0), c.lightened(0.4))
	for sx in [-1.05, 1.05]:
		_cy(t, 0.04, 2.3, Vector3(sx, 1.15, -0.45), ArtStyle.sw("stone_dark"))
		_cy(t, 0.04, 2.3, Vector3(sx, 1.15, 0.45), ArtStyle.sw("stone_dark"))
	var roof := _bx(t, Vector3(2.5, 0.08, 1.5), Vector3(0, 2.35, 0), c)
	roof.rotation.x = 0.12
	# 灯串
	for k in 6:
		_bx(t, Vector3(0.1, 0.1, 0.1), Vector3(-1.1 + k * 0.44, 2.2, 0.72), [ArtStyle.sw("gold"), ArtStyle.sw("coral"), ArtStyle.sw("lamp_cool")][k % 3], 4.0)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 2.0, 0.5)
	light.light_color = ArtStyle.sw("lamp_warm")
	light.light_energy = 1.2
	light.omni_range = 5.0
	t.add_child(light)
	t.visible = false
	_stalls.append(t)


