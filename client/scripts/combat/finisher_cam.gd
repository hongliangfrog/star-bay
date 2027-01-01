extends CanvasLayer
## v70 终结特写：play(target_pos, player_pos, word) —— 电影黑边 + 白闪定格 + 环绕镜头 1.6 秒 + 冲击波环 + 大字。
## 静态入口：FinisherCam.run(tree, target, player, word)。结束后恢复之前的相机。

const FX := preload("res://scripts/world/fx_util.gd")

var _top: ColorRect
var _bot: ColorRect
var _flash: ColorRect
var _word: Label
var _cam: Camera3D
var _prev: Camera3D
var _t := -1.0
var _center := Vector3.ZERO
var _start_ang := 0.0
var _ring: MeshInstance3D
const DUR := 1.6


static func run(tree: SceneTree, target: Vector3, player_pos: Vector3, word := "终结") -> void:
	var fc := tree.get_first_node_in_group("finisher_cam")
	if fc == null:
		fc = load("res://scripts/combat/finisher_cam.gd").new()
		tree.current_scene.add_child(fc)
	fc.play(target, player_pos, word)


func _ready() -> void:
	layer = 12
	add_to_group("finisher_cam")
	_top = _bar(true)
	_bot = _bar(false)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	_word = Label.new()
	_word.set_anchors_preset(Control.PRESET_CENTER)
	_word.offset_left = -400
	_word.offset_right = 400
	_word.offset_top = -80
	_word.offset_bottom = 80
	_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_word.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_word.add_theme_font_size_override("font_size", 120)
	_word.add_theme_constant_override("outline_size", 18)
	_word.add_theme_color_override("font_outline_color", Color(0.1, 0.02, 0.02))
	_word.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55))
	_word.modulate.a = 0.0
	_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_word)


func _bar(top: bool) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(0, 0, 0)
	r.anchor_left = 0.0
	r.anchor_right = 1.0
	r.anchor_top = 0.0 if top else 1.0
	r.anchor_bottom = 0.0 if top else 1.0
	r.offset_top = 0.0 if top else 0.0
	r.offset_bottom = 0.0
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func play(target: Vector3, player_pos: Vector3, word: String) -> void:
	_center = (target + player_pos) * 0.5
	var d := target - player_pos
	_start_ang = atan2(d.x, d.z) + PI / 2
	_prev = get_viewport().get_camera_3d()
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 50.0
		get_tree().current_scene.add_child(_cam)
	_cam.current = true
	_t = 0.0
	_word.text = word
	_flash.color.a = 0.9
	# 冲击波环
	if _ring == null:
		_ring = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.9
		tm.outer_radius = 1.0
		tm.rings = 32
		tm.ring_segments = 4
		_ring.mesh = tm
		_ring.material_override = FX.glow_mat(Color(1.0, 0.85, 0.5, 0.8), null, false)
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		get_tree().current_scene.add_child(_ring)
	_ring.global_position = target + Vector3(0, 0.3, 0)
	_ring.visible = true
	Juice.hit_stop(0.18)
	Juice.slowmo(0.25, DUR * 0.8)
	Juice.shake(0.6, 0.5)
	Juice.play("chapter")


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	# 慢动作下仍按真实时间推进镜头
	var real := delta / maxf(0.05, Engine.time_scale)
	_t += real
	var k := clampf(_t / DUR, 0.0, 1.0)
	var bar_h := get_viewport().get_visible_rect().size.y * 0.11 * clampf(minf(k * 6.0, (1.0 - k) * 6.0), 0.0, 1.0)
	_top.offset_bottom = bar_h
	_bot.offset_top = -bar_h
	_flash.color.a = maxf(0.0, _flash.color.a - real * 3.5)
	_word.modulate.a = clampf(minf((k - 0.1) * 5.0, (1.0 - k) * 4.0), 0.0, 1.0)
	_word.scale = Vector2.ONE * (1.3 - 0.3 * clampf(k * 4.0, 0.0, 1.0))
	_word.pivot_offset = _word.size / 2
	var a := _start_ang + k * 1.4
	var r := 6.5 - k * 1.5
	_cam.global_position = _center + Vector3(sin(a) * r, 1.4 + k * 1.2, cos(a) * r)
	_cam.look_at(_center + Vector3(0, 1.2, 0), Vector3.UP)
	if _ring:
		_ring.scale = Vector3.ONE * (1.0 + k * 14.0)
		(_ring.material_override as StandardMaterial3D).albedo_color.a = (1.0 - k) * 0.8
	if k >= 1.0:
		_t = -1.0
		_top.offset_bottom = 0
		_bot.offset_top = 0
		_word.modulate.a = 0.0
		if _ring:
			_ring.visible = false
		if _prev and is_instance_valid(_prev):
			_prev.current = true
