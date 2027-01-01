extends Control
## 星湾保卫战 HUD（v17，对标魔兽的战斗信息层次）：
##   中央准星（命中时变红扩张）· 左下 生命 / 载具耐久 · 右下 武器 + 弹药 · 顶部 潮次 + 剩余敌人 + 计时
##   Boss 大血条（阶段刻度）· 左侧 宝箱热度 · 连击数 · 章回大字 · 战报面板（评级 / 数据 / 进阶按钮）· 进阶面板（U）

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

signal upgrade_pressed(key: String)
signal next_pressed
signal close_report

var _cross: Label
var _hp: ProgressBar
var _hp_lbl: Label
var _veh: ProgressBar
var _veh_lbl: Label
var _ammo: Label
var _top: Label
var _boss_box: VBoxContainer
var _boss_name: Label
var _boss_bar: ProgressBar
var _heat: Label
var _combo: Label
var _big: Label
var _report: PanelContainer
var _report_body: RichTextLabel
var _upg: PanelContainer
var _upg_list: VBoxContainer
var _stars_lbl: Label
var _hit_t := 0.0
var _rally: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cross = _lbl("＋", 34, "white")
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	_cross.offset_left = -20
	_cross.offset_top = -24
	add_child(_cross)
	# 左下：生命 / 载具
	var lb := VBoxContainer.new()
	lb.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	lb.offset_left = 24
	lb.offset_top = -120
	lb.offset_right = 360
	lb.offset_bottom = -24
	_hp_lbl = _lbl("生命", 14, "mint")
	_hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lb.add_child(_hp_lbl)
	_hp = _bar("mint")
	lb.add_child(_hp)
	_veh_lbl = _lbl("", 14, "gold")
	_veh_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lb.add_child(_veh_lbl)
	_veh = _bar("gold")
	lb.add_child(_veh)
	add_child(lb)
	_ammo = _lbl("", 26, "offwhite")
	_ammo.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_ammo.offset_left = -360
	_ammo.offset_right = -24
	_ammo.offset_top = -70
	_ammo.offset_bottom = -24
	_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_ammo)
	_top = _lbl("", 20, "offwhite")
	_top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_top.offset_left = -400
	_top.offset_right = 400
	_top.offset_top = 14
	add_child(_top)
	_boss_box = VBoxContainer.new()
	_boss_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_box.offset_left = -380
	_boss_box.offset_right = 380
	_boss_box.offset_top = 52
	_boss_name = _lbl("", 22, "coral")
	_boss_box.add_child(_boss_name)
	_boss_bar = _bar("crimson")
	_boss_bar.custom_minimum_size = Vector2(760, 16)
	_boss_box.add_child(_boss_bar)
	_boss_box.visible = false
	add_child(_boss_box)
	_heat = _lbl("", 18, "amber")
	_heat.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_heat.offset_left = 24
	_heat.offset_right = 360
	_heat.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(_heat)
	_combo = _lbl("", 34, "gold")
	_combo.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_combo.offset_left = -300
	_combo.offset_right = -40
	add_child(_combo)
	_big = _lbl("", 72, "offwhite")
	_big.set_anchors_preset(Control.PRESET_CENTER)
	_big.offset_left = -600
	_big.offset_right = 600
	_big.offset_top = -200
	_big.offset_bottom = -80
	_big.add_theme_constant_override("outline_size", 18)
	_big.modulate.a = 0.0
	add_child(_big)
	_rally = _lbl("", 20, "offwhite")
	_rally.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_rally.offset_left = -520
	_rally.offset_right = 520
	_rally.offset_top = -200
	_rally.offset_bottom = -140
	_rally.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rally.modulate.a = 0.0
	add_child(_rally)
	_build_report()
	_build_upgrades()
	_ensure_polish()      # v20：残血条 / 暗角 / 受击方向 / 击杀播报
	visible = false


func _lbl(t: String, size: int, col: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", UITheme.font(800))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", ArtStyle.sw(col))
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", ArtStyle.sw("ink", 0.8))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _bar(col: String) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(320, 12)
	var bg := StyleBoxFlat.new()
	bg.bg_color = ArtStyle.sw("black", 0.55)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = ArtStyle.sw(col)
	fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


# ------------------------------------------------------------ 更新 ----
func set_hp(v: float, m: float) -> void:
	_hp.max_value = m
	_hp.value = v
	_hp_lbl.text = "生命  %d / %d" % [int(v), int(m)]


func set_vehicle(label_text: String, v: float, m: float) -> void:
	_veh.visible = label_text != ""
	_veh_lbl.visible = label_text != ""
	if label_text != "":
		_veh.max_value = m
		_veh.value = v
		_veh_lbl.text = "%s  耐久 %d / %d" % [label_text, int(v), int(m)]


func set_ammo(text: String) -> void:
	_ammo.text = text


func set_top(text: String) -> void:
	_top.text = text


func set_boss(label_text: String, v: float, m: float) -> void:
	_boss_box.visible = label_text != ""
	if label_text != "":
		_boss_name.text = label_text
		if v < _boss_bar.value - 0.5:
			_boss_shake = 0.15           # 受击抖动
			_trail_hold = 0.5            # 残血条先停 0.5 秒再追
		_boss_bar.max_value = m
		_boss_bar.value = v
		if _trail:
			_trail.max_value = m
			if _trail.value < v:
				_trail.value = v


# ------------------------------------------------------------ v20：打磨 ----
var _trail: ProgressBar
var _trail_hold := 0.0
var _boss_shake := 0.0
var _ticks: Control
var _vig: ColorRect
var _vig_k := 0.0
var _beat_t := 0.0
var _dirs: Control
var _feed: VBoxContainer


## Boss 阶段刻度（0~1 的血量阈值，例如 [0.66, 0.33]）
func set_boss_phases(th: Array) -> void:
	_ensure_polish()
	for c in _ticks.get_children():
		c.queue_free()
	for t in th:
		var r := ColorRect.new()
		r.color = ArtStyle.sw("gold", 0.9)
		r.size = Vector2(3, 22)
		r.position = Vector2(760.0 * float(t) - 1.5, -3)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ticks.add_child(r)


func _ensure_polish() -> void:
	if _trail:
		return
	# 残血拖尾：放在主血条下面的白色条（主血条背景透明化后露出来）
	_trail = _bar("offwhite")
	_trail.custom_minimum_size = Vector2(760, 16)
	_trail.value = _boss_bar.value
	_trail.max_value = _boss_bar.max_value
	var stack := Control.new()
	stack.custom_minimum_size = Vector2(760, 16)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var idx := _boss_bar.get_index()
	_boss_box.remove_child(_boss_bar)
	_boss_box.add_child(stack)
	_boss_box.move_child(stack, idx)
	stack.add_child(_trail)
	stack.add_child(_boss_bar)
	var clear := StyleBoxEmpty.new()
	_boss_bar.add_theme_stylebox_override("background", clear)
	_trail.position = Vector2.ZERO
	_boss_bar.position = Vector2.ZERO
	_ticks = Control.new()
	_ticks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_ticks)
	# 低血量红色暗角（四边渐变）
	_vig = ColorRect.new()
	_vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nuniform float k = 0.0;\nvoid fragment(){ vec2 d = UV - 0.5; float v = smoothstep(0.25, 0.75, length(d) * 1.35); COLOR = vec4(0.75, 0.04, 0.05, v * k); }"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	_vig.material = sm
	add_child(_vig)
	move_child(_vig, 0)
	# 受击方向指示层
	_dirs = Control.new()
	_dirs.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dirs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dirs)
	# 右侧击杀播报
	_feed = VBoxContainer.new()
	_feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_feed.offset_left = -380
	_feed.offset_right = -24
	_feed.offset_top = 120
	_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_feed)


## 受击方向：ang 为攻击来源相对镜头前方的角度（弧度，0 = 正前，顺时针为正）
func hurt_from(ang: float, strength := 1.0) -> void:
	_ensure_polish()
	var l := _lbl("◆", int(34 + 20 * clampf(strength, 0, 1)), "red")
	var c := get_viewport_rect().size / 2.0
	var r := minf(c.x, c.y) * 0.42
	l.size = Vector2(60, 60)
	l.pivot_offset = l.size / 2.0
	l.position = c + Vector2(sin(ang), -cos(ang)) * r - l.size / 2.0
	l.rotation = ang
	l.scale = Vector2(1.6, 0.6)
	_dirs.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(0.35)
	tw.tween_property(l, "modulate:a", 0.0, 0.45)
	tw.tween_callback(l.queue_free)


## 击杀播报：kind = elite / boss / combo / info
func feed(text: String, kind := "info") -> void:
	_ensure_polish()
	var col: String = {"elite": "gold", "boss": "coral", "combo": "amber"}.get(kind, "offwhite")
	var l := _lbl(text, 16 if kind != "boss" else 20, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.modulate.a = 0.0
	_feed.add_child(l)
	while _feed.get_child_count() > 5:
		var o := _feed.get_child(0)
		_feed.remove_child(o)
		o.queue_free()
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 1.0, 0.15)
	tw.tween_interval(4.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


func _polish_process(delta: float) -> void:
	if _trail == null:
		return
	# 残血追赶
	_trail_hold -= delta
	if _trail_hold <= 0.0 and _trail.value > _boss_bar.value:
		_trail.value = move_toward(_trail.value, _boss_bar.value, _trail.max_value * 0.35 * delta)
	# 血条抖动
	var dx := 0.0
	if _boss_shake > 0.0:
		_boss_shake -= delta
		dx = randf_range(-4, 4)
	_boss_box.offset_left = -380 + dx
	_boss_box.offset_right = 380 + dx
	# 低血暗角 + 心跳
	var k := 0.0
	if _hp.max_value > 0.0:
		k = clampf((0.35 - _hp.value / _hp.max_value) / 0.35, 0.0, 1.0) if visible else 0.0
	_vig_k = lerpf(_vig_k, k, clampf(delta * 4.0, 0, 1))
	var beat := 1.0
	if k > 0.0:
		_beat_t += delta * (1.2 + k * 1.3)
		beat = 0.75 + 0.25 * absf(sin(_beat_t * PI))
		if fmod(_beat_t, 1.0) < delta * (1.2 + k * 1.3):
			Juice.play("error", 0.45)
	(_vig.material as ShaderMaterial).set_shader_parameter("k", _vig_k * beat * 0.85)


func set_heat(text: String) -> void:
	_heat.text = text


## v19：关卡专属目标（左侧热度提示下方）
var _bonus_lbl: Label


func set_bonus(text: String, done: bool) -> void:
	if _bonus_lbl == null:
		_bonus_lbl = _lbl("", 17, "gold")
		_bonus_lbl.set_anchors_preset(Control.PRESET_CENTER_LEFT)
		_bonus_lbl.offset_left = 24
		_bonus_lbl.offset_right = 520
		_bonus_lbl.offset_top = 34
		_bonus_lbl.offset_bottom = 60
		_bonus_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		add_child(_bonus_lbl)
	_bonus_lbl.text = ("✅ " if done else "") + text
	_bonus_lbl.add_theme_color_override("font_color", ArtStyle.sw("mint") if done else ArtStyle.sw("gold"))


func set_combo(n: int) -> void:
	_combo.text = ("连击 ×%d" % n) if n >= 3 else ""
	if n >= 3 and n % 5 == 0:
		_combo.pivot_offset = _combo.size / 2
		_combo.scale = Vector2.ONE * 1.4
		create_tween().tween_property(_combo, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK)


func hit_marker() -> void:
	_hit_t = 0.12


func _process(delta: float) -> void:
	_polish_process(delta)
	_hit_t -= delta
	_cross.add_theme_color_override("font_color", ArtStyle.sw("red") if _hit_t > 0.0 else ArtStyle.sw("white"))
	_cross.scale = Vector2.ONE * (1.35 if _hit_t > 0.0 else 1.0)


## 章回大字（梦幻西游风的标题卡）
func big(text: String, col := "offwhite", hold := 2.2) -> void:
	_big.text = text
	_big.add_theme_color_override("font_color", ArtStyle.sw(col))
	_big.pivot_offset = _big.size / 2
	_big.scale = Vector2.ONE * 1.3
	var tw := create_tween()
	tw.tween_property(_big, "modulate:a", 1.0, 0.35)
	tw.parallel().tween_property(_big, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK)
	tw.tween_interval(hold)
	tw.tween_property(_big, "modulate:a", 0.0, 0.6)


## 动员 / 台词字幕：逐句播放
func play_lines(lines: Array, gap := 2.8) -> void:
	for ln in lines:
		_rally.text = str(ln)
		var tw := create_tween()
		tw.tween_property(_rally, "modulate:a", 1.0, 0.25)
		await get_tree().create_timer(gap).timeout
		var tw2 := create_tween()
		tw2.tween_property(_rally, "modulate:a", 0.0, 0.25)
		await get_tree().create_timer(0.3).timeout


# ------------------------------------------------------------ 战报 ----
func _build_report() -> void:
	_report = PanelContainer.new()
	_report.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.95), 18, ArtStyle.sw("gold", 0.5), 22))
	_report.set_anchors_preset(Control.PRESET_CENTER)
	_report.offset_left = -330
	_report.offset_right = 330
	_report.offset_top = -230
	_report.offset_bottom = 230
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_report_body = RichTextLabel.new()
	_report_body.bbcode_enabled = true
	_report_body.fit_content = true
	_report_body.custom_minimum_size = Vector2(610, 300)
	_report_body.add_theme_font_size_override("normal_font_size", 16)
	v.add_child(_report_body)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 14)
	for it in [["进阶（U）", func(): show_upgrades(true)], ["下一潮", func(): next_pressed.emit()], ["返回星湾", func(): close_report.emit()]]:
		var b := Button.new()
		b.text = "  %s  " % it[0]
		b.pressed.connect(it[1])
		h.add_child(b)
	v.add_child(h)
	_report.add_child(v)
	_report.visible = false
	add_child(_report)


func show_report(r: Dictionary) -> void:
	var g := str(r.get("grade", "F"))
	var col: String = {"S": "#f5cf6b", "A": "#8fdcc0", "B": "#9cc6e6", "C": "#bfc4ca", "F": "#ef8a6c"}.get(g, "#ffffff")
	var t := "[center][font_size=26][b]%s[/b][/font_size]\n\n[font_size=96][color=%s][b]%s[/b][/color][/font_size]\n\n" % [
		str(r.get("title", "")), col, g if g != "F" else "撤退"]
	t += "用时 %.0f 秒　·　击退 %d　·　救下 %d 人　·　最高连击 %d\n" % [float(r.get("used", 0)), int(r.get("kills", 0)), int(r.get("saved", 0)), int(r.get("combo", 0))]
	t += "[color=#9fd8ff]星核 +%d[/color]　[color=#ffd28a]经验 +%d[/color]" % [int(r.get("star", 0)), int(r.get("xp", 0))]
	if r.get("record", false):
		t += "　[color=#f5cf6b]🏆 新纪录[/color]"
	if r.get("bonus") is Dictionary:
		t += "\n[color=#f5cf6b]★ 专属目标：%s（星核 +%d）[/color]" % [str(r["bonus"].get("text", "")), int(r["bonus"].get("star", 0))]
	for dm in r.get("damaged", []):
		t += "\n[color=#ef8a6c]🏚 %s 在战斗中受损，居民们正在自发重建（3 天）[/color]" % str(dm.get("name", ""))
	for u in r.get("unlocked", []):
		t += "\n[color=#8fdcc0]🔓 解锁：%s[/color]" % _unlock_name(str(u))
	t += "\n\n"
	for ln in r.get("lines", []):
		t += "[i]%s[/i]\n" % str(ln)
	t += "[/center]"
	_report_body.text = t
	mouse_filter = Control.MOUSE_FILTER_STOP
	Juice.pop_in(_report)


func hide_report() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_report.visible = false
	_upg.visible = false


static func _unlock_name(u: String) -> String:
	return {"tank": "坦克「石猿」", "mech": "机甲「镇海」", "jet": "战机「灯塔之翼」", "turret": "防空炮台", "rush_city": "全城狂飙",
		"endless": "无尽模式", "shotgun": "等离子霰弹", "mech_parts": "机甲零件"}.get(u, u)


# ------------------------------------------------------------ 进阶 ----
func _build_upgrades() -> void:
	_upg = PanelContainer.new()
	_upg.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.96), 18, ArtStyle.sw("lamp_cool", 0.5), 18))
	_upg.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_upg.offset_left = -440
	_upg.offset_right = -24
	_upg.offset_top = -300
	_upg.offset_bottom = 300
	var v := VBoxContainer.new()
	_stars_lbl = _lbl("", 20, "lamp_cool")
	v.add_child(_stars_lbl)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(400, 520)
	_upg_list = VBoxContainer.new()
	_upg_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_upg_list)
	v.add_child(sc)
	var close := Button.new()
	close.text = "关闭"
	close.pressed.connect(func(): show_upgrades(false))
	v.add_child(close)
	_upg.add_child(v)
	_upg.visible = false
	add_child(_upg)


func show_upgrades(on: bool) -> void:
	if on:
		mouse_filter = Control.MOUSE_FILTER_STOP
		TownClient.request("inv_state", {}, func(m): render_upgrades(m))
		Juice.pop_in(_upg)
	else:
		_upg.visible = false
		if not _report.visible:
			mouse_filter = Control.MOUSE_FILTER_IGNORE


func render_upgrades(st: Dictionary) -> void:
	_stars_lbl.text = "✦ 星核 %d" % int(st.get("stars", 0))
	for c in _upg_list.get_children():
		c.queue_free()
	for u in st.get("upgrades", []):
		var b := Button.new()
		var lv := int(u.get("level", 0))
		var mx := int(u.get("max", 5))
		var cost = u.get("cost")
		b.text = "%s   %s%s   %s" % [str(u.get("name", "")), "■".repeat(lv), "□".repeat(mx - lv), ("✦ %d" % int(cost)) if cost != null else "已满级"]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = cost == null or int(st.get("stars", 0)) < int(cost if cost != null else 0)
		var key := str(u.get("key", ""))
		b.pressed.connect(func(): upgrade_pressed.emit(key))
		_upg_list.add_child(b)


