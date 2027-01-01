extends Control
## 城市进化界面（v8）：
##   · 顶部纪元徽章（纪元名 + 繁荣度进度条）——生活模式与观察者模式都可见
##   · 规划会议纪要卡片（右上滑入：愿景、新闻标题、叙事、开工项目、升级 / 科技 / 政策）
##   · 纪元跃迁：全屏彩色闪光 + 大标题
## 暂停菜单「城市进化」页调用 render_page() 显示完整面板（纪元路线、会议历史、科技树、向规划院献策）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")

var sfx: Node
var _badge: PanelContainer
var _era_lbl: Label
var _bar: ProgressBar
var _score_lbl: Label
var _card: PanelContainer
var _card_box: VBoxContainer
var _flash: ColorRect
var _big: Label
var _big_sub: Label
var _hide_t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 纪元徽章（顶部居中偏下）
	_badge = PanelContainer.new()
	_badge.add_theme_stylebox_override("panel", UITheme.outline_box(ArtStyle.sw("deep_navy", 0.78), ArtStyle.sw("white", 0.14), 14, 12, 6))
	_badge.anchor_left = 0.5
	_badge.anchor_right = 0.5
	_badge.offset_top = 64
	_badge.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	_badge.tooltip_text = "城市纪元：由大模型「星湾城市规划院」驱动的自我进化"
	var bh := W.hbox(8)
	_era_lbl = UITheme.label("🏙 滨河小镇", "TitleLabel", 14, Palette.GOLD)
	bh.add_child(_era_lbl)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(120, 6)
	_bar.show_percentage = false
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bg := StyleBoxFlat.new()
	bg.bg_color = ArtStyle.sw("white", 0.1)
	bg.set_corner_radius_all(3)
	var fg := StyleBoxFlat.new()
	fg.bg_color = Palette.GOLD
	fg.set_corner_radius_all(3)
	_bar.add_theme_stylebox_override("background", bg)
	_bar.add_theme_stylebox_override("fill", fg)
	bh.add_child(_bar)
	_score_lbl = UITheme.label("", "MutedLabel")
	bh.add_child(_score_lbl)
	_badge.add_child(bh)
	add_child(_badge)
	# 1.2 社交版：城市纪元属于城市建造玩法（计划 §4.2「后台模拟，不做玩家界面」）。试玩截图里它顶在屏幕正中，
	# 开局还盖住建角面板、写着「繁荣度 0」。冒险线打开时照常显示。
	_badge.visible = Tuning.feature("adventure")
	# 会议纪要卡片
	_card = PanelContainer.new()
	var sb := UITheme.panel_box(ArtStyle.sw("deep_navy", 0.93), 18, Palette.ACCENT, 16)
	sb.shadow_size = 24
	sb.shadow_color = Color(Palette.ACCENT, 0.25)
	_card.add_theme_stylebox_override("panel", sb)
	_card.anchor_left = 1.0
	_card.anchor_right = 1.0
	_card.offset_left = -420
	_card.offset_right = -18
	_card.offset_top = 110
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card_box = W.vbox(6)
	_card.add_child(_card_box)
	_card.visible = false
	add_child(_card)
	# 纪元跃迁
	_flash = ColorRect.new()
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = ArtStyle.sw("white", 0)
	add_child(_flash)
	var bv := W.vbox(4)
	bv.anchor_left = 0.5
	bv.anchor_right = 0.5
	bv.anchor_top = 0.36
	bv.anchor_bottom = 0.36
	bv.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_big_sub = UITheme.label("", "CapsLabel", 18, Palette.GOLD)
	_big_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_big_sub)
	_big = UITheme.label("", "HeadLabel", 52)
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_big.add_theme_constant_override("outline_size", 12)
	_big.add_theme_color_override("font_outline_color", ArtStyle.sw("black", 0.6))
	bv.add_child(_big)
	bv.modulate.a = 0.0
	bv.name = "Big"
	add_child(bv)
	State.server_msg.connect(_on_msg)
	refresh()


func refresh() -> void:
	TownClient.request("get_view", {"system": "evolution", "name": "overview"}, func(m):
		if m.get("data") is Dictionary:
			_set_badge(m["data"]))


func _set_badge(d: Dictionary) -> void:
	var nxt = d.get("next")
	var cur := float(d.get("score", 0))
	var col := Color.html(str(d.get("era_color", "#f0c060")))
	_era_lbl.text = "🏙 %s" % str(d.get("era_name", ""))
	_era_lbl.add_theme_color_override("font_color", col.lightened(0.2))
	var lo := 0.0
	for e in d.get("eras", []):
		if int(e.get("id", 0)) == int(d.get("era", 0)):
			lo = float(e.get("score", 0))
	if nxt is Dictionary:
		var hi := float(nxt.get("score", 1))
		_bar.max_value = maxf(1.0, hi - lo)
		_bar.value = clampf(cur - lo, 0.0, hi - lo)
		_score_lbl.text = "繁荣度 %d → %s %d" % [int(cur), str(nxt.get("name", "")), int(hi)]
	else:
		_bar.max_value = 1.0
		_bar.value = 1.0
		_score_lbl.text = "繁荣度 %d · 最高纪元" % int(cur)


func _process(delta: float) -> void:
	if _card.visible and _hide_t > 0.0:
		_hide_t -= delta
		if _hide_t <= 0.0:
			var tw := create_tween()
			tw.tween_property(_card, "modulate:a", 0.0, 0.5)
			tw.tween_callback(func(): _card.visible = false; _card.modulate.a = 1.0)


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "evolution_event":
		return
	if not Tuning.feature("adventure"):   # 1.2 社交版：城市进化在后台跑，不弹规划院会议 / 纪元大字
		return
	match str(m.get("kind", "")):
		"council":
			_show_council(m)
			refresh()
		"era":
			_era_jump(m)
			refresh()


func _show_council(c: Dictionary) -> void:
	W.clear(_card_box)
	var h := W.hbox(8)
	h.add_child(UITheme.label("🏛 城市规划院 · 第 %d 期" % int(c.get("no", 1)), "CapsLabel", 12, Palette.ACCENT))
	h.add_child(W.spacer())
	h.add_child(UITheme.chip("🤖 大模型" if str(c.get("source", "")) == "llm" else "⚙ 规则", Palette.ACCENT if str(c.get("source", "")) == "llm" else Palette.TEXT_MUTED))
	h.add_child(W.button("✕", func(): _card.visible = false, "IconButton"))
	_card_box.add_child(h)
	_card_box.add_child(UITheme.label("「%s」" % str(c.get("vision", "")), "HeadLabel", 20, Palette.GOLD))
	var hl := UITheme.label(str(c.get("headline", "")), "TitleLabel", 15)
	hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_box.add_child(hl)
	var nar := W.rich("[i]%s[/i]" % W.esc(str(c.get("narrative", ""))), true, 13)
	_card_box.add_child(nar)
	for b in c.get("built", []):
		var l := UITheme.label("🏗 %s  · %s" % [str(b.get("name", "")), str(b.get("reason", ""))], "", 13, Palette.GOOD)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_card_box.add_child(l)
	for n in c.get("notes", []):
		var l2 := UITheme.label("✦ " + str(n), "", 13, Palette.ACCENT)
		l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_card_box.add_child(l2)
	_card.visible = true
	_hide_t = 14.0
	FX.slide_in(_card, Vector2(40, 0), 0.35)
	if sfx:
		sfx.play("notify")


func _era_jump(m: Dictionary) -> void:
	var col := Color.html(str(m.get("color", "#ffffff")))
	if sfx:
		sfx.play("achievement")
	_big_sub.text = "星湾迈入新纪元"
	_big.text = str(m.get("name", ""))
	_big.add_theme_color_override("font_color", col.lightened(0.3))
	var big := get_node("Big") as Control
	var tw := create_tween()
	tw.tween_property(_flash, "color", Color(col, 0.55), 0.25)
	tw.parallel().tween_property(big, "modulate:a", 1.0, 0.5)
	tw.tween_property(_flash, "color", Color(col, 0.0), 1.6)
	tw.tween_interval(2.4)
	tw.tween_property(big, "modulate:a", 0.0, 1.0)
	State.toast.emit(str(m.get("text", "")), "ok")


# ================================================================ 暂停菜单页 ====
static func render_page(box: VBoxContainer, d: Dictionary, on_suggest: Callable) -> void:
	W.clear(box)
	box.add_child(UITheme.label("🌆 城市进化 · 大模型自我建设", "HeadLabel", 20))
	var sub := UITheme.label("「星湾城市规划院」由大模型驱动：每两天召开规划会议，自主决定建什么、升级哪里、发明什么科技，城市一步步走向未来。"
		+ ("" if d.get("llm", false) else "（当前未接入大模型，使用规则规划器）"), "DimLabel")
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(sub)
	# 纪元路线
	var road := W.hbox(4)
	for e in d.get("eras", []):
		var on := int(e.get("id", 0)) <= int(d.get("era", 0))
		var col := Color.html(str(e.get("color", "#888888")))
		road.add_child(UITheme.chip(("✓ " if on else "") + str(e.get("name", "")), col if on else Palette.TEXT_MUTED))
	box.add_child(road)
	var nxt = d.get("next")
	box.add_child(UITheme.label("繁荣度 %d%s" % [int(float(d.get("score", 0))), ("  ·  下一纪元「%s」需要 %d" % [str(nxt["name"]), int(nxt["score"])]) if nxt is Dictionary else "  ·  已达最高纪元"],
		"TitleLabel", 15, Palette.GOLD))
	# 繁荣度曲线
	var hist: Array = d.get("score_hist", [])
	if hist.size() >= 2:
		var line := "▁▂▃▄▅▆▇█"
		var mx := 1.0
		for p in hist:
			mx = maxf(mx, float(p.get("score", 0)))
		var s := ""
		for p in hist:
			s += line[clampi(int(float(p.get("score", 0)) / mx * 7.0), 0, 7)]
		box.add_child(UITheme.label("近期走势  " + s, "", 14, Palette.ACCENT))
	# 已解锁设施
	var cat: Dictionary = d.get("catalog", {})
	var cl := UITheme.label("可建设施：" + "、".join(cat.values()), "MutedLabel")
	cl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(cl)
	box.add_child(W.divider())
	# 献策
	box.add_child(UITheme.label("💡 向规划院献策（下次会议会参考）", "TitleLabel", 15))
	var ih := W.hbox(8)
	var input := LineEdit.new()
	input.placeholder_text = "例如：希望在河边建一座空中花园 / 多建些人才公寓"
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.max_length = 100
	ih.add_child(input)
	ih.add_child(W.button("提交", func():
		if input.text.strip_edges() != "":
			on_suggest.call(input.text.strip_edges())
			input.text = "", "AccentButton"))
	box.add_child(ih)
	for s2 in d.get("suggestions", []):
		box.add_child(UITheme.label("  · %s：%s" % [str(s2.get("name", "")), str(s2.get("text", ""))], "MutedLabel"))
	if d.get("busy", false):
		box.add_child(UITheme.label("⏳ 规划院正在开会……", "", 13, Palette.ACCENT))
	box.add_child(W.divider())
	# 会议历史
	box.add_child(UITheme.label("🏛 规划会议纪要", "TitleLabel", 16))
	for c in d.get("councils", []):
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.accent_box(Color(Palette.ACCENT, 0.05), Color(Palette.ACCENT, 0.35), 12, 12, 10))
		var v := W.vbox(3)
		v.add_child(UITheme.label("第 %d 期 · 第 %d 天 · 「%s」 %s" % [int(c.get("no", 0)), int(c.get("day", 0)), str(c.get("vision", "")),
			"🤖" if str(c.get("source", "")) == "llm" else "⚙"], "TitleLabel", 14, Palette.GOLD))
		var nr := UITheme.label(str(c.get("narrative", "")), "DimLabel")
		nr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(nr)
		var items := []
		for b in c.get("built", []):
			items.append(str(b.get("name", "")))
		if not items.is_empty():
			v.add_child(UITheme.label("🏗 " + "、".join(items), "", 13, Palette.GOOD))
		for n in c.get("notes", []):
			v.add_child(UITheme.label("✦ " + str(n), "", 12, Palette.ACCENT))
		card.add_child(v)
		box.add_child(card)
	# 科技
	var techs: Array = d.get("techs", [])
	if not techs.is_empty():
		box.add_child(W.divider())
		box.add_child(UITheme.label("🔬 科技突破", "TitleLabel", 16))
		for t in techs:
			var eff := []
			for k in (t.get("effect", {}) as Dictionary):
				eff.append("%s+%s" % [k, str(t["effect"][k])])
			var tl := UITheme.label("第 %d 天  %s — %s  (%s)" % [int(t.get("day", 0)), str(t.get("name", "")), str(t.get("desc", "")), ", ".join(eff)], "", 13)
			tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(tl)


