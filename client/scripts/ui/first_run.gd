extends Control
## 首次启动须知（v14.1，合规）：说明 AI 生成内容、数据本地保存、遥测默认关闭（可选开启）。只显示一次。

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")


func _ready() -> void:
	if Settings.first_run_done:
		queue_free()
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = ArtStyle.sw("black", 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	# 1.2 修复：以前用锚点 + 固定偏移居中，实机截图里面板被切在左上角。改成全屏 CenterContainer 托着
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.96), 20, ArtStyle.sw("gold", 0.4), 26))
	panel.custom_minimum_size = Vector2(660, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	var t := Label.new()
	t.text = I18n.t("first_run.title")
	t.add_theme_font_override("font", UITheme.font(900))
	t.add_theme_font_size_override("font_size", 28)
	t.add_theme_color_override("font_color", ArtStyle.sw("gold"))
	v.add_child(t)
	var body := Label.new()
	body.text = I18n.t("first_run.body")
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(600, 0)
	body.add_theme_font_size_override("font_size", int(15 * Settings.subtitle_scale))
	v.add_child(body)
	var tel := CheckBox.new()
	tel.text = I18n.t("first_run.telemetry")
	tel.button_pressed = false
	v.add_child(tel)
	var lang := OptionButton.new()
	for l in I18n.languages():
		lang.add_item(str(l[1]))
	lang.selected = 0 if Settings.language == "zh" else 1
	lang.item_selected.connect(func(i):
		Settings.set_value("language", str(I18n.languages()[i][0]))
		t.text = I18n.t("first_run.title")
		body.text = I18n.t("first_run.body")
		tel.text = I18n.t("first_run.telemetry"))
	v.add_child(lang)
	var ok := Button.new()
	ok.text = "  %s  " % I18n.t("first_run.ok")
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.pressed.connect(func():
		Settings.first_run_done = true
		Settings.set_value("telemetry", tel.button_pressed)
		Juice.pop_out(panel)
		var tw := create_tween()
		tw.tween_property(dim, "modulate:a", 0.0, 0.25)
		tw.tween_callback(queue_free))
	v.add_child(ok)
	panel.add_child(v)
	center.add_child(panel)
	Juice.pop_in(panel)
