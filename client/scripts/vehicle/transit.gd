extends Node3D
## 公共交通表现层（v4）：公交车沿线路运行（按服务器时刻表确定性推算位置）、站台与站牌、乘车镜头；
## 出租车接驾与行驶；乘车时玩家坐在车里，可以看窗外、和司机聊天，到站 / 到达后下车。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const CarMesh := preload("res://scripts/vehicle/car_mesh.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

signal ride_ended(pos: Vector3)

var sched: Dictionary = {}
var _buses: Array = []          # [{node, line, idx}]
var _stops_root: Node3D
var _ride := {}                 # {mode, bus?, line, node?, path?, s?, to?}
var _cam: Camera3D
var _taxi: Node3D
var life: Node


func setup(l: Node) -> void:
	life = l
	refresh()


func refresh() -> void:
	TownClient.request("get_view", {"system": "transit", "name": "schedule"}, func(m):
		if m.get("data") is Dictionary:
			sched = m["data"]
			_build())


func _mat(c: Color, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.5
	if e > 0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = s
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _build() -> void:
	for b in _buses:
		(b["node"] as Node).queue_free()
	_buses.clear()
	if _stops_root:
		_stops_root.queue_free()
	_stops_root = Node3D.new()
	add_child(_stops_root)
	var seen := {}
	for ln in sched.get("lines", []):
		var col := Color.html(str(ln.get("color", "#e0574f")))
		for s in ln.get("stops", []):
			var key := str(s["id"])
			if seen.has(key):
				(seen[key] as Label3D).text += " · " + str(ln["id"])
				continue
			seen[key] = _stop(s, col, str(ln["id"]))
		# 车辆：按线路长度和发车间隔放若干辆
		var length := float(ln.get("length", 100))
		var spd := float(sched.get("speed", 9.0))
		var headway := float(sched.get("headway", 12))
		var cycle := length / spd + float(sched.get("dwell", 6)) * (ln.get("stops", []) as Array).size()
		var n := clampi(int(ceil(cycle / headway)), 1, 4)
		for i in n:
			var bus := _bus_mesh(col, str(ln["id"]))
			add_child(bus)
			_buses.append({"node": bus, "line": ln, "offset": i * headway, "cycle": cycle})


func _stop(s: Dictionary, col: Color, line_id: String) -> Label3D:
	var p: Array = s["pos"]
	var r := Node3D.new()
	r.position = Vector3(float(p[0]), 0, float(p[1]))
	_stops_root.add_child(r)
	_box(r, Vector3(0.12, 2.6, 0.12), Vector3(0, 1.3, 0), _mat(ArtStyle.sw("stone_dark")))
	_box(r, Vector3(0.9, 0.6, 0.06), Vector3(0, 2.5, 0), _mat(col, 1.2))
	_box(r, Vector3(3.2, 0.08, 1.4), Vector3(1.8, 2.6, 0), _mat(ArtStyle.sw("fog_blue", 0.6)))
	_box(r, Vector3(2.4, 0.08, 0.4), Vector3(1.8, 0.5, -0.4), _mat(ArtStyle.sw("wood")))
	var l := Label3D.new()
	l.text = "🚌 %s  %s" % [str(s.get("name", "")), line_id]
	l.font = UITheme.font(700)
	l.font_size = 40
	l.pixel_size = 0.008
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = Vector3(0, 3.2, 0)
	l.outline_size = 10
	r.add_child(l)
	r.set_meta("stop", s)
	r.add_to_group("bus_stops")
	return l


func _bus_mesh(col: Color, line_id: String) -> Node3D:
	var n := Node3D.new()
	var body := _mat(col.lightened(0.1))
	_box(n, Vector3(2.5, 2.4, 10.0), Vector3(0, 1.6, 0), body)
	_box(n, Vector3(2.52, 0.9, 9.0), Vector3(0, 2.1, -0.2), _mat(ArtStyle.sw("charcoal", 0.85)))
	_box(n, Vector3(2.3, 0.35, 0.1), Vector3(0, 2.6, 5.02), _mat(ArtStyle.sw("amber"), 2.0))
	for z in [-3.4, 3.4]:
		for x in [-1.2, 1.2]:
			var w := CylinderMesh.new()
			w.top_radius = 0.5
			w.bottom_radius = 0.5
			w.height = 0.3
			var mi := MeshInstance3D.new()
			mi.mesh = w
			mi.material_override = _mat(ArtStyle.sw("black"))
			mi.position = Vector3(x, 0.5, z)
			mi.rotation.z = PI / 2
			n.add_child(mi)
	# 1.2 修复：公交车以前只有模型，人能直接穿过去（用户实机反馈）。和车流一样加第 2 层（车辆）碰撞体，
	# 主角 collision_mask 含 2 会被挡住；乘车时主角物理是关的（_enter_cam），不会和自己坐的车打架。
	var ab := AnimatableBody3D.new()
	ab.name = "Body"
	ab.sync_to_physics = false
	ab.collision_layer = 2
	ab.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var bx := BoxShape3D.new()
	bx.size = Vector3(2.5, 2.8, 10.0)
	cs.shape = bx
	cs.position.y = 1.6
	ab.add_child(cs)
	n.add_child(ab)
	var l := Label3D.new()
	l.text = line_id
	l.font_size = 96
	l.pixel_size = 0.01
	l.position = Vector3(0, 2.6, 5.1)
	l.modulate = ArtStyle.sw("ink")
	n.add_child(l)
	return n


## 路径上里程 s 处的位置与朝向
static func _at(path: Array, s: float) -> Array:
	var acc := 0.0
	for i in range(path.size() - 1):
		var a := Vector2(float(path[i][0]), float(path[i][1]))
		var b := Vector2(float(path[i + 1][0]), float(path[i + 1][1]))
		var seg := a.distance_to(b)
		if acc + seg >= s or i == path.size() - 2:
			var k := 0.0 if seg < 0.01 else clampf((s - acc) / seg, 0, 1)
			var q := a.lerp(b, k)
			return [Vector3(q.x, 0.2, q.y), atan2(b.x - a.x, b.y - a.y)]
		acc += seg
	var last: Array = path[path.size() - 1]
	return [Vector3(float(last[0]), 0.2, float(last[1])), 0.0]


## 线路里程（含停站）：t 为该车辆在一个周期内经过的真实秒
static func _dist_at(ln: Dictionary, t: float, spd: float, dwell: float) -> float:
	var stops: Array = ln.get("stops", [])
	var prev_s := 0.0
	var tt := t
	for st in stops:
		var s := float(st.get("s", 0))
		var run := (s - prev_s) / spd
		if tt < run:
			return prev_s + tt * spd
		tt -= run
		if tt < dwell:
			return s
		tt -= dwell
		prev_s = s
	return minf(float(ln.get("length", 0)), prev_s + tt * spd)


func _process(delta: float) -> void:
	if sched.is_empty():
		return
	var hrs: Array = sched.get("hours", [6, 23])
	var h := State.hour_f()
	var running := h >= float(hrs[0]) and h < float(hrs[1])
	var spd := float(sched.get("speed", 9.0))
	var dwell := float(sched.get("dwell", 6))
	var gt := State.game_t     # ×1 速度时 1 游戏分钟 = 1 真实秒
	for b in _buses:
		var n: Node3D = b["node"]
		if n.visible != running:
			n.visible = running
			var cs := n.get_node_or_null("Body/CollisionShape3D") as CollisionShape3D
			if cs:
				cs.set_deferred("disabled", not running)   # 夜里停运：隐藏的车不能变成隐形墙
		if not running:
			continue
		var ln: Dictionary = b["line"]
		var t := fmod(gt + float(b["offset"]), float(b["cycle"]))
		var s := _dist_at(ln, t, spd, dwell)
		var pr := _at(ln["path"], s)
		n.global_position = n.global_position.lerp(pr[0], clampf(delta * 8.0, 0, 1)) if n.global_position.distance_to(pr[0]) < 20 else pr[0]
		n.rotation.y = lerp_angle(n.rotation.y, float(pr[1]), clampf(delta * 5.0, 0, 1))
		b["s"] = s
	_update_ride(delta)


# ================================================================ 乘车 ====
func nearest_stop(p: Vector3) -> Dictionary:
	var best := {}
	var bd := 14.0
	for n in get_tree().get_nodes_in_group("bus_stops"):
		var d := (n as Node3D).global_position.distance_to(p)
		if d < bd:
			bd = d
			best = n.get_meta("stop")
	return best


func lines_at(stop_id: String) -> Array:
	var out := []
	for ln in sched.get("lines", []):
		for s in ln.get("stops", []):
			if str(s["id"]) == stop_id:
				out.append(ln)
				break
	return out


func riding() -> bool:
	return not _ride.is_empty()


func board_bus(line_id: String) -> void:
	TownClient.request("bus_board", {"line": line_id}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "上不了车")), "error")
			return
		State.toast.emit(str(m.get("text", "")), "ok")
		var ln: Dictionary = m["line"]
		# 找到该线路离玩家最近的车（没有就从当前站"出发"）
		var bus: Dictionary = {}
		for b in _buses:
			if str(b["line"]["id"]) == line_id:
				bus = b
				break
		_ride = {"mode": "bus", "line": ln, "bus": bus, "from": str(m["from"]["id"]), "next_idx": 0}
		_enter_cam(bus["node"] if not bus.is_empty() else null)
		State.toast.emit("🚌 按 E 在下一站下车 · 看看窗外吧", "info"))


func call_taxi(dest_id: String) -> void:
	TownClient.request("taxi_call", {"to": dest_id}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "叫不到车")), "error")
			return
		State.toast.emit(str(m.get("text", "")), "ok")
		var to: Dictionary = m["to"]
		var pp: Vector3 = life.player.global_position
		_taxi = CarMesh.build({"color": "#f2c230", "model": "compact"}, State.vehicle_models.get("compact", {}))
		add_child(_taxi)
		var start := pp + Vector3(30, 0, 0)
		_taxi.global_position = Vector3(start.x, 0.2, start.z)
		var dp: Array = to["pos"]
		_ride = {"mode": "taxi_wait", "to": to, "driver": m.get("driver", {}), "pickup": pp,
			"dest": Vector3(float(dp[0]), 0.2, float(dp[1])), "t": 0.0})


## v29.1：打车去客户端兴趣点（城市地标 / 海滨）——服务器只认建筑 id：
## 以离兴趣点最近的服务器建筑为计费目的地，行驶终点改成兴趣点入口（多出的一小段不另收费）。
func call_taxi_poi(poi_id: String) -> void:
	var Pois = load("res://scripts/world/map_pois.gd")
	var dst: Dictionary = Pois.find(poi_id)
	if dst.is_empty():
		return
	var target: Vector3 = dst["pos"]
	var best := ""
	var bd := 1e9
	for b in State.buildings.values():
		if str(b.get("status", "open")) != "open":
			continue
		var d := Vector2(float(b["x"]), float(b["z"])).distance_to(Vector2(target.x, target.z))
		if d < bd:
			bd = d
			best = str(b["id"])
	if best == "":
		State.toast.emit("叫不到车", "error")
		return
	TownClient.request("taxi_call", {"to": best}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "叫不到车")), "error")
			return
		State.toast.emit("🚕 目的地：%s %s" % [str(dst["icon"]), str(dst["name"])], "ok")
		var pp: Vector3 = life.player.global_position
		_taxi = CarMesh.build({"color": "#f2c230", "model": "compact"}, State.vehicle_models.get("compact", {}))
		add_child(_taxi)
		var start := pp + Vector3(30, 0, 0)
		_taxi.global_position = Vector3(start.x, 0.2, start.z)
		var to: Dictionary = (m["to"] as Dictionary).duplicate()
		to["name"] = str(dst["name"])
		_ride = {"mode": "taxi_wait", "to": to, "driver": m.get("driver", {}), "pickup": pp,
			"dest": Vector3(target.x, 0.2, target.z), "t": 0.0})


func _enter_cam(node: Node3D) -> void:
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 62
		_cam.far = 1500
		add_child(_cam)
	_cam.current = true
	life.player.visible = false
	life.player.set_physics_process(false)
	if node:
		_cam.global_position = node.global_position + Vector3(0, 6, -12)


func _update_ride(delta: float) -> void:
	if _ride.is_empty():
		return
	var mode := str(_ride["mode"])
	if mode == "bus":
		var bus: Dictionary = _ride.get("bus", {})
		if bus.is_empty():
			return
		var n: Node3D = bus["node"]
		var back := -n.global_transform.basis.z
		var want := n.global_position + Vector3(0, 7.5, 0) - back * 14.0
		_cam.global_position = _cam.global_position.lerp(want, clampf(delta * 3.0, 0, 1))
		_cam.look_at(n.global_position + Vector3(0, 2, 0) + back * -6.0)
		life.player.global_position = Vector3(n.global_position.x, life.player.global_position.y, n.global_position.z)
	elif mode == "taxi_wait":
		var target: Vector3 = _ride["pickup"]
		_drive_taxi(target, delta, 12.0)
		if _taxi.global_position.distance_to(target) < 4.0:
			TownClient.request("taxi_board", {}, func(_m): pass)
			_ride["mode"] = "taxi"
			_enter_cam(_taxi)
			State.toast.emit("🚕 上车了。和 %s 聊聊吧（在对话框输入），按 E 提前下车" % str(_ride["driver"].get("name", "司机")), "info")
			life.open_taxi_chat(str(_ride["driver"].get("name", "司机")))
	elif mode == "taxi":
		var dest: Vector3 = _ride["dest"]
		_drive_taxi(dest, delta, float(sched.get("taxi", {}).get("speed", 14.0)))
		var back := -_taxi.global_transform.basis.z
		_cam.global_position = _cam.global_position.lerp(_taxi.global_position + Vector3(0, 4.5, 0) - back * 9.0, clampf(delta * 3.0, 0, 1))
		_cam.look_at(_taxi.global_position + Vector3(0, 1.2, 0))
		life.player.global_position = Vector3(_taxi.global_position.x, life.player.global_position.y, _taxi.global_position.z)
		if _taxi.global_position.distance_to(dest) < 5.0:
			alight()


func _drive_taxi(target: Vector3, delta: float, spd: float) -> void:
	# 先走 X 再走 Z（沿道路方向的曼哈顿行驶）
	var p := _taxi.global_position
	var to := Vector3(target.x - p.x, 0, 0) if absf(target.x - p.x) > 1.0 else Vector3(0, 0, target.z - p.z)
	if to.length() < 0.01:
		return
	var step := minf(to.length(), spd * delta)
	var dir := to.normalized()
	_taxi.global_position = p + dir * step
	_taxi.rotation.y = lerp_angle(_taxi.rotation.y, atan2(dir.x, dir.z), clampf(delta * 6.0, 0, 1))


## 下车：公交在最近的站点；出租车在当前位置
func alight() -> void:
	if _ride.is_empty():
		return
	var mode := str(_ride["mode"])
	var pos: Vector3 = life.player.global_position
	if mode == "bus":
		var ln: Dictionary = _ride["line"]
		var best := {}
		var bd := 1e9
		for s in ln.get("stops", []):
			var sp := Vector3(float(s["pos"][0]), 0, float(s["pos"][1]))
			var d := sp.distance_to(pos)
			if d < bd:
				bd = d
				best = s
		if not best.is_empty():
			pos = Vector3(float(best["pos"][0]), 0.3, float(best["pos"][1]))
			State.toast.emit("🚏 %s 到了" % str(best.get("name", "")), "ok")
		# 1.2 修复：车还停在站台，站点坐标可能落在车身里（试玩截图：下车后镜头卡在车厢里）。
		# 从车身中心沿横向推出去，离车侧至少 1.2 m。
		var bus_d: Dictionary = _ride.get("bus", {})
		if not bus_d.is_empty() and is_instance_valid(bus_d["node"]):
			var bn: Node3D = bus_d["node"]
			var side := bn.global_basis.x.normalized()
			var rel := pos - bn.global_position
			var lat := rel.dot(side)
			if absf(rel.dot(bn.global_basis.z.normalized())) < 6.0 and absf(lat) < 2.6:
				pos = bn.global_position + side * (2.6 if lat >= 0.0 else -2.6) + bn.global_basis.z.normalized() * rel.dot(bn.global_basis.z.normalized())
				pos.y = 0.3
	elif mode == "taxi_wait":
		TownClient.request("taxi_cancel", {}, func(_m): pass)
		if _taxi:
			_taxi.queue_free()
			_taxi = null
		_ride = {}
		return
	TownClient.request("ride_end", {"pos": [pos.x, pos.z]}, func(m):
		if m.get("ok", false) and str(m.get("text", "")) != "":
			State.toast.emit(str(m["text"]), "ok"))
	if _taxi:
		var t := _taxi
		get_tree().create_timer(4.0).timeout.connect(t.queue_free)
		_taxi = null
	_ride = {}
	life.player.visible = true
	life.player.set_physics_process(true)
	life.player.place_safely(Vector3(pos.x, 0.5, pos.z))       # v80
	life.player.make_current()
	ride_ended.emit(pos)


