extends RefCounted
## v82 人生经营 · 「我的事业」页组件（设计 §5.5 / §5.6，TODOLIST C6）。
##   从 life_panels_v82.gd 拆出（避免主面板超过 800 行）。负责：
##     - 店铺卡片列表（名称/等级/状态/今日/本周/现金/员工）+ 升级 + 调价（HSlider 0.7~cap）
##     - 开新店流程：选地块 → 选类型 → 起名 → 确认费用 → venture_start
##   异步请求以 `_tab()` 校验仍停留在事业页、`holder` 仍是面板当前 `_holder` 双保险，避免串页。

const W := preload("res://scripts/ui/widgets.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Palette := preload("res://scripts/core/palette.gd")

var _panel: Node            # LifePanelsV82（用于 _tab / _holder 校验）
var _holder: VBoxContainer
var _plots: Array = []
var _catalog: Array = []
var _sel_plot := ""
var _sel_venture := ""
var _name_edit: LineEdit


## 面板切到事业页时调用：建界面并加载数据
func build(panel: Node, holder: VBoxContainer) -> void:
	_panel = panel
	_holder = holder
	_sel_plot = ""
	_sel_venture = ""
	_load_ventures()


## 当前是否仍停留在事业页（面板提供 tab() 公开方法）
func _tab() -> String:
	if _panel == null or not _panel.has_method("tab"):
		return ""
	return str(_panel.call("tab"))


func _holder_ok() -> bool:
	return _holder != null and is_instance_valid(_holder) \
		and _panel != null and _panel.get("_holder") == _holder


# ================================================================ 店铺列表 ====
func _load_ventures() -> void:
	if not _holder_ok():
		return
	W.clear(_holder)
	if not TownClient.is_open:
		_holder.add_child(UITheme.label("未连接到服务器。", "DimLabel"))
		return
	var want := _tab()
	TownClient.request("get_view", {"system": "venture", "name": "ventures"}, func(m):
		if _tab() != want or not _holder_ok():
			return
		var data = m.get("data")
		if not (data is Dictionary):
			return
		_render_ventures(data))


func _render_ventures(data: Dictionary) -> void:
	if not _holder_ok():
		return
	W.clear(_holder)
	_holder.add_child(W.section("我的店铺", Palette.ACCENT))
	var shops: Array = data.get("shops", [])
	if shops.is_empty():
		_holder.add_child(UITheme.label("你还没有店铺，下面挑一块空地开一家吧。", "DimLabel", 13, Palette.TEXT_MUTED))
	else:
		for s in shops:
			if s is Dictionary:
				_holder.add_child(_shop_card(s))
	_holder.add_child(W.divider())
	_holder.add_child(W.button("＋ 开一家新店", _start_new_store))


func _shop_card(s: Dictionary) -> Control:
	var bid := str(s.get("bid", ""))
	var nm := str(s.get("name", ""))
	var lvl := int(s.get("level", 1))
	var status := str(s.get("status", ""))
	var mult := float(s.get("mult", 1.0))
	var cap := float(s.get("cap", 1.0))
	var v := W.vbox(6)
	var head := W.hbox(8)
	head.add_child(UITheme.label("%s  Lv.%d" % [nm, lvl], "HeadLabel", 16, Palette.GOLD))
	head.add_child(W.spacer())
	head.add_child(UITheme.label(_status_text(status, bool(s.get("activated", false))), "MutedLabel", 12, Palette.TEXT_DIM))
	v.add_child(head)
	v.add_child(UITheme.label("今日 %s · 本周 %s · 现金 %s · 员工 %d 人" % [
		W.fmt_money(float(s.get("today", 0.0))), W.fmt_money(float(s.get("week", 0.0))),
		W.fmt_money(float(s.get("cash", 0.0))), int(s.get("staff", 0))], "DimLabel", 13, Palette.TEXT_DIM))
	if status == "construction":
		v.add_child(UITheme.label("（建造中，竣工后自动开业）", "MutedLabel", 12, Palette.TEXT_MUTED))
	else:
		v.add_child(_price_row(bid, mult, cap))
	var btns := W.hbox(8)
	btns.add_child(W.button("⬆ 升级", _do_upgrade.bind(bid), "AccentButton"))
	v.add_child(btns)
	var card := W.card(12)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(v)
	return card


func _status_text(status: String, activated: bool) -> String:
	match status:
		"construction":
			return "🚧 建造中"
		"open":
			return "🟢 营业中"
		_:
			if activated:
				return "已开业"
			return status if status != "" else "—"


## 调价：HSlider 0.7 ~ cap
func _price_row(bid: String, mult: float, cap: float) -> Control:
	var row := W.hbox(8)
	row.add_child(UITheme.label("定价倍率", "DimLabel", 13, Palette.TEXT_DIM))
	var sl := HSlider.new()
	sl.min_value = 0.7
	sl.max_value = maxf(0.7, cap)
	sl.step = 0.05
	sl.value = clampf(mult, 0.7, maxf(0.7, cap))
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.custom_minimum_size = Vector2(160, 0)
	row.add_child(sl)
	var val := UITheme.label("×%.2f" % sl.value, "NumLabel", 13, Palette.TEXT)
	val.custom_minimum_size = Vector2(56, 0)
	sl.value_changed.connect(func(v: float): val.text = "×%.2f" % v)
	row.add_child(val)
	row.add_child(W.button("应用", _do_price.bind(bid, sl), "AccentButton"))
	return row


# ================================================================ 开新店 ====
func _start_new_store() -> void:
	if not TownClient.is_open:
		return
	var want := _tab()
	# v82：plots / catalog 由 command venture_plots 提供
	TownClient.request("venture_plots", {}, func(m):
		if _tab() != want or not _holder_ok():
			return
		if not (m is Dictionary) or not bool(m.get("ok", false)):
			if m is Dictionary:
				State.toast.emit(str(m.get("error", "获取地块失败")), "info")
			return
		_plots = (m.get("plots", []) as Array)
		_catalog = (m.get("catalog", []) as Array)
		_sel_plot = ""
		_sel_venture = ""
		_render_new_store())


func _render_new_store() -> void:
	if not _holder_ok():
		return
	W.clear(_holder)
	_holder.add_child(W.section("开一家新店", Palette.GOLD, "① 选地块"))
	if _plots.is_empty():
		_holder.add_child(UITheme.label("城里暂时没有可建的空地。", "DimLabel", 13, Palette.TEXT_MUTED))
	else:
		for p in _plots:
			if p is Dictionary:
				_holder.add_child(_plot_row(p))
	_holder.add_child(UITheme.label("② 选店铺类型", "CapsLabel"))
	for c in _catalog:
		if c is Dictionary:
			_holder.add_child(_catalog_row(c))
	_holder.add_child(UITheme.label("③ 起个店名（2~10 字）", "CapsLabel"))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "例如：星湾咖啡"
	_name_edit.text = _sel_name()
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_holder.add_child(_name_edit)
	_holder.add_child(_confirm_bar())


func _sel_name() -> String:
	return _name_edit.text if (_name_edit != null and is_instance_valid(_name_edit)) else ""


func _plot_row(p: Dictionary) -> Control:
	var pid := str(p.get("id", ""))
	var sel := pid == _sel_plot
	var row := W.hbox(8)
	row.add_child(UITheme.label("%s(%s)  地块 %s" % ["◉" if sel else "○", str(p.get("id", "")),
		"%.0f,%.0f" % [float(p.get("x", 0.0)), float(p.get("z", 0.0))]], "", 13,
		Palette.ACCENT if sel else Palette.TEXT))
	row.add_child(W.spacer())
	row.add_child(UITheme.label("%d×%d" % [int(float(p.get("w", 0))), int(float(p.get("d", 0)))], "MutedLabel", 12, Palette.TEXT_MUTED))
	row.add_child(W.button("选它", _sel_plot_row.bind(pid)))
	var card := W.card(6)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(row)
	return card


func _catalog_row(c: Dictionary) -> Control:
	var vid := str(c.get("id", ""))
	var sel := vid == _sel_venture
	var cost := int(c.get("cost", 0))
	var row := W.hbox(8)
	row.add_child(UITheme.label("%s %s  %d 镇币 · %d 天" % ["◉" if sel else "○", str(c.get("name", "")),
		cost, int(c.get("days", 0))], "", 13, Palette.ACCENT if sel else Palette.TEXT))
	row.add_child(W.spacer())
	row.add_child(UITheme.label("首付约 %d" % int(cost * 0.3), "MutedLabel", 12, Palette.TEXT_MUTED))
	row.add_child(W.button("选它", _sel_venture_row.bind(vid)))
	var card := W.card(6)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(row)
	return card


func _confirm_bar() -> Control:
	var row := W.hbox(8)
	row.add_child(W.button("返回", _back_to_list))
	row.add_child(W.spacer())
	var cost := 0
	for c in _catalog:
		if c is Dictionary and str(c.get("id", "")) == _sel_venture:
			cost = int(c.get("cost", 0))
			break
	row.add_child(UITheme.label("总价 %s" % W.fmt_money(float(cost)), "NumLabel", 13, Palette.GOLD))
	var btn := W.button("✅ 确认开店", _submit_store, "AccentButton")
	btn.disabled = _sel_plot == "" or _sel_venture == ""
	row.add_child(btn)
	return row


func _sel_plot_row(pid: String) -> void:
	_sel_plot = pid
	_render_new_store()


func _sel_venture_row(vid: String) -> void:
	_sel_venture = vid
	_render_new_store()


func _back_to_list() -> void:
	_load_ventures()


func _submit_store() -> void:
	if not TownClient.is_open:
		return
	var nm := _sel_name()
	var want := _tab()
	TownClient.request("venture_start", {"plot": _sel_plot, "venture": _sel_venture, "name": nm}, func(m):
		if not (m is Dictionary):
			return
		if bool(m.get("ok", false)):
			State.toast.emit(str(m.get("text", "开工了")), "ok")
			if _tab() == want:
				_load_ventures()
		else:
			State.toast.emit(str(m.get("error", "开不了店")), "info")
			if _tab() == want and _holder_ok():
				_render_new_store())


# ================================================================ 升级 / 调价 ====
func _do_upgrade(bid: String) -> void:
	if not TownClient.is_open:
		return
	var want := _tab()
	TownClient.request("venture_upgrade", {"target": bid}, func(m):
		if not (m is Dictionary):
			return
		if bool(m.get("ok", false)):
			State.toast.emit(str(m.get("text", "升级完成")), "ok")
		else:
			State.toast.emit(str(m.get("error", "升级失败")), "info")
		if _tab() == want:
			_load_ventures())


func _do_price(bid: String, sl: HSlider) -> void:
	if not TownClient.is_open or sl == null or not is_instance_valid(sl):
		return
	var m := float(sl.value)
	var want := _tab()
	TownClient.request("venture_price", {"target": bid, "mult": m}, func(r):
		if not (r is Dictionary):
			return
		if bool(r.get("ok", false)):
			State.toast.emit(str(r.get("text", "已调价")), "ok")
		else:
			State.toast.emit(str(r.get("error", "调价失败")), "info")
		if _tab() == want:
			_load_ventures())
