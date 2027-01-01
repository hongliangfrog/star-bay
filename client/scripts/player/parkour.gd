extends RefCounted
## 跑酷运动模块（v13）：由 player_controller._physics_process 每帧调用 step()。
## 状态：ground / air / slide / wall_run（贴墙）/ climb / glide / roll
## 手感要点（对标《旷野之息》《A Short Hike》）：
##   土狼时间 + 跳跃缓冲、可变跳高、下落更快、空中可控、落地保留动量、
##   蹬墙跳沿墙面法线反弹、攀爬到顶自动翻越、高处按住空格滑翔、高落差自动翻滚
## 体力：冲刺 / 攀爬 / 滑翔消耗，地面回复；耗尽时进入"喘气"0.8 秒
## 能力由服务器解锁（abilities）：wall_jump / slide / glide / double_jump

signal action(name: String)      # jump / double_jump / wall_jump / slide / climb_top / glide / roll / land

var body: CharacterBody3D
var state := "ground"
var abilities: Dictionary = {"jump": true, "sprint": true, "vault": true, "climb": true}
var stamina := 100.0
var exhausted := 0.0
var _coyote := 0.0
var _buffer := 0.0
var _jump_held := false
var _air_jumps := 0
var _slide_t := 0.0
var _slide_dir := Vector3.ZERO
var _wall_n := Vector3.ZERO
var _wall_t := 0.0
var _fall_y0 := 0.0
var _peak_y := 0.0
var _roll_t := 0.0
var flow := 0.0            # 流畅度（连续跑酷动作累计）
var flow_chain := 0
var _flow_idle := 0.0
var squash := Vector3.ONE  # 给角色根节点的弹性挤压


func _t(k: String, d: float) -> float:
	return Tuning.f("parkour", k, d)


func set_abilities(list: Array) -> void:
	for a in list:
		abilities[str(a)] = true


func has(a: String) -> bool:
	return bool(abilities.get(a, false))


## 每帧：input_dir 为世界空间的期望方向（已归一），want_sprint / jump_pressed / jump_held / slide_pressed
## 返回动画名（idle / walk / jog / sprint / jump / fall / slide / climb / glide / roll / wall）
func step(delta: float, input_dir: Vector3, want_sprint: bool, jump_pressed: bool, jump_held: bool, slide_pressed: bool,
		base_speed: float) -> String:
	var v := body.velocity
	var on_floor := body.is_on_floor()
	var g := _t("gravity", 20.0)
	_jump_held = jump_held
	if jump_pressed:
		_buffer = _t("buffer", 0.12)
	else:
		_buffer = maxf(0.0, _buffer - delta)
	exhausted = maxf(0.0, exhausted - delta)
	_roll_t = maxf(0.0, _roll_t - delta)
	_flow_idle += delta
	if _flow_idle > 1.6 and flow > 0.0:
		_end_flow()
	var sprinting := want_sprint and input_dir != Vector3.ZERO and stamina > 1.0 and exhausted <= 0.0 and has("sprint")
	var anim := "idle"

	# ---------------- 地面 ----------------
	if on_floor:
		if state in ["air", "glide", "wall"]:
			_land(v)
		_coyote = _t("coyote", 0.12)
		_air_jumps = 1 if has("double_jump") else 0
		if state != "slide":
			state = "ground"
		# 体力回复
		if not sprinting:
			stamina = minf(_t("stamina", 100.0), stamina + _t("stamina_regen", 28.0) * delta)
	else:
		_coyote = maxf(0.0, _coyote - delta)
		if state == "ground":
			state = "air"
			_fall_y0 = body.global_position.y
			_peak_y = _fall_y0
		_peak_y = maxf(_peak_y, body.global_position.y)

	# ---------------- 滑铲 ----------------
	if state == "slide":
		_slide_t -= delta
		var sv := _slide_dir * lerpf(base_speed, _t("slide_speed", 11.0), clampf(_slide_t / _t("slide_time", 0.6), 0, 1))
		v.x = sv.x
		v.z = sv.z
		v.y = -1.0 if on_floor else v.y - g * delta
		if _slide_t <= 0.0 or not on_floor:
			state = "ground" if on_floor else "air"
		body.velocity = v
		if _buffer > 0.0 and on_floor:     # 滑铲跳：保留速度
			_do_jump(v, 1.05)
			return "jump"
		return "slide"
	if slide_pressed and on_floor and has("slide") and Vector2(v.x, v.z).length() > base_speed * 0.8:
		state = "slide"
		_slide_t = _t("slide_time", 0.6)
		_slide_dir = Vector3(v.x, 0, v.z).normalized()
		_flow_add("slide", 1.0)
		action.emit("slide")
		body.velocity = v
		return "slide"

	# ---------------- 攀爬 / 贴墙 ----------------
	var wall := _wall_contact()
	if not on_floor and wall != Vector3.ZERO and has("climb") and input_dir.dot(-wall) > 0.5 and stamina > 0.5 and exhausted <= 0.0:
		state = "climb"
		_wall_n = wall
		_wall_t = 0.25
		stamina -= _t("climb_cost", 22.0) * delta
		v = -wall * 0.6 + Vector3.UP * _t("climb_speed", 3.2)
		if stamina <= 0.0:
			exhausted = 0.8
		# 到顶：前方头顶高度已无墙 → 翻越
		if not _wall_at(Vector3.UP * 1.3):
			v = Vector3.UP * 5.0 - wall * 3.5
			action.emit("climb_top")
			_flow_add("vault", 1.0)
			state = "air"
		if _buffer > 0.0 and has("wall_jump"):
			_buffer = 0.0
			v = wall * _t("wall_push", 6.0) + Vector3.UP * _t("wall_jump_v", 7.0)
			state = "air"
			action.emit("wall_jump")
			_flow_add("wall_jump", 1.5)
			stamina -= 8.0
		body.velocity = v
		return "climb"
	if wall != Vector3.ZERO and not on_floor:
		_wall_n = wall
		_wall_t = 0.2
	else:
		_wall_t = maxf(0.0, _wall_t - delta)

	# ---------------- 水平移动 ----------------
	var speed := _t("sprint", 9.5) if sprinting else base_speed
	if sprinting:
		stamina -= _t("sprint_cost", 14.0) * delta
		if stamina <= 0.0:
			exhausted = 1.0
	var hv := Vector2(v.x, v.z)
	var want := Vector2(input_dir.x, input_dir.z) * speed
	if on_floor:
		var t_acc := Tuning.f("move", "accel_time", 0.18) if input_dir != Vector3.ZERO else Tuning.f("move", "brake_time", 0.12)
		hv = hv.move_toward(want, maxf(speed, 1.0) / maxf(0.02, t_acc) * delta)
	else:
		# 空中：保留动量，只允许部分转向
		var ac := _t("air_control", 0.55)
		if input_dir != Vector3.ZERO:
			hv = hv.move_toward(want if want.length() > hv.length() * 0.8 else want.normalized() * hv.length(), speed * ac * 4.0 * delta)
	v.x = hv.x
	v.z = hv.y

	# ---------------- 跳跃 ----------------
	var jumped := false
	if _buffer > 0.0:
		if on_floor or _coyote > 0.0:
			_do_jump(v, 1.0)
			v = body.velocity
			jumped = true
		elif _wall_t > 0.0 and has("wall_jump"):
			_buffer = 0.0
			v = _wall_n * _t("wall_push", 6.0) + Vector3.UP * _t("wall_jump_v", 7.0) + Vector3(v.x, 0, v.z) * 0.3
			action.emit("wall_jump")
			_flow_add("wall_jump", 1.5)
			_wall_t = 0.0
		elif _air_jumps > 0:
			_air_jumps -= 1
			_buffer = 0.0
			v.y = _t("jump_v", 7.2) * 0.9
			action.emit("double_jump")
			_flow_add("double_jump", 1.2)

	# ---------------- 重力 / 滑翔 ----------------
	if jumped:
		pass     # 起跳这一帧仍"在地面"，不能被地面分支压回去
	elif not on_floor:
		var gliding := state == "glide"
		var can_glide := has("glider") and jump_held and v.y < 0.0 and stamina > 0.5 and _height_above_ground() > 2.5
		if can_glide and not gliding and not jump_pressed:
			state = "glide"
			action.emit("glide")
			_flow_add("glide", 1.0)
		elif gliding and (not jump_held or stamina <= 0.0):
			state = "air"
		if state == "glide":
			stamina -= _t("glide_cost", 6.0) * delta
			v.y = maxf(v.y - g * 0.3 * delta, -_t("glide_fall", 2.0))
			var fwd := input_dir if input_dir != Vector3.ZERO else Vector3(v.x, 0, v.z).normalized()
			var gv := Vector2(v.x, v.z).move_toward(Vector2(fwd.x, fwd.z) * _t("glide_speed", 8.5), 6.0 * delta)
			v.x = gv.x
			v.z = gv.y
			_fall_y0 = body.global_position.y     # 滑翔后落地不翻滚
			_peak_y = body.global_position.y
			anim = "glide"
		else:
			var mult := _t("fall_mult", 1.6) if v.y < 0.0 else (1.0 if _jump_held else 1.0 / maxf(0.2, _t("jump_cut", 0.45)))
			v.y -= g * mult * delta
			v.y = maxf(v.y, -40.0)
	else:
		v.y = -0.5

	body.velocity = v
	# ---------------- 动画 ----------------
	if _roll_t > 0.0:
		return "roll"
	if state == "glide":
		return "glide"
	if not on_floor:
		return "jump" if v.y > 0.5 else "fall"
	var hs := Vector2(v.x, v.z).length()
	if hs < 0.5:
		return "idle"
	if sprinting:
		return "sprint"
	return "jog" if hs > 5.0 else "walk"


func _do_jump(v: Vector3, k: float) -> void:
	v.y = _t("jump_v", 7.2) * k
	body.velocity = v
	_buffer = 0.0
	_coyote = 0.0
	state = "air"
	_fall_y0 = body.global_position.y
	_peak_y = _fall_y0
	action.emit("jump")
	_flow_add("jump", 0.5)
	squash = Vector3(0.85, 1.22, 0.85) * 1.0


func _land(v: Vector3) -> void:
	var was_glide := state == "glide"
	var drop := _peak_y - body.global_position.y
	state = "ground"
	if drop > _t("roll_height", 3.5) and not was_glide:
		_roll_t = 0.45
		action.emit("roll")
		_flow_add("roll", 1.0)
		Juice.shake(clampf(drop * 0.02, 0.05, 0.25), 0.25)
	else:
		action.emit("land")
	var k := clampf(absf(v.y) / 14.0, 0.05, 0.35) * _t("squash", 1.0)
	squash = Vector3(1.0 + k, 1.0 - k, 1.0 + k)
	Juice.dust(body.global_position)


## 弹性挤压：每帧向 (1,1,1) 回弹，返回当前缩放
func squash_step(delta: float) -> Vector3:
	squash = squash.lerp(Vector3.ONE, clampf(delta * 12.0, 0, 1))
	return squash


func _flow_add(name: String, pts: float) -> void:
	flow += pts
	flow_chain += 1
	_flow_idle = 0.0


func _end_flow() -> void:
	if flow_chain >= 3:
		action.emit("flow:%d:%d" % [flow_chain, int(flow * 10)])
	flow = 0.0
	flow_chain = 0


# ---------------- 物理探测 ----------------
func _space() -> PhysicsDirectSpaceState3D:
	return body.get_world_3d().direct_space_state


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [body.get_rid()]
	return _space().intersect_ray(q)


## 身体前方 / 四周是否贴墙：返回墙面法线（水平）或 ZERO
func _wall_contact() -> Vector3:
	for i in body.get_slide_collision_count():
		var c := body.get_slide_collision(i)
		var n := c.get_normal()
		if absf(n.y) < 0.35:
			return Vector3(n.x, 0, n.z).normalized()
	return Vector3.ZERO


func _wall_at(offset: Vector3) -> bool:
	if _wall_n == Vector3.ZERO:
		return false
	var from := body.global_position + Vector3(0, 0.9, 0) + offset
	return not _ray(from, from - _wall_n * 0.9).is_empty()


func _height_above_ground() -> float:
	var from := body.global_position + Vector3(0, 0.2, 0)
	var hit := _ray(from, from + Vector3(0, -60, 0))
	return 60.0 if hit.is_empty() else from.y - (hit["position"] as Vector3).y
