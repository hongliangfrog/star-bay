extends Node
## 开场演出（v11，手写前 10 分钟的镜头部分）：
##   黑屏 → 渡轮汽笛 → 清晨海湾全景（固定机位缓推 7 秒）→ 淡出到主人公 → 序章对白（服务器剧情推送）
##   序章完成 → 标题字样「星湾」淡入
## 只在序章进行中、且本机没播过时播放（user://intro_done）。features.intro = false 时不播。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const DONE_FLAG := "user://intro_done"

var life: Node
var _black: ColorRect
var _title: Label
var _sub: Label
var _cam: Camera3D
var playing := false


func setup(l: Node, layer: CanvasLayer) -> void:
	life = l
	_black = ColorRect.new()
	_black.color = ArtStyle.sw("black")
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.visible = false
	layer.add_child(_black)
	_title = Label.new()
	_title.text = "星 湾"
	_title.add_theme_font_override("font", preload("res://scripts/ui/ui_theme.gd").font_title())
	_title.add_theme_font_size_override("font_size", 96)
	_title.add_theme_color_override("font_color", ArtStyle.sw("offwhite"))
	_title.add_theme_constant_override("outline_size", 14)
	_title.add_theme_color_override("font_outline_color", ArtStyle.sw("black", 0.5))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.modulate.a = 0.0
	layer.add_child(_title)
	_sub = Label.new()
	_sub.text = "Starbay"
	_sub.add_theme_font_size_override("font_size", 22)
	_sub.add_theme_color_override("font_color", ArtStyle.sw("paper", 0.8))
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.set_anchors_preset(Control.PRESET_CENTER)
	_sub.offset_top = 70
	_sub.offset_left = -200
	_sub.offset_right = 200
	_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub.modulate.a = 0.0
	layer.add_child(_sub)
	State.server_msg.connect(_on_msg)
	life.mode_changed.connect(func(on):
		if on:
			_maybe_play())


func _done() -> bool:
	return FileAccess.file_exists(DONE_FLAG)


func _mark_done() -> void:
	var f := FileAccess.open(DONE_FLAG, FileAccess.WRITE)
	if f:
		f.store_string("1")


func _maybe_play() -> void:
	if not Tuning.feature("intro") or _done() or playing:
		return
	TownClient.request("get_view", {"system": "story", "name": "state"}, func(m):
		var d = m.get("data")
		if d is Dictionary and str(d.get("chapter", "")).begins_with("序章") and int(d.get("index", 1)) == 1:
			play())


func play() -> void:
	playing = true
	var main: Node3D = life.main
	_black.visible = true
	_black.modulate.a = 1.0
	Music.force("intro")
	# 固定机位：从海面看向小镇（南侧河道 / 海湾 → 北望中心广场）
	_cam = Camera3D.new()
	_cam.fov = 48.0
	_cam.far = 1600.0
	main.add_child(_cam)
	var from := Vector3(-30, 16, 250)
	var to := Vector3(-35, 10, 150)
	var look := Vector3(-40, 12, -40)
	_cam.global_position = from
	_cam.look_at(look, Vector3.UP)
	_cam.current = true
	State.set_meta("debug_hour", 6.2)      # 清晨
	await get_tree().create_timer(0.8).timeout
	Juice.play("horn", 0.7)
	await get_tree().create_timer(1.4).timeout
	var tw := create_tween()
	tw.tween_property(_black, "modulate:a", 0.0, 2.2).set_trans(Tween.TRANS_SINE)
	var tw2 := create_tween()
	tw2.tween_method(func(t: float):
		_cam.global_position = from.lerp(to, t)
		_cam.look_at(look, Vector3.UP), 0.0, 1.0, 7.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw2.finished
	var tw3 := create_tween()
	tw3.tween_property(_black, "modulate:a", 1.0, 0.8)
	await tw3.finished
	State.remove_meta("debug_hour")
	_cam.queue_free()
	if life.player:
		life.player.make_current()
	var tw4 := create_tween()
	tw4.tween_property(_black, "modulate:a", 0.0, 1.0)
	await tw4.finished
	_black.visible = false
	Music.release()
	playing = false


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "story_event":
		return
	if str(m.get("kind", "")) == "chapter_done" and str(m.get("title", "")).begins_with("序章"):
		_mark_done()
		show_title()


func show_title() -> void:
	Music.force("title")
	Juice.play("chapter")
	var tw := create_tween()
	tw.tween_interval(1.0)
	tw.tween_property(_title, "modulate:a", 1.0, 2.0).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(_sub, "modulate:a", 1.0, 2.6).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(3.0)
	tw.tween_property(_title, "modulate:a", 0.0, 1.6)
	tw.parallel().tween_property(_sub, "modulate:a", 0.0, 1.6)
	tw.tween_callback(Music.release)
