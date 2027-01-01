extends Node3D
## 交通层：路口红绿灯（固定配时）、装饰性车流（沿车道行驶、遇红灯停）、停放的车辆。
## 装饰车流只在客户端存在，不参与模拟；数量随画质档位缩放。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const CarMesh := preload("res://scripts/vehicle/car_mesh.gd")

const CYCLE := 24.0         # 真实秒一个周期（南北绿 → 黄 → 东西绿 → 黄）
const COLORS := ["#d94a4a", "#3a6ed9", "#f2f2f2", "#2b2b2b", "#8ed1c6", "#f2c14a", "#6b8c5a", "#9aa7b8"]

var roads: Dictionary = {}
var lights: Array = []      # {pos, node_ns, node_ew}
var cars: Array = []        # 装饰车 {node, axis, lane, dir, pos, speed, fixed}
var parked: Dictionary = {} # car_id -> node
var _t := 0.0
var _count := 24
var _rng := RandomNumberGenerator.new()
var _mats := {}
var _peds: Array = []      # v82：附近行人节点缓存（车辆让行所有行人）
var _peds_t := 0.0         # v82：行人缓存刷新计时（每 0.2 秒）


func build(r: Dictionary, quality: int) -> void:
	roads = r
	for c in get_children():
		c.queue_free()
	lights.clear()
	cars.clear()
	parked.clear()
	_rng.seed = 7
	_count = [10, 24, 44][clampi(quality, 0, 2)]
	_build_lights()
	_spawn_traffic()


var _last_ph_ns := -1
var _last_ph_ew := -1
var _frame := 0


func _lamp_mat(c: Color) -> StandardMaterial3D:
	var key := c.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 0.2
	_mats[key] = m
	return m


func _build_lights() -> void:
	var pole_m := StandardMaterial3D.new()
	pole_m.albedo_color = ArtStyle.sw("charcoal")
	for rv in roads.get("vertical", []):
		for rh in roads.get("horizontal", []):
			var x := float(rv["x"])
			var z := float(rh["z"])
			if not _in_span(rv, z) or not _in_span(rh, x):
				continue
			var ox := float(rv["width"]) / 2 + 1.0
			var oz := float(rh["width"]) / 2 + 1.0
			var entry := {"pos": Vector3(x, 0, z), "wv": float(rv["width"]), "wh": float(rh["width"]), "heads": []}
			for corner in [Vector2(ox, oz), Vector2(-ox, -oz)]:
				var n := Node3D.new()
				n.position = Vector3(x + corner.x, 0, z + corner.y)
				add_child(n)
				var pole := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.07
				cm.bottom_radius = 0.09
				cm.height = 3.6
				pole.mesh = cm
				pole.material_override = pole_m
				pole.position.y = 1.8
				n.add_child(pole)
				# 两组灯头：面向南北车流、面向东西车流
				for axis in ["ns", "ew"]:
					var head := Node3D.new()
					head.position = Vector3(0, 3.4, 0)
					head.rotation.y = 0.0 if axis == "ns" else PI / 2
					n.add_child(head)
					var box := MeshInstance3D.new()
					var bm := BoxMesh.new()
					bm.size = Vector3(0.35, 0.9, 0.25)
					box.mesh = bm
					box.material_override = pole_m
					head.add_child(box)
					var bulbs := []
					for i in 3:
						var s := MeshInstance3D.new()
						var sm := SphereMesh.new()
						sm.radius = 0.1
						sm.height = 0.2
						s.mesh = sm
						s.position = Vector3(0, 0.28 - i * 0.28, 0.14)
						head.add_child(s)
						bulbs.append(s)
					entry["heads"].append({"axis": axis, "bulbs": bulbs})
			lights.append(entry)


func _in_span(r: Dictionary, v: float) -> bool:
	var sp: Array = r.get("span", [-9999, 9999])
	return v >= float(sp[0]) - 1 and v <= float(sp[1]) + 1


## 当前某方向的灯色：0 绿 1 黄 2 红
func phase(axis: String) -> int:
	var t := fmod(_t, CYCLE)
	var half := CYCLE / 2.0
	var ns := 0 if t < half - 3 else (1 if t < half else 2)
	if axis == "ns":
		return ns
	var t2 := fmod(t + half, CYCLE)
	return 0 if t2 < half - 3 else (1 if t2 < half else 2)


func is_red_crossing(p: Vector3, fwd: Vector3) -> bool:
	for L in lights:
		var c: Vector3 = L["pos"]
		var hw: float = float(L["wv"]) / 2 + 0.5
		var hh: float = float(L["wh"]) / 2 + 0.5
		if absf(p.x - c.x) < hw and absf(p.z - c.z) < hh:
			var axis := "ns" if absf(fwd.z) > absf(fwd.x) else "ew"
			# 刚进入路口时判断（位于路口边缘 3 米内）
			var edge := (absf(p.z - c.z) > hh - 3.0) if axis == "ns" else (absf(p.x - c.x) > hw - 3.0)
			return edge and phase(axis) == 2
	return false


## v80：车辆碰撞体（第 2 层 = 车辆）。原先装饰车流 / 停着的车只有模型，人和车都能穿过去。
## AnimatableBody3D + sync_to_physics=false：由 _process 直接改位置（瞬移式），角色撞上会被挡住。
func _add_body(node: Node3D, spec: Dictionary) -> void:
	var body: Dictionary = spec.get("body", {})
	var ab := AnimatableBody3D.new()
	ab.name = "Body"
	ab.sync_to_physics = false
	ab.collision_layer = 2
	ab.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(float(body.get("wid", 1.8)), 1.3, float(body.get("len", 4.2)))
	cs.shape = bx
	cs.position.y = 0.75
	ab.add_child(cs)
	node.add_child(ab)


func _player_pos() -> Vector3:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null or not p.is_inside_tree():
		return Vector3.INF
	return p.global_position


## v80：前方 9m、车道宽度内有主人公（步行或驾车）→ 停车让行
func _blocked_by_player(c: Dictionary, pp: Vector3) -> bool:
	if pp == Vector3.INF:
		return false
	return _blocked_by_point(c, pp)


## v82：某世界坐标点是否落在该车前方 9m、车道宽度内（主人公 / 行人都用这一套判定）
func _blocked_by_point(c: Dictionary, p: Vector3) -> bool:
	if p == Vector3.INF:
		return false
	var lane: Dictionary = c["lane"]
	var s: float = c["s"]
	var d: float = float(c["dir"])
	var along: float = p.z if lane["axis"] == "z" else p.x
	var cross: float = p.x if lane["axis"] == "z" else p.z
	var off: float = float(lane["w"]) / 4.0 * d
	var lane_c: float = float(lane["c"]) - off if lane["axis"] == "z" else float(lane["c"]) + off
	if absf(cross - lane_c) > 1.8 or absf(p.y) > 3.0:
		return false
	var ahead := (along - s) * d
	return ahead > 0.0 and ahead < 9.0


## v82：遍历附近行人，任一在车道前方 → 让行。>80 人时先做 <12m 距离粗筛
func _blocked_by_ped(c: Dictionary) -> bool:
	if _peds.is_empty():
		return false
	var many: bool = _peds.size() > 80
	var cp: Vector3 = c["node"].global_position if c["node"] is Node3D else Vector3.INF
	for n in _peds:
		if n == null or not (n is Node3D):
			continue
		var p: Vector3 = (n as Node3D).global_position
		if many and cp != Vector3.INF and p.distance_to(cp) > 12.0:
			continue
		if _blocked_by_point(c, p):
			return true
	return false


## v82：当前相机世界坐标（无相机返回 INF）
func _cam_pos() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam != null else Vector3.INF


func _spawn_traffic() -> void:
	var lanes := []
	for rv in roads.get("vertical", []):
		lanes.append({"axis": "z", "c": float(rv["x"]), "w": float(rv["width"]), "span": rv.get("span", [-160, 160])})
	for rh in roads.get("horizontal", []):
		lanes.append({"axis": "x", "c": float(rh["z"]), "w": float(rh["width"]), "span": rh.get("span", [-160, 160])})
	if lanes.is_empty():
		return
	for i in _count:
		var lane: Dictionary = lanes[_rng.randi() % lanes.size()]
		var dir := 1 if _rng.randf() < 0.5 else -1
		var model: String = ["compact", "suv", "ev_mini", "van"][_rng.randi() % 4]
		var spec: Dictionary = State.vehicle_models.get(model, {})
		var node := CarMesh.build({"color": COLORS[_rng.randi() % COLORS.size()]}, spec)
		add_child(node)
		_add_body(node, spec)
		var sp: Array = lane["span"]
		cars.append({"node": node, "lane": lane, "dir": dir, "s": _rng.randf_range(float(sp[0]), float(sp[1])),
			"v": _rng.randf_range(7.0, 11.0), "cur": 0.0})


func _process(delta: float) -> void:
	_t += delta
	# 灯色：只在相位变化时换材质（v83：以前每帧给全部灯泡重设 material_override，渲染线程每帧都要更新几百个实例）
	var ph_ns := phase("ns")
	var ph_ew := phase("ew")
	if ph_ns != _last_ph_ns or ph_ew != _last_ph_ew:
		_last_ph_ns = ph_ns
		_last_ph_ew = ph_ew
		var cols := [Color(0.1, 0.9, 0.3), ArtStyle.sw("amber"), ArtStyle.sw("signal_red")]
		var ink := _lamp_mat(ArtStyle.sw("ink"))
		for L in lights:
			for h in L["heads"]:
				var ph := ph_ns if str(h["axis"]) == "ns" else ph_ew
				for i in 3:
					var on := (i == 2 and ph == 0) or (i == 1 and ph == 1) or (i == 0 and ph == 2)
					var idx: int = [2, 1, 0][i]
					(h["bulbs"][i] as MeshInstance3D).material_override = _lamp_mat(cols[idx]) if on else ink
	# 装饰车
	var night: float = State.get_meta("night", 0.0) if State.has_meta("night") else 0.0
	var pp := _player_pos()
	# v82：每 0.2 秒刷新一次附近行人缓存（只保留离相机 150 米内的）
	_peds_t -= delta
	if _peds_t <= 0.0:
		_peds_t = 0.2
		var cam := _cam_pos()
		_peds = get_tree().get_nodes_in_group("pedestrian").filter(func(n): return n != null and n.is_inside_tree() and n.visible and n.global_position.distance_to(cam) < 150.0)
	var cam_p := _cam_pos()
	_frame += 1
	for ci in cars.size():
		var c: Dictionary = cars[ci]
		var lane: Dictionary = c["lane"]
		var sp: Array = lane["span"]
		var target: float = c["v"]
		# 前方路口红灯：停车线前减速；v80：前方有人 → 停车让行（停下时按一次喇叭）
		# v83：离相机 80 米外的车每 4 帧才判一次让行（行人缓存本来就只有 150 米内的），其余帧沿用上次结果
		var far := (c["node"] as Node3D).position.distance_squared_to(cam_p) > 6400.0
		var yield_p: bool
		if far and (_frame + ci) % 4 != 0:
			yield_p = bool(c.get("yield", false))
		else:
			yield_p = _blocked_by_player(c, pp) or _blocked_by_ped(c)
			c["yield"] = yield_p
		if yield_p and not c.get("honked", false) and float(c["cur"]) > 2.0:
			c["honked"] = true
			Juice.play("hit", 1.8)
		elif not yield_p:
			c["honked"] = false
		var stop := _should_stop(c) or yield_p
		if stop:
			target = 0.0
		c["cur"] = move_toward(float(c["cur"]), target, (6.0 if stop else 3.0) * delta)
		c["s"] = float(c["s"]) + float(c["cur"]) * c["dir"] * delta
		if c["s"] > float(sp[1]) + 5:
			c["s"] = float(sp[0]) - 5
		elif c["s"] < float(sp[0]) - 5:
			c["s"] = float(sp[1]) + 5
		var off: float = float(lane["w"]) / 4.0 * float(c["dir"])
		var node: Node3D = c["node"]
		if lane["axis"] == "z":
			node.position = Vector3(float(lane["c"]) - off, 0.05, c["s"])
			node.rotation.y = 0.0 if c["dir"] > 0 else PI
		else:
			node.position = Vector3(c["s"], 0.05, float(lane["c"]) + off)
			node.rotation.y = PI / 2 if c["dir"] > 0 else -PI / 2
		var lk := Vector2(snappedf(night, 0.05), 1.0 if stop else 0.0)
		if c.get("lk", Vector2(-1, -1)) != lk:
			c["lk"] = lk
			CarMesh.set_lights(node, night, stop)


func _should_stop(c: Dictionary) -> bool:
	var lane: Dictionary = c["lane"]
	var axis := "ns" if lane["axis"] == "z" else "ew"
	if phase(axis) == 0:
		return false
	var s: float = c["s"]
	var d: int = c["dir"]
	for L in lights:
		var cpos: Vector3 = L["pos"]
		var along: float = cpos.z if lane["axis"] == "z" else cpos.x
		var cross: float = cpos.x if lane["axis"] == "z" else cpos.z
		if absf(cross - float(lane["c"])) > 1.0:
			continue
		var half: float = (float(L["wh"]) if lane["axis"] == "z" else float(L["wv"])) / 2 + 2.5
		var stop_line := along - half * d
		var dist := (stop_line - s) * d
		if dist > 0 and dist < 7:
			return true
	return false


## 停放的车辆（来自服务器的 cars，不在行驶中的）
func sync_parked(all_cars: Dictionary, skip_id: String) -> void:
	var seen := {}
	for cid in all_cars:
		var car: Dictionary = all_cars[cid]
		if cid == skip_id or car.get("driving", false):
			continue
		seen[cid] = true
		var node: Node3D = parked.get(cid)
		if node == null:
			node = CarMesh.build(car, State.vehicle_models.get(str(car.get("model")), {}))
			add_child(node)
			_add_body(node, State.vehicle_models.get(str(car.get("model")), {}))
			parked[cid] = node
		var p: Array = car.get("pos", [0, 0])
		node.position = Vector3(float(p[0]), 0.05, float(p[1]))
		node.rotation.y = float(car.get("heading", 0.0))
	for cid in parked.keys():
		if not seen.has(cid):
			(parked[cid] as Node3D).queue_free()
			parked.erase(cid)


