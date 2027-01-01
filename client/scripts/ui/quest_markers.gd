extends Node3D
## NPC 头顶任务标记（v14，对标《魔兽世界》）：
##   main 金色 ❗（主线可接）/ turnin 金色 ❓（可交付）/ sect 蓝色 ❗（师门）/ adventure 橙色 ❗（冒险委托）/ heart 粉色 💭（心结）
## 每 3 秒向服务器拉取 myth_markers；标记上下浮动、远处缩小；对话中隐藏

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

const STYLE := {
	"main": ["!", "gold"], "turnin": ["?", "gold"], "sect": ["!", "cyan"], "adventure": ["!", "orange"], "heart": ["…", "pink"],
	"side": ["!", "yellow"], "invasion": ["!", "neon_pink"],
}

var main: Node3D
var _marks: Dictionary = {}      # aid → Label3D
var _data: Dictionary = {}
var _acc := 99.0


func setup(m: Node3D) -> void:
	main = m
	State.server_msg.connect(func(msg):
		if str(msg.get("type", "")) in ["myth_state", "myth_event", "words_quests", "words_solved", "saga_event"]:
			_acc = 99.0)


func _process(delta: float) -> void:
	_acc += delta
	if _acc > 3.0 and State.ready_world:
		_acc = 0.0
		TownClient.request("myth_markers", {}, func(m):
			if m.get("ok", false) and m.get("markers") is Dictionary:
				_data = m["markers"]
				_sync())
	var t := Time.get_ticks_msec() / 1000.0
	var cam := get_viewport().get_camera_3d()
	for aid in _marks:
		var l: Label3D = _marks[aid]
		var c = main.chars.get(aid) if main else null
		if c == null or not is_instance_valid(c) or not c.visible:
			l.visible = false
			continue
		l.visible = true
		l.global_position = c.global_position + Vector3(0, 2.75 + sin(t * 2.5 + hash(aid) % 7) * 0.08, 0)
		if cam:
			var d := cam.global_position.distance_to(l.global_position)
			l.modulate.a = clampf(1.4 - d / 90.0, 0.0, 1.0)


func _sync() -> void:
	for aid in _marks.keys():
		if not _data.has(aid):
			_marks[aid].queue_free()
			_marks.erase(aid)
	for aid in _data:
		var kind := str(_data[aid])
		var st: Array = STYLE.get(kind, STYLE["main"])
		var l: Label3D = _marks.get(aid)
		if l == null:
			l = Label3D.new()
			l.font = UITheme.font(900)
			l.font_size = 120
			l.pixel_size = 0.006
			l.outline_size = 22
			l.outline_modulate = ArtStyle.sw("ink", 0.85)
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = true
			l.render_priority = 8
			add_child(l)
			_marks[aid] = l
			# 新标记：弹一下
			l.scale = Vector3.ONE * 0.2
			l.create_tween().tween_property(l, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		l.text = str(st[0])
		l.modulate = ArtStyle.sw(str(st[1]))
		l.font_size = 120 if kind != "heart" else 90


