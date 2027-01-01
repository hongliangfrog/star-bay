extends Control
## 生活模式 HUD（游戏级）：
##   左上  昼夜表盘 + 时间日期天气 + 钱包（数字滚动）+ 职业
##   左下  需求圆环 ×6（低于 25 时红色呼吸）
##   右上  目标追踪（人生目标 + 今日日常）
##   右下  车速仪表（驾驶时）
##   顶部  快进横幅（电影黑边 + 边缘呼吸光）
##   中上  NPC 搭话气泡；底部  操作提示
##   全屏  可读性暗角；每日结算卡片

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const HudLayout := preload("res://scripts/ui/hud_layout.gd")   # v82（D7）：状态区迁入 HUD 分区
const VIGNETTE := preload("res://shaders/ui_vignette.gdshader")

const NEEDS := ["hunger", "energy", "social", "fun", "hygiene", "safety"]

var _vignette: ColorRect
var _vmat: ShaderMaterial
var _clock: Label
var _ampm: Label
var _date: Label
var _weather: Label
var _dial: FX.DayDial
var _money: FX.Counter
var _job: Label
var _rings: Dictionary = {}
var _ring_vals: Dictionary = {}
var _speedo_box: Control
var _speedo: FX.Speedometer
var _ff_top: ColorRect
var _ff_bot: ColorRect
var _ff_box: PanelContainer
var _ff_lbl: Label
var _ff_bar: FX.SmoothBar
var _ff_total := 1.0
var _hints: HBoxContainer
# v11：沉浸 HUD 需要淡入淡出的次要元素
var money_row: Control
var money_divider: Control
var needs_box: Control
var _last_money := -1.0
signal money_changed
var _summary: Control
var _phone_badge: PanelContainer
var _phone_lbl: Label
var _approach: PanelContainer
var _approach_lbl: RichTextLabel
var _approach_por: FX.Portrait
var _tracker: VBoxContainer
var _tracker_box: PanelContainer
var _refresh := 0.0
var _quest_refresh := 0.0
var ff_until := 0.0
var _vstrength := 0.34
var _vpulse := 0.0


func _set_pulse(x: float) -> void:
	_vpulse = x
	_vmat.set_shader_parameter("pulse", x)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ---- 暗角 ----
	_vignette = ColorRect.new()
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vmat = ShaderMaterial.new()
	_vmat.shader = VIGNETTE
	_vignette.material = _vmat
	add_child(_vignette)
	_build_status()
	_build_needs()
	_build_tracker()
	_build_speedo()
	_build_ff()
	_build_approach()
	_build_hints()
	State.server_msg.connect(_on_msg)


# ------------------------------------------------------------ 构建 ----
func _build_status() -> void:
	var box := W.glass_panel(14, 20)
	# v82（D7，HudZones 方案落地）：状态区根控件迁入「TL 左上」区。
	#   旧定位（zone 为 null 的回退分支里恢复）：box.position = Vector2(18, 18)；
	#   TL 区原点即 UITheme.SAFE(18,18)、容器宽 300 与本卡 custom_minimum_size.x 一致，视觉吻合。
	#   显隐跟随本 life_hud（life_mode.gd L247/L279 直接改 life_hud.visible，visibility_changed 可触发）。
	box.custom_minimum_size = Vector2(300, 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := W.vbox(6)
	var top := W.hbox(12)
	_dial = FX.DayDial.new(Vector2(86, 48))
	top.add_child(_dial)
	var tv := W.vbox(0)
	var th := W.hbox(4)
	_clock = UITheme.label("--:--", "DisplayLabel", 34)
	th.add_child(_clock)
	_ampm = UITheme.label("", "CapsLabel")
	_ampm.size_flags_vertical = Control.SIZE_SHRINK_END
	th.add_child(_ampm)
	tv.add_child(th)
	_date = UITheme.label("", "DimLabel")
	tv.add_child(_date)
	top.add_child(tv)
	top.add_child(W.spacer())
	_weather = UITheme.label("☀️", "", 26)
	top.add_child(_weather)
	v.add_child(top)
	money_divider = W.divider()
	v.add_child(money_divider)
	var mh := W.hbox(8)
	money_row = mh
	mh.add_child(UITheme.label("💰", "", 16))
	_money = FX.Counter.new()
	_money.theme_type_variation = "MoneyLabel"
	_money.add_theme_font_size_override("font_size", 19)
	_money.suffix = "  镇币"
	mh.add_child(_money)
	mh.add_child(W.spacer())
	_job = UITheme.label("", "DimLabel")
	mh.add_child(_job)
	v.add_child(mh)
	box.add_child(v)
	var _tlz := HudLayout.zone("TL")
	if _tlz != null:
		box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN   # v82：TL 区为 VBox，靠左保持原位置
		_tlz.add_child(box)
		HudLayout.follow(box, self)
	else:
		# 回退：分区未就绪时按原方式挂本控件（v82 原值：position (18,18)）
		box.position = Vector2(18, 18)
		add_child(box)
	# 手机未读徽章
	_phone_badge = PanelContainer.new()
	_phone_badge.add_theme_stylebox_override("panel", UITheme.outline_box(Color(Palette.LOVE, 0.9), Palette.LOVE.lightened(0.3), 14, 12, 5))
	_phone_badge.position = Vector2(22, 158)
	_phone_lbl = UITheme.label("", "", 13, Palette.TEXT_DARK)
	_phone_lbl.add_theme_font_override("font", UITheme.font(700))
	_phone_badge.add_child(_phone_lbl)
	_phone_badge.visible = false
	_phone_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_phone_badge)


func _build_needs() -> void:
	var box := W.glass_panel(10, 20)
	needs_box = box
	box.anchor_top = 1
	box.anchor_bottom = 1
	box.offset_left = 18
	box.offset_top = -104
	box.offset_bottom = -44
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := W.hbox(10)
	for k in NEEDS:
		var ring := FX.NeedRing.new(Palette.NEED_ICONS[k], Palette.NEED_COLORS[k], 44)
		ring.tooltip_text = Palette.NEED_NAMES[k]
		_rings[k] = ring
		h.add_child(ring)
	box.add_child(h)
	add_child(box)


func _build_tracker() -> void:
	_tracker_box = W.glass_panel(14, 18)
	_tracker_box.anchor_left = 1
	_tracker_box.anchor_right = 1
	_tracker_box.offset_left = -300
	_tracker_box.offset_right = -18
	_tracker_box.offset_top = 18
	_tracker_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tracker = W.vbox(6)
	_tracker_box.add_child(_tracker)
	add_child(_tracker_box)


func _build_speedo() -> void:
	_speedo_box = Control.new()
	_speedo_box.anchor_left = 1
	_speedo_box.anchor_right = 1
	_speedo_box.anchor_top = 1
	_speedo_box.anchor_bottom = 1
	_speedo_box.offset_left = -226
	_speedo_box.offset_right = -26
	_speedo_box.offset_top = -226
	_speedo_box.offset_bottom = -26
	_speedo_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speedo = FX.Speedometer.new()
	_speedo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_speedo_box.add_child(_speedo)
	_speedo_box.visible = false
	add_child(_speedo_box)


func _build_ff() -> void:
	# 电影黑边
	_ff_top = ColorRect.new()
	_ff_top.color = ArtStyle.sw("black", 0.85)
	_ff_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_ff_top.offset_bottom = 0
	_ff_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ff_top)
	_ff_bot = ColorRect.new()
	_ff_bot.color = ArtStyle.sw("black", 0.85)
	_ff_bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_ff_bot.offset_top = 0
	_ff_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ff_bot)
	_ff_box = PanelContainer.new()
	_ff_box.add_theme_stylebox_override("panel", UITheme.outline_box(ArtStyle.sw("deep_navy", 0.9), Color(Palette.ACCENT, 0.5), 16, 22, 12))
	_ff_box.anchor_left = 0.5
	_ff_box.anchor_right = 0.5
	_ff_box.offset_left = -210
	_ff_box.offset_right = 210
	_ff_box.offset_top = 70
	var v := W.vbox(8)
	var fh := W.hbox(12)
	_ff_lbl = UITheme.label("⏩  时光飞逝", "TitleLabel")
	_ff_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fh.add_child(_ff_lbl)
	fh.add_child(W.button("停止  Esc", func(): TownClient.send({"type": "fast_forward", "minutes": 0}), "TabButton"))
	v.add_child(fh)
	_ff_bar = FX.SmoothBar.new(0, Palette.ACCENT, 5.0)
	_ff_bar.custom_minimum_size = Vector2(0, 6)
	v.add_child(_ff_bar)
	_ff_box.add_child(v)
	_ff_box.visible = false
	add_child(_ff_box)


func _build_approach() -> void:
	_approach = PanelContainer.new()
	_approach.add_theme_stylebox_override("panel", UITheme.outline_box(ArtStyle.sw("deep_navy", 0.92), Color(Palette.ACCENT_2, 0.55), 18, 14, 10))
	_approach.anchor_left = 0.5
	_approach.anchor_right = 0.5
	_approach.anchor_top = 0.22
	_approach.anchor_bottom = 0.22
	_approach.offset_left = -260
	_approach.offset_right = 260
	_approach.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := W.hbox(12)
	_approach_por = FX.Portrait.new({}, 44)
	h.add_child(_approach_por)
	_approach_lbl = W.rich("", true, 15)
	_approach_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_approach_lbl)
	_approach.add_child(h)
	_approach.visible = false
	add_child(_approach)


func _build_hints() -> void:
	_hints = W.hbox(16)
	_hints.anchor_left = 0.5
	_hints.anchor_right = 0.5
	_hints.anchor_top = 1
	_hints.anchor_bottom = 1
	_hints.offset_top = -34
	_hints.offset_bottom = -12
	_hints.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in [["WASD", "移动"], ["空格", "跳"], ["E", "互动"], ["G", "表情"], ["Enter", "附近说话"], ["L", "任务日志"], ["P", "手机"], ["Tab", "观察者"]]:
		if k[0] == "F" and not Tuning.feature("vehicles"):
			continue
		_hints.add_child(W.key_hint(k[0], k[1]))
	add_child(_hints)


func hints_node() -> Control:
	return _hints


func tracker_node() -> Control:
	return _tracker_box


# ------------------------------------------------------------ 每帧 ----
func _process(delta: float) -> void:
	if not visible or not State.ready_world:
		return
	var m := int(fmod(State.game_t, 1440.0))
	var hh := m / 60
	_clock.text = "%02d:%02d" % [hh, m % 60]
	_ampm.text = _part_of_day(hh)
	_dial.set_hour(m / 60.0, int(State.time.get("season", 0)))
	_refresh += delta
	_quest_refresh += delta
	if _refresh > 1.0:
		_refresh = 0.0
		var season := int(State.time.get("season", 0))
		_date.text = "%s · %s季" % [State.time.get("date", ""), ["春", "夏", "秋", "冬"][clampi(season, 0, 3)]]
		_date.add_theme_color_override("font_color", Palette.SEASON_COLORS[clampi(season, 0, 3)].lerp(Palette.TEXT_DIM, 0.35))
		var wk := str(State.weather.get("kind", "sunny"))
		_weather.text = Palette.WEATHER_ICON.get(wk, "☀️")
		_weather.tooltip_text = "%s %d℃" % [Palette.WEATHER_NAME.get(wk, ""), int(float(State.weather.get("temp", 18)))]
		var a: Dictionary = State.agents.get(State.player_id, {})
		_money.set_target(float(a.get("money", 0)))
		var mv := float(a.get("money", 0))
		if _last_money >= 0.0 and absf(mv - _last_money) >= 1.0:
			Juice.coins(mv - _last_money)
			money_changed.emit()
		_last_money = mv
		_job.text = str(a.get("job", ""))
		if ff_until > 0 and State.game_t >= ff_until:
			_set_ff(false)
			ff_until = 0
		TownClient.request("get_view", {"system": "player", "name": "player"}, _on_player)
	if _quest_refresh > 4.0:
		_quest_refresh = 0.0
		TownClient.request("get_view", {"system": "quest", "name": "quests"}, _on_quests)
	if _ff_box.visible:
		var left := maxf(0, ff_until - State.game_t)
		_ff_lbl.text = "⏩  时光飞逝 · 还剩 %d 分钟" % int(left)
		_ff_bar.set_value(clampf((1.0 - left / maxf(1.0, _ff_total)) * 100.0, 0, 100))
	# 暗角：夜晚略重
	var night := 1.0 if (hh < 6 or hh >= 19) else 0.0
	_vstrength = lerpf(_vstrength, 0.30 + night * 0.12, delta)
	_vmat.set_shader_parameter("strength", _vstrength)


func _part_of_day(h: int) -> String:
	if h < 5:
		return "深夜"
	if h < 8:
		return "清晨"
	if h < 11:
		return "上午"
	if h < 13:
		return "中午"
	if h < 17:
		return "下午"
	if h < 19:
		return "傍晚"
	return "夜晚"


func _on_player(m: Dictionary) -> void:
	var d = m.get("data")
	if not (d is Dictionary) or not (d.get("player") is Dictionary):
		return
	var needs: Dictionary = d["player"].get("needs", {})
	for k in _rings:
		var v := float(needs.get(k, 0))
		(_rings[k] as FX.NeedRing).set_value(v)
		(_rings[k] as FX.NeedRing).tooltip_text = "%s  %d / 100" % [Palette.NEED_NAMES[k], int(v)]
	var car = d["player"].get("car")
	if car is Dictionary:
		_speedo.fuel = float(car.get("fuel", 100))


var _quests_sig := 0


func _on_quests(m: Dictionary) -> void:
	var d = m.get("data")
	if not (d is Dictionary):
		return
	# v25：内容没变就不重建
	var sig := hash([d.get("goal_info"), d.get("progress"), d.get("daily"), d.get("favors")])
	if sig == _quests_sig:
		return
	_quests_sig = sig
	W.clear(_tracker)
	_tracker.add_child(W.section("目标", Palette.GOLD))
	var gi = d.get("goal_info")
	if gi is Dictionary:
		var prog: Array = d.get("progress", [])
		var steps: Array = gi.get("steps", [])
		var done := 0
		for p in prog:
			done += 1 if p else 0
		var gh := W.hbox(6)
		gh.add_child(UITheme.label("🎯", "", 14))
		var gl := UITheme.label(str(gi.get("name", "")), "", 14, Palette.GOLD)
		gl.add_theme_font_override("font", UITheme.font(700))
		gh.add_child(gl)
		gh.add_child(W.spacer())
		gh.add_child(UITheme.label("%d/%d" % [done, steps.size()], "NumLabel", 12, Palette.TEXT_DIM))
		_tracker.add_child(gh)
		for i in steps.size():
			if i < prog.size() and prog[i]:
				continue
			_tracker.add_child(_track_line(str(steps[i]), false, Palette.TEXT))
			break
	else:
		_tracker.add_child(UITheme.label("按 P 打开手机，选择一个人生目标", "DimLabel"))
	for q in d.get("daily", []):
		_tracker.add_child(_track_line(str(q.get("text", "")), bool(q.get("done")), Palette.TEXT_DIM))
	var n := 0
	for f in d.get("favors", []):
		if f.get("done") or not f.get("accepted"):
			continue
		n += 1
		if n > 2:
			break
		_tracker.add_child(_track_line("📌 %s（%s）" % [f.get("title", ""), f.get("from_name", "")], false, Palette.ACCENT_2))


func _track_line(text: String, done: bool, col: Color) -> Control:
	var h := W.hbox(8)
	var dot := UITheme.label("✔" if done else "◇", "", 12, Palette.GOOD if done else col)
	h.add_child(dot)
	var l := UITheme.label(text, "", 12, Palette.TEXT_MUTED if done else col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	return h


func set_speed(kmh: float, visible_: bool) -> void:
	if visible_ != _speedo_box.visible:
		_speedo_box.visible = visible_
		if visible_:
			FX.pop_in(_speedo_box)
	if visible_:
		_speedo.set_speed(kmh)


func set_unread(n: int) -> void:
	_phone_badge.visible = n > 0
	_phone_lbl.text = "📱  %d 条新消息 · P" % n


func _set_ff(on: bool) -> void:
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var bar_h := 54.0 if on else 0.0
	tw.tween_property(_ff_top, "offset_bottom", bar_h, 0.45)
	tw.tween_property(_ff_bot, "offset_top", -bar_h, 0.45)
	tw.tween_method(_set_pulse, _vpulse, 1.0 if on else 0.0, 0.5)
	if on and not _ff_box.visible:
		_ff_box.visible = true
		FX.slide_in(_ff_box, Vector2(0, -20))
	elif not on and _ff_box.visible:
		var t2 := create_tween()
		t2.tween_property(_ff_box, "modulate:a", 0.0, 0.25)
		t2.tween_callback(func(): _ff_box.visible = false; _ff_box.modulate.a = 1.0)
	_hints.visible = not on


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type")):
		"fast_forward":
			ff_until = float(m.get("until", 0))
			if ff_until > 0:
				_ff_total = maxf(1.0, float(m.get("minutes", ff_until - State.game_t)))
			_set_ff(ff_until > 0)
		"notification":
			var kind := str(m.get("kind"))
			State.toast.emit(str(m.get("text", "")), "error" if kind == "fine" else ("quest" if kind == "quest" else "ok"))
		"npc_approach":
			_show_approach(str(m.get("id", "")), str(m.get("name", "")), str(m.get("text", "")))
		"day_summary":
			_show_summary(m.get("summary", {}))
		"quest_update":
			var q: Dictionary = m.get("quest", {})
			if q.get("done") and not q.get("expired"):
				State.toast.emit("完成委托：%s" % q.get("title", ""), "quest")
			elif not q.get("done") and not q.get("accepted"):
				State.toast.emit("%s 有事想拜托你 · 打开手机「目标」查看" % q.get("from_name", ""), "info")
			_quest_refresh = 99.0


func _show_approach(aid: String, name: String, text: String) -> void:
	_approach_por.look = State.appearance.get(aid, {})
	_approach_por.queue_redraw()
	_approach_lbl.text = "[b][color=#ffd18a]%s[/color][/b]\n%s  [color=#6b7688]· 靠近按 E 回应[/color]" % [W.esc(name), W.esc(text)]
	_approach.visible = true
	_approach.modulate.a = 1.0
	FX.slide_in(_approach, Vector2(0, -14))
	var tw := create_tween()
	tw.tween_interval(5.5)
	tw.tween_property(_approach, "modulate:a", 0.0, 0.6)
	tw.tween_callback(func(): _approach.visible = false)


# ------------------------------------------------------------ 日结算 ----
func _show_summary(s: Dictionary) -> void:
	if _summary:
		_summary.queue_free()
	_summary = Control.new()
	_summary.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_summary.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = ArtStyle.sw("black", 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_summary.add_child(dim)
	var card := W.modal_panel(26, 24)
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.offset_left = -300
	card.offset_right = 300
	card.offset_top = -260
	card.offset_bottom = 260
	var v := W.vbox(12)
	var hdr := W.vbox(2)
	hdr.add_child(UITheme.label("DAY %d" % int(s.get("day", 0)), "CapsLabel", 12, Palette.ACCENT))
	hdr.add_child(UITheme.label("🌙  今日小结", "HeadLabel", 26))
	v.add_child(hdr)
	var kp := W.hbox(10)
	kp.add_child(W.kpi("现金", W.fmt_money(float(s.get("money", 0))), Palette.GOLD, "", "💰"))
	kp.add_child(W.kpi("存款", W.fmt_money(float(s.get("deposit", 0))), Palette.TEXT, "", "🏦"))
	kp.add_child(W.kpi("幸福度", str(s.get("happiness", 0)), Palette.level_color(float(s.get("happiness", 0))), "", "😊"))
	v.add_child(kp)
	v.add_child(W.section("今天做了什么", Palette.ACCENT))
	var list := W.vbox(4)
	var items: Array = s.get("items", [])
	for it in items:
		var h := W.hbox(10)
		h.add_child(UITheme.label(str(it.get("time", "")), "NumLabel", 12, Palette.ACCENT))
		# 1.2 修复：自动换行的 Label 在横排里被压成 0 高，长句整行看不见（试玩截图：两行只剩「08:00」）
		var l := W.rich(W.esc(str(it.get("text", ""))), true, 13)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		list.add_child(h)
	if items.is_empty():
		list.add_child(UITheme.label("平平淡淡的一天。", "DimLabel"))
	var sc := W.scroll(list)
	sc.custom_minimum_size = Vector2(0, 150)
	v.add_child(sc)
	var fr: Array = s.get("top_friends", [])
	if not fr.is_empty():
		v.add_child(W.section("最亲近的人", Palette.LOVE))
		var fh := W.hbox(14)
		for x in fr:
			var col := W.vbox(2)
			col.alignment = BoxContainer.ALIGNMENT_CENTER
			var aid := _find_agent(str(x["name"]))
			var p := W.portrait_for(aid, 46) if aid != "" else W.avatar(str(x["name"]), Palette.ACCENT, 46)
			p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			col.add_child(p)
			var nl := UITheme.label(str(x["name"]), "", 12)
			nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(nl)
			var al := UITheme.label("♥ %d" % int(x.get("affinity", 0)), "NumLabel", 11, Palette.LOVE)
			al.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(al)
			fh.add_child(col)
		v.add_child(fh)
	if int(s.get("quests_open", 0)) > 0:
		v.add_child(UITheme.label("📌 还有 %d 件委托没完成" % int(s["quests_open"]), "", 13, Palette.ACCENT_2))
	var bh := W.hbox(8)
	bh.add_child(W.spacer())
	bh.add_child(W.button("迎接新的一天  →", _close_summary, "AccentButton"))
	v.add_child(bh)
	card.add_child(v)
	_summary.add_child(card)
	add_child(_summary)
	FX.pop_in(card, 0.3)
	FX.stagger(list.get_children(), 0.05)


func _find_agent(name: String) -> String:
	for aid in State.agents:
		if str(State.agents[aid].get("name", "")) == name:
			return str(aid)
	return ""


func _close_summary() -> void:
	if _summary:
		FX.fade_out_free(_summary, 0.25)
		_summary = null


