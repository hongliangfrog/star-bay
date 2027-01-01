extends Control
## 战斗 HUD（v14，对标《黑神话》）：
##   左下：生命条（受伤时白色残血缓降）/ 体力条 / 棍势三格（满格金光）/ 葫芦次数
##   右下：技能栏 Q 定身 · R 门派法术 · F 葫芦（冷却转圈 + 按键角标）
##   底部中央：Boss 大血条 + 名号（书法大字登场）+ 阶段分节
##   中央：锁定准星（锁定目标头顶）· 灵蕴计数 · "降伏"大字
## 由 realm.gd 在进入山海界时显示，退出时隐藏

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var combat: Node            # combat_controller
var _hp_ghost := 1.0
var _boss: Node3D
var _boss_ghost := 1.0
var _boss_name: Label
var _boss_epithet: Label
var _boss_box: Control
var _intro_name: Label
var _intro_sub: Label
var _lingyun: Label
var _lock_mark: Label
var _big: Label
var lingyun := 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_box = Control.new()
	_boss_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_boss_box.offset_left = -420
	_boss_box.offset_right = 420
	_boss_box.offset_top = -120
	_boss_box.offset_bottom = -40
	_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_box.visible = false
	add_child(_boss_box)
	_boss_name = _lbl(24, ArtStyle.sw("offwhite"), 900)
	_boss_name.position = Vector2(0, 0)
	_boss_name.size = Vector2(840, 30)
	_boss_box.add_child(_boss_name)
	_boss_epithet = _lbl(14, ArtStyle.sw("gold"), 500)
	_boss_epithet.position = Vector2(0, 28)
	_boss_epithet.size = Vector2(840, 20)
	_boss_box.add_child(_boss_epithet)
	_intro_name = _lbl(120, ArtStyle.sw("offwhite"), 900)
	_intro_name.set_anchors_preset(Control.PRESET_CENTER)
	_intro_name.offset_left = -600
	_intro_name.offset_right = 600
	_intro_name.offset_top = -40
	_intro_name.offset_bottom = 110
	_intro_name.add_theme_constant_override("outline_size", 18)
	_intro_name.add_theme_color_override("font_outline_color", ArtStyle.sw("ink", 0.9))
	_intro_name.modulate.a = 0.0
	add_child(_intro_name)
	_intro_sub = _lbl(30, ArtStyle.sw("gold"), 700)
	_intro_sub.set_anchors_preset(Control.PRESET_CENTER)
	_intro_sub.offset_left = -600
	_intro_sub.offset_right = 600
	_intro_sub.offset_top = 110
	_intro_sub.offset_bottom = 160
	_intro_sub.modulate.a = 0.0
	add_child(_intro_sub)
	_lingyun = _lbl(18, ArtStyle.sw("lamp_cool"), 700)
	_lingyun.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_lingyun.offset_left = -260
	_lingyun.offset_right = -24
	_lingyun.offset_top = 20
	_lingyun.offset_bottom = 48
	_lingyun.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_lingyun)
	_lock_mark = _lbl(34, ArtStyle.sw("red"), 900)
	_lock_mark.text = "◈"
	_lock_mark.visible = false
	add_child(_lock_mark)
	_big = _lbl(180, ArtStyle.sw("offwhite"), 900)
	_big.set_anchors_preset(Control.PRESET_CENTER)
	_big.offset_left = -500
	_big.offset_right = 500
	_big.offset_top = -140
	_big.offset_bottom = 80
	_big.add_theme_constant_override("outline_size", 24)
	_big.add_theme_color_override("font_outline_color", ArtStyle.sw("ink", 0.95))
	_big.modulate.a = 0.0
	add_child(_big)
	visible = false


func _lbl(size: int, col: Color, w: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", UITheme.font(w))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", ArtStyle.sw("ink", 0.8))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ------------------------------------------------------------ Boss ----
func set_boss(b: Node3D) -> void:
	_boss = b
	_boss_ghost = 1.0
	if b == null:
		_boss_box.visible = false
		return
	_boss_name.text = str(b.spec.get("name", ""))
	_boss_epithet.text = str(b.spec.get("epithet", ""))
	_boss_box.visible = true


## 登场大字：名号从 1.6 倍缩到 1 倍，副标题（称号）随后淡入
func boss_intro(boss_name: String, epithet: String) -> void:
	_intro_name.text = boss_name
	_intro_sub.text = "—— %s ——" % epithet
	_intro_name.pivot_offset = _intro_name.size / 2
	_intro_name.scale = Vector2.ONE * 1.6
	var tw := create_tween()
	tw.tween_property(_intro_name, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(_intro_name, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(_intro_sub, "modulate:a", 1.0, 0.4)
	tw.tween_interval(1.6)
	tw.tween_property(_intro_name, "modulate:a", 0.0, 0.6)
	tw.parallel().tween_property(_intro_sub, "modulate:a", 0.0, 0.6)


func big_word(text: String, col := Color(0.97, 0.95, 0.9), hold := 1.6) -> void:
	_big.text = text
	_big.add_theme_color_override("font_color", col)
	_big.pivot_offset = _big.size / 2
	_big.scale = Vector2.ONE * 2.2
	_big.rotation = -0.08
	var tw := create_tween()
	tw.tween_property(_big, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(_big, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_big, "rotation", 0.0, 0.3)
	tw.tween_interval(hold)
	tw.tween_property(_big, "modulate:a", 0.0, 0.6)


# ------------------------------------------------------------ 每帧 ----
func _process(delta: float) -> void:
	if not visible or combat == null:
		return
	var hp_r := clampf(combat.hp / maxf(1.0, combat.hp_max), 0.0, 1.0)
	_hp_ghost = move_toward(_hp_ghost, hp_r, delta * (0.35 if _hp_ghost > hp_r else 5.0))
	if _boss and is_instance_valid(_boss):
		var br := clampf(_boss.hp / maxf(1.0, _boss.hp_max), 0.0, 1.0)
		_boss_ghost = move_toward(_boss_ghost, br, delta * (0.25 if _boss_ghost > br else 5.0))
		if not _boss.alive:
			_boss_box.visible = false
	_lingyun.text = "灵蕴  %d" % lingyun
	var lt: Node3D = combat.lock_target
	var cam := get_viewport().get_camera_3d()
	if lt and is_instance_valid(lt) and cam and not cam.is_position_behind(lt.global_position):
		_lock_mark.visible = true
		var sp := cam.unproject_position(lt.global_position + Vector3(0, 1.4 * (2.4 if lt.is_in_group("bosses") else 1.0), 0))
		_lock_mark.position = sp - Vector2(20, 24)
		_lock_mark.rotation = Time.get_ticks_msec() / 400.0
		_lock_mark.pivot_offset = Vector2(20, 24)
	else:
		_lock_mark.visible = false
	queue_redraw()


func _draw() -> void:
	if combat == null:
		return
	var vp := get_viewport_rect().size
	var x0 := 36.0
	var y0 := vp.y - 110.0
	# 生命条
	var w: float = 360.0 + combat.hp_max * 0.4
	_bar(Vector2(x0, y0), Vector2(w, 12), combat.hp / maxf(1.0, combat.hp_max), _hp_ghost, ArtStyle.sw("offwhite"), ArtStyle.sw("crimson"))
	# 体力条
	_bar(Vector2(x0, y0 + 20), Vector2(w * 0.72, 6), combat.stamina / maxf(1.0, combat.stamina_max), -1.0, ArtStyle.sw("gold"), Color.TRANSPARENT)
	# 棍势三格
	for i in 3:
		var fill := clampf(combat.focus - i, 0.0, 1.0)
		var c := Vector2(x0 + 12 + i * 30, y0 + 48)
		draw_circle(c, 11, ArtStyle.sw("black", 0.55))
		if fill > 0.0:
			draw_arc(c, 9, -PI / 2, -PI / 2 + TAU * fill, 24, ArtStyle.sw("gold"), 4.0, true)
		if fill >= 1.0:
			draw_circle(c, 5 + sin(Time.get_ticks_msec() / 120.0) * 1.2, ArtStyle.sw("gold"))
	# 葫芦
	var font := UITheme.font(700)
	draw_string(font, Vector2(x0 + 110, y0 + 55), "葫芦 %d/%d" % [combat.gourd, combat.gourd_max], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ArtStyle.sw("offwhite"))
	# 技能栏
	var sx := vp.x - 250.0
	var sy := vp.y - 96.0
	_skill(Vector2(sx, sy), "Q", "定身", combat._freeze_cd, 20.0)
	var sp: Dictionary = combat.spell
	_skill(Vector2(sx + 72, sy), "R", str(sp.get("name", "—")), combat._spell_cd, float(sp.get("cd", 12)), sp.is_empty())
	_skill(Vector2(sx + 144, sy), "F", "葫芦", 0.0, 1.0, combat.gourd <= 0)
	# Boss 血条
	if _boss_box.visible and _boss and is_instance_valid(_boss):
		var bw := 840.0
		var bp := Vector2(vp.x / 2 - bw / 2, vp.y - 66)
		_bar(bp, Vector2(bw, 10), _boss.hp / maxf(1.0, _boss.hp_max), _boss_ghost, ArtStyle.sw("crimson"), ArtStyle.sw("offwhite", 0.8))
		# 阶段分节
		for ph in _boss.get("_phases") if _boss.get("_phases") is Array else []:
			var r := float(ph)
			if r < 0.999:
				draw_line(bp + Vector2(bw * r, -3), bp + Vector2(bw * r, 13), ArtStyle.sw("gold"), 2.0)
		# 韧性条
		_bar(bp + Vector2(0, 16), Vector2(bw, 4), _boss.poise / maxf(1.0, _boss.poise_max), -1.0, ArtStyle.sw("gold", 0.8), Color.TRANSPARENT)


func _bar(p: Vector2, s: Vector2, v: float, ghost: float, col: Color, ghost_col: Color) -> void:
	draw_rect(Rect2(p - Vector2(2, 2), s + Vector2(4, 4)), ArtStyle.sw("black", 0.6))
	if ghost >= 0.0:
		draw_rect(Rect2(p, Vector2(s.x * clampf(ghost, 0, 1), s.y)), ghost_col)
	draw_rect(Rect2(p, Vector2(s.x * clampf(v, 0, 1), s.y)), col)


func _skill(p: Vector2, key: String, label: String, cd: float, cd_max: float, disabled := false) -> void:
	var r := 26.0
	var c := p + Vector2(r, r)
	draw_circle(c, r, ArtStyle.sw("black", 0.6))
	draw_arc(c, r - 1, 0, TAU, 40, ArtStyle.sw("gold", 0.35 if disabled else 0.8), 2.0, true)
	var font := UITheme.font(700)
	draw_string(font, c + Vector2(-r, 5), label, HORIZONTAL_ALIGNMENT_CENTER, r * 2, 13, ArtStyle.sw("silver") if disabled else ArtStyle.sw("offwhite"))
	if cd > 0.0:
		var k := clampf(cd / maxf(0.1, cd_max), 0, 1)
		draw_arc(c, r * 0.5, -PI / 2, -PI / 2 + TAU * k, 32, ArtStyle.sw("black", 0.75), r, false)
		draw_string(font, c + Vector2(-r, 6), "%d" % int(ceilf(cd)), HORIZONTAL_ALIGNMENT_CENTER, r * 2, 18, ArtStyle.sw("offwhite"))
	draw_string(font, p + Vector2(-2, 10), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ArtStyle.sw("gold"))


