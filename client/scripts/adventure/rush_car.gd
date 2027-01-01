extends CharacterBody3D
## 挑战飞车（v13，对标 Crazy Taxi / 火箭联盟）：夸张但好控制。
##   W/S 油门刹车 · A/D 转向 · 空格 漂移（漂移给氮气充能）· Shift 氮气
##   空中：方向键翻滚 / 俯仰；落地按姿态评分（端正 = 完美落地）
##   飞跃超过 slowmo_height 米：慢动作 0.5 秒 + 镜头拉远
## 自带镜头（弹簧跟随 + 氮气 FOV 拉宽）；E 下车（挑战中不能下）

signal stunt(name: String, score: int)

const ArtStyle := preload("res://scripts/core/art_style.gd")
const CarMesh := preload("res://scripts/vehicle/car_mesh.gd")

var speed := 0.0
var nitro := 60.0
var drifting := false
var locked := true
var cam: Camera3D
var _cam_pos := Vector3.ZERO
var _cam_vel := Vector3.ZERO
var _mesh: Node3D
var _flame: CPUParticles3D
var _smoke: CPUParticles3D
var _air_t := 0.0
var _air_peak := 0.0
var _y0 := 0.0
var _slowmo := false
var _spin := Vector2.ZERO     # 空中翻滚累计（弧度）
var _drift_t := 0.0


func _t(k: String, d: float) -> float:
	return Tuning.f("rush", k, d)


func setup(pos: Vector3, yaw: float) -> void:
	collision_layer = 4
	collision_mask = 1
	floor_max_angle = deg_to_rad(40)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.0, 1.1, 4.2)
	cs.shape = bs
	cs.position.y = 0.6
	add_child(cs)
	_mesh = CarMesh.build({"color": "#e0574f"}, {"body": {"len": 4.2, "wid": 1.9, "hgt": 1.2, "cabin": 0.45}})
	add_child(_mesh)
	# 尾焰
	_flame = _particles(ArtStyle.sw("orange"), 40, 0.25, Vector3(0, 0.5, -2.2), Vector3(0, 0, -1), 8.0, 2.5)
	_flame.emitting = false
	_smoke = _particles(ArtStyle.sw("mist", 0.6), 30, 0.9, Vector3(0, 0.2, -1.8), Vector3(0, 0.6, -0.3), 1.5, 0.8)
	_smoke.emitting = false
	cam = Camera3D.new()
	cam.fov = 68
	cam.far = 1500
	cam.top_level = true
	add_child(cam)
	global_position = pos
	rotation.y = yaw
	_phys.reset()
	_phys.drive_force = 16000.0 * _t("accel", 26.0) / 26.0
	_phys.top_speed = _t("max_speed", 32.0)
	_cam_pos = global_position + _back() * 8 + Vector3(0, 3.5, 0)
	cam.global_position = _cam_pos
	cam.current = true


func _particles(col: Color, n: int, life: float, at: Vector3, dir: Vector3, spd: float, emit: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.position = at
	p.direction = dir
	p.spread = 18
	p.initial_velocity_min = spd * 0.6
	p.initial_velocity_max = spd
	p.gravity = Vector3(0, 0.5, 0)
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.4)
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	if emit > 1.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	p.material_override = m
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	add_child(p)
	return p


## 车头方向：与项目其它车辆一致（rotation.y = atan2(dir.x, dir.z)，车头朝 +Z）
func _fwd() -> Vector3:
	return Vector3(sin(rotation.y), 0, cos(rotation.y))


func _back() -> Vector3:
	return -_fwd()


func _physics_process(delta: float) -> void:
	var thr := float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN))
	var steer := float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)) - float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT))
	var want_nitro := Input.is_key_pressed(KEY_SHIFT) and nitro > 0.5
	var on_floor := is_on_floor()
	var top := _t("nitro_speed", 48.0) if want_nitro else _t("max_speed", 32.0)
	if on_floor:
		# v22：轮胎模型（魔术公式侧向力 + 空气阻力 + 滚阻 + 向心拉扯），空格 = 手刹甩尾
		_phys.top_speed = top
		_phys.mu = _surface_mu()
		var res := _phys.step(delta, rotation.y, thr, steer, Input.is_key_pressed(KEY_SPACE) and absf(speed) > 8.0,
			(_t("nitro_speed", 48.0) / _t("max_speed", 32.0)) if want_nitro else 1.0)
		rotation.y += float(res["dyaw"])
		var hv: Vector3 = res["vel"]
		velocity.x = hv.x
		velocity.z = hv.z
		velocity.y = -1.0
		speed = _phys.v_long
		drifting = _phys.drifting
		_skid(delta)
		if _air_t > 0.35:
			_land()
		_air_t = 0.0
		_y0 = global_position.y
		_air_peak = _y0
		_mesh.rotation.x = lerpf(_mesh.rotation.x, 0.0, clampf(delta * 8, 0, 1))
		_mesh.rotation.z = lerpf(_mesh.rotation.z, 0.0, clampf(delta * 8, 0, 1))
		# 漂移时车身侧倾
		_mesh.rotation.z = lerpf(_mesh.rotation.z, (0.08 * steer) if drifting else 0.0, clampf(delta * 6, 0, 1))
	else:
		_air_t += delta
		velocity.y -= _t("gravity", 24.0) * delta
		_air_peak = maxf(_air_peak, global_position.y)
		# 空中特技：A/D 翻滚、W/S 俯仰
		_mesh.rotation.z += -steer * 4.0 * delta
		_mesh.rotation.x += thr * 3.0 * delta
		_spin += Vector2(absf(steer), absf(thr)) * delta * 4.0
		if not _slowmo and _air_peak - _y0 > _t("slowmo_height", 4.0) and velocity.y < 0.5:
			_slowmo = true
			Juice.slowmo(_t("slowmo_scale", 0.35), 0.5)
	# 氮气
	if want_nitro and thr > 0.0:
		nitro = maxf(0.0, nitro - _t("nitro_burn", 35.0) * delta)
	if drifting:
		nitro = minf(100.0, nitro + _t("drift_charge", 22.0) * delta)
		_drift_t += delta
	elif _drift_t > 0.8:
		stunt.emit("漂移 %.1f 秒" % _drift_t, int(_drift_t * 50))
		_drift_t = 0.0
	else:
		_drift_t = 0.0
	_flame.emitting = want_nitro and thr > 0.0
	State.set_meta("speed_lines", clampf((absf(speed) - 22.0) / 20.0, 0.0, 1.0) + (0.4 if want_nitro and thr > 0.0 else 0.0))
	_smoke.emitting = drifting
	var pre_vel := velocity
	move_and_slide()
	_collide(pre_vel)
	_ram_monsters()
	_update_cam(delta, want_nitro and thr > 0.0)


# ------------------------------------------------------------ v22：动力学 / 擦地 / 撞击 ----
const DriftPhysics := preload("res://scripts/vehicle/drift_physics.gd")
const SkidFX := preload("res://scripts/vehicle/skid_fx.gd")
var _phys := DriftPhysics.new()
var _skid_fx: SkidFX
var _ram_cd := 0.0


func _surface_mu() -> float:
	# 血月 / 暴雨：路面摩擦下降（State meta 由保卫战 / 天气写入）
	var mu := 1.0
	if State.has_meta("road_mu"):
		mu = clampf(float(State.get_meta("road_mu")), 0.3, 1.2)
	return mu


func _skid(delta: float) -> void:
	if _skid_fx == null:
		_skid_fx = SkidFX.new()
		add_child(_skid_fx)
		_skid_fx.setup(self, [Vector3(-0.85, 0.05, -1.4), Vector3(0.85, 0.05, -1.4)])
	_skid_fx.update(delta, _phys.drift_deg, _phys.slip, absf(_phys.v_long))


## 撞墙：沿法线弹性反射（恢复系数 0.3），并同步回轮胎模型
func _collide(pre: Vector3) -> void:
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var n := c.get_normal()
		if absf(n.y) > 0.6:
			continue             # 地面
		var hv := Vector3(pre.x, 0, pre.z)
		var vn := -hv.dot(Vector3(n.x, 0, n.z).normalized())
		if vn < 4.0:
			continue
		var out := DriftPhysics.bounce(hv, n, 0.3)
		velocity.x = out.x
		velocity.z = out.z
		_phys.sync_from_world(velocity, rotation.y)
		speed = _phys.v_long
		var e := 0.5 * _phys.mass * vn * vn
		Juice.impact(e, Vector2(n.x, -n.z))
		Juice.play("door", 0.6)
		Juice.dust(c.get_position())
		break


## 撞怪兽：动能 → 伤害；部位判定交给 monster.ram_hit（头 / 躯干 / 尾）
func _ram_monsters() -> void:
	_ram_cd -= get_physics_process_delta_time()
	if _ram_cd > 0.0 or absf(_phys.v_long) < 6.0:
		return
	var fwd := _fwd()
	for m in get_tree().get_nodes_in_group("monsters"):
		if not is_instance_valid(m) or not bool(m.get("alive")) or not m.has_method("ram_hit"):
			continue
		var to: Vector3 = (m as Node3D).global_position - global_position
		to.y = 0
		if to.length() > 2.6 + float(m.get("radius")) or to.normalized().dot(fwd) < 0.2:
			continue
		var e := _phys.kinetic()
		m.ram_hit(e, global_position, velocity, self)
		# 撞击反馈：0.2 秒正弦震屏（振幅 ∝ 动能）+ 0.05 秒 hit-stop + 车速损失
		var cam_right := cam.global_transform.basis.x if cam else Vector3.RIGHT
		Juice.impact(e, Vector2(to.normalized().dot(cam_right), 0.4))
		Juice.hit_stop(0.05)
		_phys.v_long *= 0.72
		_phys.v_lat *= 0.5
		_ram_cd = 0.25
		break


func _land() -> void:
	var tilt := absf(wrapf(_mesh.rotation.x, -PI, PI)) + absf(wrapf(_mesh.rotation.z, -PI, PI))
	var flips := int(_spin.x / TAU + 0.35) + int(_spin.y / TAU + 0.35)
	var h := _air_peak - _y0
	var clean := tilt < 0.45
	var score := int(h * 20 + flips * 150 + (100 if clean else 0))
	var label := ("完美落地" if clean else "落地") + (" · 翻滚 ×%d" % flips if flips > 0 else "") + " · 飞跃 %.1f 米" % h
	stunt.emit(label, score)
	if not clean:
		speed *= 0.5
		_phys.v_long *= 0.5
		_phys.v_lat *= 0.5
	Juice.shake(clampf(h * 0.03, 0.08, 0.35), 0.35)
	Juice.dust(global_position)
	_mesh.rotation = Vector3.ZERO
	_spin = Vector2.ZERO
	_slowmo = false
	Juice.reset_time()


func _update_cam(delta: float, boosting: bool) -> void:
	var dist := 8.0 + absf(speed) * 0.08 + (6.0 if _slowmo else 0.0)
	var target := global_position - Vector3(_fwd().x, 0, _fwd().z).normalized() * dist + Vector3(0, 3.2 + (3.0 if _slowmo else 0.0), 0)
	var f := 1.0 + 2.0 * delta * 5.0
	var oo := 25.0
	var det := 1.0 / (f + delta * delta * oo)
	var nx := (f * _cam_pos + delta * _cam_vel + delta * delta * oo * target) * det
	_cam_vel = (_cam_vel + delta * oo * (target - _cam_pos)) * det
	_cam_pos = nx
	cam.global_position = _cam_pos
	cam.look_at(global_position + Vector3(0, 1.2, 0) + _fwd() * 4.0, Vector3.UP)
	cam.fov = lerpf(cam.fov, 88.0 if boosting else 68.0 + absf(speed) * 0.2, clampf(delta * 4.0, 0, 1))
	var sh := Juice.shake_offset()
	cam.h_offset = sh.x
	cam.v_offset = sh.y


