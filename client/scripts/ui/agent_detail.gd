extends PanelContainer
## 右侧居民详情：概览 / 需求 / 记忆 / 日程 / 关系 / 对话（居民模式）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")

const NEED_LABELS := {"hunger": "饱腹", "energy": "精力", "social": "社交", "fun": "娱乐", "hygiene": "卫生", "safety": "安全感"}
const BIG5 := {"O": "开放", "C": "尽责", "E": "外向", "A": "宜人", "N": "敏感"}
const SKILL_NAMES := {"programming": "编程", "cooking": "烹饪", "medicine": "医疗", "speech": "演讲", "management": "管理",
	"finance": "金融", "teaching": "教学", "writing": "写作", "investigation": "调查", "media": "新媒体", "sports": "运动",
	"business": "经营", "design": "设计", "knowledge": "学识"}

var _id := ""
var _data: Dictionary = {}
var _tab := "overview"
var _header: VBoxContainer
var _tabs: HBoxContainer
var _body: VBoxContainer
var _tab_btns: Dictionary = {}
var _refresh_acc := 0.0
var _chat_log: RichTextLabel
var _chat_input: LineEdit


func _ready() -> void:
	UITheme.make_glass(self, 18, 14)
	custom_minimum_size = Vector2(360, 0)
	var v := W.vbox(10)
	add_child(v)
	_header = W.vbox(6)
	v.add_child(_header)
	_tabs = W.hbox(2)
	for t in [["overview", "概览"], ["mind", "记忆"], ["plan", "日程"], ["rel", "关系"], ["chat", "对话"]]:
		var b := W.button(t[1], _set_tab.bind(t[0]), "TabButton")
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tab_btns[t[0]] = b
		_tabs.add_child(b)
	v.add_child(_tabs)
	_body = W.vbox(8)
	v.add_child(W.scroll(_body))
	visible = false
	State.selection_changed.connect(_on_select)
	State.dialogue_line.connect(_on_line)
	_set_tab("overview")


func _on_select(aid: String) -> void:
	_id = aid
	_chat_log = null
	W.clear(_body)
	visible = aid != ""
	_data = {}
	if aid != "":
		_request()


func _request() -> void:
	if _id == "":
		return
	TownClient.request("get_agent_detail", {"id": _id}, func(msg):
		if msg.get("type") == "agent_detail" and str(msg["agent"]["id"]) == _id:
			_data = msg["agent"]
			_render())


func _process(delta: float) -> void:
	if not visible or _id == "":
		return
	_refresh_acc += delta
	if _refresh_acc > (1.5 if _tab != "chat" else 4.0):
		_refresh_acc = 0.0
		_request()


func _set_tab(t: String) -> void:
	_tab = t
	for k in _tab_btns:
		(_tab_btns[k] as Button).set_pressed_no_signal(k == t)
	_render()


func _render() -> void:
	if _data.is_empty():
		return
	_render_header()
	if _tab == "chat" and _chat_log != null and is_instance_valid(_chat_log) and _chat_log.get_parent() != null:
		return  # 不重建聊天页，避免清空输入框
	W.clear(_body)
	_chat_log = null
	match _tab:
		"overview":
			_render_overview()
		"mind":
			_render_mind()
		"plan":
			_render_plan()
		"rel":
			_render_rel()
		"chat":
			_render_chat()


func _render_header() -> void:
	W.clear(_header)
	var d := _data
	var top := W.hbox(12)
	var look: Dictionary = d.get("appearance", {})
	top.add_child(W.avatar(str(d.get("name", "")), Palette.hexc(look.get("top"), Palette.ACCENT), 54))
	var tv := W.vbox(2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nm := W.hbox(8)
	var n := UITheme.label(str(d.get("name", "")), "BigLabel")
	n.add_theme_font_size_override("font_size", 22)
	nm.add_child(n)
	nm.add_child(UITheme.label("%s · %d岁" % [d.get("gender", ""), int(d.get("age", 0))], "DimLabel"))
	tv.add_child(nm)
	var job := str(d.get("occupation", ""))
	if d.get("workplace"):
		job += " @ " + str(d["workplace"])
	tv.add_child(UITheme.label(job, "", 13, Palette.TEXT_DIM))
	var emo: Dictionary = d.get("emotion", {})
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 4)
	chips.add_child(UITheme.chip("%s %s" % [Palette.emotion_icon(str(emo.get("label", ""))), emo.get("label", "")], Palette.valence_color(float(emo.get("valence", 0)))))
	chips.add_child(UITheme.chip("📍 " + str(d.get("place", "")), Palette.ACCENT))
	if d.get("sick"):
		chips.add_child(UITheme.chip("🤒 生病", Palette.BAD))
	if d.get("partner"):
		chips.add_child(UITheme.chip("💞 " + str(d["partner"]), Palette.LOVE))
	tv.add_child(chips)
	top.add_child(tv)
	var close := W.button("✕", func(): State.select(""), "TabButton", "关闭")
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(close)
	_header.add_child(top)
	var act := str(d.get("action", ""))
	var th := str(d.get("thought", ""))
	var why := str(d.get("why", ""))   # v82：心智循环“原因”（§8.2）
	var line := W.rich("[color=#9fb3c8]正在：[/color]%s%s%s" % [W.esc(act if act != "" else "发呆"),
		("\n[color=#9fb3c8]💭[/color] [i]%s[/i]" % W.esc(th)) if th != "" else "",
		("\n[color=#9fb3c8]🎯 原因：[/color]%s" % W.esc(why)) if why != "" else ""], true, 13)
	_header.add_child(line)


func _render_overview() -> void:
	var d := _data
	# 需求
	var c1 := W.card()
	var v1 := W.vbox(6)
	c1.add_child(v1)
	v1.add_child(W.section("需求"))
	var needs: Dictionary = d.get("needs", {})
	for k in NEED_LABELS:
		v1.add_child(W.need_bar(NEED_LABELS[k], float(needs.get(k, 0))))
	v1.add_child(W.need_bar("健康", float(d.get("health", 0))))
	v1.add_child(W.need_bar("幸福度", float(d.get("happiness", 0))))
	_body.add_child(c1)
	# 资产
	var c2 := W.card()
	var v2 := W.vbox(4)
	c2.add_child(v2)
	v2.add_child(W.section("资产与社会"))
	v2.add_child(W.stat_row("现金", W.fmt_money(float(d.get("money", 0))) + " 镇币"))
	v2.add_child(W.stat_row("存款", W.fmt_money(float(d.get("deposit", 0))) + " 镇币"))
	if float(d.get("loan", 0)) > 0:
		v2.add_child(W.stat_row("贷款", W.fmt_money(float(d.get("loan", 0))) + " 镇币", Palette.BAD))
	v2.add_child(W.stat_row("住所", str(d.get("home", ""))))
	v2.add_child(W.stat_row("声望", "%d" % int(d.get("reputation", 0))))
	if int(d.get("followers", 0)) > 0:
		v2.add_child(W.stat_row("镇圈粉丝", str(d.get("followers", 0)), Palette.LOVE))
	var orgs: Array = d.get("orgs", [])
	if not orgs.is_empty():
		v2.add_child(W.stat_row("组织", "、".join(orgs)))
	_body.add_child(c2)
	# 目标
	var goals: Array = d.get("goals", [])
	if not goals.is_empty():
		var c3 := W.card()
		var v3 := W.vbox(4)
		c3.add_child(v3)
		v3.add_child(W.section("目标"))
		for g in goals:
			v3.add_child(W.rich("🎯 " + W.esc(str(g.get("text", ""))), true, 13))
		_body.add_child(c3)
	# 人格
	var c4 := W.card()
	var v4 := W.vbox(4)
	c4.add_child(v4)
	v4.add_child(W.section("人物"))
	v4.add_child(W.rich("[color=#c9d4e2]%s[/color]" % W.esc(str(d.get("backstory", ""))), true, 13))
	var tr := HFlowContainer.new()
	tr.add_theme_constant_override("h_separation", 6)
	tr.add_theme_constant_override("v_separation", 4)
	for t in d.get("traits", []):
		tr.add_child(UITheme.chip(str(t), Palette.ACCENT_2))
	for t in d.get("values", []):
		tr.add_child(UITheme.chip(str(t), Palette.ACCENT))
	v4.add_child(tr)
	var p: Dictionary = d.get("personality", {})
	for k in BIG5:
		v4.add_child(W.need_bar(BIG5[k], float(p.get(k, 0.5)) * 100))
	var sk: Dictionary = d.get("skills", {})
	if not sk.is_empty():
		v4.add_child(W.section("技能"))
		var keys := sk.keys()
		keys.sort_custom(func(a, b): return float(sk[a]) > float(sk[b]))
		for k in keys.slice(0, 6):
			v4.add_child(W.need_bar(SKILL_NAMES.get(k, str(k)), float(sk[k]) * 100))
	_body.add_child(c4)


func _render_mind() -> void:
	var kinds := {"observation": ["👁", Palette.TEXT_DIM], "dialogue": ["💬", Palette.ACCENT], "reflection": ["✨", Palette.ACCENT_2],
		"plan": ["📅", Palette.GOOD], "news": ["📰", ArtStyle.sw("lavender")], "event": ["⭐", Palette.WARN]}
	var beliefs: Dictionary = _data.get("beliefs", {})
	if not beliefs.is_empty():
		var cb := W.card()
		var vb := W.vbox(4)
		cb.add_child(vb)
		vb.add_child(W.section("看法（可能有误）"))
		for k in beliefs:
			vb.add_child(W.rich("[b]%s[/b]：%s" % [W.esc(str(k)), W.esc(str(beliefs[k]))], true, 13))
		_body.add_child(cb)
	for m in _data.get("memories", []):
		var k: Array = kinds.get(str(m.get("kind")), ["•", Palette.TEXT_DIM])
		var imp := int(m.get("importance", 3))
		var stars := "●".repeat(clampi(imp / 2, 1, 5))
		var r := W.rich("%s [color=#%s]%s[/color]  [color=#6b7688]%s  %s[/color]\n%s" % [
			k[0], (k[1] as Color).to_html(false), {"observation": "观察", "dialogue": "对话", "reflection": "反思", "plan": "计划", "news": "消息", "event": "经历"}.get(str(m.get("kind")), ""),
			str(m.get("time", "")).substr(str(m.get("time", "")).find("第", 3)), stars, W.esc(str(m.get("text", "")))], true, 13)
		var c := W.card(8)
		c.add_child(r)
		_body.add_child(c)


func _render_plan() -> void:
	var cm: Array = _data.get("commitments", [])
	if not cm.is_empty():
		var c := W.card()
		var v := W.vbox(4)
		c.add_child(v)
		v.add_child(W.section("约定"))
		for x in cm:
			v.add_child(W.rich("🤝 [b]%s[/b]  %s（和%s）" % [W.esc(str(x.get("time", ""))), W.esc(str(x.get("what", ""))), W.esc(str(x.get("with_name", "")))], true, 13))
		_body.add_child(c)
	var c2 := W.card()
	var v2 := W.vbox(2)
	c2.add_child(v2)
	v2.add_child(W.section("今日日程"))
	var now := State.hour_f()
	for p in _data.get("plan", []):
		var s := float(p.get("start", 0))
		var e := float(p.get("end", 0))
		var cur := now >= s and now < e
		var fmt := "%s  [b]%02d:%02d[/b]–%02d:%02d  %s%s" % ["▶" if cur else "  ", int(s) % 24, int(fmod(s, 1.0) * 60), int(e) % 24, int(fmod(e, 1.0) * 60),
			W.esc(str(p.get("label", ""))), ("  [color=#8b97a8]%s[/color]" % W.esc(str(p.get("note", "")))) if str(p.get("note", "")) != "" else ""]
		if cur:
			fmt = "[color=#7fe0ec]" + fmt + "[/color]"
		v2.add_child(W.rich(fmt, true, 13))
	_body.add_child(c2)


func _render_rel() -> void:
	for r in _data.get("relationships", []):
		var c := W.card(8)
		var v := W.vbox(4)
		c.add_child(v)
		var h := W.hbox(8)
		var look: Dictionary = State.appearance.get(str(r["id"]), {})
		h.add_child(W.avatar(str(r["name"]), Palette.hexc(look.get("top"), Palette.ACCENT), 30))
		var nm := UITheme.label(str(r["name"]), "", 14)
		nm.add_theme_font_override("font", UITheme.font_bold())
		h.add_child(nm)
		var tag := str(r.get("tag", ""))
		var col := Palette.LOVE if tag in ["恋人", "配偶"] else (Palette.BAD if tag in ["对头", "前任"] else (Palette.GOOD if tag in ["朋友", "挚友"] else Palette.ACCENT))
		h.add_child(UITheme.chip(tag, col))
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(sp)
		var go := W.button("→", func(): State.select(str(r["id"])), "TabButton", "查看")
		h.add_child(go)
		v.add_child(h)
		var aff := float(r.get("affinity", 0))
		v.add_child(W.need_bar("好感", (aff + 100) / 2))
		v.add_child(W.need_bar("信任", float(r.get("trust", 0))))
		v.add_child(W.need_bar("熟悉", float(r.get("familiarity", 0))))
		if float(r.get("romance", 0)) > 5:
			var rb := W.need_bar("爱慕", float(r.get("romance", 0)))
			v.add_child(rb)
		if str(r.get("note", "")) != "":
			v.add_child(UITheme.label("「%s」" % r["note"], "DimLabel"))
		_body.add_child(c)
	if (_data.get("relationships", []) as Array).is_empty():
		_body.add_child(UITheme.label("还没有认识的人。", "DimLabel"))


func _render_chat() -> void:
	var tip := UITheme.label("以访客身份和 %s 聊天。对方会记住你说的话。" % _data.get("name", ""), "DimLabel")
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(tip)
	_chat_log = W.rich("", false, 14)
	_chat_log.custom_minimum_size = Vector2(0, 320)
	_chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log.scroll_following = true
	var cc := W.card(10)
	cc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cc.add_child(_chat_log)
	_body.add_child(cc)
	for ln in State.lines:
		if str(ln.get("conv")) == "player" and (str(ln.get("speaker")) == _id or str(ln.get("listener")) == _id):
			_append_line(ln)
	var h := W.hbox(6)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "说点什么……（回车发送）"
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.max_length = 200
	_chat_input.text_submitted.connect(func(_t): _send_chat())
	h.add_child(_chat_input)
	h.add_child(W.button("发送", _send_chat, "AccentButton"))
	_body.add_child(h)


func _send_chat() -> void:
	if _chat_input == null:
		return
	var t := _chat_input.text.strip_edges()
	if t == "":
		return
	_chat_input.text = ""
	TownClient.send_auth("player_say", {"id": _id, "text": t, "name": Settings.player_name})


func _on_line(ln: Dictionary) -> void:
	if _chat_log == null or not is_instance_valid(_chat_log):
		return
	if str(ln.get("conv")) == "player" and (str(ln.get("speaker")) == _id or str(ln.get("listener")) == _id):
		_append_line(ln)


func _append_line(ln: Dictionary) -> void:
	var me := str(ln.get("speaker")) == "player"
	var col := "#7fe0ec" if me else "#ffd18a"
	_chat_log.append_text("[color=%s][b]%s[/b][/color] [color=#6b7688]%s[/color]\n%s\n\n" % [col, W.esc(str(ln.get("name", ""))), str(ln.get("time", "")), W.esc(str(ln.get("text", "")))])


