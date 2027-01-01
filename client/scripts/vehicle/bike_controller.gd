extends CharacterBody3D
## 两轮车（v4）：自行车 / 电动车 / 共享单车。倾斜过弯、踏板动画、铃铛（R）；可走人行道和绿道。
## 骑行时主人公的人形挂在车上播放 ride 动画；位置由 player.send_drive_pos 上报（mode = bike / ebike）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
signal exited(pos: Vector3, heading: float)

var kind := "bike"            # bike | ebike | share
var spec: Dictionary = {}
var rider: Node3D             # player_controller
var mesh: Node3D
var _frame: Node3D
var _wheels: Array = []
var _pedal: Node3D
var cam_pivot: Node3D
var cam: Camera3D
var speed := 0.0
var heading := 0.0
var lean := 0.0
var max_speed := 7.5
var accel := 4.0
var turn := 2.6
var _send_acc := 0.0


func setup(k: String, s: Dictionary, pos: Vector3, h: float) -> void:
	kind = k
	spec = s
	max_speed = float(s.get("max_speed", 7.5))
	accel = float(s.get("accel", 4.0))
	turn = float(s.get("turn", 2.6))
	collision_layer = 8
	collision_mask = 1 | 2          # v80：撞到街上的车流 / 停着的车会被挡住
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.6
	cs.shape = cap
	cs.rotation.x = PI / 2
	cs.position.y = 0.6
	add_child(cs)
	_build()
	global_position = Vector3(pos.x, 0.2, pos.z)
	heading = h
	rotation.y = h
	cam_pivot = Node3D.new()
	cam_pivot.position = Vector3(0, 1.8, 0)
	add_child(cam_pivot)
	cam = Camera3D.new()
	cam.fov = 64
	cam.far = 1500
	cam.position = Vector3(0, 1.4, -5.2)
	cam.rotation = Vector3(-0.16, PI, 0)
	cam_pivot.add_child(cam)
	set_physics_process(false)


func _mat(c: Color, rough := 0.5, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _part(p: Node3D, mesh_: Mesh, m: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh_
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	p.add_child(mi)
	return mi


func _tube(p: Node3D, a: Vector3, b: Vector3, r: float, m: Material) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = a.distance_to(b)
	c.radial_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = m
	p.add_child(mi)
	var mid := (a + b) / 2
	var up := (b - a).normalized()
	var side := up.cross(Vector3.RIGHT)
	if side.length() < 0.01:
		side = up.cross(Vector3.FORWARD)
	side = side.normalized()
	mi.transform = Transform3D(Basis(up.cross(side).normalized(), up, side), mid)


func _build() -> void:
	mesh = Node3D.new()
	add_child(mesh)
	_frame = Node3D.new()
	mesh.add_child(_frame)
	var col: Color = {"bike": ArtStyle.sw("blue"), "ebike": ArtStyle.sw("amber"), "share": Color(0.95, 0.85, 0.2)}.get(kind, ArtStyle.sw("blue"))
	var fm := _mat(col, 0.35, 0.3)
	var dark := _mat(ArtStyle.sw("black"), 0.6)
	var steel := _mat(ArtStyle.sw("silver"), 0.25, 0.8)
	# 车轮
	for z in [-0.55, 0.55]:
		var w := Node3D.new()
		w.position = Vector3(0, 0.34, z)
		_frame.add_child(w)
		var tor := TorusMesh.new()
		tor.inner_radius = 0.27
		tor.outer_radius = 0.34
		tor.rings = 16
		tor.ring_segments = 6
		_part(w, tor, dark, Vector3.ZERO, Vector3(0, 0, PI / 2))
		for i in 3:
			var sp := BoxMesh.new()
			sp.size = Vector3(0.01, 0.56, 0.015)
			_part(w, sp, steel, Vector3.ZERO, Vector3(i * PI / 3, 0, 0))
		_wheels.append(w)
	# 车架
	var bb := Vector3(0, 0.36, -0.05)
	var seat := Vector3(0, 0.95, -0.25)
	var head := Vector3(0, 0.95, 0.4)
	_tube(_frame, Vector3(0, 0.34, -0.55), bb, 0.022, fm)
	_tube(_frame, bb, seat, 0.025, fm)
	_tube(_frame, bb, head, 0.028, fm)
	_tube(_frame, seat, head, 0.025, fm)
	_tube(_frame, Vector3(0, 0.34, -0.55), seat, 0.018, fm)
	_tube(_frame, head, Vector3(0, 0.34, 0.55), 0.02, steel)
	# 车把 / 坐垫
	var bar := BoxMesh.new()
	bar.size = Vector3(0.56, 0.035, 0.035)
	_part(_frame, bar, dark, head + Vector3(0, 0.12, 0))
	var sd := BoxMesh.new()
	sd.size = Vector3(0.14, 0.05, 0.26)
	_part(_frame, sd, dark, seat + Vector3(0, 0.05, 0))
	# 踏板
	_pedal = Node3D.new()
	_pedal.position = bb
	_frame.add_child(_pedal)
	for s in [-1, 1]:
		var crank := BoxMesh.new()
		crank.size = Vector3(0.02, 0.17, 0.03)
		_part(_pedal, crank, steel, Vector3(0.1 * s, 0.085 * s, 0))
	if kind == "ebike":
		var bat := BoxMesh.new()
		bat.size = Vector3(0.12, 0.14, 0.4)
		_part(_frame, bat, _mat(ArtStyle.sw("ink")), Vector3(0, 0.62, 0.1))
	if kind == "share":
		var basket := BoxMesh.new()
		basket.size = Vector3(0.32, 0.2, 0.26)
		_part(_frame, basket, _mat(ArtStyle.sw("mist"), 0.7), head + Vector3(0, 0.02, 0.2))
	# 车灯
	var lamp := SphereMesh.new()
	lamp.radius = 0.04
	lamp.height = 0.08
	var lm := _mat(ArtStyle.sw("lamp_soft"))
	lm.emission_enabled = true
	lm.emission = ArtStyle.sw("lamp_soft")
	lm.emission_energy_multiplier = 3.0
	_part(_frame, lamp, lm, head + Vector3(0, 0.02, 0.1))


func enter(p: Node3D) -> void:
	rider = p
	set_physics_process(true)
	cam.current = true
	# 人形挂到车上
	var av: Node3D = p.avatar
	av.get_parent().remove_child(av)
	mesh.add_child(av)
	av.position = Vector3(0, 0.1, -0.2)
	av.rotation = Vector3.ZERO
	av.visible = true
	av.set_local_anim("ride")


func leave() -> void:
	set_physics_process(false)
	speed = 0.0
	if rider:
		var av: Node3D = rider.avatar
		mesh.remove_child(av)
		rider.add_child(av)
		av.position = Vector3.ZERO
		av.rotation = Vector3(0, heading, 0)
	var side := global_transform.basis.x * 1.2
	exited.emit(global_position + side, heading)
	rider = null
	lean = 0.0
	_frame.rotation.z = 0.0


func _physics_process(delta: float) -> void:
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	var throttle := 0.0
	var steer := 0.0
	if not typing:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			throttle += 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			throttle -= 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			steer += 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			steer -= 1
	var sprint := Input.is_key_pressed(KEY_SHIFT) and kind != "ebike"
	var top := max_speed * (1.25 if sprint else 1.0)
	if throttle > 0:
		speed = move_toward(speed, top, accel * delta)
	elif throttle < 0:
		speed = move_toward(speed, 0.0, accel * 2.5 * delta)
	else:
		speed = move_toward(speed, 0.0, 1.2 * delta)
	var k := clampf(speed / 2.0, 0.0, 1.0)
	heading += steer * turn * k * delta
	rotation.y = heading
	lean = lerpf(lean, -steer * clampf(speed / max_speed, 0, 1) * 0.35, clampf(delta * 5.0, 0, 1))
	_frame.rotation.z = lean
	velocity = Vector3(sin(heading), 0, cos(heading)) * speed
	velocity.y = -1.0
	move_and_slide()
	if get_slide_collision_count() > 0:
		speed *= 0.5
	global_position.y = 0.2
	for w in _wheels:
		(w as Node3D).rotate_x(speed * delta / 0.34)
	_pedal.rotate_x(speed * delta / 0.5 * (1.0 if kind != "ebike" or throttle > 0 else 0.0))
	cam_pivot.rotation.y = lerp_angle(cam_pivot.rotation.y, 0.0, clampf(delta * 3.0, 0, 1))
	_send_acc += delta
	if _send_acc > 0.12 and rider != null:
		_send_acc = 0.0
		rider.global_position = Vector3(global_position.x, rider.global_position.y, global_position.z)
		TownClient.send({"type": "player_pos", "pos": [snappedf(global_position.x, 0.01), snappedf(global_position.z, 0.01)],
			"heading": snappedf(heading, 0.001), "mode": "ebike" if kind == "ebike" else "bike", "anim": "ride"})


func ring() -> void:
	State.toast.emit("🔔 叮铃铃～", "info")


func kmh() -> float:
	return absf(speed) * 3.6


