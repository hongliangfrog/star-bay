extends Control
## 奇遇窗口（v16，对标梦幻西游的奇遇）：屏幕暗下，一张宣纸卷轴展开——标题、叙述（打字机）、选项；
## 选择后显示结果与收获。播放期间暂停玩家移动。

const P := preload("res://scripts/ui/parchment.gd")

var _dim: ColorRect
var _panel: PanelContainer
var _v: VBoxContainer
var _id := ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim = ColorRect.new()
	_dim.color = Color(0.02, 0.02, 0.04, 0.55)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.visible = false
	add_child(_dim)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", P.box(4, 30))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -320
	_panel.offset_right = 320
	_panel.offset_top = -200
	_panel.offset_bottom = 200
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_v = VBoxContainer.new()
	_v.add_theme_constant_override("separation", 12)
	_panel.add_child(_v)
	_panel.visible = false
	add_child(_panel)
	State.server_msg.connect(func(m):
		if str(m.get("type", "")) == "saga_event" and str(m.get("kind", "")) == "encounter":
			show_encounter(m))


func _clear() -> void:
	for c in _v.get_children():
		c.queue_free()


func show_encounter(m: Dictionary) -> void:
	_id = str(m.get("id", ""))
	_clear()
	_dim.visible = true
	_dim.modulate.a = 0.0
	create_tween().tween_property(_dim, "modulate:a", 1.0, 0.6)
	Juice.pop_in(_panel, 0.9)
	Music.duck(true)
	Juice.play("chime", 0.7)
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set("active", false)
	_v.add_child(P.label("— 奇 遇 —", 13, P.SEAL, 900))
	_v.add_child(P.title(str(m.get("title", "")), 26))
	var t := P.label(str(m.get("text", "")), 16, P.INK, 300)
	_v.add_child(t)
	t.visible_ratio = 0.0
	var tw := create_tween()
	tw.tween_property(t, "visible_ratio", 1.0, clampf(t.text.length() * 0.04, 0.8, 3.5))
	await tw.finished
	_v.add_child(P.rule())
	for o in m.get("options", []):
		var b := P.button(str(o.get("label", "")), _choose.bind(int(o.get("i", 0))), false)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_v.add_child(b)


func _choose(i: int) -> void:
	TownClient.request("saga_choose", {"id": _id, "i": i}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "")), "error")
			return
		_clear()
		_v.add_child(P.title("……", 22))
		var r := P.label(str(m.get("result", "")), 16, P.INK, 300)
		_v.add_child(r)
		for x in m.get("rewards", []):
			_v.add_child(P.label("✦ " + str(x), 14, P.GOLD, 700))
		_v.add_child(P.button("继续", _close))
		Juice.play("success", 0.9))


func _close() -> void:
	Juice.pop_out(_panel)
	create_tween().tween_property(_dim, "modulate:a", 0.0, 0.4).finished.connect(func(): _dim.visible = false)
	Music.duck(false)
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set("active", true)
