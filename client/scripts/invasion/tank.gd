extends "res://scripts/invasion/vehicle_base.gd"
## 坦克「石猿」（v17）：W/S 前进后退 · A/D 原地转向（履带）· 鼠标转炮塔 · 左键主炮（抛物线 + 爆炸）· 右键同轴机枪
## 压过小怪直接碾碎；主炮后坐 + 炮口火光 + 地面冲击；可以参加「全城狂飙」

var _turret: Node3D
var _barrel: Node3D
var speed := 0.0
var _recoil := 0.0
var _track_acc := 0.0


func _ready() -> void:
	radius = 2.4
	aim_h = 1.6
	cam_dist = 12.0
	cam_height = 4.5


func _build_mesh() -> void:
	_box(Vector3(3.2, 1.1, 5.2), Vector3(0, 1.0, 0), "moss", 0.5)
	for s in [-1, 1]:
		_box(Vector3(0.8, 0.9, 5.6), Vector3(1.8 * s, 0.55, 0), "charcoal", 0.6)
		for i in 5:
			_cyl(0.38, 0.7, Vector3(1.8 * s, 0.45, -2.0 + i), "graphite", null, Vector3(0, 0, PI / 2))
	_turret = Node3D.new()
	_turret.position.y = 1.9
	_mesh.add_child(_turret)
	_box(Vector3(2.2, 0.8, 2.4), Vector3(0, 0, -0.1), "moss", 0.5, _turret)
	_box(Vector3(0.6, 0.35, 0.6), Vector3(0.6, 0.55, -0.4), "charcoal", 0.6, _turret)
	_barrel = Node3D.new()
	_barrel.position = Vector3(0, 0.1, 1.0)
	_turret.add_child(_barrel)
	_cyl(0.16, 3.2, Vector3(0, 0, 1.6), "stone_dark", _barrel, Vector3(PI / 2, 0, 0))
	_cyl(0.24, 0.5, Vector3(0, 0, 3.2), "charcoal", _barrel, Vector3(PI / 2, 0, 0))
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(3.6, 2.2, 5.4)
	cs.shape = bs
	cs.position.y = 1.1
	add_child(cs)


func _drive(delta: float) -> void:
	var thr := key(KEY_W) - key(KEY_S)
	var steer := key(KEY_A) - key(KEY_D)
	var top := float(spec.get("speed", 14)) * (1.4 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	speed = move_toward(speed, thr * top, (10.0 if thr != 0.0 else 14.0) * delta)
	rotation.y += steer * float(spec.get("turn", 1.6)) * delta
	var fwd := Vector3(sin(rotation.y), 0, cos(rotation.y))
	velocity.x = fwd.x * speed
	velocity.z = fwd.z * speed
	velocity.y = velocity.y - 24.0 * delta if not is_on_floor() else -1.0
	move_and_slide()
	# 炮塔跟随镜头方向；炮管俯仰跟随准星
	var want_yaw := yaw_cam + PI - rotation.y
	_turret.rotation.y = lerp_angle(_turret.rotation.y, want_yaw, clampf(delta * 4.0, 0, 1))
	_barrel.rotation.x = lerpf(_barrel.rotation.x, clampf(-pitch_cam * 0.6 - 0.05, -0.2, 0.5), clampf(delta * 5, 0, 1))
	_recoil = move_toward(_recoil, 0.0, delta * 3.0)
	_barrel.position.z = 1.0 - _recoil
	# 碾压小怪
	if absf(speed) > 4.0:
		for n in Hitbox.circle(get_tree(), global_position + fwd * 2.5, 2.2, "player"):
			if n.has_method("take_hit") and not n.get("boss"):
				n.take_hit(50.0 * dmg_mult * absf(speed) / top, 20.0, global_position, true)
	# 履带尘土
	if absf(speed) > 3.0 and Engine.get_physics_frames() % 6 == 0:
		Juice.dust(global_position - fwd * 2.6)
	# v20：履带印——每前进 1.2 米在两侧履带下各留一段
	_track_acc += absf(speed) * delta
	if _track_acc > 1.2 and is_on_floor():
		_track_acc = 0.0
		var side := Vector3(cos(rotation.y), 0, -sin(rotation.y))
		for s in [-1.3, 1.3]:
			ground_mark(global_position + side * s - fwd * 1.8, rotation.y, Vector2(0.7, 1.3), 0.4, 10.0)
	State.set_meta("speed_lines", clampf((absf(speed) - 12.0) / 10.0, 0.0, 0.6))


func _muzzle_pos() -> Vector3:
	var yaw := rotation.y + _turret.rotation.y
	return global_position + Vector3(0, 2.1, 0) + Vector3(sin(yaw), 0, cos(yaw)) * 4.6


func _fire_primary() -> void:
	var m: Dictionary = spec.get("main", {"dmg": 140, "radius": 6.0, "cd": 1.6, "speed": 60})
	_cd1 = float(m.get("cd", 1.6))
	var from := _muzzle_pos()
	shoot_shell(from, aim_point(220.0), float(m.get("speed", 60)), float(m.get("dmg", 140)), float(m.get("radius", 6.0)), true, "amber")
	_recoil = 0.8
	Juice.shake(0.18, 0.25)
	Juice.play("door", 0.45)
	# 后坐：车身被向后推
	speed -= 3.0 * cos(_turret.rotation.y)
	FX.spark(get_parent(), from, ArtStyle.sw("lamp_warm"))


func _fire_secondary() -> void:
	var g: Dictionary = spec.get("mg", {"dmg": 6, "rate": 12})
	_cd2 = 1.0 / float(g.get("rate", 12))
	hitscan(_muzzle_pos() - Vector3(0, 0.3, 0), aim_point(), float(g.get("dmg", 6)), "lamp_warm")
	Juice.play("switch", 2.0)


func _armor() -> float:
	return 0.6
