extends Node3D
## v30 氛围小生命：
##   ✨ 萤火虫：20~2 点、晴 / 多云、非冬季——公园 / 草地 / 湖边，镜头附近 60 米内生成一团（GPU 粒子，缓慢漂浮 + 明灭）
##   🦋 蝴蝶：8~17 点、晴天、春夏——花丛 / 公园上方飞舞（MultiMesh，拍翅动画在着色器里）
##   🍂 落叶：秋季、有风——行道树下缓慢飘落（GPU 粒子，跟随镜头）
## 全部跟随镜头附近、按条件开关，室内时由 main.set_indoor 隐藏。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var _fireflies: GPUParticles3D
var _leaves: GPUParticles3D
var _butterflies: MultiMeshInstance3D
var _bf_data: Array = []        # [{c: Vector3, ph, r, h}]
var _quality := 1
var _anchor := Vector3.ZERO


func setup(quality: int) -> void:
	_quality = quality
	name = "AmbientLife"
	_fireflies = _make_fireflies()
	add_child(_fireflies)
	_leaves = _make_leaves()
	add_child(_leaves)
	_butterflies = _make_butterflies()
	add_child(_butterflies)


func _glow_quad(col: Color, size: float, energy: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	q.material = m
	return q


func _make_fireflies() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = [60, 140, 240][clampi(_quality, 0, 2)]
	p.lifetime = 6.0
	p.preprocess = 6.0
	p.visibility_aabb = AABB(Vector3(-70, -5, -70), Vector3(140, 20, 140))
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(55, 1.5, 55)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.4
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 3.0
	# 明灭：透明度曲线（亮—暗—亮）
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.15, 0.35, 0.5, 0.7, 0.85, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 0.5, 0), Color(1, 1, 0.55, 1), Color(0.8, 1, 0.4, 0.1), Color(1, 1, 0.5, 0.9),
		Color(0.8, 1, 0.4, 0.05), Color(1, 1, 0.55, 1), Color(1, 1, 0.5, 0)])
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _glow_quad(Color(0.85, 1.0, 0.45), 0.12, 4.0)
	return p


func _make_leaves() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = [40, 90, 160][clampi(_quality, 0, 2)]
	p.lifetime = 8.0
	p.preprocess = 8.0
	p.visibility_aabb = AABB(Vector3(-60, -20, -60), Vector3(120, 40, 120))
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(45, 1, 45)
	pm.direction = Vector3(1, -0.3, 0.2)
	pm.spread = 30.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0.4, -0.9, 0.1)
	pm.angular_velocity_min = -180.0
	pm.angular_velocity_max = 180.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.2
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([Color(0.95, 0.55, 0.15), Color(0.85, 0.35, 0.12), Color(0.7, 0.5, 0.2)])
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.14)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.9
	q.material = m
	p.draw_pass_1 = q
	p.position.y = 12.0
	return p


func _make_butterflies() -> MultiMeshInstance3D:
	var n: int = [8, 16, 28][clampi(_quality, 0, 2)]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(0.28, 0.18)
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/butterfly.gdshader")
	q.material = m
	mm.mesh = q
	mm.instance_count = n
	var rng := RandomNumberGenerator.new()
	rng.seed = 3030
	var cols := [ArtStyle.sw("yellow"), ArtStyle.sw("offwhite"), ArtStyle.sw("sky"), ArtStyle.sw("coral"), ArtStyle.sw("lavender")]
	for i in n:
		_bf_data.append({"c": Vector3(rng.randf_range(-30, 30), 0, rng.randf_range(-30, 30)), "ph": rng.randf() * TAU,
			"r": rng.randf_range(1.5, 4.0), "h": rng.randf_range(0.8, 2.2), "sp": rng.randf_range(0.4, 0.9)})
		mm.set_instance_color(i, cols[i % cols.size()])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visible = false
	return mmi


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	var h := State.hour_f()
	var season := int(State.time.get("season", 0))      # 0 春 1 夏 2 秋 3 冬
	var kind := str(State.weather.get("kind", "sunny"))
	var dry := kind in ["sunny", "cloudy"]
	var ground := Vector3(cp.x, 0.0, cp.z)
	# 萤火虫：夜里、干燥、非冬；低空（镜头太高就看不见，不必生成）
	var ff_on := (h >= 20.0 or h < 2.0) and dry and season != 3 and cp.y < 60.0
	_fireflies.emitting = ff_on
	if ff_on or _fireflies.emitting:
		_fireflies.global_position = ground + Vector3(0, 1.4, 0)
	# 落叶：秋季、有风、白天到傍晚
	var lf_on := season == 2 and float(State.weather.get("wind", 0.2)) > 0.15 and h >= 6.0 and h < 20.0 and kind != "snow"
	_leaves.emitting = lf_on
	if lf_on:
		_leaves.global_position = ground + Vector3(0, 12.0, 0)
	# 蝴蝶：白天、晴、春夏；在镜头附近的锚点绕 8 字飞
	var bf_on := h >= 8.0 and h < 17.0 and kind == "sunny" and season <= 1 and cp.y < 50.0
	_butterflies.visible = bf_on
	if bf_on:
		if _anchor.distance_to(ground) > 45.0:
			_anchor = ground
		var t := Time.get_ticks_msec() / 1000.0
		var mm := _butterflies.multimesh
		for i in _bf_data.size():
			var b: Dictionary = _bf_data[i]
			var a := t * float(b["sp"]) + float(b["ph"])
			var c: Vector3 = _anchor + (b["c"] as Vector3)
			var r: float = b["r"]
			var p := c + Vector3(sin(a) * r, float(b["h"]) + sin(a * 2.3) * 0.4, sin(a * 2.0) * r * 0.5)
			var v := Vector3(cos(a) * r, 0, cos(a * 2.0) * r)
			var basis := Basis.looking_at(v.normalized() if v.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
			mm.set_instance_transform(i, Transform3D(basis, p))
