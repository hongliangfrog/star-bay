extends Node3D
## 入侵天空（v17）：天空裂缝（发光的巨大裂口 + 光柱）、紫红色调、流星雨、远处母舰剪影。
## 对标《黑神话》的"天象"：用光和色彩讲故事——入侵开始时天色一点点变紫，胜利后裂缝闭合、天光回来。

const FX := preload("res://scripts/invasion/fx.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var amount := 0.0          # 0 = 平常，1 = 完全入侵
var _target := 0.0
var _rift: MeshInstance3D
var _beam: MeshInstance3D
var _ship: MeshInstance3D
var _meteors: CPUParticles3D
var _env: Environment
var _base_fog: Color
var _base_sky_top: Color
var _cam_follow: Node3D


func setup(env: Environment, center: Vector3) -> void:
	_env = env
	if _env:
		_base_fog = _env.fog_light_color
	# 天空裂缝：一条扭曲的发光带
	_rift = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(180, 6, 2)
	_rift.mesh = bm
	_rift.material_override = FX.glow(ArtStyle.sw("neon_violet"), 6.0, 0.0)
	_rift.position = center + Vector3(0, 260, -120)
	_rift.rotation = Vector3(0.3, 0.2, 0.15)
	_rift.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rift)
	# 光柱：从裂缝落到战场
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 12
	cm.bottom_radius = 4
	cm.height = 260
	_beam.mesh = cm
	_beam.material_override = FX.glow(ArtStyle.sw("neon_pink"), 2.0, 0.0)
	_beam.position = center + Vector3(0, 130, 0)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)
	# 母舰剪影
	_ship = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 60
	sm.height = 24
	_ship.mesh = sm
	var shm := StandardMaterial3D.new()
	shm.albedo_color = ArtStyle.sw("ink", 0.0)
	shm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shm.emission_enabled = true
	shm.emission = ArtStyle.sw("neon_violet")
	shm.emission_energy_multiplier = 0.2
	_ship.material_override = shm
	_ship.position = center + Vector3(-80, 300, -260)
	add_child(_ship)
	# 流星雨
	_meteors = CPUParticles3D.new()
	_meteors.amount = 60
	_meteors.lifetime = 2.2
	_meteors.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_meteors.emission_box_extents = Vector3(200, 5, 200)
	_meteors.direction = Vector3(0.3, -1, 0.2)
	_meteors.spread = 5
	_meteors.initial_velocity_min = 80
	_meteors.initial_velocity_max = 120
	_meteors.gravity = Vector3.ZERO
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 6.0)
	_meteors.mesh = q
	var mm := FX.glow(ArtStyle.sw("neon_pink"), 5.0, 0.8)
	mm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	_meteors.material_override = mm
	_meteors.position = center + Vector3(0, 220, 0)
	_meteors.emitting = false
	add_child(_meteors)


func set_active(on: bool) -> void:
	_target = 1.0 if on else 0.0
	if not on:
		set_blood_moon(false)


## v22：血月——裂隙与雾色转血红，天边一轮红月
var _blood := 0.0
var _blood_target := 0.0
var _moon: MeshInstance3D


func set_blood_moon(on: bool) -> void:
	_blood_target = 1.0 if on else 0.0
	if on and _moon == null:
		_moon = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 30.0
		sm.height = 60.0
		_moon.mesh = sm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.9, 0.12, 0.08, 0.0)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.15, 0.08)
		m.emission_energy_multiplier = 3.0
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_moon.material_override = m
		_moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_moon)
		_moon.position = Vector3(-300, 260, -500)


func _process(delta: float) -> void:
	amount = move_toward(amount, _target, delta * 0.25)
	visible = amount > 0.01
	if not visible:
		if _env:
			_env.fog_light_color = _base_fog
		return
	var t := Time.get_ticks_msec() / 1000.0
	(_rift.material_override as StandardMaterial3D).albedo_color.a = amount * (0.8 + 0.2 * sin(t * 3.0))
	(_rift.material_override as StandardMaterial3D).emission_energy_multiplier = 4.0 + 3.0 * sin(t * 1.7)
	_rift.scale = Vector3(0.6 + amount * 0.4, 1.0 + 0.3 * sin(t * 2.3), 1)
	(_beam.material_override as StandardMaterial3D).albedo_color.a = amount * 0.12
	(_ship.material_override as StandardMaterial3D).albedo_color.a = amount * 0.85
	_ship.rotation.y += delta * 0.02
	_meteors.emitting = amount > 0.5
	_blood = move_toward(_blood, _blood_target, delta * 0.5)
	if _moon:
		(_moon.material_override as StandardMaterial3D).albedo_color.a = _blood
		_moon.visible = _blood > 0.01
	if _env:
		var fog := _base_fog.lerp(ArtStyle.sw("neon_violet"), amount * 0.55)
		_env.fog_light_color = fog.lerp(ArtStyle.sw("crimson"), _blood * 0.7)


