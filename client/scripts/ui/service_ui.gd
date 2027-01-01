extends PanelContainer
## 场所服务流程界面（v4）：点菜 / 购物车 / 结账 / 等待 / 听课 / 小测 / 节奏训练 / 与店员对话。
## 服务器推送 service_state，本界面按 ui 字段切换步骤视图；店员台词走 talk_stream（channel = service）流式显示。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")

signal anim_requested(anim: String)
signal finished(summary: String)

var st: Dictionary = {}
var _picks: Dictionary = {}          # 菜单选择 id -> qty
var _answers: Array = []
var _title: Label
var _icon: Label
var _sub: Label
var _steps: HBoxContainer
var _body: VBoxContainer
var _staff_name: Label
var _staff_text: RichTextLabel
var _input: LineEdit
var _footer: HBoxContainer
var _money: Label
# 节奏小游戏
var _rhythm_on := false
var _rhythm_t := 0.0
var _rhythm_hits := 0
var _rhythm_total := 0
var _rhythm_bar: ProgressBar
var _rhythm_lbl: Label
var _rhythm_marker := 0.0
var _rhythm_dir := 1.0
var _rhythm_cool := 0.0


func _ready() -> void:
	var sb := UITheme.panel_box(ArtStyle.sw("black", 0.95), 22, Palette.BORDER_HI, 18)
	sb.shadow_size = 30
	sb.shadow_color = ArtStyle.sw("black", 0.5)
	add_theme_stylebox_override("panel", sb)
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -500
	offset_right = -24
	offset_top = -330
	offset_bottom = 330
	var v := W.vbox(10)
	add_child(v)
	var head := W.hbox(10)
	_icon = UITheme.label("🍽", "", 28)
	head.add_child(_icon)
	var tv := W.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = UITheme.label("", "HeadLabel", 20)
	tv.add_child(_title)
	_sub = UITheme.label("", "DimLabel")
	tv.add_child(_sub)
	head.add_child(tv)
	_money = UITheme.label("", "", 14, Palette.GOLD)
	head.add_child(_money)
	head.add_child(W.button("✕", _cancel, "IconButton", "离开（Esc）"))
	v.add_child(head)
	_steps = W.hbox(4)
	v.add_child(_steps)
	v.add_child(W.divider())
	# 店员台词卡
	var card := W.hero_card(14, Palette.ACCENT_2)
	var cv := W.vbox(4)
	_staff_name = UITheme.label("", "TitleLabel", 14, Palette.GOLD)
	cv.add_child(_staff_name)
	_staff_text = W.rich("", true, 15)
	_staff_text.custom_minimum_size = Vector2(0, 44)
	cv.add_child(_staff_text)
	var ih := W.hbox(6)
	_input = LineEdit.new()
	_input.placeholder_text = "对店员说点什么（比如：有什么推荐？来份红烧肉）"
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.max_length = 120
	_input.text_submitted.connect(func(_t): _talk())
	ih.add_child(_input)
	ih.add_child(W.button("说", _talk, "AccentButton"))
	cv.add_child(ih)
	card.add_child(cv)
	v.add_child(card)
	# 步骤内容
	_body = W.vbox(8)
	var sc := W.scroll(_body)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_footer = W.hbox(8)
	v.add_child(_footer)
	visible = false
	State.server_msg.connect(_on_server)


func is_active() -> bool:
	return visible and bool(st.get("active", false))


## 列出某建筑的服务（供菜单 / 家具调用）
static func services_of(bid: String) -> Array:
	var b: Dictionary = State.buildings.get(bid, {})
	return State.ftype(str(b.get("kind", ""))).get("services", [])


static func service_for_station(bid: String, fk: String) -> String:
	for s in services_of(bid):
		if fk in (s.get("stations", []) as Array):
			return str(s["id"])
	return ""


func start(bid: String, sid: String) -> void:
	TownClient.request("service_start", {"target": bid, "service": sid}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "现在不行")), "error")
			return
		_staff_text.text = ""
		visible = true
		FX.slide_in(self, Vector2(40, 0), 0.3)
		_apply(m))


func _cancel() -> void:
	TownClient.request("service_cancel", {}, func(_m): pass)
	_close()


func _close() -> void:
	_rhythm_on = false
	st = {}
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.16)
	tw.tween_callback(_hide_now)
	anim_requested.emit("idle")


func _hide_now() -> void:
	visible = false
	modulate.a = 1.0


func _on_server(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"service_state":
			if visible:
				_apply(m)
		"talk_stream":
			if not visible or str(m.get("channel", "")) != "service":
				return
			_staff_name.text = "%s · %s" % [str(m.get("name", "")), str(st.get("role", ""))]
			_staff_text.text = W.esc(str(m.get("text", ""))) + ("" if m.get("done", false) else " [color=#7fe0ec]▍[/color]")


func _apply(m: Dictionary) -> void:
	if m.get("done", false) or not m.get("active", true):
		var summary := str(m.get("summary", ""))
		if summary != "":
			State.toast.emit("✅ " + summary + ("，花费 %d 镇币" % int(float(m.get("spent", 0))) if float(m.get("spent", 0)) > 0 else ""), "ok")
		finished.emit(summary)
		_close()
		return
	if m.has("result") and float(m.get("total", 0)) > 0 and str(m.get("result", "")).begins_with("付款"):
		var s = get_tree().get_first_node_in_group("sfx")
		if s:
			s.play("coin")
	var prev_step := int(st.get("step", -1))
	st = m
	var staff: Dictionary = m.get("staff", {})
	_icon.text = str(m.get("icon", "✨"))
	_title.text = "%s · %s" % [str(m.get("building_name", "")), str(m.get("label", ""))]
	_sub.text = "%s：%s" % [str(m.get("role", "")), str(staff.get("name", ""))]
	if _staff_name.text == "":
		_staff_name.text = "%s · %s" % [str(staff.get("name", "")), str(m.get("role", ""))]
	_money.text = "💰 %d" % int(float(m.get("money", 0)))
	if m.has("staff_line") and str(m["staff_line"]) != "":
		_staff_text.text = W.esc(str(m["staff_line"]))
	for n in m.get("notes", []):
		State.toast.emit(str(n), "ok")
	if m.has("result") and str(m["result"]) != "":
		State.toast.emit(str(m["result"]), "ok")
	_render_steps()
	anim_requested.emit(str(m.get("anim", "idle")))
	var step := int(m.get("step", 0))
	if step != prev_step:
		_picks.clear()
		_answers.clear()
		for c in m.get("cart", []):
			_picks[str(c["id"])] = int(c["qty"])
	_render_body()


func _render_steps() -> void:
	W.clear(_steps)
	var cur := int(st.get("step", 0))
	var i := 0
	for s in st.get("steps", []):
		var col := Palette.GOOD if i < cur else (Palette.ACCENT if i == cur else Palette.TEXT_MUTED)
		_steps.add_child(UITheme.chip(("✓ " if i < cur else "") + str(s.get("label", "")), col))
		i += 1


func _render_body() -> void:
	W.clear(_body)
	W.clear(_footer)
	_rhythm_on = false
	var ui := str(st.get("ui", "info"))
	if st.get("loading", false) and ui in ["lecture", "quiz"]:
		_body.add_child(UITheme.label("⏳ %s正在准备……" % str(st.get("staff", {}).get("name", "")), "DimLabel", 15))
		return
	match ui:
		"menu":
			_render_menu()
		"pay":
			_render_bill()
		"timer", "info":
			var t := str(st.get("text", ""))
			if t != "":
				var l := W.rich("[i]%s[/i]" % W.esc(t), true, 15)
				_body.add_child(l)
			_render_cart_summary()
			var mins := int(st.get("minutes", 0))
			var lbl := str(st.get("step_label", "继续"))
			_footer.add_child(W.spacer())
			_footer.add_child(W.button(("%s（%d 分钟）" % [lbl, mins]) if mins > 0 else "继续 ▸", _next, "AccentButton"))
		"lecture":
			_render_lecture()
		"quiz":
			_render_quiz()
		"rhythm":
			_render_rhythm()
		"talk":
			_body.add_child(UITheme.label("💬 在上面的输入框里和 %s 聊聊吧（大模型驱动）。" % str(st.get("staff", {}).get("name", "")), "DimLabel", 14))
			if _staff_text.text == "":
				_staff_text.text = "……"
			_footer.add_child(W.spacer())
			_footer.add_child(W.button("聊完了，继续 ▸", _next, "AccentButton"))
			_input.grab_focus()


# ------------------------------------------------------------ 菜单 ----
func _render_menu() -> void:
	var rec: Array = st.get("recommend", [])
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for it in st.get("catalog", []):
		grid.add_child(_menu_card(it, str(it.get("id", "")) in rec))
	_body.add_child(grid)
	FX.stagger(grid.get_children(), 0.02)
	_footer.add_child(UITheme.label("合计 💰 %d" % int(_pick_total()), "TitleLabel", 16, Palette.GOLD))
	_footer.add_child(W.spacer())
	_footer.add_child(W.button("确定 ▸", _submit_menu, "AccentButton"))


func _menu_card(it: Dictionary, recommended: bool) -> Control:
	var id := str(it.get("id", ""))
	var q := int(_picks.get(id, 0))
	var col := Palette.GOLD if recommended else (Palette.GOOD if q > 0 else Palette.ACCENT)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(212, 92)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", UITheme.accent_box(Color(col, 0.14 if q > 0 else 0.06), Color(col, 0.85 if q > 0 or recommended else 0.35), 12, 10, 8))
	var v := W.vbox(2)
	var h := W.hbox(6)
	h.add_child(UITheme.label(str(it.get("icon", "🍽")), "", 22))
	var nm := UITheme.label(str(it.get("name", "")), "", 14)
	nm.add_theme_font_override("font", UITheme.font(600))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(nm)
	if recommended:
		h.add_child(UITheme.chip("店员推荐", Palette.GOLD))
	elif str(it.get("tag", "")) != "":
		h.add_child(UITheme.chip(str(it["tag"]), Palette.WARN))
	v.add_child(h)
	var info := "💰 %d" % int(float(it.get("price", 0))) if float(it.get("price", 0)) > 0 else "免费"
	var spicy := int(it.get("spicy", 0))
	if spicy > 0:
		info += "  " + "🌶".repeat(spicy)
	if str(it.get("desc", "")) != "":
		info += "  " + str(it["desc"]).substr(0, 14)
	v.add_child(UITheme.label(info, "MutedLabel"))
	var ctl := W.hbox(6)
	ctl.add_child(W.spacer())
	ctl.add_child(W.button("－", _pick.bind(id, -1), "IconButton"))
	ctl.add_child(UITheme.label(str(q), "TitleLabel", 15))
	ctl.add_child(W.button("＋", _pick.bind(id, 1), "IconButton"))
	v.add_child(ctl)
	p.add_child(v)
	return p


func _pick(id: String, d: int) -> void:
	var q := clampi(int(_picks.get(id, 0)) + d, 0, 9)
	var maxn := int(st.get("max_items", 99))
	if d > 0 and q == 1 and not _picks.has(id) and _count_kinds() >= maxn:
		if maxn == 1:
			_picks.clear()
		else:
			State.toast.emit("最多选 %d 项" % maxn, "error")
			return
	if q == 0:
		_picks.erase(id)
	else:
		_picks[id] = q
	_render_body()


func _count_kinds() -> int:
	return _picks.size()


func _pick_total() -> float:
	var tot := 0.0
	for it in st.get("catalog", []):
		tot += float(it.get("price", 0)) * int(_picks.get(str(it.get("id", "")), 0))
	return tot


func _submit_menu() -> void:
	if _picks.size() < int(st.get("min_items", 0)):
		State.toast.emit("先选点什么吧", "error")
		return
	TownClient.request("service_step", {"items": _picks}, _on_step)


# ------------------------------------------------------------ 账单 ----
func _render_cart_summary() -> void:
	var cart: Array = st.get("cart", [])
	if cart.is_empty():
		return
	var t := ""
	for c in cart:
		t += "%s %s ×%d\n" % [str(c.get("icon", "")), str(c.get("name", "")), int(c.get("qty", 1))]
	_body.add_child(W.rich(W.esc(t), true, 13))


func _render_bill() -> void:
	var box := W.vbox(4)
	box.add_child(UITheme.label("🧾 账单", "TitleLabel", 16))
	for c in st.get("cart", []):
		var h := W.hbox(6)
		var l := UITheme.label("%s %s ×%d" % [str(c.get("icon", "")), str(c.get("name", "")), int(c.get("qty", 1))], "", 14)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(UITheme.label("%d" % int(float(c.get("price", 0)) * int(c.get("qty", 1))), "", 14, Palette.GOLD))
		box.add_child(h)
	if float(st.get("discount", 0)) > 0:
		box.add_child(UITheme.label("🏷 熟客折扣 %d%%" % int(float(st["discount"]) * 100), "", 13, Palette.GOOD))
	box.add_child(W.divider())
	var th := W.hbox(6)
	var tl := UITheme.label("合计", "TitleLabel", 16)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(tl)
	th.add_child(UITheme.label("💰 %d 镇币" % int(float(st.get("total", 0))), "HeadLabel", 18, Palette.GOLD))
	box.add_child(th)
	_body.add_child(box)
	_footer.add_child(W.spacer())
	_footer.add_child(W.button("💳 %s" % str(st.get("step_label", "付款")), _next, "AccentButton"))


# ------------------------------------------------------------ 讲义 ----
func _render_lecture() -> void:
	var lec: Dictionary = st.get("lecture", {}) if st.get("lecture") is Dictionary else {}
	var t := "[font_size=18][b]%s[/b][/font_size]\n[color=#8fa3b8]%s · %s[/color]\n\n" % [W.esc(str(lec.get("title", ""))), W.esc(str(lec.get("subject", ""))), W.esc(str(lec.get("teacher", "")))]
	var i := 1
	for p in lec.get("points", []):
		t += "[color=#ffd18a]%d.[/color] %s\n\n" % [i, W.esc(str(p))]
		i += 1
	if str(lec.get("summary", "")) != "":
		t += "[i]%s[/i]" % W.esc(str(lec["summary"]))
	var r := W.rich(t, true, 15)
	r.visible_ratio = 0.0
	_body.add_child(r)
	var tw := create_tween()
	tw.tween_property(r, "visible_ratio", 1.0, clampf(t.length() * 0.012, 1.0, 5.0))
	_footer.add_child(W.spacer())
	_footer.add_child(W.button("✋ 举手提问", _raise_hand, "TabButton"))
	_footer.add_child(W.button("听完了（%d 分钟）▸" % int(st.get("minutes", 30)), _next, "AccentButton"))


func _raise_hand() -> void:
	anim_requested.emit("raise_hand")
	_input.placeholder_text = "向老师提问（大模型会回答）"
	_input.grab_focus()


# ------------------------------------------------------------ 小测 ----
func _render_quiz() -> void:
	var qs: Array = st.get("quiz", []) if st.get("quiz") is Array else []
	while _answers.size() < qs.size():
		_answers.append(-1)
	var qi := 0
	for q in qs:
		_body.add_child(UITheme.label("%d. %s" % [qi + 1, str(q.get("q", ""))], "TitleLabel", 15))
		var g := GridContainer.new()
		g.columns = 2
		g.add_theme_constant_override("h_separation", 6)
		g.add_theme_constant_override("v_separation", 6)
		var oi := 0
		for o in q.get("options", []):
			var b := W.button("%s  %s" % [["A", "B", "C", "D"][oi], str(o)], _answer.bind(qi, oi), "AccentButton" if int(_answers[qi]) == oi else "ListButton")
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			g.add_child(b)
			oi += 1
		_body.add_child(g)
		qi += 1
	_footer.add_child(W.spacer())
	_footer.add_child(W.button("交卷 ▸", _submit_quiz, "AccentButton"))


func _answer(qi: int, oi: int) -> void:
	_answers[qi] = oi
	_render_body()


func _submit_quiz() -> void:
	if -1 in _answers:
		State.toast.emit("还有题没答", "error")
		return
	TownClient.request("service_step", {"answers": _answers}, _on_step)


# ------------------------------------------------------------ 节奏 ----
func _render_rhythm() -> void:
	_body.add_child(UITheme.label("🎯 当指针进入绿色区域时按 空格！共 10 次", "TitleLabel", 15))
	_rhythm_bar = ProgressBar.new()
	_rhythm_bar.custom_minimum_size = Vector2(0, 26)
	_rhythm_bar.show_percentage = false
	_rhythm_bar.max_value = 1.0
	_body.add_child(_rhythm_bar)
	var zone := UITheme.label("                                 ▼ 绿区 ▼", "MutedLabel")
	_body.add_child(zone)
	_rhythm_lbl = UITheme.label("准备……", "HeadLabel", 18, Palette.ACCENT)
	_body.add_child(_rhythm_lbl)
	_rhythm_on = true
	_rhythm_t = 0.0
	_rhythm_hits = 0
	_rhythm_total = 0
	_rhythm_marker = 0.0
	_rhythm_dir = 1.0
	_footer.add_child(W.spacer())
	_footer.add_child(W.button("跳过（按一般水平结算）", func(): _finish_rhythm(0.55), "TabButton"))


func _process(delta: float) -> void:
	if not _rhythm_on or _rhythm_bar == null or not is_instance_valid(_rhythm_bar):
		return
	_rhythm_cool -= delta
	var spd := 1.1 + _rhythm_total * 0.08
	_rhythm_marker += _rhythm_dir * delta * spd
	if _rhythm_marker >= 1.0:
		_rhythm_marker = 1.0
		_rhythm_dir = -1.0
	elif _rhythm_marker <= 0.0:
		_rhythm_marker = 0.0
		_rhythm_dir = 1.0
	_rhythm_bar.value = _rhythm_marker
	var hot := absf(_rhythm_marker - 0.72) < 0.09
	_rhythm_bar.modulate = Color(0.6, 1.4, 0.7) if hot else ArtStyle.sw("white")


func _unhandled_key_input(ev: InputEvent) -> void:
	if not visible or not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	var k := (ev as InputEventKey).keycode
	if _rhythm_on and k == KEY_SPACE and _rhythm_cool <= 0.0:
		_rhythm_cool = 0.15
		_rhythm_total += 1
		var dd := absf(_rhythm_marker - 0.72)
		if dd < 0.09:
			_rhythm_hits += 1
			_rhythm_lbl.text = "✨ 完美！ %d/%d" % [_rhythm_hits, _rhythm_total]
			_rhythm_lbl.add_theme_color_override("font_color", Palette.GOOD)
			anim_requested.emit(str(st.get("anim", "workout")))
		elif dd < 0.18:
			_rhythm_hits += 0
			_rhythm_lbl.text = "还差一点 %d/%d" % [_rhythm_hits, _rhythm_total]
			_rhythm_lbl.add_theme_color_override("font_color", Palette.WARN)
		else:
			_rhythm_lbl.text = "错过了 %d/%d" % [_rhythm_hits, _rhythm_total]
			_rhythm_lbl.add_theme_color_override("font_color", Palette.BAD)
		get_viewport().set_input_as_handled()
		if _rhythm_total >= 10:
			_finish_rhythm(float(_rhythm_hits) / 10.0 * 0.85 + 0.15)
	elif k == KEY_ESCAPE and get_viewport().gui_get_focus_owner() != _input:
		_cancel()
		get_viewport().set_input_as_handled()


func _finish_rhythm(score: float) -> void:
	_rhythm_on = false
	TownClient.request("service_step", {"score": score}, _on_step)


# ------------------------------------------------------------ 通用 ----
func _next() -> void:
	TownClient.request("service_step", {}, _on_step)


func _on_step(m: Dictionary) -> void:
	if not m.get("ok", false):
		State.toast.emit(str(m.get("error", "")), "error")
		if m.has("active"):
			_apply(m)
		return
	_apply(m)


func _talk() -> void:
	var t := _input.text.strip_edges()
	if t == "":
		return
	_input.text = ""
	_input.release_focus()
	_staff_text.text = "[color=#8fa3b8]%s 正在回应 …[/color]" % W.esc(str(st.get("staff", {}).get("name", "")))
	TownClient.request("service_talk", {"text": t}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "")), "error"))


