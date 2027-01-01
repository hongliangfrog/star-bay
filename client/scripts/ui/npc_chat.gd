extends PanelContainer
## 室内 NPC 对话条（v6）：轻量聊天窗（屏幕下方），大模型流式显示（talk_stream channel = npc），Esc 关闭。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const DeepChat := preload("res://scripts/ui/deep_chat.gd")   # v82：深聊入口（§7.2）

signal closed

var bid := ""
var npc_idx := 0
var role := "guest"
var speaker_id := ""
var npc_node: Node3D
var _name: Label
var _role: Label
var _log: RichTextLabel
var _cur: RichTextLabel
var _input: LineEdit
var _scroll: ScrollContainer


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("black", 0.93), 20, Palette.BORDER_HI, 16))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -380
	offset_right = 380
	offset_top = -290
	offset_bottom = -24
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := W.vbox(8)
	var h := W.hbox(8)
	_name = UITheme.label("", "HeadLabel", 18, Palette.GOLD)
	h.add_child(_name)
	_role = UITheme.label("", "DimLabel")
	h.add_child(_role)
	h.add_child(W.spacer())
	h.add_child(UITheme.chip("🤖 AI 驱动", Palette.ACCENT))
	h.add_child(W.button("💬 深聊", _open_deep, "TabButton", "和大模型长聊"))   # v82：深聊入口
	h.add_child(W.button("✕", close, "IconButton", "结束（Esc）"))
	v.add_child(h)
	var body := W.vbox(6)
	_log = W.rich("", true, 13)
	body.add_child(_log)
	_cur = W.rich("", true, 16)
	body.add_child(_cur)
	_scroll = W.scroll(body)
	_scroll.custom_minimum_size = Vector2(0, 150)
	v.add_child(_scroll)
	var ih := W.hbox(8)
	_input = LineEdit.new()
	_input.placeholder_text = "说点什么……（回车发送）"
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.max_length = 160
	_input.text_submitted.connect(func(_t): _send())
	ih.add_child(_input)
	ih.add_child(W.button("发送", _send, "AccentButton"))
	v.add_child(ih)
	add_child(v)
	visible = false
	State.server_msg.connect(_on_msg)


func open(building: String, idx: int, role_key: String, node: Node3D) -> void:
	bid = building
	npc_idx = idx
	role = role_key
	npc_node = node
	_log.text = ""
	_cur.text = "[color=#8fa3b8]……[/color]"
	visible = true
	FX.slide_in(self, Vector2(0, 30), 0.25)
	_request("")
	_input.grab_focus()


func close() -> void:
	if visible:
		visible = false
		closed.emit()


## v82：室内虚拟 NPC 深聊（§7.2 入口③）——用虚拟 id `npc:<bid>:<idx>`，服务器侧用 director.virtual 生成人设；v82（C4）改走 open_for 单例
func _open_deep() -> void:
	if bid == "":
		return
	DeepChat.open_for(get_tree(), "npc:%s:%d" % [bid, npc_idx], "")


func _unhandled_key_input(ev: InputEvent) -> void:
	if visible and ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _send() -> void:
	var t := _input.text.strip_edges()
	if t == "":
		return
	_input.text = ""
	_push_cur()
	_log.append_text("[right][color=#7fe0ec][b]我[/b][/color]  %s[/right]\n" % W.esc(t))
	_cur.text = "[color=#8fa3b8]%s 在想怎么回答 …[/color]" % W.esc(_name.text)
	_request(t)


func _push_cur() -> void:
	var c := _cur.get_parsed_text().strip_edges()
	if c != "" and not c.ends_with("…") and c != "……":
		_log.append_text("[color=#ffd18a][b]%s[/b][/color]  %s\n" % [W.esc(_name.text), W.esc(c)])


func _request(text: String) -> void:
	TownClient.request("npc_talk", {"target": bid, "npc": npc_idx, "role": role, "text": text}, func(m):
		if not m.get("ok", false):
			_cur.text = W.esc(str(m.get("error", "")))
			return
		speaker_id = str(m.get("id", ""))
		_name.text = str(m.get("name", ""))
		_role.text = str(m.get("role", "")))


func _on_msg(m: Dictionary) -> void:
	if not visible or str(m.get("type", "")) != "talk_stream" or str(m.get("channel", "")) != "npc":
		return
	if speaker_id != "" and str(m.get("speaker", "")) != speaker_id:
		return
	var txt := str(m.get("text", ""))
	_cur.text = W.esc(txt) + ("" if m.get("done", false) else " [color=#7fe0ec]▍[/color]")
	if m.get("done", false) and npc_node and is_instance_valid(npc_node) and npc_node.has_method("_set_bubble"):
		npc_node.call("_set_bubble", txt, State.game_t + 6.0, "say")
	await get_tree().process_frame
	_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
