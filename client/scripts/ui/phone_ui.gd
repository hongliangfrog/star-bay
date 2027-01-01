extends PanelContainer
## 手机（游戏级）：机身边框 + 刘海 + 状态栏（时间 / 天气 / 电量）+ 桌面应用图标 + 应用页（带返回栏）+ 底部 Home 条。
## 应用：消息、目标、家庭、我、地图、城市。对外接口不变：toggle / _set_tab / unread / 信号 navigate / open_panel。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const DeepChat := preload("res://scripts/ui/deep_chat.gd")   # v82：深聊入口（§7.2）

signal navigate(pos: Vector3)
signal open_panel(name: String)

const APPS := [
	["messages", "消息", "💬", ArtStyle.SW["green"]],
	["paper", "晨报", "📰", ArtStyle.SW["amber"]],        # 1.2：《星湾晨报》（ledger 系统）
	["people", "关系", "👥", ArtStyle.SW["pink"]],        # 1.2：关系卡——TA 记得的事 / 心结 / 约定
	["promises", "约定", "🤝", ArtStyle.SW["green"]],     # 1.2：承诺本
	["quests", "目标", "🎯", ArtStyle.SW["amber"]],
	["family", "家庭", "🏠", ArtStyle.SW["pink"]],
	["me", "我", "👤", ArtStyle.SW["blue"]],
	["map", "地图", "🗺", ArtStyle.SW["water"]],
	["city", "城市", "🏙", ArtStyle.SW["neon_violet"]],
	["adventure", "冒险", "🏃", ArtStyle.SW["orange"]],
]

var tab := "home"
var _tabs: Dictionary = {}      # 兼容旧接口
var _screen: PanelContainer
var _body: VBoxContainer
var _title_bar: HBoxContainer
var _title: Label
var _status_time: Label
var _status_weather: Label
var _unread := 0
var _paper_unread := false
var _invite_unread := false
var _pending_invites: Array = []
var badge: Label
var _chat_to := ""
var _home: Control
var _app_badges: Dictionary = {}
var _page: Control


func _ready() -> void:
	# 机身
	var body := UITheme.panel_box(ArtStyle.sw("black"), 44, ArtStyle.sw("roof_slate", 0.9), 11)
	body.border_width_left = 3
	body.border_width_right = 3
	body.border_width_top = 3
	body.border_width_bottom = 3
	body.shadow_size = 40
	body.shadow_color = ArtStyle.sw("black", 0.6)
	body.shadow_offset = Vector2(-6, 14)
	add_theme_stylebox_override("panel", body)
	anchor_left = 1
	anchor_right = 1
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -410
	offset_right = -34
	offset_top = -370
	offset_bottom = 370
	# 屏幕
	_screen = PanelContainer.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = ArtStyle.sw("deep_navy")
	ssb.set_corner_radius_all(34)
	ssb.corner_detail = 12
	for s in [SIDE_LEFT, SIDE_RIGHT]:
		ssb.set_content_margin(s, 14)
	ssb.set_content_margin(SIDE_TOP, 10)
	ssb.set_content_margin(SIDE_BOTTOM, 10)
	_screen.add_theme_stylebox_override("panel", ssb)
	add_child(_screen)
	var v := W.vbox(8)
	_screen.add_child(v)
	# 状态栏 + 刘海
	var status := W.hbox(6)
	_status_time = UITheme.label("--:--", "", 13)
	_status_time.add_theme_font_override("font", UITheme.font(700))
	status.add_child(_status_time)
	status.add_child(W.spacer())
	var notch := PanelContainer.new()
	notch.add_theme_stylebox_override("panel", UITheme.flat_box(ArtStyle.sw("black"), 12, 40, 6))
	notch.add_child(Control.new())
	status.add_child(notch)
	status.add_child(W.spacer())
	_status_weather = UITheme.label("", "", 12)
	status.add_child(_status_weather)
	status.add_child(UITheme.label("📶 🔋", "", 11))
	v.add_child(status)
	# 应用标题栏
	_title_bar = W.hbox(8)
	_title_bar.add_child(W.button("‹", _go_home, "IconButton", "返回桌面"))
	_title = UITheme.label("", "HeadLabel", 20)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_bar.add_child(_title)
	_title_bar.add_child(W.button("✕", hide, "IconButton", "收起手机（P）"))
	v.add_child(_title_bar)
	# 内容
	_page = Control.new()
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_page)
	_home = _build_home()
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_child(_home)
	_body = W.vbox(10)
	var sc := W.scroll(_body)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sc.name = "AppScroll"
	_page.add_child(sc)
	# Home 条
	var hb := W.hbox(0)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	var home_bar := Button.new()
	home_bar.custom_minimum_size = Vector2(120, 8)
	home_bar.focus_mode = Control.FOCUS_NONE
	home_bar.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var hsb := UITheme.flat_box(ArtStyle.sw("white", 0.55), 4, 0, 0)
	home_bar.add_theme_stylebox_override("normal", hsb)
	home_bar.add_theme_stylebox_override("hover", UITheme.flat_box(ArtStyle.sw("white", 0.85), 4, 0, 0))
	home_bar.add_theme_stylebox_override("pressed", hsb)
	home_bar.pressed.connect(_go_home)
	hb.add_child(home_bar)
	v.add_child(hb)
	visible = false
	_show_home()
	State.server_msg.connect(_on_msg)


func _build_home() -> Control:
	var v := W.vbox(18)
	# 大时间
	var clock_box := W.vbox(0)
	clock_box.alignment = BoxContainer.ALIGNMENT_CENTER
	var big := UITheme.label("--:--", "DisplayLabel", 56)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.name = "BigClock"
	clock_box.add_child(big)
	var date := UITheme.label("", "DimLabel")
	date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	date.name = "BigDate"
	clock_box.add_child(date)
	v.add_child(clock_box)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 18)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for a in APPS:
		# v11：精简手机（features.phone_extra = false 时隐藏非核心 App；主线依赖的 目标 / 城市 保留）
		if not Tuning.feature("phone_extra") and a[0] in ["family"]:
			continue
		if not Tuning.feature("adventure") and a[0] == "adventure":   # 1.2：冒险线停放
			continue
		grid.add_child(_app_icon(a[0], a[1], a[2], a[3]))
	v.add_child(grid)
	v.name = "Home"
	return v


func _app_icon(id: String, name: String, icon: String, col: Color) -> Control:
	var v := W.vbox(6)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var b := Button.new()
	b.custom_minimum_size = Vector2(76, 76)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := UITheme.outline_box(col.darkened(0.15), col.lightened(0.35), 22, 0, 0)
	sb.shadow_color = Color(col, 0.35)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", UITheme.outline_box(col, Color.WHITE, 22, 0, 0))
	b.add_theme_stylebox_override("pressed", UITheme.outline_box(col.darkened(0.3), col, 22, 0, 0))
	b.text = icon
	b.add_theme_font_size_override("font_size", 34)
	b.pressed.connect(_set_tab.bind(id))
	FX.hover_scale(b, 1.07)
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(76, 76)
	wrap.add_child(b)
	var badge_ := PanelContainer.new()
	badge_.add_theme_stylebox_override("panel", UITheme.flat_box(Palette.BAD, 10, 6, 0))
	var bl := UITheme.label("", "", 11, Color.WHITE)
	bl.add_theme_font_override("font", UITheme.font(700))
	badge_.add_child(bl)
	badge_.position = Vector2(58, -6)
	badge_.visible = false
	badge_.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(badge_)
	_app_badges[id] = [badge_, bl]
	v.add_child(wrap)
	var l := UITheme.label(name, "", 12, Palette.TEXT_DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	return v


func _process(_d: float) -> void:
	if not visible or not State.ready_world:
		return
	var m := int(fmod(State.game_t, 1440.0))
	var s := "%02d:%02d" % [m / 60, m % 60]
	_status_time.text = s
	_status_weather.text = "%s %d°" % [Palette.WEATHER_ICON.get(str(State.weather.get("kind", "sunny")), ""), int(float(State.weather.get("temp", 18)))]
	if _home.visible:
		(_home.find_child("BigClock", true, false) as Label).text = s
		(_home.find_child("BigDate", true, false) as Label).text = str(State.time.get("date", ""))


func toggle() -> void:
	if visible:
		_hide_anim()
		return
	visible = true
	FX.slide_in(self, Vector2(40, 30), 0.3)
	if tab == "home":
		_show_home()
	else:
		_set_tab(tab)
	if tab == "messages":
		_unread = 0
		TownClient.send({"type": "read_messages"})
	_update_badges()


func _hide_anim() -> void:
	var tw := create_tween().set_parallel(true)
	var x := offset_left
	tw.tween_property(self, "modulate:a", 0.0, 0.18)
	tw.chain().tween_callback(func(): visible = false; modulate.a = 1.0; offset_left = x)


func _go_home() -> void:
	tab = "home"
	_chat_to = ""
	_show_home()


func _show_home() -> void:
	_home.visible = true
	_page.get_node("AppScroll").visible = false
	_title_bar.visible = false
	if visible:
		FX.stagger(((_home as VBoxContainer).get_child(1) as GridContainer).get_children(), 0.03, Vector2(0, 14))


func _set_tab(t: String) -> void:
	tab = t
	if t == "home":
		_show_home()
		return
	_home.visible = false
	_page.get_node("AppScroll").visible = true
	_title_bar.visible = true
	for a in APPS:
		if a[0] == t:
			_title.text = "%s  %s" % [a[2], a[1]]
	W.clear(_body)
	match t:
		"messages":
			_unread = 0
			_update_badges()
			TownClient.request("get_view", {"system": "player", "name": "phone"}, _render_messages)
		"quests":
			TownClient.request("get_view", {"system": "quest", "name": "quests"}, _render_quests)
		"family":
			TownClient.request("get_view", {"system": "household", "name": "household"}, _render_family)
		"me":
			TownClient.request("get_view", {"system": "player", "name": "player"}, _render_me)
		"map":
			_render_map()
		"city":
			TownClient.request("get_view", {"system": "city_demand", "name": "city"}, _render_city)
		"adventure":
			TownClient.request("get_view", {"system": "adventure", "name": "list"}, _render_adventure)
		"paper":
			_paper_unread = false
			_update_badges()
			TownClient.request("get_view", {"system": "ledger", "name": "paper"}, _render_paper)
		"people":
			TownClient.request("get_view", {"system": "ledger", "name": "people"}, _render_people)
		"promises":
			_invite_unread = false
			_update_badges()
			TownClient.request("get_view", {"system": "invites", "name": "pending"}, func(iv):
				_pending_invites = _data(iv).get("pending", [])
				TownClient.request("get_view", {"system": "words", "name": "promises"}, _render_promises))


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type")) == "invite":            # 1.2 趣味：居民邀约
		var iv: Dictionary = m.get("invite", {})
		_invite_unread = true
		_update_badges()
		State.toast.emit("📨 %s约你：%s（P 手机 → 约定）" % [str(iv.get("name", "")), str(iv.get("what", ""))], "info")
		if visible and tab == "promises":
			_set_tab("promises")
		return
	if str(m.get("type")) == "secret_unlocked":   # 1.2 趣味：关系里程碑
		State.toast.emit("🔓 你和%s成了%s。TA 告诉你：%s" % [str(m.get("name", "")), str(m.get("tier", "")), str(m.get("text", ""))], "ok")
		return
	if str(m.get("type")) == "morning_paper":     # 1.2：每天一份晨报
		if not m.get("update", false):
			_paper_unread = true
			_update_badges()
			State.toast.emit("📰 今天的《星湾晨报》送到了（P 打开手机 → 晨报）", "info")
		if visible and tab == "paper":
			_set_tab("paper")
		return
	if str(m.get("type")) == "phone_message":
		if not visible or tab != "messages":
			_unread += 1
			_update_badges()
		elif tab == "messages":
			_set_tab("messages")


func _update_badges() -> void:
	var ib: Array = _app_badges.get("promises", [])
	if not ib.is_empty():
		(ib[0] as Control).visible = _invite_unread
		(ib[1] as Label).text = "约"
	var pb: Array = _app_badges.get("paper", [])
	if not pb.is_empty():
		(pb[0] as Control).visible = _paper_unread
		(pb[1] as Label).text = "新"
	var b: Array = _app_badges.get("messages", [])
	if b.is_empty():
		return
	(b[0] as Control).visible = _unread > 0
	(b[1] as Label).text = str(_unread)


func unread() -> int:
	return _unread


func _data(m: Dictionary) -> Dictionary:
	return m.get("data", {}) if m.get("data") is Dictionary else {}


# ------------------------------------------------------------ 消息 ----
func _render_messages(m: Dictionary) -> void:
	if tab != "messages":
		return
	var d := _data(m)
	W.clear(_body)
	var inbox: Array = d.get("inbox", [])
	if _chat_to != "":
		_render_thread(_chat_to, inbox)
		return
	var threads := {}
	for msg in inbox:
		var other := str(msg.get("to", "")) if msg.get("mine", false) else str(msg.get("from", ""))
		threads[other] = msg
	if threads.is_empty():
		_body.add_child(_empty("还没有消息", "和镇上的人聊聊天，他们会给你发消息。"))
	var keys := threads.keys()
	keys.sort_custom(func(a, b): return float(threads[a]["t"]) > float(threads[b]["t"]))
	for k in keys:
		var last: Dictionary = threads[k]
		var aid := str(k)
		var name := State.agent_name(aid) if State.agents.has(aid) else str(last.get("from_name", "系统"))
		var b := Button.new()
		b.theme_type_variation = "ListButton"
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(0, 62)
		b.pressed.connect(_open_thread.bind(aid))
		var h := W.hbox(10)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 10
		h.offset_right = -10
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var por: Control = W.portrait_for(aid, 42) if State.agents.has(aid) else W.avatar(name, Palette.ACCENT, 42)
		por.mouse_filter = Control.MOUSE_FILTER_IGNORE
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(por)
		var tv := W.vbox(1)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var th := W.hbox(6)
		th.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var nl := UITheme.label(name, "", 14)
		nl.add_theme_font_override("font", UITheme.font(700))
		th.add_child(nl)
		th.add_child(W.spacer())
		var tm := str(last.get("time", ""))
		th.add_child(UITheme.label(tm.substr(maxi(0, tm.length() - 5)), "MutedLabel"))
		tv.add_child(th)
		var pl := UITheme.label(("我：" if last.get("mine", false) else "") + str(last.get("text", "")), "DimLabel")
		pl.clip_text = true
		pl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tv.add_child(pl)
		for c in [nl, pl]:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(tv)
		b.add_child(h)
		_body.add_child(b)
	var contacts: Array = d.get("contacts", [])
	if not contacts.is_empty():
		_body.add_child(W.section("通讯录", Palette.ACCENT, "%d 人" % contacts.size()))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 10)
		flow.add_theme_constant_override("v_separation", 10)
		for c in contacts:
			var cv := W.vbox(3)
			var pb := Button.new()
			pb.flat = true
			pb.focus_mode = Control.FOCUS_NONE
			pb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			pb.custom_minimum_size = Vector2(52, 52)
			pb.pressed.connect(_open_thread.bind(str(c["id"])))
			var por := W.portrait_for(str(c["id"]), 48)
			por.mouse_filter = Control.MOUSE_FILTER_IGNORE
			por.position = Vector2(2, 2)
			pb.add_child(por)
			cv.add_child(pb)
			var nl := UITheme.label(str(c["name"]), "MutedLabel")
			nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cv.add_child(nl)
			flow.add_child(cv)
		_body.add_child(flow)
	FX.stagger(_body.get_children(), 0.025)


func _open_thread(aid: String) -> void:
	_chat_to = aid
	_set_tab("messages")
	_title.text = "💬  " + State.agent_name(aid)


func _render_thread(aid: String, inbox: Array) -> void:
	_title.text = "💬  " + State.agent_name(aid)
	var head := W.hbox(10)
	head.add_child(W.button("‹ 全部消息", _back_to_threads, "TabButton"))
	head.add_child(W.spacer())
	var rel: Dictionary = State.agents.get(aid, {})
	if not rel.is_empty():
		head.add_child(UITheme.label("%s %s" % [Palette.emotion_icon(str(rel.get("emotion", ""))), rel.get("label", "")], "MutedLabel"))
	_body.add_child(head)
	for msg in inbox:
		var mine: bool = msg.get("mine", false)
		if (mine and str(msg.get("to")) != aid) or (not mine and str(msg.get("from")) != aid):
			continue
		var row := W.hbox(8)
		if mine:
			row.add_child(W.spacer())
		var bub := PanelContainer.new()
		var col := Palette.ACCENT if mine else ArtStyle.sw("white", 0.09)
		var sb := UITheme.flat_box(Color(col, 0.9) if mine else col, 16, 12, 8)
		if mine:
			sb.corner_radius_bottom_right = 4
		else:
			sb.corner_radius_bottom_left = 4
		bub.add_theme_stylebox_override("panel", sb)
		var l := UITheme.label(str(msg.get("text", "")), "", 14, Palette.TEXT_DARK if mine else Palette.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(min(230, 14 * str(msg.get("text", "")).length() + 10), 0)
		bub.add_child(l)
		bub.size_flags_horizontal = Control.SIZE_SHRINK_END if mine else Control.SIZE_SHRINK_BEGIN
		row.add_child(bub)
		if not mine:
			row.add_child(W.spacer())
		_body.add_child(row)
	var h := W.hbox(6)
	var input := LineEdit.new()
	input.placeholder_text = "发消息……"
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.text_submitted.connect(func(t): _send_msg(aid, t, input))
	h.add_child(input)
	h.add_child(W.button("➤", func(): _send_msg(aid, input.text, input), "AccentButton"))
	_body.add_child(h)
	await get_tree().process_frame
	var sc: ScrollContainer = _page.get_node("AppScroll")
	sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value)


func _send_msg(aid: String, text: String, input: LineEdit) -> void:
	if text.strip_edges() == "":
		return
	input.text = ""
	TownClient.request("phone_send", {"to": aid, "text": text}, func(_m): _set_tab("messages"))


func _empty(title: String, sub: String) -> Control:
	var v := W.vbox(4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.custom_minimum_size = Vector2(0, 160)
	var t := UITheme.label(title, "TitleLabel", 15, Palette.TEXT_DIM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := UITheme.label(sub, "MutedLabel")
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(s)
	return v


# ------------------------------------------------------------ 目标 ----
func _render_quests(m: Dictionary) -> void:
	if tab != "quests":
		return
	var d := _data(m)
	W.clear(_body)
	var gi = d.get("goal_info")
	_body.add_child(W.section("人生目标", Palette.GOLD))
	if gi is Dictionary:
		var hc := W.hero_card(16, Palette.GOLD)
		var hv := W.vbox(8)
		hv.add_child(UITheme.label("🎯  " + str(gi.get("name", "")), "HeadLabel", 19, Palette.GOLD))
		hv.add_child(UITheme.label(str(gi.get("desc", "")), "DimLabel"))
		var prog: Array = d.get("progress", [])
		var steps: Array = gi.get("steps", [])
		var n := 0
		for i in steps.size():
			var done: bool = i < prog.size() and prog[i]
			n += 1 if done else 0
			var r := W.hbox(8)
			r.add_child(UITheme.label("●" if done else "○", "", 13, Palette.GOOD if done else Palette.TEXT_MUTED))
			r.add_child(UITheme.label(str(steps[i]), "", 13, Palette.TEXT if not done else Palette.TEXT_DIM))
			hv.add_child(r)
		var bar := FX.SmoothBar.new(0, Palette.GOLD, 6.0)
		bar.custom_minimum_size = Vector2(0, 8)
		hv.add_child(bar)
		bar.set_value(100.0 * n / maxf(1, steps.size()))
		hc.add_child(hv)
		_body.add_child(hc)
	else:
		_body.add_child(UITheme.label("选一个人生目标，它会指引你在星湾的生活：", "DimLabel"))
		var lg: Dictionary = d.get("life_goals", {})
		var icons := {"mayor": "🎖", "owner": "🏪", "family": "👨‍👩‍👧", "influencer": "📣", "rich": "💎"}
		for k in lg:
			var b := Button.new()
			b.theme_type_variation = "ListButton"
			b.focus_mode = Control.FOCUS_NONE
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.custom_minimum_size = Vector2(0, 56)
			b.text = "%s   %s\n       %s" % [icons.get(k, "🎯"), lg[k]["name"], lg[k]["desc"]]
			b.pressed.connect(func(): TownClient.request("set_life_goal", {"goal": k}, func(_r): _set_tab("quests")))
			_body.add_child(b)
	_body.add_child(W.section("今日日常", Palette.ACCENT))
	for q in d.get("daily", []):
		var c := W.card(10, Palette.GOOD if q.get("done") else Palette.ACCENT)
		var h := W.hbox(8)
		h.add_child(UITheme.label("✔" if q.get("done") else "◇", "", 14, Palette.GOOD if q.get("done") else Palette.ACCENT))
		var l := UITheme.label(str(q.get("text", "")), "", 13, Palette.TEXT_DIM if q.get("done") else Palette.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(UITheme.chip("+%d" % int(q.get("reward", 0)), Palette.GOLD))
		c.add_child(h)
		_body.add_child(c)
	_body.add_child(W.section("委托", Palette.ACCENT_2))
	var any := false
	for f in d.get("favors", []):
		if f.get("done") and not f.get("expired"):
			continue
		any = true
		var c := W.card(12, Palette.BAD if f.get("expired") else (Palette.ACCENT_2 if f.get("accepted") else Palette.ACCENT))
		var v := W.vbox(6)
		var h := W.hbox(10)
		var por := W.portrait_for(str(f.get("from", "")), 36)
		h.add_child(por)
		var tv := W.vbox(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tl := UITheme.label(str(f.get("title", "")), "", 14)
		tl.add_theme_font_override("font", UITheme.font(700))
		tv.add_child(tl)
		tv.add_child(UITheme.label("来自 %s" % f.get("from_name", ""), "MutedLabel"))
		h.add_child(tv)
		var st := "已过期" if f.get("expired") else ("进行中" if f.get("accepted") else "待接受")
		h.add_child(UITheme.chip(st, Palette.BAD if f.get("expired") else (Palette.ACCENT_2 if f.get("accepted") else Palette.ACCENT)))
		v.add_child(h)
		var dl := UITheme.label(str(f.get("text", "")), "", 13, Palette.TEXT_DIM)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(dl)
		if not f.get("accepted") and not f.get("done"):
			v.add_child(W.button("接受委托", func(): TownClient.request("quest_accept", {"id": f["id"]}, func(_r): _set_tab("quests")), "AccentButton"))
		c.add_child(v)
		_body.add_child(c)
	if not any:
		_body.add_child(_empty("暂时没有委托", "多和镇上的人聊聊吧，他们会找你帮忙。"))
	FX.stagger(_body.get_children(), 0.025)


# ------------------------------------------------------------ 家庭 ----
func _render_family(m: Dictionary) -> void:
	if tab != "family":
		return
	var d := _data(m)
	W.clear(_body)
	var h = d.get("household")
	if not (h is Dictionary):
		_body.add_child(_empty("还没有家庭信息", ""))
		return
	var hc := W.hero_card(16, Palette.LOVE)
	var hv := W.vbox(8)
	hv.add_child(UITheme.label("🏠  " + str(h.get("home_name", "")), "HeadLabel", 18))
	var kh := W.hbox(12)
	var t1 := W.vbox(0)
	t1.add_child(UITheme.label("家庭资产", "CapsLabel"))
	t1.add_child(UITheme.label(W.fmt_money(float(h.get("total", 0))), "MoneyLabel", 18))
	kh.add_child(t1)
	kh.add_child(W.spacer())
	var t2 := W.vbox(0)
	t2.add_child(UITheme.label("家庭氛围", "CapsLabel"))
	var mood := float(h.get("mood", 70))
	t2.add_child(UITheme.label("%d" % int(mood), "HeadLabel", 18, Palette.level_color(mood)))
	kh.add_child(t2)
	hv.add_child(kh)
	var mb := FX.SmoothBar.new(0, Palette.LOVE, 6.0)
	mb.custom_minimum_size = Vector2(0, 8)
	hv.add_child(mb)
	mb.set_value(mood)
	hc.add_child(hv)
	_body.add_child(hc)
	_body.add_child(W.section("家庭成员", Palette.LOVE))
	for mem in h.get("members", []):
		var c := W.card(10)
		var row := W.hbox(10)
		var por := W.portrait_for(str(mem.get("id", "")), 44)
		row.add_child(por)
		var tv := W.vbox(1)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nh := W.hbox(6)
		var nl := UITheme.label(str(mem["name"]), "", 14)
		nl.add_theme_font_override("font", UITheme.font(700))
		nh.add_child(nl)
		if str(mem.get("role", "")) != "":
			nh.add_child(UITheme.chip(str(mem.get("role", "")), Palette.LOVE))
		tv.add_child(nh)
		tv.add_child(UITheme.label("%d 岁 · %s" % [int(mem.get("age", 0)), mem.get("job", "")], "MutedLabel"))
		var act := str(mem.get("action", ""))
		if act != "":
			tv.add_child(UITheme.label("正在：" + act, "DimLabel"))
		row.add_child(tv)
		if mem.get("affinity") != null:
			var av := W.vbox(0)
			av.add_child(UITheme.label("♥", "", 14, Palette.LOVE))
			av.add_child(UITheme.label("%d" % int(mem["affinity"]), "NumLabel", 13, Palette.LOVE))
			row.add_child(av)
		c.add_child(row)
		_body.add_child(c)
	_body.add_child(W.section("家庭规则", Palette.ACCENT))
	var cat: Dictionary = d.get("rules_catalog", {})
	var rules: Array = h.get("rules", [])
	var rc := W.card(8)
	var rv := W.vbox(2)
	for k in cat:
		var cb := CheckButton.new()
		cb.text = str(cat[k]["name"])
		cb.tooltip_text = str(cat[k]["desc"])
		cb.button_pressed = k in rules
		cb.focus_mode = Control.FOCUS_NONE
		cb.toggled.connect(func(on): TownClient.request("household_rule", {"rule": k, "on": on}, func(_r): pass))
		rv.add_child(cb)
	rc.add_child(rv)
	_body.add_child(rc)
	var goals: Array = h.get("goals", [])
	if not goals.is_empty():
		_body.add_child(W.section("家庭目标", Palette.GOLD))
		for g in goals:
			var gr := W.hbox(8)
			gr.add_child(UITheme.label("✔" if g.get("done") else "◇", "", 13, Palette.GOOD if g.get("done") else Palette.GOLD))
			gr.add_child(UITheme.label(str(g.get("text", "")), "", 13))
			_body.add_child(gr)
	var album: Array = h.get("album", [])
	if not album.is_empty():
		_body.add_child(W.section("家庭纪念册", Palette.VIOLET))
		for i in range(album.size() - 1, maxi(-1, album.size() - 10), -1):
			var ar := W.hbox(10)
			ar.add_child(UITheme.label("第%d天" % int(album[i]["day"]), "NumLabel", 11, Palette.VIOLET))
			var al := UITheme.label(str(album[i]["text"]), "", 12, Palette.TEXT_DIM)
			al.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			al.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ar.add_child(al)
			_body.add_child(ar)
	var led: Array = h.get("ledger", [])
	if not led.is_empty():
		_body.add_child(W.section("家庭账本", Palette.GOLD))
		for i in range(led.size() - 1, maxi(-1, led.size() - 8), -1):
			var amt := float(led[i].get("amount", 0))
			_body.add_child(W.stat_row("第%d天 %s" % [int(led[i]["day"]), led[i]["text"]], ("+" if amt >= 0 else "") + W.fmt_money(amt), Palette.GOOD if amt >= 0 else Palette.BAD))
	FX.stagger(_body.get_children(), 0.02)


# ------------------------------------------------------------ 我 ----
func _render_me(m: Dictionary) -> void:
	if tab != "me":
		return
	var d := _data(m)
	W.clear(_body)
	var p = d.get("player")
	if not (p is Dictionary):
		return
	var hc := W.hero_card(16, Palette.ACCENT)
	var hh := W.hbox(14)
	var por := W.portrait_for(State.player_id, 72)
	hh.add_child(por)
	var hv := W.vbox(2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UITheme.label(str(p.get("name", "")), "HeadLabel", 22))
	hv.add_child(UITheme.label("%s · %d 岁" % [p.get("occupation", ""), int(p.get("age", 0))], "DimLabel"))
	var career: Dictionary = p.get("career", {})
	var ch := W.hbox(6)
	ch.add_child(UITheme.chip("Lv.%d" % int(career.get("level", 1)), Palette.GOLD, true))
	ch.add_child(UITheme.chip("声望 %d" % int(p.get("reputation", 0)), Palette.ACCENT))
	hv.add_child(ch)
	var xp := FX.SmoothBar.new(0, Palette.GOLD, 5.0)
	xp.custom_minimum_size = Vector2(0, 6)
	hv.add_child(xp)
	xp.set_value(clampf(float(career.get("xp", 0)) / (30.0 * int(career.get("level", 1))) * 100.0, 0, 100))
	hh.add_child(hv)
	hc.add_child(hh)
	_body.add_child(hc)
	var kp := W.hbox(8)
	kp.add_child(W.kpi("现金", W.fmt_money(float(p.get("money", 0))), Palette.GOLD))
	kp.add_child(W.kpi("存款", W.fmt_money(float(p.get("deposit", 0))), Palette.TEXT))
	_body.add_child(kp)
	if float(p.get("loan", 0)) > 0:
		_body.add_child(W.stat_row("贷款", W.fmt_money(float(p.get("loan", 0))), Palette.BAD))
	var car = p.get("car")
	if car is Dictionary:
		var cc := W.card(10)
		var cv := W.vbox(4)
		cv.add_child(W.stat_row("🚗  " + str(State.vehicle_models.get(str(car.get("model")), {}).get("name", "座驾")), "油量 %d%%" % int(float(car.get("fuel", 0))), Palette.level_color(float(car.get("fuel", 0)))))
		cc.add_child(cv)
		_body.add_child(cc)
	_body.add_child(W.section("状态", Palette.ACCENT))
	var needs: Dictionary = p.get("needs", {})
	var nc := W.card(12)
	var nv := W.vbox(6)
	for k in ["hunger", "energy", "social", "fun", "hygiene", "safety"]:
		nv.add_child(W.need_bar("%s %s" % [Palette.NEED_ICONS[k], Palette.NEED_NAMES[k]], float(needs.get(k, 0)), Palette.NEED_COLORS[k]))
	nc.add_child(nv)
	_body.add_child(nc)
	_body.add_child(W.section("背包", Palette.GOLD))
	var inv: Dictionary = p.get("inventory", {})
	var goods: Dictionary = d.get("goods", {})
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var any := false
	for k in inv:
		if int(inv[k]) <= 0:
			continue
		any = true
		var g: Dictionary = goods.get(k, {})
		var slot := Button.new()
		slot.theme_type_variation = "ListButton"
		slot.custom_minimum_size = Vector2(96, 86)
		slot.focus_mode = Control.FOCUS_NONE
		slot.tooltip_text = str(g.get("name", k)) + ("（点击使用）" if g.has("use") else "（可送礼）")
		if g.has("use"):
			slot.pressed.connect(_use_item.bind(str(k)))
		var sv := W.vbox(0)
		sv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		sv.alignment = BoxContainer.ALIGNMENT_CENTER
		sv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var il := UITheme.label(str(g.get("icon", "📦")), "", 28)
		il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		il.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sv.add_child(il)
		var nl := UITheme.label("%s ×%d" % [g.get("name", k), int(inv[k])], "MutedLabel")
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sv.add_child(nl)
		slot.add_child(sv)
		grid.add_child(slot)
	if any:
		_body.add_child(grid)
	else:
		_body.add_child(_empty("背包空空如也", "去商店买点东西吧，礼物可以送给别人。"))
	var rels: Array = p.get("relationships", [])
	if not rels.is_empty():
		_body.add_child(W.section("人际关系", Palette.LOVE))
		for r in rels.slice(0, 8):
			var rr := W.hbox(10)
			rr.add_child(W.portrait_for(str(r["id"]), 32))
			var rl := UITheme.label("%s" % r["name"], "", 13)
			rl.custom_minimum_size = Vector2(60, 0)
			rr.add_child(rl)
			rr.add_child(UITheme.chip(str(r["tag"]), Palette.ACCENT))
			var bar := FX.SmoothBar.new(0, Palette.LOVE, 5.0)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.custom_minimum_size = Vector2(40, 8)
			rr.add_child(bar)
			bar.set_value((float(r["affinity"]) + 100) / 2.0)
			var db := W.button("💬 深聊", _open_deep.bind(str(r["id"])), "TabButton", "通过电话和 TA 长聊")   # v82：手机联系人深聊
			db.size_flags_horizontal = Control.SIZE_SHRINK_END
			rr.add_child(db)
			_body.add_child(rr)
	FX.stagger(_body.get_children(), 0.02)


# ------------------------------------------------------------ v82：手机联系人深聊 ----
## 入口②：从通讯录某个联系人开深聊（§7.2），via="phone”→服务器豁免距离限制。v82（C4）改走 open_for 单例
func _open_deep(id: String) -> void:
	if id == "":
		return
	DeepChat.open_for(get_tree(), id, "phone")


# ------------------------------------------------------------ 地图 ----
func _render_map() -> void:
	_body.add_child(UITheme.label("选择目的地，天空中会出现导航光柱。", "DimLabel"))
	var cats := {}
	for b in State.buildings.values():
		if str(b.get("status", "open")) != "open":
			continue
		var ft: Dictionary = State.ftype(str(b.get("kind", "")))
		var cat := str(ft.get("category", "service"))
		if not cats.has(cat):
			cats[cat] = []
		cats[cat].append(b)
	var names := {"housing": "居住", "retail": "购物", "food": "餐饮", "service": "生活服务", "office": "办公", "finance": "金融",
		"public": "公共", "safety": "安全", "health": "医疗", "education": "教育", "culture": "文体", "green": "公园",
		"transport": "交通", "media": "媒体"}
	var me: Dictionary = State.agents.get(State.player_id, {})
	var mp: Array = me.get("pos", [0, 0])
	for cat in cats:
		_body.add_child(W.section(names.get(cat, cat), Palette.ACCENT, "%d 处" % cats[cat].size()))
		var list: Array = cats[cat]
		list.sort_custom(func(a, b): return Vector2(float(a["x"]), float(a["z"])).distance_to(Vector2(float(mp[0]), float(mp[1]))) < Vector2(float(b["x"]), float(b["z"])).distance_to(Vector2(float(mp[0]), float(mp[1]))))
		for b in list:
			var icon := str((State.ftype(str(b.get("kind", ""))).get("appearance", {}) as Dictionary).get("icon", "📍"))
			var dist := Vector2(float(b["x"]), float(b["z"])).distance_to(Vector2(float(mp[0]), float(mp[1])))
			var btn := Button.new()
			btn.theme_type_variation = "ListButton"
			btn.focus_mode = Control.FOCUS_NONE
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.text = "%s   %s" % [icon, b.get("name", "")]
			btn.pressed.connect(_nav_to.bind(Vector3(float(b["x"]), 0, float(b["z"]))))
			var dl := UITheme.label("%d m" % int(dist), "MutedLabel")
			dl.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
			dl.offset_left = -64
			dl.offset_right = -12
			dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			btn.add_child(dl)
			_body.add_child(btn)
	# v29.1：城市地标 / 海滨（客户端兴趣点，不在服务器建筑列表里）
	var Pois = load("res://scripts/world/map_pois.gd")
	var groups := {}
	for dst in Pois.destinations():
		var g := str(dst["cat"])
		if not groups.has(g):
			groups[g] = []
		groups[g].append(dst)
	for g in groups:
		_body.add_child(W.section(g, Palette.GOLD, "%d 处" % groups[g].size()))
		for dst in groups[g]:
			var pos: Vector3 = dst["pos"]
			var dist2 := Vector2(pos.x, pos.z).distance_to(Vector2(float(mp[0]), float(mp[1])))
			var b2 := Button.new()
			b2.theme_type_variation = "ListButton"
			b2.focus_mode = Control.FOCUS_NONE
			b2.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b2.text = "%s   %s" % [str(dst["icon"]), str(dst["name"])]
			b2.pressed.connect(_nav_to.bind(pos))
			var dl2 := UITheme.label("%d m" % int(dist2), "MutedLabel")
			dl2.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
			dl2.offset_left = -64
			dl2.offset_right = -12
			dl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			dl2.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b2.add_child(dl2)
			_body.add_child(b2)


# ------------------------------------------------------------ 城市 ----
func _render_city(m: Dictionary) -> void:
	if tab != "city":
		return
	var d := _data(m)
	W.clear(_body)
	var hc := W.hero_card(16, Palette.VIOLET)
	var hv := W.vbox(6)
	hv.add_child(UITheme.label("LEVEL %d" % int(d.get("level", 1)), "CapsLabel", 11, Palette.VIOLET))
	hv.add_child(UITheme.label("🏙  " + str(d.get("level_name", "")), "HeadLabel", 22))
	if d.get("next"):
		hv.add_child(UITheme.label("下一级：%s" % d.get("next"), "DimLabel"))
	hv.add_child(W.button("打开城市面板", _open_city, "AccentButton"))
	hc.add_child(hv)
	_body.add_child(hc)
	_body.add_child(W.section("城市最缺", Palette.WARN))
	var dem: Dictionary = d.get("demand", {})
	var n := 0
	for k in dem:
		if float(dem[k]) <= 0.2 or n >= 5:
			continue
		n += 1
		_body.add_child(W.need_bar(_dname(str(k)), clampf(float(dem[k]) * 60, 0, 100), Palette.WARN))
	if n == 0:
		_body.add_child(UITheme.label("供需平衡，一切安好。", "DimLabel"))
	_body.add_child(W.section("最近变化", Palette.ACCENT))
	for e in (d.get("timeline", []) as Array).slice(0, 8):
		var r := W.hbox(10)
		r.add_child(UITheme.label("第%d天" % int(e.get("day", 0)), "NumLabel", 11, Palette.ACCENT))
		var l := UITheme.label(str(e.get("text", "")), "", 12, Palette.TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		_body.add_child(r)


static func _dname(k: String) -> String:
	return {"grocery": "买菜购物", "food": "餐饮", "housing": "住房", "jobs": "工作机会", "childcare": "托育", "health": "医疗",
		"green": "绿地", "parking": "停车位", "fuel": "加油充电", "leisure": "休闲娱乐", "nightlife": "夜生活", "shopping": "逛街",
		"service": "生活服务", "education": "教育", "transit": "公交"}.get(k, k)


func _back_to_threads() -> void:
	_chat_to = ""
	_set_tab("messages")


func _use_item(k: String) -> void:
	TownClient.request("use_item", {"item": k}, _on_used)


func _on_used(r: Dictionary) -> void:
	State.toast.emit(str(r.get("text", r.get("error", ""))), "ok" if r.get("ok", false) else "error")
	_set_tab("me")


func _nav_to(p: Vector3) -> void:
	navigate.emit(p)
	_hide_anim()


func _open_city() -> void:
	open_panel.emit("city")
	_hide_anim()


# ------------------------------------------------------------ v13：冒险 ----
const ABILITY_NAMES := {"jump": "跳跃", "sprint": "冲刺", "vault": "翻越", "climb": "攀爬", "wall_jump": "蹬墙跳", "slide": "滑铲",
	"glider": "滑翔伞", "double_jump": "二段跳", "nitro": "氮气"}
const TYPE_ICON := {"courier": "🎁", "stars": "⭐", "rush": "🏎", "treasure": "📜", "chase": "🐈"}


func _render_adventure(m: Dictionary) -> void:
	if tab != "adventure":
		return
	var d = m.get("data")
	if not (d is Dictionary):
		return
	var abil: Array = d.get("abilities", [])
	var names := []
	for a in abil:
		names.append(str(ABILITY_NAMES.get(str(a), a)))
	var al := UITheme.label("已掌握：" + "、".join(names), "DimLabel", 12)
	al.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(al)
	for c in d.get("list", []):
		var best = c.get("best")
		var txt := "%s  %s\n      委托人：%s%s" % [TYPE_ICON.get(str(c.get("type", "")), "🏃"), str(c.get("title", "")), str(c.get("giver_name", "")),
			("   最佳 %s 级 %.1f 秒" % [str(best.get("grade", "")), float(best.get("time", 0))]) if best is Dictionary else ""]
		var cid := str(c.get("id", ""))
		var b := W.button(txt, func():
			visible = false
			var adv = get_tree().current_scene.get("adventure")
			if adv:
				adv.open(cid), "ListButton")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 56)
		_body.add_child(b)
	# v17：星湾保卫战
	var inv_b := W.button("🛸  星湾保卫战 —— 外星入侵！（也可以按 F8 直接开始 · U 进阶）", func():
		visible = false
		var inv = get_tree().current_scene.get("invasion")
		if inv:
			inv.start(""), "AccentButton")
	inv_b.custom_minimum_size = Vector2(0, 52)
	_body.add_child(inv_b)
	var tip := UITheme.label("提示：和委托人聊天时问问「有什么需要帮忙的吗」，TA 也会拜托你。", "MutedLabel", 11)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(tip)




# ------------------------------------------------------------ 1.2 社交账本 ----
func _render_paper(m: Dictionary) -> void:
	if tab != "paper":
		return
	var d := _data(m)
	W.clear(_body)
	var today = d.get("today")
	if not (today is Dictionary):
		_body.add_child(_empty("还没有晨报", "每天早上 6 点送到。先在星湾过一天吧。"))
		return
	var hc := W.hero_card(14, Palette.GOLD)
	var hv := W.vbox(4)
	hv.add_child(UITheme.label("《星湾晨报》", "HeadLabel", 20, Palette.GOLD))
	hv.add_child(UITheme.label(str(today.get("date", "")) + ("" if today.get("polished", false) else "　· 速记版"), "DimLabel", 12))
	hc.add_child(hv)
	_body.add_child(hc)
	for it in today.get("items", []):
		var c := W.card(12, Palette.GOLD if str(it.get("tag")) == "you" else Color.TRANSPARENT)
		var v := W.vbox(4)
		v.add_child(UITheme.label("%s  %s" % [str(it.get("icon", "•")), str(it.get("title", ""))], "HeadLabel", 15, Palette.GOLD if str(it.get("tag")) == "you" else Palette.TEXT))
		if str(it.get("text", "")) != "":
			v.add_child(_wrap(str(it.get("text", "")), 13, Palette.TEXT_DIM))
		c.add_child(v)
		_body.add_child(c)
	var arch: Array = d.get("archive", [])
	if not arch.is_empty():
		_body.add_child(W.section("往期", Palette.TEXT_MUTED))
		for a in arch.slice(0, 6):
			_body.add_child(UITheme.label("%s　%s" % [str(a.get("date", "")), str(a.get("head", ""))], "DimLabel", 12))


func _render_people(m: Dictionary) -> void:
	if tab != "people":
		return
	var rows: Array = _data(m).get("people", [])
	W.clear(_body)
	if rows.is_empty():
		_body.add_child(_empty("还不认识谁", "去咖啡馆、广场走走，和居民打个招呼。"))
		return
	for r in rows:
		var c := W.card(12)
		var v := W.vbox(4)
		var h := W.hbox(8)
		var por := W.portrait_for(str(r.get("id", "")), 34)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(por)
		var nl := UITheme.label("%s　%s · 好感 %d" % [str(r.get("name", "")), str(r.get("tag", "")), int(r.get("affinity", 0))], "HeadLabel", 15, Palette.TEXT)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(nl)
		v.add_child(h)
		v.add_child(UITheme.label("%s　%s" % [str(r.get("occupation", "")), ("💭 " + str(r.get("thought"))) if str(r.get("thought", "")) != "" else ""], "DimLabel", 12))
		var heart = r.get("heart")
		if heart is Dictionary and str(heart.get("title", "")) != "":
			v.add_child(_wrap("💗 心结：%s　%s" % [str(heart.get("title")), "已解开" if heart.get("solved", false) else "%d%%" % int(heart.get("progress", 0))], 13, Palette.GOLD))
		for sc in r.get("secrets", []):
			v.add_child(_wrap("🔓 %s的秘密：%s" % [str(sc.get("tier", "")), str(sc.get("text", ""))], 12, Palette.GOLD))
		var mems: Array = r.get("memories", [])
		if not mems.is_empty():
			v.add_child(UITheme.label("TA 记得：", "DimLabel", 12))
			for mm in mems.slice(0, 3):
				var ml := _wrap("· " + str(mm.get("text", "")), 12, Palette.TEXT_DIM)
				ml.tooltip_text = str(mm.get("time", ""))
				v.add_child(ml)
		var id := str(r.get("id", ""))
		var row := W.hbox(6)
		var db := W.button("💬 深聊", func(): _open_deep(id), "AccentButton", "用手机和 TA 长聊")
		db.custom_minimum_size = Vector2(110, 32)
		row.add_child(db)
		v.add_child(row)
		c.add_child(v)
		_body.add_child(c)


func _render_promises(m: Dictionary) -> void:
	if tab != "promises":
		return
	var rows: Array = _data(m).get("promises", [])
	W.clear(_body)
	if not _pending_invites.is_empty():
		_body.add_child(W.section("📨 邀约（答应了就要准时去哦）", Palette.GOLD))
		for iv in _pending_invites:
			var c := W.card(12, Palette.GOLD)
			var v := W.vbox(4)
			var h := W.hbox(8)
			var por := W.portrait_for(str(iv.get("npc", "")), 30)
			por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(por)
			var nl := UITheme.label(str(iv.get("name", "")), "HeadLabel", 14, Palette.TEXT)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(nl)
			v.add_child(h)
			v.add_child(_wrap(str(iv.get("what", "")), 13, Palette.TEXT_DIM))
			v.add_child(UITheme.label("📍 %s　🕒 %s" % [str(iv.get("place_name", "")), str(iv.get("time", ""))], "DimLabel", 12))
			var row := W.hbox(8)
			var iid := str(iv.get("id", ""))
			for pair in [["答应", true, "AccentButton"], ["改天吧", false, ""]]:
				var yes: bool = pair[1]
				var b := W.button(str(pair[0]), func(): TownClient.request("invite_answer", {"id": iid, "yes": yes}, func(r):
					State.toast.emit(str(r.get("text", r.get("error", ""))), "ok" if r.get("ok", false) else "error")
					_set_tab("promises")), str(pair[2]))
				b.custom_minimum_size = Vector2(96, 32)
				row.add_child(b)
			v.add_child(row)
			c.add_child(v)
			_body.add_child(c)
		_body.add_child(W.section("🤝 约定", Palette.GOOD))
		if rows.is_empty():
			_body.add_child(UITheme.label("还没有进行中的约定。答应上面的邀约，或者聊天时答应别人一件事。", "DimLabel", 12))
	if rows.is_empty() and _pending_invites.is_empty():
		_body.add_child(_empty("没有进行中的约定", "聊天时答应别人的事、别人答应你的事，都会记在这里。"))
		return
	for p in rows:
		var c := W.card(12, Palette.GOOD)
		var v := W.vbox(3)
		v.add_child(_wrap("🤝 " + str(p.get("what", "")), 14, Palette.TEXT))
		v.add_child(UITheme.label("约定于 %s　· %s" % [str(p.get("time", "")), "你答应的" if str(p.get("by")) == "player" else "TA 答应的"], "DimLabel", 12))
		c.add_child(v)
		_body.add_child(c)


## 多行文字：fit_content 的 RichTextLabel（手机卡片里自动换行的 Label 会被压成 0 高，实机截图确认）
func _wrap(text: String, size: int, col: Color) -> RichTextLabel:
	var r := W.rich("[color=#%s]%s[/color]" % [col.to_html(false), W.esc(text)], true, size)
	r.custom_minimum_size = Vector2(280, 0)
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	return r
