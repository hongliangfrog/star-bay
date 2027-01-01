extends Node3D
## v66 天气互动：雨天水花 + 涟漪 / 雪地与沙滩脚印（Decal 循环池）/ 秋叶踢起 / 大风纸片。每走 0.7m 一步。

const FX := preload("res://scripts/world/fx_util.gd")

const POOL := 40

var main: Node
var _last := Vector3.INF
var _acc := 0.0
var _left := false
var _prints: Array = []        # [{decal, t}]
var _pi := 0
var _splash: GPUParticles3D
var _leaves: GPUParticles3D
var _ripples: Array = []       # [{mi, t}]
var _ri := 0
var _debris: GPUParticles3D
var _wet := 0.0
var _print_tex: GradientTexture2D


func setup(m: Node) -> void:
	main = m
	name = "PlayerFX"
	_splash = _burst(Color(0.8, 0.9, 1.0, 0.8), 0.06, 12, Vector3(0, -9.8, 0), 1.2, 2.0)
	_leaves = _burst(Color(0.9, 0.5, 0.15), 0.12, 6, Vector3(0, -2.5, 0), 1.5, 2.5)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	g.colors = PackedColorArray([Color(0, 0, 0, 0.75), Color(0, 0, 0, 0.5), Color(0, 0, 0, 0)])
	_print_tex = GradientTexture2D.new()
	_print_tex.gradient = g
	_print_tex.fill = GradientTexture2D.FILL_RADIAL
	_print_tex.fill_from = Vector2(0.5, 0.5)
	_print_tex.fill_to = Vector2(1.0, 0.5)
	_print_tex.width = 32
	_print_tex.height = 64
	if Settings.quality >= 1:
		for i in POOL:
			var d := Decal.new()
			d.size = Vector3(0.16, 0.4, 0.3)
			d.texture_albedo = _print_tex
			d.modulate = Color(0.55, 0.6, 0.7, 0.0)
			d.cull_mask = 1
			d.visible = false
			add_child(d)
			_prints.append({"decal": d, "t": 0.0})
	var ring := TorusMesh.new()
	ring.inner_radius = 0.28
	ring.outer_radius = 0.32
	ring.rings = 16
	ring.ring_segments = 4
	for i in 8:
		var mi := MeshInstance3D.new()
		mi.mesh = ring
		mi.material_override = FX.glow_mat(Color(0.8, 0.9, 1.0, 0.0), null, false)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_ripples.append({"mi": mi, "t": 0.0})
	# 大风纸片
	_debris = GPUParticles3D.new()
	_debris.amount = 6
	_debris.lifetime = 6.0
	_debris.emitting = false
	_debris.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 30, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(20, 3, 20)
	pm.direction = Vector3(1, 0.2, 0.6)
	pm.spread = 20.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 7.0
	pm.gravity = Vector3(0, -0.3, 0)
	pm.angular_velocity_min = -300.0
	pm.angular_velocity_max = 300.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 2.0
	_debris.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.25, 0.3)
	var qm := StandardMaterial3D.new()
	qm.albedo_color = Color(0.95, 0.93, 0.88)
	qm.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = qm
	_debris.draw_pass_1 = q
	add_child(_debris)


func _burst(col: Color, size: float, amount: int, grav: Vector3, vmin: float, vmax: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 0.7
	p.one_shot = true
	p.explosiveness = 0.95
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 55.0
	pm.initial_velocity_min = vmin
	pm.initial_velocity_max = vmax
	pm.gravity = grav
	pm.color = col
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.vertex_color_use_as_albedo = true
	q.material = qm
	p.draw_pass_1 = q
	add_child(p)
	return p


func _step(p: Node3D, speed: float) -> void:
	_left = not _left
	var fwd := -p.global_basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var side := fwd.cross(Vector3.UP) * (0.12 if _left else -0.12)
	var foot := p.global_position + side
	var kind := str(State.weather.get("kind", "sunny"))
	var season := int(State.time.get("season", 0))
	var beach := foot.x > 232.0
	var snow := kind == "snow" or (season == 3 and _wet > 0.5)
	# 脚印：雪 / 沙滩
	if (snow or beach) and not _prints.is_empty():
		var e: Dictionary = _prints[_pi]
		_pi = (_pi + 1) % _prints.size()
		var d: Decal = e["decal"]
		d.global_position = Vector3(foot.x, foot.y + 0.1, foot.z)
		d.rotation = Vector3(0, atan2(fwd.x, fwd.z), 0)
		d.modulate = Color(0.55, 0.62, 0.75, 0.8) if snow else Color(0.55, 0.42, 0.28, 0.6)
		d.visible = true
		e["t"] = 30.0
	# 水花 + 涟漪：湿路面
	elif _wet > 0.3 and not beach:
		_splash.global_position = foot + Vector3(0, 0.05, 0)
		(_splash.process_material as ParticleProcessMaterial).initial_velocity_max = 1.5 + speed * 0.25
		_splash.restart()
		var r: Dictionary = _ripples[_ri]
		_ri = (_ri + 1) % _ripples.size()
		(r["mi"] as MeshInstance3D).global_position = foot + Vector3(0, 0.04, 0)
		r["t"] = 0.8
	# 秋叶
	if season == 2 and not beach and randf() < 0.25:
		_leaves.global_position = foot + Vector3(0, 0.1, 0)
		_leaves.restart()


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	var kind := str(State.weather.get("kind", "sunny"))
	_wet = move_toward(_wet, 1.0 if kind in ["rain", "storm", "snow"] else 0.0, delta / (6.0 if kind in ["rain", "storm", "snow"] else 60.0))
	var p := FX.player(main)
	if p:
		var pos := p.global_position
		if _last != Vector3.INF:
			var mv := Vector2(pos.x - _last.x, pos.z - _last.z).length()
			if mv < 3.0:         # 传送 / 上车不算步
				_acc += mv
				var speed := mv / maxf(delta, 0.001)
				var grounded: bool = p.is_on_floor() if p is CharacterBody3D else true
				if _acc >= 0.7 and grounded:
					_acc = 0.0
					_step(p, speed)
		_last = pos
		_debris.global_position = pos + Vector3(-10, 3, -6)
		_debris.emitting = float(State.weather.get("wind", 0.2)) > 0.6 and not (kind in ["rain", "storm"])
	for e in _prints:
		if float(e["t"]) > 0.0:
			e["t"] = float(e["t"]) - delta
			var d: Decal = e["decal"]
			d.modulate.a = clampf(float(e["t"]) / 10.0, 0.0, 0.8)
			d.visible = float(e["t"]) > 0.0
	for r in _ripples:
		var mi: MeshInstance3D = r["mi"]
		if float(r["t"]) > 0.0:
			r["t"] = float(r["t"]) - delta
			var k := 1.0 - float(r["t"]) / 0.8
			mi.scale = Vector3.ONE * (0.3 + k * 1.6)
			(mi.material_override as StandardMaterial3D).albedo_color.a = (1.0 - k) * 0.45
			mi.visible = true
		else:
			mi.visible = false
