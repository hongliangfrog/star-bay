extends Control
## 快捷栏 + 背包（v4）：屏幕底部 6 格快捷栏（数字键 1~6 选择，鼠标左键 / G 使用），I 打开背包网格。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const HudLayout := preload("res://scripts/ui/hud_layout.gd")   # v82（D5）：HUD 分区（HudZones 独立层）

signal hold_changed(hold: String)
signal used(item: String, anim: String)

var data: Dictionary = {}
var selected := -1
var _bar: HBoxContainer
var _slots: Array = []
var _bag: PanelContainer
var _grid: GridContainer
var _bag_info: Label
var _card: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar = W.hbox(6)
	# v82（D5，HudZones 方案落地）：_bar 迁入 HudLayout「BC 底部中央」区（挂在独立层，两模式都可见），
	#   显隐由 follow 跟随 hotbar 自身 visible（life_mode enter/exit 直接改它，visibility_changed 可靠）。
	#   旧 hotbar 内的 anchor/offset（§6.2 允许删除，原值）：
	#   anchor_left=anchor_right=0.5; anchor_top=anchor_bottom=1.0; offset_top=-86; offset_bottom=-22; grow_horizontal=BOTH
	var _bz := HudLayout.zone("BC")
	if _bz != null:
		_bz.alignment = BoxContainer.ALIGNMENT_END   # v82：区底对齐，距屏底 ≈SAFE(18)，与原 -22 一致；当前 BC 区唯一占用者即快捷栏
		_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_bz.add_child(_bar)
		HudLayout.follow(_bar, self)
	else:
		# 回退：分区未就绪时按原方式挂 hotbar 底部中央（原值同上注释）
		_bar.anchor_left = 0.5
		_bar.anchor_right = 0.5
		_bar.anchor_top = 1.0
		_bar.anchor_bottom = 1.0
		_bar.offset_top = -86
		_bar.offset_bottom = -22
		_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
		add_child(_bar)
	for i in 6:
		var p := PanelContainer.new()
		p.custom_minimum_size = Vector2(58, 58)
		p.mouse_filter = Control.MOUSE_FILTER_STOP
		p.gui_input.connect(_slot_input.bind(i))
		var v := W.vbox(0)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var ic := UITheme.label("", "", 24)
		ic.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(ic)
		var k := UITheme.label(str(i + 1), "MutedLabel")
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(k)
		p.add_child(v)
		_bar.add_child(p)
		_slots.append({"panel": p, "icon": ic, "key": k})
	_card = UITheme.label("", "", 12, Palette.ACCENT)
	_bar.add_child(_card)
	# 背包
	_bag = W.modal_panel(18, 20)
	_bag.anchor_left = 0.5
	_bag.anchor_right = 0.5
	_bag.anchor_top = 0.5
	_bag.anchor_bottom = 0.5
	_bag.offset_left = -300
	_bag.offset_right = 300
	_bag.offset_top = -240
	_bag.offset_bottom = 240
	var bv := W.vbox(10)
	var bh := W.hbox(8)
	bh.add_child(UITheme.label("🎒 背包", "HeadLabel", 20))
	_bag_info = UITheme.label("", "DimLabel")
	_bag_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(_bag_info)
	bh.add_child(W.button("✕", toggle_bag, "IconButton", "关闭（I）"))
	bv.add_child(bh)
	bv.add_child(UITheme.label("点击物品：使用 · 右键：放入快捷栏选中的格子", "MutedLabel"))
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	var sc := W.scroll(_grid)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bv.add_child(sc)
	_bag.add_child(bv)
	_bag.visible = false
	add_child(_bag)
	refresh()


func bag_open() -> bool:
	return _bag.visible


func refresh() -> void:
	TownClient.request("get_view", {"system": "inventory", "name": "bag"}, func(m):
		if m.get("data") is Dictionary:
			data = m["data"]
			_render())


func _item(id) -> Dictionary:
	if id == null:
		return {}
	for it in data.get("items", []):
		if str(it["id"]) == str(id):
			return it
	return {}


func _render() -> void:
	var hb: Array = data.get("hotbar", [])
	for i in 6:
		var s: Dictionary = _slots[i]
		var it := _item(hb[i] if i < hb.size() else null)
		(s["icon"] as Label).text = str(it.get("icon", ""))
		var held := str(data.get("held", "")) == str(it.get("id", "-"))
		var col := Palette.GOLD if i == selected else (Palette.GOOD if held else ArtStyle.sw("white", 0.2))
		(s["panel"] as PanelContainer).add_theme_stylebox_override("panel",
			UITheme.outline_box(ArtStyle.sw("deep_navy", 0.82), col, 12, 6, 4))
		(s["panel"] as PanelContainer).tooltip_text = str(it.get("name", "空"))
	_card.text = "💳 %d" % int(float(data.get("card_balance", 0)))
	if _bag.visible:
		_render_bag()


func _render_bag() -> void:
	W.clear(_grid)
	_bag_info.text = "💰 %d    💳 交通卡 %d" % [int(float(data.get("money", 0))), int(float(data.get("card_balance", 0)))]
	for it in data.get("items", []):
		var b := Button.new()
		b.theme_type_variation = "ListButton"
		b.custom_minimum_size = Vector2(104, 96)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "%s\n%s" % [str(it.get("name", "")), str(it.get("desc", ""))]
		var v := W.vbox(0)
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := UITheme.label(str(it.get("icon", "📦")), "", 28)
		ic.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(ic)
		var nm := UITheme.label("%s ×%d" % [str(it.get("name", "")), int(it.get("qty", 1))], "", 12)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(nm)
		if it.get("durability") != null:
			var dl := UITheme.label("耐久 %d/%d" % [int(it["durability"]), int(it.get("max_durability", 1))], "MutedLabel")
			dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(dl)
		b.add_child(v)
		b.gui_input.connect(_bag_input.bind(str(it["id"])))
		_grid.add_child(b)
	FX.stagger(_grid.get_children(), 0.015)


func toggle_bag() -> void:
	_bag.visible = not _bag.visible
	if _bag.visible:
		FX.pop_in(_bag, 0.2)
		refresh()


func _bag_input(ev: InputEvent, id: String) -> void:
	if ev is InputEventMouseButton and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_LEFT:
			use(id)
		elif ev.button_index == MOUSE_BUTTON_RIGHT:
			var slot := selected if selected >= 0 else 2
			TownClient.request("hotbar_set", {"slot": slot, "item": id}, func(m):
				if m.get("ok", false):
					data = m
					_render()
					State.toast.emit("已放入快捷栏 %d" % (slot + 1), "ok"))


func _slot_input(ev: InputEvent, i: int) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		select(i)


func select(i: int) -> void:
	var hb: Array = data.get("hotbar", [])
	if selected == i:
		use_selected()
		return
	selected = i
	var id = hb[i] if i < hb.size() else null
	TownClient.request("item_hold", {"item": id}, func(m):
		if m.get("ok", false):
			data["held"] = m.get("held")
			hold_changed.emit(str(m.get("hold", "")) if m.get("hold") != null else "")
			_render())
	_render()


func use_selected() -> void:
	var hb: Array = data.get("hotbar", [])
	if selected < 0 or selected >= hb.size() or hb[selected] == null:
		return
	use(str(hb[selected]))


func use(id: String) -> void:
	TownClient.request("item_use", {"item": id}, func(m):
		if m.get("open_panel"):
			return
		if m.get("ok", false):
			State.toast.emit(str(m.get("text", "")), "ok")
			used.emit(id, str(m.get("anim", "")))
			if m.has("hold"):
				hold_changed.emit(str(m.get("hold", "")) if m.get("hold") != null else "")
		else:
			State.toast.emit(str(m.get("error", "用不了")), "error")
		refresh())
