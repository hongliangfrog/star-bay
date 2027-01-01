extends CanvasLayer
## v82：大模型深聊窗口（§7.2）。居中大面板（宽 760、高为屏幕 80%），
## 左侧 200 宽人物卡（头像 / 名字 / 关系条 / 心情），右侧消息区（气泡 + 流式 + 多行输入 + 停止 + 在线状态）。
## 打开时通过 player 的 `no_input` meta 暂停移动（复用 E1 的 WASD 守卫）；Esc 关闭。
## 数据流：deep_open → 名片 + 历史 + llm 在线；deep_send → 返回 sid，随后 talk_stream channel=deep 逐段刷新；
## deep_stop → 停止生成。动作由服务器 _llm_done 处理，回 talk_result（据此刷新好感条）。
## ⚠ 与 §7.2“放 HudLayout C 区”差异（按现有代码保守适配）：快聊 dialogue_ui 挂在 life_mode 的常驻可见 layer（非 hud），
##   而 D 阶段已查明人物模式下 `hud.visible=false`——若深聊挂 hud 的 C 区会在游玩时被隐藏。故自带高优先 CanvasLayer 保证可见。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")

signal closed

static var _inst = null    # v82（C4）：深聊窗口单例引用（有效则复用，避免多个窗口叠加）；Variant 以支持动态方法调用


## v82（C4）：三处入口（dialogue_ui / phone_ui / npc_chat）统一调用：已有有效实例则复用，否则新建挂到树根。
## 本脚本无 class_name，静态上下文用 load(自身路径) 实例化（调用方侧的 const DeepChat preload 不受影响）。
static func open_for(tree: SceneTree, id: String, via := "") -> void:
	if tree == null or id == "":
		return
	var dc = _inst
	if dc == null or not is_instance_valid(dc):
		dc = load("res://scripts/ui/deep_chat.gd").new()
		_inst = dc
		tree.root.add_child(dc)
	dc.open(id, via)


## v82（C13）：供其它输入路径判断深聊是否正打开（焦点丢失时按键仍可被全局守卫拦截）
static func is_open() -> bool:
	return _inst != null and is_instance_valid(_inst) and _inst.visible


## v82（C13）：全局 Esc 关闭入口（优先级：交互取消 → 深聊关闭 → 其它）
static func request_close() -> void:
	if _inst != null and is_instance_valid(_inst) and _inst.visible:
		_inst._close()

var target_id := ""
var via := ""
var _npc_name := "对方"
var _active_sid := ""
var _generating := false
var _llm_online := false
var _built := false

# 布局引用
var _panel: PanelContainer
var _scroll: ScrollContainer
var _log: VBoxContainer
var _portrait_box: VBoxContainer
var _name_lbl: Label
var _rel_bar: Control
var _rel_val: Label
var _mood_lbl: Label
var _chip: Label
var _edit: TextEdit
var _send_btn: Button
var _stream_rtl: RichTextLabel = null
var _affinity := 0.0


func _ready() -> void:
	layer = 60                 # v82：高于游玩 HUD（life_layer=2 / saga_layer=6），确保深聊在最前
	visible = false
	_panel = PanelContainer.new()
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)
	State.server_msg.connect(_on_server)
	get_viewport().size_changed.connect(_relayout)


## 对外入口：打开与 target 的深聊（target 可为居民 id 或虚拟 NPC `npc:<bid>:<idx>`；via=="phone" 走手机）
## 调用方可先 add_child 到任意常驻节点；未挂树时本方法自动挂到 root（CanvasLayer 自带可见层）。
func open(t: String, v: String = "") -> void:
	target_id = t
	via = v
	if get_parent() == null:
		get_tree().root.add_child(self)
	if not _built:
		_build()
		_built = true
	_npc_name = State.agent_name(target_id) if State.agents.has(target_id) else "对方"
	_relayout()
	visible = true
	_panel.modulate.a = 1.0
	_pause_player(true)
	_open_request()
	_edit.grab_focus()          # v82：自动聚焦多行输入框（Enter 发送 / Esc 关闭走 _edit.gui_input）


func _build() -> void:
	var sb := UITheme.panel_box(ArtStyle.sw("black", 0.95), 20, Palette.BORDER_HI, 18)
	sb.shadow_size = 30
	sb.shadow_color = ArtStyle.sw("black", 0.5)
	_panel.add_theme_stylebox_override("panel", sb)

	var root := W.hbox(14)
	_panel.add_child(root)

	# ---------------- 左：人物卡 ----------------
	var left := W.vbox(8)
	left.custom_minimum_size = Vector2(200, 0)
	_portrait_box = W.vbox(4)
	_portrait_box.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(_portrait_box)
	_name_lbl = UITheme.label("", "HeadLabel", 22)
	_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_name_lbl)
	var relrow := W.hbox(6)
	_rel_bar = W.need_bar("好感", 50.0, Palette.LOVE)
	_rel_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	relrow.add_child(_rel_bar)
	left.add_child(relrow)
	_rel_val = UITheme.label("", "DimLabel", 11)
	_rel_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_rel_val)
	_mood_lbl = UITheme.label("", "DimLabel", 12)
	_mood_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mood_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_mood_lbl)
	root.add_child(left)
	root.add_child(VSeparator.new())

	# ---------------- 右：消息 + 输入 ----------------
	var right := W.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top := W.hbox(8)
	top.add_child(UITheme.label("深聊", "CapsLabel"))
	_chip = UITheme.label("", "DimLabel", 12, Palette.TEXT_MUTED)
	top.add_child(_chip)
	top.add_child(W.spacer())
	top.add_child(W.button("✕  关闭", _close, "TabButton", "Esc"))
	right.add_child(top)

	_log = W.vbox(6)
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll = W.scroll(_log)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_scroll)

	var h := W.hbox(8)
	_edit = TextEdit.new()
	_edit.placeholder_text = "说点什么……（Enter 发送，Shift+Enter 换行）"
	_edit.custom_minimum_size = Vector2(0, 72)
	_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_edit.gui_input.connect(_on_edit_gui)
	h.add_child(_edit)
	_send_btn = W.button("发送", _on_send_btn, "AccentButton")
	_send_btn.custom_minimum_size = Vector2(96, 72)
	h.add_child(_send_btn)
	right.add_child(h)
	root.add_child(right)


# --------------------------------------------------------------- 请求 ----
func _open_request() -> void:
	TownClient.request("deep_open", {"npc": target_id, "via": via}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "对方现在不方便")), "error")
			_close()
			return
		_llm_online = bool(m.get("llm", false))
		_update_chip()
		_render_card(m.get("npc", {}))
		var hist: Array = m.get("history", [])
		for h in hist:
			if not (h is Dictionary):
				continue
			var role := str(h.get("role", ""))
			var txt := str(h.get("text", "")).replace("【对方说】", "")
			_add_message(_npc_name if role == "assistant" else _me_name(), txt, role == "user")
		var summ := str(m.get("summary", ""))
		if summ.strip_edges() != "":
			_note("📝 更早的聊天：" + summ))


func _send() -> void:
	var t := _edit.text.strip_edges()
	if t == "" or _generating:
		return
	_edit.text = ""
	_add_message(_me_name(), t, true)
	_generating = true
	_active_sid = ""
	_stream_rtl = null
	_send_btn.text = "■ 停止"
	_edit.editable = false
	TownClient.request("deep_send", {"npc": target_id, "text": t, "via": via}, func(m):
		if not m.get("ok", false):
			_finish_stream("")
			State.toast.emit(str(m.get("error", "发送失败")), "error")
			return
		_active_sid = str(m.get("sid", ""))
		_llm_online = bool(m.get("llm", _llm_online))
		_update_chip())


func _on_send_btn() -> void:
	if _generating:
		TownClient.request("deep_stop", {"sid": _active_sid}, func(_m): pass)
	else:
		_send()


# --------------------------------------------------------------- 服务器消息 ----
func _on_server(m: Dictionary) -> void:
	if not visible:
		return
	match str(m.get("type", "")):
		"talk_stream":
			if str(m.get("channel", "")) != "deep":
				return
			if not _generating:
				return
			var sid := str(m.get("sid", ""))
			if _active_sid != "" and sid != _active_sid:
				return
			var txt := str(m.get("text", ""))
			if _stream_rtl == null:
				_stream_rtl = _add_message(str(m.get("name", _npc_name)), "", false)
			var done := bool(m.get("done", false))
			_stream_rtl.text = W.esc(txt) + ("" if done else " [color=#7fe0ec]▍[/color]")
			_scroll_bottom()
			if done:
				_finish_stream("")
				_result_card(m.get("result"))
		"talk_result":
			var npc: Dictionary = m.get("npc", {})
			if str(npc.get("id", "")) == target_id:
				_render_card(npc)


func _finish_stream(_x) -> void:
	_generating = false
	_active_sid = ""
	_stream_rtl = null
	_send_btn.text = "发送"
	_edit.editable = true


# --------------------------------------------------------------- 渲染 ----
func _render_card(npc: Dictionary) -> void:
	if npc.is_empty():
		return
	_npc_name = str(npc.get("name", _npc_name))
	_name_lbl.text = _npc_name
	_affinity = float(npc.get("affinity", _affinity))
	W.set_need_bar(_rel_bar, (_affinity + 100.0) / 2.0, Palette.LOVE)
	(_rel_bar.get_child(2) as Label).text = "%d" % int(_affinity)   # 1.2：条按 -100~100 折算，数字显示真实好感（试玩：条旁写 51、下面写好感 3）
	_rel_val.text = "好感 %.0f · 熟悉 %.0f" % [_affinity, float(npc.get("familiarity", 0))]
	var emo := str(npc.get("emotion", ""))
	_mood_lbl.text = ("%s %s" % [Palette.emotion_icon(emo), emo]) if emo != "" else ""
	# 头像：真实居民用 portrait_for，虚拟 NPC 用 avatar 占位
	W.clear(_portrait_box)
	if State.agents.has(target_id):
		var p: Control = W.portrait_for(target_id, 96)
		_portrait_box.add_child(p)
	else:
		_portrait_box.add_child(W.avatar(_npc_name, Palette.ACCENT, 96))


func _add_message(who: String, text: String, me: bool) -> RichTextLabel:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bub := PanelContainer.new()
	bub.custom_minimum_size = Vector2(460, 0)
	bub.size_flags_horizontal = Control.SIZE_SHRINK_END if me else Control.SIZE_SHRINK_BEGIN
	bub.add_theme_stylebox_override("panel", _bubble_bg(me))
	var vv := W.vbox(2)
	var col: Color = Palette.ACCENT_2 if me else Palette.TEXT_MUTED
	var nm := UITheme.label(who, "DimLabel", 11, col)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if me else HORIZONTAL_ALIGNMENT_LEFT
	var rtl := W.rich("", true, 15)
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.fit_content = true
	rtl.custom_minimum_size = Vector2(430, 0)
	rtl.add_theme_color_override("default_color", Color.WHITE if not me else Palette.TEXT_MUTED.lightened(0.4))
	rtl.text = W.esc(text)
	vv.add_child(nm)
	vv.add_child(rtl)
	bub.add_child(vv)
	if me:
		row.add_child(sp)
		row.add_child(bub)
	else:
		row.add_child(bub)
		row.add_child(sp)
	_log.add_child(row)
	_scroll_bottom()
	return rtl


## 1.2：深聊结果卡——这轮聊天在世界里留下了什么（好感 / TA 记住的事 / 新约定 / 心结），没有变化就不显示。
func _result_card(r) -> void:
	if not (r is Dictionary):
		return
	var parts: Array = []
	var da := int(r.get("affinity_delta", 0))
	if da != 0:
		parts.append("%s 好感 %s%d（%s）" % ["💗" if da > 0 else "💔", "+" if da > 0 else "", da, str(r.get("tag", ""))])
	for t in r.get("new_memories", []):
		parts.append("🧠 %s记住了：%s" % [str(r.get("name", "TA")), str(t)])
	for t in r.get("new_promises", []):
		parts.append("🤝 新约定：%s（手机 → 约定）" % str(t))
	var dh := int(r.get("heart_delta", 0))
	if dh > 0:
		parts.append("✨ 心结「%s」+%d%%" % [str(r.get("heart_title", "")), dh])
	if parts.is_empty():
		return
	_note("—— 这次聊天 ——\n" + "\n".join(parts))


func _note(text: String) -> void:
	var l := UITheme.label(text, "DimLabel", 12, Palette.TEXT_MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_log.add_child(l)
	_scroll_bottom()


func _bubble_bg(me: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	# v82（C11）：气泡底色改语义色（我=teal 压暗、对方=graphite，原硬编码 (0.05,0.22,0.28,0.55)/(0.16,0.17,0.2,0.6)）
	s.bg_color = ArtStyle.sw("teal", 0.55).darkened(0.62) if me else ArtStyle.sw("graphite", 0.6)
	s.border_color = Color(Palette.ACCENT_2, 0.7) if me else Color(Palette.TEXT_MUTED, 0.35)
	s.set_border_width_all(1)
	s.set_corner_radius_all(12)
	s.content_margin_left = 12.0
	s.content_margin_right = 12.0
	s.content_margin_top = 8.0
	s.content_margin_bottom = 8.0
	return s


func _update_chip() -> void:
	_chip.text = "🤖 大模型" if _llm_online else "📴 离线模式"
	_chip.add_theme_color_override("font_color", Palette.GOOD if _llm_online else Palette.TEXT_MUTED)


func _me_name() -> String:
	return State.agent_name(State.player_id)


func _scroll_bottom() -> void:
	if _scroll == null:
		return
	await get_tree().process_frame
	if _scroll != null and is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


# --------------------------------------------------------------- 输入 / 关闭 ----
func _on_edit_gui(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	var k := (ev as InputEventKey).keycode
	if k == KEY_ENTER or k == KEY_KP_ENTER:
		if ev.shift:
			return                         # Shift+Enter：交给 TextEdit 默认换行
		_send()
		get_viewport().set_input_as_handled()
	elif k == KEY_ESCAPE:
		_close()
		get_viewport().set_input_as_handled()


func _relayout() -> void:
	# v82：CanvasLayer 的子 Control 用屏幕坐标，锁中心锚点 + 对称 offset 实现居中（宽 760、高 80%）
	# v82：CanvasLayer 没有 get_viewport_rect()，改走 Viewport.get_visible_rect（并显式标类型）
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var w := minf(760.0, maxf(360.0, vp.x - 40.0))
	var h := maxf(420.0, vp.y * 0.8)
	_panel.custom_minimum_size = Vector2(w, h)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -w * 0.5
	_panel.offset_right = w * 0.5
	_panel.offset_top = -h * 0.5
	_panel.offset_bottom = h * 0.5


func _pause_player(on: bool) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p != null:
		p.set_meta("no_input", on)     # v82：复用 E1 的 WASD 守卫暂停移动


func _close() -> void:
	_pause_player(false)
	_finish_stream("")
	visible = false
	closed.emit()
	queue_free()
