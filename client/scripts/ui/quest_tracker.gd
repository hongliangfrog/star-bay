extends Control
## 成长追踪器（v5）：右侧常驻卡片（等级 / 经验条 / 新手引导当前步骤 / 每日目标），
## 以及成就 / 升级 / 里程碑的中央奖章演出。数据来自服务器 progress_state / progress_event。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const HudLayout := preload("res://scripts/ui/hud_layout.gd")   # v82（D6a）：HUD 分区（HudZones 独立层）

var sfx: Node
var _card: PanelContainer
var _lv: Label
var _title: Label
var _xp: ProgressBar
var _xp_lbl: Label
var _tut_box: VBoxContainer
var _tut_title: Label
var _tut_text: Label
var _tut_prog: Label
var _daily_box: VBoxContainer
var _collapsed := false
var _body: VBoxContainer
var _queue: Array = []
var _showing := false
var _story_box: VBoxContainer
var _story_title: Label
var _story_obj: Label


func set_story(d: Dictionary) -> void:
	var obj = d.get("objective")
	_story_box.visible = not bool(d.get("done", false)) and str(d.get("chapter", "")) != ""
	_story_title.text = "📖 %s · %s" % [str(d.get("story", "")), str(d.get("chapter", ""))]
	if obj is Dictionary:
		var t := "◆ " + str(obj.get("text", ""))
		if int(obj.get("count", 1)) > 1:
			t += "  %d/%d" % [int(obj.get("progress", 0)), int(obj.get("count", 1))]
		_story_obj.text = t
	else:
		_story_obj.text = "……"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.78), 16, ArtStyle.sw("white", 0.12), 12))
	# v82（D6a，HudZones 方案落地）：旧 tracker 内的 anchor/offset（§6.2 允许删除，原值）：
	#   anchor_left=anchor_right=1.0; offset_left=-300; offset_right=-18; offset_top=120（offset_bottom 未设）；见末尾迁入 TR 区
	_card.mouse_filter = Control.MOUSE_FILTER_PASS
	var v := W.vbox(8)
	var h := W.hbox(8)
	_lv = UITheme.label("Lv.1", "HeadLabel", 18, Palette.GOLD)
	h.add_child(_lv)
	_title = UITheme.label("新来的", "DimLabel")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_title)
	h.add_child(W.button("▾", _toggle, "IconButton", "收起 / 展开（O）"))
	v.add_child(h)
	_xp = ProgressBar.new()
	_xp.custom_minimum_size = Vector2(0, 6)
	_xp.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = ArtStyle.sw("white", 0.08)
	bg.set_corner_radius_all(3)
	var fg := StyleBoxFlat.new()
	fg.bg_color = Palette.GOLD
	fg.set_corner_radius_all(3)
	_xp.add_theme_stylebox_override("background", bg)
	_xp.add_theme_stylebox_override("fill", fg)
	v.add_child(_xp)
	_xp_lbl = UITheme.label("", "MutedLabel")
	v.add_child(_xp_lbl)
	_body = W.vbox(8)
	# v7：主线剧情
	_story_box = W.vbox(3)
	var sh := W.hbox(6)
	_story_title = UITheme.label("📖 剧情", "CapsLabel", 12, Palette.GOLD)
	sh.add_child(_story_title)
	_story_box.add_child(sh)
	_story_obj = UITheme.label("", "TitleLabel", 14, Palette.GOLD)
	_story_obj.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story_obj.custom_minimum_size = Vector2(250, 0)
	_story_box.add_child(_story_obj)
	_story_box.visible = false
	_body.add_child(_story_box)
	# 新手引导
	_tut_box = W.vbox(3)
	var th := W.hbox(6)
	th.add_child(UITheme.label("📘 新手引导", "CapsLabel"))
	_tut_prog = UITheme.label("", "MutedLabel")
	th.add_child(W.spacer())
	th.add_child(_tut_prog)
	_tut_box.add_child(th)
	_tut_title = UITheme.label("", "TitleLabel", 15, Palette.ACCENT)
	_tut_box.add_child(_tut_title)
	_tut_text = UITheme.label("", "DimLabel")
	_tut_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_text.custom_minimum_size = Vector2(250, 0)
	_tut_box.add_child(_tut_text)
	_body.add_child(_tut_box)
	# 每日目标
	var dh := UITheme.label("🎯 今日目标", "CapsLabel")
	_body.add_child(dh)
	_daily_box = W.vbox(3)
	_body.add_child(_daily_box)
	v.add_child(_body)
	_card.add_child(v)
	# v82（D6a）：_card 迁入 HudLayout「TR 右上」区，排在 minimap（mm_panel，索引 0）之后；
	#   显隐由 follow 跟随 tracker 自身 visible（life_mode enter/exit 直接改它，visibility_changed 可靠）。
	var _trz := HudLayout.zone("TR")
	if _trz != null:
		_card.custom_minimum_size = Vector2(282, 0)   # v82：保持原宽 300-18=282
		_card.size_flags_horizontal = Control.SIZE_SHRINK_END
		_trz.add_child(_card)
		_trz.move_child(_card, 1)                     # v82：紧跟 minimap
		HudLayout.follow(_card, self)
	else:
		# 回退：分区未就绪时按原方式挂 tracker 右上（原值见上方注释）
		_card.anchor_left = 1.0
		_card.anchor_right = 1.0
		_card.offset_left = -300
		_card.offset_right = -18
		_card.offset_top = 120
		add_child(_card)
	State.server_msg.connect(_on_msg)
	refresh()


func refresh() -> void:
	TownClient.request("get_view", {"system": "progress", "name": "state"}, func(m):
		if m.get("data") is Dictionary:
			_render(m["data"]))
	_refresh_hearts()


func _toggle() -> void:
	_collapsed = not _collapsed
	_body.visible = not _collapsed


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"progress_state":
			_render(m)
		"progress_event":
			_event(m)
		"words_quests":
			_render_hearts(m.get("quests", []))
		"words_moved", "words_solved":
			_refresh_hearts()


# ------------------------------------------------------------ v12：今日心结 ----
var _hearts_box: VBoxContainer


func _refresh_hearts() -> void:
	TownClient.request("get_view", {"system": "words", "name": "quests"}, func(m):
		var d = m.get("data")
		if d is Dictionary:
			_render_hearts(d.get("quests", [])))


func _render_hearts(qs: Array) -> void:
	if _hearts_box == null:
		_hearts_box = W.vbox(3)
		_body.add_child(_hearts_box)
		_body.move_child(_hearts_box, mini(1, _body.get_child_count() - 1))
	W.clear(_hearts_box)
	if qs.is_empty():
		_hearts_box.visible = false
		return
	_hearts_box.visible = true
	_hearts_box.add_child(UITheme.label("💭 今天大家的心结", "CapsLabel", 12, Palette.LOVE))
	for q in qs:
		var solved := bool(q.get("solved", false))
		var txt := "%s %s：%s" % ["✨" if solved else "▫", str(q.get("name", "")), str(q.get("title", ""))]
		if not solved and int(q.get("progress", 0)) > 0:
			txt += "  %d%%" % int(q.get("progress", 0))
		var l := UITheme.label(txt, "", 13, Palette.GOOD if solved else Palette.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(250, 0)
		l.tooltip_text = str(q.get("hint", ""))
		_hearts_box.add_child(l)


func _render(d: Dictionary) -> void:
	_lv.text = "Lv.%d" % int(d.get("level", 1))
	_title.text = str(d.get("title", ""))
	var need := maxf(1.0, float(d.get("xp_need", 100)))
	_xp.max_value = need
	var tw := create_tween()
	tw.tween_property(_xp, "value", float(d.get("xp", 0)), 0.4)
	var ach: Dictionary = d.get("achievements", {})
	_xp_lbl.text = "经验 %d / %d    🏅 成就 %d/%d" % [int(d.get("xp", 0)), int(need), int(ach.get("unlocked", 0)), int(ach.get("total", 0))]
	var tut = d.get("tutorial")
	_tut_box.visible = tut is Dictionary
	if tut is Dictionary:
		_tut_title.text = str(tut.get("title", ""))
		_tut_text.text = str(tut.get("text", ""))
		var cnt := int(tut.get("count", 1))
		_tut_prog.text = "%d/%d · 进度 %d/%d" % [int(tut.get("index", 0)) + 1, int(tut.get("total", 1)), mini(int(tut.get("progress", 0)), cnt), cnt]
	W.clear(_daily_box)
	for g in d.get("daily", []):
		var done := bool(g.get("done", false))
		var l := UITheme.label("%s %s  %d/%d" % ["✅" if done else "▫", str(g.get("text", "")), int(g.get("progress", 0)), int(g.get("count", 1))],
			"", 13, Palette.GOOD if done else Palette.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(250, 0)
		_daily_box.add_child(l)
	if d.get("daily_bonus", false):
		_daily_box.add_child(UITheme.label("🎉 今日全部完成", "", 13, Palette.GOLD))


func _event(m: Dictionary) -> void:
	var kind := str(m.get("kind", ""))
	match kind:
		"achievement", "level":
			_queue.append(m)
			_next_medal()
		"tutorial":
			if sfx:
				sfx.play("success")
			State.toast.emit("📘 " + str(m.get("text", "")) + _reward_text(m.get("reward", {})), "ok")
			FX.flash(_card, Color(1.4, 1.4, 1.0))
		"daily":
			if sfx:
				sfx.play("coin")
			State.toast.emit("🎯 " + str(m.get("text", "")) + _reward_text(m.get("reward", {})), "ok")
		"milestone":
			if sfx:
				sfx.play("notify")
			State.toast.emit("💛 " + str(m.get("text", "")), "ok")
		"daily_new":
			State.toast.emit("☀ " + str(m.get("text", "")), "info")


static func _reward_text(rw) -> String:
	if not (rw is Dictionary) or rw.is_empty():
		return ""
	var parts := []
	if int(rw.get("xp", 0)) > 0:
		parts.append("+%d 经验" % int(rw["xp"]))
	if float(rw.get("money", 0)) > 0:
		parts.append("+%d 镇币" % int(rw["money"]))
	return "（%s）" % "，".join(parts) if not parts.is_empty() else ""


## 中央奖章演出（成就 / 升级），多个排队依次播放
func _next_medal() -> void:
	if _showing or _queue.is_empty():
		return
	_showing = true
	var m: Dictionary = _queue.pop_front()
	var is_lv := str(m.get("kind", "")) == "level"
	if sfx:
		sfx.play("level" if is_lv else "achievement")
	var p := PanelContainer.new()
	var col := Palette.GOLD if is_lv else Palette.ACCENT
	var sb := UITheme.panel_box(ArtStyle.sw("deep_navy", 0.95), 22, col, 20)
	sb.shadow_size = 40
	sb.shadow_color = Color(col, 0.35)
	p.add_theme_stylebox_override("panel", sb)
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.24
	p.anchor_bottom = 0.24
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := W.vbox(4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var cap := UITheme.label("升级！" if is_lv else "成就解锁 · " + str(m.get("cat", "")), "CapsLabel", 13, col)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)
	var icon := UITheme.label("⭐" if is_lv else str(m.get("icon", "🏅")), "", 54)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(icon)
	var nm := UITheme.label(("Lv.%d  %s" % [int(m.get("level", 1)), str(m.get("title", ""))]) if is_lv else str(m.get("name", "")), "HeadLabel", 26)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(nm)
	var ds := str(m.get("desc", "")) if not is_lv else ("获得升级补贴 %d 镇币" % int(float(m.get("money", 0))) if float(m.get("money", 0)) > 0 else "继续加油！")
	var dl := UITheme.label(ds, "DimLabel", 14)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(dl)
	p.add_child(v)
	p.custom_minimum_size = Vector2(360, 0)
	add_child(p)
	p.pivot_offset = Vector2(180, 80)
	p.scale = Vector2(0.6, 0.6)
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "scale", Vector2.ONE, 0.45)
	tw.tween_property(p, "modulate:a", 1.0, 0.25)
	tw.chain().tween_interval(2.4)
	tw.chain().tween_property(p, "modulate:a", 0.0, 0.4)
	tw.chain().tween_callback(_medal_done.bind(p))


func _medal_done(p: Control) -> void:
	p.queue_free()
	_showing = false
	_next_medal()
