extends Control
## 剧情界面（v7）：电影化对白（上下黑边 + 打字机字幕 + 点击 / 空格继续）、章节标题卡、抉择选项、目标提示与目标光柱。
## 数据：服务器 story_event（scene / choice / chapter / objective_done / end）与 story_state。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")

signal objective_changed(obj: Dictionary)

var sfx: Node
var state: Dictionary = {}
var _bar_top: ColorRect
var _bar_bot: ColorRect
var _scene: Control
var _speaker: Label
var _text: RichTextLabel
var _hint: Label
var _lines: Array = []
var _li := 0
var _tw: Tween
var _choice: PanelContainer
var _choice_box: VBoxContainer
var _card: Label
var _card_sub: Label
var _card_box: VBoxContainer
var _local := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_top = ColorRect.new()
	_bar_top.color = ArtStyle.sw("black", 0.92)
	_bar_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_bar_top.offset_bottom = 0
	_bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar_top)
	_bar_bot = ColorRect.new()
	_bar_bot.color = ArtStyle.sw("black", 0.92)
	_bar_bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bar_bot.offset_top = 0
	_bar_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar_bot)
	# 对白
	_scene = Control.new()
	_scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scene.mouse_filter = Control.MOUSE_FILTER_STOP
	_scene.gui_input.connect(_scene_input)
	var box := W.vbox(10)
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = -520
	box.offset_right = 520
	box.offset_top = -190
	box.offset_bottom = -40
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speaker = UITheme.label("", "HeadLabel", 22, Palette.GOLD)
	_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_speaker)
	_text = W.rich("", true, 22)
	_text.add_theme_constant_override("line_separation", 8)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_text)
	_hint = UITheme.label("点击 / 空格 继续", "MutedLabel")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_hint)
	_scene.add_child(box)
	_scene.visible = false
	add_child(_scene)
	# 抉择
	_choice = W.modal_panel(22, 24)
	_choice.anchor_left = 0.5
	_choice.anchor_right = 0.5
	_choice.anchor_top = 0.5
	_choice.anchor_bottom = 0.5
	_choice.offset_left = -300
	_choice.offset_right = 300
	_choice.grow_vertical = Control.GROW_DIRECTION_BOTH
	_choice_box = W.vbox(10)
	_choice.add_child(_choice_box)
	_choice.visible = false
	add_child(_choice)
	# 章节标题卡
	_card_box = W.vbox(6)
	_card_box.anchor_left = 0.5
	_card_box.anchor_right = 0.5
	_card_box.anchor_top = 0.38
	_card_box.anchor_bottom = 0.38
	_card_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_sub = UITheme.label("", "CapsLabel", 16, Palette.GOLD)
	_card_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_box.add_child(_card_sub)
	_card = UITheme.label("", "HeadLabel", 42)
	_card.add_theme_font_override("font", UITheme.font_title())    # v11：章节标题用标题字体
	_card.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_theme_constant_override("outline_size", 10)
	_card.add_theme_color_override("font_outline_color", ArtStyle.sw("black", 0.7))
	_card_box.add_child(_card)
	_card_box.modulate.a = 0.0
	add_child(_card_box)
	State.server_msg.connect(_on_msg)


func refresh() -> void:
	TownClient.request("get_view", {"system": "story", "name": "state"}, func(m):
		if m.get("data") is Dictionary:
			_set_state(m["data"]))
	TownClient.request("story_start", {}, func(_m): pass)


func busy() -> bool:
	return _scene.visible or _choice.visible


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"story_state":
			_set_state(m)
		"story_event":
			match str(m.get("kind", "")):
				"scene":
					_local = bool(m.get("local", false))     # 心动事件等非主线对白：结束时不推进剧情
					_play_scene(m.get("lines", []))
				"choice":
					_show_choice(m)
				"chapter":
					_title_card("第 %d 章" % int(m.get("index", 1)), str(m.get("title", "")))
				"chapter_done":
					State.toast.emit("📖 %s · 完成" % str(m.get("title", "")), "ok")
				"objective_done":
					if sfx:
						sfx.play("success")
					State.toast.emit("✔ " + str(m.get("text", "")), "ok")
				"end":
					_title_card("剧终", "《%s》" % str(m.get("title", "")))


func _set_state(d: Dictionary) -> void:
	state = d
	objective_changed.emit(d.get("objective", {}) if d.get("objective") is Dictionary else {})


# ------------------------------------------------------------ 对白 ----
func _play_scene(lines: Array) -> void:
	_lines = lines
	_li = 0
	_scene.visible = true
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_bar_top, "offset_bottom", 90.0, 0.5)
	tw.tween_property(_bar_bot, "offset_top", -220.0, 0.5)
	_show_line()


func _show_line() -> void:
	if _li >= _lines.size():
		_end_scene()
		return
	var ln: Dictionary = _lines[_li]
	var who := str(ln.get("who", ""))
	var role := str(ln.get("role", ""))
	_speaker.text = who
	_speaker.visible = who != ""
	var col := "#e8eef5" if role != "narrator" else "#b9c4d0"
	var txt := str(ln.get("text", ""))
	# 1.2 修复：旁白的 [i] 以前没有闭合，[/color] 会原样露在字幕末尾（实机截图「……一个人。[/col」）
	var it := role == "narrator"
	_text.text = "[center][color=%s]%s%s%s[/color][/center]" % [col, "[i]" if it else "", W.esc(txt), "[/i]" if it else ""]
	_text.visible_ratio = 0.0
	if _tw and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_property(_text, "visible_ratio", 1.0, clampf(txt.length() * 0.045, 0.4, 3.0))


func _next() -> void:
	if _tw and _tw.is_valid() and _tw.is_running():
		_tw.kill()
		_text.visible_ratio = 1.0
		return
	if sfx:
		sfx.play("click")
	_li += 1
	_show_line()


func _scene_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_next()


func _unhandled_key_input(ev: InputEvent) -> void:
	if not _scene.visible or not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	var k := (ev as InputEventKey).keycode
	if k in [KEY_SPACE, KEY_ENTER, KEY_E]:
		_next()
		get_viewport().set_input_as_handled()
	elif k == KEY_ESCAPE:
		_li = _lines.size()
		_show_line()
		get_viewport().set_input_as_handled()


func _end_scene() -> void:
	_scene.visible = false
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_bar_top, "offset_bottom", 0.0, 0.4)
	tw.tween_property(_bar_bot, "offset_top", 0.0, 0.4)
	if not _local:
		TownClient.request("story_scene_done", {}, func(_m): pass)
	_local = false


# ------------------------------------------------------------ 抉择 ----
func _show_choice(m: Dictionary) -> void:
	W.clear(_choice_box)
	_choice_box.add_child(UITheme.label("✦ 抉择", "CapsLabel", 14, Palette.GOLD))
	var t := UITheme.label(str(m.get("text", "")), "HeadLabel", 20)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_choice_box.add_child(t)
	for o in m.get("options", []):
		var b := W.button("  " + str(o.get("label", "")), _choose.bind(int(o.get("i", 0))), "ListButton")
		b.custom_minimum_size = Vector2(0, 48)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_choice_box.add_child(b)
	_choice.visible = true
	FX.pop_in(_choice, 0.25)


func _choose(i: int) -> void:
	_choice.visible = false
	if sfx:
		sfx.play("success")
	TownClient.request("story_choose", {"i": i}, func(_m): pass)


# ------------------------------------------------------------ 标题卡 ----
func _title_card(sub: String, title: String) -> void:
	if sfx:
		sfx.play("chapter")
	_card_sub.text = sub
	_card.text = title
	var tw := create_tween()
	tw.tween_property(_card_box, "modulate:a", 1.0, 0.8)
	tw.tween_interval(2.6)
	tw.tween_property(_card_box, "modulate:a", 0.0, 1.0)
