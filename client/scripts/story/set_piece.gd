extends Node3D
## v45 剧情关卡基类。StoryDirector 按剧情目标的 piece 参数实例化子类：
##   piece: {kind: parkour, at: [x, z], ...}，完成后 director 发 ev:<trigger 名>。
## 子类覆写 _build() / _tick(delta) / _key(k)，调用 win(score) / fail(reason)。
## 通用能力：计时、评级 S/A/B/C、屏幕中央大字、震屏、慢动作、目标箭头（HUD 顶部文字）。

signal finished(ok: bool, grade: String, score: int)

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")

var main: Node
var p: Dictionary = {}          # piece 参数
var t := 0.0                    # 已用时
var time_limit := 0.0           # 0 = 不限时
var running := false
var hud: Control
var _title: Label
var _sub: Label
var _big: Label
var _timer_lbl: Label
var _layer: CanvasLayer
var _slowmo_t := 0.0


func begin(m: Node, params: Dictionary) -> void:
	main = m
	p = params
	time_limit = float(p.get("time", 0.0))
	_make_hud()
	_build()
	running = true
	banner(str(p.get("title", "")), str(p.get("sub", "")))


# ---------------------------------------------------------------- 子类覆写 ----
func _build() -> void:
	pass


func _tick(_delta: float) -> void:
	pass


func _key(_k: int) -> bool:
	return false


# ---------------------------------------------------------------- 工具 ----
func player() -> Node3D:
	return FX.player(main)


func at() -> Vector3:
	var a = p.get("at", [0, 0])
	if a is Array and a.size() >= 2:
		return Vector3(float(a[0]), float(a[2]) if a.size() > 2 else 0.2, float(a[1]))
	return Vector3.ZERO


func vec(v, dflt := Vector3.ZERO) -> Vector3:
	if v is Array and v.size() >= 2:
		return Vector3(float(v[0]), float(v[2]) if v.size() > 2 else 0.2, float(v[1]))
	return dflt


func grade_of(score: int, s: int, a: int, b: int) -> String:
	return "S" if score >= s else ("A" if score >= a else ("B" if score >= b else "C"))


func say(text: String, dur := 3.0) -> void:
	_sub.text = text
	_sub.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(dur)
	tw.tween_property(_sub, "modulate:a", 0.0, 0.5)


func banner(title: String, sub := "") -> void:
	if title == "":
		return
	_title.text = title
	_title.modulate.a = 0.0
	_title.scale = Vector2(1.4, 1.4)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_title, "modulate:a", 1.0, 0.3)
	tw.tween_property(_title, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK)
	if sub != "":
		say(sub, 4.0)


func big(text: String, col := Color.WHITE, dur := 1.2) -> void:
	_big.text = text
	_big.modulate = col
	_big.scale = Vector2(2.0, 2.0)
	_big.pivot_offset = _big.size / 2
	var tw := create_tween()
	tw.tween_property(_big, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)
	tw.tween_interval(dur)
	tw.tween_property(_big, "modulate:a", 0.0, 0.4)


func slowmo(secs := 0.6, scale := 0.3) -> void:
	Engine.time_scale = scale
	_slowmo_t = secs


func shake(s := 0.3, d := 0.3) -> void:
	Juice.shake(s, d)


func win(score := 0, grade := "") -> void:
	if not running:
		return
	running = false
	if grade == "":
		grade = grade_of(score, int(p.get("s", 900)), int(p.get("a", 600)), int(p.get("b", 300)))
	big("%s  %s" % [str(p.get("win_text", "完成！")), grade], ArtStyle.sw("gold"), 1.6)
	# 通用玩法事件（每日委托 / 统计）：ev:parkour / ev:hack / ev:stealth ...（fight / photo 在子类里单独发）
	var kind := str(p.get("kind", ""))
	if kind in ["parkour", "hack", "stealth", "chase", "escort", "drive", "review", "sim", "debate"]:
		FX.ping(main, "ev:" + kind)
	Juice.play("achievement")
	shake(0.25, 0.3)
	_finish_later(true, grade, score)


func fail(reason := "失败了……") -> void:
	if not running:
		return
	running = false
	big(reason, Color(1, 0.45, 0.4), 1.4)
	FX.sfx(self, "error")
	_finish_later(false, "", 0)


func _finish_later(ok: bool, grade: String, score: int) -> void:
	var tw := create_tween()
	tw.tween_interval(2.2)
	tw.tween_callback(func():
		Engine.time_scale = 1.0
		finished.emit(ok, grade, score))


func cleanup() -> void:
	Engine.time_scale = 1.0
	if _layer:
		_layer.queue_free()
	queue_free()


# ---------------------------------------------------------------- HUD ----
func _make_hud() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 6
	add_child(_layer)
	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(hud)
	_title = _lbl(30, Vector2(0.5, 0.08), Color(1, 0.92, 0.7))
	_sub = _lbl(20, Vector2(0.5, 0.14), Color(0.9, 0.95, 1.0))
	_big = _lbl(64, Vector2(0.5, 0.4), Color.WHITE)
	_big.modulate.a = 0.0
	_timer_lbl = _lbl(26, Vector2(0.5, 0.2), Color.WHITE)


func _lbl(size: int, anchor: Vector2, col: Color) -> Label:
	var l := Label.new()
	l.anchor_left = anchor.x
	l.anchor_right = anchor.x
	l.anchor_top = anchor.y
	l.anchor_bottom = anchor.y
	l.offset_left = -500
	l.offset_right = 500
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(l)
	return l


func set_status(text: String) -> void:
	_timer_lbl.text = text


func _process(delta: float) -> void:
	if _slowmo_t > 0.0:
		_slowmo_t -= delta / maxf(Engine.time_scale, 0.05)
		if _slowmo_t <= 0.0:
			Engine.time_scale = 1.0
	if not running:
		return
	t += delta
	if time_limit > 0.0:
		var left := time_limit - t
		_timer_lbl.text = "⏱ %.1f" % maxf(left, 0.0) + ("   " + _extra_status() if _extra_status() != "" else "")
		_timer_lbl.add_theme_color_override("font_color", Color(1, 0.4, 0.35) if left < 10.0 else Color.WHITE)
		if left <= 0.0:
			fail(str(p.get("timeout_text", "时间到……")))
			return
	elif _extra_status() != "":
		_timer_lbl.text = _extra_status()
	_tick(delta)


func _extra_status() -> String:
	return ""
