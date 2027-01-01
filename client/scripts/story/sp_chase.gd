extends "res://scripts/story/set_piece.gd"
## v46 追逐关卡：目标（无人机 / 黑影 / 小偷 / 猫）沿路径逃跑，速度随距离"橡皮筋"调整。
## 追到 catch 米内 → 成功；落后超过 lose 米持续 5 秒 → 跟丢。
## 参数：path: [[x,z,(y)],...]  target: drone|shadow|thief|cat  speed  catch  lose  time
##       s/a/b：评级按剩余时间（秒 × 10）

const Character := preload("res://scripts/world/character.gd")

var _path: Array = []
var _i := 0
var _tgt: Node3D
var _speed := 7.0
var _lost_t := 0.0
var _trail: GPUParticles3D
var _kind := "drone"
var _near_t := 0.0


func _build() -> void:
	for v in p.get("path", []):
		_path.append(vec(v))
	if _path.is_empty():
		_path = [at() + Vector3(20, 0, 0), at() + Vector3(40, 0, 20)]
	_speed = float(p.get("speed", 7.0))
	_kind = str(p.get("target", "drone"))
	_tgt = Node3D.new()
	add_child(_tgt)
	_tgt.global_position = at() + Vector3(0, 0, 6)
	match _kind:
		"drone":
			var body := FX.mat(ArtStyle.sw("graphite"), 0.3, 0.0, 0.6)
			FX.box(_tgt, Vector3(0.7, 0.2, 0.7), Vector3(0, 1.8, 0), body)
			for k in 4:
				var a := TAU * k / 4.0 + PI / 4
				FX.box(_tgt, Vector3(0.6, 0.05, 0.08), Vector3(cos(a) * 0.45, 1.85, sin(a) * 0.45), body).rotation.y = -a
				var rot := FX.cyl(_tgt, 0.28, 0.28, 0.02, Vector3(cos(a) * 0.7, 1.95, sin(a) * 0.7), FX.mat(Color(0.8, 0.9, 1.0, 0.5), 0.2), 12)
				rot.name = "Rotor%d" % k
			FX.sphere(_tgt, 0.12, Vector3(0, 1.68, 0.3), FX.mat(Color(1, 0.2, 0.2), 0.3, 5.0), 8)
			var l := OmniLight3D.new()
			l.light_color = Color(1, 0.3, 0.3)
			l.omni_range = 5.0
			l.position = Vector3(0, 1.6, 0)
			_tgt.add_child(l)
		"cat":
			var fur := FX.mat(Color(0.95, 0.6, 0.25), 0.9)
			FX.sphere(_tgt, 0.18, Vector3(0, 0.22, 0), fur, 10).scale = Vector3(0.9, 0.85, 1.7)
			FX.sphere(_tgt, 0.13, Vector3(0, 0.38, 0.28), fur, 10)
		_:
			var c := Character.new()
			_tgt.add_child(c)
			var dark := _kind == "shadow"
			c.setup({"id": "chase_" + _kind, "name": "", "pos": [0, 0], "anim": "jog", "visible": true, "alive": true},
				{"top": "#141418" if dark else "#5a4632", "skin": "#2a2a30" if dark else "#e0ac84", "hair": "#0a0a0a", "accessory": "cap"})
			c.set_show_name(false)
			c.set_local_anim("jog")
	# 拖尾粒子（醒目，方便跟踪）
	_trail = GPUParticles3D.new()
	_trail.amount = 40
	_trail.lifetime = 1.2
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3.ZERO
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.2
	pm.scale_min = 0.6
	pm.scale_max = 1.0
	_trail.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.25, 0.25)
	q.material = FX.glow_mat(Color(1.0, 0.35, 0.3, 0.6) if _kind != "cat" else Color(1.0, 0.8, 0.3, 0.6))
	_trail.draw_pass_1 = q
	_trail.local_coords = false
	_trail.position.y = 1.2
	_tgt.add_child(_trail)


func _extra_status() -> String:
	var pl := player()
	if pl == null or _tgt == null:
		return ""
	var d := pl.global_position.distance_to(_tgt.global_position)
	var bar := "▮".repeat(clampi(int(10 - d / 4.0), 0, 10)) + "▯".repeat(10 - clampi(int(10 - d / 4.0), 0, 10))
	return "距离 %.0fm  %s%s" % [d, bar, ("   ⚠ 快跟丢了！%.1f" % (5.0 - _lost_t)) if _lost_t > 0.0 else ""]


func _tick(delta: float) -> void:
	var pl := player()
	if pl == null:
		return
	var tp := _tgt.global_position
	var d := pl.global_position.distance_to(tp)
	# 橡皮筋：离得近就加速，离得远就放慢（但不停）
	var k := clampf(remap(d, float(p.get("catch", 2.2)), 30.0, 1.35, 0.55), 0.55, 1.35)
	if _i < _path.size():
		var goal: Vector3 = _path[_i]
		if _kind == "drone":
			goal.y = maxf(goal.y, 0.2) + 2.5
		var to := goal - tp
		if to.length() < 1.0:
			_i += 1
			if _i == _path.size() / 2:
				say(str(p.get("mid_line", "它往那边跑了！")), 2.5)
		else:
			var step := to.normalized() * _speed * k * delta
			_tgt.global_position = tp + step
			_tgt.rotation.y = lerp_angle(_tgt.rotation.y, atan2(to.x, to.z), clampf(delta * 6.0, 0.0, 1.0))
	else:
		# 跑到终点：原地绕圈，给玩家追上的机会
		_tgt.global_position = (_path[-1] as Vector3) + Vector3(cos(t * 1.5) * 3.0, 2.5 if _kind == "drone" else 0.0, sin(t * 1.5) * 3.0)
	for r in _tgt.get_children():
		if str(r.name).begins_with("Rotor"):
			(r as Node3D).rotation.y += delta * 40.0
	if d < float(p.get("catch", 2.2)):
		slowmo(0.5, 0.25)
		shake(0.35, 0.3)
		var left := time_limit - t if time_limit > 0.0 else 60.0 - t
		win(int(maxf(left, 0.0) * 10.0))
		return
	# 快追上时的心跳提示
	if d < 6.0:
		_near_t += delta
		if _near_t > 0.5:
			_near_t = 0.0
			FX.sfx(self, "click", 0.7)
	if d > float(p.get("lose", 40.0)):
		_lost_t += delta
		if _lost_t > 5.0:
			fail(str(p.get("lose_text", "跟丢了……")))
	else:
		_lost_t = maxf(0.0, _lost_t - delta * 2.0)
