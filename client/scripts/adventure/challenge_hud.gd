extends Control
## 挑战 HUD（v13）：
##   顶部中央：挑战名 + 大号倒计时（最后 10 秒变红并脉动）+ 进度（星星 5/10、光环 3/10）
##   目标箭头：屏幕边缘指向当前目标（在视野内时变成头顶的倒三角）
##   委托弹窗：居民委托（头像名 + 台词 + 接受 / 以后再说）
##   结算：S/A/B/C 大字砸下（缩放 + 震屏 + 粒子）、用时、奖励、委托人结算台词

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Palette := preload("res://scripts/core/palette.gd")

signal accept_pressed(id: String)
signal later_pressed(id: String)

var _top: VBoxContainer
var _title: Label
var _timer: Label
var _progress: Label
var _arrow: Label
var _offer: PanelContainer
var _offer_name: Label
var _offer_line: Label
var _offer_id := ""
var _grade: Label
var _result: PanelContainer
var _result_lbl: RichTextLabel
var target_pos := Vector3.INF


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top = VBoxContainer.new()
	_top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_top.offset_top = 18
	_top.offset_left = -220
	_top.offset_right = 220
	_top.alignment = BoxContainer.ALIGNMENT_CENTER
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _lbl("", 18, ArtStyle.sw("gold"), 700)
	_top.add_child(_title)
	_timer = _lbl("", 54, ArtStyle.sw("white"), 900)
	_top.add_child(_timer)
	_progress = _lbl("", 18, ArtStyle.sw("mint"), 700)
	_top.add_child(_progress)
	_top.visible = false
	add_child(_top)
	_arrow = _lbl("▲", 40, ArtStyle.sw("gold"), 900)
	_arrow.visible = false
	add_child(_arrow)
	# 委托弹窗
	_offer = PanelContainer.new()
	_offer.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.92), 20, ArtStyle.sw("gold", 0.5), 18))
	_offer.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_offer.offset_left = -440
	_offer.offset_right = -24
	_offer.offset_top = -90
	_offer.offset_bottom = 90
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 8)
	_offer_name = _lbl("", 16, ArtStyle.sw("gold"), 700)
	_offer_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	ov.add_child(_offer_name)
	_offer_line = _lbl("", 15, ArtStyle.sw("offwhite"), 500)
	_offer_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_offer_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_offer_line.custom_minimum_size = Vector2(380, 0)
	ov.add_child(_offer_line)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	var ok := Button.new()
	ok.text = "  好，交给我！（Y）  "
	ok.pressed.connect(func(): accept_pressed.emit(_offer_id))
	hb.add_child(ok)
	var no := Button.new()
	no.text = "  以后再说（N）  "
	no.pressed.connect(func(): later_pressed.emit(_offer_id))
	hb.add_child(no)
	ov.add_child(hb)
	_offer.add_child(ov)
	_offer.visible = false
	add_child(_offer)
	# 评级大字
	_grade = _lbl("", 220, ArtStyle.sw("gold"), 900)
	_grade.set_anchors_preset(Control.PRESET_CENTER)
	_grade.offset_left = -200
	_grade.offset_right = 200
	_grade.offset_top = -170
	_grade.offset_bottom = 80
	_grade.add_theme_constant_override("outline_size", 22)
	_grade.add_theme_color_override("font_outline_color", ArtStyle.sw("ink", 0.9))
	_grade.visible = false
	add_child(_grade)
	_result = PanelContainer.new()
	_result.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.9), 18, ArtStyle.sw("gold", 0.4), 16))
	_result.set_anchors_preset(Control.PRESET_CENTER)
	_result.offset_left = -300
	_result.offset_right = 300
	_result.offset_top = 90
	_result.offset_bottom = 220
	_result_lbl = RichTextLabel.new()
	_result_lbl.bbcode_enabled = true
	_result_lbl.fit_content = true
	_result_lbl.add_theme_font_size_override("normal_font_size", 16)
	_result_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result.add_child(_result_lbl)
	_result.visible = false
	add_child(_result)


func _lbl(t: String, size: int, col: Color, weight: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", UITheme.font(weight))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", ArtStyle.sw("ink", 0.7))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ------------------------------------------------------------ 委托 ----
func show_offer(id: String, giver: String, title: String, line: String) -> void:
	_offer_id = id
	_offer_name.text = "🏃 %s 的委托 ·「%s」" % [giver, title]
	_offer_line.text = line
	Juice.pop_in(_offer)
	Juice.play("notify")


func update_offer_line(id: String, line: String) -> void:
	if id == _offer_id and _offer.visible:
		_offer_line.text = line


func hide_offer() -> void:
	Juice.pop_out(_offer)


func offer_visible() -> bool:
	return _offer.visible


func offer_id() -> String:
	return _offer_id


# ------------------------------------------------------------ 进行中 ----
func start(title: String) -> void:
	_title.text = title
	_top.visible = true
	_top.modulate.a = 0.0
	Juice.fade(_top, 1.0, 0.25)
	_countdown()


func _countdown() -> void:
	for s in ["3", "2", "1", "出发！"]:
		_grade.text = s
		_grade.add_theme_font_size_override("font_size", 160 if s.length() == 1 else 110)
		_grade.visible = true
		_grade.pivot_offset = _grade.size / 2
		_grade.scale = Vector2.ONE * 1.8
		_grade.modulate.a = 1.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(_grade, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_grade, "modulate:a", 0.0, 0.3).set_delay(0.5)
		Juice.play("click" if s.length() == 1 else "success", 1.0 if s.length() == 1 else 1.2)
		await get_tree().create_timer(0.8, true, false, true).timeout
	_grade.visible = false
	_grade.add_theme_font_size_override("font_size", 220)


func tick(left: float, progress: String) -> void:
	_timer.text = "%d.%d" % [int(left), int(fmod(left, 1.0) * 10)]
	_progress.text = progress
	if left < 10.0:
		_timer.add_theme_color_override("font_color", ArtStyle.sw("red"))
		_timer.pivot_offset = _timer.size / 2
		_timer.scale = Vector2.ONE * (1.0 + 0.08 * absf(sin(left * PI)))
	else:
		_timer.add_theme_color_override("font_color", ArtStyle.sw("white"))
		_timer.scale = Vector2.ONE


func stop() -> void:
	Juice.fade(_top, 0.0, 0.3)
	_arrow.visible = false
	target_pos = Vector3.INF


func _process(_d: float) -> void:
	if target_pos == Vector3.INF or not _top.visible:
		_arrow.visible = false
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vp := get_viewport_rect().size
	var behind := cam.is_position_behind(target_pos)
	var sp := cam.unproject_position(target_pos + Vector3(0, 1.5, 0))
	if behind:
		sp = vp - sp
	var inside := not behind and Rect2(Vector2(40, 40), vp - Vector2(80, 80)).has_point(sp)
	_arrow.visible = true
	if inside:
		_arrow.text = "▼"
		_arrow.rotation = 0.0
		_arrow.position = sp - Vector2(20, 60 + 6 * sin(Time.get_ticks_msec() / 150.0))
	else:
		var c := vp / 2
		var d := (sp - c).normalized()
		var edge := c + d * minf(vp.x, vp.y) * 0.44
		_arrow.text = "▲"
		_arrow.position = edge - Vector2(20, 24)
		_arrow.pivot_offset = Vector2(20, 24)
		_arrow.rotation = d.angle() + PI / 2


# ------------------------------------------------------------ 结算 ----
func show_result(grade: String, text: String, used: float, giver: String, extra: Array) -> void:
	stop()
	var col: Color = {"S": ArtStyle.sw("gold"), "A": ArtStyle.sw("mint"), "B": ArtStyle.sw("sky"), "C": ArtStyle.sw("silver"), "F": ArtStyle.sw("coral")}.get(grade, ArtStyle.sw("white"))
	_grade.text = grade if grade != "F" else "再来！"
	_grade.add_theme_font_size_override("font_size", 220 if grade != "F" else 120)
	_grade.add_theme_color_override("font_color", col)
	_grade.visible = true
	_grade.modulate.a = 1.0
	_grade.pivot_offset = _grade.size / 2
	_grade.scale = Vector2.ONE * 3.0
	_grade.rotation = -0.25
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_grade, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_grade, "rotation", 0.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if grade == "S":
		Juice.hit_stop(0.12)
		Juice.shake(0.25, 0.5)
		Juice.play("achievement")
	elif grade != "F":
		Juice.shake(0.12, 0.3)
		Juice.play("win")
	else:
		Juice.play("lose")
	var body := "[center][b]%s[/b]：%s[/center]\n[center][color=#9fb3c8]用时 %.1f 秒[/color]" % [giver, text, used]
	for e in extra:
		body += "   [color=#ffd28a]%s[/color]" % str(e)
	body += "[/center]"
	_result_lbl.text = body
	Juice.pop_in(_result)
	await get_tree().create_timer(4.5).timeout
	var t2 := create_tween().set_parallel(true)
	t2.tween_property(_grade, "modulate:a", 0.0, 0.5)
	Juice.pop_out(_result)


func update_result_line(giver: String, text: String) -> void:
	if _result.visible:
		var t := _result_lbl.text
		var i := t.find("：")
		var j := t.find("[/center]")
		if i > 0 and j > i:
			_result_lbl.text = "[center][b]%s[/b]：%s" % [giver, text] + t.substr(j)


