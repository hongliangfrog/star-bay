extends ColorRect
## 后期（v11 / v13）：轻微暗角 + 胶片颗粒（tuning.post.vignette / grain，0 关闭）
## + 速度线（State.meta "speed_lines" 0~1，由跑酷 / 飞车驱动）。全屏、不拦截鼠标。

const SHADER := preload("res://shaders/post_grain.gdshader")
const SPEED := preload("res://shaders/speed_lines.gdshader")

var _mat: ShaderMaterial
var _lines: ColorRect
var _lmat: ShaderMaterial
var _amt := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	material = _mat
	_lines = ColorRect.new()
	_lines.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lmat = ShaderMaterial.new()
	_lmat.shader = SPEED
	_lines.material = _lmat
	_lines.visible = false
	add_child(_lines)
	Tuning.changed.connect(_apply)
	Settings.changed.connect(_apply)
	_apply()


func _apply() -> void:
	# v74：画风预设（写实：更重的暗角 + 颗粒）
	var pp: Dictionary = preload("res://scripts/world/art_preset.gd").post_params()
	var v := float(pp["vignette"])
	var g := float(pp["grain"])
	_mat.set_shader_parameter("vignette", v)
	_mat.set_shader_parameter("grain", g)
	self_modulate.a = 1.0 if (v > 0.001 or g > 0.001) else 0.0


var _rays: ColorRect
var _rmat: ShaderMaterial
var _ray_k := 0.0


## v30：神光——太阳低（早晚）且在屏幕内时出现；室内 / 阴天 / 夜里关闭
func _update_rays(delta: float) -> void:
	if not Settings.kit_art:
		return
	if _rays == null:
		_rays = ColorRect.new()
		_rays.set_anchors_preset(Control.PRESET_FULL_RECT)
		_rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rmat = ShaderMaterial.new()
		_rmat.shader = preload("res://shaders/god_rays_post.gdshader")
		_rays.material = _rmat
		add_child(_rays)
		move_child(_rays, 0)
	var want := 0.0
	var main := get_tree().current_scene
	var env = main.get("env") if main else null
	var cam := get_viewport().get_camera_3d()
	if env and cam and env.sun and env.sun.visible and not bool(main.get("indoor")):
		var sun_dir: Vector3 = env.sun.global_transform.basis.z      # DirectionalLight 照向 -Z，太阳在 +Z
		var elev := asin(clampf(sun_dir.y, -1, 1))
		var far := cam.global_position + sun_dir * 1000.0
		if not cam.is_position_behind(far) and elev > 0.02 and elev < 0.5:
			var sp := cam.unproject_position(far)
			var vs := get_viewport_rect().size
			var uv := sp / vs
			if uv.x > -0.2 and uv.x < 1.2 and uv.y > -0.2 and uv.y < 1.2:
				_rmat.set_shader_parameter("sun_uv", uv)
				want = (1.0 - elev / 0.5) * (1.0 - clampf(float(State.weather.get("cloud", 0.2)) * 1.2, 0.0, 0.9)) * 0.55
				_rmat.set_shader_parameter("tint", env.sun.light_color)
	_ray_k = move_toward(_ray_k, want, delta * 0.6)
	_rmat.set_shader_parameter("strength", _ray_k)
	_rays.visible = _ray_k > 0.005


func _process(delta: float) -> void:
	_update_rays(delta)
	var want := float(State.get_meta("speed_lines", 0.0)) if State.has_meta("speed_lines") else 0.0
	_amt = move_toward(_amt, want, delta * 3.0)
	_lines.visible = _amt > 0.01
	if _lines.visible:
		_lmat.set_shader_parameter("amount", _amt)


