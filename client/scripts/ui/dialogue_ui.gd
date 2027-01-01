extends PanelContainer
## 玩家对话界面（电影化）：
##   左侧大头像（情绪角标 + 关系环）、名字 / 关系标签 / 职业
##   关系条（好感 / 信任 / 熟悉 / 爱慕，平滑动画）+ 飘字（好感 ±N）
##   台词区：最新一句打字机效果，历史记录可滚动
##   选项：按意图分组的卡片按钮（数字键 1~9 快捷选择），自由输入框
## 对外接口保持不变：open(id) / on_line(ln) / _close() / closed 信号

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const DeepChat := preload("res://scripts/ui/deep_chat.gd")   # v82：深聊入口（§7.2）

signal closed

const KIND_STYLE := {
	"flirt": ["💗", Palette.LOVE], "confess": ["💌", Palette.LOVE], "propose": ["💍", Palette.LOVE],
	"argue": ["⚡", Palette.BAD], "quest": ["📌", Palette.ACCENT_2], "gift": ["🎁", Palette.GOOD],
	"bye": ["👋", Palette.TEXT_MUTED], "ask_gossip": ["🗯", Palette.VIOLET], "invite": ["📅", Palette.ACCENT],
	"help": ["🤝", Palette.GOOD], "joke": ["😄", Palette.WARN], "compliment": ["✨", Palette.GOLD],
	"ask_goal": ["🌟", Palette.GOLD], "ask_about": ["💬", Palette.ACCENT], "friendly": ["🙂", Palette.ACCENT],
}

var npc_id := ""
var _portrait: FX.Portrait
var _name: Label
var _tag_box: HBoxContainer
var _sub: Label
var _bars: Dictionary = {}
var _float_layer: Control
var _cur_speaker: Label
var _cur_text: RichTextLabel
var _history: RichTextLabel
var _opts: GridContainer
var _input: LineEdit
var _typing_tw: Tween
var _opt_ids: Array = []
var _dim: ColorRect


func _ready() -> void:
	var sb := UITheme.panel_box(ArtStyle.sw("black", 0.94), 24, Palette.BORDER_HI, 20)
	sb.shadow_size = 36
	sb.shadow_color = ArtStyle.sw("black", 0.55)
	add_theme_stylebox_override("panel", sb)
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN     # 内容变多时向上长，不会跑出屏幕底部
	offset_bottom = -22
	_fit_width()
	get_viewport().size_changed.connect(_fit_width)
	minimum_size_changed.connect(func(): call_deferred("_fit_height"))
	var root := W.hbox(18)
	add_child(root)
	# ---- 左：人物 ----
	var left := W.vbox(8)
	left.custom_minimum_size = Vector2(196, 0)
	_portrait = FX.Portrait.new({}, 104)
	_portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left.add_child(_portrait)
	_name = UITheme.label("", "HeadLabel", 24)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_name)
	_tag_box = W.hbox(6)
	_tag_box.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(_tag_box)
	_sub = UITheme.label("", "DimLabel")
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_sub)
	var bars := W.vbox(5)
	for k in [["affinity", "好感", Palette.LOVE], ["trust", "信任", Palette.ACCENT], ["familiarity", "熟悉", Palette.GOLD], ["romance", "爱慕", Palette.LOVE.lightened(0.2)]]:
		var b := W.need_bar(k[1], 0, k[2])
		_bars[k[0]] = b
		bars.add_child(b)
	left.add_child(bars)
	# v12：心结 + 心意条
	_quest_box = W.vbox(3)
	_quest_title = UITheme.label("", "TitleLabel", 13, Palette.LOVE)
	_quest_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quest_box.add_child(_quest_title)
	_quest_hint = UITheme.label("", "DimLabel", 11)
	_quest_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quest_box.add_child(_quest_hint)
	_quest_bar = FX.SmoothBar.new(0.0, Palette.LOVE, 10.0)
	_quest_bar.custom_minimum_size = Vector2(0, 12)
	_quest_box.add_child(_quest_bar)
	_combo_lbl = UITheme.label("", "NumLabel", 14, Palette.GOLD)
	_combo_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quest_box.add_child(_combo_lbl)
	_quest_box.visible = false
	left.add_child(_quest_box)
	root.add_child(left)
	var vs := VSeparator.new()
	root.add_child(vs)
	# ---- 右：对话 ----
	var right := W.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size = Vector2(0, 330)
	var top := W.hbox(8)
	top.add_child(UITheme.label("对话", "CapsLabel"))
	top.add_child(W.button("💬 深聊", _open_deep, "TabButton", "和大模型长聊"))   # v82：深聊入口
	top.add_child(W.spacer())
	top.add_child(W.button("✕  结束", _close, "TabButton", "Esc"))
	right.add_child(top)
	# 对话区（固定高度、可滚动）：上面是历史记录，最下面是当前这句台词
	var conv := W.vbox(8)
	_history = W.rich("", true, 13)
	_history.visible = false
	conv.add_child(_history)
	var line_card := W.hero_card(14, Palette.ACCENT_2)
	var lv := W.vbox(4)
	_cur_speaker = UITheme.label("", "TitleLabel", 14, Palette.GOLD)
	lv.add_child(_cur_speaker)
	_cur_text = W.rich("", true, 17)
	_cur_text.custom_minimum_size = Vector2(0, 26)
	_cur_text.add_theme_constant_override("line_separation", 5)
	lv.add_child(_cur_text)
	line_card.add_child(lv)
	conv.add_child(line_card)
	_conv_scroll = W.scroll(conv)
	_conv_scroll.custom_minimum_size = Vector2(0, 150)
	_conv_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_conv_scroll)
	# 选项（两列，文字过长省略，固定高度可滚动）
	_opts = GridContainer.new()
	_opts.columns = 2
	_opts.add_theme_constant_override("h_separation", 8)
	_opts.add_theme_constant_override("v_separation", 6)
	_opts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var osc := W.scroll(_opts)
	osc.custom_minimum_size = Vector2(0, 92)
	osc.size_flags_vertical = Control.SIZE_SHRINK_END
	right.add_child(osc)
	var h := W.hbox(8)
	_input = LineEdit.new()
	_input.placeholder_text = "直接打字说点什么……（回车发送）"
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.max_length = 200
	_input.text_submitted.connect(func(_t): _send_text())
	h.add_child(_input)
	h.add_child(W.button("发送", _send_text, "AccentButton"))
	right.add_child(h)
	root.add_child(right)
	# 飘字层
	_float_layer = Control.new()
	_float_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_float_layer)
	visible = false
	State.server_msg.connect(_on_server)


var _conv_scroll: ScrollContainer
# v12：心结 / 心意条 / 默契连击
var _quest_box: VBoxContainer
var _quest_title: Label
var _quest_hint: Label
var _quest_bar: Control
var _combo_lbl: Label
var _pitch := 1.0


func _load_quest() -> void:
	_quest_box.visible = false
	_combo_lbl.text = ""
	_pitch = 1.0
	TownClient.request("get_view", {"system": "words", "name": "quest", "args": {"npc": npc_id}}, func(m):
		var d = m.get("data")
		var q = d.get("quest") if d is Dictionary else null
		if q is Dictionary and not bool(q.get("solved", false)):
			_quest_title.text = "💭 心结：%s" % str(q.get("title", ""))
			_quest_hint.text = str(q.get("hint", ""))
			_quest_bar.set_value(float(q.get("progress", 0)))
			_quest_box.visible = true)


func _on_words(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"words_moved":
			if str(m.get("npc", "")) != npc_id:
				return
			_quest_box.visible = true
			_quest_bar.set_value(float(m.get("progress", 0)))
			var combo := int(m.get("combo", 0))
			_float("💗 +%d" % int(m.get("gain", 0)), Palette.LOVE, 1.1)
			# 连续打动：音阶越来越高
			_pitch = minf(2.0, _pitch * 1.12) if combo > 1 else 1.0
			Juice.play("coin", _pitch)
			FX.flash(_portrait, Color(1.4, 1.1, 1.25))
			if combo > 1:
				_combo_lbl.text = "默契 ×%d" % combo
				_combo_lbl.pivot_offset = _combo_lbl.size / 2
				_combo_lbl.scale = Vector2.ONE * 1.6
				create_tween().tween_property(_combo_lbl, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		"words_solved":
			if str(m.get("npc", "")) != npc_id:
				return
			_quest_bar.set_value(100.0)
			_quest_title.text = "✨ 心结解开：%s" % str(m.get("title", ""))
			_float("✨ 心结解开", Palette.GOLD, 1.8)
			Juice.play("achievement")
			Juice.hit_stop(0.1)
			Juice.shake(0.08, 0.35)
		"words_favor":
			if str(m.get("npc", "")) != npc_id:
				return
			if bool(m.get("accept", false)):
				_float("🤝 答应了", Palette.GOOD, 1.3)
				Juice.play("success")
			else:
				_float("🙅 婉拒", Palette.TEXT_MUTED, 1.0)
		"words_result":
			if str(m.get("npc", "")) != npc_id:
				return
			for n in m.get("notes", []):
				_note(str(n), Palette.GOLD)


## 宽度随窗口自适应（最宽 1080，两侧各留 24 像素）
func _fit_width() -> void:
	var vw := get_viewport_rect().size.x
	var half := minf(540.0, vw / 2.0 - 24.0)
	offset_left = -half
	offset_right = half
	_fit_height()


## 1.2 修复：高度不再写死 360。左栏（头像 / 好感 / 心结说明）完整显示后比 360 高，面板从屏幕底部溢出，
## 输入框和「发送」被切掉（界面巡检：ui_dialogue 出屏）。按内容最小高度往上长，最多占屏幕 70%。
func _fit_height() -> void:
	var need := maxf(360.0, get_combined_minimum_size().y)
	need = minf(need, get_viewport_rect().size.y * 0.7)
	offset_top = offset_bottom - need


func _scroll_bottom() -> void:
	await get_tree().process_frame
	if _conv_scroll:
		_conv_scroll.scroll_vertical = int(_conv_scroll.get_v_scroll_bar().max_value)


# ------------------------------------------------------------ 大模型流式（v4） ----
var _llm := false
var _stream_sid := ""
var _closing := false
var _think_tw: Tween


func _npc_node() -> Node3D:
	for n in get_tree().get_nodes_in_group("characters"):
		if str(n.get("id")) == npc_id:
			return n
	return null


func _thinking() -> void:
	# v12：NPC 做"思考"动作，等待不再是干等
	var n := _npc_node()
	if n and n.has_method("set_local_anim"):
		n.set_meta("pre_think", str(n.get("_anim")))
		n.set_local_anim("think")
	_cur_speaker.text = State.agent_name(npc_id)
	_cur_text.visible_ratio = 1.0
	_cur_text.text = "[color=#8fa3b8]思考中 …[/color]"
	if _think_tw and _think_tw.is_valid():
		_think_tw.kill()
	_think_tw = create_tween().set_loops()
	_think_tw.tween_property(_cur_text, "modulate:a", 0.45, 0.5)
	_think_tw.tween_property(_cur_text, "modulate:a", 1.0, 0.5)


func _stop_thinking() -> void:
	if _think_tw and _think_tw.is_valid():
		_think_tw.kill()
	_cur_text.modulate.a = 1.0
	var n := _npc_node()
	if n and n.has_meta("pre_think"):
		n.set_local_anim("talk")
		n.remove_meta("pre_think")


func _on_server(m: Dictionary) -> void:
	if not visible:
		return
	if str(m.get("type", "")).begins_with("words_"):
		_on_words(m)
		return
	match str(m.get("type", "")):
		"talk_stream":
			if str(m.get("channel", "talk")) != "talk" or str(m.get("speaker", "")) != npc_id:
				return
			_stop_thinking()
			var txt := str(m.get("text", ""))
			if typing_tw_active():
				_typing_tw.kill()
			_cur_speaker.text = str(m.get("name", ""))
			_cur_text.visible_ratio = 1.0
			_cur_text.text = W.esc(txt) + ("" if m.get("done", false) else " [color=#7fe0ec]▍[/color]")
			_scroll_bottom()
			if m.get("done", false):
				_push_history(str(m.get("name", "")), txt, false)
				_opts.modulate.a = 1.0
				_input.editable = true
				if _closing:
					get_tree().create_timer(1.6).timeout.connect(_hide)
		"talk_result":
			var npc: Dictionary = m.get("npc", {})
			if str(npc.get("id", "")) != npc_id:
				return
			_render_head(npc, 0.0)
			for n in m.get("notes", []):
				_note(str(n), Palette.GOLD)
				_float(str(n), Palette.GOLD, 0.8)
			if m.get("closing", false):
				_closing = true
				get_tree().create_timer(2.2).timeout.connect(func():
					if visible and _closing:
						_hide())


func typing_tw_active() -> bool:
	return _typing_tw != null and _typing_tw.is_valid() and _typing_tw.is_running()


func open(id: String) -> void:
	TownClient.request("talk_open", {"id": id}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "对方现在不方便")), "error")
			return
		npc_id = id
		_closing = false
		_llm = bool(m.get("llm", false))
		_reset_history()
		visible = true
		FX.slide_in(self, Vector2(0, 40), 0.32)
		_load_quest()
		_render(m)
		if m.has("pending"):
			_thinking())


func _unhandled_key_input(ev: InputEvent) -> void:
	if not visible or not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var k := (ev as InputEventKey).keycode
	if k >= KEY_1 and k <= KEY_9:
		var i := k - KEY_1
		if i < _opt_ids.size():
			_choose(_opt_ids[i][0], _opt_ids[i][1])
			get_viewport().set_input_as_handled()


func _render(m: Dictionary) -> void:
	if m.has("npc"):
		_render_head(m["npc"], float(m.get("delta", 0)))
	if m.has("line") and str(m["line"]) != "":
		_say(State.agent_name(npc_id), str(m["line"]), false)
	if m.get("closing", false):
		_closing = true
	if m.has("info"):
		_note("📌 获得情报：%s" % str(m["info"]), Palette.GOLD)
	for n in m.get("notes", []):
		_note(str(n), Palette.GOLD)
	if m.has("commit"):
		_note("📅 约定已写入日程", Palette.ACCENT)
	if m.has("romance"):
		var r := str(m["romance"])
		var txt: String = {"dating": "💕 你们在一起了！", "married": "💍 你们结婚了！", "rejected": "💔 被婉拒了……", "wait": "⏳ 对方还需要时间"}.get(r, "")
		if txt != "":
			_note(txt, Palette.LOVE)
			_float(txt, Palette.LOVE, 1.4)
	if m.get("closed", false):
		_hide()
		return
	_render_options(m.get("options", []))


func _render_head(npc: Dictionary, delta: float) -> void:
	_portrait.look = npc.get("appearance", {})
	_portrait.badge = Palette.emotion_icon(str(npc.get("emotion", "")))
	var aff := float(npc.get("affinity", 0))
	_portrait.ring = Palette.LOVE if float(npc.get("romance", 0)) > 40 else (Palette.GOOD if aff > 30 else (Palette.BAD if aff < -20 else Palette.ACCENT))
	_portrait.queue_redraw()
	_name.text = str(npc.get("name", ""))
	W.clear(_tag_box)
	var tag := str(npc.get("tag", ""))
	var tc := Palette.LOVE if tag in ["恋人", "配偶"] else (Palette.BAD if tag in ["对头", "前任"] else (Palette.GOOD if tag in ["朋友", "挚友"] else Palette.ACCENT))
	_tag_box.add_child(UITheme.chip(tag, tc))
	_tag_box.add_child(UITheme.chip("%s %s" % [Palette.emotion_icon(str(npc.get("emotion", ""))), npc.get("emotion", "")], Palette.valence_color(0.0)))
	# v9：好感心形 + NPC 此刻的心情来源
	var hearts := int(npc.get("hearts", 0))
	var mood = npc.get("mood")
	var mood_t := ""
	if mood is Dictionary and str(mood.get("level", "")) != "":
		mood_t = "\n%s %s %s" % [str(mood.get("icon", "")), str(mood.get("level", "")), " ".join(mood.get("top", []))]
	_sub.text = "%s · %d 岁\n%s%s%s" % [npc.get("job", ""), int(npc.get("age", 0)), "♥".repeat(hearts), "♡".repeat(10 - hearts), mood_t]
	W.set_need_bar(_bars["affinity"], (aff + 100) / 2.0, Palette.LOVE)
	(_bars["affinity"].get_child(2) as Label).text = "%d" % int(aff)
	W.set_need_bar(_bars["trust"], float(npc.get("trust", 0)), Palette.ACCENT)
	W.set_need_bar(_bars["familiarity"], float(npc.get("familiarity", 0)), Palette.GOLD)
	var rom := float(npc.get("romance", 0))
	_bars["romance"].visible = rom > 5
	W.set_need_bar(_bars["romance"], rom, Palette.LOVE.lightened(0.2))
	if absf(delta) >= 0.5:
		_float(("好感 +%.0f" if delta > 0 else "好感 %.0f") % delta, Palette.GOOD if delta > 0 else Palette.BAD)
		FX.flash(_portrait, Color(1.4, 1.4, 1.4) if delta > 0 else Color(1.4, 0.7, 0.7))


func _render_options(opts: Array) -> void:
	W.clear(_opts)
	_opt_ids.clear()
	var i := 0
	for o in opts:
		var kind := str(o.get("kind", ""))
		var st: Array = KIND_STYLE.get(kind, ["💬", Palette.ACCENT])
		var col: Color = st[1]
		var b := Button.new()
		b.theme_type_variation = "ListButton"
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(120, 38)
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.tooltip_text = str(o["label"])
		var key := str(i + 1) if i < 9 else " "
		b.text = "%s   %s  %s" % [key, st[0], o["label"]]
		b.add_theme_color_override("font_color", col.lightened(0.35))
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		var sb := UITheme.accent_box(Color(col, 0.07), Color(col, 0.8), 12, 12, 9)
		var sbh := UITheme.accent_box(Color(col, 0.16), col.lightened(0.2), 12, 12, 9)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sbh)
		b.add_theme_stylebox_override("pressed", sbh)
		b.pressed.connect(_choose.bind(str(o["id"]), str(o["label"])))
		_opts.add_child(b)
		_opt_ids.append([str(o["id"]), str(o["label"])])
		i += 1
	FX.stagger(_opts.get_children(), 0.03, Vector2(0, 8))


## 历史记录：NPC 的上一句从台词卡"沉淀"到历史里；玩家的话直接进历史
var _last_npc_line := ""


func _push_history(who: String, text: String, me: bool) -> void:
	if me:
		if _last_npc_line != "":
			_history.append_text(_last_npc_line)
			_last_npc_line = ""
		_history.append_text("[right][color=#7fe0ec][b]%s[/b][/color]  %s[/right]\n" % [W.esc(who), W.esc(text)])
	else:
		if _last_npc_line != "":
			_history.append_text(_last_npc_line)
		_last_npc_line = "[color=#ffd18a][b]%s[/b][/color]  %s\n" % [W.esc(who), W.esc(text)]
	_history.visible = _history.get_parsed_text().strip_edges() != ""
	_scroll_bottom()


func _say(who: String, text: String, me: bool) -> void:
	_push_history(who, text, me)
	if me:
		return
	_cur_speaker.text = who
	_cur_text.text = W.esc(text)
	_cur_text.visible_ratio = 0.0
	if _typing_tw and _typing_tw.is_valid():
		_typing_tw.kill()
	_typing_tw = create_tween()
	_typing_tw.tween_property(_cur_text, "visible_ratio", 1.0, clampf(text.length() * 0.028, 0.25, 1.6))


func _note(text: String, col: Color) -> void:
	if _last_npc_line != "":
		_history.append_text(_last_npc_line)
		_last_npc_line = ""
	_history.append_text("[center][color=#%s]%s[/color][/center]\n" % [col.to_html(false), W.esc(text)])
	_history.visible = true
	_scroll_bottom()


func _float(text: String, col: Color, scale_: float = 1.0) -> void:
	var l := UITheme.label(text, "HeadLabel", int(22 * scale_), col)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", ArtStyle.sw("black", 0.6))
	l.position = Vector2(170, 36)
	_float_layer.add_child(l)
	var tw := l.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", -10.0, 1.3)
	tw.tween_property(l, "modulate:a", 0.0, 1.3).set_delay(0.5)
	tw.chain().tween_callback(l.queue_free)


func _toggle_history() -> void:
	_history.visible = not _history.visible


func _reset_history() -> void:
	_history.clear()
	_history.visible = false
	_last_npc_line = ""


func _choose(id: String, _label: String) -> void:
	TownClient.request("talk_choose", {"choice": id}, _on_reply)


func _send_text() -> void:
	var t := _input.text.strip_edges()
	if t == "":
		return
	_input.text = ""
	_say(State.agent_name(State.player_id), t, true)
	if _llm:
		_thinking()
	TownClient.request("talk_choose", {"choice": "friendly", "text": t}, _on_reply)
	if not _llm:
		# 未接入大模型：沿用 Mock 自由回复
		TownClient.send_auth("player_say", {"id": npc_id, "text": t, "name": State.agent_name(State.player_id)})


func _on_reply(m: Dictionary) -> void:
	if not m.get("ok", false):
		State.toast.emit(str(m.get("error", "")), "error")
		return
	_llm = bool(m.get("llm", _llm))
	if m.has("pending"):
		# 等待大模型：选项半透明、输入框暂时锁定，防止连续发送
		_opts.modulate.a = 0.45
		_input.editable = false
		_thinking()
	_render(m)


func on_line(ln: Dictionary) -> void:
	if not visible:
		return
	if str(ln.get("speaker")) == State.player_id:
		_say(str(ln.get("name", "")), str(ln.get("text", "")), true)
	elif str(ln.get("conv")) == "player" and str(ln.get("listener")) == "player" and str(ln.get("speaker")) == npc_id:
		_say(str(ln.get("name", "")), str(ln.get("text", "")), false)


func _hide() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func(): visible = false; modulate.a = 1.0)
	# v12：思考动作结束后把 NPC 交还给服务器驱动
	var n := _npc_node()
	if n and "local_control" in n and n.id != State.player_id:
		n.local_control = false
		n.remove_meta("pre_think")
	closed.emit()


func _close() -> void:
	TownClient.request("talk_close", {}, func(_m): pass)
	_hide()


## v82：打开与当前 NPC 的深聊（§7.2 入口①）；v82（C4）改走 DeepChat.open_for 单例入口
func _open_deep() -> void:
	if npc_id == "":
		return
	DeepChat.open_for(get_tree(), npc_id, "")
