extends "res://scripts/story/set_piece.gd"
## v54 护送关卡：护送对象（居民 / 小机器人）跟随玩家；离玩家 > 6m 会停下等待。
## 途中按时间点 / 路段触发"骚扰"：劫持无人机俯冲（按 E 在 3 秒内驱赶，否则护送对象受惊掉血），或路障（绕行）。
## 参数：who: {name, top, robot: bool}  goal: [x,z]  events: 次数（默认 3）  hp（默认 100）  time  s/a/b

const Character := preload("res://scripts/world/character.gd")

var _vip: Node3D
var _vip_char: Node
var _goal := Vector3.ZERO
var _hp := 100.0
var _events := 3
var _ev_t := 8.0
var _threat: Node3D
var _threat_t := 0.0
var _saved := 0
var _goal_node: Node3D
var _hp_lbl: Label3D


func _build() -> void:
	var who: Dictionary = p.get("who", {})
	_hp = float(p.get("hp", 100))
	_events = int(p.get("events", 3))
	_goal = vec(p.get("goal", [0, 0]))
	_vip = Node3D.new()
	add_child(_vip)
	_vip.global_position = at() + Vector3(1.5, 0, 0)
	if bool(who.get("robot", false)):
		FX.cyl(_vip, 0.28, 0.34, 0.8, Vector3(0, 0.5, 0), FX.mat(ArtStyle.sw("offwhite"), 0.4), 14)
		FX.sphere(_vip, 0.3, Vector3(0, 1.1, 0), FX.mat(ArtStyle.sw("sky"), 0.3, 0.0, 0.4), 12)
		FX.box(_vip, Vector3(0.3, 0.08, 0.04), Vector3(0, 1.14, 0.28), FX.mat(Color(0.3, 1.0, 1.0), 0.2, 4.0), false)
	else:
		var c := Character.new()
		_vip.add_child(c)
		c.setup({"id": "escort_vip", "name": "", "pos": [0, 0], "anim": "idle", "visible": true, "alive": true},
			{"top": str(who.get("top", "#d9a441")), "skin": "#e0ac84", "hair": "#2b1b12", "accessory": str(who.get("acc", ""))})
		c.set_show_name(false)
		_vip_char = c
	_hp_lbl = FX.label(_vip, "", Vector3(0, 2.3, 0), 40, Color(0.6, 1.3, 0.7), false)
	_hp_lbl.no_depth_test = true
	_goal_node = Node3D.new()
	add_child(_goal_node)
	_goal_node.global_position = _goal
	FX.cyl(_goal_node, 2.0, 2.0, 0.05, Vector3(0, 0.05, 0), FX.mat(Color(0.4, 1.0, 0.6), 0.3, 3.0), 24)
	FX.label(_goal_node, "🏁 %s" % str(p.get("goal_name", "安全地点")), Vector3(0, 2.6, 0), 56, Color(0.7, 1.4, 0.8), false).no_depth_test = true
	say("带 %s 去安全的地方 · 有无人机靠近时按 E 驱赶" % str(who.get("name", "TA")), 4.0)


func _spawn_threat() -> void:
	_threat = Node3D.new()
	add_child(_threat)
	var a := randf() * TAU
	_threat.global_position = _vip.global_position + Vector3(cos(a) * 12.0, 7.0, sin(a) * 12.0)
	var body := FX.mat(ArtStyle.sw("graphite"), 0.3, 0.0, 0.6)
	FX.box(_threat, Vector3(0.7, 0.2, 0.7), Vector3.ZERO, body)
	FX.sphere(_threat, 0.12, Vector3(0, -0.12, 0.3), FX.mat(Color(1, 0.2, 0.2), 0.3, 5.0), 8)
	var l := FX.label(_threat, "⚠ E 驱赶", Vector3(0, 0.8, 0), 48, Color(1.4, 0.5, 0.4), false)
	l.no_depth_test = true
	_threat_t = 3.5
	FX.sfx(self, "error", 1.4)


func _key(k: int) -> bool:
	if k == KEY_E and _threat and is_instance_valid(_threat):
		var pl := player()
		if pl and pl.global_position.distance_to(_vip.global_position) < 8.0:
			Juice.sparkle(_threat.global_position, Color(0.6, 0.9, 1.0))
			_threat.queue_free()
			_threat = null
			_saved += 1
			shake(0.2, 0.2)
			big("驱赶成功！", Color(0.6, 1.0, 0.8), 0.5)
			FX.sfx(self, "coin")
		else:
			say("离 TA 太远了，靠近一点！", 1.5)
		return true
	return false


func _extra_status() -> String:
	return "❤ %d   驱赶 %d   剩余骚扰 %d" % [int(_hp), _saved, _events]


func _tick(delta: float) -> void:
	var pl := player()
	if pl == null:
		return
	var vp := _vip.global_position
	var to := pl.global_position - vp
	to.y = 0
	var dist := to.length()
	# 跟随：保持 2~6m；太远就停下挥手
	var moving := false
	if dist > 2.2 and dist < 6.0:
		var sp := minf(4.8, dist * 1.4)
		_vip.global_position += to.normalized() * sp * delta
		_vip.rotation.y = lerp_angle(_vip.rotation.y, atan2(to.x, to.z), clampf(delta * 5.0, 0.0, 1.0))
		moving = true
	elif dist >= 6.0 and fmod(t, 4.0) < delta:
		say("等等我！", 1.2)
	if _vip_char:
		_vip_char.call("set_local_anim", "walk" if moving else "idle")
	_hp_lbl.text = "❤ %d" % int(_hp)
	_hp_lbl.modulate = Color(0.6, 1.3, 0.7) if _hp > 50 else Color(1.4, 0.6, 0.4)
	# 骚扰事件
	if _threat == null and _events > 0:
		_ev_t -= delta
		if _ev_t <= 0.0:
			_ev_t = randf_range(9.0, 14.0)
			_events -= 1
			_spawn_threat()
	if _threat and is_instance_valid(_threat):
		_threat_t -= delta
		var tgt := _vip.global_position + Vector3(0, 2.0, 0)
		_threat.global_position = _threat.global_position.lerp(tgt, clampf(delta * 0.6, 0.0, 1.0))
		if _threat_t <= 0.0:
			_hp -= 30.0
			shake(0.3, 0.3)
			say("TA 受到了惊吓！", 1.5)
			_threat.queue_free()
			_threat = null
			if _hp <= 0.0:
				fail("护送失败……")
				return
	if vp.distance_to(_goal) < 2.2:
		var left := maxf(0.0, time_limit - t) if time_limit > 0.0 else 30.0
		win(int(_hp * 6.0) + _saved * 120 + int(left * 5.0))
