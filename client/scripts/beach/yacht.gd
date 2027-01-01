extends Node3D
## v27 可驾驶游艇：W/S 油门、A/D 转向、Shift 加速、E 靠岸下船、H 鸣笛。
## 浮力：按 beach.wave_height 在船头 / 船尾 / 左右舷 4 点采样 → 起伏 + 俯仰 + 横摇（弹簧平滑）；
## 转弯时船身外倾；船尾白浪粒子 + 尾迹泡沫片（MultiMesh 环形缓冲，逐渐淡出变宽）；镜头跟随。
## 不用物理引擎（海面上没有碰撞体），只限制在海域范围内（离岸 ≥ 6 米）。

const ArtStyle := preload("res://scripts/core/art_style.gd")

signal exited(pos: Vector3)

var beach: Node3D
var driver: Node3D                 # 玩家控制器
var speed := 0.0
var heading := -PI / 2             # 初始朝东（+X 是远海）→ atan2(1,0)=PI/2；停在码头时船头朝外海
var max_speed := 18.0
var accel := 5.0
var turn := 0.75
var cam_pivot: Node3D
var cam: Camera3D
var hull: Node3D
var _pitch := 0.0
var _roll := 0.0
var _bob := 0.0
var _bob_v := 0.0
var _spray: CPUParticles3D
var _wake_mm: MultiMesh
var _wake: Array = []              # [pos, age, heading]
var _wake_i := 0
var _wake_acc := 0.0
var _horn_cd := 0.0
var _dock := Vector3.ZERO
const WAKE_N := 90


func _m(c: Color, r := 0.5, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	return m


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	p.add_child(mi)
	return mi


func setup(b: Node3D, dock: Vector3) -> void:
	beach = b
	_dock = dock
	name = "Yacht"
	heading = PI / 2
	global_position = dock
	_build_hull()
	_build_wake()
	cam_pivot = Node3D.new()
	cam_pivot.position = Vector3(0, 3.0, 0)
	add_child(cam_pivot)
	cam = Camera3D.new()
	cam.fov = 62
	cam.far = 1600
	cam.position = Vector3(0, 3.5, -13.0)
	cam_pivot.add_child(cam)
	cam.rotation = Vector3(-0.2, PI, 0)
	set_process(true)


func _build_hull() -> void:
	hull = Node3D.new()
	hull.name = "Hull"
	add_child(hull)
	var white := _m(ArtStyle.sw("white"), 0.25)
	var navy := _m(ArtStyle.sw("navy"), 0.3)
	var wood := _m(ArtStyle.sw("wood_light"), 0.6)
	var glass := _m(ArtStyle.sw("roof_slate"), 0.05, 0.6)
	var chrome := _m(ArtStyle.sw("silver"), 0.15, 0.9)
	# 船体：后段方、前段收窄成尖（用三段递减宽度 + 旋转楔形做船首）
	_box(hull, Vector3(3.0, 1.0, 5.0), Vector3(0, 0.3, -1.2), white)
	_box(hull, Vector3(2.6, 0.95, 2.0), Vector3(0, 0.32, 2.2), white)
	for s in [-1, 1]:
		_box(hull, Vector3(1.9, 0.9, 0.2), Vector3(s * 0.6, 0.35, 3.8), white, Vector3(0, s * 0.62, 0))
	# 吃水线色带
	_box(hull, Vector3(3.05, 0.25, 5.05), Vector3(0, -0.1, -1.2), navy)
	_box(hull, Vector3(2.65, 0.25, 2.05), Vector3(0, -0.08, 2.2), navy)
	# 甲板（柚木）
	_box(hull, Vector3(2.8, 0.06, 6.6), Vector3(0, 0.83, -0.2), wood)
	# 驾驶舱 + 挡风玻璃 + 顶棚
	_box(hull, Vector3(2.2, 0.9, 2.0), Vector3(0, 1.3, 0.2), white)
	_box(hull, Vector3(2.0, 0.55, 0.08), Vector3(0, 1.6, 1.25), glass, Vector3(-0.5, 0, 0))
	_box(hull, Vector3(2.5, 0.08, 2.6), Vector3(0, 2.3, -0.2), white)
	for sx in [-1.1, 1.1]:
		_box(hull, Vector3(0.06, 0.6, 0.06), Vector3(sx, 2.0, -1.3), chrome)
	# 栏杆
	for s in [-1, 1]:
		_box(hull, Vector3(0.04, 0.04, 5.5), Vector3(s * 1.4, 1.25, -0.6), chrome)
		for k in 6:
			_box(hull, Vector3(0.04, 0.42, 0.04), Vector3(s * 1.4, 1.04, -3.2 + k * 1.05), chrome)
	# 船尾平台 + 舷外机
	_box(hull, Vector3(2.6, 0.12, 0.8), Vector3(0, 0.1, -4.05), wood)
	_box(hull, Vector3(0.5, 0.9, 0.5), Vector3(0, 0.5, -4.3), _m(ArtStyle.sw("graphite"), 0.4))
	# 航行灯（左红右绿）
	for s in [-1, 1]:
		var lm := StandardMaterial3D.new()
		lm.albedo_color = ArtStyle.sw("signal_red") if s < 0 else ArtStyle.sw("neon_green")
		lm.emission_enabled = true
		lm.emission = lm.albedo_color
		lm.emission_energy_multiplier = 2.0
		_box(hull, Vector3(0.12, 0.12, 0.12), Vector3(s * 1.3, 1.0, 2.6), lm)
	# 船名
	var lbl := Label3D.new()
	lbl.text = "星湾号"
	lbl.font_size = 64
	lbl.pixel_size = 0.01
	lbl.modulate = ArtStyle.sw("navy")
	lbl.position = Vector3(1.52, 0.35, -2.0)
	lbl.rotation.y = PI / 2
	hull.add_child(lbl)
	# 船尾白浪
	_spray = CPUParticles3D.new()
	_spray.amount = 70
	_spray.lifetime = 1.0
	_spray.emitting = false
	_spray.position = Vector3(0, 0.0, -4.6)
	_spray.direction = Vector3(0, 0.6, -1)
	_spray.spread = 35.0
	_spray.initial_velocity_min = 3.0
	_spray.initial_velocity_max = 6.0
	_spray.gravity = Vector3(0, -9.0, 0)
	_spray.scale_amount_min = 0.3
	_spray.scale_amount_max = 0.8
	var q := QuadMesh.new()
	q.size = Vector2(0.5, 0.5)
	var qm := StandardMaterial3D.new()
	qm.albedo_color = Color(1, 1, 1, 0.75)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = qm
	_spray.mesh = q
	hull.add_child(_spray)


func _build_wake() -> void:
	# 尾迹：顶层（不跟船走）的泡沫片环形缓冲
	var q := PlaneMesh.new()
	q.size = Vector2(1.0, 1.0)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	q.material = m
	_wake_mm = MultiMesh.new()
	_wake_mm.transform_format = MultiMesh.TRANSFORM_3D
	_wake_mm.use_colors = true
	_wake_mm.mesh = q
	_wake_mm.instance_count = WAKE_N
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _wake_mm
	mmi.top_level = true
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	for i in WAKE_N:
		_wake.append([Vector3.ZERO, 99.0, 0.0])
		_wake_mm.set_instance_color(i, Color(1, 1, 1, 0))


# ------------------------------------------------------------ 上下船 ----
func can_board(p: Vector3) -> bool:
	return driver == null and p.distance_to(global_position) < 7.0


func enter(p: Node3D) -> void:
	driver = p
	cam.current = true
	State.toast.emit("🛥 星湾号：W/S 油门 · A/D 转向 · Shift 加速 · H 鸣笛 · 靠岸按 E 下船", "info")


func leave() -> bool:
	if driver == null:
		return false
	# 只能在离岸 30 米内下船（落在沙滩 / 码头上）
	var dist: float = global_position.x - float(beach.shore_x)
	var near_dock := Vector2(global_position.x - _dock.x, global_position.z - _dock.z).length() < 12.0
	if dist > 30.0 and not near_dock:
		State.toast.emit("离岸太远了，开回沙滩或码头再下船", "info")
		return false
	var out := Vector3(float(beach.shore_x) - 3.0, 0.3, global_position.z)
	if near_dock:
		out = _dock + Vector3(-8.0, 1.2, 0)
	speed = 0.0
	cam.current = false
	driver = null
	exited.emit(out)
	return true


# ------------------------------------------------------------ 每帧 ----
func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	var throttle := 0.0
	var steer := 0.0
	var boost := false
	if driver != null and not (get_viewport().gui_get_focus_owner() is LineEdit):
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			throttle += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			throttle -= 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			steer += 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			steer -= 1.0
		boost = Input.is_key_pressed(KEY_SHIFT)
		_horn_cd -= delta
		if Input.is_key_pressed(KEY_H) and _horn_cd <= 0.0:
			_horn_cd = 1.2
			beach.call("sfx_at", "horn", global_position, 0.7)
	var top := max_speed * (1.45 if boost else 1.0)
	# 水的阻力：二次方（高速更难再快），松油门滑行很远
	if throttle > 0.0:
		speed += accel * (1.6 if boost else 1.0) * delta
	elif throttle < 0.0:
		speed -= accel * 1.2 * delta
	speed -= speed * absf(speed) * 0.004 * delta * 10.0
	speed -= signf(speed) * 0.35 * delta
	speed = clampf(speed, -top * 0.3, top)
	# 转向：低速也能转（螺旋桨推力），有惯性
	var k := clampf(0.35 + absf(speed) / 10.0, 0.0, 1.2)
	heading += steer * turn * k * delta * (1.0 if speed >= 0 else -1.0)
	var fwd := Vector3(sin(heading), 0, cos(heading))
	var p := global_position + fwd * speed * delta
	# 海域限制：离岸 ≥ 6 米、|z| ≤ 230、x ≤ 岸 + 850
	var sx: float = beach.shore_x
	if p.x < sx + 6.0:
		p.x = sx + 6.0
		speed *= 0.5
	p.x = minf(p.x, sx + 850.0)
	p.z = clampf(p.z, -230.0, 230.0)
	# 浮力：4 点采样
	var right := Vector3(fwd.z, 0, -fwd.x)
	var hb: float = beach.call("wave_height", p.x + fwd.x * 3.5, p.z + fwd.z * 3.5)
	var hs: float = beach.call("wave_height", p.x - fwd.x * 3.5, p.z - fwd.z * 3.5)
	var hl: float = beach.call("wave_height", p.x - right.x * 1.4, p.z - right.z * 1.4)
	var hr: float = beach.call("wave_height", p.x + right.x * 1.4, p.z + right.z * 1.4)
	var h := (hb + hs + hl + hr) * 0.25
	# 高速时船头抬起（滑行姿态）
	var plane := clampf(speed / max_speed, 0.0, 1.4)
	var want_pitch := -atan2(hb - hs, 7.0) - plane * 0.07
	var want_roll := atan2(hl - hr, 2.8) + steer * plane * 0.12
	_pitch = lerpf(_pitch, want_pitch, clampf(delta * 3.0, 0, 1))
	_roll = lerpf(_roll, want_roll, clampf(delta * 3.0, 0, 1))
	# 升沉：临界阻尼弹簧追随水面
	var target_y := h - 0.15 + plane * 0.18
	_bob_v += ((target_y - _bob) * 30.0 - _bob_v * 8.0) * delta
	_bob += _bob_v * delta
	p.y = _bob
	global_position = p
	rotation = Vector3(0, heading, 0)
	hull.rotation = Vector3(_pitch, 0, _roll)
	# 船尾浪花 / 尾迹
	_spray.emitting = absf(speed) > 2.0
	_spray.initial_velocity_max = 3.0 + absf(speed) * 0.4
	_wake_acc += delta
	if absf(speed) > 1.5 and _wake_acc > 0.08:
		_wake_acc = 0.0
		_wake[_wake_i] = [global_position - fwd * 4.5, 0.0, heading]
		_wake_i = (_wake_i + 1) % WAKE_N
	for i in WAKE_N:
		var w: Array = _wake[i]
		w[1] = float(w[1]) + delta
		var age: float = w[1]
		if age > 7.0:
			_wake_mm.set_instance_color(i, Color(1, 1, 1, 0))
			continue
		var wp: Vector3 = w[0]
		var y: float = beach.call("wave_height", wp.x, wp.z) + 0.06
		var width := 1.6 + age * 1.2
		var b := Basis(Vector3.UP, float(w[2])).scaled(Vector3(width, 1, 1.4))
		_wake_mm.set_instance_transform(i, Transform3D(b, Vector3(wp.x, y, wp.z)))
		_wake_mm.set_instance_color(i, Color(1, 1, 1, 0.55 * (1.0 - age / 7.0)))
	# 镜头：跟随在船后，速度越快拉得越远 + FOV 变大
	if driver != null:
		cam.position = cam.position.lerp(Vector3(0, 3.5 + plane * 0.8, -13.0 - plane * 4.0), clampf(delta * 2.0, 0, 1))
		cam.fov = lerpf(cam.fov, 62.0 + plane * 10.0, clampf(delta * 2.0, 0, 1))
		State.set_meta("speed_lines", clampf((absf(speed) - 14.0) / 12.0, 0.0, 0.6))
		# 司机跟着船走（隐藏在驾驶舱）
		driver.global_position = global_position + Vector3(0, 1.2, 0)


func speed_kmh() -> float:
	return absf(speed) * 3.6
