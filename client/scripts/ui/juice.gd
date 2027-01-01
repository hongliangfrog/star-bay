extends Node
## 反馈"三件套"（Autoload: Juice，v11，v10 遗留）：每个动作都有 视觉 + 声音 + 动作 回应。
##   Juice.shake(strength, duration)   镜头震动（Perlin 式平滑噪声，指数衰减）
##   Juice.hit_stop(seconds)           时间缓停（关键时刻）
##   Juice.dust(pos) / sparkle(pos) / hearts(pos) / level_ring(pos)   一次性粒子
##   Juice.float_text(pos, text, color)   飘字（弹跳 + 淡出）
##   Juice.pop_in(ctrl) / pop_out(ctrl) / press(button)   UI 统一动效曲线
##   Juice.footstep(pos, indoor)       脚步声（按地面材质）
## 所有强度乘以 content/tuning.yaml 的 juice.* 倍率。

const ArtStyle := preload("res://scripts/core/art_style.gd")
var _shake_amp := 0.0
var _shake_t := 0.0
var _shake_len := 0.3
var _seed := 0.0
var _stop_until := 0
var _pressed_hooked: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_seed = randf() * 100.0


func _process(delta: float) -> void:
	# delta 受 time_scale 影响；震动 / 时间仲裁一律用真实时间
	var rd := delta / maxf(Engine.time_scale, 0.01)
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - rd)
	if _impact_t > 0.0:
		_impact_t = maxf(0.0, _impact_t - rd)
	var now := Time.get_ticks_msec()
	if _stop_until > 0 and now >= _stop_until:
		_stop_until = 0
	if _slow_until > 0 and now >= _slow_until:
		_slow_until = 0
		_slow_scale = 1.0
	# 时间仲裁：hit-stop 优先，其次慢动作，最后 1.0（避免互相覆盖导致卡在慢速 / 提前恢复）
	var want := 1.0
	if _stop_until > 0:
		want = 0.05
	elif _slow_until > 0:
		want = _slow_scale
	if not is_equal_approx(Engine.time_scale, want) and (_stop_until > 0 or _slow_until > 0 or _owned):
		Engine.time_scale = want
	_owned = _stop_until > 0 or _slow_until > 0


# v22：时间仲裁状态
var _slow_until := 0
var _slow_scale := 1.0
var _owned := false
# v22：冲击震动（正弦 / 余弦，振幅 ∝ 动能）
var _impact_amp := 0.0
var _impact_t := 0.0
var _impact_len := 0.2
var _impact_dir := Vector2.RIGHT


## 冲击震动：energy = 动能（焦耳量级，内部对数压缩），持续 0.2 秒。
## 位移 = A·(1 - t)²·(cos(ωt)·d + sin(1.7ωt)·d⊥)，d 为撞击方向在屏幕上的投影
func impact(energy: float, screen_dir := Vector2.RIGHT, seconds := 0.2) -> void:
	var k := Tuning.f("juice", "shake", 1.0) * Settings.shake_scale
	if k <= 0.001 or energy <= 0.0:
		return
	var a := clampf(log(1.0 + energy / 2000.0) * 0.12, 0.02, 0.6) * k
	if a >= _impact_amp * (_impact_t / maxf(_impact_len, 0.01)):
		_impact_amp = a
		_impact_len = maxf(0.05, seconds)
		_impact_t = _impact_len
		_impact_dir = screen_dir.normalized() if screen_dir.length() > 0.01 else Vector2.RIGHT


# ================================================================ 镜头 / 时间 ====
func shake(strength := 0.3, duration := 0.3) -> void:
	var k := Tuning.f("juice", "shake", 1.0) * Settings.shake_scale     # v14.1 无障碍：震动强度
	if k <= 0.001:
		return
	_shake_amp = maxf(_shake_amp if _shake_t > 0.0 else 0.0, strength * k)
	_shake_len = maxf(0.05, duration)
	_shake_t = _shake_len


## 当前帧的震动偏移（镜头 h_offset / v_offset）
func shake_offset() -> Vector2:
	var out := Vector2.ZERO
	if _shake_t > 0.0:
		var decay := pow(_shake_t / _shake_len, 2.0)
		var t := Time.get_ticks_msec() / 1000.0 * 28.0
		out.x = _noise(t + _seed) * _shake_amp * decay
		out.y = _noise(t * 1.13 + _seed + 37.0) * _shake_amp * decay * 0.8
	if _impact_t > 0.0:
		var u := 1.0 - _impact_t / _impact_len          # 0 → 1
		var env := (1.0 - u) * (1.0 - u)
		var w := TAU * 18.0 * u * _impact_len            # 约 18 Hz
		var perp := Vector2(-_impact_dir.y, _impact_dir.x)
		out += (_impact_dir * cos(w) + perp * sin(w * 1.7) * 0.5) * _impact_amp * env
	return out


static func _noise(x: float) -> float:
	# 平滑值噪声（-1 ~ 1）
	var i := floorf(x)
	var f := x - i
	var a := fposmod(sin(i * 12.9898) * 43758.5453, 1.0) * 2.0 - 1.0
	var b := fposmod(sin((i + 1.0) * 12.9898) * 43758.5453, 1.0) * 2.0 - 1.0
	var u := f * f * (3.0 - 2.0 * f)
	return lerpf(a, b, u)


func hit_stop(seconds := -1.0) -> void:
	if seconds < 0.0:
		seconds = Tuning.f("juice", "hit_stop", 0.08)
	if seconds <= 0.0 or not Settings.slowmo:
		return
	# 同一帧多次命中不叠加时长，只取最远的结束时间；单次最多 0.15 秒
	_stop_until = maxi(_stop_until, Time.get_ticks_msec() + int(minf(seconds, 0.15) * 1000.0))
	Engine.time_scale = 0.05
	_owned = true


## v14.1：统一的慢动作入口（尊重无障碍设置"慢动作"开关）
## v22：交给 _process 的时间仲裁，hit-stop 结束后回到慢动作而不是 1.0
func slowmo(scale: float, seconds: float) -> void:
	if not Settings.slowmo:
		return
	_slow_scale = clampf(scale, 0.05, 1.0)
	_slow_until = Time.get_ticks_msec() + int(maxf(0.0, seconds) * 1000.0)
	if _stop_until == 0:
		Engine.time_scale = _slow_scale
	_owned = true


## 立即结束所有时间效果（关卡结束 / 切场景）
func reset_time() -> void:
	_stop_until = 0
	_slow_until = 0
	_slow_scale = 1.0
	_owned = false
	Engine.time_scale = 1.0


# ================================================================ 粒子 ====
func _world() -> Node:
	var s := get_tree().current_scene
	return s if s is Node3D else null


func _burst(pos: Vector3, color: Color, amount: int, speed: float, gravity: float, life: float, size: float, spread := 180.0,
		mesh: Mesh = null, emissive := 0.0) -> void:
	var w := _world()
	if w == null:
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = maxi(1, amount)
	p.lifetime = life
	p.explosiveness = 0.92
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, gravity, 0)
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(0.15, 1.0))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	if emissive > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emissive
	var q := mesh
	if q == null:
		var qm := QuadMesh.new()
		qm.size = Vector2(0.18, 0.18)
		q = qm
	p.mesh = q
	p.material_override = m
	var grad := Gradient.new()
	grad.set_color(0, ArtStyle.sw("white"))
	grad.set_color(1, ArtStyle.sw("white", 0))
	p.color_ramp = grad
	w.add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(life + 0.3, true, false, true).timeout.connect(p.queue_free)


func dust(pos: Vector3) -> void:
	var k := Tuning.f("juice", "dust", 1.0)
	if k <= 0.0:
		return
	_burst(pos + Vector3(0, 0.08, 0), ArtStyle.sw("sand", 0.55), int(5 * k), 1.2, 0.6, 0.55, 1.4, 70.0)


func sparkle(pos: Vector3, color := Color(1.0, 0.9, 0.55)) -> void:
	_burst(pos, color, 14, 3.2, -2.0, 0.7, 0.7, 180.0, null, 2.0)


func hearts(pos: Vector3) -> void:
	_burst(pos, ArtStyle.sw("pink"), 10, 2.0, 1.2, 1.4, 1.3, 40.0, null, 1.5)
	float_text(pos + Vector3(0, 0.3, 0), "♥", ArtStyle.sw("pink"), 96)


func level_ring(pos: Vector3, color := Color(1.0, 0.82, 0.46)) -> void:
	var w := _world()
	if w == null:
		return
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.45
	tm.outer_radius = 0.55
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 3.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.1, 0)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(3.2, 1, 3.2), 0.7).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "position:y", mi.position.y + 1.6, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.7).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)
	sparkle(pos + Vector3(0, 1.0, 0), color)


## 飘字：弹跳出现 → 上浮 → 淡出
func float_text(pos: Vector3, text: String, color := Color(1, 0.86, 0.45), size := 64) -> void:
	var w := _world()
	if w == null:
		return
	var l := Label3D.new()
	l.text = text
	l.font = preload("res://scripts/ui/ui_theme.gd").font(900)
	l.font_size = size
	l.pixel_size = 0.006
	l.outline_size = 12
	l.outline_modulate = ArtStyle.sw("black", 0.8)
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 6
	w.add_child(l)
	l.global_position = pos
	l.scale = Vector3.ONE * 0.2
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE * 1.15, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector3.ONE, 0.1)
	tw.parallel().tween_property(l, "position:y", l.position.y + 1.3, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.35)
	tw.parallel().tween_property(l, "outline_modulate:a", 0.0, 0.35)
	tw.tween_callback(l.queue_free)


## 在主人公头顶飘字（找不到主人公时不做）
func float_on_player(text: String, color := Color(1, 0.86, 0.45)) -> void:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p:
		float_text(p.global_position + Vector3(0, 2.3, 0), text, color)


# ================================================================ UI 动效 ====
## 弹出：TRANS_BACK / EASE_OUT（统一 0.22s）
func pop_in(c: Control, from_scale := 0.9) -> void:
	if c == null:
		return
	c.visible = true
	c.pivot_offset = c.size / 2.0
	c.scale = Vector2.ONE * from_scale
	c.modulate.a = 0.0
	var d := Tuning.f("juice", "ui_pop", 0.22)
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2.ONE, d).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, d * 0.7)


## 消失：EASE_IN 0.14s
func pop_out(c: Control, free_after := false) -> void:
	if c == null or not c.visible:
		return
	c.pivot_offset = c.size / 2.0
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2.ONE * 0.94, 0.14).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "modulate:a", 0.0, 0.14).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func():
		c.visible = false
		c.scale = Vector2.ONE
		c.modulate.a = 1.0
		if free_after:
			c.queue_free())


## 淡入 / 淡出（HUD 元素）
func fade(c: CanvasItem, to: float, d := 0.3) -> void:
	if c == null:
		return
	if to > 0.0:
		c.visible = true
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", to, d).set_trans(Tween.TRANS_SINE)
	if to <= 0.0:
		tw.tween_callback(func(): c.visible = false)


## 按钮按下：缩放到 0.96 再回弹（自动挂到所有 Button 上，见 hook_buttons）
func press(b: Control) -> void:
	b.pivot_offset = b.size / 2.0
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2.ONE * 0.96, 0.05)
	tw.tween_property(b, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 给场景树中所有按钮挂上按压动效（新节点加入时自动挂）
func hook_buttons() -> void:
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if n is BaseButton and not _pressed_hooked.has(n.get_instance_id()):
		_pressed_hooked[n.get_instance_id()] = true
		(n as BaseButton).button_down.connect(press.bind(n))
		(n as BaseButton).tree_exited.connect(func(): _pressed_hooked.erase(n.get_instance_id()))


# ================================================================ 声音 ====
func _sfx() -> Node:
	return get_tree().get_first_node_in_group("sfx")


func play(name: String, pitch := 1.0) -> void:
	var s := _sfx()
	if s:
		s.play(name, pitch)


## 脚步：按地面材质（石板 / 木地板 / 草地）
func footstep(pos: Vector3, indoor := false) -> void:
	var s := _sfx()
	if s == null or not s.has_method("footstep"):
		return
	var surf := "wood" if indoor else _surface_at(pos)
	s.footstep(surf)


func _surface_at(pos: Vector3) -> String:
	# 在公园 / 草地片区 → 草地；其余 → 石板
	for b in State.buildings.values():
		if str(b.get("kind", "")) in ["park", "pocket_park"]:
			if absf(pos.x - float(b["x"])) < float(b["w"]) / 2 and absf(pos.z - float(b["z"])) < float(b["d"]) / 2:
				return "grass"
	return "stone"


# ================================================================ 组合反馈 ====
## 交互：闪光 + 音效 + 轻震
func interact(pos: Vector3) -> void:
	sparkle(pos + Vector3(0, 1.2, 0), ArtStyle.sw("fog_blue"))
	play("click")


func coins(amount: float) -> void:
	if absf(amount) < 0.5:
		return
	float_on_player(("+%d" if amount > 0 else "%d") % int(amount), ArtStyle.sw("gold") if amount > 0 else ArtStyle.sw("coral"))
	if amount > 0:
		play("coin")


func level_up(text: String) -> void:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p:
		level_ring(p.global_position)
		float_text(p.global_position + Vector3(0, 2.5, 0), text, ArtStyle.sw("gold"), 56)
	play("level")
	shake(0.12, 0.35)
	hit_stop()


func heart_moment() -> void:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p:
		hearts(p.global_position + Vector3(0, 1.8, 0))
	play("chime")
	shake(0.08, 0.3)
	hit_stop()


