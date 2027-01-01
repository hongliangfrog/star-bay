extends RefCounted
## 角色动作状态机（v11，v10 遗留）：
##  - 混合过渡：动作切换时记录旧姿态，按 blend 时长（smoothstep）插值到新姿态，不再硬切
##  - 速度驱动步态：步频 / 摆臂幅度随实际移动速度变化
##  - 次级动作：呼吸起伏、停步惯性（躯干前倾后回弹）、急停踉跄
##  - 看向目标：对话时头部转向对方（带角度上限）
##  - 骨骼模型接管：若角色节点下有 AnimationPlayer（来自资产清单），用同名动作 + crossfade 播放
##
## 用法（character.gd）：
##   var st := AnimState.new()
##   st.set_anim("walk")
##   var pose := st.update(delta, target_pose, speed, facing_basis)
## pose 是一个 Dictionary：arm_l / arm_r / leg_l / leg_r / hip_y / torso_x / head_y / root_rot_x / breath

const KEYS := ["arm_l", "arm_r", "leg_l", "leg_r", "hip_y", "torso_x", "head_y", "root_rot_x"]
const ONESHOT := ["cheer", "attack", "attack2", "heavy", "hit", "roll", "dodge", "die", "lift", "cast", "shoot", "kick", "throw", "photo"]

var anim := "idle"
var prev_anim := "idle"
var blend_t := 1.0           # 0 → 1：混合进度
var blend_len := 0.22
var _from: Dictionary = {}
var _cur: Dictionary = {}
var _breath_ph := 0.0
var _speed_s := 0.0          # 平滑后的速度
var _lean := 0.0             # 惯性前倾
var _lean_v := 0.0
var look_target: Vector3 = Vector3.INF
var _head_look := 0.0
var _was_moving := false


## 临界阻尼弹簧（隐式积分，无条件稳定）：返回 (x, v)
static func _spring(x: float, v: float, target: float, omega: float, dt: float) -> Vector2:
	var f := 1.0 + 2.0 * dt * omega
	var oo := omega * omega
	var det := 1.0 / (f + dt * dt * oo)
	return Vector2((f * x + dt * v + dt * dt * oo * target) * det, (v + dt * oo * (target - x)) * det)

# 骨骼模型
var anim_player: AnimationPlayer
var anim_map: Dictionary = {}


func _init() -> void:
	for k in KEYS:
		_cur[k] = 0.9 if k == "hip_y" else 0.0
	_from = _cur.duplicate()


func set_anim(a: String) -> void:
	if a == anim:
		return
	prev_anim = anim
	anim = a
	_from = _cur.duplicate()
	blend_t = 0.0
	blend_len = Tuning.f("anim", "blend", 0.22) if _has_tuning() else 0.22
	# 坐 / 睡这类大姿态变化用更长的过渡
	if a in ["sit", "sleep", "eat", "read", "fish", "type"] or prev_anim in ["sit", "sleep", "eat", "read", "fish", "type"]:
		blend_len *= 1.4
	if anim_player:
		_play_skeletal(a)


static func _has_tuning() -> bool:
	return Engine.get_main_loop() != null and (Engine.get_main_loop() as SceneTree).root.has_node("Tuning")


## 速度驱动的步频倍率（1.0 = 参考速度）
func gait_rate(speed: float) -> float:
	var ref := Tuning.f("anim", "gait_ref_speed", 3.6) if _has_tuning() else 3.6
	return clampf(speed / maxf(0.1, ref), 0.55, 1.9)


## 速度驱动的摆幅倍率
func gait_amp(speed: float) -> float:
	return clampf(0.45 + speed / 7.0, 0.5, 1.35)


func update(delta: float, target: Dictionary, speed: float, moving: bool) -> Dictionary:
	blend_t = minf(1.0, blend_t + delta / maxf(0.01, blend_len))
	var t := blend_t * blend_t * (3.0 - 2.0 * blend_t)
	# 速度平滑 + 停步惯性：从"在走"变成"停下"的那一刻，按速度落差给一次前倾冲量，再以弹簧回弹。
	# 注意：冲量只按速度落差算（不除以 delta），帧率抖动 / hit-stop 时不会爆掉。
	delta = clampf(delta, 0.0, 0.05)
	_speed_s = lerpf(_speed_s, clampf(speed, 0.0, 12.0), clampf(delta * 10.0, 0, 1))
	if _was_moving and not moving and _speed_s > 1.5:
		var st := Tuning.f("move", "stumble", 0.08) if _has_tuning() else 0.08
		_lean_v += clampf(_speed_s / 7.0, 0.0, 1.0) * st * 10.0
	_was_moving = moving
	# 临界阻尼弹簧回到 0（闭式解，任意 dt 都稳定）
	var w := 12.0
	var r := _spring(_lean, _lean_v, 0.0, w, delta)
	_lean = clampf(r.x, -0.15, 0.15)
	_lean_v = clampf(r.y, -3.0, 3.0)
	# 呼吸
	_breath_ph += delta * (1.6 if speed < 0.3 else 2.6)
	var br := Tuning.f("anim", "breath", 1.0) if _has_tuning() else 1.0
	var breath := sin(_breath_ph) * 0.012 * br
	var out := {}
	for k in KEYS:
		var goal: float = float(target.get(k, 0.9 if k == "hip_y" else 0.0))
		var from_v: float = float(_from.get(k, goal))
		# 混合结束后继续用轻度指数追踪，吸收每帧的程序化摆动
		var v := lerpf(from_v, goal, t) if blend_t < 1.0 else goal
		_cur[k] = v
		out[k] = v
	out["torso_x"] = clampf(float(out["torso_x"]) + _lean + (0.0 if moving else breath * 1.5), -0.6, 0.6)
	out["hip_y"] = float(out["hip_y"]) + (breath * 0.5 if not moving else 0.0)
	out["breath"] = breath
	return out


## 看向目标：返回头部 yaw 偏移（相对角色朝向），限制在 ±70°
func look_yaw(delta: float, self_pos: Vector3, self_yaw: float) -> float:
	var want := 0.0
	var en := Tuning.f("anim", "look_at", 1.0) if _has_tuning() else 1.0
	if look_target != Vector3.INF and en > 0.0:
		var d := look_target - self_pos
		if Vector2(d.x, d.z).length() > 0.3 and Vector2(d.x, d.z).length() < 8.0:
			var ang := atan2(d.x, d.z)
			want = clampf(wrapf(ang - self_yaw, -PI, PI), -1.2, 1.2) * en
	_head_look = lerpf(_head_look, want, clampf(delta * 5.0, 0, 1))
	return _head_look


# ------------------------------------------------------------ 骨骼模型接管 ----
func attach_skeletal(ap: AnimationPlayer, mapping: Dictionary) -> void:
	anim_player = ap
	anim_map = mapping
	_play_skeletal(anim)


func _play_skeletal(a: String) -> void:
	if anim_player == null:
		return
	var name := str(anim_map.get(a, anim_map.get("idle", "")))
	if name == "" or not anim_player.has_animation(name):
		# 找不到对应动作：尝试不区分大小写匹配
		for n in anim_player.get_animation_list():
			if String(n).to_lower() == a.to_lower():
				name = n
				break
	if name != "" and anim_player.has_animation(name):
		var an := anim_player.get_animation(name)
		# v26：一次性动作（攻击 / 受击 / 翻滚 / 倒地 / 拾取）不循环，其余循环
		var once := a in ONESHOT
		an.loop_mode = Animation.LOOP_NONE if once else Animation.LOOP_LINEAR
		var bl := 0.08 if once else blend_len
		if once and anim_player.current_animation == name:
			anim_player.seek(0.0, true)
		anim_player.play(name, bl)


func set_skeletal_speed(speed: float) -> void:
	if anim_player and anim in ["walk", "jog", "stroll", "sprint", "carry_tray"]:
		# 步频按实测速度缩放（参考速度按动作不同：走 1.6 m/s 的片段 / 跑 4.5 m/s 的片段）
		var ref := 4.5 if anim in ["jog", "sprint"] else 1.8
		anim_player.speed_scale = clampf(speed / ref, 0.6, 1.8) if speed > 0.3 else 1.0
	elif anim_player:
		anim_player.speed_scale = 1.0


# v26：动画 LOD——远处角色降低骨骼动画更新频率（近 = 每帧，中 = 15 Hz，远 = 6 Hz，极远 = 冻结）
var _lod_acc := 0.0
var _lod_manual := false


func lod_tick(delta: float, dist: float) -> void:
	if anim_player == null:
		return
	var hz := 0.0 if dist < 25.0 else (15.0 if dist < 60.0 else (6.0 if dist < 140.0 else 0.0001))
	if hz == 0.0:
		if _lod_manual:
			anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
			_lod_manual = false
		return
	if not _lod_manual:
		anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_lod_manual = true
		_lod_acc = randf() / hz     # 错开，避免同一帧集中更新
	_lod_acc += delta
	if _lod_acc >= 1.0 / hz:
		anim_player.advance(_lod_acc)
		_lod_acc = 0.0


func has_skeletal() -> bool:
	return anim_player != null
