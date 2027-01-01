extends Control
## 角色面板（v16，对标魔兽 C 面板）：按 C 打开。
##   左：纸娃娃装备槽（武器 / 护符 / 葫芦）+ 背包（点击装备，悬停对比）
##   中：属性（等级、生命、体力、攻击、破防……）
##   右：声望条（冷淡 → 崇拜，分段颜色）+ 称号选择 + 前世觉醒 + 山海经图鉴

const P := preload("res://scripts/ui/parchment.gd")
const Tip := preload("res://scripts/ui/item_tooltip.gd")

const TIERS := [[0, "冷淡", "#cc4444"], [300, "友善", "#4fd06a"], [900, "尊敬", "#4fd0a0"], [2100, "崇敬", "#4ab0ff"], [4200, "崇拜", "#b06bff"]]
const SLOTS := [["staff", "武器"], ["charm", "护符"], ["gourd", "葫芦"]]
const PAST := {"su_qing": "侍火童子", "wang_jianguo": "镇海文书", "liu_xiaoman": "画中仙", "lin_xiao": "城隍", "zhou_yu": "药王谷弟子"}

var _panel: PanelContainer
var _body: HBoxContainer
var _tip: Tip
var _tab := "gear"
var _state: Dictionary = {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", P.box(12, 22))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -470
	_panel.offset_right = 470
	_panel.offset_top = -300
	_panel.offset_bottom = 300
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	var head := HBoxContainer.new()
	var t := P.title("守灯人", 24)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	for tb in [["gear", "装备"], ["rep", "声望"], ["lore", "山海经"]]:
		head.add_child(P.button(tb[1], func():
			_tab = tb[0]
			_render(), false))
	head.add_child(P.button("✕", close, false))
	v.add_child(head)
	v.add_child(P.rule())
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body = HBoxContainer.new()
	_body.add_theme_constant_override("separation", 26)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_body)
	v.add_child(sc)
	_panel.add_child(v)
	add_child(_panel)
	_tip = Tip.new()
	add_child(_tip)
	_panel.visible = false


func is_open() -> bool:
	return _panel.visible


func toggle() -> void:
	if _panel.visible:
		close()
	else:
		open()


func open() -> void:
	Juice.pop_in(_panel, 0.95)
	Juice.play("click")
	_refresh()


func close() -> void:
	Juice.pop_out(_panel)
	_tip.hide_tip()


func _refresh() -> void:
	TownClient.request("myth_state", {}, func(m):
		if m.get("ok", false):
			_state = m
			_render())


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k and k.pressed and not k.echo and k.keycode == KEY_ESCAPE and _panel.visible:
		close()
		get_viewport().set_input_as_handled()


func _col(title: String) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 6)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.add_child(P.label(title, 16, P.GOLD, 900))
	_body.add_child(c)
	return c


func _item_by_id(iid) -> Dictionary:
	for it in _state.get("bag", []):
		if it.get("id") == iid:
			return it
	return {}


func _render() -> void:
	for c in _body.get_children():
		c.queue_free()
	match _tab:
		"gear":
			_render_gear()
		"rep":
			_render_rep()
		"lore":
			_render_lore()


func _render_gear() -> void:
	var eqc := _col("装备")
	var eq: Dictionary = _state.get("equip", {})
	for s in SLOTS:
		var it := _item_by_id(eq.get(s[0]))
		var box := PanelContainer.new()
		var col := Color.html(str(it.get("color", "#8a7a5a"))) if not it.is_empty() else Color("#8a7a5a")
		box.add_theme_stylebox_override("panel", P.dark_box(6, 10, col))
		box.custom_minimum_size = Vector2(250, 0)
		box.add_child(P.label("%s：%s" % [s[1], ("%s %s" % [P.quality_mark(str(it.get("quality", ""))), it.get("name", "")]) if not it.is_empty() else "（空）"],
			14, col if not it.is_empty() else Color("#9a8f7a"), 700))
		box.mouse_filter = Control.MOUSE_FILTER_PASS
		if not it.is_empty():
			box.mouse_entered.connect(func(): _tip.show_for(it, it, get_viewport().get_mouse_position()))
			box.mouse_exited.connect(func(): _tip.hide_tip())
		eqc.add_child(box)
	eqc.add_child(P.label("背包（点击装备）", 14, P.INK_SOFT, 700))
	for it in _state.get("bag", []):
		var cur := _item_by_id(eq.get(str(it.get("slot", ""))))
		var b := Button.new()
		b.text = "%s %s" % [P.quality_mark(str(it.get("quality", ""))), str(it.get("name", ""))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_color_override("font_color", Color.html(str(it.get("color", "#ffffff"))).darkened(0.35))
		b.flat = true
		b.mouse_entered.connect(func(): _tip.show_for(it, cur, get_viewport().get_mouse_position()))
		b.mouse_exited.connect(func(): _tip.hide_tip())
		b.pressed.connect(func():
			TownClient.request("myth_equip", {"item": it["id"]}, func(m):
				if m.get("ok", false):
					Juice.play("switch", 1.2)
					_refresh()))
		eqc.add_child(b)
	var stc := _col("属性")
	var st: Dictionary = _state.get("stats", {})
	for k in [["level", "等级"], ["hp_max", "生命上限"], ["stamina_max", "体力上限"], ["atk", "攻击"], ["poise_dmg", "破防"], ["fire", "灼烧"], ["heal", "治疗加成"]]:
		if st.has(k[0]):
			var v := float(st[k[0]])
			stc.add_child(P.label("%s    %s" % [k[1], ("%d%%" % int(v * 100)) if k[0] in ["fire", "heal"] and v < 1.0 else str(int(v))], 15, P.INK))
	stc.add_child(P.rule())
	stc.add_child(P.label("灵蕴  %d" % int(_state.get("lingyun", 0)), 15, P.GOLD, 700))
	if str(_state.get("sect_name", "")) != "":
		stc.add_child(P.label("门派  %s" % str(_state["sect_name"]), 15, P.SEAL, 700))


func _rep_bar(name: String, v: float) -> Control:
	var box := VBoxContainer.new()
	var cur: Array = TIERS[0]
	var nxt = null
	for i in TIERS.size():
		if v >= float(TIERS[i][0]):
			cur = TIERS[i]
			nxt = TIERS[i + 1] if i + 1 < TIERS.size() else null
	var h := HBoxContainer.new()
	var nl := P.label(name, 14, P.INK, 700)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(nl)
	h.add_child(P.label(str(cur[1]), 14, Color.html(str(cur[2])).darkened(0.2), 900))
	box.add_child(h)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 12)
	var lo := float(cur[0])
	var hi := float(nxt[0]) if nxt != null else lo + 1.0
	bar.min_value = 0
	bar.max_value = hi - lo
	bar.value = clampf(v - lo, 0, hi - lo) if nxt != null else bar.max_value
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color.html(str(cur[2]))
	fg.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.25)
	bg.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fg)
	bar.add_theme_stylebox_override("background", bg)
	box.add_child(bar)
	box.add_child(P.label(("%d / %d → %s" % [int(v - lo), int(hi - lo), str(nxt[1])]) if nxt != null else "已达最高等级", 11, P.INK_SOFT))
	return box


func _render_rep() -> void:
	var rc := _col("阵营声望")
	var rep: Dictionary = _state.get("rep", {})
	for f in rep:
		var nm: String = {"town": "星湾镇民", "realm": "山海界", "sect": str(_state.get("sect_name", "门派"))}.get(f, f)
		rc.add_child(_rep_bar(nm, float((rep[f] as Dictionary).get("value", 0))))
	var tc := _col("称号")
	for t in _state.get("titles", []):
		var sel := str(t) == str(_state.get("title", ""))
		tc.add_child(P.label(("◉ " if sel else "○ ") + str(t), 15, P.SEAL if sel else P.INK, 700 if sel else 500))
	if (_state.get("titles", []) as Array).is_empty():
		tc.add_child(P.label("还没有称号。完成主线章节可以获得。", 13, P.INK_SOFT))
	tc.add_child(P.rule())
	tc.add_child(P.label("前世觉醒", 16, P.GOLD, 900))
	var aw: Dictionary = _state.get("awaken", {})
	for aid in PAST:
		var lv := int(aw.get(aid, 0))
		tc.add_child(P.label("%s · %s  %d/100" % [State.agent_name(aid), PAST[aid] if lv >= 20 else "？？？", lv], 14, P.INK))


func _render_lore() -> void:
	var lc := _col("山海经 · 妖物图鉴")
	TownClient.request("saga_bestiary", {}, func(m):
		if not is_instance_valid(lc):
			return
		var known := 0
		for e in m.get("entries", []):
			if e.get("known", false):
				known += 1
			var head := "%s%s%s" % ["【大妖】" if e.get("boss", false) else "", str(e.get("name", "")),
				("  ·  " + str(e.get("epithet", ""))) if str(e.get("epithet", "")) != "" else ""]
			lc.add_child(P.label(head, 15, P.SEAL if e.get("boss", false) else P.INK, 900))
			var l := P.label(str(e.get("lore", "")), 13, P.INK_SOFT, 300)
			l.custom_minimum_size = Vector2(820, 0)
			lc.add_child(l)
			if e.get("known", false):
				lc.add_child(P.label("已降伏 %d 次" % int(e.get("n", 0)), 11, P.GOLD))
		lc.add_child(P.label("收录 %d / %d" % [known, (m.get("entries", []) as Array).size()], 14, P.GOLD, 700)))
