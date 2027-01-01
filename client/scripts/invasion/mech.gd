extends "res://scripts/invasion/vehicle_base.gd"
## 机甲「镇海」（v17）：WASD 行走 · Shift 喷射冲刺 · 空格跳跃喷射 · 左键双联机炮 · 右键多目标导弹 · Q 能量护盾
## 质感：脚步震屏 + 尘土、落地冲击波、喷射尾焰、座舱视角（镜头更高更远）

var _jump_v := 0.0
var _step_t := 0.0
var _shield_t := 0.0
var _shield: MeshInstance3D
var _legs: Array = []
var _jet: CPUParticles3D
var _foot := 0


func _ready() -> void:
	radius = 2.2
	aim_h = 3.2
	cam_dist = 14.0
	cam_height = 6.0


func _build_mesh() -> void:
	# 躯干 + 驾驶舱 + 肩炮 + 双腿（程序化，参考"东方机甲"：青铜 + 朱红）
	_box(Vector3(2.6, 1.8, 1.8), Vector3(0, 4.0, 0), "stone_dark", 0.7)
	_box(Vector3(1.4, 0.9, 1.0), Vector3(0, 4.6, 0.9), "glass", 0.3)
	_box(Vector3(3.2, 0.5, 1.2), Vector3(0, 5.0, -0.1), "brick", 0.6)
	for s in [-1, 1]:
		_box(Vector3(0.7, 0.7, 1.8), Vector3(1.9 * s, 5.2, 0.2), "charcoal", 0.8)
		_cyl(0.16, 1.6, Vector3(1.9 * s, 5.2, 1.3), "gold", null, Vector3(PI / 2, 0, 0))
		var leg := Node3D.new()
		leg.position = Vector3(0.8 * s, 3.1, 0)
		_mesh.add_child(leg)
		_box(Vector3(0.8, 1.6, 0.9), Vector3(0, -0.8, 0), "stone_dark", 0.7, leg)
		_box(Vector3(0.7, 1.4, 0.8), Vector3(0, -2.2, 0.2), "charcoal", 0.7, leg)
		_box(Vector3(1.1, 0.35, 1.6), Vector3(0, -3.0, 0.3), "brick", 0.6, leg)
		_legs.append(leg)
	var cs := CollisionShape3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = 1.4
	sh.height = 5.4
	cs.shape = sh
	cs.position.y = 2.7
	add_child(cs)
	_shield = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 3.6
	sm.height = 7.2
	_shield.mesh = sm
	_shield.material_override = FX.glow(ArtStyle.sw("lamp_cool"), 1.2, 0.25)
	_shield.position.y = 3.0
	_shield.visible = false
	add_child(_shield)
	_jet = CPUParticles3D.new()
	_jet.amount = 40
	_jet.lifetime = 0.35
	_jet.direction = Vector3.DOWN
	_jet.spread = 15
	_jet.initial_velocity_min = 8
	_jet.initial_velocity_max = 12
	_jet.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.5, 0.5)
	_jet.mesh = q
	var jm := FX.glow(ArtStyle.sw("lamp_cool"), 4.0, 0.8)
	jm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_jet.material_override = jm
	_jet.position = Vector3(0, 3.2, -1.0)
	_jet.emitting = false
	add_child(_jet)


func _drive(delta: float) -> void:
	var fwd := Vector3(-sin(yaw_cam), 0, -cos(yaw_cam))
	var right := Vector3(cos(yaw_cam), 0, -sin(yaw_cam))
	var inp := fwd * (key(KEY_W) - key(KEY_S)) + right * (key(KEY_D) - key(KEY_A))
	var dash := Input.is_key_pressed(KEY_SHIFT)
	var spd := float(spec.get("dash", 22)) if dash else float(spec.get("speed", 9))
	var want := inp.normalized() * spd if inp.length() > 0.1 else Vector3.ZERO
	velocity.x = lerpf(velocity.x, want.x, clampf(delta * (6.0 if dash else 4.0), 0, 1))
	velocity.z = lerpf(velocity.z, want.z, clampf(delta * (6.0 if dash else 4.0), 0, 1))
	# 身体朝向跟随镜头（机甲上半身 = 炮口方向）
	rotation.y = lerp_angle(rotation.y, yaw_cam + PI, clampf(delta * 5.0, 0, 1))
	var on_floor := is_on_floor()
	if Input.is_key_pressed(KEY_SPACE) and on_floor:
		velocity.y = 13.0
		Juice.play("door", 0.5)
	var was_air := not on_floor
	velocity.y = velocity.y - 26.0 * delta if not on_floor else -0.5
	if Input.is_key_pressed(KEY_SPACE) and not on_floor and velocity.y < 0.0:
		velocity.y = maxf(velocity.y, -3.0)     # 喷射悬停
	_jet.emitting = dash or (not on_floor and Input.is_key_pressed(KEY_SPACE))
	var fall := velocity.y
	move_and_slide()
	if was_air and is_on_floor() and fall < -12.0:
		FX.explode(get_parent(), global_position, 5.0, 40.0 * dmg_mult, "player", false)
	# 步伐：腿摆动 + 每一步震屏 + 尘土
	var hs := Vector2(velocity.x, velocity.z).length()
	_step_t += delta * hs * 0.35
	for i in _legs.size():
		(_legs[i] as Node3D).rotation.x = sin(_step_t * 2.0 + i * PI) * 0.45 * clampf(hs / 9.0, 0, 1)
	if hs > 2.0 and fmod(_step_t, PI / 2.0) < delta * hs * 0.35 and on_floor:
		Juice.shake(0.06, 0.1)
		# v20：落脚的那只脚扬尘 + 留足迹 + 低沉的脚步声
		_foot = 1 - _foot
		var side := Vector3(cos(rotation.y), 0, -sin(rotation.y)) * (0.8 if _foot == 0 else -0.8)
		var fp := global_position + side + Vector3(sin(rotation.y), 0, cos(rotation.y)) * 0.3
		Juice.dust(fp)
		ground_mark(fp, rotation.y, Vector2(1.1, 1.6), 0.5, 12.0)
		Juice.play("door", 0.45 + randf() * 0.05)
	# 护盾
	if _shield_t > 0.0:
		_shield_t -= delta
		_shield.visible = true
		_shield.rotation.y += delta * 2.0
	else:
		_shield.visible = false


func _fire_primary() -> void:
	var c: Dictionary = spec.get("cannon", {"dmg": 10, "rate": 10})
	_cd1 = 1.0 / float(c.get("rate", 10))
	var to := aim_point()
	for s: int in [-1, 1]:
		var from: Vector3 = global_position + Vector3(0, 5.2, 0) + Vector3(cos(rotation.y), 0, -sin(rotation.y)) * 1.9 * float(s) + Vector3(sin(rotation.y), 0, cos(rotation.y)) * 2.0
		hitscan(from, to, float(c.get("dmg", 10)), "lamp_warm")
		FX.muzzle(get_parent(), from, ArtStyle.sw("lamp_warm"))
	Juice.shake(0.02, 0.05)
	Juice.play("switch", 1.6)


func _fire_secondary() -> void:
	var m: Dictionary = spec.get("missiles", {"dmg": 60, "count": 6, "cd": 7.0, "radius": 3.5})
	_cd2 = float(m.get("cd", 7.0))
	# 锁定准星附近最多 count 个目标
	var targets := []
	var main := aim_target(160.0)
	if main:
		targets.append(main)
	for n in get_tree().get_nodes_in_group("monsters"):
		if targets.size() >= int(m.get("count", 6)):
			break
		if is_instance_valid(n) and bool(n.get("alive")) and n not in targets and n.global_position.distance_to(global_position) < 90.0:
			targets.append(n)
	for i in int(m.get("count", 6)):
		var t: Node3D = targets[i % targets.size()] if not targets.is_empty() else null
		var from := global_position + Vector3(0, 6.0, 0) + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
		var to: Vector3 = (t.global_position if t else aim_point()) + Vector3(0, 1, 0)
		get_tree().create_timer(i * 0.08).timeout.connect(func():
			if is_instance_valid(self):
				shoot_shell(from, from + Vector3(0, 12, 0) + (to - from) * 0.2, 36.0, float(m.get("dmg", 60)), float(m.get("radius", 3.5)), false, "coral", t))
	Juice.play("chime", 0.6)


func _skill() -> void:
	var s: Dictionary = spec.get("shield", {"time": 3.0, "cd": 12.0})
	_shield_t = float(s.get("time", 3.0))
	_cd_skill = float(s.get("cd", 12.0))
	Juice.play("chime", 1.2)


func _armor() -> float:
	return 0.15 if _shield_t > 0.0 else 0.8
