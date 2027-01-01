extends Node3D
## v28 玩家冲浪：冲浪板架 E 取板 → 自动划水到浪区（离岸 22 米）→ 站板冲浪：
##   A/D 沿浪面左右滑（有惯性），W 加速（消耗"冲劲"，慢慢回满），不操作时被浪推向岸边；
##   转向过猛（角速度过大）或冲劲耗尽时被浪拍倒 → 落水水花 → 重新爬上板（2 秒）。
##   连续站板时间 = 得分（每 5 秒 +1 连击），头顶显示；E 结束回到岸边。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var beach: Node3D
var active := false
var state := ""                  # paddle / ride / wipeout
var _p: Node3D
var _board: MeshInstance3D
var _pos := Vector3.ZERO
var _vz := 0.0
var _vx := 0.0
var _yaw := 0.0
var _yaw_v := 0.0
var _stoke := 1.0
var _ride_t := 0.0
var _best := 0.0
var _t := 0.0
var _lbl: Label3D
var _cam: Camera3D
var _prev_cam: Camera3D


func setup(b: Node3D, _q: int) -> void:
	beach = b
	_board = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 0.08, 2.2)
	_board.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("cyan")
	m.roughness = 0.3
	_board.material_override = m
	_board.visible = false
	add_child(_board)
	_lbl = Label3D.new()
	_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_lbl.no_depth_test = true
	_lbl.font_size = 44
	_lbl.pixel_size = 0.008
	_lbl.outline_size = 10
	_lbl.visible = false
	add_child(_lbl)
	_cam = Camera3D.new()
	_cam.fov = 66
	_cam.far = 1200
	add_child(_cam)


func start(p: Node3D) -> void:
	if active:
		return
	_p = p
	active = true
	state = "paddle"
	_pos = Vector3(float(beach.shore_x) + 1.0, 0.0, p.global_position.z)
	_vx = 0.0
	_vz = 0.0
	_yaw = 0.0
	_stoke = 1.0
	_ride_t = 0.0
	_board.visible = true
	p.set("driving", true)
	p.velocity = Vector3.ZERO
	if p.get("avatar"):
		p.avatar.set_local_anim("jog")
	_prev_cam = get_viewport().get_camera_3d()
	_cam.current = true
	State.toast.emit("🏄 划水出海……到浪区后：A/D 滑行 · W 加速 · 别转太猛 · E 回岸", "info")
	beach.register_log("surf", "🏄 第一次冲浪")


func interact() -> bool:
	if not active:
		return false
	_end()
	return true


func _end() -> void:
	active = false
	_board.visible = false
	_lbl.visible = false
	if _p and is_instance_valid(_p):
		_p.global_position = Vector3(float(beach.shore_x) - 2.0, 0.4, _pos.z)
		_p.set("driving", false)
		if _p.get("avatar"):
			_p.avatar.rotation = Vector3.ZERO
			_p.avatar.position = Vector3.ZERO
			_p.avatar.set_local_anim("idle")
		var cam = _p.get("cam")
		if cam is Camera3D:
			(cam as Camera3D).current = true
	if _best > 5.0:
		State.toast.emit("🏄 最佳一次站板 %.1f 秒" % _best, "ok")


func tick(delta: float, _night: float) -> void:
	if not active or _p == null or not is_instance_valid(_p):
		return
	_t += delta
	var sx: float = beach.shore_x
	match state:
		"paddle":
			_pos.x += 3.0 * delta
			if _pos.x >= sx + 22.0:
				state = "ride"
				_ride_t = 0.0
				_yaw = PI / 2 * (1.0 if randf() < 0.5 else -1.0) * 0.6
		"ride":
			var steer := 0.0
			if Input.is_key_pressed(KEY_A):
				steer += 1.0
			if Input.is_key_pressed(KEY_D):
				steer -= 1.0
			var push := Input.is_key_pressed(KEY_W) and _stoke > 0.05
			_yaw_v = lerpf(_yaw_v, steer * 2.2, clampf(delta * 4.0, 0, 1))
			_yaw += _yaw_v * delta
			_stoke = clampf(_stoke + (-0.35 if push else 0.12) * delta, 0.0, 1.0)
			var spd := 5.0 + (4.0 if push else 0.0)
			# 沿板头方向滑 + 浪把人往岸边推
			_vz = lerpf(_vz, sin(_yaw) * spd, clampf(delta * 2.0, 0, 1))
			_vx = lerpf(_vx, cos(_yaw) * spd * 0.2 - 2.2, clampf(delta * 1.5, 0, 1))
			_pos.z += _vz * delta
			_pos.x += _vx * delta
			_ride_t += delta
			_best = maxf(_best, _ride_t)
			# 被浪推到岸边 → 重新划出去
			if _pos.x < sx + 6.0:
				state = "paddle"
				_lbl.text = "🌊 冲到岸边了，再划出去"
			# 摔：转向过猛 / 冲劲耗尽时随机
			if absf(_yaw_v) > 2.05 or (_stoke < 0.05 and randf() < delta * 0.8):
				state = "wipeout"
				_t = 0.0
				beach.splash(_pos + Vector3(0, 0.3, 0), 1.0)
				beach.sfx_at("splash", _pos, 0.8)
				Juice.float_text(_pos + Vector3(0, 2.0, 0), "扑通！%.1f 秒" % _ride_t, ArtStyle.sw("sky"), 40)
		"wipeout":
			if _t > 2.0:
				state = "ride"
				_ride_t = 0.0
				_yaw_v = 0.0
	_pos.z = clampf(_pos.z, -190.0, 190.0)
	var wh: float = beach.wave_height(_pos.x, _pos.z)
	_board.global_position = Vector3(_pos.x, wh + 0.06, _pos.z)
	_board.rotation = Vector3(0, _yaw, -_yaw_v * 0.18)
	var av = _p.get("avatar")
	var riding := state == "ride"
	_p.global_position = _board.global_position + (Vector3(0, 0.05, 0) if state != "wipeout" else Vector3(0.6, -0.9, 0))
	if av:
		(av as Node3D).rotation.y = _yaw + PI / 2 if riding else _yaw
		av.set_local_anim("idle" if riding else ("jog" if state == "paddle" else "hit"))
	# 头顶计时
	_lbl.visible = true
	_lbl.global_position = _board.global_position + Vector3(0, 2.6, 0)
	if riding:
		var combo := int(_ride_t / 5.0)
		_lbl.text = "🏄 %.1f 秒%s  冲劲 %s" % [_ride_t, ("  ×%d" % combo) if combo > 0 else "", "▮".repeat(int(_stoke * 5.0))]
		_lbl.modulate = ArtStyle.sw("gold") if combo >= 2 else ArtStyle.sw("white")
		if _ride_t > 20.0:
			beach.register_log("surf_20", "🏄 站板 20 秒", true)
	elif state == "paddle":
		_lbl.text = "🏊 划水中……"
	# 追尾镜头
	var back := Vector3(-7.0, 3.2, -sin(_yaw) * 4.0)
	_cam.global_position = _cam.global_position.lerp(_board.global_position + back, clampf(delta * 3.0, 0, 1))
	_cam.look_at(_board.global_position + Vector3(0, 1.0, 0), Vector3.UP)
