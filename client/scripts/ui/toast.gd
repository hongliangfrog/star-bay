extends VBoxContainer
## 通知堆栈（右侧）：图标 + 标题色条 + 文本，滑入 / 自动消失 / 进度线；按类型着色。
## kind: ok / error / quest / info / money / love

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")

const STYLE := {
	"ok": ["✔", Palette.GOOD], "error": ["⚠", Palette.BAD], "quest": ["🎯", Palette.GOLD],
	"info": ["💬", Palette.ACCENT], "money": ["💰", Palette.GOLD], "love": ["💗", Palette.LOVE],
}
const MAX := 5
const LIFE := 3.6


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	alignment = BoxContainer.ALIGNMENT_END
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func push(text: String, kind: String = "ok") -> void:
	if text.strip_edges() == "":
		return
	var st: Array = STYLE.get(kind, STYLE["ok"])
	var col: Color = st[1]
	var p := PanelContainer.new()
	var sb := UITheme.accent_box(ArtStyle.sw("black", 0.93), col, 12, 14, 10)
	sb.shadow_color = ArtStyle.sw("black", 0.35)
	sb.shadow_size = 12
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(320, 0)
	var v := W.vbox(6)
	var h := W.hbox(10)
	var ic := UITheme.label(str(st[0]), "", 16, col)
	ic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(ic)
	var l := UITheme.label(text, "", 13)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size = Vector2(250, 0)
	h.add_child(l)
	v.add_child(h)
	var line := ColorRect.new()
	line.color = Color(col, 0.55)
	line.custom_minimum_size = Vector2(0, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(line)
	p.add_child(v)
	add_child(p)
	while get_child_count() > MAX:
		var old := get_child(0)
		remove_child(old)
		old.queue_free()
	p.modulate.a = 0.0
	await get_tree().process_frame
	if not is_instance_valid(p):
		return
	var start_x := p.position.x
	p.position.x = start_x + 60
	var tw := p.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 1.0, 0.22)
	tw.tween_property(p, "position:x", start_x, 0.3)
	line.pivot_offset = Vector2.ZERO
	var tl := line.create_tween()
	tl.tween_property(line, "scale:x", 0.0, LIFE).from(1.0)
	var out := p.create_tween()
	out.tween_interval(LIFE)
	out.tween_property(p, "modulate:a", 0.0, 0.35)
	out.tween_callback(p.queue_free)
