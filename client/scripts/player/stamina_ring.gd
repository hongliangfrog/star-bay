extends Control
## 体力环（v13，对标《旷野之息》）：只在消耗 / 回复时出现在角色右下方，满了 1 秒后淡出；
## 低于 25% 变红闪烁；耗尽（喘气）时整圈变灰。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var value := 1.0
var shown := 0.0
var _full_t := 0.0
var _exhausted := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER)
	position = Vector2(60, 40)
	custom_minimum_size = Vector2(44, 44)
	size = Vector2(44, 44)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0


func update(v: float, exhausted: bool, delta: float) -> void:
	var changed := absf(v - value) > 0.0005
	value = v
	_exhausted = exhausted
	if v >= 0.999:
		_full_t += delta
	else:
		_full_t = 0.0
	var want := 1.0 if (changed and v < 0.999) or v < 0.999 or _full_t < 0.8 and shown > 0.05 else 0.0
	shown = move_toward(shown, want, delta * (6.0 if want > shown else 2.0))
	modulate.a = shown
	# 跟随屏幕中心偏右下（角色大致位置）
	var vp := get_viewport_rect().size
	position = vp * 0.5 + Vector2(46, 18)
	queue_redraw()


func _draw() -> void:
	if shown <= 0.01:
		return
	var c := Vector2(22, 22)
	draw_arc(c, 17, 0, TAU, 40, ArtStyle.sw("black", 0.45), 7.0, true)
	var col := ArtStyle.sw("mint")
	if _exhausted:
		col = ArtStyle.sw("gray")
	elif value < 0.25:
		col = ArtStyle.sw("red").lerp(ArtStyle.sw("amber"), 0.5 + 0.5 * sin(Time.get_ticks_msec() / 90.0))
	draw_arc(c, 17, -PI / 2, -PI / 2 + TAU * clampf(value, 0, 1), 40, col, 5.0, true)
