extends CharacterBody3D
## AI 同伴（v14.1，对标魔兽世界的组队感）：同行的居民在山海界里跟随、战斗、治疗、喊话。
##   职责（服务器按人设推断）：
##     fighter  近战：绕到敌人侧面攻击
##     tank     坦克：站在玩家与敌人之间，嘲讽（让敌人优先攻击自己）
##     healer   治疗：保持距离，玩家生命 < 55% 时治疗（8 秒冷却），也会远程丢"药丸"
##   倒地：生命归零后倒地，玩家靠近按住 E 2 秒可以扶起（或 25 秒后自己起来）
##   台词：进入 / Boss / 玩家低血 / 击败 Boss / 玩家倒下 → 服务器 party_line（大模型按人设 + 模板兜底）

const Character := preload("res://scripts/world/character.gd")
const Hitbox := preload("res://scripts/combat/hitbox.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var npc_id := ""
var npc_name := ""
var role := "fighter"
var player: CharacterBody3D
var combat: Node
var avatar: Node3D
var hp := 160.0
var hp_max := 160.0
var down := false
var _down_t := 0.0
var _revive_t := 0.0
var _atk_cd := 0.0
var _heal_cd := 0.0
var _taunt_cd := 0.0
var _say_cd := 0.0
var _target: Node3D
var _slot := 0            # 队伍位置（0 左后 / 1 右后）
var _bar: Label3D
# Hitbox 判定需要的字段（与玩家 / 敌人一致）
var team := "player"
var alive := true
var radius := 0.45


func setup(info: Dictionary, p: CharacterBody3D, slot: int) -> void:
	npc_id = str(info.get("id", ""))
	npc_name = str(info.get("name", ""))
	role = str(info.get("role", "fighter"))
	courage = clampf(float(info.get("courage", 0.5)), 0.0, 1.0)
	stance = "follow"
	player = p
	_slot = slot
	add_to_group("companions")
	add_to_group("combatants")     # 与玩家同队（team = "player"），敌人的扇形 / 圆形判定会打到同伴
	collision_layer = 8
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	add_child(cs)
	avatar = Character.new()
	add_child(avatar)
	avatar.setup({"id": npc_id, "name": npc_name, "pos": [0, 0]}, info.get("appearance", {}))
	avatar.set_show_name(true)
	avatar.set_local_anim("idle")
	hp_max = {"tank": 240.0, "healer": 140.0}.get(role, 170.0)
	hp = hp_max
	_bar = Label3D.new()
	_bar.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bar.no_depth_test = true
	_bar.font_size = 34
	_bar.pixel_size = 0.006
	_bar.position = Vector3(0, 2.55, 0)
	_bar.outline_size = 8
	add_child(_bar)
	_update_bar()


func _update_bar() -> void:
	var n := int(round(hp / hp_max * 10.0))
	var icon: String = {"tank": "🛡", "healer": "✚", "fighter": "⚔"}.get(role, "⚔")
	_bar.text = "%s %s%s" % [icon, "■".repeat(n), "□".repeat(10 - n)] if not down else "💫 倒地（靠近按住 E 扶起）"
	_bar.modulate = ArtStyle.sw("mint") if hp / hp_max > 0.5 else (ArtStyle.sw("amber") if hp / hp_max > 0.25 else ArtStyle.sw("red"))


# ------------------------------------------------------------ 每帧 ----
func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	_atk_cd -= delta
	_heal_cd -= delta
	_taunt_cd -= delta
	_say_cd -= delta
	if down:
		_tick_down(delta)
		return
	_target = _pick_target()
	var goal := _goal_pos()
	# v22：血月姿态——胆大的围剿（贴近目标、攻速提升），胆小的逃向玩家身后远处
	if stance == "flee" and _target:
		var away := (global_position - _target.global_position)
		away.y = 0
		goal = player.global_position + away.normalized() * 9.0
	elif stance == "hunt" and _target:
		goal = _target.global_position + (global_position - _target.global_position).normalized() * 1.6
	var to := goal - global_position
	to.y = 0
	var dist := to.length()
	var spd := (7.5 if dist > 6.0 else (4.5 if dist > 1.2 else 0.0)) * (1.3 if stance == "flee" else 1.0)
	var want := to.normalized() * spd if dist > 0.4 else Vector3.ZERO
	velocity.x = lerpf(velocity.x, want.x, clampf(delta * 8.0, 0, 1))
	velocity.z = lerpf(velocity.z, want.z, clampf(delta * 8.0, 0, 1))
	velocity.y = velocity.y - 20.0 * delta if not is_on_floor() else -0.5
	move_and_slide()
	# 掉出场地 / 离太远：传送回玩家身边
	if global_position.distance_to(player.global_position) > 40.0 or global_position.y < player.global_position.y - 20.0:
		global_position = player.global_position + _offset()
		velocity = Vector3.ZERO
	var face := (_target.global_position - global_position) if _target else Vector3(velocity.x, 0, velocity.z)
	if face.length() > 0.2:
		avatar.rotation.y = lerp_angle(avatar.rotation.y, atan2(face.x, face.z), clampf(delta * 10, 0, 1))
	avatar.set_local_anim("jog" if Vector2(velocity.x, velocity.z).length() > 3.0 else ("walk" if Vector2(velocity.x, velocity.z).length() > 0.5 else "idle"))
	_act()


func _offset() -> Vector3:
	var yaw: float = player.avatar.rotation.y if player.get("avatar") else 0.0
	var back := Vector3(-sin(yaw), 0, -cos(yaw)) * 2.2
	var side := Vector3(cos(yaw), 0, -sin(yaw)) * (1.6 if _slot == 0 else -1.6)
	return back + side


func _goal_pos() -> Vector3:
	if _target == null:
		return player.global_position + _offset()
	var tp := _target.global_position
	match role:
		"tank":
			# 站在玩家与敌人之间偏敌人一侧
			return tp + (player.global_position - tp).normalized() * 1.8
		"healer":
			# 保持 7 米距离，站在玩家身后
			var away := (player.global_position - tp)
			away.y = 0
			return player.global_position + away.normalized() * 4.0 + _offset() * 0.5
		_:
			# 绕到敌人侧面
			var dir := (tp - player.global_position)
			dir.y = 0
			var side := Vector3(-dir.z, 0, dir.x).normalized() * (1.0 if _slot == 0 else -1.0)
			return tp + side * 1.9


func _pick_target() -> Node3D:
	var best: Node3D = null
	var bd := 22.0
	var pool: Array = get_tree().get_nodes_in_group("enemies") + get_tree().get_nodes_in_group("monsters")     # v18：保卫战怪兽
	for e in pool:
		if not is_instance_valid(e) or not bool(e.get("alive")):
			continue
		var d: float = (e.global_position - player.global_position).length()
		if d < bd:
			bd = d
			best = e
	return best


## v18：玩家生命比例（山海界用 combat；星湾保卫战用 hp_source 回调）
## v22：勇气（0~1，由服务器按性格计算：外向 + 尽责 − 神经质）与姿态（follow / hunt / flee）
var courage := 0.5
var stance := "follow"


func set_stance(s: String) -> void:
	stance = s if s in ["follow", "hunt", "flee"] else "follow"
	if stance == "hunt":
		bubble("血月又怎样——一起上！")
	elif stance == "flee":
		bubble("不、不行了……我先退一下！")


var hp_source: Callable = Callable()      # 返回 [hp, hp_max]
var heal_sink: Callable = Callable()      # 参数：治疗量


func _player_hp() -> Vector2:
	if hp_source.is_valid():
		var r: Array = hp_source.call()
		return Vector2(float(r[0]), float(r[1]))
	if combat:
		return Vector2(float(combat.get("hp")), float(combat.get("hp_max")))
	return Vector2(1, 1)


func _act() -> void:
	var php := _player_hp()
	var ratio := php.x / maxf(1.0, php.y)
	# 治疗：玩家生命低时
	if role == "healer" and _heal_cd <= 0.0 and ratio < 0.55 and php.x > 0.0:
		_heal_cd = 8.0
		var amt := php.y * 0.25
		if heal_sink.is_valid():
			heal_sink.call(amt)
		elif combat and combat.has_method("_heal"):
			combat._heal(amt)
		avatar.set_local_anim("cheer")
		Juice.sparkle(player.global_position + Vector3(0, 1.4, 0), ArtStyle.sw("mint"))
		Juice.float_text(player.global_position + Vector3(0, 2.4, 0), "✚ %d" % int(amt), ArtStyle.sw("mint"), 44)
		say("heal")
		return
	if _say_cd <= 0.0 and ratio < 0.3:
		say("low_hp")
	if _target == null or _atk_cd > 0.0 or stance == "flee":
		return
	var d := global_position.distance_to(_target.global_position)
	if role == "tank" and _taunt_cd <= 0.0 and d < 6.0:
		_taunt_cd = 12.0
		_target.set("target", self)
		Juice.float_text(global_position + Vector3(0, 2.4, 0), "来打我！", ArtStyle.sw("amber"), 44)
	if role == "healer":
		if d < 16.0:
			_atk_cd = 1.8
			_throw_pill(_target)
		return
	if d < 2.4:
		_atk_cd = (1.1 if role == "fighter" else 1.5) * (0.7 if stance == "hunt" else 1.0)
		avatar.set_local_anim("work")
		var dmg := 9.0 if role == "fighter" else 6.0
		if _target.has_method("take_hit"):
			_target.take_hit(dmg, 6.0, global_position, false)


func _throw_pill(t: Node3D) -> void:
	var orb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	orb.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("mint")
	m.emission_enabled = true
	m.emission = ArtStyle.sw("mint")
	m.emission_energy_multiplier = 3.0
	orb.material_override = m
	get_parent().add_child(orb)
	var a := global_position + Vector3(0, 1.4, 0)
	orb.global_position = a
	var tw := create_tween()
	tw.tween_method(func(k: float):
		if is_instance_valid(orb) and is_instance_valid(t):
			var b := t.global_position + Vector3(0, 1.0, 0)
			var p := a.lerp(b, k)
			p.y += sin(k * PI) * 2.0
			orb.global_position = p, 0.0, 1.0, 0.45)
	tw.tween_callback(func():
		if is_instance_valid(t) and t.has_method("take_hit"):
			t.take_hit(5.0, 3.0, global_position, false)
			if t.has_method("apply_poison"):
				t.apply_poison(3.0, 3.0)
		if is_instance_valid(orb):
			orb.queue_free())


## 敌人打到同伴（敌人以同伴为目标时调用，与玩家接口一致）
func take_enemy_hit(dmg: float, from: Vector3, _unblockable: bool, _src: Node) -> void:
	if down:
		return
	var d := dmg * (0.6 if role == "tank" else 1.0)
	hp -= d
	Hitbox.number(get_tree().current_scene, global_position + Vector3(0, 2.0, 0), d, "hurt")
	var kb := (global_position - from)
	kb.y = 0
	velocity += kb.normalized() * 4.0
	if hp <= 0.0:
		hp = 0.0
		down = true
		alive = false
		_down_t = 0.0
		for e in get_tree().get_nodes_in_group("enemies"):
			if is_instance_valid(e) and e.get("target") == self:
				e.set("target", player)
		avatar.set_local_anim("sleep")
		Juice.float_text(global_position + Vector3(0, 2.2, 0), "%s 倒下了！" % npc_name, ArtStyle.sw("coral"), 44)
	_update_bar()


func _tick_down(delta: float) -> void:
	_down_t += delta
	velocity = Vector3.ZERO
	var near := player.global_position.distance_to(global_position) < 2.2
	if near and Input.is_key_pressed(KEY_E):
		_revive_t += delta
		_bar.text = "扶起中… %d%%" % int(_revive_t / 2.0 * 100)
		if _revive_t >= 2.0:
			_revive(0.5)
	else:
		_revive_t = 0.0
		_update_bar()
	if _down_t > 25.0:
		_revive(0.3)


func _revive(k: float) -> void:
	down = false
	alive = true
	hp = hp_max * k
	_revive_t = 0.0
	avatar.set_local_anim("cheer")
	Juice.sparkle(global_position + Vector3(0, 1.2, 0), ArtStyle.sw("gold"))
	_update_bar()


func heal_full() -> void:
	down = false
	alive = true
	hp = hp_max
	_update_bar()


# ------------------------------------------------------------ 台词 ----
func say(moment: String) -> void:
	if _say_cd > 0.0:
		return
	_say_cd = 9.0
	TownClient.request("party_line", {"moment": moment, "npc": npc_id}, func(m):
		if m.get("ok", false) and str(m.get("npc", "")) == npc_id:
			bubble(str(m.get("text", ""))))


func bubble(text: String) -> void:
	if text == "":
		return
	Juice.float_text(global_position + Vector3(0, 2.9, 0), "%s：%s" % [npc_name, text], ArtStyle.sw("offwhite"), 36)


