extends Control
## 全屏面板容器：经济看板 / 关系网络 / 小镇日报 / 镇圈 / 政策与选举 / 上帝模式 / 设置。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const Charts := preload("res://scripts/ui/charts.gd")
const GraphView := preload("res://scripts/ui/graph_view.gd")
const FX := preload("res://scripts/ui/fx.gd")

signal closed
signal locate(agent_id: String)

const TITLES := {"stats": "📊 经济看板", "graph": "🕸 关系网络", "chronicle": "📰 小镇日报与编年史", "feed": "📱 镇圈",
	"gov": "🗳 政策与选举", "god": "⚡ 上帝模式", "settings": "⚙ 设置", "city": "🏙 城市发展"}

const SUBTITLES := {"stats": "ECONOMY", "graph": "RELATIONSHIPS", "chronicle": "CHRONICLE", "feed": "SOCIAL",
	"gov": "GOVERNANCE", "god": "GOD MODE", "settings": "SETTINGS", "city": "CITY"}

var current := ""
var _dim: ColorRect
var _panel: PanelContainer
var _title: Label
var _subtitle: Label
var _nav_btns: Array = []
var _content: VBoxContainer
var _graph: GraphView
var _refresh := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# 背景：模糊 + 压暗后的 3D 场景（氛围背景 shader）
	_dim = ColorRect.new()
	var dm := ShaderMaterial.new()
	dm.shader = preload("res://shaders/ui_backdrop.gdshader")
	dm.set_shader_parameter("blur_bg", 0.8)
	dm.set_shader_parameter("alpha", 0.86)
	dm.set_shader_parameter("glow_strength", 0.14)
	_dim.material = dm
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close())
	add_child(_dim)
	_panel = W.modal_panel(22, 26)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.anchor_left = 0.07
	_panel.anchor_right = 0.93
	_panel.anchor_top = 0.07
	_panel.anchor_bottom = 0.94
	_panel.offset_left = 0
	_panel.offset_right = 0
	_panel.offset_top = 0
	_panel.offset_bottom = 0
	add_child(_panel)
	var v := W.vbox(14)
	_panel.add_child(v)
	var h := W.hbox(10)
	var tv := W.vbox(0)
	_subtitle = UITheme.label("STARBAY", "CapsLabel", 11, Palette.ACCENT)
	tv.add_child(_subtitle)
	_title = UITheme.label("", "HeadLabel", 28)
	tv.add_child(_title)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(tv)
	# 面板快速切换
	for k in ["stats", "city", "graph", "chronicle", "feed", "gov", "god", "settings"]:
		var t: String = TITLES.get(k, k)
		var b := W.button(t.substr(0, t.find(" ")) if t.find(" ") > 0 else t, open.bind(k), "IconButton", t.substr(t.find(" ") + 1))
		b.custom_minimum_size = Vector2(40, 40)
		b.add_theme_font_size_override("font_size", 18)
		b.toggle_mode = true
		b.set_meta("panel", k)
		_nav_btns.append(b)
		h.add_child(b)
	var vs := VSeparator.new()
	h.add_child(vs)
	h.add_child(W.button("↻", func(): _load(current), "IconButton", "刷新"))
	h.add_child(W.button("✕", close, "IconButton", "关闭（Esc）"))
	v.add_child(h)
	v.add_child(W.divider())
	_content = W.vbox(14)
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_content)
	visible = false


func open(panel_name: String) -> void:
	if current == panel_name and visible:
		close()
		return
	var was := visible
	current = panel_name
	var t: String = TITLES.get(panel_name, panel_name)
	_title.text = t
	_subtitle.text = SUBTITLES.get(panel_name, "STARBAY")
	for b in _nav_btns:
		(b as Button).set_pressed_no_signal(str(b.get_meta("panel")) == panel_name)
	visible = true
	if not was:
		modulate.a = 0.0
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "modulate:a", 1.0, 0.22)
		_panel.pivot_offset = _panel.size / 2.0
		_panel.scale = Vector2(0.97, 0.97)
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.28)
	_load(panel_name)


func close() -> void:
	if not visible:
		return
	current = ""
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.16)
	tw.tween_callback(func(): visible = false; modulate.a = 1.0)
	closed.emit()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh += delta
	if _refresh > 8.0 and current in ["stats", "gov", "city"]:
		_refresh = 0.0
		_load(current)


func _load(panel_name: String) -> void:
	W.clear(_content)
	_graph = null
	match panel_name:
		"stats":
			TownClient.request("get_stats", {}, _on_resp.bind("stats"))
		"graph":
			_graph = GraphView.new()
			_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_graph.node_clicked.connect(_on_graph_node)
			var card := W.card(6)
			card.size_flags_vertical = Control.SIZE_EXPAND_FILL
			card.add_child(_graph)
			_content.add_child(card)
			TownClient.request("get_graph", {}, _on_resp.bind("graph"))
		"chronicle":
			TownClient.request("get_chronicle", {}, _on_resp.bind("chronicle"))
		"feed":
			TownClient.request("get_feed", {}, _on_resp.bind("feed"))
		"gov":
			TownClient.request("get_gov", {}, _on_resp.bind("gov"))
		"god":
			_render_god()
		"settings":
			_render_settings()
		"city":
			TownClient.request("get_view", {"system": "city_demand", "name": "city"}, _on_city)
	if _content.get_child_count() == 0 and not TownClient.is_open and panel_name not in ["settings", "god"]:
		_content.add_child(UITheme.label("未连接到服务器。", "DimLabel"))


# ------------------------------------------------------------ 经济 ----
func _render_stats(d: Dictionary) -> void:
	W.clear(_content)
	var series: Array = d.get("series", [])
	var last: Dictionary = series[series.size() - 1] if not series.is_empty() else {}
	# 顶部 KPI
	var kpi := W.hbox(10)
	var cards := [
		["人口", str(last.get("population", State.agents.size())), Palette.ACCENT],
		["当日 GDP", W.fmt_money(float(last.get("gdp", 0))), Palette.GOOD],
		["失业率", "%.0f%%" % (float(last.get("unemployment", 0)) * 100), Palette.WARN],
		["基尼系数", "%.2f" % float(d.get("gini", 0)), Palette.ACCENT_2],
		["物价指数", "%.1f" % float(d.get("price_index", 100)), Palette.TEXT],
		["平均幸福度", "%.0f" % float(last.get("happiness", 0)), Palette.LOVE],
		["镇财政", W.fmt_money(float(last.get("treasury", 0))), Palette.ACCENT],
		["对账", "守恒 ✓" if bool(last.get("money_ok", true)) else "异常 %s" % last.get("money_diff"), Palette.GOOD if bool(last.get("money_ok", true)) else Palette.BAD],
	]
	var kpi_icons := {"人口": "👥", "当日 GDP": "📈", "失业率": "💼", "基尼系数": "⚖", "物价指数": "🏷", "平均幸福度": "😊", "镇财政": "🏛", "对账": "🧾"}
	for c in cards:
		kpi.add_child(W.kpi(c[0], c[1], c[2], "", kpi_icons.get(c[0], "")))
	_content.add_child(kpi)
	FX.stagger(kpi.get_children(), 0.03)
	var labels: Array = []
	var gdp: Array = []
	var cons: Array = []
	var wages: Array = []
	var happy: Array = []
	var unemp: Array = []
	var pop: Array = []
	var treas: Array = []
	var gini: Array = []
	for s in series:
		labels.append("第%d天" % int(s.get("day", 0)))
		gdp.append(float(s.get("gdp", 0)))
		cons.append(float(s.get("consumption", 0)))
		wages.append(float(s.get("wages", 0)))
		happy.append(float(s.get("happiness", 0)))
		unemp.append(float(s.get("unemployment", 0)))
		pop.append(float(s.get("population", 0)))
		treas.append(float(s.get("treasury", 0)))
		gini.append(float(s.get("gini", 0)))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var charts := [
		["经济产出", [{"name": "GDP", "color": Palette.GOOD, "values": gdp}, {"name": "消费", "color": Palette.ACCENT, "values": cons}, {"name": "工资", "color": Palette.ACCENT_2, "values": wages}], false],
		["民生", [{"name": "幸福度", "color": Palette.LOVE, "values": happy}, {"name": "人口", "color": Palette.ACCENT, "values": pop}], false],
		["就业与分配", [{"name": "失业率", "color": Palette.WARN, "values": unemp}, {"name": "基尼", "color": Palette.ACCENT_2, "values": gini}], true],
		["镇财政", [{"name": "财政余额", "color": Palette.ACCENT, "values": treas}], false],
	]
	for c in charts:
		var card := W.card(8)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lc := Charts.LineChart.new()
		lc.title = c[0]
		lc.percent = c[2]
		lc.custom_minimum_size = Vector2(0, 200)
		lc.set_data(c[1], labels)
		card.add_child(lc)
		grid.add_child(card)
	var body := W.vbox(12)
	body.add_child(grid)
	# 财富排行 + 商家
	var row := W.hbox(12)
	var wc := W.card(8)
	wc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bc := Charts.BarChart.new()
	bc.title = "居民净资产"
	var items: Array = []
	for x in d.get("wealth", []):
		items.append({"label": x[0], "value": float(x[1]), "color": Palette.GOOD if float(x[1]) >= 0 else Palette.BAD})
	bc.set_data(items)
	wc.add_child(bc)
	row.add_child(wc)
	var bz := W.card(10)
	bz.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bv := W.vbox(4)
	bv.add_child(W.section("商家经营（近 7 日营收）"))
	var bl: Array = d.get("businesses", [])
	bl.sort_custom(func(a, b): return float(a.get("week", 0)) > float(b.get("week", 0)))
	for b in bl:
		var st := str(b.get("status", "open"))
		var tag := "" if st == "open" else " [color=#f07373](%s)[/color]" % ("已倒闭" if st == "bankrupt" else st)
		bv.add_child(W.rich("[b]%s[/b]%s  [color=#8b97a8]%s · 员工 %d[/color]\n营收 %s · 现金 %s" % [
			W.esc(str(b["name"])), tag, W.esc(str(b.get("owner", ""))), int(b.get("staff", 0)), W.fmt_money(float(b.get("week", 0))), W.fmt_money(float(b.get("cash", 0)))], true, 12))
	bz.add_child(bv)
	row.add_child(bz)
	body.add_child(row)
	# 岗位
	var jc := W.card(10)
	var jv := W.vbox(4)
	jv.add_child(W.section("岗位"))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	for j in d.get("jobs", []):
		var holder = j.get("holder")
		var txt := "%s·%s %s" % [j["place"], j["title"], ("— " + str(holder)) if holder else "（空缺 %d/天）" % int(j.get("wage", 0))]
		flow.add_child(UITheme.chip(txt, Palette.TEXT_DIM if holder else Palette.GOOD))
	jv.add_child(flow)
	jc.add_child(jv)
	body.add_child(jc)
	var llm: Dictionary = d.get("llm", {})
	body.add_child(UITheme.label("智能引擎：%s · 今日 Token %s / %s · 调用 %d 次 · 平均延迟 %d ms" % [
		"LLM" if llm.get("enabled") else "Mock（内置生成）", W.fmt_money(float(llm.get("tokens_today", 0))), W.fmt_money(float(llm.get("budget", 0))),
		int(llm.get("calls", 0)), int(llm.get("latency_ms", 0))], "DimLabel"))
	_content.add_child(W.scroll(body))


# ------------------------------------------------------------ 日报 ----
func _render_chronicle(d: Dictionary) -> void:
	W.clear(_content)
	var row := W.hbox(12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := W.vbox(10)
	var daily: Array = d.get("daily", [])
	if daily.is_empty():
		left.add_child(UITheme.label("第一期日报会在第 1 天结束时出版。", "DimLabel"))
	for item in daily:
		var c := W.card(16)
		var v := W.vbox(6)
		var t := UITheme.label(str(item.get("title", "")), "TitleLabel")
		t.add_theme_font_size_override("font_size", 19)
		v.add_child(t)
		v.add_child(W.rich(W.esc(str(item.get("body", ""))).replace("【", "[b][color=#ffd18a]【").replace("】", "】[/color][/b]"), true, 14))
		c.add_child(v)
		left.add_child(c)
	var ls := W.scroll(left)
	ls.size_flags_stretch_ratio = 1.6
	row.add_child(ls)
	var right := W.vbox(4)
	right.add_child(W.section("📜 编年史 · 大事记"))
	for h in d.get("history", []):
		right.add_child(W.rich("[color=#7fe0ec]第%d天[/color]  %s" % [int(h.get("day", 0)) + 1, W.esc(str(h.get("text", "")))], true, 13))
	var rc := W.card(12)
	rc.add_child(W.scroll(right))
	rc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(rc)
	_content.add_child(row)


# ------------------------------------------------------------ 镇圈 ----
func _render_feed(m: Dictionary) -> void:
	W.clear(_content)
	var row := W.hbox(12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := W.vbox(8)
	for p in m.get("posts", []):
		var c := W.card(12)
		var v := W.vbox(6)
		var h := W.hbox(8)
		var aid := str(p.get("author", ""))
		var look: Dictionary = State.appearance.get(aid, {})
		h.add_child(W.avatar(str(p.get("author_name", "")), Palette.hexc(look.get("top"), Palette.ACCENT), 32))
		var nv := W.vbox(0)
		var nm := UITheme.label(str(p.get("author_name", "")), "", 14)
		nm.add_theme_font_override("font", UITheme.font_bold())
		nv.add_child(nm)
		nv.add_child(UITheme.label(str(p.get("time", "")), "DimLabel"))
		h.add_child(nv)
		v.add_child(h)
		v.add_child(W.rich(W.esc(str(p.get("text", ""))), true, 15))
		v.add_child(UITheme.label("❤ %d    💬 %d" % [int(p.get("likes", 0)), (p.get("comments", []) as Array).size()], "DimLabel"))
		for cm in p.get("comments", []):
			v.add_child(W.rich("[color=#8b97a8]  └ [b]%s[/b]：%s[/color]" % [W.esc(str(cm.get("author_name", ""))), W.esc(str(cm.get("text", "")))], true, 12))
		c.add_child(v)
		left.add_child(c)
	var ls := W.scroll(left)
	ls.size_flags_stretch_ratio = 1.3
	row.add_child(ls)
	var right := W.vbox(8)
	right.add_child(W.section("📰 小镇新闻站"))
	for n in m.get("news", []):
		var c := W.card(12)
		var v := W.vbox(4)
		var t := UITheme.label(str(n.get("title", "")), "TitleLabel")
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(t)
		v.add_child(UITheme.label("%s · 记者 %s" % [n.get("time", ""), n.get("author_name", "")], "DimLabel"))
		v.add_child(W.rich(W.esc(str(n.get("body", ""))), true, 13))
		c.add_child(v)
		right.add_child(c)
	var rs := W.scroll(right)
	row.add_child(rs)
	_content.add_child(row)


# ------------------------------------------------------------ 治理 ----
func _render_gov(d: Dictionary) -> void:
	W.clear(_content)
	var body := W.vbox(12)
	var top := W.hbox(10)
	for c in [["镇长", str(d.get("mayor_name", "-")), Palette.ACCENT_2], ["支持率", "%.0f%%" % float(d.get("approval", 0)), Palette.GOOD],
			["财政", W.fmt_money(float(d.get("treasury", 0))), Palette.ACCENT], ["下届选举", "第 %d 天" % int(d.get("next_election_day", 0)), Palette.TEXT]]:
		top.add_child(W.kpi(c[0], c[1], c[2], "", {"镇长": "🎖", "支持率": "👍", "财政": "🏛", "下届选举": "🗳"}.get(c[0], "")))
	body.add_child(top)
	var camp = d.get("campaign")
	if camp is Dictionary:
		var cc := W.card(14)
		var v := W.vbox(8)
		v.add_child(W.section("🗳 镇长选举进行中 · 投票日：第 %d 天" % int(camp.get("vote_day", 0))))
		var h := W.hbox(10)
		for cand in camp.get("candidates", []):
			var c := W.card(12)
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cv := W.vbox(6)
			var look: Dictionary = State.appearance.get(str(cand["id"]), {})
			var hh := W.hbox(8)
			hh.add_child(W.avatar(str(cand["name"]), Palette.hexc(look.get("top"), Palette.ACCENT), 40))
			var nm := UITheme.label(str(cand["name"]), "TitleLabel")
			hh.add_child(nm)
			hh.add_child(UITheme.chip("已投 %d 票" % int(cand.get("votes", 0)), Palette.ACCENT_2))
			cv.add_child(hh)
			for p in cand.get("platform", []):
				cv.add_child(W.rich("📌 " + W.esc(str(p.get("title", ""))), true, 13))
			cv.add_child(W.rich("[i][color=#c9d4e2]「%s」[/color][/i]" % W.esc(str(cand.get("speech", ""))), true, 13))
			if State.player_id != "" and str(cand["id"]) != State.player_id:
				cv.add_child(W.button("投TA一票", _vote_candidate.bind(str(cand["id"])), "AccentButton"))
			c.add_child(cv)
			h.add_child(c)
		v.add_child(h)
		cc.add_child(v)
		body.add_child(cc)
	var row := W.hbox(12)
	# 政策
	var pc := W.card(12)
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pv := W.vbox(6)
	pv.add_child(W.section("现行政策"))
	for p in d.get("policies", []):
		var val := float(p.get("value", 0))
		var unit := str(p.get("unit", ""))
		var txt: String
		if unit == "%":
			txt = "%.1f%%" % (val * 100) if val < 0.01 else "%.0f%%" % (val * 100)
			if p.get("key") in ["deposit_rate", "loan_rate"]:
				txt = "%.2f‰" % (val * 1000)
		elif unit == "开关":
			txt = "开启" if val >= 1 else "关闭"
		else:
			txt = "%s %s" % [("%.2f" % val) if val < 10 else W.fmt_money(val), unit]
		pv.add_child(W.stat_row(str(p.get("name", "")), txt))
	pc.add_child(pv)
	row.add_child(pc)
	# 议案
	var ac := W.card(12)
	ac.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var av := W.vbox(6)
	av.add_child(W.section("议案"))
	var props: Array = d.get("proposals", [])
	props.reverse()
	if props.is_empty():
		av.add_child(UITheme.label("暂无议案。", "DimLabel"))
	for p in props:
		var st := str(p.get("status", ""))
		var sc: String = {"voting": "#ffd18a", "passed": "#74d98c", "rejected": "#f07373"}.get(st, "#aaaaaa")
		var sn: String = {"voting": "表决中", "passed": "已通过", "rejected": "未通过"}.get(st, st)
		av.add_child(W.rich("[color=%s][b]%s[/b][/color]  %s\n[color=#8b97a8]提案人 %s · %s[/color]" % [
			sc, sn, W.esc(str(p.get("title", ""))), W.esc(str(p.get("proposer_name", ""))), W.esc(str(p.get("result", "赞成 %d / 反对 %d" % [int(p.get("yes", 0)), int(p.get("no", 0))])))], true, 13))
		if st == "voting" and State.player_id != "":
			var vh := W.hbox(6)
			vh.add_child(W.button("👍 赞成", _vote_prop.bind(str(p["id"]), true), "TabButton"))
			vh.add_child(W.button("👎 反对", _vote_prop.bind(str(p["id"]), false), "TabButton"))
			av.add_child(vh)
	ac.add_child(av)
	row.add_child(ac)
	body.add_child(row)
	if State.player_id != "" and str(d.get("mayor", "")) != State.player_id:
		body.add_child(W.button("🎖 报名参加下一届镇长竞选", _run_for_mayor, "AccentButton"))
	var hc := W.card(12)
	var hv := W.vbox(4)
	hv.add_child(W.section("历届选举 · 政策历史"))
	for e in d.get("elections", []):
		hv.add_child(W.rich("🏆 第%d天  [b]%s[/b] 当选（%s，投票 %d 人）" % [int(e.get("day", 0)) + 1, W.esc(State.agent_name(str(e.get("winner")))), W.esc(str(e.get("summary", ""))), int(e.get("turnout", 0))], true, 13))
	for h in d.get("policy_history", []):
		hv.add_child(W.rich("📜 第%d天  %s" % [int(h.get("day", 0)) + 1, W.esc(str(h.get("title", "")))], true, 13))
	hc.add_child(hv)
	body.add_child(hc)
	_content.add_child(W.scroll(body))


# ------------------------------------------------------------ 上帝模式 ----
func _god(payload: Dictionary) -> void:
	TownClient.send_auth("god", payload, func(m):
		if m.get("type") == "god_result":
			State.toast.emit("已执行" if m.get("ok") else "执行失败：%s" % m.get("error", ""), "ok" if m.get("ok") else "error"))


func _render_god() -> void:
	var body := W.vbox(12)
	if State.auth_required and Settings.token == "":
		body.add_child(W.rich("[color=#ffd18a]服务器设置了口令（TOWN_TOKEN）。请在「设置」中填写口令后使用上帝模式。[/color]", true, 14))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	# 事件
	var ec := W.card(12)
	ec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ev := W.vbox(6)
	ev.add_child(W.section("🎲 投放事件"))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	for e in State.catalog:
		var b := W.button(str(e["name"]), _god.bind({"action": "trigger_event", "id": e["id"]}), "", str(e.get("text", "")))
		flow.add_child(b)
	flow.add_child(W.button("🎲 随机", _god.bind({"action": "random_event"}), "AccentButton"))
	ev.add_child(flow)
	var dir := CheckButton.new()
	dir.text = "AI 导演（无聊期自动投放事件）"
	dir.button_pressed = State.director
	dir.toggled.connect(_on_director_toggled)
	ev.add_child(dir)
	ec.add_child(ev)
	grid.add_child(ec)
	# 天气
	var wc := W.card(12)
	wc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var wv := W.vbox(6)
	wv.add_child(W.section("🌦 天气"))
	var wf := HFlowContainer.new()
	wf.add_theme_constant_override("h_separation", 6)
	for k in ["sunny", "cloudy", "rain", "storm", "snow", "fog"]:
		wf.add_child(W.button("%s %s" % [Palette.WEATHER_ICON[k], Palette.WEATHER_NAME[k]], _god.bind({"action": "set_weather", "kind": k, "hours": 6})))
	wv.add_child(wf)
	wv.add_child(W.section("🎉 举办节日"))
	var fh := W.hbox(6)
	var fname := LineEdit.new()
	fname.placeholder_text = "节日名称，如：星湾啤酒节"
	fname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fh.add_child(fname)
	fh.add_child(W.button("举办", func(): _god({"action": "festival", "name": fname.text, "place": "plaza"}), "AccentButton"))
	wv.add_child(fh)
	wc.add_child(wv)
	grid.add_child(wc)
	# 居民
	var ac := W.card(12)
	ac.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var av := W.vbox(6)
	av.add_child(W.section("👥 居民"))
	var ah := W.hbox(6)
	var an := LineEdit.new()
	an.placeholder_text = "姓名（可空，随机）"
	an.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ao := LineEdit.new()
	ao.placeholder_text = "职业（可空）"
	ao.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ah.add_child(an)
	ah.add_child(ao)
	ah.add_child(W.button("迁入新居民", func(): _god({"action": "add_agent", "name": an.text.strip_edges(), "occupation": ao.text.strip_edges()}), "AccentButton"))
	av.add_child(ah)
	var sel := OptionButton.new()
	var ids: Array = State.agents.keys()
	for aid in ids:
		sel.add_item(State.agent_name(aid))
	if State.selected in ids:
		sel.select(ids.find(State.selected))
	av.add_child(sel)
	var bh := HFlowContainer.new()
	bh.add_theme_constant_override("h_separation", 6)
	bh.add_theme_constant_override("v_separation", 6)
	var pick := func() -> String: return str(ids[sel.selected]) if sel.selected >= 0 and sel.selected < ids.size() else ""
	bh.add_child(W.button("💰 赠送 5000", func(): _god({"action": "give_money", "id": pick.call(), "amount": 5000})))
	bh.add_child(W.button("🚀 资助创业", func(): _god({"action": "startup", "id": pick.call(), "blueprint": "startup"})))
	bh.add_child(W.button("☕ 资助开店", func(): _god({"action": "startup", "id": pick.call(), "blueprint": "cafe2"})))
	bh.add_child(W.button("👋 送离小镇", func(): _god({"action": "remove_agent", "id": pick.call()})))
	av.add_child(bh)
	av.add_child(W.section("🔮 神谕（改变 TA 的想法）"))
	var oh := W.hbox(6)
	var ot := LineEdit.new()
	ot.placeholder_text = "例如：我想竞选镇长 / 我应该向周雨表白"
	ot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	oh.add_child(ot)
	var og := CheckBox.new()
	og.text = "作为目标"
	og.button_pressed = true
	oh.add_child(og)
	var oracle_btn := W.button("降下神谕", Callable(), "AccentButton")
	oracle_btn.pressed.connect(_on_oracle.bind(pick, ot, og))
	oh.add_child(oracle_btn)
	av.add_child(oh)
	ac.add_child(av)
	grid.add_child(ac)
	# 政策
	var pc := W.card(12)
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pv := W.vbox(6)
	pv.add_child(W.section("📜 直接修改政策参数"))
	TownClient.request("get_gov", {}, func(m):
		if not is_instance_valid(pv):
			return
		for p in m.get("data", {}).get("policies", []):
			var h := W.hbox(8)
			var l := UITheme.label(str(p["name"]), "DimLabel")
			l.custom_minimum_size = Vector2(110, 0)
			h.add_child(l)
			var s := HSlider.new()
			s.min_value = float(p["min"])
			s.max_value = float(p["max"])
			s.step = (s.max_value - s.min_value) / 100.0
			s.value = float(p["value"])
			s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var vl := UITheme.label(_fmt_policy(s.value), "", 12)
			vl.custom_minimum_size = Vector2(56, 0)
			s.value_changed.connect(func(x): vl.text = _fmt_policy(x))
			s.drag_ended.connect(func(_c): _god({"action": "set_policy", "key": p["key"], "value": s.value}))
			h.add_child(s)
			h.add_child(vl)
			pv.add_child(h))
	pc.add_child(pv)
	grid.add_child(pc)
	body.add_child(grid)
	# 存档
	var sc := W.card(12)
	var sv := W.vbox(6)
	sv.add_child(W.section("💾 存档 / 世界分叉"))
	var sh := W.hbox(6)
	var sn := LineEdit.new()
	sn.placeholder_text = "存档名（中英文、数字）"
	sn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(sn)
	sh.add_child(W.button("保存到槽位", _on_save_slot.bind(sn), "AccentButton"))
	sv.add_child(sh)
	var list := HFlowContainer.new()
	list.add_theme_constant_override("h_separation", 6)
	list.add_theme_constant_override("v_separation", 6)
	sv.add_child(list)
	TownClient.request("list_saves", {}, func(m):
		if not is_instance_valid(list):
			return
		for s in m.get("saves", []):
			var nm := str(s["name"])
			list.add_child(W.button(("📅 " if s.get("kind") == "daily" else "💾 ") + nm, _load_save.bind(nm), "", "读取该存档：世界将从这个时间点继续")))
	sc.add_child(sv)
	body.add_child(sc)
	_content.add_child(W.scroll(body))


# ------------------------------------------------------------ 设置 ----
func _render_settings() -> void:
	var body := W.vbox(12)
	var c := W.card(16)
	var v := W.vbox(10)
	v.add_child(W.section("画面"))
	var q := W.hbox(6)
	q.add_child(UITheme.label("画质档位", "DimLabel"))
	for i in 3:
		var b := W.toggle(["低（核显）", "中（推荐）", "高"][i], Settings.quality == i, _on_quality.bind(i))
		q.add_child(b)
	v.add_child(q)
	var rf := CheckButton.new()
	rf.text = "使用 Forward+ 渲染器（独显推荐，重启生效）"
	rf.button_pressed = Settings.is_forward_plus()
	rf.toggled.connect(_on_renderer)
	v.add_child(rf)
	for opt in [["show_fps", "显示 FPS"], ["show_names", "显示居民名字"], ["auto_camera", "热点事件自动运镜"], ["glass_blur", "磨砂玻璃界面（实时模糊，重启界面生效）"]]:
		var cb := CheckButton.new()
		cb.text = opt[1]
		cb.button_pressed = bool(Settings.get(opt[0]))
		cb.toggled.connect(func(on): Settings.set_value(opt[0], on))
		v.add_child(cb)
	v.add_child(W.section("声音"))
	var vh := W.hbox(8)
	vh.add_child(UITheme.label("主音量", "DimLabel"))
	var vs := HSlider.new()
	vs.min_value = 0
	vs.max_value = 1
	vs.step = 0.01
	vs.value = Settings.master_volume
	vs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vs.custom_minimum_size = Vector2(240, 0)
	vs.value_changed.connect(func(x): Settings.set_value("master_volume", x))
	vh.add_child(vs)
	v.add_child(vh)
	v.add_child(W.section("连接"))
	var sh := W.hbox(8)
	sh.add_child(UITheme.label("服务器地址", "DimLabel"))
	var su := LineEdit.new()
	su.text = Settings.server_url
	su.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(su)
	v.add_child(sh)
	var th := W.hbox(8)
	th.add_child(UITheme.label("口令", "DimLabel"))
	var tk := LineEdit.new()
	tk.text = Settings.token
	tk.secret = true
	tk.placeholder_text = "服务器未设置 TOWN_TOKEN 时留空"
	tk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(tk)
	v.add_child(th)
	var nh := W.hbox(8)
	nh.add_child(UITheme.label("访客昵称", "DimLabel"))
	var pn := LineEdit.new()
	pn.text = Settings.player_name
	pn.max_length = 12
	pn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nh.add_child(pn)
	v.add_child(nh)
	v.add_child(W.button("保存并重连", _save_conn.bind(su, tk, pn), "AccentButton"))
	v.add_child(W.section("操作"))
	v.add_child(W.rich("[color=#9fb3c8]WASD / 方向键[/color] 平移  [color=#9fb3c8]右键拖拽 / Q E[/color] 旋转  [color=#9fb3c8]滚轮[/color] 缩放  [color=#9fb3c8]左键[/color] 选中居民  [color=#9fb3c8]F[/color] 跟随  [color=#9fb3c8]空格[/color] 暂停  [color=#9fb3c8]1-7[/color] 速度  [color=#9fb3c8]Tab[/color] 下一位居民  [color=#9fb3c8]H[/color] 隐藏界面  [color=#9fb3c8]Esc[/color] 关闭面板", true, 13))
	c.add_child(v)
	body.add_child(c)
	_content.add_child(W.scroll(body))


func _on_director_toggled(on: bool) -> void:
	State.director = on
	_god({"action": "director", "enabled": on})


# ------------------------------------------------------------ 回调 ----
func _on_resp(m: Dictionary, which: String) -> void:
	if current != which:
		return
	match which:
		"stats":
			_render_stats(m.get("data", {}))
		"chronicle":
			_render_chronicle(m.get("data", {}))
		"feed":
			_render_feed(m)
		"gov":
			_render_gov(m.get("data", {}))
		"graph":
			if _graph != null and is_instance_valid(_graph):
				await get_tree().process_frame
				if _graph != null and is_instance_valid(_graph):
					_graph.set_graph(m.get("data", {}))


func _on_graph_node(id: String) -> void:
	close()
	State.select(id)
	locate.emit(id)


func _fmt_policy(x: float) -> String:
	if absf(x) < 0.01:
		return "%.4f" % x
	if absf(x) < 10:
		return "%.2f" % x
	return "%d" % int(x)


func _on_oracle(pick: Callable, ot: LineEdit, og: CheckBox) -> void:
	_god({"action": "oracle", "id": pick.call(), "text": ot.text, "as_goal": og.button_pressed})
	ot.text = ""


func _on_save_slot(sn: LineEdit) -> void:
	TownClient.send_auth("save", {"name": sn.text.strip_edges()}, _on_saved)


func _on_saved(m: Dictionary) -> void:
	if m.get("type") == "saved":
		State.toast.emit("已保存：%s" % m.get("name", ""), "ok")
	else:
		State.toast.emit(str(m.get("error", "保存失败")), "error")


func _load_save(nm: String) -> void:
	TownClient.send_auth("load", {"name": nm})
	State.toast.emit("正在读取 %s（从该时间点分叉）" % nm, "ok")


func _on_quality(_on: bool, i: int) -> void:
	Settings.set_value("quality", i)
	_load("settings")
	State.toast.emit("画质已切换", "ok")


func _on_renderer(on: bool) -> void:
	if Settings.set_renderer_forward_plus(on):
		State.toast.emit("已保存，重启客户端后生效", "ok")


func _save_conn(su: LineEdit, tk: LineEdit, pn: LineEdit) -> void:
	Settings.set_value("server_url", su.text.strip_edges())
	Settings.set_value("token", tk.text.strip_edges())
	var nm := pn.text.strip_edges()
	Settings.set_value("player_name", nm if nm != "" else "旅人")
	TownClient.reconnect()
	State.toast.emit("正在重新连接…", "ok")


# ------------------------------------------------------------ 城市 ----
const DEMAND_NAMES := {"grocery": "买菜购物", "food": "餐饮", "housing": "住房", "jobs": "工作机会", "childcare": "托育", "health": "医疗",
	"green": "绿地", "parking": "停车位", "fuel": "加油充电", "leisure": "休闲娱乐", "nightlife": "夜生活", "shopping": "逛街",
	"service": "生活服务", "education": "教育", "transit": "公交"}
const COVER_NAMES := {"healthcare": "医疗", "school": "学校", "childcare": "托育", "green": "绿地", "police": "警务", "fire": "消防", "parking": "停车", "transit": "公交"}


func _on_city(m: Dictionary) -> void:
	if current != "city":
		return
	var d: Dictionary = m.get("data", {}) if m.get("data") is Dictionary else {}
	W.clear(_content)
	var body := W.vbox(12)
	# KPI
	var kpi := W.hbox(10)
	var cyc: Dictionary = d.get("cycle", {})
	var phase_name: String = {"boom": "繁荣 📈", "recession": "衰退 📉", "normal": "平稳"}.get(str(cyc.get("phase", "normal")), "平稳")
	for c in [["城市等级", "%s（Lv.%d）" % [d.get("level_name", ""), int(d.get("level", 1))], Palette.ACCENT_2],
			["片区", str((d.get("districts", []) as Array).size()), Palette.ACCENT], ["设施", str(d.get("facility_count", 0)), Palette.GOOD],
			["空地", str(d.get("free_plots", 0)), Palette.TEXT], ["外部经济", phase_name, Palette.WARN]]:
		var cc := W.card(12)
		cc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := W.vbox(2)
		v.add_child(UITheme.label(c[0], "DimLabel"))
		v.add_child(UITheme.label(c[1], "BigLabel", 20, c[2]))
		cc.add_child(v)
		kpi.add_child(cc)
	body.add_child(kpi)
	var row := W.hbox(12)
	# 升级进度
	var pc := W.card(12)
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pv := W.vbox(6)
	pv.add_child(W.section("升级到「%s」" % d.get("next", "—") if d.get("next") else "已是最高等级"))
	var fact_names := {"population": "人口", "gdp_avg": "近两周平均 GDP", "businesses": "营业商家", "treasury": "财政", "districts": "片区数"}
	for p in d.get("progress", []):
		var need := float(p["need"])
		var have := float(p["have"])
		var bar := W.need_bar(fact_names.get(str(p["key"]), str(p["key"])), clampf(have / maxf(1, need) * 100, 0, 100))
		pv.add_child(bar)
		pv.add_child(UITheme.label("    %s / %s" % [W.fmt_money(have), W.fmt_money(need)], "DimLabel"))
	pv.add_child(W.section("公共服务覆盖"))
	var cov: Dictionary = d.get("coverage", {})
	for k in cov:
		pv.add_child(W.need_bar(COVER_NAMES.get(k, k), float(cov[k]) * 100))
	pc.add_child(pv)
	row.add_child(pc)
	# 需求表
	var dc := W.card(12)
	dc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var dv := W.vbox(6)
	dv.add_child(W.section("城市需求（正 = 缺口，负 = 过剩）"))
	var items: Array = []
	var dem: Dictionary = d.get("demand", {})
	for k in dem:
		var val := float(dem[k])
		items.append({"label": DEMAND_NAMES.get(k, k), "value": val * 100, "color": Palette.BAD if val > 0.4 else (Palette.WARN if val > 0 else Palette.GOOD)})
	var bc := Charts.BarChart.new()
	bc.title = ""
	bc.set_data(items)
	dv.add_child(bc)
	var bud: Dictionary = d.get("budget", {})
	if not bud.is_empty():
		dv.add_child(W.section("本期预算"))
		dv.add_child(W.stat_row("财政余额", W.fmt_money(float(bud.get("treasury", 0)))))
		dv.add_child(W.stat_row("保留金", W.fmt_money(float(bud.get("reserve", 0)))))
		dv.add_child(W.stat_row("可用于建设", W.fmt_money(float(bud.get("invest", 0))), Palette.GOOD))
	dc.add_child(dv)
	row.add_child(dc)
	body.add_child(row)
	var row2 := W.hbox(12)
	# 项目
	var jc := W.card(12)
	jc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var jv := W.vbox(4)
	jv.add_child(W.section("公共项目"))
	var projs: Array = d.get("projects", [])
	if projs.is_empty():
		jv.add_child(UITheme.label("暂无。镇长每周一根据需求和财政立项。", "DimLabel"))
	for p in projs:
		var st: String = {"proposed": "🗳 表决中", "approved": "✅ 已通过", "building": "🚧 施工中", "done": "🏁 已建成", "rejected": "❌ 未通过"}.get(str(p.get("status")), "")
		jv.add_child(W.rich("%s  [b]%s[/b]  [color=#8b97a8]%s 镇币[/color]" % [st, W.esc(str(p.get("name", ""))), W.fmt_money(float(p.get("cost", 0)))], true, 13))
	jc.add_child(jv)
	row2.add_child(jc)
	# 时代演进
	var tc := W.card(12)
	tc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tv := W.vbox(4)
	tv.add_child(W.section("时代演进"))
	var track_names := {"tech": "科技", "system": "制度", "culture": "文化"}
	for t in d.get("techs_all", []):
		tv.add_child(UITheme.label(("✅ " if t.get("done") else "🔒 ") + "[%s] %s" % [track_names.get(str(t.get("track")), ""), t.get("name", "")], "", 13,
			Palette.GOOD if t.get("done") else Palette.TEXT_MUTED))
	tc.add_child(tv)
	row2.add_child(tc)
	body.add_child(row2)
	# 时间线
	var lc := W.card(12)
	var lv := W.vbox(3)
	lv.add_child(W.section("城市时间线"))
	for e in d.get("timeline", []):
		lv.add_child(W.rich("[color=#7fe0ec]第%d天[/color]  %s" % [int(e.get("day", 0)), W.esc(str(e.get("text", "")))], true, 13))
	lc.add_child(lv)
	body.add_child(lc)
	_content.add_child(W.scroll(body))


func _vote_candidate(cid: String) -> void:
	TownClient.request("vote", {"candidate": cid}, _on_vote)


func _vote_prop(pid: String, yes: bool) -> void:
	TownClient.request("vote", {"proposal": pid, "yes": yes}, _on_vote)


func _run_for_mayor() -> void:
	TownClient.request("vote", {"run": true}, _on_vote)


func _on_vote(m: Dictionary) -> void:
	State.toast.emit(str(m.get("text", "完成")), "ok")
	_load(current)


