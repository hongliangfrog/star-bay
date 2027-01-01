extends Node3D
## 日夜循环、天空、季节、天气粒子、后处理。按画质档位配置 WorldEnvironment。

signal night_changed(value: float)

const ArtStyle := preload("res://scripts/core/art_style.gd")

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var rain: GPUParticles3D
var snow: GPUParticles3D
var target: Node3D          # 粒子跟随的镜头目标
var night: float = 0.0
var wet: float = 0.0
var snow_cover: float = 0.0
var _weather: Dictionary = {"kind": "sunny", "cloud": 0.2, "wind": 0.2}
var _cloud := 0.2
var _fog_target := 0.0
var _quality := 1
var _sky_top := Color.BLUE
var _sky_hor := Color.WHITE

# 天空关键帧：小时 -> [顶部, 地平线, 太阳色, 太阳强度, 环境强度]
const SKY_KEYS := [
	[0.0, ArtStyle.SW["deep_navy"], ArtStyle.SW["night_blue"], ArtStyle.SW["blue"], 0.0, 0.18],
	[5.0, ArtStyle.SW["night_blue"], ArtStyle.SW["charcoal"], ArtStyle.SW["coral"], 0.05, 0.25],
	[6.5, ArtStyle.SW["navy"], ArtStyle.SW["coral"], ArtStyle.SW["lamp_warm"], 0.7, 0.55],
	[9.0, ArtStyle.SW["blue"], ArtStyle.SW["sky"], ArtStyle.SW["cream"], 1.2, 0.85],
	[13.0, ArtStyle.SW["blue"], ArtStyle.SW["sky"], ArtStyle.SW["white"], 1.35, 0.95],
	[17.0, ArtStyle.SW["blue"], ArtStyle.SW["blush"], ArtStyle.SW["lamp_soft"], 1.0, 0.8],
	[18.8, ArtStyle.SW["navy"], ArtStyle.SW["coral"], ArtStyle.SW["coral"], 0.55, 0.55],
	[20.0, ArtStyle.SW["night_blue"], ArtStyle.SW["navy"], ArtStyle.SW["terracotta"], 0.05, 0.3],
	[24.0, ArtStyle.SW["deep_navy"], ArtStyle.SW["night_blue"], ArtStyle.SW["blue"], 0.0, 0.18],
]


func setup(quality: int) -> void:
	_quality = quality
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = quality >= 1
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if quality < 2 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = [120.0, 200.0, 320.0][clampi(quality, 0, 2)]
	sun.shadow_blur = [1.0, 1.5, 2.0][clampi(quality, 0, 2)]
	sun.shadow_blur = 1.5
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 1.0
	add_child(sun)
	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = ArtStyle.sw("blue")
	moon.light_energy = 0.0
	moon.shadow_enabled = false
	add_child(moon)

	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = ArtStyle.sw("charcoal")
	sky_mat.ground_horizon_color = ArtStyle.sw("metal")
	sky_mat.sun_angle_max = 20.0
	sky_mat.sun_curve = 0.1
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64 if quality < 2 else Sky.RADIANCE_SIZE_128
	# v26：HDRI 天空（Poly Haven，CC0）——真实的天光 / 云层 / 反射；缺文件时保留程序化天空
	_hdri_sky(sky, quality)
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX if quality >= 1 else Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.glow_enabled = quality >= 1
	env.glow_intensity = 0.7
	env.glow_strength = 1.0
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = ArtStyle.sw("sky")
	env.fog_density = 0.0012
	env.fog_sky_affect = 0.35
	env.fog_aerial_perspective = 0.35
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.04
	# v26：统一调色 LUT（1D 渐变：暗部偏青蓝、中间调中性、亮部暖金；轻微 S 曲线）——电影感分离色调
	# （修复：原先写在 env 创建之前 → env 为 null，整个 setup 中断，天空 / 环境光 / 后处理全部丢失）
	if Settings.kit_art:
		env.adjustment_color_correction = _grade_lut()
	if _hdri_on:
		# HDRI 天光已经带来方向性与冷暖，环境光占比降一点、雾对天空的影响降一点，远景不再发灰
		env.ambient_light_sky_contribution = 0.6
		env.fog_sky_affect = 0.15
		env.fog_aerial_perspective = 0.2
	# v10：Forward+ 渲染特性（Mobile 渲染器下这些属性会被忽略，不会报错）
	var fwd := RenderingServer.get_current_rendering_method() == "forward_plus"
	if quality >= 1:
		env.ssao_enabled = true
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.4 if quality == 1 else 1.8
		env.ssao_detail = 0.6
	if quality >= 1 and fwd:
		env.ssil_enabled = true
		env.ssil_intensity = 0.55 if quality == 1 else 0.8
		env.ssil_radius = 4.0
	if quality >= 2 and fwd:
		# 高画质：SDFGI 实时全局光 + 屏幕空间反射
		env.sdfgi_enabled = true
		env.sdfgi_use_occlusion = true
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.4
		env.sdfgi_energy = 0.9
		env.sdfgi_bounce_feedback = 0.4
		env.ssr_enabled = true
		env.ssr_max_steps = 56
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 2.0
	if quality >= 1 and fwd:
		# 体积雾：黄昏 / 雨天 / 夜晚的光束感
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.004
		env.volumetric_fog_albedo = ArtStyle.sw("fog_blue")
		env.volumetric_fog_anisotropy = 0.55
		env.volumetric_fog_length = [0.0, 110.0, 200.0][clampi(quality, 0, 2)]
		env.volumetric_fog_detail_spread = 2.0
		env.volumetric_fog_ambient_inject = 0.25
		env.volumetric_fog_sky_affect = 0.2

	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	_make_particles()


var hdri_mat: ShaderMaterial
var _hdri: Dictionary = {}
## 归一化到"天空平均亮度 ≈ 1"（夜晚目标 ≈ 0.12，保留暗夜感）。数值来自 tools/blender/hdr_stats.py 实测
const HDRI_NORM := {"day": 0.26, "dusk": 0.62, "night": 0.75, "overcast": 1.1}
var _hdri_on := false


func _load_hdri(key: String) -> Texture2D:
	var p := "res://assets/hdri/%s.hdr" % key
	if not ResourceLoader.exists(p):
		return null
	return load(p) as Texture2D


func _hdri_sky(sky: Sky, quality: int) -> void:
	if not Settings.kit_art:
		return
	for k in ["day", "dusk", "night", "overcast"]:
		var t := _load_hdri(k)
		if t == null:
			return
		_hdri[k] = t
	hdri_mat = ShaderMaterial.new()
	hdri_mat.shader = preload("res://shaders/sky_hdri.gdshader")
	hdri_mat.set_shader_parameter("hdri_a", _hdri["day"])
	hdri_mat.set_shader_parameter("hdri_b", _hdri["dusk"])
	hdri_mat.set_shader_parameter("hdri_over", _hdri["overcast"])
	sky.sky_material = hdri_mat
	# 天空卷积更新：高画质实时，其余按需
	sky.process_mode = Sky.PROCESS_MODE_REALTIME if quality >= 2 else Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_128 if quality >= 1 else Sky.RADIANCE_SIZE_64
	_hdri_on = true


func _grade_lut() -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.18, 0.5, 0.82, 1.0])
	g.colors = PackedColorArray([
		Color(0.0, 0.015, 0.035),        # 纯黑略提、偏蓝（不死黑）
		Color(0.14, 0.17, 0.21),         # 暗部青蓝
		Color(0.5, 0.5, 0.49),           # 中间调中性
		Color(0.86, 0.83, 0.76),         # 亮部暖
		Color(1.0, 0.98, 0.94),
	])
	var t := GradientTexture1D.new()
	t.gradient = g
	t.width = 256
	return t


## 按时段选两张 HDRI 与混合系数：夜 → 黎明(dusk) → 白天 → 黄昏(dusk) → 夜
func _hdri_pair(h: float) -> Array:
	if h < 4.5 or h >= 20.5:
		return ["night", "night", 0.0]
	if h < 6.5:
		return ["night", "dusk", smoothstep(4.5, 6.5, h)]
	if h < 8.5:
		return ["dusk", "day", smoothstep(6.5, 8.5, h)]
	if h < 16.8:
		return ["day", "day", 0.0]
	if h < 18.8:
		return ["day", "dusk", smoothstep(16.8, 18.8, h)]
	return ["dusk", "night", smoothstep(18.8, 20.5, h)]


func _update_hdri(h: float, top: Color, hor: Color, sun_c: Color) -> void:
	if hdri_mat == null:
		return
	var pr := _hdri_pair(h)
	hdri_mat.set_shader_parameter("hdri_a", _hdri[pr[0]])
	hdri_mat.set_shader_parameter("hdri_b", _hdri[pr[1]])
	hdri_mat.set_shader_parameter("mix_ab", float(pr[2]))
	hdri_mat.set_shader_parameter("norm_a", float(HDRI_NORM.get(pr[0], 1.0)))
	hdri_mat.set_shader_parameter("norm_b", float(HDRI_NORM.get(pr[1], 1.0)))
	hdri_mat.set_shader_parameter("norm_over", float(HDRI_NORM["overcast"]))
	hdri_mat.set_shader_parameter("overcast", clampf((_cloud - 0.35) / 0.5, 0.0, 1.0))
	# v30：程序化云层 / 月相
	var wind := float(_weather.get("wind", 0.2))
	hdri_mat.set_shader_parameter("cloud_cover", clampf(_cloud, 0.0, 1.0))
	hdri_mat.set_shader_parameter("cloud_speed", 0.002 + wind * 0.01)
	hdri_mat.set_shader_parameter("moon_phase", fmod(State.game_t / 1440.0 / 29.5, 1.0))
	hdri_mat.set_shader_parameter("top_color", top)
	hdri_mat.set_shader_parameter("horizon_color", hor)
	hdri_mat.set_shader_parameter("ground_color", hor.darkened(0.45))
	hdri_mat.set_shader_parameter("sun_color", sun_c)
	hdri_mat.set_shader_parameter("night", night)
	# HDRI 能量：白天 ~1、夜晚压暗（夜景 HDRI 本身很暗，稍作提亮）
	hdri_mat.set_shader_parameter("hdri_energy", lerpf(1.0, 1.4, night))
	# 太阳方位变化时让 HDRI 的亮部大致跟随（按太阳方位旋转全景）
	hdri_mat.set_shader_parameter("hdri_rot", deg_to_rad(sun.rotation_degrees.y))


func _make_particles() -> void:
	# 雨
	rain = GPUParticles3D.new()
	rain.amount = [700, 1500, 3000][_quality]
	rain.lifetime = 1.1
	rain.visibility_aabb = AABB(Vector3(-60, -40, -60), Vector3(120, 80, 120))
	rain.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(55, 1, 55)
	pm.direction = Vector3(0.1, -1, 0)
	pm.spread = 3.0
	pm.initial_velocity_min = 36.0
	pm.initial_velocity_max = 44.0
	pm.gravity = Vector3(0, -10, 0)
	rain.process_material = pm
	var drop := QuadMesh.new()
	drop.size = Vector2(0.04, 0.9)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = ArtStyle.sw("sky", 0.45)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	drop.material = dm
	rain.draw_pass_1 = drop
	rain.position = Vector3(0, 30, 0)
	add_child(rain)
	# 雪
	snow = GPUParticles3D.new()
	snow.amount = [500, 1200, 2400][_quality]
	snow.lifetime = 7.0
	snow.visibility_aabb = AABB(Vector3(-60, -40, -60), Vector3(120, 80, 120))
	snow.emitting = false
	var sm := ParticleProcessMaterial.new()
	sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sm.emission_box_extents = Vector3(55, 1, 55)
	sm.direction = Vector3(0, -1, 0)
	sm.spread = 25.0
	sm.initial_velocity_min = 2.0
	sm.initial_velocity_max = 4.0
	sm.gravity = Vector3(0.3, -1.2, 0)
	sm.turbulence_enabled = true
	sm.turbulence_noise_strength = 1.5
	sm.scale_min = 0.6
	sm.scale_max = 1.2
	snow.process_material = sm
	var flake := QuadMesh.new()
	flake.size = Vector2(0.18, 0.18)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = ArtStyle.sw("white", 0.9)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flake.material = fm
	snow.draw_pass_1 = flake
	snow.position = Vector3(0, 30, 0)
	add_child(snow)


func set_weather(w: Dictionary) -> void:
	_weather = w
	var kind := str(w.get("kind", "sunny"))
	rain.emitting = kind in ["rain", "storm"]
	if kind == "storm":
		rain.amount_ratio = 1.0
		(rain.process_material as ParticleProcessMaterial).direction = Vector3(0.35, -1, 0.1)
	else:
		rain.amount_ratio = 0.6
		(rain.process_material as ParticleProcessMaterial).direction = Vector3(0.08, -1, 0)
	snow.emitting = kind == "snow"
	_fog_target = {"fog": 0.012, "storm": 0.004, "rain": 0.0028, "snow": 0.003}.get(kind, 0.0012)


func _lerp_keys(h: float) -> Array:
	for i in range(SKY_KEYS.size() - 1):
		var a: Array = SKY_KEYS[i]
		var b: Array = SKY_KEYS[i + 1]
		if h >= a[0] and h <= b[0]:
			var t: float = (h - float(a[0])) / maxf(0.001, float(b[0]) - float(a[0]))
			t = t * t * (3.0 - 2.0 * t)
			return [
				(a[1] as Color).lerp(b[1], t), (a[2] as Color).lerp(b[2], t), (a[3] as Color).lerp(b[3], t),
				lerpf(a[4], b[4], t), lerpf(a[5], b[5], t),
			]
	var z: Array = SKY_KEYS[0]
	return [z[1], z[2], z[3], z[4], z[5]]


func kind_now() -> String:
	return str(_weather.get("kind", "sunny"))


const ArtPreset := preload("res://scripts/world/art_preset.gd")
var _fog_base := -1.0
var _vfog_base := 0.0


func update(delta: float, hour: float, season: int) -> void:
	# v74：还原上一帧写实预设放大前的雾密度（lerp 基于真实值，不累积）
	if _fog_base >= 0.0:
		env.fog_density = _fog_base
		if env.volumetric_fog_enabled:
			env.volumetric_fog_density = _vfog_base
	var k := _lerp_keys(hour)
	var cloud_t := float(_weather.get("cloud", 0.2))
	_cloud = lerpf(_cloud, cloud_t, clampf(delta * 0.5, 0, 1))
	var gray := ArtStyle.sw("gray")
	var top: Color = (k[0] as Color).lerp(gray * (0.3 + 0.7 * k[4]), _cloud * 0.7)
	var hor: Color = (k[1] as Color).lerp(gray * (0.35 + 0.65 * k[4]), _cloud * 0.6)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = hor
	sky_mat.ground_horizon_color = hor.darkened(0.1)
	_sky_top = top
	_sky_hor = hor
	# 太阳轨迹：6 点升起、18 点落下；季节影响高度
	var day_frac := (hour - 6.0) / 12.0
	var elev: float = sin(clampf(day_frac, 0.0, 1.0) * PI) * ([55.0, 68.0, 50.0, 38.0][season]) + 2.0
	var azim := lerpf(-100.0, 100.0, clampf(day_frac, 0.0, 1.0))
	sun.rotation_degrees = Vector3(-elev, azim, 0)
	sun.light_color = k[2]
	var sun_e: float = k[3] * (1.0 - _cloud * 0.55)
	sun.light_energy = sun_e
	sun.visible = sun_e > 0.02
	sun.shadow_enabled = _quality >= 1 and sun_e > 0.15
	moon.rotation_degrees = Vector3(-50, azim + 180.0, 0)
	moon.light_energy = clampf(1.0 - k[3] * 2.0, 0.0, 1.0) * 0.22
	env.ambient_light_energy = (k[4] * (1.0 - _cloud * 0.25) + 0.1) * (0.8 if _hdri_on else 1.0)
	env.background_energy_multiplier = 0.6 + k[4] * 0.5
	night = clampf(1.0 - k[3] / 0.6, 0.0, 1.0)
	env.fog_density = lerpf(env.fog_density, _fog_target + night * 0.0008, clampf(delta * 0.5, 0, 1))
	env.fog_light_color = hor.lerp(ArtStyle.sw("night_blue"), night * 0.5)
	env.glow_intensity = 0.55 + night * 0.6
	env.adjustment_saturation = [1.12, 1.10, 1.02, 0.92][season] - _cloud * 0.12
	# v10：分时段调色（清晨偏冷、正午中性、黄昏暖金、夜晚蓝紫；雨天降饱和、提雾）
	var g := ArtStyle.grade(hour)
	env.adjustment_saturation *= float(g["sat"])
	env.adjustment_contrast = float(g["con"]) + _cloud * -0.04
	env.adjustment_brightness = float(g["bri"])
	sun.light_color = (sun.light_color as Color).lerp(g["tint"], 0.35)
	_update_hdri(hour, _sky_top, _sky_hor, sun.light_color)
	if env.volumetric_fog_enabled:
		var wf := 0.006 if kind_now() in ["rain", "storm", "fog"] else 0.0
		env.volumetric_fog_density = lerpf(env.volumetric_fog_density, float(g["vfog"]) + wf, clampf(delta * 0.4, 0, 1))
		env.volumetric_fog_albedo = (g["tint"] as Color).lerp(ArtStyle.sw("fog_blue"), 0.6)
	# v74：写实画风叠加（低饱和 / 强对比 / ACES / 浓雾）。注意 fog_density / vfog 是 lerp 累积的：
	# 预设只在"本帧输出"上放大，下一帧 lerp 前还原，避免指数增长
	if ArtPreset.is_real():
		_fog_base = env.fog_density
		_vfog_base = env.volumetric_fog_density
		ArtPreset.apply_env(env, night, _cloud)
		sun.light_energy *= 1.15                      # 写实：直射光更强、环境光更弱 → 体积感
		sun.shadow_blur = 0.8                         # 更锐利的阴影边缘
	else:
		_fog_base = -1.0
	# 湿润 / 积雪
	var kind := str(_weather.get("kind", "sunny"))
	wet = move_toward(wet, 1.0 if kind in ["rain", "storm"] else 0.0, delta * (0.08 if kind in ["rain", "storm"] else 0.02))
	snow_cover = move_toward(snow_cover, 1.0 if kind == "snow" else 0.0, delta * (0.03 if kind == "snow" else 0.01))
	if target:
		var tp := target.global_position
		rain.global_position = Vector3(tp.x, tp.y + 28.0, tp.z)
		snow.global_position = Vector3(tp.x, tp.y + 28.0, tp.z)
	night_changed.emit(night)
