extends Node
## 滑板（v17，对标《Tony Hawk》的手感简化版）：挂在主人公上，按 K 掏出 / 收起。
##   Shift 蹬板加速 · A/D 转向 · 空格 Ollie（按住越久跳越高）· 空中 A/D 转体（180 / 360 / 540）
##   Ctrl 蹲下（加速 + 过低矮障碍）· 贴近台阶 / 长椅 / 栏杆边缘时按 Q 磨杆（Grind，沿边缘滑行）
##   落地：转体接近整数圈 = 完美落地（加分 + 保留速度）；歪了会踉跄减速
## 连招分数：Ollie 50 · 转体每 180° 100 · 磨杆每秒 80 · 完美落地 ×1.5；连续动作不落地 = 连击倍率

const ArtStyle := preload("res://scripts/core/art_style.gd")

var player
var active := false
var speed := 0.0
var _board: MeshInstance3D
var _spin := 0.0
var _air := false
var _charge := 0.0
var _grind := false
var _grind_dir := Vector3.ZERO
var _grind_t := 0.0
var _combo_score := 0
var _combo_mult := 1
var _tricks: Array = []
var _heading := 0.0


func setup(p) -> void:
	player = p
	_board = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.28, 0.05, 0.85)
	_board.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("coral")
	m.roughness = 0.5
	_board.material_override = m
	_board.visible = false
	p.add_child(_board)
	for z in [-0.28, 0.28]:
		for x in [-0.1, 0.1]:
			var w := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.04
			cm.bottom_radius = 0.04
			cm.height = 0.04
			w.mesh = cm
			w.rotation.z = PI / 2
			w.position = Vector3(x, -0.05, z)
			var wm := StandardMaterial3D.new()
			wm.albedo_color = ArtStyle.sw("offwhite")
			w.material_override = wm
			_board.add_child(w)


func toggle() -> void:
	active = not active
	_board.visible = active
	speed = Vector2(player.velocity.x, player.velocity.z).length() if active else 0.0
	_heading = player.avatar.rotation.y
	if active:
		State.toast.emit("🛹 Shift 蹬板 · 空格 Ollie · 空中 A/D 转体 · Ctrl 蹲 · 贴边按 Q 磨杆 · K 收起", "info")
	else:
		player.avatar.rotation.x = 0.0
	Juice.play("switch", 1.2)


## 每帧由 player_controller 调用（active 时代替跑酷）；返回动画名
func step(delta: float) -> String:
	var on_floor: bool = player.is_on_floor()
	var steer := (1.0 if Input.is_key_pressed(KEY_A) else 0.0) - (1.0 if Input.is_key_pressed(KEY_D) else 0.0)
	var crouch := Input.is_key_pressed(KEY_CTRL)
	var jump := Input.is_key_pressed(KEY_SPACE)
	var v: Vector3 = player.velocity
	# ---------------- 磨杆 ----------------
	if _grind:
		_grind_t += delta
		v = _grind_dir * maxf(speed, 6.0)
		v.y = 0.0
		player.velocity = v
		_combo_score += int(80 * delta)
		player.avatar.rotation.y = atan2(_grind_dir.x, _grind_dir.z)
		_board.rotation.y = PI / 2
		if Engine.get_process_frames() % 4 == 0:
			Juice.sparkle(player.global_position + Vector3(0, 0.1, 0), ArtStyle.sw("amber"))
		if not _edge_below() or jump:
			_grind = false
			_board.rotation.y = 0.0
			_trick("磨杆 %.1f 秒" % _grind_t, 0)
			if jump:
				v.y = 6.5
				player.velocity = v
				_air = true
		return "crouch"
	if on_floor:
		if _air:
			_land()
		_air = false
		# 蹬板加速 / 自然减速
		if Input.is_key_pressed(KEY_SHIFT) and not crouch:
			speed = minf(speed + 9.0 * delta, 11.0)
		else:
			speed = maxf(speed - (1.2 if not crouch else 0.6) * delta, 0.0)
		if Input.is_key_pressed(KEY_S):
			speed = maxf(speed - 12.0 * delta, 0.0)
		if crouch:
			speed = minf(speed + 1.5 * delta, 13.0)
		_heading += steer * (2.2 if speed > 2.0 else 3.2) * delta
		var fwd := Vector3(sin(_heading), 0, cos(_heading))
		v.x = fwd.x * speed
		v.z = fwd.z * speed
		v.y = -0.5
		# Ollie：按住蓄力，松开起跳
		if jump:
			_charge = minf(0.5, _charge + delta)
		elif _charge > 0.0:
			v.y = 5.5 + _charge * 7.0
			_charge = 0.0
			_air = true
			_spin = 0.0
			_trick("Ollie", 50)
			Juice.play("switch", 1.5)
		# 贴近边缘按 Q：磨杆
		if Input.is_key_pressed(KEY_Q) and speed > 3.0:
			var e := _edge_near()
			if e != Vector3.ZERO:
				_grind = true
				_grind_t = 0.0
				_grind_dir = e if e.dot(fwd) >= 0.0 else -e
				player.global_position.y += 0.35
				Juice.play("coin", 0.7)
		player.avatar.rotation.y = _heading
	else:
		_air = true
		v.y -= 20.0 * delta
		# 空中转体
		var ds := steer * 7.0 * delta
		_spin += ds
		player.avatar.rotation.y += ds
		v.x = move_toward(v.x, 0.0, 0.5 * delta)
		v.z = move_toward(v.z, 0.0, 0.5 * delta)
	player.velocity = v
	_board.position = Vector3(0, 0.06 if not crouch else 0.04, 0)
	_board.rotation.y = player.avatar.rotation.y
	State.set_meta("speed_lines", clampf((speed - 8.0) / 5.0, 0.0, 0.5))
	if _air:
		return "cheer" if absf(_spin) > 1.0 else "jog"
	return "sit" if crouch else ("walk" if speed > 0.5 else "idle")


func _land() -> void:
	var turns := absf(_spin) / PI         # 半圈数
	var clean := absf(turns - roundf(turns)) < 0.3
	var halves := int(roundf(turns))
	if halves >= 1:
		_trick("转体 %d°" % (halves * 180), 100 * halves)
	if clean:
		_heading = player.avatar.rotation.y if halves % 2 == 0 else player.avatar.rotation.y
		_heading = player.avatar.rotation.y
		if halves >= 1:
			_combo_mult += 1
		Juice.dust(player.global_position)
		_finish_combo(true)
	else:
		speed *= 0.3
		player.avatar.rotation.y = _heading
		Juice.shake(0.08, 0.2)
		Juice.float_on_player("摔了一跤……", ArtStyle.sw("silver"))
		_finish_combo(false)
	_spin = 0.0


func _trick(label_text: String, pts: int) -> void:
	_tricks.append(label_text)
	_combo_score += pts
	Juice.float_text(player.global_position + Vector3(0, 2.4, 0), label_text, ArtStyle.sw("mint"), 40)


func _finish_combo(ok: bool) -> void:
	if _tricks.is_empty():
		return
	if ok and _combo_score > 0:
		var total := int(_combo_score * _combo_mult * (1.5 if _tricks.size() >= 3 else 1.0))
		Juice.float_on_player("%s  +%d" % [" + ".join(_tricks.slice(-3)), total], ArtStyle.sw("gold"))
		Juice.play("coin", 1.0 + minf(_combo_mult, 6) * 0.08)
	_tricks.clear()
	_combo_score = 0
	_combo_mult = 1


# ---------------- 磨杆边缘探测 ----------------
## 前方 1 米内、离地 0.3~1.2 米高的边缘：用两条前后射线探测台阶 / 长椅 / 围边的顶面，返回边缘方向
func _edge_near() -> Vector3:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var p: Vector3 = player.global_position
	for ang in [0.0, PI / 2, -PI / 2]:
		var d := Vector3(sin(_heading + ang), 0, cos(_heading + ang))
		var from := p + d * 0.9 + Vector3(0, 1.4, 0)
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -1.4, 0), 1)
		q.exclude = [player.get_rid()]
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var h: float = (hit["position"] as Vector3).y - p.y
			if h > 0.25 and h < 1.2:
				var n: Vector3 = hit["normal"]
				var along := n.cross(d).normalized()
				if along.length() < 0.1:
					along = Vector3(d.z, 0, -d.x)
				return Vector3(along.x, 0, along.z).normalized()
	return Vector3.ZERO


func _edge_below() -> bool:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var from: Vector3 = player.global_position + Vector3(0, 0.3, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -0.9, 0), 1)
	q.exclude = [player.get_rid()]
	return not space.intersect_ray(q).is_empty()
