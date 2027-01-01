extends PanelContainer
## 左侧居民列表：头像色块、名字、职业、情绪、当前行动；点击选中并跟随。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")

var _list: VBoxContainer
var _rows: Dictionary = {}     # id -> {root, emo, act, btn}
var _filter: LineEdit
var _count: Label
var _dirty := true
var _acc := 0.0


func _ready() -> void:
	UITheme.make_glass(self, 18, 12)
	custom_minimum_size = Vector2(250, 0)
	var v := W.vbox(8)
	add_child(v)
	var head := W.hbox(6)
	head.add_child(UITheme.label("居民", "TitleLabel"))
	_count = UITheme.label("", "DimLabel")
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_count)
	v.add_child(head)
	_filter = LineEdit.new()
	_filter.placeholder_text = "🔍 搜索姓名 / 职业"
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(func(_t): _dirty = true)
	v.add_child(_filter)
	_list = W.vbox(4)
	v.add_child(W.scroll(_list))
	State.hello.connect(func(_d): _rebuild())
	State.agent_added.connect(func(_a): _rebuild())
	State.agent_removed.connect(func(_id): _rebuild())
	State.agent_updated.connect(_on_update)
	State.selection_changed.connect(func(_id): _highlight())


func _rebuild() -> void:
	W.clear(_list)
	_rows.clear()
	var ids := State.agents.keys()
	ids.sort_custom(func(a, b): return str(State.agents[a].get("name")) < str(State.agents[b].get("name")))
	for aid in ids:
		_add_row(State.agents[aid])
	_count.text = "%d 人" % ids.size()
	_dirty = true
	_highlight()


func _add_row(a: Dictionary) -> void:
	var aid := str(a["id"])
	var btn := Button.new()
	btn.theme_type_variation = "TabButton"
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(0, 54)
	btn.pressed.connect(func(): State.select(aid))
	var h := W.hbox(10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 8
	h.offset_right = -8
	var look: Dictionary = State.appearance.get(aid, {})
	var av := W.avatar(str(a.get("name", "?")), Palette.hexc(look.get("top"), Palette.ACCENT), 36)
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(av)
	var tv := W.vbox(0)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	var top := W.hbox(6)
	var nm := UITheme.label(str(a.get("name", "")), "", 14)
	nm.add_theme_font_override("font", UITheme.font_bold())
	top.add_child(nm)
	var job := UITheme.label(str(a.get("job", "")), "DimLabel")
	job.clip_text = true
	job.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(job)
	tv.add_child(top)
	var act := UITheme.label("", "DimLabel")
	act.clip_text = true
	act.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tv.add_child(act)
	h.add_child(tv)
	var emo := UITheme.label("", "", 18)
	emo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(emo)
	btn.add_child(h)
	_list.add_child(btn)
	_rows[aid] = {"root": btn, "emo": emo, "act": act, "job": job, "name": str(a.get("name", ""))}
	_update_row(a)


func _update_row(a: Dictionary) -> void:
	var r = _rows.get(str(a["id"]))
	if r == null:
		return
	r["emo"].text = Palette.emotion_icon(str(a.get("emotion", "")))
	r["emo"].tooltip_text = str(a.get("emotion", ""))
	var label := str(a.get("label", ""))
	if a.get("convo") != null:
		label = "💬 正在聊天"
	r["act"].text = label if label != "" else "…"
	r["job"].text = str(a.get("job", ""))


func _on_update(a: Dictionary) -> void:
	_update_row(a)


func _highlight() -> void:
	for aid in _rows:
		(_rows[aid]["root"] as Button).set_pressed_no_signal(aid == State.selected)


func _process(delta: float) -> void:
	_acc += delta
	if _dirty and _acc > 0.2:
		_acc = 0.0
		_dirty = false
		var q := _filter.text.strip_edges()
		for aid in _rows:
			var r: Dictionary = _rows[aid]
			(r["root"] as Control).visible = q == "" or str(r["name"]).contains(q) or str(r["job"].text).contains(q)


