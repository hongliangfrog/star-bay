extends Node3D
## 轨道交通表现（v7）：高架地铁（轨道梁 + 墩柱 + 车站站台 + 列车按时刻表运行）、北缘铁路（长列车往返）。
## 乘坐地铁：玩家隐藏，镜头跟随列车，到站后在站点落地。数据来自服务器 transit.schedule（metro / rail）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

signal ride_done(pos: Vector3)

var metro: Dictionary = {}
var rail: Dictionary = {}
var _trains: Array = []       # [{node, line, offset, cycle}]
var _intercity: Node3D
var _ride := {}
var _cam: Camera3D
var life: Node


func build(sched: Dictionary, l: Node) -> void:
	life = l
	for c in get_children():
		c.queue_free()
	_trains.clear()
	metro = sched.get("metro", {})
	rail = sched.get("rail", {})
	var h := float(metro.get("height", 9.0))
	for ln in metro.get("lines", []):
		_build_line(ln, h)
	if not rail.is_empty():
		_build_railway()
	_cam = Camera3D.new()
	_cam.fov = 64
	_cam.far = 2000
	add_child(_cam)


func _m(c: Color, r := 0.7, metal := 0.0, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	if e > 0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _box(p: Node3D, size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _build_line(ln: Dictionary, h: float) -> void:
	var root := Node3D.new()
	add_child(root)
	var col := Color.html(str(ln.get("color", "#e03c3c")))
	var concrete := _m(ArtStyle.sw("silver"), 0.85)
	var path: Array = ln.get("path", [])
	for i in range(path.size() - 1):
		var a := Vector3(float(path[i][0]), h, float(path[i][1]))
		var b := Vector3(float(path[i + 1][0]), h, float(path[i + 1][1]))
		var mid := (a + b) / 2
		var L := a.distance_to(b)
		var beam := _box(root, Vector3(4.2, 1.0, L + 4.2), mid, concrete)
		beam.look_at_from_position(mid, b, Vector3.UP)
		var stripe := _box(root, Vector3(4.25, 0.25, L + 4.2), mid + Vector3(0, -0.2, 0), _m(col, 0.5))
		stripe.look_at_from_position(mid + Vector3(0, -0.2, 0), b + Vector3(0, -0.2, 0), Vector3.UP)
		# 墩柱（每 24 米）
		var n := int(L / 24.0)
		for k in n + 1:
			var p := a.lerp(b, float(k) / maxf(1, n))
			_box(root, Vector3(1.6, h - 0.5, 1.6), Vector3(p.x, (h - 0.5) / 2, p.z), concrete)
	# 车站：站台 + 雨棚 + 楼梯 + 站名
	for st in ln.get("stations", []):
		var sp: Array = st["pos"]
		var near := _nearest_on_path(path, Vector2(float(sp[0]), float(sp[1])))
		var s := Node3D.new()
		s.position = Vector3(near.x, 0, near.y)
		root.add_child(s)
		_box(s, Vector3(7.0, 0.4, 24.0), Vector3(0, h - 0.3, 0), _m(ArtStyle.sw("paper")))
		_box(s, Vector3(7.4, 0.2, 24.0), Vector3(0, h + 4.0, 0), _m(ArtStyle.sw("white"), 0.4, 0.3))
		for sz in [-10, 0, 10]:
			for sx in [-3.3, 3.3]:
				_box(s, Vector3(0.2, 4.2, 0.2), Vector3(sx, h + 1.9, sz), _m(ArtStyle.sw("stone_dark")))
		var stair := _box(s, Vector3(2.4, 0.3, h * 1.5), Vector3(4.8, h / 2, -h * 0.2), concrete)
		stair.rotation.x = atan2(h, h * 1.5)
		var l := Label3D.new()
		l.text = "🚇 %s  %s" % [str(st.get("name", "")), str(ln.get("id", ""))]
		l.font = UITheme.font_bold()
		l.font_size = 64
		l.pixel_size = 0.012
		l.outline_size = 12
		l.modulate = col.lightened(0.4)
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		l.position = Vector3(0, h + 5.2, 0)
		s.add_child(l)
		s.set_meta("station", st)
		s.add_to_group("metro_stations")
	# 列车
	var length := float(ln.get("length", 100))
	var spd := float(metro.get("speed", 16))
	var dwell := float(metro.get("dwell", 8))
	var cycle := (length / spd + dwell * (ln.get("stations", []) as Array).size()) * 2.0
	var headway := float(metro.get("headway", 90))
	var cnt := clampi(int(ceil(cycle / headway)), 1, 4)
	for i in cnt:
		var t := _train_mesh(col, 3)
		add_child(t)
		_trains.append({"node": t, "line": ln, "offset": i * headway, "cycle": cycle})


static func _nearest_on_path(path: Array, p: Vector2) -> Vector2:
	var best := Vector2(float(path[0][0]), float(path[0][1]))
	var bd := 1e9
	for i in range(path.size() - 1):
		var a := Vector2(float(path[i][0]), float(path[i][1]))
		var b := Vector2(float(path[i + 1][0]), float(path[i + 1][1]))
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		if q.distance_to(p) < bd:
			bd = q.distance_to(p)
			best = q
	return best


func _train_mesh(col: Color, cars: int) -> Node3D:
	var n := Node3D.new()
	var body := _m(ArtStyle.sw("white"), 0.35, 0.4)
	var win := _m(ArtStyle.sw("steel_blue"), 0.1, 0.2, 0.4)
	var band := _m(col, 0.4)
	for i in cars:
		var z := (i - (cars - 1) / 2.0) * 12.4
		_box(n, Vector3(2.9, 3.0, 12.0), Vector3(0, 1.9, z), body)
		_box(n, Vector3(2.95, 0.9, 10.6), Vector3(0, 2.4, z), win)
		_box(n, Vector3(2.95, 0.3, 12.0), Vector3(0, 1.2, z), band)
	_box(n, Vector3(2.4, 0.3, 0.1), Vector3(0, 2.9, cars * 6.2 + 0.05), _m(ArtStyle.sw("lamp_soft"), 0.3, 0, 3.0))
	return n


func _build_railway() -> void:
	var z := float(rail.get("z", -372))
	var h := float(rail.get("height", 7.0))
	var span: Array = rail.get("span", [-700, 700])
	var x0 := float(span[0])
	var x1 := float(span[1])
	var concrete := _m(ArtStyle.sw("silver"), 0.9)
	_box(self, Vector3(x1 - x0, 1.2, 8.0), Vector3((x0 + x1) / 2, h, z), concrete)
	for sx in [-1.2, 1.2]:
		_box(self, Vector3(x1 - x0, 0.2, 0.2), Vector3((x0 + x1) / 2, h + 0.7, z + sx), _m(ArtStyle.sw("slate"), 0.3, 0.8))
	var x := x0
	while x <= x1:
		_box(self, Vector3(2.0, h - 0.6, 2.0), Vector3(x, (h - 0.6) / 2, z), concrete)
		x += 30.0
	# 城际列车（6 节，白蓝涂装）
	_intercity = Node3D.new()
	var body := _m(ArtStyle.sw("white"), 0.3, 0.3)
	var stripe := _m(ArtStyle.sw("blue"), 0.4)
	var win := _m(ArtStyle.sw("charcoal"), 0.1, 0.2, 0.3)
	for i in 6:
		var cx := (i - 2.5) * 21.0
		_box(_intercity, Vector3(20.0, 3.6, 3.2), Vector3(cx, h + 2.6, 0), body)
		_box(_intercity, Vector3(18.0, 0.9, 3.25), Vector3(cx, h + 3.2, 0), win)
		_box(_intercity, Vector3(20.0, 0.35, 3.25), Vector3(cx, h + 2.0, 0), stripe)
	_intercity.position = Vector3(0, 0, z)
	add_child(_intercity)


## 列车在线路上的里程（往返）：t 为周期内真实秒
static func _dist_at(ln: Dictionary, t: float, spd: float, dwell: float) -> float:
	var stations: Array = ln.get("stations", [])
	var length := float(ln.get("length", 0))
	var half := length / spd + dwell * stations.size()
	var back := t > half
	var tt := fmod(t, half)
	var prev := 0.0
	var seq: Array = stations.map(func(s): return float(s.get("s", 0)))
	if back:
		seq = seq.map(func(s): return length - s)
		seq.reverse()
	for s in seq:
		var run := (float(s) - prev) / spd
		if tt < run:
			var d := prev + tt * spd
			return (length - d) if back else d
		tt -= run
		if tt < dwell:
			return (length - float(s)) if back else float(s)
		tt -= dwell
		prev = float(s)
	var d2 := minf(length, prev + tt * spd)
	return (length - d2) if back else d2


static func _at(path: Array, s: float) -> Array:
	var acc := 0.0
	for i in range(path.size() - 1):
		var a := Vector2(float(path[i][0]), float(path[i][1]))
		var b := Vector2(float(path[i + 1][0]), float(path[i + 1][1]))
		var seg := a.distance_to(b)
		if acc + seg >= s or i == path.size() - 2:
			var k := 0.0 if seg < 0.01 else clampf((s - acc) / seg, 0, 1)
			var q := a.lerp(b, k)
			return [q, atan2(b.x - a.x, b.y - a.y)]
		acc += seg
	return [Vector2(float(path[-1][0]), float(path[-1][1])), 0.0]


func _process(delta: float) -> void:
	if metro.is_empty():
		return
	var gt := State.game_t
	var spd := float(metro.get("speed", 16))
	var dwell := float(metro.get("dwell", 8))
	var h := float(metro.get("height", 9.0))
	for tr in _trains:
		var ln: Dictionary = tr["line"]
		var t := fmod(gt + float(tr["offset"]), float(tr["cycle"]))
		var s := _dist_at(ln, t, spd, dwell)
		var pr := _at(ln["path"], s)
		var p2: Vector2 = pr[0]
		var n: Node3D = tr["node"]
		var target := Vector3(p2.x, h + 0.6, p2.y)
		n.global_position = target if n.global_position.distance_to(target) > 30 else n.global_position.lerp(target, clampf(delta * 8.0, 0, 1))
		var back := t > float(tr["cycle"]) / 2.0
		n.rotation.y = lerp_angle(n.rotation.y, float(pr[1]) + (PI if back else 0.0), clampf(delta * 4.0, 0, 1))
	if _intercity:
		var span: Array = rail.get("span", [-700, 700])
		var L := float(span[1]) - float(span[0])
		var rs := float(rail.get("speed", 32))
		var ph := fmod(gt * rs, L * 2.0)
		var x := float(span[0]) + (ph if ph < L else L * 2.0 - ph)
		_intercity.position.x = x
	_update_ride(delta)


# ================================================================ 乘车 ====
func nearest_station(p: Vector3) -> Dictionary:
	var best := {}
	var bd := 30.0
	for n in get_tree().get_nodes_in_group("metro_stations"):
		var d := Vector2((n as Node3D).global_position.x - p.x, (n as Node3D).global_position.z - p.z).length()
		if d < bd:
			bd = d
			best = n.get_meta("station")
	return best


func riding() -> bool:
	return not _ride.is_empty()


func ride(frm: String, to: String) -> void:
	TownClient.request("metro_ride", {"from": frm, "to": to}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "")), "error")
			return
		State.toast.emit(str(m.get("text", "")), "ok")
		var ln: Dictionary = m["line"]
		var s0 := 0.0
		var s1 := 0.0
		var dest := Vector2.ZERO
		for st in ln.get("stations", []):
			if str(st["id"]) == frm:
				s0 = float(st["s"])
			if str(st["id"]) == to:
				s1 = float(st["s"])
				dest = Vector2(float(st["pos"][0]), float(st["pos"][1]))
		var train := _train_mesh(Color.html(str(ln.get("color", "#e03c3c"))), 3)
		add_child(train)
		_ride = {"line": ln, "s": s0, "s1": s1, "dir": 1.0 if s1 >= s0 else -1.0, "train": train, "dest": dest,
			"speed": float(m.get("speed", 16)), "h": float(m.get("height", 9)), "wait": 1.5}
		_cam.current = true
		life.player.visible = false
		life.player.set_physics_process(false)
		State.toast.emit("🚇 列车即将进站……", "info"))


func _update_ride(delta: float) -> void:
	if _ride.is_empty():
		return
	var train: Node3D = _ride["train"]
	if float(_ride["wait"]) > 0:
		_ride["wait"] = float(_ride["wait"]) - delta
	else:
		var s := float(_ride["s"]) + float(_ride["dir"]) * float(_ride["speed"]) * delta
		var done := (s >= float(_ride["s1"])) if float(_ride["dir"]) > 0 else (s <= float(_ride["s1"]))
		if done:
			s = float(_ride["s1"])
		_ride["s"] = s
		if done:
			_arrive()
			return
	var pr := _at(_ride["line"]["path"], float(_ride["s"]))
	var p2: Vector2 = pr[0]
	train.global_position = Vector3(p2.x, float(_ride["h"]) + 0.6, p2.y)
	train.rotation.y = float(pr[1]) + (0.0 if float(_ride["dir"]) > 0 else PI)
	var fwd := Vector3(sin(train.rotation.y), 0, cos(train.rotation.y))
	var want := train.global_position - fwd * 22.0 + Vector3(0, 8.0, 0) + train.global_transform.basis.x * 6.0
	_cam.global_position = _cam.global_position.lerp(want, clampf(delta * 3.0, 0, 1))
	_cam.look_at(train.global_position + fwd * 10.0)
	life.player.global_position = Vector3(p2.x, life.player.global_position.y, p2.y)


func _arrive() -> void:
	var dest: Vector2 = _ride["dest"]
	var train: Node3D = _ride["train"]
	get_tree().create_timer(3.0).timeout.connect(train.queue_free)
	_ride = {}
	var pos := Vector3(dest.x + 3.0, 0.5, dest.y + 3.0)
	TownClient.request("ride_end", {"pos": [pos.x, pos.z]}, func(_m): pass)
	life.player.visible = true
	life.player.set_physics_process(true)
	life.player.place_safely(pos)          # v80：落地探测 + 保护，避免下车掉进地里
	life.player.make_current()
	State.toast.emit("🚉 到站了，请带好随身物品", "ok")
	ride_done.emit(pos)


