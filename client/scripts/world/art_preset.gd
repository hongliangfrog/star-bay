extends RefCounted
## v74 画风预设：toon（现有，原样）/ real（写实电影感：参考黑神话的低饱和、强对比、浓郁体积雾、冷暖分离）。
## apply_env(env, ctl) 在 environment_ctl.update() 末尾每帧调用（叠加在分时段调色之上）；
## post_params() 给 post_fx 用（暗角 / 颗粒）；camera(cam) 给玩家镜头设景深 / 曝光。

static func is_real() -> bool:
	return Settings.art_style == "real"


static func apply_env(env: Environment, night: float, cloud: float) -> void:
	if env == null or not is_real():
		return
	# ACES：高光柔和滚降、暗部更沉（AgX 偏"干净"，ACES 更"电影"）
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.92 + night * 0.15
	env.tonemap_white = 8.0
	# 低饱和 + 强对比 + 暗部轻压（黑神话式的"厚重"）
	env.adjustment_saturation *= 0.72
	env.adjustment_contrast = env.adjustment_contrast * 1.12
	env.adjustment_brightness *= 0.96
	# 环境光降低 → 明暗对比更强，阴影更有体积
	env.ambient_light_energy *= 0.7
	env.ambient_light_sky_contribution = 0.85
	# 更重的空气透视 + 体积雾（远景发灰发蓝，层次感）
	env.fog_density *= 1.6
	env.fog_aerial_perspective = 0.55
	env.fog_sky_affect = 0.45
	if env.volumetric_fog_enabled:
		env.volumetric_fog_density *= 1.8
		env.volumetric_fog_anisotropy = 0.7          # 更强的逆光光柱
		env.volumetric_fog_length = 120.0
	# 辉光收敛：写实不需要卡通式的大片泛光
	env.glow_intensity *= 0.6
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.4
	# SSAO 加重：接触阴影 / 缝隙更实
	if env.ssao_enabled:
		env.ssao_intensity = 2.2
		env.ssao_radius = 1.6
		env.ssao_power = 1.6


## 进入写实 / 卡通时一次性设置（不是每帧都要改的）
static func on_switch(env: Environment) -> void:
	if env == null:
		return
	if not is_real():
		env.tonemap_mode = Environment.TONE_MAPPER_AGX if Settings.quality >= 1 else Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.0
		env.tonemap_white = 6.0
		env.glow_bloom = 0.04
		env.glow_hdr_threshold = 1.1
		env.fog_aerial_perspective = 0.35
		if env.volumetric_fog_enabled:
			env.volumetric_fog_anisotropy = 0.55


static func post_params() -> Dictionary:
	if is_real():
		return {"vignette": 0.38, "grain": 0.055}
	return {"vignette": Tuning.f("post", "vignette", 0.22), "grain": Tuning.f("post", "grain", 0.04)}


## 玩家镜头（FOV -6° / 远景景深）在 player_controller._update_camera / _apply_dof 里按 Settings.art_style 处理


## 切换画风：保存设置 → 环境复位 → 所有角色重建模型（主人公 + 居民 + 街头 NPC）
static func toggle(main: Node) -> void:
	Settings.set_value("art_style", "toon" if is_real() else "real")
	var env_ctl = main.get("env")
	if env_ctl and env_ctl.get("env"):
		on_switch(env_ctl.env)
	var n := 0
	for c in main.get_tree().get_nodes_in_group("characters"):
		if c.has_method("rebuild_model"):
			c.rebuild_model()
			n += 1
	var real_ok := ResourceLoader.exists("res://assets/models/characters/real_a.glb")
	State.toast.emit("🎨 画风：%s（%d 个角色已更新）%s" % ["写实" if is_real() else "卡通", n,
		"" if real_ok or not is_real() else "——写实角色模型尚未生成，仅切换了调色"], "info")
