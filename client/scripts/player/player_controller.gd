extends CharacterBody3D
## 主人公第三人称控制器：WASD 移动、Shift 跑、鼠标右键转视角、滚轮缩放；
## 以 10 Hz 上报位置；靠近设施 / 居民时检测可交互对象。驾驶时由 vehicle_controller 接管。

const Character := preload("res://scripts/world/character.gd")
const Parkour := preload("res://scripts/player/parkour.gd")
const StaminaRing := preload("res://scripts/player/stamina_ring.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

signal focus_changed(kind: String, id: String, label: String)
signal flow_combo(chain: int, score: int)

var parkour: Parkour
var skateboard: Node       # v17：滑板
var stamina_ring: StaminaRing
var combat: Node          # v14：山海界战斗控制器（realm.gd 挂载）
var _space_prev := false
var _slide_prev := false
var _run_hold := 0.0

const WALK := 4.2          # 米 / 真实秒
const RUN := 8.0
const GRAVITY := 20.0
const SEND_HZ := 10.0

var avatar: Node3D         # Character 表现节点
var cam_pivot: Node3D
var cam_arm: SpringArm3D
var cam: Camera3D
var yaw := 0.0
var pitch := -0.35
var arm_len := 7.0
var active := true
var driving := false
var focus_kind := ""
var focus_id := ""
var _send_acc := 0.0
var _rot_drag := false
var _last_sent := Vector3.INF
var _anim := "idle"

# v11：手感 / 镜头
var _move_speed := 0.0
var _was_on_floor := true
var _fall_v := 0.0
var _dust_acc := 0.0
var _cam_pos := Vector3.ZERO        # 弹簧跟随的注视点（世界坐标）
var _cam_vel := Vector3.ZERO
var _cam_yaw_s := 0.0               # 滞后的镜头 yaw
var _cam_init := false
var _kick := 0.0
var _kick_v := 0.0
var dialog_target: Node3D           # 非空：对话过肩构图
var _shoulder_s := 0.0              # v18：越肩偏移（平滑）


## 临界阻尼弹簧：x 追 target，omega 为频率（无过冲、帧率无关）
static func spring(x: Vector3, v: Vector3, target: Vector3, omega: float, dt: float) -> Array:
	var f := 1.0 + 2.0 * dt * omega
	var oo := omega * omega
	var hoo := dt * oo
	var hhoo := dt * hoo
	var det := 1.0 / (f + hhoo)
	var nx := (f * x + dt * v + hhoo * target) * det
	var nv := (v + hoo * (target - x)) * det
	return [nx, nv]


## v14：锁定目标时，镜头 yaw 转向"玩家 → 目标"方向（越肩构图）
func _combat_lock_cam(delta: float) -> void:
	if combat == null or not is_instance_valid(combat):
		return
	var t = combat.lock_target
	if t == null or not is_instance_valid(t):
		return
	var to: Vector3 = t.global_position - global_position
	var want := atan2(-to.x, -to.z)
	yaw = lerp_angle(yaw, want, clampf(delta * 6.0, 0, 1))


## 战斗中受击 / Boss 冲击波推开
func knockback(v: Vector3) -> void:
	if combat and is_instance_valid(combat) and combat.enabled:
		combat.knockback(v)
	else:
		velocity.x = v.x
		velocity.z = v.z


func take_enemy_hit(dmg: float, from: Vector3, unblockable: bool, src: Node) -> void:
	if combat and is_instance_valid(combat) and combat.enabled:
		combat.take_enemy_hit(dmg, from, unblockable, src)
	elif invasion_hit.is_valid():
		invasion_hit.call(dmg, from)     # v17：星湾保卫战中的受击由保卫战管理器结算


# Hitbox / 保卫战判定需要的字段
var team := "player"
var alive := true
var radius := 0.45
var aim_h := 1.1
var invasion_hit: Callable = Callable()


func cam_fx_kick(amount: float) -> void:
	_kick_v -= amount * 18.0


func _update_camera(delta: float, running: bool) -> void:
	var h := Tuning.f("camera", "height", 2.2)
	var target := global_position + Vector3(0, h, 0)
	if not _cam_init or _cam_pos.distance_to(target) > 15.0:
		# 首帧 / 传送（进出室内）：直接对齐，不做弹簧飞行
		_cam_vel = Vector3.ZERO
		_cam_pos = target
		_cam_yaw_s = yaw
		_cam_init = true
	var r := spring(_cam_pos, _cam_vel, target, Tuning.f("camera", "spring_freq", 4.5), delta)
	_cam_pos = r[0]
	_cam_vel = r[1]
	# 转身滞后：镜头 yaw 以一阶滞后追随
	var lag := maxf(0.01, Tuning.f("camera", "yaw_lag", 0.12))
	_cam_yaw_s = lerp_angle(_cam_yaw_s, yaw, clampf(delta / lag, 0, 1))
	# 落地回弹（弹簧）
	_kick_v += (-120.0 * _kick - 22.0 * _kick_v) * delta
	_kick += _kick_v * delta
	cam_pivot.top_level = true
	cam_pivot.global_position = _cam_pos + Vector3(0, _kick, 0)
	var fov_goal := Tuning.f("camera", "fov_run", 66.0) if running else Tuning.f("camera", "fov", 60.0)
	if Settings.art_style == "real":
		fov_goal -= 6.0          # v74 写实：更窄的视角（更"电影"、人物更有分量）
	var len_goal := arm_len
	var yaw_goal := _cam_yaw_s
	var pitch_goal := pitch
	if dialog_target != null and is_instance_valid(dialog_target):
		# 过肩构图：镜头在主人公右后方，看向对方
		var d := dialog_target.global_position - global_position
		yaw_goal = atan2(-d.x, -d.z) + 0.45
		pitch_goal = -0.12
		len_goal = 3.2
		fov_goal = Tuning.f("camera", "dialog_fov", 42.0)
		_cam_yaw_s = lerp_angle(_cam_yaw_s, yaw_goal, clampf(delta * 3.0, 0, 1))
		yaw_goal = _cam_yaw_s
	cam_pivot.rotation = Vector3(pitch_goal, yaw_goal, 0)
	cam_arm.spring_length = lerpf(cam_arm.spring_length, len_goal, clampf(delta * 6.0, 0, 1))
	cam.fov = lerpf(cam.fov, fov_goal, clampf(delta * 4.0, 0, 1))
	# 镜头震动（Juice.shake）+ v18 越肩偏移（持枪时镜头偏右肩，准星不被角色挡住）
	var sh := Juice.shake_offset()
	var shoulder := float(get_meta("shoulder", 0.0))
	_shoulder_s = lerpf(_shoulder_s, shoulder, clampf(delta * 8.0, 0, 1))
	cam.h_offset = sh.x + _shoulder_s * 1.1
	cam.v_offset = sh.y + _shoulder_s * 0.25
	if _shoulder_s > 0.05:
		cam_arm.spring_length = lerpf(cam_arm.spring_length, minf(arm_len, 3.4 if shoulder > 0.9 else 4.4), clampf(delta * 8.0, 0, 1))
	_apply_dof(dialog_target != null and Tuning.f("camera", "dialog_dof", 1.0) > 0.0)


func _apply_dof(on: bool) -> void:
	if cam.attributes == null:
		cam.attributes = CameraAttributesPractical.new()
	var ca := cam.attributes as CameraAttributesPractical
	# v74 写实：平时也开轻微远景景深（45m 外渐虚）；对话时仍是近景景深
	var real_far := Settings.art_style == "real" and Settings.quality >= 1
	ca.dof_blur_far_enabled = on or real_far
	ca.dof_blur_far_distance = 5.0 if on else 45.0
	ca.dof_blur_far_transition = 4.0 if on else 40.0
	ca.dof_blur_amount = 0.08 if on else (0.05 if real_far else 0.0)


func setup(appearance: Dictionary, info: Dictionary) -> void:
	add_to_group("player")
	collision_layer = 4
	collision_mask = 1 | 2          # v80：1 = 世界（地面 / 墙），2 = 车辆（街上的车流 / 停着的车不能穿过）
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	add_child(cs)
	avatar = Character.new()
	avatar.add_to_group("player_avatar")       # v77：主人公不参与远距离隐藏 LOD
	add_child(avatar)
	avatar.setup(info, appearance)
	avatar.set_show_name(false)
	avatar.position = Vector3.ZERO
	cam_pivot = Node3D.new()
	cam_pivot.position = Vector3(0, 1.6, 0)
	add_child(cam_pivot)
	arm_len = Tuning.f("camera", "distance", 5.5)
	pitch = Tuning.f("camera", "pitch", -0.21)
	cam_arm = SpringArm3D.new()
	cam_arm.spring_length = arm_len
	cam_arm.collision_mask = 1
	cam_arm.margin = 0.3
	cam_pivot.add_child(cam_arm)
	cam = Camera3D.new()
	cam.fov = Tuning.f("camera", "fov", 60.0)
	cam.far = 1500.0
	cam_arm.add_child(cam)
	var p: Array = info.get("pos", [0, 0])
	global_position = Vector3(float(p[0]), 0.3, float(p[1]))
	yaw = float(info.get("heading", 0.0)) + PI
	# v13：跑酷
	parkour = Parkour.new()
	parkour.body = self
	parkour.action.connect(_on_parkour_action)
	stamina_ring = StaminaRing.new()
	var cl := CanvasLayer.new()
	cl.layer = 3
	add_child(cl)
	cl.add_child(stamina_ring)
	floor_max_angle = deg_to_rad(50)
	floor_snap_length = 0.25
	skateboard = preload("res://scripts/player/skateboard.gd").new()
	add_child(skateboard)
	skateboard.setup(self)
	if not Tuning.feature("adventure"):   # 1.2：冒险线停放时服务器没有 adventure 系统（试玩：开局弹「未知消息类型」）
		return
	TownClient.request("adv_abilities", {}, func(m):
		if m.get("abilities") is Array:
			parkour.set_abilities(m["abilities"]))


func _on_parkour_action(n: String) -> void:
	match n:
		"jump":
			Juice.play("switch", 1.4)
		"double_jump":
			Juice.play("switch", 1.8)
			Juice.sparkle(global_position + Vector3(0, 0.3, 0), ArtStyle.sw("lamp_cool"))
		"wall_jump":
			Juice.play("switch", 1.6)
			Juice.dust(global_position + Vector3(0, 0.8, 0))
			Juice.shake(0.05, 0.12)
		"slide":
			Juice.play("door", 1.6)
			Juice.dust(global_position)
		"climb_top":
			Juice.play("click", 0.8)
		"glide":
			Juice.play("chime", 1.3)
		"roll":
			Juice.play("door", 0.8)
			cam_fx_kick(0.08)
		"land":
			Juice.footstep(global_position, get_meta("indoor", false))
		_:
			if n.begins_with("flow:"):
				var parts := n.split(":")
				var chain := int(parts[1])
				Juice.float_on_player("流畅 ×%d" % chain, ArtStyle.sw("mint"))
				Juice.play("coin", 1.0 + minf(chain, 8) * 0.06)
				flow_combo.emit(chain, int(parts[2]))


var _safe_pos := Vector3.INF
var _safe_acc := 0.0


## 脚下 dist 米内是否有地面（世界层）
func _ground_below(dist: float) -> bool:
	var from := global_position + Vector3(0, 0.5, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -dist - 0.5, 0), 1)
	q.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## v80：把主人公安全放到某点——向下探测真实地面（从上方 6m 打到下方 6m），并给 0.25 秒落地保护
func place_safely(p: Vector3) -> void:
	var from := Vector3(p.x, p.y + 6.0, p.z)
	var q := PhysicsRayQueryParameters3D.create(from, Vector3(p.x, p.y - 6.0, p.z), 1)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var y := float((hit["position"] as Vector3).y) + 0.3 if not hit.is_empty() else maxf(p.y, 0.5)
	global_position = Vector3(p.x, y, p.z)
	velocity = Vector3.ZERO
	set_meta("land_grace", 0.25)
	_safe_pos = global_position


func make_current() -> void:
	cam.current = true


func _unhandled_input(ev: InputEvent) -> void:
	if not active or driving:
		return
	var fighting: bool = combat != null and is_instance_valid(combat) and combat.enabled
	if fighting and ev is InputEventMouseMotion and not _rot_drag:
		# 战斗中：鼠标直接转镜头（右键被重击占用）
		var mm0 := ev as InputEventMouseMotion
		if Input.is_key_pressed(KEY_ALT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			yaw -= mm0.relative.x * 0.006
			pitch = clampf(pitch - mm0.relative.y * 0.004, -1.2, 0.35)
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and not fighting:
			_rot_drag = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			arm_len = clampf(arm_len * 0.9, 2.5, 22.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			arm_len = clampf(arm_len * 1.1, 2.5, 22.0)
	elif ev is InputEventMouseMotion and _rot_drag:
		var mm := ev as InputEventMouseMotion
		yaw -= mm.relative.x * 0.006
		pitch = clampf(pitch - mm.relative.y * 0.004, -1.2, 0.35)


func _physics_process(delta: float) -> void:
	if not active or driving:
		return
	var input := Vector2.ZERO
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	# v82：多步骤交互播放期间禁用 WASD（§4.3，由 interaction_runner 设置 no_input，到达 / 结束清除）
	if not typing and not bool(get_meta("no_input", false)):
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			input.y -= 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			input.y += 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			input.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			input.x += 1
		if Input.is_key_pressed(KEY_Q):
			yaw += delta * 2.0
		if Input.is_key_pressed(KEY_E) and false:
			yaw -= delta * 2.0
	var running := Input.is_key_pressed(KEY_SHIFT)
	var speed := Tuning.f("move", "run", RUN) if running else Tuning.f("move", "walk", WALK)
	var dir := Vector3.ZERO
	if input != Vector2.ZERO:
		input = input.normalized()
		var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
		var right := Vector3(cos(yaw), 0, -sin(yaw))
		dir = (right * input.x + fwd * -input.y).normalized()
		# v11：转身有角速度上限（大角度掉头时不会瞬间翻转）
		var target_rot := atan2(dir.x, dir.z)
		var diff := wrapf(target_rot - avatar.rotation.y, -PI, PI)
		var max_step := Tuning.f("move", "turn_rate", 11.0) * delta
		avatar.rotation.y += clampf(diff, -max_step, max_step)
	# v14：山海界战斗：战斗动作（攻击 / 闪身 / 喝药 / 受击）进行中由战斗控制器接管移动；
	#      自由状态下仍用跑酷移动，但空格改为闪身（不跳）
	var in_combat: bool = combat != null and is_instance_valid(combat) and combat.enabled
	if in_combat and combat.step(delta):
		_update_camera(delta, false)
		_combat_lock_cam(delta)
		return
	# v13：跑酷模块接管移动（起步刹车曲线 / 跳跃 / 冲刺 / 滑铲 / 攀爬 / 蹬墙 / 滑翔 / 翻滚）
	var jump_held := not typing and not in_combat and Input.is_key_pressed(KEY_SPACE)
	var jump_pressed := jump_held and not _space_prev
	_space_prev = jump_held
	var slide_now := not typing and (Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C))
	var slide_pressed := slide_now and not _slide_prev
	_slide_prev = slide_now
	var base := Tuning.f("move", "run", RUN) if running else Tuning.f("move", "walk", WALK)
	# 冲刺 = 奔跑状态下再按住 Shift 一段时间（跑 0.6 秒后自动进入冲刺，消耗体力）
	_run_hold = _run_hold + delta if running and dir != Vector3.ZERO else 0.0
	if skateboard and skateboard.active:
		_anim = skateboard.step(delta)       # v17：滑板接管移动
	else:
		_anim = parkour.step(delta, dir, running and _run_hold > 0.6, jump_pressed, jump_held, slide_pressed, base)
	# v80：出门 / 传送后的落地保护——碰撞体可能下一帧才进物理空间，这段时间不受重力
	var grace := float(get_meta("land_grace", 0.0))
	if grace > 0.0:
		set_meta("land_grace", grace - delta)
		velocity.y = maxf(velocity.y, 0.0)
	move_and_slide()
	_move_speed = Vector2(velocity.x, velocity.z).length()
	if not get_meta("indoor", false):
		if is_on_floor() and global_position.y > -1.0:
			_safe_acc += delta
			if _safe_acc > 0.5:
				_safe_acc = 0.0
				_safe_pos = global_position
		# v80：掉出地面（原先 y < -5 才救，会先看到人掉进地里）→ 拉回最近一次站稳的位置
		if global_position.y < -1.5 and not _ground_below(3.0):
			global_position = _safe_pos if _safe_pos != Vector3.INF else Vector3(global_position.x, 1.0, global_position.z)
			velocity = Vector3.ZERO
			set_meta("land_grace", 0.25)
	# 弹性挤压 + 翻滚 / 滑翔姿态
	avatar.scale = parkour.squash_step(delta)
	# v26：骨骼角色有真实的跳跃 / 下落 / 冲刺 / 翻滚 / 滑铲动作，直接用；程序化小人才降级映射
	var skel: bool = avatar.anim_state.has_skeletal()
	if skel and _anim == "jump" and velocity.y < 0.5:
		_anim = "fall"
	match "" if skel else _anim:
		"sprint":
			_anim = "jog"
		"jump", "fall":
			_anim = "cheer" if parkour.state == "air" and velocity.y > 3.0 and _anim == "jump" else "jog"
		"glide":
			_anim = "ride"
		"climb":
			_anim = "workout"
		"slide":
			_anim = "sit"
		"roll":
			_anim = "sleep"
	# 角色朝向：跑酷时以速度方向为准（蹬墙后自动转向）；滑板自己控制朝向
	if skateboard and skateboard.active:
		pass
	elif Vector2(velocity.x, velocity.z).length() > 1.0 and parkour.state != "climb":
		var tr: float = atan2(velocity.x, velocity.z)
		var df := wrapf(tr - avatar.rotation.y, -PI, PI)
		avatar.rotation.y += clampf(df, -Tuning.f("move", "turn_rate", 11.0) * delta, Tuning.f("move", "turn_rate", 11.0) * delta)
	elif parkour.state == "climb":
		avatar.rotation.y = atan2(-parkour._wall_n.x, -parkour._wall_n.z)
	stamina_ring.update(parkour.stamina / maxf(1.0, Tuning.f("parkour", "stamina", 100.0)), parkour.exhausted > 0.0, delta)
	# 速度线：冲刺 / 滑翔 / 高速下落
	var sp_amt := clampf((_move_speed - 8.0) / 4.0, 0.0, 1.0)
	if parkour.state == "glide":
		sp_amt = maxf(sp_amt, 0.6)
	if velocity.y < -14.0:
		sp_amt = maxf(sp_amt, clampf((-velocity.y - 14.0) / 10.0, 0, 1))
	State.set_meta("speed_lines", sp_amt)
	# 落地回弹
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor and _fall_v > 4.0:
		cam_fx_kick(clampf(_fall_v * 0.01, 0.02, 0.12))
	_was_on_floor = on_floor
	_fall_v = -velocity.y if not on_floor else _fall_v * 0.5
	# 脚步尘土（跑步时）
	if _move_speed > 4.0 and on_floor:
		_dust_acc += delta
		if _dust_acc > 0.28:
			_dust_acc = 0.0
			Juice.dust(global_position)
			Juice.footstep(global_position, get_meta("indoor", false))
	# 服务流程 / 使用工具时的动作（站着不动时保持，走动即解除）
	var lock := str(get_meta("anim_lock", ""))
	if lock != "":
		if dir != Vector3.ZERO:
			set_meta("anim_lock", "")
			set_meta("seated", false)     # 有移动输入即起身
			avatar.set_seat(0.0)          # v82：起身时取消坐 / 躺抬升（§4.2-4）
		else:
			_anim = lock
	if get_meta("seated", false) and dir == Vector3.ZERO:
		velocity = Vector3.ZERO
	avatar.set_local_anim(_anim)
	_update_camera(delta, running and _move_speed > 4.0)
	if get_meta("indoor", false):
		# 室内：位置不上报（服务器按门口判定所在建筑），焦点由 InteriorManager 负责
		if global_position.y < -520:
			global_position.y = -499.5
		return
	_send_acc += delta
	if _send_acc >= 1.0 / SEND_HZ:
		_send_acc = 0.0
		var mode := "glide" if parkour.state == "glide" else ("parkour" if (not on_floor or parkour.state == "slide" or _move_speed > 7.0) else ("run" if running else "walk"))
		_send_pos(mode)
	_detect_focus()
	_rooftop_cheer(delta)


## v13：你在屋顶 / 空中飞过时，附近的居民会抬头喊一句（每人 20 秒冷却）
var _cheer_acc := 0.0
var _cheer_cd: Dictionary = {}
const CHEERS := ["小心点！", "哇，好厉害！", "你怎么上去的？！", "注意安全啊！", "帅！", "我也想飞……"]


func _rooftop_cheer(delta: float) -> void:
	_cheer_acc += delta
	if _cheer_acc < 0.7:
		return
	_cheer_acc = 0.0
	var high := global_position.y > 4.0 or parkour.state == "glide"
	if not high:
		return
	var now := Time.get_ticks_msec() / 1000.0
	for n in get_tree().get_nodes_in_group("characters"):
		if not n.visible or n.id == State.player_id:
			continue
		var d: float = Vector2(n.global_position.x - global_position.x, n.global_position.z - global_position.z).length()
		if d < 14.0 and now - float(_cheer_cd.get(n.id, -99.0)) > 20.0:
			_cheer_cd[n.id] = now
			n.look_at_node = self
			Juice.float_text(n.global_position + Vector3(0, 2.3, 0), CHEERS[randi() % CHEERS.size()], ArtStyle.sw("offwhite"), 40)
			get_tree().create_timer(3.0).timeout.connect(func():
				if is_instance_valid(n):
					n.look_at_node = null)
			return


func _send_pos(mode: String) -> void:
	var p := global_position
	if p.distance_to(_last_sent) < 0.05 and mode != "drive":
		return
	_last_sent = p
	TownClient.send({"type": "player_pos", "pos": [snappedf(p.x, 0.01), snappedf(p.z, 0.01)],
		"heading": snappedf(avatar.rotation.y, 0.001), "mode": mode, "anim": _anim})


func send_drive_pos(p: Vector3, heading: float) -> void:
	_last_sent = Vector3.INF
	global_position = Vector3(p.x, global_position.y, p.z)
	TownClient.send({"type": "player_pos", "pos": [snappedf(p.x, 0.01), snappedf(p.z, 0.01)],
		"heading": snappedf(heading, 0.001), "mode": "drive", "anim": "sit"})


## 检测最近的可交互对象：居民（3 米内）> 建筑门口（6 米内 / 户外设施内）
func _detect_focus() -> void:
	var pos := global_position
	var best_kind := ""
	var best_id := ""
	var best_label := ""
	var best_d := 3.2
	for n in get_tree().get_nodes_in_group("characters"):
		if not n.visible or n.id == State.player_id:
			continue
		var d: float = (n.global_position - pos).length()
		if d < best_d:
			best_d = d
			best_kind = "agent"
			best_id = n.id
			best_label = "和 %s 说话" % State.agent_name(n.id)
	# v7：街上的路人（城市生活层市民）也能聊天
	if best_kind == "":
		best_d = 2.4
		var i := 0
		for n in get_tree().get_nodes_in_group("passersby"):
			if not n.visible:
				continue
			var d2: float = (n.global_position - pos).length()
			if d2 < best_d:
				best_d = d2
				best_kind = "passerby"
				best_id = str(n.get_instance_id())
				best_label = "和路人打个招呼"
			i += 1
	if best_kind == "":
		best_d = 7.0
		var StaticB = load("res://scripts/interior/interior_manager.gd").STATIC_BUILDINGS
		for bid in StaticB:
			var b: Dictionary = StaticB[bid]
			var door := _door(b)
			var d := Vector2(pos.x, pos.z).distance_to(door)
			var inside: bool = absf(pos.x - float(b["x"])) < float(b["w"]) / 2 and absf(pos.z - float(b["z"])) < float(b["d"]) / 2
			if inside:
				d = minf(d, 3.0)
			if d < best_d:
				best_d = d
				best_kind = "building"
				best_id = str(bid)
				best_label = str(b.get("name", ""))
		for b in State.buildings.values():
			if str(b.get("status", "open")) == "construction":
				continue
			var door2 := _door(b)
			var d2 := Vector2(pos.x, pos.z).distance_to(door2)
			var inside2: bool = absf(pos.x - float(b["x"])) < float(b["w"]) / 2 and absf(pos.z - float(b["z"])) < float(b["d"]) / 2
			if inside2:
				d2 = minf(d2, 3.0)
			if d2 < best_d:
				best_d = d2
				best_kind = "building"
				best_id = str(b["id"])
				best_label = str(b.get("name", ""))
	if best_kind != focus_kind or best_id != focus_id:
		focus_kind = best_kind
		focus_id = best_id
		focus_changed.emit(best_kind, best_id, best_label)


static func _door(b: Dictionary) -> Vector2:
	var f := str(b.get("facing", "S"))
	var x := float(b["x"])
	var z := float(b["z"])
	var w := float(b["w"]) / 2.0
	var d := float(b["d"]) / 2.0
	match f:
		"N": return Vector2(x, z - d)
		"E": return Vector2(x + w, z)
		"W": return Vector2(x - w, z)
	return Vector2(x, z + d)


func correct(pos: Array) -> void:
	global_position = Vector3(float(pos[0]), global_position.y, float(pos[1]))


func apply_state(a: Dictionary) -> void:
	# 气泡、情绪由服务器状态驱动；位置由本地控制
	var copy := a.duplicate()
	copy["pos"] = [global_position.x, global_position.z]
	copy["action"] = null
	copy["path"] = null
	copy["visible"] = not driving
	var on_bike := avatar.get_parent() != self    # 骑车时人形挂在车上
	if on_bike:
		copy["visible"] = true
	avatar.apply(copy)
	if on_bike:
		avatar.set_local_anim("ride")
		return
	avatar.set_local_anim(_anim if not driving else "sit")
	avatar.position = Vector3.ZERO
	avatar.visible = not driving


