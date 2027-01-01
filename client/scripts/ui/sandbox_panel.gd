extends Control
## 微型虚拟社会 · 观察台（v21，F9）：星湾交易所行情 / 社会仪表 / 剧情投票 / 冲击实验 / 打赏榜 / 数据导出。
## 观众点数独立于镇币；带上帝口令（设置里的 token）时冲击免费。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const Charts := preload("res://scripts/ui/charts.gd")

var _panel: PanelContainer
var _body: VBoxContainer
var _viewer := ""
var _pts := 0
var _refresh_t := 0.0
var _data: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = W.modal_panel(18, 20)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -560
	_panel.offset_right = 560
	_panel.offset_top = -340
	_panel.offset_bottom = 340
	_body = W.vbox(10)
	var sc := W.scroll(_body)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(sc)
	add_child(_panel)
	visible = false
	State.server_msg.connect(_on_msg)


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F9:
		toggle()
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_ESCAPE and visible:
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	visible = not visible
	mouse_filter = Control.MOUSE_FILTER_STOP if visible else Control.MOUSE_FILTER_IGNORE
	if visible:
		if _viewer == "":
			TownClient.request("sb_join", {"name": Settings.player_name}, func(m):
				if m.get("ok", false):
					_viewer = str(m.get("viewer", ""))
					_pts = int(m.get("pts", 0)))
		_load()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_t += delta
	if _refresh_t > 5.0:
		_refresh_t = 0.0
		_load()


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) == "sb_news":
		var kind := str(m.get("kind", "info"))
		State.toast.emit(str(m.get("text", "")), "error" if kind == "bad" else "info")


func _load() -> void:
	TownClient.request("sb_state", {}, func(m):
		if m.get("data") is Dictionary:
			_data = m["data"]
			_render())


# ------------------------------------------------------------ 渲染 ----
func _render() -> void:
	W.clear(_body)
	var d := _data
	var now: Dictionary = d.get("now", {}) if d.get("now") is Dictionary else {}
	var head := W.hbox(10)
	head.add_child(UITheme.label("🏙 星湾 · 微型虚拟社会", "HeadLabel", 22))
	head.add_child(W.spacer())
	head.add_child(UITheme.chip("观众 %d" % int(d.get("viewers", 0)), Palette.ACCENT))
	head.add_child(UITheme.chip("我的点数 %d" % _pts, Palette.GOLD))
	head.add_child(W.button("✕", toggle, "TabButton"))
	_body.add_child(head)
	# 仪表
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 26)
	var unrest := float(now.get("unrest", 0))
	for r in [["星湾指数", "%.1f" % float(d.get("index", 1000)), Palette.GOLD],
			["本小时成交", "%.0f" % float(now.get("vol", 0)), Palette.TEXT],
			["基尼系数", "%.3f" % float(now.get("gini", 0)), Palette.TEXT],
			["失业率", "%.1f%%" % (float(now.get("unemp", 0)) * 100), Palette.TEXT],
			["平均幸福", "%.1f" % float(now.get("hap", 0)), Palette.GOOD],
			["群体情绪", "%+.2f" % float(now.get("mood", 0)), Palette.GOOD if float(now.get("mood", 0)) >= 0 else Palette.BAD],
			["不安指数", "%.2f" % unrest, Palette.BAD if unrest > 0.55 else (Palette.WARN if unrest > 0.4 else Palette.GOOD)]]:
		g.add_child(W.stat_row(r[0], r[1], r[2]))
	_body.add_child(g)
	# 走势
	var ser: Array = d.get("series", []) if d.get("series") is Array else []
	if ser.size() > 1:
		var ch := Charts.LineChart.new()
		ch.custom_minimum_size = Vector2(1060, 160)
		var idx := []
		var ur := []
		for s in ser:
			idx.append(float(s.get("index", 0)))
			ur.append(float(s.get("unrest", 0)) * 1000.0)
		ch.set_data([{"name": "指数", "color": Palette.GOLD, "values": idx}, {"name": "不安 ×1000", "color": Palette.BAD, "values": ur}])
		_body.add_child(ch)
	# 运动
	var mv = d.get("move")
	if mv is Dictionary:
		var box := PanelContainer.new()
		box.add_theme_stylebox_override("panel", UITheme.accent_box(Color(Palette.BAD, 0.08), Palette.BAD, 12, 12, 8))
		box.add_child(UITheme.label("✊ 进行中：%s · 领袖 %s · %d 人%s" % [str(mv.get("title", "")), str(mv.get("leader_name", "")), int(mv.get("size", 0)),
			("（政府已发放安抚补贴 %.0f）" % float(mv.get("appeased", 0))) if float(mv.get("appeased", 0)) > 0 else ""], "TitleLabel", 14, Palette.BAD))
		_body.add_child(box)
	# 行情
	_body.add_child(UITheme.label("📈 星湾交易所", "TitleLabel", 16))
	var tg := GridContainer.new()
	tg.columns = 6
	tg.add_theme_constant_override("h_separation", 18)
	for h in ["代码", "公司", "现价", "涨跌", "基本面", "老板"]:
		tg.add_child(UITheme.label(h, "DimLabel"))
	for s in d.get("stocks", []):
		var chg := float(s.get("chg", 0))
		tg.add_child(UITheme.label(str(s.get("sym", "")), "", 13, Palette.ACCENT))
		tg.add_child(UITheme.label(str(s.get("name", "")), "", 13))
		tg.add_child(UITheme.label("%.2f" % float(s.get("price", 0)), "", 13))
		tg.add_child(UITheme.label("%+.1f%%" % (chg * 100), "", 13, Palette.GOOD if chg >= 0 else Palette.BAD))
		tg.add_child(UITheme.label("%.2f" % float(s.get("fund", 0)), "MutedLabel"))
		tg.add_child(UITheme.label(str(s.get("owner", "")), "MutedLabel"))
	_body.add_child(tg)
	# 投票
	var v = d.get("vote")
	if v is Dictionary:
		_body.add_child(UITheme.label("🗳 剧情投票（到时自动执行得票最高的分支，每票 10 点）", "TitleLabel", 16))
		var vh := W.hbox(8)
		var tally: Array = v.get("tally", [0, 0, 0])
		var opts: Array = v.get("options", [])
		for i in opts.size():
			vh.add_child(W.button("%s  (%d)" % [str(opts[i].get("label", "")), int(tally[i]) if i < tally.size() else 0], _vote.bind(i), "AccentButton"))
		_body.add_child(vh)
	# 冲击
	_body.add_child(UITheme.label("⚡ 注入突发事件（每次都会生成一份实验报告）", "TitleLabel", 16))
	var sh := HFlowContainer.new()
	sh.add_theme_constant_override("h_separation", 8)
	sh.add_theme_constant_override("v_separation", 8)
	for s in d.get("shocks", []):
		sh.add_child(W.button("%s · %d 点" % [str(s.get("label", "")), int(s.get("cost", 0))], _shock.bind(str(s.get("kind", ""))), "TabButton"))
	_body.add_child(sh)
	# 实验
	_body.add_child(UITheme.label("🧪 实验记录", "TitleLabel", 16))
	var exps: Array = d.get("exps", [])
	if exps.is_empty():
		_body.add_child(UITheme.label("还没有实验。注入一次冲击试试：谁会最先恐慌？", "DimLabel"))
	for e in exps:
		var done := str(e.get("status", "")) == "done"
		var l := UITheme.label("%s  %s  %s" % [str(e.get("id", "")), str(e.get("label", "")),
			str(e.get("conclusion", "")) if done else "（观察中，24 小时后出结论）"], "", 13, Palette.TEXT if done else Palette.TEXT_MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(l)
	# 榜单 + 打赏
	var boards := W.hbox(24)
	boards.add_child(_board("🏆 昨日赢家", d.get("winners", []), true))
	boards.add_child(_board("💸 昨日输家", d.get("losers", []), true))
	boards.add_child(_board("🎁 打赏榜", d.get("tips", []), false))
	_body.add_child(boards)
	# 成交
	_body.add_child(UITheme.label("🧾 最近成交", "TitleLabel", 16))
	for t in d.get("trades", []):
		_body.add_child(UITheme.label("%s  %d 股 @ %.2f   %s → %s" % [str(t.get("sym", "")), int(t.get("q", 0)), float(t.get("px", 0)),
			str(t.get("s", "")), str(t.get("b", ""))], "MutedLabel"))
	# 导出
	var eh := W.hbox(8)
	eh.add_child(W.spacer())
	eh.add_child(UITheme.label("合成数据，匿名化，不构成投资建议", "MutedLabel"))
	eh.add_child(W.button("📤 导出数据包", _export, "AccentButton"))
	_body.add_child(eh)


func _board(title: String, items: Array, pnl: bool) -> Control:
	var v := W.vbox(4)
	v.custom_minimum_size = Vector2(330, 0)
	v.add_child(UITheme.label(title, "TitleLabel", 14, Palette.GOLD))
	if items.is_empty():
		v.add_child(UITheme.label("暂无", "DimLabel"))
	for it in items:
		var h := W.hbox(6)
		var n := UITheme.label(str(it.get("name", "")), "", 13)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(n)
		if pnl:
			var p := float(it.get("pnl", 0))
			h.add_child(UITheme.label("%+.0f" % p, "", 13, Palette.GOOD if p >= 0 else Palette.BAD))
		else:
			h.add_child(UITheme.label("%d 点" % int(it.get("pts", 0)), "", 13, Palette.GOLD))
		h.add_child(W.button("打赏 20", _tip.bind(str(it.get("id", ""))), "TabButton"))
		v.add_child(h)
	return v


# ------------------------------------------------------------ 操作 ----
func _res(m: Dictionary, ok_text: String) -> void:
	if m.get("ok", false):
		if m.has("pts"):
			_pts = int(m["pts"])
		State.toast.emit(ok_text, "ok")
		_load()
	else:
		State.toast.emit(str(m.get("error", "失败")), "error")


func _vote(i: int) -> void:
	TownClient.request("sb_vote", {"viewer": _viewer, "option": i, "points": 10}, func(m): _res(m, "已投票"))


func _shock(kind: String) -> void:
	# 带口令（上帝）免费；否则扣观众点数
	TownClient.send_auth("sb_shock", {"viewer": _viewer, "kind": kind}, func(m): _res(m, "冲击已注入，实验开始记录"))


func _tip(aid: String) -> void:
	TownClient.request("sb_tip", {"viewer": _viewer, "agent": aid, "points": 20}, func(m): _res(m, "打赏成功"))


func _export() -> void:
	TownClient.request("sb_export", {"write": true}, func(m):
		_res(m, "已导出：%s" % str(m.get("path", ""))))


