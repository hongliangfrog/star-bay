extends CanvasLayer
## v82 人生经营面板（设计 §5.6）：一个 CanvasLayer，内含 4 个页签（钱包 / 零工 / 我的家 / 我的事业）。
##   快捷键：设计写 K，但 K 已被 v17 滑板占用（life_mode.gd L436）、L 被任务日志占用（L501）、
##   H/Y/N/Z/X/V/U 均已占用，改用唯一空闲字母键 **M**（已在 TODOLIST C3 行写明）。
##   C3 只实现「钱包页 + 4 页签骨架」；零工页由 C4、我的家页由 C5、我的事业页由 C6 填充。
##   挂载（EXTRA_SYSTEMS 注册 + setup 自加 HUD 层）留待 C7；本页用现有 widgets/ui_theme API 构建
##   （设计 §5.6 说按 §6 布局规范，但 §6 令牌 FS/SP/SAFE 由 D1 才落地，按“以现有代码为准”适配）。

const W := preload("res://scripts/ui/widgets.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")   # v82（C11）：语义色
const DeepChatG := preload("res://scripts/ui/deep_chat.gd")    # v82（C13）：深聊打开时本面板按键不响应
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Palette := preload("res://scripts/core/palette.gd")
const HomeSlots := preload("res://scripts/interior/home_slots.gd")   # v82：我的家页槽位上限/坐标（C5）
const VenturePage := preload("res://scripts/ui/life_panels_v82_venture.gd")   # v82：事业页拆出组件（C6）

## 页签定义：[key, 文案]
const TABS := [["wallet", "💰 钱包"], ["gig", "🛠 零工"], ["home", "🏠 我的家"], ["venture", "🏪 我的事业"]]
const MIN_PER_DAY := 1440.0    # v82：与服务器 clock.MIN_PER_DAY 对齐，用于流水时间显示

var main: Node
var _root: Control                 # 全屏遮罩（含模态卡片）
var _title: Label
var _hint: Label
var _tabs: HBoxContainer
var _holder: VBoxContainer         # 当前页签内容容器
var _tab := "wallet"               # 当前页签 key
var _open := false
var _picking_slot := -1            # v82：我的家页正在选放置目标槽位（-1 = 未选）
var _shop: Array = []              # v82：home_shop_list 缓存（家具名/价格/已拥有）
var _venture                       # v82：事业页组件实例（异步回调期间需保持存活）


# ================================================================ 生命周期 ====
func setup(m: Node) -> void:
	main = m
	name = "LifePanelsV82"      # v82：EXTRA_SYSTEMS 约定在 setup 内自命名
	layer = 8                   # v82：与章节卡(9)/暂停(高) 略低，普通 HUD 之上
	_build_shell()
	_root.visible = false


func _build_shell() -> void:
	# v82：全屏半透明遮罩，挡住下层鼠标（键盘仍由本节点 _unhandled_input 处理）
	_root = ColorRect.new()
	(_root as ColorRect).color = ArtStyle.sw("deep_navy", 0.72)   # v82（C11）：原硬编码 (0.02,0.03,0.06,0.72)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	var card := W.modal_panel(18, 20)
	card.custom_minimum_size = Vector2(760, 560)
	center.add_child(card)

	var col := W.vbox(12)
	card.add_child(col)

	# 标题行
	var head := W.hbox(10)
	_title = UITheme.label("人生经营", "HeadLabel", 22, Palette.GOLD)
	head.add_child(_title)
	head.add_child(W.spacer())
	head.add_child(W.button("关闭 ✕", close))   # v82：原引用不存在的 _on_close（运行时 Parse Error），改连 close()
	col.add_child(head)

	# 页签行
	_tabs = W.hbox(8)
	col.add_child(_tabs)
	for t in TABS:
		var key := str(t[0])
		var btn := W.button(str(t[1]), _select_tab.bind(key), "TabButton")
		btn.toggle_mode = true   # v82：借 toggle 视觉表现当前页签（单选由 _select_tab 统一管理）
		btn.set_meta("tab", key)
		_tabs.add_child(btn)

	col.add_child(W.divider())

	# 内容滚动区
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	_holder = W.vbox(10)
	_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_holder)

	# 底部快捷键提示
	_hint = UITheme.label("M 关闭", "DimLabel", 12, Palette.TEXT_MUTED)
	col.add_child(_hint)


# ================================================================ 输入 ====
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = (event as InputEventKey).keycode
	# v82（C13）：深聊窗口打开时，M / Esc 等交给 life_mode 全局守卫（Esc 优先关深聊），本面板不响应
	if DeepChatG.is_open():
		return
	# v82：M 开关面板（K 被滑板占用，见文件头说明）
	if k == KEY_M:
		toggle()
		get_viewport().set_input_as_handled()
		return
	# v82：面板打开时 Esc 关闭（其余按键交回游戏逻辑）
	if _open and k == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


# ================================================================ 开关 / 页签 ====
func toggle() -> void:
	if _open:
		close()
	else:
		open(_tab)


## 打开面板并切到指定页签（C4 的 open_panel=="gig" 分发会调用 open_tab("gig")）
func open(tab: String = "wallet") -> void:
	_root.visible = true
	_open = true
	_select_tab(tab)


func close() -> void:
	_root.visible = false
	_open = false


func open_tab(tab: String) -> void:
	open(tab)


## v82：对外暴露当前页签 key（事业页组件异步回调用它校验未串页）
func tab() -> String:
	return _tab


func _build_venture() -> void:
	# v82：事业页拆到 life_panels_v82_venture.gd（避免本文件超 800 行），面板只负责委托
	_holder.add_child(UITheme.label("加载中……", "DimLabel"))
	_venture = VenturePage.new()
	_venture.build(self, _holder)


func _select_tab(tab: String) -> void:
	_tab = tab
	# v82：高亮当前页签按钮
	for c in _tabs.get_children():
		var b := c as Button
		if b == null:
			continue
		b.button_pressed = (str(b.get_meta("tab", "")) == tab)
	_match_title(tab)
	_render_tab(tab)


func _match_title(tab: String) -> void:
	match tab:
		"wallet":
			_title.text = "💰 我的钱包"
		"gig":
			_title.text = "🛠 打零工"
		"home":
			_title.text = "🏠 我的家"
		"venture":
			_title.text = "🏪 我的事业"


func _render_tab(tab: String) -> void:
	W.clear(_holder)
	if tab != "venture":
		_venture = null   # v82：离开事业页时释放其回调（异步回调会因 holder 不匹配而丢弃）
	match tab:
		"wallet":
			_build_wallet()
		"gig":
			_build_gig()
		"home":
			_build_home()
		"venture":
			_build_venture()


# ================================================================ 钱包页 ====
func _build_wallet() -> void:
	# v82：先放占位，再异步拉 view("wallet")
	_holder.add_child(UITheme.label("加载中……", "DimLabel"))
	_load_wallet()


func _load_wallet() -> void:
	if not TownClient.is_open:
		W.clear(_holder)
		_holder.add_child(UITheme.label("未连接到服务器。", "DimLabel"))
		return
	var want := _tab     # v82：回调时校验仍停留在请求发起时的页签，避免串页
	TownClient.request("get_view", {"system": "wallet", "name": "wallet"}, func(m):
		if not _open or _tab != want:
			return
		var data = m.get("data")
		if not (data is Dictionary):
			return
		_render_wallet(data))


func _render_wallet(data: Dictionary) -> void:
	W.clear(_holder)
	var money := float(data.get("money", 0.0))
	var deposit := float(data.get("deposit", 0.0))
	var loan := float(data.get("loan", 0.0))
	var income := float(data.get("income_today", 0.0))
	var spend := float(data.get("spend_today", 0.0))

	# 三个 KPI 卡：余额 / 存款 / 贷款
	var kpi := W.hbox(10)
	kpi.add_child(W.kpi("现金余额", W.fmt_money(money), Palette.GOLD, "可用于日常开销", "💵"))
	kpi.add_child(W.kpi("存款", W.fmt_money(deposit), Palette.ACCENT, "银行里的钱", "🏦"))
	kpi.add_child(W.kpi("贷款", W.fmt_money(loan), Palette.BAD, "欠银行的钱", "📄"))
	_holder.add_child(kpi)

	# 今日收支
	var dail := W.hbox(10)
	var today := W.card(12)
	today.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tv := W.vbox(4)
	tv.add_child(UITheme.label("今日收支", "CapsLabel"))
	var th := W.hbox(16)
	th.add_child(_money_lbl("收入 +%s" % W.fmt_money(income), Palette.GOOD))
	th.add_child(_money_lbl("支出 -%s" % W.fmt_money(spend), Palette.BAD))
	tv.add_child(th)
	today.add_child(tv)
	dail.add_child(today)
	var net := W.card(12)
	var nv := W.vbox(4)
	nv.add_child(UITheme.label("今日净收支", "CapsLabel"))
	var delta := income - spend
	nv.add_child(_money_lbl("%s%s" % ["+" if delta >= 0 else "-", W.fmt_money(absf(delta))],
		Palette.GOOD if delta >= 0 else Palette.BAD))
	net.add_child(nv)
	net.custom_minimum_size = Vector2(160, 0)
	dail.add_child(net)
	_holder.add_child(dail)

	# 流水列表
	_holder.add_child(W.section("交易流水", Palette.ACCENT, "最近 %d 笔" % int((data.get("ledger", []) as Array).size())))
	var led: Array = data.get("ledger", [])
	if led.is_empty():
		_holder.add_child(UITheme.label("暂无交易记录。", "DimLabel", 13, Palette.TEXT_MUTED))
		return
	# 倒序：最新在上
	for i in range(led.size() - 1, -1, -1):
		var e = led[i]
		if not (e is Dictionary):
			continue
		_holder.add_child(_ledger_row(e))


## 单条流水：时间 · 备注 · 金额(红绿) · 余额
func _ledger_row(e: Dictionary) -> Control:
	var row := W.hbox(10)
	var t := float(e.get("t", 0.0))
	var delta := float(e.get("delta", 0.0))
	var memo := str(e.get("memo", ""))
	var balance := float(e.get("balance", 0.0))

	var time := UITheme.label(_fmt_time(t), "NumLabel", 12, Palette.TEXT_MUTED)
	time.custom_minimum_size = Vector2(96, 0)
	row.add_child(time)

	var ml := UITheme.label(memo if memo != "" else "—", "", 13, Palette.TEXT)
	ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ml.clip_text = true
	ml.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ml.tooltip_text = memo
	row.add_child(ml)

	var dl := UITheme.label("%s%s" % ["+" if delta >= 0 else "-", W.fmt_money(absf(delta))], "NumLabel", 13,
		Palette.GOOD if delta >= 0 else Palette.BAD)
	dl.custom_minimum_size = Vector2(110, 0)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(dl)

	var bl := UITheme.label("=%s" % W.fmt_money(balance), "NumLabel", 12, Palette.TEXT_DIM)
	bl.custom_minimum_size = Vector2(110, 0)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(bl)

	var wrap := W.card(6)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(row)
	return wrap


func _money_lbl(text: String, color: Color) -> Label:
	var l := UITheme.label(text, "NumLabel", 16, color)
	return l


# ================================================================ 零工页 ====
func _build_gig() -> void:
	# v82：先放占位，再按当前建筑拉 command("gig_list")
	_holder.add_child(UITheme.label("加载中……", "DimLabel"))
	_load_gigs()


func _current_bid() -> String:
	# v82：当前建筑 = 主人公 place（服务器 interact / player_pos 都会写 place 为建筑 id）
	if State.player_id == "" or not State.agents.has(State.player_id):
		return ""
	var a: Dictionary = State.agents[State.player_id]
	var place := str(a.get("place", ""))
	if place != "" and State.buildings.has(place):
		return place
	return ""


func _load_gigs() -> void:
	W.clear(_holder)
	if not TownClient.is_open:
		_holder.add_child(UITheme.label("未连接到服务器。", "DimLabel"))
		return
	var bid := _current_bid()
	if bid == "":
		_holder.add_child(UITheme.label("请先走近或进入一栋楼，再来打零工。", "DimLabel", 14, Palette.TEXT_DIM))
		return
	var want := _tab     # v82：回调时校验仍停留在零工页
	TownClient.request("gig_list", {"target": bid}, func(m):
		if not _open or _tab != want:
			return
		if not (m is Dictionary):
			return
		_render_gigs(m))


func _render_gigs(m: Dictionary) -> void:
	W.clear(_holder)
	if not bool(m.get("ok", false)):
		var err := str(m.get("error", "暂时接不到零工"))
		_holder.add_child(UITheme.label(err, "DimLabel", 14, Palette.BAD))
		return
	var bid := _current_bid()
	var building := str(m.get("building", ""))
	_holder.add_child(W.section("在「%s」可接的零工" % building, Palette.ACCENT))
	var gigs: Array = m.get("gigs", [])
	if gigs.is_empty():
		_holder.add_child(UITheme.label("这里现在没有合适的零工（换个时段或去别的建筑试试）。",
			"DimLabel", 13, Palette.TEXT_MUTED))
		return
	for g in gigs:
		if not (g is Dictionary):
			continue
		_holder.add_child(_gig_card(bid, g))


func _gig_card(bid: String, g: Dictionary) -> Control:
	var gid := str(g.get("id", ""))
	var icon := str(g.get("icon", "🧰"))
	var gname := str(g.get("name", ""))
	var pmin := int(g.get("pay_min", 0))
	var pmax := int(g.get("pay_max", 0))
	var mins := int(g.get("minutes", 0))
	var need := int(g.get("need_energy", 0))
	var left := int(g.get("left", 0))

	var row := W.hbox(10)
	var info := W.vbox(2)
	info.add_child(UITheme.label("%s %s" % [icon, gname], "HeadLabel", 16, Palette.TEXT))
	info.add_child(UITheme.label("报酬 %d~%d · 耗时 %d 分钟 · 体力 -%d · 今日剩余 %d"
		% [pmin, pmax, mins, need, left], "DimLabel", 12, Palette.TEXT_DIM))
	row.add_child(info)
	row.add_child(W.spacer())
	var btn := W.button("开工 💪", _do_gig.bind(bid, gid), "AccentButton")
	btn.custom_minimum_size = Vector2(100, 40)
	row.add_child(btn)

	var card := W.card(12)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(row)
	return card


func _do_gig(bid: String, gid: String) -> void:
	if not TownClient.is_open:
		return
	# v82：开工后服务器会 fast_forward（时间跳变），完成后刷新列表
	TownClient.request("gig_do", {"target": bid, "gig": gid}, func(m):
		if not (m is Dictionary):
			return
		var text := str(m.get("text", m.get("error", "")))
		if bool(m.get("ok", false)):
			State.toast.emit(text, "ok")
		else:
			State.toast.emit(text if text != "" else "零工没做成", "info")
		if _open and _tab == "gig":
			_load_gigs())


# ================================================================ 我的家页 ====
func _build_home() -> void:
	# v82：先拉 home_shop_list（拿家具名/价格），再拉 view("home") 渲染网格
	_picking_slot = -1
	_holder.add_child(UITheme.label("加载中……", "DimLabel"))
	_load_home()


func _load_home() -> void:
	W.clear(_holder)
	if not TownClient.is_open:
		_holder.add_child(UITheme.label("未连接到服务器。", "DimLabel"))
		return
	var want := _tab
	TownClient.request("home_shop_list", {}, func(m):
		if not _open or _tab != want:
			return
		if m is Dictionary and bool(m.get("ok", false)):
			_shop = (m.get("furniture", []) as Array)
		_view_home())


func _view_home() -> void:
	if not TownClient.is_open:
		return
	var want := _tab
	TownClient.request("get_view", {"system": "homestead", "name": "home"}, func(m):
		if not _open or _tab != want:
			return
		var data = m.get("data")
		if not (data is Dictionary):
			return
		_render_home(data))


func _render_home(data: Dictionary) -> void:
	W.clear(_holder)
	var home := str(data.get("home", ""))
	var kind := str(data.get("kind", ""))
	var comfort := float(data.get("comfort", 0.0))
	var slots: Array = data.get("slots", [])
	var owned: Array = data.get("owned", [])
	if home == "":
		_holder.add_child(W.section("还没有自己的家", Palette.BAD))
		_holder.add_child(UITheme.label("去公寓租房或买一栋房子后，就能在这里摆放家具。", "DimLabel", 14, Palette.TEXT_DIM))
	else:
		var limit := HomeSlots.limit(kind)
		_holder.add_child(W.section("我的家（%s）" % kind, Palette.ACCENT,
			"舒适度 %d · 已摆 %d / %d" % [int(comfort), slots.size(), limit]))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for i in range(limit):
			grid.add_child(_slot_cell(i, _slot_at(slots, i)))
		_holder.add_child(grid)
		if _picking_slot >= 0:
			_holder.add_child(_place_picker(_picking_slot, slots, owned))
	_holder.add_child(W.divider())
	_holder.add_child(_store_nav())
	_holder.add_child(W.section("家具店 · 购买", Palette.GOLD))
	if _shop.is_empty():
		_holder.add_child(UITheme.label("暂无家具目录。", "DimLabel", 13, Palette.TEXT_MUTED))
	for f in _shop:
		if f is Dictionary:
			_holder.add_child(_shop_row(f))


func _slot_at(slots: Array, idx: int) -> Dictionary:
	for s in slots:
		if s is Dictionary and int(s.get("index", -1)) == idx:
			return s
	return {}


func _slot_cell(idx: int, placed: Dictionary) -> Control:
	var cell := W.card(10)
	cell.custom_minimum_size = Vector2(196, 74)
	var v := W.vbox(4)
	if placed.is_empty():
		v.add_child(UITheme.label("槽位 %d · 空" % idx, "DimLabel", 13, Palette.TEXT_MUTED))
		v.add_child(W.button("放置 🪑", _pick_slot.bind(idx), "AccentButton"))
	else:
		v.add_child(UITheme.label("槽位 %d · %s" % [idx, str(placed.get("name", ""))], "", 14, Palette.TEXT))
		v.add_child(W.button("收起", _do_remove.bind(idx)))
	cell.add_child(v)
	return cell


func _pick_slot(idx: int) -> void:
	_picking_slot = idx
	_view_home()


func _cancel_pick() -> void:
	_picking_slot = -1
	_view_home()


func _place_picker(slot: int, slots: Array, owned: Array) -> Control:
	# v82：可用 = 已拥有数量 - 已摆放数量（支持同一件多个）
	var placed := {}
	for s in slots:
		if s is Dictionary:
			var pit := str(s.get("item", ""))
			placed[pit] = int(placed.get(pit, 0)) + 1
	var avail := {}
	for it in owned:
		var iid := str(it)
		avail[iid] = int(avail.get(iid, 0)) + 1
	for pid in placed:
		avail[pid] = int(avail.get(pid, 0)) - int(placed[pid])
	var box := W.card(12)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := W.vbox(6)
	var head := W.hbox(6)
	head.add_child(UITheme.label("选一件放到槽位 %d：" % slot, "CapsLabel"))
	head.add_child(W.spacer())
	head.add_child(W.button("取消", _cancel_pick))
	v.add_child(head)
	var any := false
	for iid in avail:
		if int(avail[iid]) > 0:
			any = true
			v.add_child(_place_item_row(slot, str(iid), int(avail[iid])))
	if not any:
		v.add_child(UITheme.label("没有可摆放的家具（先去下面购买）。", "DimLabel", 13, Palette.TEXT_MUTED))
	box.add_child(v)
	return box


func _place_item_row(slot: int, iid: String, n: int) -> Control:
	var row := W.hbox(8)
	row.add_child(UITheme.label("%s ×%d" % [_furniture_name(iid), n], "", 14, Palette.TEXT))
	row.add_child(W.spacer())
	row.add_child(W.button("放这里", _do_place.bind(slot, iid), "AccentButton"))
	return row


func _furniture_name(iid: String) -> String:
	for f in _shop:
		if f is Dictionary and str(f.get("id", "")) == iid:
			return str(f.get("name", iid))
	return iid


func _shop_row(f: Dictionary) -> Control:
	var fid := str(f.get("id", ""))
	var nm := str(f.get("name", ""))
	var price := int(f.get("price", 0))
	var cf := int(f.get("comfort", 0))
	var isowned := bool(f.get("owned", false))
	var row := W.hbox(8)
	row.add_child(UITheme.label("%s  舒适度+%d" % [nm, cf], "", 14, Palette.TEXT))
	row.add_child(W.spacer())
	if isowned:
		row.add_child(UITheme.label("已拥有", "MutedLabel", 13, Palette.TEXT_MUTED))
	else:
		row.add_child(W.button("买 💰%d" % price, _do_buy.bind(fid), "AccentButton"))
	var card := W.card(8)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(row)
	return card


func _do_buy(fid: String) -> void:
	if not TownClient.is_open:
		return
	TownClient.request("home_buy", {"item": fid}, func(m):
		if not (m is Dictionary):
			return
		if bool(m.get("ok", false)):
			State.toast.emit(str(m.get("text", "买下了")), "ok")
		else:
			State.toast.emit(str(m.get("error", "买不了")), "info")
		if _open and _tab == "home":
			_load_home())


func _do_place(slot: int, iid: String) -> void:
	if not TownClient.is_open:
		return
	TownClient.request("home_place", {"slot": slot, "item": iid}, func(m):
		if not (m is Dictionary):
			return
		if bool(m.get("ok", false)):
			State.toast.emit(str(m.get("text", "放好了")), "ok")
			_picking_slot = -1
		else:
			State.toast.emit(str(m.get("error", "放不了")), "info")
		if _open and _tab == "home":
			_view_home())


func _do_remove(slot: int) -> void:
	if not TownClient.is_open:
		return
	TownClient.request("home_remove", {"slot": slot}, func(m):
		if not (m is Dictionary):
			return
		if bool(m.get("ok", false)):
			State.toast.emit(str(m.get("text", "收起来了")), "ok")
		else:
			State.toast.emit(str(m.get("error", "收不了")), "info")
		if _open and _tab == "home":
			_view_home())


# ------------------------------------------------------------ 去家具店导航 ----
func _find_store() -> Dictionary:
	# v82：找一家 kind == furniture_store 的建筑（B5 在 town.yaml 放的星湾家居馆）
	for bid in State.buildings:
		var b: Dictionary = State.buildings[bid]
		if str(b.get("kind", "")) == "furniture_store":
			return {"name": str(b.get("name", "家具店")),
				"pos": Vector3(float(b.get("x", 0.0)), 0.0, float(b.get("z", 0.0)))}
	return {}


func _store_nav() -> Control:
	var st := _find_store()
	var h := W.hbox(8)
	if st.is_empty():
		h.add_child(UITheme.label("（城里没找到家具店）", "MutedLabel", 13, Palette.TEXT_MUTED))
		return h
	h.add_child(UITheme.label("买更多家具：", "DimLabel", 13, Palette.TEXT_DIM))
	h.add_child(W.button("🛋 去「%s」" % str(st["name"]), _go_store.bind(st["pos"] as Vector3)))
	return h


func _go_store(pos: Vector3) -> void:
	# v82：复用 life_mode._navigate 打光柱标记；关面板好走路
	var lf = main.get("life") if main != null else null
	if lf != null and lf.has_method("_navigate"):
		lf._navigate(pos)
		close()
	else:
		State.toast.emit("导航暂不可用", "info")


# ================================================================ 占位页 ====
func _build_stub(msg: String) -> void:
	# v82：C4/C5/C6 会替换这些占位页
	var box := W.card(20)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := W.vbox(8)
	v.add_child(UITheme.label("🚧", "HeadLabel", 36, Palette.TEXT_MUTED))
	v.add_child(UITheme.label(msg, "DimLabel", 14, Palette.TEXT_DIM))
	box.add_child(v)
	_holder.add_child(box)


# ================================================================ 工具 ====
static func _fmt_time(t: float) -> String:
	# v82：t 为服务器 world.t（自开局起的分钟数）；换算 第N天 HH:MM
	var total_min := int(t)
	var day := total_min / int(MIN_PER_DAY) + 1
	var hh := (total_min / 60) % 24
	var mm := total_min % 60
	return "第%d天 %02d:%02d" % [day, hh, mm]
