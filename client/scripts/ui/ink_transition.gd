extends ColorRect
## 水墨转场（v14）：cover() 墨迹晕开盖满屏幕，reveal() 散开；chapter_card() 宣纸底 + 书法标题（章回卡）。
## 用法：await InkTransition.cover(0.8)  →  切场景  →  await InkTransition.reveal(0.9)

const SHADER := preload("res://shaders/ink_wipe.gdshader")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var _mat: ShaderMaterial
var _title: Label
var _sub: Label
var _seal: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	material = _mat
	_mat.set_shader_parameter("progress", 0.0)
	visible = false
	_title = _mk(96, ArtStyle.sw("ink"), 900)
	_title.set_anchors_preset(Control.PRESET_CENTER)
	_title.offset_left = -600
	_title.offset_right = 600
	_title.offset_top = -90
	_title.offset_bottom = 30
	add_child(_title)
	_sub = _mk(26, ArtStyle.sw("stone_dark"), 500)
	_sub.set_anchors_preset(Control.PRESET_CENTER)
	_sub.offset_left = -600
	_sub.offset_right = 600
	_sub.offset_top = 40
	_sub.offset_bottom = 90
	add_child(_sub)
	# 朱红印章
	_seal = _mk(30, ArtStyle.sw("offwhite"), 900)
	_seal.text = "山海"
	var sb := StyleBoxFlat.new()
	sb.bg_color = ArtStyle.sw("crimson")
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_seal.add_theme_stylebox_override("normal", sb)
	_seal.set_anchors_preset(Control.PRESET_CENTER)
	_seal.offset_left = 360
	_seal.offset_right = 440
	_seal.offset_top = 40
	_seal.offset_bottom = 90
	add_child(_seal)
	_text_visible(false)


func _mk(size: int, col: Color, w: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", UITheme.font(w))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _text_visible(on: bool) -> void:
	_title.visible = on
	_sub.visible = on
	_seal.visible = on


func cover(dur := 0.8, paper := false) -> void:
	visible = true
	_mat.set_shader_parameter("paper_mix", 1.0 if paper else 0.0)
	_mat.set_shader_parameter("origin", Vector2(randf_range(0.4, 0.6), randf_range(0.4, 0.6)))
	var tw := create_tween()
	tw.tween_method(func(v: float): _mat.set_shader_parameter("progress", v), 0.0, 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	Juice.play("door", 0.5)
	await tw.finished


func reveal(dur := 0.9) -> void:
	_text_visible(false)
	var tw := create_tween()
	tw.tween_method(func(v: float): _mat.set_shader_parameter("progress", v), 1.0, 0.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished
	visible = false


## 章回卡：宣纸底 + 大字标题 + 副标题 + 朱印，停留 hold 秒后散开
func chapter_card(title: String, sub: String, hold := 2.6) -> void:
	await cover(0.7, true)
	_title.text = title
	_sub.text = sub
	_text_visible(true)
	for n in [_title, _sub, _seal]:
		n.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_title, "modulate:a", 1.0, 0.6)
	tw.parallel().tween_property(_title, "scale", Vector2.ONE, 0.6).from(Vector2.ONE * 1.08)
	tw.tween_property(_sub, "modulate:a", 1.0, 0.4)
	tw.tween_property(_seal, "modulate:a", 1.0, 0.2)
	tw.tween_callback(func(): Juice.play("chapter"); Juice.shake(0.05, 0.2))
	await tw.finished
	await get_tree().create_timer(hold).timeout
	await reveal(0.9)
