extends CharacterBody3D
## 虚噬族怪兽（v17）：程序化外星造型 + 读得懂的前摇（对标魔兽的机制设计）。
##   gnawer   噬能虫：成群冲锋、跳扑咬
##   wasp     虚空蜂：飞行、俯冲
##   crab     甲壳巨蟹：前方护甲（打正面只有 20% 伤害），背后发光弱点
##   spitter  吐酸兽：远程抛射酸液，地面留下持续伤害区（落点红圈预警）
##   Boss：devourer 巨噬者（冲撞 / 钻地 / 地刺 / 撕咬）、hive 星陨母巢（护盾节点 / 孵化 / 能量束 / 脉冲）、void_king 虚噬之王（俯冲 / 召唤 / 黑洞 / 光束）
## 前摇颜色：红 = 可以躲，紫 = 必须离开范围；地面同时出现红圈 / 扇形。

signal died(m: Node)
signal phase_changed(m: Node, p: int)
signal spawn_request(id: String, pos: Vector3, n: int)

const FX := preload("res://scripts/invasion/fx.gd")
const Projectile := preload("res://scripts/invasion/projectile.gd")
const Hitbox := preload("res://scripts/combat/hitbox.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var id := ""
var spec: Dictionary = {}
var team := "enemy"
var alive := true
var radius := 0.6
var aim_h := 0.6
var hp := 30.0
var hp_max := 30.0
var boss := false
var phase := 0
var target: Node3D
var shield_nodes: Array = []      # 母巢：护盾节点
var _state := "chase"
var _t := 0.0
var _cd := 1.0
var _move := ""
var _root: Node3D
var _warn: MeshInstance3D
var _glow: OmniLight3D
var _weak: MeshInstance3D
var _bar: Label3D
var _scale := 1.0
var _fly := 0.0
var _burrow := false
var _charge_dir := Vector3.ZERO
var _hit_flash := 0.0
# v20 打磨：白闪材质 / 前摇填充圈 / 受击后仰
var _body_m: StandardMaterial3D
var _fill: MeshInstance3D
var _recoil := 0.0

# ------------------------------------------------------------ v22：状态机 / 部位 / 仇恨 ----
## 状态：patrol 巡逻 → alert 警觉 → chase 追击 → windup 蓄力 → (charge / burrow) → recover
##       任意时刻：stun 眩晕修饰（移速减半、不能出招）· enrage 狂暴（< 30% 血，一次）· flee 逃跑（小怪残血概率）
signal aggro_locked(m: Node, who: Node, text: String)
signal part_broken(m: Node, part: String, at: Vector3)
signal state_changed(m: Node, s: String)

const THINK := 0.3                 # 目标重评估间隔（秒，带随机相位 → 50+ 只怪分摊到不同帧）
const LOCK_HITS := 3               # 4 秒内被同一目标命中 3 次 → 锁定仇恨
const LOCK_TIME := 6.0
var home := Vector3.ZERO           # 巡逻中心（管理器设置为战场中心）
var sense := 18.0                  # 感知半径
var _patrol_to := Vector3.ZERO
var _patrol_t := 0.0
var _stun_t := 0.0
var _stun_fx: Node3D
var _enraged := false
var _flee_t := 0.0
var _fled := false
var _think_t := 0.0
var _ram_cd := 0.0
var _tail: MeshInstance3D
var _tail_broken := false
var threat: Dictionary = {}        # instance_id -> 仇恨值
var _threat_ref: Dictionary = {}   # instance_id -> WeakRef
var _hits: Dictionary = {}         # instance_id -> [时间戳...]
var _lock_id := 0
var _lock_t := 0.0
var memory: Array = []             # [{t, who, what}]，最多 8 条（记仇）
var _charge_hit: Dictionary = {}
static var _cand: Array = []
static var _cand_frame := -1


func setup(mid: String, s: Dictionary, pos: Vector3, is_boss := false) -> void:
	id = mid
	spec = s
	boss = is_boss
	hp_max = float(s.get("hp", 30))
	hp = hp_max
	_scale = float(s.get("scale", 1.0))
	_fly = float(s.get("fly", 0.0))
	radius = 0.45 * _scale
	aim_h = 0.55 * _scale + _fly
	add_to_group("combatants")
	add_to_group("monsters")
	collision_layer = 16
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = radius
	cs.shape = sh
	cs.position.y = radius
	add_child(cs)
	global_position = pos + Vector3(0, _fly, 0)
	home = global_position
	sense = 60.0 if boss else (26.0 if spec.get("elite") else 18.0)
	_state = "chase" if boss else "patrol"
	_think_t = randf() * THINK
	_build()
	_cd = randf_range(0.5, 1.5)
	if boss and int(s.get("shield_nodes", 0)) > 0:
		_spawn_shields(int(s["shield_nodes"]))


# ------------------------------------------------------------ 造型 ----
func _build() -> void:
	_root = Node3D.new()
	add_child(_root)
	var col := ArtStyle.sw(str(spec.get("color", "neon_violet")))
	var body_m := StandardMaterial3D.new()
	body_m.albedo_color = ArtStyle.sw("ink").lerp(col, 0.35)
	body_m.roughness = 0.35
	body_m.metallic = 0.4
	body_m.rim_enabled = true
	body_m.rim = 0.6
	body_m.rim_tint = 0.2
	# v20：受击白闪用自发光通道（平时能量 0）
	body_m.emission_enabled = true
	body_m.emission = Color(1, 1, 1)
	body_m.emission_energy_multiplier = 0.0
	_body_m = body_m
	var eye_m := FX.glow(col, 4.0)
	var s := _scale
	# 身体：扁椭球 + 甲片
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5 * s
	sm.height = 0.7 * s
	body.mesh = sm
	body.material_override = body_m
	body.position.y = 0.45 * s
	_root.add_child(body)
	for i in 3:
		var plate := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.35 * s, 0.3 * s, 0.25 * s)
		plate.mesh = pm
		plate.material_override = body_m
		plate.position = Vector3(0, 0.78 * s, (-0.2 + i * 0.2) * s)
		plate.rotation.x = -0.4
		_root.add_child(plate)
	# 眼睛（发光）
	for side in [-1, 1]:
		var e := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.07 * s
		em.height = 0.14 * s
		e.mesh = em
		e.material_override = eye_m
		e.position = Vector3(0.15 * s * side, 0.55 * s, 0.42 * s)
		_root.add_child(e)
	# 腿 / 翅膀
	if _fly > 0.0:
		for side in [-1, 1]:
			var wing := MeshInstance3D.new()
			var q := QuadMesh.new()
			q.size = Vector2(0.9 * s, 0.4 * s)
			wing.mesh = q
			wing.material_override = FX.glow(col, 1.5, 0.45)
			wing.position = Vector3(0.5 * s * side, 0.7 * s, 0)
			wing.rotation.z = 0.3 * side
			wing.name = "Wing%d" % side
			_root.add_child(wing)
	else:
		for i in 6:
			var leg := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.04 * s
			cm.bottom_radius = 0.02 * s
			cm.height = 0.5 * s
			leg.mesh = cm
			leg.material_override = body_m
			var side := -1 if i < 3 else 1
			leg.position = Vector3(0.42 * s * side, 0.25 * s, (-0.25 + (i % 3) * 0.25) * s)
			leg.rotation.z = 0.7 * side
			leg.name = "Leg%d" % i
			_root.add_child(leg)
	# 甲壳巨蟹：前方大钳 + 背后弱点
	if spec.get("armor_front"):
		for side in [-1, 1]:
			var claw := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.3 * s, 0.25 * s, 0.6 * s)
			claw.mesh = bm
			claw.material_override = body_m
			claw.position = Vector3(0.35 * s * side, 0.4 * s, 0.6 * s)
			_root.add_child(claw)
		_weak = MeshInstance3D.new()
		var wm := SphereMesh.new()
		wm.radius = 0.16 * s
		wm.height = 0.32 * s
		_weak.mesh = wm
		_weak.material_override = FX.glow(ArtStyle.sw("amber"), 5.0)
		_weak.position = Vector3(0, 0.7 * s, -0.45 * s)
		_root.add_child(_weak)
	# v22：尾部（可破坏部位，撞断掉落升级素材）
	if _fly <= 0.0:
		_tail = MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.03 * s
		tm.bottom_radius = 0.12 * s
		tm.height = 0.6 * s
		_tail.mesh = tm
		_tail.material_override = body_m
		_tail.position = Vector3(0, 0.45 * s, -0.6 * s)
		_tail.rotation.x = -1.2
		_tail.name = "Tail"
		_root.add_child(_tail)
	# 前摇光
	# 前摇光：默认关闭（visible=false 不参与光照计算），只在前摇时打开——几十只怪同时在场时省下大量灯光开销
	_glow = OmniLight3D.new()
	_glow.visible = false
	_glow.shadow_enabled = false
	_glow.light_color = ArtStyle.sw("red")
	_glow.light_energy = 0.0
	_glow.omni_range = 3.0 * s
	_glow.position.y = 0.6 * s
	add_child(_glow)
	# 地面预警
	_warn = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 0.03
	_warn.mesh = cyl
	_warn.material_override = FX.glow(ArtStyle.sw("red"), 1.5, 0.35)
	_warn.visible = false
	_warn.top_level = true
	add_child(_warn)
	# v20：前摇填充圈（魔兽式：由内向外填满即出招）
	_fill = MeshInstance3D.new()
	var fc := CylinderMesh.new()
	fc.top_radius = 1.0
	fc.bottom_radius = 1.0
	fc.height = 0.02
	fc.radial_segments = 32
	_fill.mesh = fc
	_fill.material_override = FX.glow(ArtStyle.sw("red"), 2.5, 0.45)
	_fill.position.y = 0.02
	_fill.scale = Vector3(0.01, 1, 0.01)
	_warn.add_child(_fill)
	# 血条
	_bar = Label3D.new()
	_bar.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bar.no_depth_test = true
	_bar.font_size = 28 if not spec.get("elite") else 36
	_bar.pixel_size = 0.006
	_bar.outline_size = 8
	_bar.position.y = 1.2 * s + 0.3
	_bar.visible = false
	add_child(_bar)
	if spec.get("elite"):
		_bar.visible = true
	_update_bar()


func _update_bar() -> void:
	if boss:
		_bar.visible = false
		return
	var n := int(ceil(hp / hp_max * 8.0))
	_bar.text = ("★ " if spec.get("elite") else "") + str(spec.get("name", "")) + "\n" + "▰".repeat(n) + "▱".repeat(8 - n)
	_bar.modulate = ArtStyle.sw("gold") if spec.get("elite") else ArtStyle.sw("coral")


# ------------------------------------------------------------ 受击 ----
## 与 hitbox 接口一致：from 为攻击来源点
func take_hit(dmg: float, _poise: float, from: Vector3, heavy: bool) -> bool:
	if not alive or _burrow:
		return false
	if not shield_nodes.is_empty():
		var any := false
		for sn in shield_nodes:
			if is_instance_valid(sn):
				any = true
		if any:
			FX.spark(get_parent(), global_position + Vector3(0, aim_h, 0), ArtStyle.sw("lamp_cool"))
			Hitbox.number(get_tree().current_scene, global_position + Vector3(0, aim_h + 1.0, 0), 0, "normal")
			return false
	var real := dmg
	var kind := "heavy" if heavy else "normal"
	var af := float(spec.get("armor_front", 0.0))
	if af > 0.0:
		var to := (from - global_position)
		to.y = 0
		var fwd := Vector3(sin(rotation.y), 0, cos(rotation.y))
		if to.normalized().dot(fwd) > 0.3:
			real *= 1.0 - af
			kind = "normal"
		else:
			real *= 1.8                      # 背后弱点
			kind = "break"
	hp -= real
	Hitbox.number(get_tree().current_scene, global_position + Vector3(0, aim_h + 0.6 * _scale, 0), real, kind)
	# v69：连击计量（只计数，数字已由 Hitbox.number 飘出）
	var cm = get_tree().get_first_node_in_group("combo_meter")
	if cm:
		cm.bump(hp <= 0.0)
	_hit_flash = 0.1 if (heavy or kind == "break") else 0.07
	if _body_m:
		_body_m.emission_energy_multiplier = 2.2 if kind == "break" else 1.4
	# v20：受击后仰（背离攻击方向），Boss / 精英幅度小
	_recoil = 0.35 if not (boss or spec.get("elite")) else 0.12
	# v20：打击停顿——背刺弱点 / 重击精英 / 最后一击
	if kind == "break" or (heavy and (boss or spec.get("elite"))):
		Juice.hit_stop(0.05)
	if hp <= 0.0 and (boss or spec.get("elite")):
		Juice.hit_stop(0.1)
	_bar.visible = true
	_update_bar()
	_add_threat(_source_near(from), real)
	if _state in ["patrol", "alert"]:
		_set_state("chase")
	if boss:
		_check_phase()
	if hp <= 0.0:
		_die()
		return true
	_check_enrage()
	_check_flee()
	if not boss and not spec.get("elite") and heavy:
		var kb := (global_position - from)
		kb.y = 0
		velocity += kb.normalized() * 6.0
	return true


## v22：部位判定（本地坐标，车头朝 +Z）：前 1/3 = 头，后 1/3 = 尾，其余躯干
func part_at(world_pos: Vector3) -> String:
	var lp := to_local(world_pos)
	var z := lp.z / maxf(0.01, 0.6 * _scale)
	if z > 0.35:
		return "head"
	if z < -0.35:
		return "tail"
	return "body"


## v22：被载具高速撞击（energy = ½mv²，焦耳）
##   头部 → 眩晕 3 秒（移速减半、不能出招）+ 暴击 · 尾部 → 断尾掉落升级素材 · 躯干 → 击飞
func ram_hit(energy: float, from: Vector3, vel: Vector3, src: Node) -> void:
	if not alive or _burrow or _ram_cd > 0.0:
		return
	_ram_cd = 0.3
	var part := part_at(from + (global_position - from) * 0.6)
	var dmg := clampf(sqrt(maxf(energy, 0.0)) * 0.12, 5.0, 400.0)
	var kind := "normal"
	match part:
		"head":
			dmg *= 1.6
			kind = "crit"
			stun(3.0)
		"tail":
			dmg *= 0.8
			if not _tail_broken and _tail and not boss:
				_break_tail(from)
		_:
			pass
	if boss:
		dmg *= 0.35
	# 击飞：沿车速方向，质量越小飞得越远
	if not boss and not spec.get("elite"):
		var kb := vel
		kb.y = 0
		velocity += kb.normalized() * clampf(kb.length() * 0.6, 4.0, 18.0) + Vector3(0, 6.0, 0)
	hp -= dmg
	Hitbox.number(get_tree().current_scene, global_position + Vector3(0, aim_h + 0.8 * _scale, 0), dmg, kind)
	_hit_flash = 0.12
	if _body_m:
		_body_m.emission_energy_multiplier = 2.4
	_recoil = 0.5
	_bar.visible = true
	_update_bar()
	_add_threat(src, dmg * 1.5)
	if boss:
		_check_phase()
	if hp <= 0.0:
		_die()
		return
	_check_enrage()
	_check_flee()


func stun(seconds: float) -> void:
	if not alive:
		return
	var was := _stun_t > 0.0
	_stun_t = maxf(_stun_t, seconds * (0.5 if boss else 1.0))
	if _state in ["windup", "charge"]:
		_warn.visible = false
		_glow.visible = false
		_set_state("chase")
	if not was:
		_stun_fx = _make_stun_fx()
		_remember(null, "被撞晕了")


func _make_stun_fx() -> Node3D:
	var n := Node3D.new()
	n.position.y = 1.1 * _scale + 0.2
	add_child(n)
	for i in 3:
		var st := Label3D.new()
		st.text = "★"
		st.font_size = 48
		st.pixel_size = 0.006
		st.modulate = ArtStyle.sw("gold")
		st.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		st.no_depth_test = true
		st.position = Vector3(cos(TAU * i / 3.0), 0, sin(TAU * i / 3.0)) * 0.45 * _scale
		n.add_child(st)
	return n


func _break_tail(from: Vector3) -> void:
	_tail_broken = true
	var at := _tail.global_position
	_tail.visible = false
	FX.spark(get_parent(), at, ArtStyle.sw("amber"))
	Juice.float_text(at + Vector3(0, 1.0, 0), "断尾！", ArtStyle.sw("amber"), 64)
	part_broken.emit(self, "tail", at)
	_remember(null, "尾巴被撞断了")


func _check_enrage() -> void:
	if _enraged or hp / hp_max >= 0.3 or not (boss or spec.get("elite")):
		return
	_enraged = true
	FX.explode(get_parent(), global_position, 4.0 + _scale, 0.0, team, true)
	if _body_m:
		_body_m.albedo_color = _body_m.albedo_color.lerp(ArtStyle.sw("crimson"), 0.5)
	Juice.float_text(global_position + Vector3(0, aim_h + 1.5 * _scale, 0), "狂 暴", ArtStyle.sw("crimson"), 80)
	_set_state("chase")
	_cd = 0.4
	state_changed.emit(self, "enrage")


func _check_flee() -> void:
	# 小怪残血：神经质的虫子会逃（一次）；锁定仇恨时不逃
	if _fled or boss or spec.get("elite") or hp / hp_max > 0.25 or _lock_id != 0:
		return
	if randf() < 0.35:
		_fled = true
		_flee_t = 3.0
		_set_state("flee")


## 攻击来源推断：来源点附近 2.5 米内最近的战斗单位（玩家 / 载具 / 同伴）
func _source_near(from: Vector3) -> Node:
	var best: Node = null
	var bd := 2.5
	var f := Engine.get_physics_frames()
	if f != _cand_frame:
		_cand_frame = f
		_cand = get_tree().get_nodes_in_group("combatants")
	for n in _cand:
		if is_instance_valid(n) and str(n.get("team")) != team:
			var d: float = (n as Node3D).global_position.distance_to(from)
			if d < bd:
				bd = d
				best = n
	return best


func _add_threat(src: Node, amount: float) -> void:
	if src == null or not is_instance_valid(src):
		return
	var iid := src.get_instance_id()
	threat[iid] = float(threat.get(iid, 0.0)) + amount
	_threat_ref[iid] = weakref(src)
	var now := Time.get_ticks_msec() / 1000.0
	var hs: Array = _hits.get(iid, [])
	hs = hs.filter(func(t): return now - float(t) < 4.0)
	hs.append(now)
	_hits[iid] = hs
	if hs.size() >= LOCK_HITS and _lock_id != iid:
		_lock_id = iid
		_lock_t = LOCK_TIME
		target = src as Node3D
		var who := _display_name(src)
		var line := _lock_line(who)
		_remember(src, "锁定了" + who)
		aggro_locked.emit(self, src, line)
		Juice.float_text(global_position + Vector3(0, aim_h + 1.2 * _scale, 0), "！", ArtStyle.sw("red"), 96)
	if threat.size() > 8:
		# 仇恨表只保留前 8：删最小
		var mn = threat.keys()[0]
		for k in threat:
			if float(threat[k]) < float(threat[mn]):
				mn = k
		threat.erase(mn)
		_threat_ref.erase(mn)
		_hits.erase(mn)


func _display_name(n: Node) -> String:
	if n.get("npc_name"):
		return str(n.get("npc_name"))
	if n.get("spec") is Dictionary and str(n.get("spec").get("name", "")) != "":
		return str(n.get("spec").get("name"))
	if n.is_in_group("player"):
		return "你"
	return "入侵者的敌人"


func _lock_line(who: String) -> String:
	var nm := str(spec.get("name", "怪兽"))
	var pool := ["%s 发出刺耳的尖啸，死死盯住了%s！" % [nm, who],
		"%s 的甲壳炸起：它记住了%s的气味。" % [nm, who],
		"%s 调转方向，只追%s一个！" % [nm, who]]
	if boss:
		pool = ["%s 仰天怒吼——所有的愤怒都对准了%s！" % [nm, who]]
	return pool[randi() % pool.size()]


func _remember(src: Node, what: String) -> void:
	memory.append({"t": Time.get_ticks_msec() / 1000.0, "who": _display_name(src) if src else "", "what": what})
	if memory.size() > 8:
		memory.pop_front()


## 仇恨最高且仍存活的目标（锁定期间强制锁定目标）
func _threat_target() -> Node3D:
	if _lock_id != 0 and _lock_t > 0.0:
		var wr: WeakRef = _threat_ref.get(_lock_id)
		var n = wr.get_ref() if wr else null
		if n and bool(n.get("alive")):
			return n as Node3D
		_lock_id = 0
	var best: Node3D = null
	var bv := 0.0
	for iid in threat:
		var wr2: WeakRef = _threat_ref.get(iid)
		var n2 = wr2.get_ref() if wr2 else null
		if n2 == null or not bool(n2.get("alive")):
			continue
		var d: float = (n2 as Node3D).global_position.distance_to(global_position)
		var v := float(threat[iid]) / (1.0 + d * 0.05)          # 远的目标仇恨打折
		if v > bv:
			bv = v
			best = n2
	return best


func _set_state(s: String) -> void:
	if _state == s:
		return
	_state = s
	_t = 0.0
	state_changed.emit(self, s)


func _check_phase() -> void:
	var ph: Array = spec.get("phases", [])
	var np := 0
	for th in ph:
		if hp / hp_max < float(th):
			np += 1
	if np > phase:
		phase = np
		phase_changed.emit(self, phase)
		# 转阶段：短暂霸体 + 冲击波
		FX.explode(get_parent(), global_position, 6.0 + _scale, 0.0, team, true)
		_warn.visible = false
		_set_state("chase")
		_cd = 1.5


func _die() -> void:
	if not alive:
		return
	alive = false
	if _stun_fx:
		_stun_fx.queue_free()
		_stun_fx = null
	_warn.visible = false
	_glow.light_energy = 0.0
	remove_from_group("combatants")
	died.emit(self)
	# 溶解：发光 + 缩小 + 粒子上飘
	var col := ArtStyle.sw(str(spec.get("color", "neon_violet")))
	FX.spark(get_parent(), global_position + Vector3(0, aim_h, 0), col)
	if boss or spec.get("elite"):
		FX.explode(get_parent(), global_position, 3.0 * _scale, 0.0, team, boss)
	# v20：碎裂 + 余烬 + 焦痕
	_death_fx(col)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_root, "scale", Vector3(1.3, 0.05, 1.3), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(queue_free)


## v20：死亡演出——甲壳碎片四散（带重力、落地后淡出）、发光余烬上飘、地面焦痕 6 秒淡出
func _death_fx(col: Color) -> void:
	var host := get_parent()
	if host == null:
		return
	var pos := global_position + Vector3(0, 0.4 * _scale, 0)
	var n_shard := 5 if not (boss or spec.get("elite")) else 14
	# 性能护栏：全场同时存在的碎片刚体不超过 80 个（大范围爆炸时自动降级为只放粒子）
	n_shard = mini(n_shard, maxi(0, 80 - host.get_tree().get_node_count_in_group("inv_shards")))
	for i in n_shard:
		var rb := RigidBody3D.new()
		rb.collision_layer = 0
		rb.collision_mask = 1
		rb.mass = 0.2
		var mi := MeshInstance3D.new()
		var pm := PrismMesh.new()
		var sz := randf_range(0.12, 0.28) * _scale
		pm.size = Vector3(sz, sz * 0.7, sz * 0.5)
		mi.mesh = pm
		mi.material_override = _body_m if _body_m else FX.glow(col, 1.0)
		rb.add_child(mi)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = pm.size
		cs.shape = bs
		rb.add_child(cs)
		host.add_child(rb)
		rb.global_position = pos + Vector3(randf_range(-0.3, 0.3), randf_range(0, 0.3), randf_range(-0.3, 0.3)) * _scale
		rb.linear_velocity = Vector3(randf_range(-4, 4), randf_range(3, 7), randf_range(-4, 4))
		rb.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
		rb.add_to_group("inv_shards")      # 计数用分组（怪兽本体先于碎片释放，不能用回调计数）
		var tw := rb.create_tween()
		tw.tween_interval(1.4)
		tw.tween_property(mi, "scale", Vector3.ONE * 0.01, 0.5)
		tw.tween_callback(rb.queue_free)
	# 余烬：一小团发光点慢慢上飘
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 18 if not boss else 60
	p.lifetime = 1.8
	p.explosiveness = 0.7
	var sm := SphereMesh.new()
	sm.radius = 0.04
	sm.height = 0.08
	sm.material = FX.glow(col, 5.0)
	p.mesh = sm
	p.direction = Vector3.UP
	p.spread = 35.0
	p.gravity = Vector3(0, 1.2, 0)
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 2.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4 * _scale
	host.add_child(p)
	p.global_position = pos
	p.emitting = true
	host.get_tree().create_timer(2.5).timeout.connect(p.queue_free)
	# 焦痕（非飞行怪才有）
	if _fly <= 0.0:
		var sc := MeshInstance3D.new()
		var q := PlaneMesh.new()
		q.size = Vector2.ONE * 1.4 * _scale
		sc.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.05, 0.04, 0.06, 0.7)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sc.material_override = m
		sc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(sc)
		sc.global_position = global_position + Vector3(0, 0.03, 0)
		sc.rotation.y = randf() * TAU
		var tw2 := sc.create_tween()
		tw2.tween_interval(4.0)
		tw2.tween_property(m, "albedo_color:a", 0.0, 2.0)
		tw2.tween_callback(sc.queue_free)


# ------------------------------------------------------------ AI ----
func _physics_process(delta: float) -> void:
	if not alive:
		return
	_t += delta
	_cd -= delta
	if _hit_flash > 0.0:
		_hit_flash -= delta
		_root.scale = Vector3.ONE * (1.12 if _hit_flash > 0.0 else 1.0)
		if _hit_flash <= 0.0 and _body_m:
			_body_m.emission_energy_multiplier = 0.0
	if _recoil > 0.0:
		_recoil = maxf(0.0, _recoil - delta * 2.5)
	_ram_cd -= delta
	_lock_t -= delta
	# 眩晕：移速减半、不能出招，星星绕头
	var stun_k := 1.0
	if _stun_t > 0.0:
		_stun_t -= delta
		stun_k = 0.5
		if _stun_fx:
			_stun_fx.rotation.y += delta * 6.0
		if _stun_t <= 0.0 and _stun_fx:
			_stun_fx.queue_free()
			_stun_fx = null
	# 目标重评估：按 THINK 间隔（分帧）而非每帧遍历全场
	_think_t -= delta
	if _think_t <= 0.0 or target == null or not is_instance_valid(target) or not bool(target.get("alive")):
		_think_t = THINK
		var tt := _threat_target()
		target = tt if tt else _nearest_target()
	_anim(delta)
	if target == null:
		_patrol(delta, stun_k)
		_integrate(delta, null)
		return
	var to := target.global_position - global_position
	to.y = 0
	var dist := to.length()
	var dir := to.normalized() if dist > 0.01 else Vector3.FORWARD
	# 感知：巡逻 → 警觉（0.6 秒抬头）→ 追击；目标远离感知范围 2 倍且无仇恨 → 回到巡逻
	if _state == "patrol":
		# 感知到目标，或巡逻超过 8 秒（虫群的"蜂巢意识"召唤）→ 警觉；保证刷怪节奏不被巡逻拖慢
		if dist < sense or _t > 8.0:
			_set_state("alert")
			Juice.float_text(global_position + Vector3(0, aim_h + 1.0 * _scale, 0), "?", ArtStyle.sw("amber"), 72)
		else:
			_patrol(delta, stun_k)
			_integrate(delta, target)
			return
	if _state == "alert":
		velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0, 1))
		velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0, 1))
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), clampf(delta * 8.0, 0, 1))
		if _t > 0.6:
			_set_state("chase")
		_integrate(delta, target)
		return
	if _state == "chase" and not boss and threat.is_empty() and dist > sense * 3.0:
		_set_state("patrol")
	if _state == "flee":
		_flee_t -= delta
		var fs := float(spec.get("speed", 5.0)) * 1.3 * stun_k
		velocity.x = lerpf(velocity.x, -dir.x * fs, clampf(delta * 5.0, 0, 1))
		velocity.z = lerpf(velocity.z, -dir.z * fs, clampf(delta * 5.0, 0, 1))
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 6.0, 0, 1))
		if _flee_t <= 0.0:
			_set_state("chase")
		_integrate(delta, target)
		return
	var rage := 1.35 if _enraged else 1.0
	match _state:
		"chase":
			var spd := float(spec.get("speed", 5.0)) * (1.0 + phase * 0.25) * stun_k * rage * _env_k("spd")
			var want := dir * spd if dist > float(spec.get("range", 1.6)) * 0.8 or spec.get("spit") else Vector3.ZERO
			if spec.get("spit") and dist < 10.0:
				want = -dir * spd * 0.6       # 远程怪保持距离
			if spd <= 0.01:
				want = Vector3.ZERO
			velocity.x = lerpf(velocity.x, want.x, clampf(delta * 5.0, 0, 1))
			velocity.z = lerpf(velocity.z, want.z, clampf(delta * 5.0, 0, 1))
			rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), clampf(delta * 6.0, 0, 1))
			if _cd <= 0.0 and _stun_t <= 0.0 and dist < float(spec.get("range", 1.6)) + (0.0 if not boss else 30.0):
				_pick_move(dist)
		"windup":
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 8.0, 0, 1))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 8.0, 0, 1))
			var wu := float(spec.get("windup", 0.6)) if not boss else _boss_windup()
			_glow.visible = true
			_glow.light_energy = 1.0 + _t / wu * 4.0
			(_warn.material_override as StandardMaterial3D).albedo_color.a = 0.2 + 0.4 * (_t / wu)
			var k := clampf(_t / wu, 0.01, 1.0)
			_fill.scale = Vector3(k, 1, k)
			if _t >= wu:
				_strike()
		"charge":
			velocity.x = _charge_dir.x * float(spec.get("speed", 7.0)) * 3.0
			velocity.z = _charge_dir.z * float(spec.get("speed", 7.0)) * 3.0
			# 冲锋：每个目标每次冲锋只结算一次（原先每帧都结算，60 帧 = 60 次伤害）
			for n in Hitbox.circle(get_tree(), global_position, radius + 1.0, team):
				if n.has_method("take_enemy_hit") and not _charge_hit.has(n.get_instance_id()):
					_charge_hit[n.get_instance_id()] = true
					n.take_enemy_hit(float(spec.get("dmg", 20)) * 1.2 * _env_k("dmg"), global_position, false, self)
			if _t > 0.9:
				_recover(1.2)
		"burrow":
			velocity = Vector3.ZERO
			global_position = global_position.lerp(Vector3(target.global_position.x, global_position.y, target.global_position.z), clampf(delta * 1.5, 0, 1))
			if _t > 2.2:
				_burrow = false
				_root.visible = true
				FX.explode(get_parent(), global_position, 5.0, float(spec.get("dmg", 30)) * 1.4, team, true)
				_recover(1.5)
		"recover":
			velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 6.0, 0, 1))
			velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 6.0, 0, 1))
			if _t > 0.5:
				_set_state("chase")
	_integrate(delta, target)


## 垂直积分 + 移动（飞行怪保持高度，地面怪重力）
func _integrate(delta: float, tgt: Node3D) -> void:
	if _fly > 0.0:
		var base_y := tgt.global_position.y if tgt else home.y
		var want_y := base_y + _fly * (0.4 if _state == "charge" else 1.0) + sin(Time.get_ticks_msec() / 400.0 + float(get_instance_id() % 997)) * 0.4
		velocity.y = (want_y - global_position.y) * 3.0
	else:
		velocity.y = velocity.y - 24.0 * delta if not is_on_floor() else -0.5
	move_and_slide()


## 巡逻：在 home 周围 12 米内随机漫步，每 3~6 秒换一个点
func _patrol(delta: float, k: float) -> void:
	_patrol_t -= delta
	if _patrol_t <= 0.0 or global_position.distance_to(_patrol_to) < 1.5:
		_patrol_t = randf_range(3.0, 6.0)
		var a := randf() * TAU
		_patrol_to = home + Vector3(cos(a), 0, sin(a)) * randf_range(3.0, 12.0)
	var to := _patrol_to - global_position
	to.y = 0
	var spd := float(spec.get("speed", 5.0)) * 0.35 * k
	var want := to.normalized() * spd if to.length() > 0.5 else Vector3.ZERO
	velocity.x = lerpf(velocity.x, want.x, clampf(delta * 3.0, 0, 1))
	velocity.z = lerpf(velocity.z, want.z, clampf(delta * 3.0, 0, 1))
	if want.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(want.x, want.z), clampf(delta * 4.0, 0, 1))


## 环境倍率（血月：攻击 +50%、移速 +15%），由管理器写入 State meta "blood_moon"
static func _env_k(what: String) -> float:
	if not State.has_meta("blood_moon") or not bool(State.get_meta("blood_moon")):
		return 1.0
	return 1.5 if what == "dmg" else 1.15


## 最近的敌对单位：同一物理帧内所有怪兽共享一份候选列表（避免 N 只怪 × M 个单位的重复分组查询）
func _nearest_target() -> Node3D:
	var f := Engine.get_physics_frames()
	if f != _cand_frame:
		_cand_frame = f
		_cand = get_tree().get_nodes_in_group("combatants")
	var best: Node3D = null
	var bd := 1e9
	for n in _cand:
		if is_instance_valid(n) and str(n.get("team")) != team and bool(n.get("alive")):
			var d: float = ((n as Node3D).global_position - global_position).length_squared()
			if d < bd:
				bd = d
				best = n
	return best


func _pick_move(dist: float) -> void:
	_t = 0.0
	if boss:
		var moves: Array = spec.get("moves", [])
		var pool := []
		for m in moves:
			match str(m):
				"charge", "dive":
					if dist > 8.0:
						pool.append(m)
				"bite", "pulse":
					if dist < 8.0:
						pool.append(m)
				"burrow", "summon", "black_hole":
					if phase >= 1:
						pool.append(m)
				_:
					pool.append(m)
		_move = str(pool[randi() % pool.size()]) if not pool.is_empty() else "bite"
	else:
		_move = "spit" if spec.get("spit") else ("dive" if _fly > 0.0 else "bite")
	_set_state("windup")
	_t = 0.0
	_show_warning()


func _boss_windup() -> float:
	return {"charge": 0.9, "burrow": 0.8, "spikes": 1.1, "bite": 0.7, "beam": 1.2, "spawn": 0.6, "pulse": 1.0,
		"dive": 0.9, "summon": 0.8, "black_hole": 1.4}.get(_move, 0.8) / (1.0 + phase * 0.15)


func _show_warning() -> void:
	var r := float(spec.get("range", 1.6)) + 0.5
	var col := "red"
	match _move:
		"spikes", "pulse", "black_hole":
			r = 7.0 + _scale
			col = "purple"
		"spit":
			r = 3.0
		"beam":
			r = 2.0
		"charge", "dive":
			r = 2.5 * _scale
	_warn.visible = true
	_warn.scale = Vector3(r, 1, r)
	var tp := target.global_position if target else global_position
	_warn.global_position = (tp if _move in ["spit", "spikes", "black_hole", "beam"] else global_position) + Vector3(0, 0.05, 0)
	if _move in ["spit", "beam"]:
		_warn.set_meta("aim", tp)
	(_warn.material_override as StandardMaterial3D).albedo_color = ArtStyle.sw(col, 0.3)
	(_warn.material_override as StandardMaterial3D).emission = ArtStyle.sw(col)
	(_fill.material_override as StandardMaterial3D).albedo_color = ArtStyle.sw(col, 0.45)
	(_fill.material_override as StandardMaterial3D).emission = ArtStyle.sw(col)
	_fill.scale = Vector3(0.01, 1, 0.01)
	_glow.light_color = ArtStyle.sw(col)


func _strike() -> void:
	_glow.light_energy = 0.0
	_glow.visible = false
	_warn.visible = false
	var dmg := float(spec.get("dmg", 10)) * (1.0 + phase * 0.2) * _env_k("dmg") * (1.25 if _enraged else 1.0)
	var tp := target.global_position if target else global_position
	match _move:
		"bite":
			for n in Hitbox.sector(get_tree(), global_position, rotation.y, float(spec.get("range", 1.6)) + radius, 100.0, team):
				if n.has_method("take_enemy_hit"):
					n.take_enemy_hit(dmg, global_position, false, self)
			velocity += Vector3(sin(rotation.y), 0, cos(rotation.y)) * 5.0
			_recover(float(spec.get("cd", 1.0)))
		"dive", "charge":
			_charge_dir = (tp - global_position)
			_charge_dir.y = 0
			_charge_dir = _charge_dir.normalized()
			_set_state("charge")
			_charge_hit.clear()
			return
		"spit":
			var p := Projectile.new()
			get_parent().add_child(p)
			var from := global_position + Vector3(0, aim_h + 0.5, 0)
			var aim: Vector3 = _warn.get_meta("aim", tp)
			var flight := 1.2
			var v := (aim - from) / flight
			v.y = (aim.y - from.y) / flight + 0.5 * 14.0 * flight
			p.setup("acid", from, v, dmg, 3.0, team, ArtStyle.sw("neon_green"))
			_recover(float(spec.get("cd", 3.0)))
		"spikes", "pulse":
			FX.explode(get_parent(), _warn.global_position, 7.0 + _scale, dmg, team, true)
			_recover(1.4)
		"burrow":
			_burrow = true
			_root.visible = false
			_set_state("burrow")
			return
		"beam":
			var from2 := global_position + Vector3(0, aim_h + 1.0, 0)
			var aim2: Vector3 = _warn.get_meta("aim", tp)
			FX.tracer(get_parent(), from2, aim2 + Vector3(0, 0.5, 0), ArtStyle.sw("neon_violet"), 0.6)
			FX.explode(get_parent(), aim2, 3.0, dmg * 1.3, team, false)
			_recover(1.2)
		"spawn", "summon":
			spawn_request.emit("gnawer" if _move == "spawn" else "wasp", global_position, 4 + phase * 2)
			_recover(1.0)
		"black_hole":
			# 黑洞：把范围内的玩家一方往中心吸，然后爆炸
			var c := _warn.global_position
			for n in Hitbox.circle(get_tree(), c, 12.0, team):
				if n is CharacterBody3D:
					(n as CharacterBody3D).velocity += (c - n.global_position).normalized() * 12.0
			get_tree().create_timer(0.8).timeout.connect(func():
				if is_instance_valid(self):
					FX.explode(get_parent(), c, 6.0, dmg * 1.6, team, true))
			_recover(2.0)
		_:
			_recover(1.0)


func _recover(cd: float) -> void:
	_set_state("recover")
	_t = 0.0
	_cd = cd / (1.0 + phase * 0.25) / (1.4 if _enraged else 1.0)


func _anim(delta: float) -> void:
	var tt := Time.get_ticks_msec() / 1000.0
	for c in _root.get_children():
		var n := String(c.name)
		if n.begins_with("Leg"):
			(c as Node3D).rotation.x = sin(tt * 14.0 + n.to_int()) * 0.5
		elif n.begins_with("Wing"):
			(c as Node3D).rotation.x = sin(tt * 40.0) * 0.8
	_root.position.y = absf(sin(tt * 8.0)) * 0.05 * _scale if _state == "chase" else 0.0
	if _state == "windup":
		_root.rotation.x = lerpf(_root.rotation.x, -0.25, clampf(delta * 8, 0, 1))
	elif _recoil > 0.0:
		_root.rotation.x = -_recoil        # 受击后仰
	else:
		_root.rotation.x = lerpf(_root.rotation.x, 0.0, clampf(delta * 8, 0, 1))


# ------------------------------------------------------------ 母巢护盾节点 ----
func _spawn_shields(n: int) -> void:
	for i in n:
		var node := preload("res://scripts/invasion/shield_node.gd").new()
		get_parent().add_child.call_deferred(node)
		var ang := TAU * i / n
		node.setup(global_position + Vector3(cos(ang) * 14.0, 0, sin(ang) * 14.0), self)
		shield_nodes.append(node)


