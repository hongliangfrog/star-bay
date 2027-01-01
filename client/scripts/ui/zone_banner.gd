extends Control
## 区域进入提示（v14，对标《魔兽世界》）：进入新区域时屏幕中上方淡入区域名 + 细线装饰，2.5 秒后淡出。
## 星湾里按片区（content/town.yaml 的 districts rect）自动检测；山海界由 realm.gd 调用 show_zone()。

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var _name: Label
var _line: ColorRect
var _cur := ""
var _acc := 0.0
var _tw: Tween


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -400
	offset_right = 400
	offset_top = 110
	offset_bottom = 180
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name = Label.new()
	_name.add_theme_font_override("font", UITheme.font(900))
	_name.add_theme_font_size_override("font_size", 38)
	_name.add_theme_color_override("font_color", ArtStyle.sw("gold"))
	_name.add_theme_constant_override("outline_size", 10)
	_name.add_theme_color_override("font_outline_color", ArtStyle.sw("ink", 0.85))
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.set_anchors_preset(Control.PRESET_FULL_RECT)
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_name)
	_line = ColorRect.new()
	_line.color = ArtStyle.sw("gold", 0.7)
	_line.position = Vector2(250, 58)
	_line.size = Vector2(300, 2)
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_line)
	modulate.a = 0.0


func show_zone(text: String) -> void:
	if text == _cur:
		return
	_cur = text
	_name.text = text
	if _tw and _tw.is_valid():
		_tw.kill()
	_line.scale = Vector2(0.0, 1.0)
	_line.pivot_offset = Vector2(150, 1)
	_tw = create_tween()
	_tw.tween_property(self, "modulate:a", 1.0, 0.5)
	_tw.parallel().tween_property(_line, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_tw.tween_interval(2.2)
	_tw.tween_property(self, "modulate:a", 0.0, 0.9)


func _process(delta: float) -> void:
	_acc += delta
	if _acc < 0.8 or not State.ready_world:
		return
	_acc = 0.0
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null or p.get_meta("in_realm", false) or p.get_meta("indoor", false):
		return
	var pos := p.global_position
	for d in State.map.get("districts", []):
		var r: Array = d.get("rect", [])
		if r.size() == 4 and pos.x >= float(r[0]) and pos.x <= float(r[2]) and pos.z >= float(r[1]) and pos.z <= float(r[3]):
			show_zone("星湾 · %s" % str(d.get("name", "")))
			return


