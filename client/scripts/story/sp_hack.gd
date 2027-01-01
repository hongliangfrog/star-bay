extends "res://scripts/story/set_piece.gd"
## v52 黑客关卡：在终端（at）处骇入。每个节点是一段"节奏解码"小游戏：
##   屏幕中央一圈光带旋转，玩家在指针进入绿色窗口时按 空格；命中推进，失误扣防火墙完整度。
##   连续命中触发"超频"（窗口变大、得分 ×2）。每个节点 need 次命中；全部节点完成即骇入成功。
## 参数：nodes（默认 3）  need（每节点命中数，默认 4）  speed（转速，默认 2.2）  lives（容错，默认 4）  s/a/b
## 可选 guards: true —— 骇入期间周围会生成无人机干扰（需要 sp_fight 的敌人表，按 wave 形式），这里只做屏幕干扰闪烁。

var _nodes := 3
var _need := 4
var _node := 0
var _hits := 0
var _lives := 4
var _ang := 0.0
var _speed := 2.2
var _win_a := 0.0
var _win_w := 0.5
var _streak := 0
var _score := 0
var _canvas: Control
var _glitch := 0.0
var _terminal: Node3D


func _build() -> void:
	_nodes = int(p.get("nodes", 3))
	_need = int(p.get("need", 4))
	_speed = float(p.get("speed", 2.2))
	_lives = int(p.get("lives", 4))
	# 终端模型
	_terminal = Node3D.new()
	add_child(_terminal)
	_terminal.global_position = at()
	FX.box(_terminal, Vector3(1.0, 1.2, 0.6), Vector3(0, 0.6, 0), FX.mat(ArtStyle.sw("graphite"), 0.3, 0.0, 0.6))
	var scr := FX.box(_terminal, Vector3(0.8, 0.5, 0.05), Vector3(0, 1.1, 0.31), FX.mat(Color(0.2, 1.0, 0.6), 0.2, 3.0), false)
	scr.name = "Screen"
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw)
	hud.add_child(_canvas)
	var pl := player()
	if pl:
		pl.active = false
	_new_window()
	say("指针进入绿色窗口时按 空格 · 连续命中进入超频", 4.0)


func _new_window() -> void:
	_win_a = randf() * TAU
	var over := _streak >= 3
	_win_w = (0.62 if over else 0.46) - _node * 0.06


func _key(k: int) -> bool:
	if k != KEY_SPACE:
		return true           # 骇入时吞掉其它按键（Esc 由导演处理）
	var d := absf(wrapf(_ang - _win_a, -PI, PI))
	if d < _win_w / 2.0:
		_hits += 1
		_streak += 1
		var perfect := d < _win_w / 6.0
		_score += (60 if perfect else 35) * (2 if _streak >= 3 else 1)
		FX.sfx(self, "coin", 1.0 + _hits * 0.08)
		if perfect:
			big("完美", Color(0.5, 1.0, 0.8), 0.3)
		if _streak == 3:
			big("⚡ 超频！", Color(0.6, 0.9, 1.0), 0.6)
		if _hits >= _need:
			_node += 1
			_hits = 0
			shake(0.2, 0.2)
			if _node >= _nodes:
				win(_score + _lives * 100)
				return true
			big("节点 %d / %d 已攻破" % [_node, _nodes], Color(0.6, 1.0, 0.7), 0.8)
			_speed *= 1.18
		_new_window()
	else:
		_lives -= 1
		_streak = 0
		_glitch = 0.4
		FX.sfx(self, "error")
		shake(0.15, 0.2)
		if _lives <= 0:
			fail("被防火墙踢出了……")
	return true


func _draw() -> void:
	var sz := _canvas.size
	var c := sz / 2 + Vector2(0, 40)
	var R := minf(sz.x, sz.y) * 0.18
	# 背景环
	_canvas.draw_arc(c, R, 0, TAU, 96, Color(0.2, 0.9, 0.6, 0.25), 14.0)
	# 命中窗口
	var over := _streak >= 3
	var wc := Color(0.4, 1.0, 1.0, 0.9) if over else Color(0.35, 1.0, 0.5, 0.9)
	_canvas.draw_arc(c, R, _win_a - _win_w / 2, _win_a + _win_w / 2, 24, wc, 16.0)
	_canvas.draw_arc(c, R, _win_a - _win_w / 6, _win_a + _win_w / 6, 12, Color(1, 1, 1, 0.9), 18.0)
	# 指针
	var tip := c + Vector2(cos(_ang), sin(_ang)) * (R + 16)
	_canvas.draw_line(c, tip, Color(1, 0.9, 0.4), 4.0)
	_canvas.draw_circle(tip, 7.0, Color(1, 0.9, 0.4))
	# 节点进度 / 容错
	for i in _nodes:
		var col := Color(0.4, 1.0, 0.6) if i < _node else (Color(1, 1, 1, 0.8) if i == _node else Color(1, 1, 1, 0.25))
		_canvas.draw_rect(Rect2(c + Vector2(-_nodes * 22 + i * 44, R + 40), Vector2(34, 10)), col)
	for i in _hits:
		_canvas.draw_circle(c + Vector2(-_need * 10 + i * 20 + 10, -R - 36), 6.0, Color(0.5, 1.0, 0.8))
	# 故障闪烁
	if _glitch > 0.0:
		for k in 8:
			_canvas.draw_rect(Rect2(Vector2(0, randf() * sz.y), Vector2(sz.x, randf_range(2, 12))), Color(1, 0.2, 0.3, 0.25))


func _extra_status() -> String:
	return "🔓 节点 %d / %d   防火墙容错 %s   分数 %d" % [_node, _nodes, "■".repeat(maxi(_lives, 0)), _score]


func _tick(delta: float) -> void:
	_ang = wrapf(_ang + _speed * delta, 0, TAU)
	_glitch = maxf(0.0, _glitch - delta)
	var scr := _terminal.get_node("Screen") as MeshInstance3D
	(scr.material_override as StandardMaterial3D).emission_energy_multiplier = 2.0 + sin(t * 20.0) * 0.8
	_canvas.queue_redraw()


func cleanup() -> void:
	var pl := player()
	if pl:
		pl.active = true
	super.cleanup()
