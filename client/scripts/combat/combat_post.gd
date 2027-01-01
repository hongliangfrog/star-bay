extends ColorRect
## 战斗后期控制（v16）：只在山海界里启用（星湾镇用 v11 的轻量后期）。
##   hit(pos, heavy)       命中径向模糊（重击更强）
##   ripple(pos)           完美闪身时间波纹
##   shatter()             Boss 转阶段屏幕碎裂
##   set_grade(dark, light, amt, sat)  分区调色（realm_grade 调用）
##   每帧：按玩家生命比例计算 desat / 心跳脉动（< 35% 开始，越低越强），并播放心跳声
## 尊重无障碍设置：flashes 关闭时不做碎裂亮线与径向模糊；slowmo 与此无关

const SHADER := preload("res://shaders/combat_post.gdshader")

var mat: ShaderMaterial
var combat: Node
var _radial := 0.0
var _ripple := -1.0
var _crack := 0.0
var _beat_t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat = ShaderMaterial.new()
	mat.shader = SHADER
	material = mat
	visible = false


func enable(on: bool) -> void:
	visible = on
	if not on:
		_radial = 0.0
		_ripple = -1.0
		_crack = 0.0


func _screen_pos(p: Vector3) -> Vector2:
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(p):
		return Vector2(0.5, 0.5)
	var s := cam.unproject_position(p) / get_viewport_rect().size
	return s.clamp(Vector2.ZERO, Vector2.ONE)


func hit(pos: Vector3, heavy: bool) -> void:
	if not Settings.flashes:
		return
	mat.set_shader_parameter("center", _screen_pos(pos))
	_radial = maxf(_radial, 0.9 if heavy else 0.35)


func ripple(pos: Vector3) -> void:
	mat.set_shader_parameter("center", _screen_pos(pos))
	_ripple = 0.0


func shatter() -> void:
	if not Settings.flashes:
		return
	mat.set_shader_parameter("crack_seed", randf() * 10.0)
	_crack = 1.0


var _g_from: Array = [Color(0.08, 0.1, 0.12), Color(1.0, 0.95, 0.86), 0.0, 1.0]
var _g_to: Array = [Color(0.08, 0.1, 0.12), Color(1.0, 0.95, 0.86), 0.0, 1.0]
var _g_t := 1.0


func set_grade(dark: Color, light: Color, amt: float, sat: float) -> void:
	# 从当前值平滑过渡 1.2 秒
	var k := _ease(_g_t)
	_g_from = [(_g_from[0] as Color).lerp(_g_to[0], k), (_g_from[1] as Color).lerp(_g_to[1], k),
		lerpf(_g_from[2], _g_to[2], k), lerpf(_g_from[3], _g_to[3], k)]
	_g_to = [dark, light, amt, sat]
	_g_t = 0.0


static func _ease(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _apply_grade(rd: float) -> void:
	if _g_t >= 1.0 and _g_t < 2.0:
		return
	_g_t = minf(1.0, _g_t + rd / 1.2)
	var k := _ease(_g_t)
	mat.set_shader_parameter("tint_dark", (_g_from[0] as Color).lerp(_g_to[0], k))
	mat.set_shader_parameter("tint_light", (_g_from[1] as Color).lerp(_g_to[1], k))
	mat.set_shader_parameter("grade_amt", lerpf(_g_from[2], _g_to[2], k))
	mat.set_shader_parameter("sat", lerpf(_g_from[3], _g_to[3], k))
	if _g_t >= 1.0:
		_g_t = 2.0     # 完成，停止每帧写入


func _process(delta: float) -> void:
	if not visible:
		return
	var rd := delta / maxf(Engine.time_scale, 0.05)      # 慢动作时特效按真实时间衰减
	_apply_grade(rd)
	_radial = move_toward(_radial, 0.0, rd * 5.0)
	mat.set_shader_parameter("radial", _radial)
	if _ripple >= 0.0:
		_ripple += rd * 1.6
		if _ripple > 1.0:
			_ripple = -1.0
	mat.set_shader_parameter("ripple_t", _ripple)
	_crack = move_toward(_crack, 0.0, rd * 1.4)
	mat.set_shader_parameter("crack", _crack)
	# 低血量
	var ratio := 1.0
	if combat and is_instance_valid(combat):
		ratio = float(combat.get("hp")) / maxf(1.0, float(combat.get("hp_max")))
	var low := clampf((0.35 - ratio) / 0.35, 0.0, 1.0) if ratio > 0.0 else 0.0
	mat.set_shader_parameter("desat", low)
	var pulse := 0.0
	if low > 0.0:
		var period := lerpf(1.1, 0.55, low)
		_beat_t += rd
		if _beat_t >= period:
			_beat_t = 0.0
			Juice.play("door", 0.55)       # 低沉的"咚"
		var ph := _beat_t / period
		pulse = (exp(-ph * 9.0) + exp(-maxf(ph - 0.18, 0.0) * 9.0) * 0.6 * float(ph > 0.18)) * low
	mat.set_shader_parameter("pulse", pulse)


