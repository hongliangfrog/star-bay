extends "res://scripts/invasion/vehicle_base.gd"
## 突击赛车「追风」（v22）：保卫战里的赛车——用车身撞怪。
##   W/S 油门刹车 · A/D 转向 · 空格 手刹漂移 · Shift 氮气 · 左键 车顶机枪 · Q 氮气冲撞（3 秒无敌冲撞，冷却 10 秒）
##   撞头 = 眩晕 3 秒 + 暴击；撞尾 = 断尾掉升级素材；漂移角 > 20° 擦地火花 + 轮胎印
##   物理：drift_physics.gd（魔术公式轮胎 + 空气阻力 + 向心拉扯）

const DriftPhysics := preload("res://scripts/vehicle/drift_physics.gd")
const SkidFX := preload("res://scripts/vehicle/skid_fx.gd")

var _phys := DriftPhysics.new()
var _skid: SkidFX
var _body: Node3D
var _ram_cd := 0.0
var _boost_t := 0.0
var nitro := 100.0


func _ready() -> void:
	radius = 1.6
	aim_h = 1.0
	cam_dist = 9.0
	cam_height = 3.2
	_phys.mass = 900.0
	_phys.drive_force = 14000.0
	_phys.top_speed = float(spec.get("speed", 30)) if not spec.is_empty() else 30.0


func _build_mesh() -> void:
	_body = Node3D.new()
	_mesh.add_child(_body)
	_box(Vector3(2.0, 0.55, 3.8), Vector3(0, 0.75, 0), "signal_red", 0.6, _body)
	_box(Vector3(1.4, 0.5, 1.4), Vector3(0, 1.25, -0.3), "charcoal", 0.5, _body)
	_box(Vector3(2.2, 0.12, 0.5), Vector3(0, 1.2, -1.9), "charcoal", 0.6, _body)     # 尾翼
	_box(Vector3(2.1, 0.35, 0.3), Vector3(0, 0.55, 2.0), "graphite", 0.8, _body)     # 撞角
	for x in [-1.05, 1.05]:
		for z in [-1.3, 1.3]:
			_cyl(0.42, 0.4, Vector3(x, 0.42, z), "graphite", _body, Vector3(0, 0, PI / 2))
	_cyl(0.08, 1.0, Vector3(0, 1.65, 0.1), "stone_dark", _body, Vector3(PI / 2, 0, 0))   # 机枪
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.1, 1.2, 4.0)
	cs.shape = bs
	cs.position.y = 0.7
	add_child(cs)
	floor_max_angle = deg_to_rad(40)


func _drive(delta: float) -> void:
	if _skid == null:
		_skid = SkidFX.new()
		add_child(_skid)
		_skid.setup(self, [Vector3(-1.0, 0.05, -1.3), Vector3(1.0, 0.05, -1.3)])
	_ram_cd -= delta
	_boost_t -= delta
	var thr := key(KEY_W) - key(KEY_S)
	var steer := key(KEY_A) - key(KEY_D)
	var boosting := (_boost_t > 0.0) or (Input.is_key_pressed(KEY_SHIFT) and nitro > 1.0 and thr > 0.0)
	if boosting and _boost_t <= 0.0:
		nitro = maxf(0.0, nitro - 30.0 * delta)
	_phys.mu = clampf(float(State.get_meta("road_mu")) if State.has_meta("road_mu") else 1.0, 0.3, 1.2)
	var on_floor := is_on_floor()
	if on_floor:
		var hb := Input.is_key_pressed(KEY_SPACE)
		var res := _phys.step(delta, rotation.y, thr if _boost_t <= 0.0 else 1.0, steer, hb, 1.5 if boosting else 1.0)
		rotation.y += float(res["dyaw"])
		var hv: Vector3 = res["vel"]
		velocity.x = hv.x
		velocity.z = hv.z
		velocity.y = -1.0
		if _phys.drifting:
			nitro = minf(100.0, nitro + 18.0 * delta)
	else:
		velocity.y -= 24.0 * delta
	var pre := velocity
	move_and_slide()
	_walls(pre)
	_skid.update(delta, _phys.drift_deg, _phys.slip, absf(_phys.v_long))
	# 车身姿态：漂移侧倾 + 加速抬头
	_body.rotation.z = lerpf(_body.rotation.z, clampf(_phys.v_lat * 0.02, -0.12, 0.12), clampf(delta * 8.0, 0, 1))
	_body.rotation.x = lerpf(_body.rotation.x, -0.04 * thr, clampf(delta * 6.0, 0, 1))
	_ram()
	State.set_meta("speed_lines", clampf((absf(_phys.v_long) - 18.0) / 18.0, 0.0, 1.0))
	# 镜头：跟随车尾（覆盖基类鼠标镜头朝向，保留鼠标俯仰）
	yaw_cam = lerp_angle(yaw_cam, rotation.y + PI, clampf(delta * 3.0, 0, 1))
	cam.fov = lerpf(cam.fov, 70.0 + absf(_phys.v_long) * 0.35 + (10.0 if boosting else 0.0), clampf(delta * 4.0, 0, 1))


func _walls(pre: Vector3) -> void:
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var n := c.get_normal()
		if absf(n.y) > 0.6 or c.get_collider() is CharacterBody3D:
			continue
		var hv := Vector3(pre.x, 0, pre.z)
		var vn := -hv.dot(Vector3(n.x, 0, n.z).normalized())
		if vn < 4.0:
			continue
		var out := DriftPhysics.bounce(hv, n, 0.3)
		velocity.x = out.x
		velocity.z = out.z
		_phys.sync_from_world(velocity, rotation.y)
		Juice.impact(0.5 * _phys.mass * vn * vn, Vector2(n.x, -n.z))
		take_enemy_hit(vn * 4.0, c.get_position(), false, null)
		break


func _ram() -> void:
	if _ram_cd > 0.0 or absf(_phys.v_long) < 6.0:
		return
	var fwd := Vector3(sin(rotation.y), 0, cos(rotation.y))
	for m in get_tree().get_nodes_in_group("monsters"):
		if not is_instance_valid(m) or not bool(m.get("alive")) or not m.has_method("ram_hit"):
			continue
		var to: Vector3 = (m as Node3D).global_position - global_position
		to.y = 0
		if to.length() > 2.4 + float(m.get("radius")) or to.normalized().dot(fwd) < 0.25:
			continue
		var e := _phys.kinetic() * dmg_mult * (2.0 if _boost_t > 0.0 else 1.0)
		m.ram_hit(e, global_position + fwd * 2.0, velocity, self)
		Juice.impact(e, Vector2(to.normalized().dot(cam.global_transform.basis.x), 0.35))
		Juice.hit_stop(0.05)
		Juice.play("door", 0.5)
		if _boost_t <= 0.0:
			_phys.v_long *= 0.75
		_ram_cd = 0.22
		return


func _fire_primary() -> void:
	var g: Dictionary = spec.get("gun", {"dmg": 7, "rate": 10})
	_cd1 = 1.0 / float(g.get("rate", 10))
	hitscan(global_position + Vector3(0, 1.7, 0) + Vector3(sin(rotation.y), 0, cos(rotation.y)) * 0.8, aim_point(120.0), float(g.get("dmg", 7)))


func _fire_secondary() -> void:
	pass


func _skill() -> void:
	# Q：氮气冲撞（3 秒满油门 + 撞击翻倍 + 冲撞期间减伤）
	_cd_skill = 10.0
	_boost_t = 3.0
	Juice.play("horn", 1.2)
	Juice.float_text(global_position + Vector3(0, 3.0, 0), "氮气冲撞！", ArtStyle.sw("orange"), 72)


func _armor() -> float:
	return 0.3 if _boost_t > 0.0 else 0.9
