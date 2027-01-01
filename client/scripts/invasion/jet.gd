extends "res://scripts/invasion/vehicle_base.gd"
## 战机「灯塔之翼」（v17）：W/S 油门 · 鼠标俯仰 / 偏航 · A/D 翻滚 · 左键机炮 · 右键追踪导弹 · Shift 加力（音爆 + FOV）
## 起飞：停着时按 W 滑跑，速度 > 25 自动拉起；低于 12 会失速下坠

var throttle := 0.3
var speed := 0.0
var _roll := 0.0
var _flame: CPUParticles3D
var _boom_done := false


func _ready() -> void:
	radius = 2.2
	aim_h = 1.0
	cam_dist = 13.0
	cam_height = 3.0


func _build_mesh() -> void:
	_box(Vector3(1.0, 0.9, 6.0), Vector3(0, 1.0, 0), "silver", 0.8)
	_box(Vector3(0.7, 0.5, 1.4), Vector3(0, 1.5, 1.2), "glass", 0.3)
	_box(Vector3(8.0, 0.14, 1.8), Vector3(0, 1.0, -0.3), "fog_blue", 0.7)
	_box(Vector3(3.2, 0.12, 1.0), Vector3(0, 1.1, -2.6), "fog_blue", 0.7)
	_box(Vector3(0.12, 1.3, 1.0), Vector3(0, 1.7, -2.6), "red", 0.5)
	for s in [-1, 1]:
		_box(Vector3(0.18, 0.18, 1.0), Vector3(3.9 * s, 0.95, -0.3), "red", 0.5)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(3.0, 1.4, 6.0)
	cs.shape = bs
	cs.position.y = 1.0
	add_child(cs)
	_flame = CPUParticles3D.new()
	_flame.amount = 50
	_flame.lifetime = 0.25
	_flame.direction = Vector3(0, 0, -1)
	_flame.spread = 6
	_flame.initial_velocity_min = 20
	_flame.initial_velocity_max = 30
	_flame.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 0.6)
	_flame.mesh = q
	var fm := FX.glow(ArtStyle.sw("orange"), 5.0, 0.8)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_flame.material_override = fm
	_flame.position = Vector3(0, 1.0, -3.1)
	add_child(_flame)


func _unhandled_input(ev: InputEvent) -> void:
	# 战机：鼠标直接控制俯仰 / 偏航（而不是镜头）
	if driver and ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		rotation.y -= mm.relative.x * 0.003
		rotation.x = clampf(rotation.x + mm.relative.y * 0.003, -1.2, 1.2)
		get_viewport().set_input_as_handled()
		return
	super._unhandled_input(ev)


func _drive(delta: float) -> void:
	throttle = clampf(throttle + (key(KEY_W) - key(KEY_S)) * delta * 0.8, 0.0, 1.0)
	var boost := Input.is_key_pressed(KEY_SHIFT)
	var top := float(spec.get("boost", 75)) if boost else float(spec.get("speed", 45))
	speed = move_toward(speed, throttle * top, (30.0 if boost else 12.0) * delta)
	_roll = lerpf(_roll, (key(KEY_A) - key(KEY_D)) * 0.9, clampf(delta * 4.0, 0, 1))
	rotation.y += _roll * delta * 1.2          # 翻滚带动转向
	_mesh.rotation.z = _roll
	var fwd := Vector3(sin(rotation.y) * cos(rotation.x), -sin(rotation.x), cos(rotation.y) * cos(rotation.x))
	var on_floor := is_on_floor()
	if on_floor and speed < 25.0:
		rotation.x = lerpf(rotation.x, 0.0, clampf(delta * 4, 0, 1))
		velocity = Vector3(fwd.x, 0, fwd.z) * speed + Vector3(0, -1, 0)
	else:
		velocity = fwd * speed
		if speed < 12.0:
			velocity.y -= 18.0 * (1.0 - speed / 12.0)      # 失速
	move_and_slide()
	# 撞地 / 撞楼：高速碰撞受伤
	if get_slide_collision_count() > 0 and speed > 30.0 and not on_floor:
		take_enemy_hit(speed * 2.0, global_position, true, null)
		speed *= 0.4
	_flame.emitting = throttle > 0.2
	_flame.amount = 50 if boost else 25
	if boost and speed > 60.0 and not _boom_done:
		_boom_done = true
		Juice.shake(0.12, 0.3)
		Juice.play("door", 0.3)
		Juice.float_text(global_position + Vector3(0, 3, 0), "音爆！", ArtStyle.sw("lamp_cool"), 56)
	elif speed < 55.0:
		_boom_done = false
	State.set_meta("speed_lines", clampf((speed - 40.0) / 30.0, 0.0, 1.0))
	yaw_cam = rotation.y + PI
	pitch_cam = -0.15 - rotation.x * 0.5
	cam.fov = lerpf(cam.fov, 88.0 if boost else 72.0, clampf(delta * 3, 0, 1))


func _nose() -> Vector3:
	return global_position + Vector3(0, 1.0, 0) + Vector3(sin(rotation.y) * cos(rotation.x), -sin(rotation.x), cos(rotation.y) * cos(rotation.x)) * 3.4


func _fire_primary() -> void:
	var g: Dictionary = spec.get("gun", {"dmg": 8, "rate": 14})
	_cd1 = 1.0 / float(g.get("rate", 14))
	var dir := (_nose() - global_position - Vector3(0, 1.0, 0)).normalized()
	hitscan(_nose(), _nose() + dir * 180.0, float(g.get("dmg", 8)), "lamp_warm")
	Juice.play("switch", 2.2)


func _fire_secondary() -> void:
	var m: Dictionary = spec.get("missiles", {"dmg": 90, "count": 2, "cd": 5.0, "radius": 4.0})
	_cd2 = float(m.get("cd", 5.0))
	var t := aim_target(250.0)
	for i in int(m.get("count", 2)):
		var side := 1.0 if i % 2 == 0 else -1.0
		var from := global_position + Vector3(cos(rotation.y), 0, -sin(rotation.y)) * 3.0 * side + Vector3(0, 0.8, 0)
		var dir := (_nose() - global_position - Vector3(0, 1.0, 0)).normalized()
		shoot_shell(from, from + dir * 50.0, speed + 40.0, float(m.get("dmg", 90)), float(m.get("radius", 4.0)), false, "coral", t)
	Juice.play("chime", 0.5)
