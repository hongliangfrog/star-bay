extends CharacterBody3D
## 主人公驾驶的车辆：街机手感的运动学车辆（油门 / 刹车 / 转向 / 手刹），碰撞减速不翻车；
## 限速与红绿灯检测后上报违章；停车时向服务器结算。

const CarMesh := preload("res://scripts/vehicle/car_mesh.gd")

signal exited(pos: Vector3, heading: float)

var car: Dictionary = {}
var spec: Dictionary = {}
var mesh: Node3D
var speed := 0.0
var heading := 0.0
var driver: Node3D          # 玩家控制器（上车后隐藏）
var cam_pivot: Node3D
var cam: Camera3D
var max_speed := 16.0       # 米 / 真实秒
var accel := 9.0
var turn := 2.2
var speed_limit := 13.0     # 超过即超速
var _send_acc := 0.0
var _violation_cd := 0.0
var _braking := false
var traffic: Node           # 交通信号管理器
var _horn_cd := 0.0
var _lights_on := false


func setup(c: Dictionary, s: Dictionary) -> void:
	car = c
	spec = s
	max_speed = float(s.get("max_speed", 16))
	accel = float(s.get("accel", 9))
	turn = float(s.get("turn", 2.2))
	collision_layer = 8
	collision_mask = 1 | 2          # v80：撞到街上的车流 / 停着的车会被挡住（原先直接穿过）
	var body: Dictionary = s.get("body", {})
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(float(body.get("wid", 1.8)), 1.2, float(body.get("len", 4.2)))
	cs.shape = bx
	cs.position.y = 0.9
	add_child(cs)
	mesh = CarMesh.build(c, s)
	add_child(mesh)
	var p: Array = c.get("pos", [0, 0])
	global_position = Vector3(float(p[0]), 0.2, float(p[1]))
	heading = float(c.get("heading", 0.0))
	rotation.y = heading
	cam_pivot = Node3D.new()
	cam_pivot.position = Vector3(0, 2.2, 0)
	add_child(cam_pivot)
	cam = Camera3D.new()
	cam.fov = 65
	cam.far = 1500
	cam.position = Vector3(0, 2.0, -8.5)
	cam_pivot.add_child(cam)
	cam.look_at_from_position(cam.global_position, global_position + Vector3(0, 1.2, 0))
	set_physics_process(false)


func enter(p: Node3D) -> void:
	driver = p
	set_physics_process(true)
	cam.current = true
	cam.rotation = Vector3(-0.18, PI, 0)


func leave() -> void:
	set_physics_process(false)
	speed = 0.0
	var side := global_transform.basis.x * 2.2
	exited.emit(global_position + side, heading)
	driver = null


func _physics_process(delta: float) -> void:
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	var throttle := 0.0
	var steer := 0.0
	var hand := false
	if not typing:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			throttle += 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			throttle -= 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			steer += 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			steer -= 1
		hand = Input.is_key_pressed(KEY_SPACE)
	_braking = (throttle < 0 and speed > 0.5) or hand
	if throttle > 0:
		speed = move_toward(speed, max_speed, accel * delta)
	elif throttle < 0:
		speed = move_toward(speed, -max_speed * 0.35, (accel * 1.8 if speed > 0 else accel * 0.8) * delta)
	else:
		speed = move_toward(speed, 0.0, 3.0 * delta)
	if hand:
		speed = move_toward(speed, 0.0, 14.0 * delta)
	# 转向随速度变化（低速也能打方向，高速更稳）
	var k := clampf(absf(speed) / 6.0, 0.0, 1.0) * (1.0 - clampf(absf(speed) / (max_speed * 1.6), 0, 0.45))
	heading += steer * turn * k * delta * signf(speed if absf(speed) > 0.1 else 1.0) * (1.4 if hand else 1.0)
	rotation.y = heading
	var fwd := Vector3(sin(heading), 0, cos(heading))
	velocity = fwd * speed
	velocity.y = -1.0
	move_and_slide()
	# v7：撞飞路边的锥桶 / 垃圾桶（有冲量与音效），撞墙才减速
	if absf(speed) > 3.0:
		var sc = get_tree().get_first_node_in_group("scenery")
		if sc and Engine.get_physics_frames() % 3 == 0:
			var hit: int = sc.knock_near(global_position + fwd * 2.4, velocity)
			if hit > 0:
				speed *= 0.92
				var s = get_tree().get_first_node_in_group("sfx")
				if s:
					s.play("door", 0.8)
	if get_slide_collision_count() > 0:
		var solid := false
		for i in get_slide_collision_count():
			if not (get_slide_collision(i).get_collider() is RigidBody3D):
				solid = true
		if solid:
			speed *= 0.6        # 撞到墙：减速，不做伤害
	# 鸣笛（H）：附近行人会被吓一跳
	if not typing and Input.is_key_pressed(KEY_H) and _horn_cd <= 0.0:
		_horn_cd = 0.8
		var s2 = get_tree().get_first_node_in_group("sfx")
		if s2:
			s2.play("horn")
		for c in get_tree().get_nodes_in_group("characters"):
			if (c as Node3D).global_position.distance_to(global_position) < 14.0 and c.has_method("_set_bubble"):
				c.call("_set_bubble", ["吓我一跳！", "按什么喇叭！", "慢点开！", "😱"][randi() % 4], State.game_t + 3.0, "say")
	_horn_cd -= delta
	global_position.y = 0.2
	# 车轮转动
	var wheels := mesh.get_node_or_null("Wheels")
	if wheels:
		for wmi in wheels.get_children():
			# v26：套件车轮绕车身 X 轴滚动；程序化圆柱（已绕 Z 转 90°）绕本地 Y
			if wmi.has_meta("kit_wheel"):
				wmi.rotate_x(speed * delta / 0.36)
			else:
				wmi.rotate_object_local(Vector3.UP, speed * delta / 0.36)
	# 镜头跟随（带一点滞后）
	cam_pivot.rotation.y = lerp_angle(cam_pivot.rotation.y, 0.0, clampf(delta * 3.0, 0, 1))
	CarMesh.set_lights(mesh, State.get_meta("night", 0.0) if State.has_meta("night") else 0.0, _braking)
	# 上报
	_send_acc += delta
	if _send_acc > 0.1 and driver != null:
		_send_acc = 0.0
		driver.send_drive_pos(global_position, heading)
	_check_rules(delta)


func _check_rules(delta: float) -> void:
	_violation_cd -= delta
	if _violation_cd > 0:
		return
	if absf(speed) > speed_limit * 1.25:
		_violation_cd = 12.0
		TownClient.request("vehicle_violation", {"kind": "speeding"}, _on_violation)
		return
	if traffic != null and traffic.has_method("is_red_crossing") and absf(speed) > 3.0:
		if traffic.is_red_crossing(global_position, Vector3(sin(heading), 0, cos(heading))):
			_violation_cd = 12.0
			TownClient.request("vehicle_violation", {"kind": "red_light"}, _on_violation)


func _on_violation(msg: Dictionary) -> void:
	var fine := float(msg.get("fine", 0))
	if fine > 0:
		State.toast.emit("🚨 被罚款 %d 镇币！" % int(fine), "error")
	else:
		State.toast.emit("⚠ 注意交通规则（这次没被抓到）", "error")


func kmh() -> float:
	return absf(speed) * 3.6 * 1.0


