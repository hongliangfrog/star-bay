extends Control
## 世界事件横幅（v16，对标魔兽"世界任务"）：开始时屏幕上方展开一条书卷横幅（标题 + 描述 + 进度条），
## 进行中缩成顶部细条；完成时金光 + 奖励；天亮未完成则淡出。

const P := preload("res://scripts/ui/parchment.gd")

var _banner: PanelContainer
var _title: Label
var _desc: Label
var _bar: ProgressBar
var _fill: StyleBoxFlat
var _compact := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner = PanelContainer.new()
	_banner.add_theme_stylebox_override("panel", P.dark_box(10, 14, Color("#a8781f")))
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -300
	_banner.offset_right = 300
	_banner.offset_top = 90
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_title = P.label("", 22, Color("#ffd28a"), 900)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_title)
	_desc = P.label("", 13, Color("#e8dcc0"))
	_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_desc)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 10)
	_fill = StyleBoxFlat.new()
	_fill.bg_color = Color("#ffd28a")
	_fill.set_corner_radius_all(4)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.1)
	bg.set_corner_radius_all(4)
	_bar.add_theme_stylebox_override("fill", _fill)
	_bar.add_theme_stylebox_override("background", bg)
	v.add_child(_bar)
	_banner.add_child(v)
	add_child(_banner)
	_banner.visible = false
	State.server_msg.connect(_on_msg)


func _apply(m: Dictionary) -> void:
	var col := Color.html(str(m.get("color", "#ffd28a")))
	_title.text = "🌕 世界事件 · %s" % str(m.get("title", ""))
	_title.add_theme_color_override("font_color", col)
	_desc.text = "%s    %d / %d" % [str(m.get("desc", "")), int(m.get("progress", 0)), int(m.get("goal", 1))]
	_bar.max_value = float(m.get("goal", 1))
	create_tween().tween_property(_bar, "value", float(m.get("progress", 0)), 0.3)
	_fill.bg_color = col


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "saga_event":
		return
	match str(m.get("kind", "")):
		"world_start":
			_apply(m)
			_compact = false
			_banner.offset_top = 90
			_desc.visible = true
			Juice.pop_in(_banner, 0.8)
			Juice.play("chapter", 0.9)
			get_tree().create_timer(6.0).timeout.connect(_to_compact)
		"world_progress":
			if not _banner.visible:
				_banner.visible = true
				_to_compact()
			_apply(m)
		"world_done":
			_apply(m)
			_banner.visible = true
			_title.text = "✦ 世界事件完成：%s" % str(m.get("title", ""))
			_desc.visible = true
			_desc.text = "  ·  ".join(m.get("rewards", [])) if not (m.get("rewards", []) as Array).is_empty() else "星湾的居民一起完成了它。"
			_banner.modulate = Color(1.8, 1.6, 1.1)
			create_tween().tween_property(_banner, "modulate", Color.WHITE, 1.0)
			Juice.play("achievement")
			get_tree().create_timer(6.0).timeout.connect(func(): Juice.pop_out(_banner))
		"world_end":
			Juice.pop_out(_banner)


func _to_compact() -> void:
	if not _banner.visible:
		return
	_compact = true
	_desc.visible = false
	create_tween().tween_property(_banner, "offset_top", 8.0, 0.4).set_trans(Tween.TRANS_SINE)
