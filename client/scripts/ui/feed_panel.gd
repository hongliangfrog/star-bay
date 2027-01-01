extends PanelContainer
## 底部信息流：事件 / 对话 两个标签页。点击条目定位相关居民。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")

signal locate(agent_id: String)

const MAX_ROWS := 120

var _tab := "events"
var _events_box: VBoxContainer
var _talk_box: VBoxContainer
var _events_scroll: ScrollContainer
var _talk_scroll: ScrollContainer
var _btns: Dictionary = {}
var _min_imp := 3
var _collapsed := false


func _ready() -> void:
	UITheme.make_glass(self, 18, 12)
	custom_minimum_size = Vector2(0, 200)
	var v := W.vbox(6)
	add_child(v)
	var h := W.hbox(4)
	for t in [["events", "📜 小镇动态"], ["talk", "💬 对话"]]:
		var b := W.button(t[1], _set_tab.bind(t[0]), "TabButton")
		b.toggle_mode = true
		_btns[t[0]] = b
		h.add_child(b)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	var filt := OptionButton.new()
	filt.add_item("全部", 0)
	filt.add_item("一般以上", 1)
	filt.add_item("仅重要", 2)
	filt.select(1)
	filt.focus_mode = Control.FOCUS_NONE
	filt.item_selected.connect(_on_filter)
	h.add_child(filt)
	var col := W.button("▾", Callable(), "TabButton", "折叠 / 展开")
	col.pressed.connect(func():
		_collapsed = not _collapsed
		col.text = "▴" if _collapsed else "▾"
		(_events_scroll.get_parent() as Control).visible = not _collapsed
		custom_minimum_size.y = 46 if _collapsed else 200)
	h.add_child(col)
	v.add_child(h)
	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(stack)
	_events_box = W.vbox(3)
	_events_scroll = W.scroll(_events_box)
	_events_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_events_scroll)
	_talk_box = W.vbox(3)
	_talk_scroll = W.scroll(_talk_box)
	_talk_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_talk_scroll)
	_set_tab("events")
	State.hello.connect(_on_hello)
	State.event_added.connect(_on_event)
	State.dialogue_line.connect(_on_line)
	State.dialogue_started.connect(_on_dstart)


func _set_tab(t: String) -> void:
	_tab = t
	for k in _btns:
		(_btns[k] as Button).set_pressed_no_signal(k == t)
	_events_scroll.visible = t == "events"
	_talk_scroll.visible = t == "talk"


func _rebuild_events() -> void:
	W.clear(_events_box)
	var n := 0
	for ev in State.events:
		if int(ev.get("importance", 3)) < _min_imp or str(ev.get("type")) in ["weather"]:
			continue
		_events_box.add_child(_event_row(ev))
		n += 1
		if n >= MAX_ROWS:
			break


func _event_row(ev: Dictionary) -> Control:
	var imp := int(ev.get("importance", 3))
	var col := Palette.event_color(str(ev.get("type", "")))
	var b := Button.new()
	b.theme_type_variation = "TabButton"
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 26)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var actors: Array = ev.get("actors", [])
	if not actors.is_empty():
		b.pressed.connect(func(): locate.emit(str(actors[0])))
	var h := W.hbox(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 6
	var bar := ColorRect.new()
	bar.color = col
	bar.custom_minimum_size = Vector2(3, 0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(bar)
	var tm := str(ev.get("time", ""))
	var t := UITheme.label(tm.substr(maxi(0, tm.length() - 5)), "DimLabel")
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.custom_minimum_size = Vector2(40, 0)
	h.add_child(t)
	var l := UITheme.label(str(ev.get("text", "")), "", 13, Palette.TEXT if imp < 6 else col.lightened(0.35))
	if imp >= 7:
		l.add_theme_font_override("font", UITheme.font_bold())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	b.tooltip_text = str(ev.get("text", ""))
	b.add_child(h)
	return b


func _on_event(ev: Dictionary) -> void:
	if int(ev.get("importance", 3)) < _min_imp or str(ev.get("type")) == "weather":
		return
	var row := _event_row(ev)
	_events_box.add_child(row)
	_events_box.move_child(row, 0)
	while _events_box.get_child_count() > MAX_ROWS:
		var c := _events_box.get_child(_events_box.get_child_count() - 1)
		_events_box.remove_child(c)
		c.queue_free()


func _on_dstart(info: Dictionary) -> void:
	var l := W.rich("[color=#6b7688]── %s · %s 与 %s 开始聊天 ──[/color]" % [W.esc(str(info.get("place_name", ""))), W.esc(str(info.get("a_name", ""))), W.esc(str(info.get("b_name", "")))], true, 12)
	_push_talk(l)


func _on_line(ln: Dictionary) -> void:
	var sid := str(ln.get("speaker", ""))
	var look: Dictionary = State.appearance.get(sid, {})
	var col := Palette.hexc(look.get("top"), Palette.ACCENT).lightened(0.3)
	var emo := Palette.emotion_icon(str(ln.get("emotion", "")))
	var r := W.rich("[color=#6b7688]%s[/color] [color=#%s][b]%s[/b][/color] [color=#6b7688]→ %s[/color] %s  %s" % [
		str(ln.get("time", "")), col.to_html(false), W.esc(str(ln.get("name", ""))), W.esc(str(ln.get("to_name", ""))), emo, W.esc(str(ln.get("text", "")))], true, 13)
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and sid != "player":
			locate.emit(sid))
	_push_talk(r)


func _push_talk(c: Control) -> void:
	_talk_box.add_child(c)
	while _talk_box.get_child_count() > MAX_ROWS:
		var x := _talk_box.get_child(0)
		_talk_box.remove_child(x)
		x.queue_free()
	if _talk_scroll.visible:
		await get_tree().process_frame
		_talk_scroll.scroll_vertical = int(_talk_scroll.get_v_scroll_bar().max_value)


func _on_filter(i: int) -> void:
	_min_imp = [1, 3, 6][i]
	_rebuild_events()


func _on_hello(_d: Dictionary) -> void:
	_rebuild_events()
	W.clear(_talk_box)
