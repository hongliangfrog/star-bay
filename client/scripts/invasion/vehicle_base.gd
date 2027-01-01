extends CharacterBody3D
## 保卫战载具基类（v17）：上下车（E）、生命、受击、爆炸弹出、弹簧镜头、HUD 数据、鼠标瞄准。
## 子类实现：_build_mesh() / _drive(delta) / _fire_primary() / _fire_secondary() / _skill()

signal destroyed(v: Node)
signal exited(v: Node)

const FX := preload("res://scripts/invasion/fx.gd")
const Projectile := preload("res://scripts/invasion/projectile.gd")
const Hitbox := preload("res://scripts/combat/hitbox.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var kind := "tank"
var spec: Dictionary = {}
var team := "player"
var alive := true
var radius := 2.0
var aim_h := 1.5
var hp := 1000.0
var hp_max := 1000.0
var dmg_mult := 1.0
var driver
var cam: Camera3D
var yaw_cam := 0.0
var pitch_cam := -0.25
var cam_dist := 11.0
var cam_height := 4.0
var _cam_pos := Vector3.ZERO
var _cam_vel := Vector3.ZERO
var _lmb := false
var _rmb := false
var _cd1 := 0.0
var _cd2 := 0.0
var _cd_skill := 0.0
var _label: Label3D
var _mesh: Node3D


func setup(k: String, s: Dictionary, pos: Vector3, yaw: float) -> void:
	kind = k
	spec = s
	hp_max = float(s.get("hp", 1000))
	hp = hp_max
	dmg_mult = float(s.get("dmg_mult", 1.0))
	collision_layer = 4
	collision_mask = 1
	add_to_group("inv_vehicles")
	_mesh = Node3D.new()
	add_child(_mesh)
	_build_mesh()
	global_position = pos
	rotation.y = yaw
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 40
	_label.pixel_size = 0.007
	_label.outline_size = 10
	_label.modulate = ArtStyle.sw("gold")
	_label.text = "%s %s\n按 E 驾驶" % [str(s.get("icon", "")), str(s.get("name", k))]
	_label.position.y = aim_h + 2.5
	add_child(_label)
	cam = Camera3D.new()
	cam.fov = 70
	cam.far = 1600
	cam.top_level = true
	add_child(cam)


func _build_mesh() -> void:
	pass


func _box(size: Vector3, pos: Vector3, col: String, metal := 0.5, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw(col)
	m.metallic = metal
	m.roughness = 0.45
	m.rim_enabled = true
	m.rim = 0.3
	mi.material_override = m
	mi.position = pos
	(parent if parent else _mesh).add_child(mi)
	return mi


func _cyl(r: float, h: float, pos: Vector3, col: String, parent: Node3D = null, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw(col)
	m.metallic = 0.6
	m.roughness = 0.4
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	(parent if parent else _mesh).add_child(mi)
	return mi


# ------------------------------------------------------------ 上下车 ----
func can_enter(p: Node3D) -> bool:
	return driver == null and alive and p.global_position.distance_to(global_position) < radius + 3.0


func enter(p) -> void:
	driver = p
	add_to_group("combatants")
	p.set("driving", true)
	p.visible = false
	p.collision_layer = 0
	p.remove_from_group("combatants")
	_label.visible = false
	yaw_cam = rotation.y + PI
	_cam_pos = global_position + Vector3(0, cam_height, 0)
	cam.current = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Juice.play("door", 0.7)


func leave() -> void:
	if driver == null:
		return
	var p = driver
	driver = null
	remove_from_group("combatants")
	p.set("driving", false)
	p.visible = true
	p.collision_layer = 4
	p.add_to_group("combatants")
	p.global_position = global_position + Vector3(cos(rotation.y), 0, -sin(rotation.y)) * (radius + 1.5) + Vector3(0, 1.0, 0)
	p.velocity = Vector3.ZERO
	p.make_current()
	_label.visible = alive
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_lmb = false
	_rmb = false
	exited.emit(self)


# ------------------------------------------------------------ 输入 ----
func _unhandled_input(ev: InputEvent) -> void:
	if driver == null:
		return
	if ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		yaw_cam -= mm.relative.x * 0.004
		pitch_cam = clampf(pitch_cam - mm.relative.y * 0.003, -1.0, 0.5)
	elif ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_lmb = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_dist = maxf(5.0, cam_dist * 0.9)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_dist = minf(40.0, cam_dist * 1.1)
		get_viewport().set_input_as_handled()
	# 键盘 E（下车）/ Q（技能）/ Esc（释放鼠标）由 life_mode.handle_key 分发


func key(k: Key) -> float:
	return 1.0 if Input.is_key_pressed(k) else 0.0


func _physics_process(delta: float) -> void:
	_cd1 -= delta
	_cd2 -= delta
	_cd_skill -= delta
	if not alive:
		return
	_wear(delta)
	if driver:
		_drive(delta)
		if _lmb and _cd1 <= 0.0:
			_fire_primary()
		if _rmb and _cd2 <= 0.0:
			_fire_secondary()
		driver.global_position = global_position + Vector3(0, 1.0, 0)
		_update_cam(delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
		velocity.y = velocity.y - 24.0 * delta if not is_on_floor() else -0.5
		move_and_slide()


func _drive(_delta: float) -> void:
	pass


func _fire_primary() -> void:
	pass


func _fire_secondary() -> void:
	pass


func _skill() -> void:
	pass


## 镜头：弹簧跟随，鼠标控制朝向
func _update_cam(delta: float) -> void:
	var back := Vector3(sin(yaw_cam), 0, cos(yaw_cam))
	var target := global_position + back * cam_dist * cos(pitch_cam) + Vector3(0, cam_height - sin(pitch_cam) * cam_dist, 0)
	var f := 1.0 + 2.0 * delta * 7.0
	var oo := 49.0
	var det := 1.0 / (f + delta * delta * oo)
	var nx := (f * _cam_pos + delta * _cam_vel + delta * delta * oo * target) * det
	_cam_vel = (_cam_vel + delta * oo * (target - _cam_pos)) * det
	_cam_pos = nx
	cam.global_position = _cam_pos
	cam.look_at(global_position + Vector3(0, aim_h + 1.0, 0) - back * 6.0, Vector3.UP)
	var sh := Juice.shake_offset()
	cam.h_offset = sh.x
	cam.v_offset = sh.y


## 准星瞄准点（屏幕中心射线）
func aim_point(max_d := 200.0) -> Vector3:
	var vp := get_viewport().get_visible_rect().size / 2.0
	var from := cam.project_ray_origin(vp)
	var dir := cam.project_ray_normal(vp)
	var r := FX.ray(self, from + dir * (cam_dist * 0.8), dir, max_d, "player", [self])
	return r["point"]


func aim_target(max_d := 200.0) -> Node3D:
	var vp := get_viewport().get_visible_rect().size / 2.0
	var from := cam.project_ray_origin(vp)
	var dir := cam.project_ray_normal(vp)
	var best: Node3D = null
	var bd := 0.94
	for n in get_tree().get_nodes_in_group("monsters"):
		if not is_instance_valid(n) or not bool(n.get("alive")):
			continue
		var to: Vector3 = (n.global_position - from)
		if to.length() > max_d:
			continue
		var dot := to.normalized().dot(dir)
		if dot > bd:
			bd = dot
			best = n
	return best


func shoot_shell(from: Vector3, to: Vector3, spd: float, dmg: float, rad: float, gravity := true, col := "amber", missile_target: Node3D = null) -> void:
	var p := Projectile.new()
	get_parent().add_child(p)
	var v: Vector3
	if gravity:
		var dist := Vector2(to.x - from.x, to.z - from.z).length()
		var flight := maxf(0.25, dist / spd)
		v = (to - from) / flight
		v.y = (to.y - from.y) / flight + 0.5 * 18.0 * flight
		p.setup("shell", from, v, dmg * dmg_mult, rad, "player", ArtStyle.sw(col))
	else:
		v = (to - from).normalized() * spd
		p.setup("missile", from, v, dmg * dmg_mult, rad, "player", ArtStyle.sw(col))
		p.target = missile_target
	FX.muzzle(get_parent(), from, ArtStyle.sw("lamp_warm"))


func hitscan(from: Vector3, to: Vector3, dmg: float, col := "lamp_warm") -> void:
	var dir := (to - from).normalized().rotated(Vector3.UP, randf_range(-0.02, 0.02))
	var r := FX.ray(self, from, dir, from.distance_to(to) + 5.0, "player", [self])
	FX.tracer(get_parent(), from, r["point"], ArtStyle.sw(col), 0.06)
	var n = r["node"]
	if n and n.has_method("take_hit"):
		n.take_hit(dmg * dmg_mult, dmg * 0.4, from, false)
		FX.spark(get_parent(), r["point"], ArtStyle.sw(col))


# ------------------------------------------------------------ 受击 ----
func take_enemy_hit(dmg: float, from: Vector3, _ub: bool, _src: Node) -> void:
	if not alive:
		return
	hp -= dmg * _armor()
	Hitbox.number(get_tree().current_scene, global_position + Vector3(0, aim_h + 2.0, 0), dmg * _armor(), "hurt")
	if driver:
		Juice.shake(0.08, 0.15)
	if hp <= 0.0:
		_destroy()


func _armor() -> float:
	return 1.0


# ------------------------------------------------------------ v20：损伤外观 ----
## 耐久 < 50% 冒黑烟；< 25% 起火、车身间歇闪红（提醒"快下车 / 找维修箱"）
var _smoke: CPUParticles3D
var _fire: CPUParticles3D
var _fire_light: OmniLight3D
var _mats: Array = []
var _flash_t := 0.0


func _wear(delta: float) -> void:
	var k := hp / maxf(1.0, hp_max)
	if k < 0.5 and _smoke == null:
		_smoke = _emitter(Color(0.12, 0.11, 0.1, 0.6), Color(0.35, 0.35, 0.35, 0.0), 16, 2.6, 1.6, Vector3(0.5, 1.4, 0))
	if _smoke:
		_smoke.emitting = k < 0.5
	if k < 0.25 and _fire == null:
		_fire = _emitter(Color(1.0, 0.55, 0.15, 0.95), Color(0.8, 0.1, 0.05, 0.0), 22, 0.7, 0.7, Vector3(0, 3.0, 0))
		_fire_light = OmniLight3D.new()
		_fire_light.light_color = Color(1.0, 0.45, 0.15)
		_fire_light.omni_range = 6.0
		_fire_light.position = Vector3(0, aim_h + 1.2, 0)
		add_child(_fire_light)
		if _mats.is_empty():
			for c in _mesh.find_children("*", "MeshInstance3D", true, false):
				var m = (c as MeshInstance3D).material_override
				if m is StandardMaterial3D:
					(m as StandardMaterial3D).emission_enabled = true
					(m as StandardMaterial3D).emission = Color(1, 0.15, 0.1)
					_mats.append(m)
	if _fire:
		_fire.emitting = k < 0.25
		_fire_light.visible = k < 0.25
		_fire_light.light_energy = 1.4 + sin(Time.get_ticks_msec() / 60.0) * 0.4
		# 每 1.2 秒闪一次红
		_flash_t += delta
		var on := k < 0.25 and fmod(_flash_t, 1.2) < 0.12
		for m in _mats:
			(m as StandardMaterial3D).emission_energy_multiplier = 0.9 if on else 0.0


func _emitter(c0: Color, c1: Color, n: int, life: float, size: float, vel: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	p.direction = vel.normalized()
	p.spread = 15.0
	p.gravity = Vector3(0, 0.5, 0)
	p.initial_velocity_min = vel.length() * 0.6
	p.initial_velocity_max = vel.length()
	var g := Gradient.new()
	g.set_color(0, c0)
	g.set_color(1, c1)
	p.color_ramp = g
	p.position = Vector3(0, aim_h + 0.8, 0)
	add_child(p)
	return p


## v20：地面印记（履带印 / 足迹），淡出后回收；全场最多 MAX_DECALS 个
const MAX_DECALS := 160
static var _decals: Array = []


func ground_mark(pos: Vector3, yaw: float, size: Vector2, alpha := 0.45, life := 8.0) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.07, 0.06, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(mi)
	mi.global_position = Vector3(pos.x, pos.y + 0.03, pos.z)
	mi.rotation.y = yaw
	_decals.append(mi)
	while _decals.size() > MAX_DECALS:
		var old = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var tw := mi.create_tween()
	tw.tween_interval(life)
	tw.tween_property(m, "albedo_color:a", 0.0, 2.0)
	tw.tween_callback(mi.queue_free)


func take_hit(_d: float, _p: float, _f: Vector3, _h: bool) -> bool:
	return false     # 友军火力不伤载具


func repair(k: float) -> void:
	hp = minf(hp_max, hp + hp_max * k)


func _destroy() -> void:
	alive = false
	var d = driver
	leave()
	remove_from_group("inv_vehicles")
	FX.explode(get_parent(), global_position, 6.0, 0.0, "player", true)
	if d and d.has_method("knockback"):
		d.knockback((d.global_position - global_position).normalized() * 12.0)
	for c in _mesh.get_children():
		if c is MeshInstance3D:
			var m := StandardMaterial3D.new()
			m.albedo_color = ArtStyle.sw("charcoal")
			(c as MeshInstance3D).material_override = m
	destroyed.emit(self)
	get_tree().create_timer(8.0).timeout.connect(queue_free)


