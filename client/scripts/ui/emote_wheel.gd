extends Control
## 表情轮盘 + 附近频道（v14，对标《魔兽世界》/wave /bow + /say）
##   按住 G：屏幕中央弹出 10 格轮盘，鼠标指向松开即做表情（对最近的居民 / 附近所有人）
##   按 Enter：打开附近频道输入框；输入 "/wave" "/鞠躬" 等等同表情，其他文字 8 米内的居民都听得到
##   居民回应（emote_reply）：头顶气泡 + 回应动作（服务器 social_emote 按人设 / 关系 / 大模型）

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

const EMOTES := [
	["wave", "挥手", "👋", "cheer"], ["bow", "鞠躬", "🙇", "sit"], ["dance", "跳舞", "💃", "cheer"], ["cheer", "欢呼", "🙌", "cheer"],
	["laugh", "大笑", "😂", "talk"], ["clap", "鼓掌", "👏", "cheer"], ["thank", "感谢", "🙏", "talk"], ["hug", "拥抱", "🤗", "cheer"],
	["sit", "坐下", "🪑", "sit"], ["cry", "哭", "😢", "sleep"],
]
const ALIAS := {"/wave": "wave", "/挥手": "wave", "/bow": "bow", "/鞠躬": "bow", "/dance": "dance", "/跳舞": "dance",
	"/cheer": "cheer", "/欢呼": "cheer", "/laugh": "laugh", "/大笑": "laugh", "/clap": "clap", "/鼓掌": "clap",
	"/thank": "thank", "/谢谢": "thank", "/hug": "hug", "/拥抱": "hug", "/sit": "sit", "/坐": "sit", "/cry": "cry", "/哭": "cry"}

var life: Node
var open := false
var _sel := -1
var _chat_input: LineEdit
var _chat_log: RichTextLabel
var _log_lines: Array = []


func setup(l: Node) -> void:
	life = l
	State.server_msg.connect(_on_msg)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "附近频道：说点什么，或输入 /挥手 /鞠躬 /跳舞……（Enter 发送，Esc 取消）"
	_chat_input.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_chat_input.offset_left = -360
	_chat_input.offset_right = 360
	_chat_input.offset_top = -170
	_chat_input.offset_bottom = -136
	_chat_input.visible = false
	_chat_input.text_submitted.connect(_submit)
	add_child(_chat_input)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = true
	_chat_log.scroll_following = true
	_chat_log.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_chat_log.offset_left = 20
	_chat_log.offset_right = 440
	_chat_log.offset_top = -330
	_chat_log.offset_bottom = -200
	_chat_log.add_theme_font_size_override("normal_font_size", 13)
	_chat_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_log.modulate.a = 0.0
	add_child(_chat_log)


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or life == null or not life.active:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit and get_viewport().gui_get_focus_owner() != _chat_input:
		return
	if k.keycode == KEY_G and not k.echo:
		if k.pressed and not open:
			open = true
			_sel = -1
			queue_redraw()
		elif not k.pressed and open:
			open = false
			if _sel >= 0:
				do_emote(str(EMOTES[_sel][0]))
			queue_redraw()
		get_viewport().set_input_as_handled()
	elif k.pressed and not k.echo and k.keycode == KEY_ENTER and not _chat_input.visible:
		_chat_input.visible = true
		_chat_input.grab_focus()
		get_viewport().set_input_as_handled()
	elif k.pressed and k.keycode == KEY_ESCAPE and _chat_input.visible:
		_chat_input.visible = false
		_chat_input.release_focus()
		get_viewport().set_input_as_handled()


func _input_event_mouse(pos: Vector2) -> void:
	var c := get_viewport_rect().size / 2
	var d := pos - c
	if d.length() < 50:
		_sel = -1
	else:
		var a := fposmod(d.angle() + PI / 2 + PI / EMOTES.size(), TAU)
		_sel = int(a / TAU * EMOTES.size()) % EMOTES.size()
	queue_redraw()


func _input(ev: InputEvent) -> void:
	if open and ev is InputEventMouseMotion:
		_input_event_mouse((ev as InputEventMouseMotion).position)


func _draw() -> void:
	if not open:
		return
	var c := get_viewport_rect().size / 2
	var font := UITheme.font(700)
	draw_circle(c, 190, ArtStyle.sw("deep_navy", 0.75))
	draw_arc(c, 190, 0, TAU, 64, ArtStyle.sw("gold", 0.5), 2.0, true)
	for i in EMOTES.size():
		var a := -PI / 2 + TAU * i / EMOTES.size()
		var p := c + Vector2(cos(a), sin(a)) * 130
		var on := i == _sel
		draw_circle(p, 40 if on else 34, ArtStyle.sw("gold", 0.35) if on else ArtStyle.sw("black", 0.5))
		draw_string(UITheme.emoji_font(), p + Vector2(-16, 6), str(EMOTES[i][2]), HORIZONTAL_ALIGNMENT_LEFT, -1, 26)
		draw_string(font, p + Vector2(-30, 30), str(EMOTES[i][1]), HORIZONTAL_ALIGNMENT_CENTER, 60, 13, ArtStyle.sw("offwhite"))
	draw_string(font, c + Vector2(-80, 6), "松开 G 做表情", HORIZONTAL_ALIGNMENT_CENTER, 160, 14, ArtStyle.sw("silver"))


func do_emote(id: String) -> void:
	var row = null
	for e in EMOTES:
		if e[0] == id:
			row = e
	if row == null:
		return
	var p = life.player
	if p and p.avatar:
		p.avatar.set_local_anim(str(row[3]))
		p.set_meta("anim_lock", str(row[3]))
		get_tree().create_timer(2.5).timeout.connect(func():
			if is_instance_valid(p):
				p.set_meta("anim_lock", ""))
		Juice.float_on_player("%s %s" % [row[2], row[1]], ArtStyle.sw("offwhite"))
	var target := ""
	var focus = life.interact.get("target") if life.interact else null
	if life.interact and str(life.interact.get("kind")) == "agent" and focus:
		target = str(focus)
	TownClient.request("emote", {"emote": id, "target": target if target != "" else null}, func(_m): pass)
	_log("[color=#9fb3c8]你%s。[/color]" % str(row[1]))


func _submit(t: String) -> void:
	_chat_input.visible = false
	_chat_input.release_focus()
	_chat_input.text = ""
	t = t.strip_edges()
	if t == "":
		return
	var first := t.split(" ")[0]
	if ALIAS.has(first):
		do_emote(str(ALIAS[first]))
		return
	TownClient.request("nearby_say", {"text": t}, func(_m): pass)
	_log("[color=#ffffff][b]你[/b]：%s[/color]" % t)


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"emote_reply":
			var aid := str(m.get("id", ""))
			_log("[color=#ffd28a][b]%s[/b]：%s[/color]" % [str(m.get("name", "")), str(m.get("text", ""))])
			var c = life.main.chars.get(aid) if life and life.main else null
			if c and is_instance_valid(c):
				c.set_local_anim(str(m.get("anim", "talk")))
				get_tree().create_timer(2.5).timeout.connect(func():
					if is_instance_valid(c):
						c.local_control = false)


func _log(line: String) -> void:
	_log_lines.append(line)
	if _log_lines.size() > 8:
		_log_lines = _log_lines.slice(_log_lines.size() - 8)
	_chat_log.text = "\n".join(_log_lines)
	_chat_log.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(_chat_log, "modulate:a", 0.0, 1.2)
