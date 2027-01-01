extends Node3D
## 轮胎擦地特效（v22）：漂移角 > 20° 时，后轮喷出擦地烟 + 火星，并在地面画轮胎印。
## 性能：轮胎印用固定大小的 MultiMesh 环形缓冲（不 new 节点、不产生垃圾）；粒子常驻，只切 emitting。

const MAX_MARKS := 512
const MARK_EVERY := 0.35            # 米
const DRIFT_ON_DEG := 20.0

var _car: Node3D
var _wheels: Array = []             # 本地坐标
var _smoke: Array = []              # CPUParticles3D
var _sparks: Array = []
var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _head := 0
var _last: Array = []               # 每个轮子上一次落印的世界坐标
var _intensity := 0.0


func setup(car: Node3D, wheels: Array) -> void:
	_car = car
	_wheels = wheels
	for w in wheels:
		var s := _particles(Color(0.85, 0.85, 0.85, 0.55), 24, 0.9, 1.2, 0.9)
		s.position = w
		add_child(s)
		_smoke.append(s)
		var k := _particles(Color(1.0, 0.7, 0.3, 1.0), 14, 0.25, 6.0, 0.08, 4.0)
		k.position = w
		add_child(k)
		_sparks.append(k)
		_last.append(Vector3.INF)
	# 轮胎印：顶层 MultiMesh（不跟车走）
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	var q := PlaneMesh.new()
	q.size = Vector2(0.28, 0.5)
	_mm.mesh = q
	_mm.instance_count = MAX_MARKS
	_mm.visible_instance_count = 0
	_mmi = MultiMeshInstance3D.new()
	_mmi.multimesh = _mm
	_mmi.top_level = true
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.05, 0.05, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	_mmi.material_override = m
	add_child(_mmi)
	_mmi.global_transform = Transform3D.IDENTITY


func _particles(col: Color, n: int, life: float, spd: float, size: float, emit := 0.0) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.direction = Vector3(0, 0.6, -1)
	p.spread = 35.0
	p.initial_velocity_min = spd * 0.5
	p.initial_velocity_max = spd
	p.gravity = Vector3(0, 0.8 if emit <= 0.0 else -9.0, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	p.material_override = m
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	return p


## drift_deg：漂移角；slip：打滑强度 0~1；speed：车速 m/s
func update(_delta: float, drift_deg: float, slip: float, speed: float) -> void:
	if _car == null or not is_instance_valid(_car):
		return
	var on := drift_deg > DRIFT_ON_DEG and speed > 5.0 and bool(_car.call("is_on_floor"))
	_intensity = clampf((drift_deg - DRIFT_ON_DEG) / 40.0 + slip * 0.5, 0.0, 1.0) if on else 0.0
	for i in _wheels.size():
		(_smoke[i] as CPUParticles3D).emitting = on
		(_sparks[i] as CPUParticles3D).emitting = on and _intensity > 0.45
		if not on:
			_last[i] = Vector3.INF
			continue
		var wp: Vector3 = _car.to_global(_wheels[i])
		var lp: Vector3 = _last[i]
		if lp == Vector3.INF or wp.distance_to(lp) >= MARK_EVERY:
			if lp != Vector3.INF:
				_mark((wp + lp) * 0.5, lp.direction_to(wp), wp.distance_to(lp))
			_last[i] = wp


func _mark(pos: Vector3, dir: Vector3, length: float) -> void:
	var yaw := atan2(dir.x, dir.z)
	var b := Basis(Vector3.UP, yaw).scaled(Vector3(1.0, 1.0, clampf(length / 0.5, 0.5, 2.0)))
	var t := Transform3D(b, Vector3(pos.x, pos.y - 0.02, pos.z))
	_mm.set_instance_transform(_head, t)
	_mm.set_instance_color(_head, Color(1, 1, 1, 0.35 + _intensity * 0.4))
	_head = (_head + 1) % MAX_MARKS
	_mm.visible_instance_count = mini(MAX_MARKS, maxi(_mm.visible_instance_count, _head if _head > 0 else MAX_MARKS))


func _exit_tree() -> void:
	# 轮胎印跟随车辆一起释放（MultiMesh 是资源，随节点引用计数回收）
	_mm = null
