extends Control
## 交互提示 + 交互菜单（游戏级）：
##   提示：键帽 [E] + 图标 + 名称，轻微上下浮动
##   菜单：设施头图（图标 / 名称 / 营业状态）+ 操作卡片（价格 / 耗时标签）+ 购物清单 + 工作方式选择
## 对外接口不变：set_focus / is_open / activate / close_menu / 信号 talk_requested / panel_requested

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")

signal talk_requested(npc_id: String)
signal panel_requested(name: String)
signal enter_requested(bid: String)

var indoor := false

var kind := ""
var target := ""
var _prompt: PanelContainer
var _prompt_icon: Label
var _prompt_lbl: Label
var _prompt_sub: Label
var _menu: PanelContainer
var _menu_box: VBoxContainer
var _title: Label
var _title_icon: Label
var _subtitle: Label
var _t := 0.0
var _prompt_base := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ---- 提示 ----
	_prompt = PanelContainer.new()
	var psb := UITheme.outline_box(ArtStyle.sw("deep_navy", 0.88), ArtStyle.sw("white", 0.16), 16, 12, 9)
	psb.shadow_color = ArtStyle.sw("black", 0.35)
	psb.shadow_size = 12
	_prompt.add_theme_stylebox_override("panel", psb)
	_prompt.anchor_left = 0.5
	_prompt.anchor_right = 0.5
	_prompt.anchor_top = 0.64
	_prompt.anchor_bottom = 0.64
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var ph := W.hbox(12)
	var key := PanelContainer.new()
	var ksb := UITheme.outline_box(ArtStyle.sw("white", 0.92), ArtStyle.sw("white"), 8, 10, 2)
	ksb.border_color = ArtStyle.sw("silver")
	ksb.border_width_bottom = 3
	key.add_theme_stylebox_override("panel", ksb)
	var kl := UITheme.label("E", "", 16, Palette.TEXT_DARK)
	kl.add_theme_font_override("font", UITheme.font(900))
	key.add_child(kl)
	ph.add_child(key)
	_prompt_icon = UITheme.label("", "", 20)
	ph.add_child(_prompt_icon)
	var pv := W.vbox(0)
	_prompt_lbl = UITheme.label("", "TitleLabel", 15)
	pv.add_child(_prompt_lbl)
	_prompt_sub = UITheme.label("", "MutedLabel")
	pv.add_child(_prompt_sub)
	ph.add_child(pv)
	_prompt.add_child(ph)
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.visible = false
	add_child(_prompt)
	# ---- 菜单 ----
	_menu = W.modal_panel(18, 22)
	_menu.anchor_left = 0.5
	_menu.anchor_right = 0.5
	_menu.anchor_top = 0.5
	_menu.anchor_bottom = 0.5
	_menu.offset_left = -230
	_menu.offset_right = 230
	_menu.offset_top = -230
	_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	var v := W.vbox(12)
	var head := W.hbox(12)
	var ib := PanelContainer.new()
	ib.add_theme_stylebox_override("panel", UITheme.outline_box(Color(Palette.ACCENT, 0.12), Color(Palette.ACCENT, 0.4), 14, 10, 6))
	_title_icon = UITheme.label("🏠", "", 26)
	ib.add_child(_title_icon)
	head.add_child(ib)
	var tv := W.vbox(0)
	_title = UITheme.label("", "HeadLabel", 20)
	tv.add_child(_title)
	_subtitle = UITheme.label("", "DimLabel")
	tv.add_child(_subtitle)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tv)
	head.add_child(W.button("✕", close_menu, "IconButton", "关闭（Esc）"))
	v.add_child(head)
	v.add_child(W.divider())
	_menu_box = W.vbox(7)
	var sc := W.scroll(_menu_box)
	sc.custom_minimum_size = Vector2(0, 80)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_menu.add_child(v)
	_menu.visible = false
	add_child(_menu)


func _process(delta: float) -> void:
	if _prompt.visible:
		_t += delta
		_prompt.offset_top = sin(_t * 2.4) * 3.0
		_prompt.offset_bottom = _prompt.offset_top


func set_focus(k: String, id: String, label: String) -> void:
	var changed := k != kind or id != target
	kind = k
	target = id
	if changed:
		_update_marker(k, id)
	if k == "":
		_prompt.visible = false
		return
	if k == "agent":
		_prompt_icon.text = Palette.emotion_icon(str(State.agents.get(id, {}).get("emotion", "")))
		_prompt_lbl.text = label
		_prompt_sub.text = "聊天"
	elif k == "exit":
		_prompt_icon.text = "🚪"
		_prompt_lbl.text = label
		_prompt_sub.text = "回到街上"
	elif k == "furniture":
		_prompt_icon.text = "✋"
		_prompt_lbl.text = label
		_prompt_sub.text = "互动"
	elif k == "passerby":
		_prompt_icon.text = "👋"
		_prompt_lbl.text = label
		_prompt_sub.text = "路过的镇民"
	elif k == "npc":
		_prompt_icon.text = "💬"
		_prompt_lbl.text = label
		_prompt_sub.text = "AI 对话"
	else:
		var b: Dictionary = State.buildings.get(id, {})
		var ft: Dictionary = State.ftype(str(b.get("kind", "")))
		_prompt_icon.text = str((ft.get("appearance", {}) as Dictionary).get("icon", "🚪"))
		_prompt_lbl.text = label
		var Layouts = load("res://scripts/interior/interior_layouts.gd")
		_prompt_sub.text = ("进入 · " if Layouts.enterable(str(b.get("kind", ""))) and str(b.get("status", "open")) == "open" else "") + str(ft.get("name", ""))
	var was := _prompt.visible
	_prompt.visible = not _menu.visible
	if _prompt.visible and (changed or not was):
		FX.pop_in(_prompt, 0.18)


func is_open() -> bool:
	return _menu.visible


signal passerby_requested(node: Node3D)


func activate() -> void:
	if kind == "passerby":
		var n = instance_from_id(int(target))
		if n is Node3D:
			passerby_requested.emit(n)
		return
	if kind == "agent":
		talk_requested.emit(target)
	elif kind == "building":
		# 可进入的建筑：E 直接进入；户外设施：弹菜单
		var Layouts = load("res://scripts/interior/interior_layouts.gd")
		var b := _building(target)
		if Layouts.enterable(str(b.get("kind", ""))) and str(b.get("status", "open")) == "open":
			enter_requested.emit(target)
		else:
			_open_menu(target)


## v29：城堡 / 博物馆 / 大学 / 美术馆 / 城市展览馆等静态地标不在 State.buildings 里
static func _building(bid: String) -> Dictionary:
	if State.buildings.has(bid):
		return State.buildings[bid]
	var Interior = load("res://scripts/interior/interior_manager.gd")
	return Interior.STATIC_BUILDINGS.get(bid, {})


## 室内家具直接触发的交互（不弹菜单）
func do_interaction(bid: String, iid: String, action: String) -> void:
	target = bid
	_do(bid, iid, action)


func open_menu_for(bid: String) -> void:
	target = bid
	_open_menu(bid)


func _open_menu(bid: String) -> void:
	TownClient.request("get_view", {"system": "player", "name": "interactions", "args": {"target": bid}}, func(m):
		var data = m.get("data")
		if not (data is Dictionary):
			return
		_show_options(bid, data.get("options", [])))


func _header(bid: String, sub: String = "") -> void:
	var b: Dictionary = _building(bid)
	var ft: Dictionary = State.ftype(str(b.get("kind", "")))
	_title.text = str(b.get("name", ""))
	_title_icon.text = str((ft.get("appearance", {}) as Dictionary).get("icon", "🏠"))
	_subtitle.text = sub if sub != "" else str(ft.get("name", ""))


func _show_options(bid: String, opts: Array) -> void:
	_header(bid)
	W.clear(_menu_box)
	var Layouts = load("res://scripts/interior/interior_layouts.gd")
	var b: Dictionary = _building(bid)
	if not indoor and Layouts.enterable(str(b.get("kind", ""))) and str(b.get("status", "open")) == "open":
		var eb := _option_card("🚪  走进去看看", 0, 0, true, _enter.bind(bid), "进入室内，里面有更多可以做的事")
		eb.add_theme_stylebox_override("normal", UITheme.accent_box(Color(Palette.ACCENT, 0.12), Palette.ACCENT, 12, 12, 9))
		_menu_box.add_child(eb)
	# v4：场所服务流程（点餐 / 上课 / 健身 / 看病……）
	for s in State.ftype(str(b.get("kind", ""))).get("services", []):
		var sc := _option_card("%s  %s" % [str(s.get("icon", "✨")), str(s.get("label", ""))], 0, 0, true,
			_service.bind(bid, str(s["id"])), "完整流程 · %s接待" % str(s.get("role", "店员")))
		sc.add_theme_stylebox_override("normal", UITheme.accent_box(Color(Palette.GOLD, 0.10), Color(Palette.GOLD, 0.7), 12, 12, 9))
		_menu_box.add_child(sc)
	# 可出售物品
	if str(b.get("kind", "")) in ["market", "supermarket", "boutique"]:
		_menu_box.add_child(_option_card("💱  出售背包里的东西", 0, 0, true, _sell.bind(bid), "鲜鱼、写生作品等"))
	if opts.is_empty():
		_menu_box.add_child(UITheme.label("这里没什么可做的。", "DimLabel"))
	for o in opts:
		_menu_box.add_child(_option_card(str(o["label"]), float(o.get("price", 0)), float(o.get("minutes", 0)), bool(o.get("open", true)),
			_do.bind(bid, str(o["id"]), str(o.get("action", "")))))
	_open_anim()


func _option_card(label: String, price: float, minutes: float, enabled: bool, cb: Callable, desc: String = "") -> Button:
	var b := Button.new()
	b.theme_type_variation = "ListButton"
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(0, 48)
	b.disabled = not enabled
	b.pressed.connect(cb)
	var h := W.hbox(10)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 14
	h.offset_right = -12
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tv := W.vbox(0)
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UITheme.label(label, "", 14, Palette.TEXT if enabled else Palette.TEXT_MUTED)
	l.add_theme_font_override("font", UITheme.font(500))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(l)
	if desc != "":
		var d := UITheme.label(desc, "MutedLabel")
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(d)
	h.add_child(tv)
	if not enabled:
		h.add_child(UITheme.chip("未营业", Palette.TEXT_MUTED))
	if minutes >= 20:
		h.add_child(UITheme.chip("⏱ %d 分钟" % int(minutes), Palette.ACCENT))
	if price > 0:
		h.add_child(UITheme.chip("💰 %d" % int(price), Palette.GOLD))
	for c in h.get_children():
		if c is Control:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	return b


func _open_anim() -> void:
	var was := _menu.visible
	_menu.visible = true
	_prompt.visible = false
	if not was:
		FX.pop_in(_menu, 0.22)
	FX.stagger(_menu_box.get_children(), 0.035)


func _do(bid: String, iid: String, action: String) -> void:
	if action == "work":
		W.clear(_menu_box)
		_subtitle.text = "今天打算怎么工作？"
		for s in [["focus", "💪  专注工作", "涨技能、攒升职，但会更累"], ["social", "🤝  边干边社交", "和同事搞好关系"], ["slack", "🐟  摸鱼", "开心但影响出勤与升职"]]:
			_menu_box.add_child(_option_card(s[1], 0, 0, true, _send.bind({"target": bid, "interaction": iid, "style": s[0]}), s[2]))
		FX.stagger(_menu_box.get_children(), 0.04)
		return
	if action == "buy":
		TownClient.request("interact", {"target": bid, "interaction": iid}, func(m):
			if m.has("catalog"):
				_show_catalog(bid, iid, m["catalog"])
			else:
				_on_result(m))
		return
	_send({"target": bid, "interaction": iid})


func _enter(bid: String) -> void:
	_menu.visible = false
	enter_requested.emit(bid)


signal service_requested(bid: String, sid: String)


func _service(bid: String, sid: String) -> void:
	close_menu()
	service_requested.emit(bid, sid)


func _sell(_bid: String) -> void:
	for iid in ["fish", "artwork"]:
		TownClient.request("item_sell", {"item": iid}, func(m):
			if m.get("ok", false):
				State.toast.emit(str(m.get("text", "")), "ok"))
	close_menu()


func _show_catalog(bid: String, iid: String, items: Array) -> void:
	W.clear(_menu_box)
	_subtitle.text = "选购商品"
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for it in items:
		var b := Button.new()
		b.theme_type_variation = "ListButton"
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(196, 86)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key := str(it.get("id", ""))
		b.pressed.connect(_send.bind({"target": bid, "interaction": iid, "item": key}))
		var v := W.vbox(2)
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 12
		v.offset_top = 8
		v.offset_right = -10
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := UITheme.label(str(it.get("icon", "📦")), "", 24)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(ic)
		var nm := UITheme.label(str(it.get("name", "")), "", 14)
		nm.add_theme_font_override("font", UITheme.font(500))
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(nm)
		var pr := UITheme.label("💰 %d" % int(float(it.get("price", 0))) + ("  · 可送礼" if it.get("gift") else ""), "", 12, Palette.GOLD)
		pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(pr)
		b.add_child(v)
		grid.add_child(b)
	_menu_box.add_child(grid)
	FX.stagger(grid.get_children(), 0.03)


func _send(payload: Dictionary) -> void:
	TownClient.request("interact", payload, _on_result)


func _on_result(m: Dictionary) -> void:
	if m.get("open_panel"):
		close_menu()
		panel_requested.emit(str(m["open_panel"]))
		return
	if m.get("ok", false):
		if m.has("catalog"):
			return
		State.toast.emit(str(m.get("text", "完成")), "ok")
		close_menu()
	else:
		if m.has("catalog") and m["catalog"] is Array:
			_show_catalog(target, "buy_car", m["catalog"])
		State.toast.emit(str(m.get("error", "做不到")), "error")
		return


func close_menu() -> void:
	if _menu.visible:
		var tw := create_tween()
		tw.tween_property(_menu, "modulate:a", 0.0, 0.14)
		tw.tween_callback(func(): _menu.visible = false; _menu.modulate.a = 1.0; _prompt.visible = kind != "")
	else:
		_prompt.visible = kind != ""


# ------------------------------------------------------------ v12：可交互对象的地面光圈 ----
var _marker: MeshInstance3D
var _marker_node: Node3D
var _marker_pos := Vector3.INF


func _update_marker(k: String, id: String) -> void:
	_marker_node = null
	_marker_pos = Vector3.INF
	if k == "agent":
		for n in get_tree().get_nodes_in_group("characters"):
			if str(n.get("id")) == id:
				_marker_node = n
				break
	elif k == "building" and not _building(id).is_empty():
		var b: Dictionary = _building(id)
		var f := str(b.get("facing", "S"))
		var x := float(b["x"])
		var z := float(b["z"])
		var hw := float(b["w"]) / 2.0
		var hd := float(b["d"]) / 2.0
		var door: Vector3 = {"N": Vector3(x, 0, z - hd - 0.8), "E": Vector3(x + hw + 0.8, 0, z), "W": Vector3(x - hw - 0.8, 0, z)}.get(f, Vector3(x, 0, z + hd + 0.8))
		_marker_pos = door
	if _marker == null:
		_marker = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.55
		tm.outer_radius = 0.66
		tm.rings = 32
		tm.ring_segments = 4
		_marker.mesh = tm
		var m := StandardMaterial3D.new()
		m.albedo_color = ArtStyle.sw("gold", 0.85)
		m.emission_enabled = true
		m.emission = ArtStyle.sw("gold")
		m.emission_energy_multiplier = 1.6
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_marker.material_override = m
		_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var scene := get_tree().current_scene
		if scene is Node3D:
			scene.add_child(_marker)
	var on := _marker_node != null or _marker_pos != Vector3.INF
	_marker.visible = on
	if on:
		_marker.scale = Vector3.ONE * 0.4
		_marker.create_tween().tween_property(_marker, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _physics_process(_d: float) -> void:
	if _marker == null or not _marker.visible:
		return
	if not visible:
		_marker.visible = false
		return
	var p := _marker_pos
	if _marker_node != null and is_instance_valid(_marker_node):
		p = _marker_node.global_position
	if p == Vector3.INF:
		return
	var t := Time.get_ticks_msec() / 1000.0
	_marker.global_position = p + Vector3(0, 0.12, 0)
	_marker.rotation.y = t * 0.8
	var s := 1.0 + sin(t * 4.0) * 0.06
	_marker.scale = Vector3(s, 1, s) if _marker.scale.x > 0.95 else _marker.scale


