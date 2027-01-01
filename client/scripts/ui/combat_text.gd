extends VBoxContainer
## 侧边滚动文字（v16，对标魔兽的战斗日志飘字）：屏幕右侧中部，经验 / 声望 / 灵蕴 / 图鉴收录 逐条上浮淡出。

const P := preload("res://scripts/ui/parchment.gd")


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	offset_left = -300
	offset_right = -30
	offset_top = -40
	offset_bottom = 160
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 2)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	State.server_msg.connect(_on_msg)


func add(text: String, col: Color) -> void:
	var l := P.label(text, 15, col, 700)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_constant_override("outline_size", 7)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	add_child(l)
	l.modulate.a = 0.0
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 1.0, 0.15)
	tw.tween_interval(2.6)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)
	while get_child_count() > 7:
		get_child(0).queue_free()


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"myth_event":
			match str(m.get("kind", "")):
				"rep":
					var d := float(m.get("delta", 0))
					if absf(d) >= 1.0:
						add("%s声望 %+d（%s）" % [str(m.get("name", "")), int(d), str(m.get("tier", ""))], Color("#6fa8ff"))
				"title":
					add("获得称号「%s」" % str(m.get("title", "")), Color("#ffd166"))
		"progress_event":
			if m.has("xp"):
				add("经验 +%d" % int(m.get("xp", 0)), Color("#c58bff"))
		"saga_event":
			match str(m.get("kind", "")):
				"bestiary":
					if not m.get("update", false):
						add("📜 山海经收录：%s" % str(m.get("name", "")), Color("#e0c88a"))
				"side_progress":
					add("%s  %d/%d" % [str(m.get("text", "")), int(m.get("progress", 0)), int(m.get("count", 1))], Color("#f7e27a"))
				"world_progress":
					if int(m.get("progress", 0)) % 3 == 0:
						add("🌕 %s  %d/%d" % [str(m.get("title", "")), int(m.get("progress", 0)), int(m.get("goal", 1))], Color.html(str(m.get("color", "#ffd28a"))))
