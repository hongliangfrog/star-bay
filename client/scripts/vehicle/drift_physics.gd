extends RefCounted
## 车辆动力学（v22）：简化的 Pacejka 式轮胎模型，供 rush_car / buggy / NPC 赛车共用。纯计算，不碰节点。
##
## 状态：车身坐标系下的速度 v = (v_lat, v_long)，偏航角速度 r（rad/s）。
## 每步：
##   纵向力 Fx = 驱动 − 滚阻 C_rr·v_long − 空气阻力 C_d·v_long·|v|
##   侧偏角 α = atan2(v_lat, |v_long|)，侧向力 Fy = −μ·N·sin(C·atan(B·α))（魔术公式，峰值后衰减 → 漂移）
##   向心约束：Fy 同时产生偏航力矩，r 由转向输入 δ 与 Fy 共同决定
##   漂移：手刹 / 低摩擦（血月）时 μ_rear 下降 → 后轮先失去抓地 → 甩尾
## 输出：新的世界速度、yaw 增量、漂移角（度）、是否在漂移、打滑强度 0~1（驱动粒子 / 音效）

var mass := 1200.0
var drive_force := 16000.0          # N
var brake_force := 22000.0
var c_rr := 12.0                    # 滚阻（N / (m/s)）
var c_drag := 0.42                  # 空气阻力（N / (m/s)²）× 面积系数
var mu := 1.0                       # 路面摩擦系数（血月 / 雨天会下降）
var grip_front := 1.0
var grip_rear := 1.0
var handbrake_rear := 0.35          # 手刹时后轮抓地倍率
var b_stiff := 8.0                  # 魔术公式 B
var c_shape := 1.35                 # 魔术公式 C
var wheelbase := 2.6
var max_steer := 0.55               # rad
var steer_speed_falloff := 0.018    # 高速时转向角收窄
var yaw_damp := 2.4
var top_speed := 34.0               # 由驱动 / 阻力平衡决定，这里只做软上限

# 状态
var v_long := 0.0
var v_lat := 0.0
var yaw_rate := 0.0
var drift_deg := 0.0
var slip := 0.0
var drifting := false


func reset() -> void:
	v_long = 0.0
	v_lat = 0.0
	yaw_rate = 0.0
	drift_deg = 0.0
	slip = 0.0
	drifting = false


## 从世界速度同步（外部碰撞改变了速度时调用）
func sync_from_world(vel: Vector3, yaw: float) -> void:
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	v_long = vel.dot(fwd)
	v_lat = vel.dot(right)


## throttle ∈ [-1,1]、steer ∈ [-1,1]（正 = 左）、handbrake、boost 倍率；返回 {vel: Vector3(水平), dyaw: float}
func step(delta: float, yaw: float, throttle: float, steer: float, handbrake: bool, boost := 1.0) -> Dictionary:
	delta = clampf(delta, 0.0, 0.05)
	var spd := sqrt(v_long * v_long + v_lat * v_lat)
	# ---- 纵向 ----
	var fx := 0.0
	if throttle > 0.0:
		fx += drive_force * throttle * boost * (1.0 - clampf(v_long / (top_speed * boost * 1.15), 0.0, 1.0))
	elif throttle < 0.0:
		fx += (brake_force if v_long > 0.5 else drive_force * 0.5) * throttle
	fx -= c_rr * v_long + c_drag * v_long * absf(v_long)
	if handbrake:
		fx -= signf(v_long) * brake_force * 0.25
	v_long += fx / mass * delta
	# ---- 侧向（魔术公式）----
	var alpha := atan2(v_lat, maxf(absf(v_long), 1.0))
	var n_load := mass * 9.81
	var rear := grip_rear * (handbrake_rear if handbrake else 1.0)
	var fy_rear := -mu * rear * n_load * 0.5 * sin(c_shape * atan(b_stiff * alpha))
	var fy_front := -mu * grip_front * n_load * 0.5 * sin(c_shape * atan(b_stiff * alpha * 0.8))
	v_lat += (fy_rear + fy_front) / mass * delta
	# 侧向速度自然衰减（轮胎回正），抓地越强衰减越快
	v_lat *= 1.0 - clampf(delta * 1.2 * mu * rear, 0.0, 0.5)
	# ---- 偏航：自行车模型 r = v·tan(δ)/L，漂移时由侧偏力矩补偿（反打 / 甩尾）----
	var steer_ang := max_steer * steer / (1.0 + absf(v_long) * steer_speed_falloff)
	var r_target := v_long * tan(steer_ang) / wheelbase
	if handbrake or mu < 0.8:
		r_target *= 1.35                          # 甩尾更灵
	r_target += (fy_front - fy_rear) / (mass * maxf(spd, 3.0)) * 0.6
	yaw_rate = lerpf(yaw_rate, r_target, clampf(delta * yaw_damp * (1.6 if not handbrake else 1.0), 0.0, 1.0))
	# 漂移时车头转向带走一部分纵向速度 → 侧向（向心拉扯感）
	var dyaw := yaw_rate * delta
	var c := cos(dyaw)
	var s := sin(dyaw)
	var nl := v_long * c + v_lat * s
	var nt := -v_long * s + v_lat * c
	v_long = nl
	v_lat = nt
	# 漂移中滑行减速（侧滑摩擦把动能吃掉）
	v_long -= signf(v_long) * absf(v_lat) * 0.35 * mu * delta
	# ---- 输出 ----
	drift_deg = rad_to_deg(absf(atan2(v_lat, maxf(absf(v_long), 0.1)))) if spd > 3.0 else 0.0
	slip = clampf(absf(v_lat) / 8.0 + (0.3 if handbrake and spd > 5.0 else 0.0), 0.0, 1.0)
	drifting = drift_deg > 12.0 and spd > 6.0
	var new_yaw := yaw + dyaw
	var fwd := Vector3(sin(new_yaw), 0, cos(new_yaw))
	var right := Vector3(cos(new_yaw), 0, -sin(new_yaw))
	return {"vel": fwd * v_long + right * v_lat, "dyaw": dyaw}


## 动能（焦耳），用于撞击伤害 / 震屏
func kinetic() -> float:
	return 0.5 * mass * (v_long * v_long + v_lat * v_lat)


## 撞击后的弹性响应：沿法线 n（世界坐标，指向车外）反射，恢复系数 e ∈ [0,1]
static func bounce(vel: Vector3, n: Vector3, e := 0.35) -> Vector3:
	n.y = 0
	if n.length() < 0.01:
		return vel * (1.0 - e)
	n = n.normalized()
	var vn := vel.dot(n)
	if vn >= 0.0:
		return vel
	return vel - (1.0 + e) * vn * n
