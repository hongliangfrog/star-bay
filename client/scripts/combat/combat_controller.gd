extends Node
## 玩家战斗（v14，对标《黑神话：悟空》）。挂在 PlayerController 下，只在山海界（战斗模式）启用。
##
## 输入
##   鼠标左键  轻击（4 段连击；第 4 段击退）            每次命中 +棍势
##   鼠标右键  重击（按住蓄力，最长 1.2 秒；消耗 1~3 层棍势）
##   空格      闪身（无敌 0.22 秒）；敌人判定前 0.16 秒内闪 = 完美闪身：慢动作 + 棍势 +1 + 反击窗口
##   Q        定身术（冷却 20 秒，定住 3 秒）
##   R        门派法术（灶火 / 龙潮 / 药雾）
##   F        葫芦回血（3 次，土地庙补满）
##   中键 / Tab 锁定最近敌人（镜头越肩、角色面向目标）
##
## 手感：输入缓冲 0.25 秒、顿帧（hit-stop）、命中震屏、受击硬直、体力管理

signal hp_changed(hp: float, hp_max: float)
signal died
signal spell_used(name: String)
signal hit_landed(pos: Vector3, heavy: bool, layers: int)     # v16：命中（后期 / 冲击环）
signal perfect_dodged(pos: Vector3)                           # v16：完美闪身（时间波纹）

var trail: Node      # v16：棍身拖尾（realm 装配）

const Hitbox := preload("res://scripts/combat/hitbox.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

# 轻击四段：前摇 / 判定 / 后摇 / 伤害倍率 / 范围 / 角度 / 前冲
const LIGHT := [
	{"w": 0.10, "a": 0.08, "r": 0.20, "k": 1.0, "rng": 2.6, "arc": 110, "step": 1.2},
	{"w": 0.09, "a": 0.08, "r": 0.20, "k": 1.05, "rng": 2.6, "arc": 120, "step": 1.2},
	{"w": 0.12, "a": 0.10, "r": 0.24, "k": 1.2, "rng": 2.8, "arc": 140, "step": 1.6},
	{"w": 0.20, "a": 0.12, "r": 0.42, "k": 1.8, "rng": 3.2, "arc": 170, "step": 2.4, "knock": true},
]

var player: CharacterBody3D
var enabled := false
var hp := 120.0
var hp_max := 120.0
var stamina := 100.0
var stamina_max := 100.0
var focus := 0.0              # 棍势 0~3
var gourd := 3
var gourd_max := 3
var atk := 10.0
var poise_dmg := 10.0
var heal_pct := 0.4
var fire_bonus := 0.0
var spell: Dictionary = {}
var passive: Dictionary = {}
var lock_target: Node3D

var state := "free"           # free / light / heavy_charge / heavy / dodge / hurt / drink / spell / dead
var _t := 0.0
var _combo := 0
var _combo_reset := 0.0
var _buffer := ""
var _buffer_t := 0.0
var _hit_list: Array = []
var _charge := 0.0
var _heavy_layers := 0
var _dodge_dir := Vector3.ZERO
var _iframe := 0.0
var _perfect_t := 0.0         # 完美闪身后的反击窗口
var _calm_t := 0.0            # 镇海阁被动：闪身后减伤
var _freeze_cd := 0.0
var _spell_cd := 0.0
var _lmb := false
var _rmb := false
var _stam_regen_delay := 0.0
var _last_hit_t := 0.0


func setup(p: CharacterBody3D) -> void:
	player = p


func apply_stats(s: Dictionary, sp, pa) -> void:
	hp_max = float(s.get("hp_max", 120))
	stamina_max = float(s.get("stamina_max", 100))
	atk = 10.0 + float(s.get("atk", 0)) + float(s.get("level", 1)) * 0.6
	poise_dmg = 8.0 + float(s.get("poise_dmg", 0))
	heal_pct = float(s.get("heal", 40)) / 100.0
	fire_bonus = float(s.get("fire", 0))
	spell = sp if sp is Dictionary else {}
	passive = pa if pa is Dictionary else {}
	if str(passive.get("id", "")) == "gourd_plus":
		heal_pct *= 1.2
	hp = minf(hp, hp_max) if hp > 0 else hp_max
	hp_changed.emit(hp, hp_max)


func enable(on: bool) -> void:
	enabled = on
	if on:
		hp = hp_max
		stamina = stamina_max
		gourd = gourd_max
		focus = 0.0
		state = "free"
		player.add_to_group("combatants")
		player.set_meta("dead", false)
		hp_changed.emit(hp, hp_max)
	else:
		player.remove_from_group("combatants")
		lock_target = null
		state = "free"


func rest() -> void:
	hp = hp_max
	gourd = gourd_max
	stamina = stamina_max
	hp_changed.emit(hp, hp_max)


func busy() -> bool:
	return enabled and state not in ["free"]


# ================================================================ 输入 ====
func _unhandled_input(ev: InputEvent) -> void:
	if not enabled or state == "dead":
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press("light")
			_lmb = mb.pressed
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and not mb.shift_pressed:
			# 右键：重击（按住蓄力）。镜头旋转改为 Alt + 右键 / 鼠标移动（战斗中）
			_rmb = mb.pressed
			if mb.pressed:
				_press("heavy")
			elif state == "heavy_charge":
				_release_heavy()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			_toggle_lock()
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		match (ev as InputEventKey).keycode:
			KEY_SPACE:
				_press("dodge")
				get_viewport().set_input_as_handled()
			KEY_Q:
				# v71：身边有破防敌人 → 处决优先；否则定身术
				if not (state in ["free", "light"] and preload("res://scripts/combat/execution.gd").try(self)):
					_press("freeze")
				get_viewport().set_input_as_handled()
			KEY_R:
				_press("spell")
				get_viewport().set_input_as_handled()
			KEY_F:
				_press("drink")
				get_viewport().set_input_as_handled()
			KEY_TAB:
				_toggle_lock()
				get_viewport().set_input_as_handled()


func _press(cmd: String) -> void:
	if state == "free" or (state == "light" and _t > float(_cur_light()["w"]) + float(_cur_light()["a"]) and cmd == "dodge"):
		_do(cmd)
	elif _perfect_t > 0.0 and cmd in ["light", "heavy"]:
		_do(cmd)
	else:
		# 输入缓冲：动作后摇期间按下的指令，0.25 秒内执行
		_buffer = cmd
		_buffer_t = 0.25


func _do(cmd: String) -> void:
	match cmd:
		"light":
			_start_light()
		"heavy":
			_start_heavy()
		"dodge":
			_start_dodge()
		"freeze":
			_cast_freeze()
		"spell":
			_cast_spell()
		"drink":
			_drink()


# ================================================================ 轻击 ====
func _cur_light() -> Dictionary:
	var d: Dictionary = LIGHT[clampi(_combo, 0, 3)]
	return {"w": float(d.w), "a": float(d.a), "r": float(d.r), "k": float(d.k), "rng": float(d.rng), "arc": float(d.arc),
		"step": float(d.step), "knock": bool(d.get("knock", false))}


func _start_light() -> void:
	if stamina < 4.0:
		return
	if _combo_reset <= 0.0:
		_combo = 0
	state = "light"
	_t = 0.0
	_hit_list = []
	stamina -= 6.0
	_stam_regen_delay = 0.5
	_face_target()
	_anim("work" if _combo % 2 == 0 else "lift")
	Juice.play("switch", 0.9 + _combo * 0.08)


func _update_light(delta: float) -> void:
	var L := _cur_light()
	var w := float(L["w"])
	var a := float(L["a"])
	var step_d := float(L["step"])
	var k := float(L["k"])
	var f := _forward()
	if _t < w:
		player.velocity.x = f.x * step_d / w * 0.3
		player.velocity.z = f.z * step_d / w * 0.3
	elif _t < w + a:
		player.velocity.x = f.x * step_d / a * 0.7
		player.velocity.z = f.z * step_d / a * 0.7
		_hit(float(L["rng"]), float(L["arc"]), atk * k * (1.3 if _perfect_t > 0.0 else 1.0), poise_dmg * k, false, bool(L.get("knock", false)))
	else:
		player.velocity.x = move_toward(player.velocity.x, 0, 40 * delta)
		player.velocity.z = move_toward(player.velocity.z, 0, 40 * delta)
	if _t >= w + a + float(L["r"]):
		_combo = (_combo + 1) % 4
		_combo_reset = 0.6
		state = "free"


# ================================================================ 重击（蓄力 + 棍势）====
func _start_heavy() -> void:
	if stamina < 10.0:
		return
	state = "heavy_charge"
	_t = 0.0
	_charge = 0.0
	_face_target()
	_anim("lift")


func _release_heavy() -> void:
	if state != "heavy_charge":
		return
	_heavy_layers = int(clampf(focus, 0, 3))
	# 蓄力越久伤害越高；棍势层数额外加成
	focus -= _heavy_layers
	state = "heavy"
	_t = 0.0
	_hit_list = []
	stamina -= 16.0
	_stam_regen_delay = 0.8
	Juice.play("door", 0.7 - _heavy_layers * 0.08)
	if _heavy_layers >= 2:
		Juice.shake(0.08, 0.2)


func _update_heavy(delta: float) -> void:
	if state == "heavy_charge":
		_charge = minf(1.2, _charge + delta)
		player.velocity.x = move_toward(player.velocity.x, 0, 30 * delta)
		player.velocity.z = move_toward(player.velocity.z, 0, 30 * delta)
		player.avatar.scale = Vector3(1.0 + _charge * 0.06, 1.0 - _charge * 0.05, 1.0 + _charge * 0.06)
		if _charge >= 1.2 or not _rmb:
			_release_heavy()
		return
	var w := 0.12
	var a := 0.12
	var r := 0.4
	var f := _forward()
	if _t < w:
		player.velocity.x = f.x * 3.0
		player.velocity.z = f.z * 3.0
	elif _t < w + a:
		var k := 2.2 + _charge * 1.5 + _heavy_layers * 1.4
		_hit(3.4 + _heavy_layers * 0.4, 160, atk * k * (1.3 if _perfect_t > 0.0 else 1.0), poise_dmg * (2.5 + _heavy_layers), true, true)
		if _heavy_layers >= 3 and _t - delta < w:
			_shockwave()
	else:
		player.velocity.x = move_toward(player.velocity.x, 0, 30 * delta)
		player.velocity.z = move_toward(player.velocity.z, 0, 30 * delta)
	if _t >= w + a + r:
		state = "free"
		player.avatar.scale = Vector3.ONE


func _shockwave() -> void:
	# 三段棍势：地裂冲击波
	var c := player.global_position + _forward() * 2.5
	for n in Hitbox.circle(get_tree(), c, 4.0, "player"):
		n.take_hit(atk * 2.0, poise_dmg * 3.0, player.global_position, true)
	Hitbox.warn_circle(get_tree().current_scene, c, 4.0, 0.25, true)
	Juice.shake(0.3, 0.4)
	Juice.play("horn", 0.9)


# ================================================================ 命中 ====
func _hit(rng: float, arc: float, dmg: float, pd: float, heavy: bool, knock: bool) -> void:
	var targets := Hitbox.sector(get_tree(), player.global_position, player.avatar.rotation.y, rng, arc, "player", _hit_list)
	if targets.is_empty():
		return
	var any := false
	for n in targets:
		_hit_list.append(n)
		var d := dmg * randf_range(0.92, 1.08)
		# 灶火门被动：第 4 段附带火焰
		if str(passive.get("id", "")) == "ember_combo" and knock and not heavy:
			d *= 1.3
			if n.has_method("apply_burn"):
				n.apply_burn(3.0, 2.0)
		if fire_bonus > 0.0 and n.has_method("apply_burn"):
			n.apply_burn(atk * fire_bonus, 1.5)
		if n.take_hit(d, pd, player.global_position, heavy):
			any = true
		if knock and "velocity" in n:
			var kb: Vector3 = (n.global_position - player.global_position).normalized() * (6.0 if heavy else 3.5)
			n.velocity.x = kb.x
			n.velocity.z = kb.z
	if any:
		hit_landed.emit((targets[0] as Node3D).global_position, heavy, _heavy_layers)
		focus = minf(3.0, focus + (0.34 if not heavy else 0.1))
		_last_hit_t = Time.get_ticks_msec() / 1000.0
		Juice.hit_stop(0.04 if not heavy else 0.09 + _heavy_layers * 0.02)
		Juice.shake(0.04 if not heavy else 0.12 + _heavy_layers * 0.04, 0.12 if not heavy else 0.25)
		Juice.play("coin" if not heavy else "door", 0.7 if not heavy else 0.55)
		# v69：连击计量 + 伤害数字（重击满层 / 完美闪身后 0.9 秒内视为暴击）
		var cm = get_tree().get_first_node_in_group("combo_meter")
		if cm:
			for n in targets:
				var crit: bool = _perfect_t > 0.0 or (heavy and _heavy_layers >= 3)
				cm.hit((n as Node3D).global_position, dmg * (1.5 if crit else 1.0), heavy, crit)
				if "alive" in n and not n.alive:
					cm.kill((n as Node3D).global_position)


# ================================================================ 闪身 ====
func _start_dodge() -> void:
	if stamina < 12.0:
		return
	stamina -= 20.0
	_stam_regen_delay = 0.6
	state = "dodge"
	_t = 0.0
	_iframe = 0.22
	var input := _input_dir()
	_dodge_dir = input if input != Vector3.ZERO else -_forward()
	# 完美闪身：附近有敌人即将命中
	var perfect := false
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e.alive and e.has_method("threat_imminent") and e.threat_imminent(player.global_position):
			perfect = true
			break
	if perfect:
		_perfect_dodge()
	else:
		Juice.play("switch", 1.5)
	if str(passive.get("id", "")) == "calm_sea":
		_calm_t = 1.0
	_anim("jog")


func _perfect_dodge() -> void:
	perfect_dodged.emit(player.global_position)
	_perfect_t = 0.9
	focus = minf(3.0, focus + 1.0)
	stamina = minf(stamina_max, stamina + 15.0)
	Juice.slowmo(0.25, 0.35)
	Juice.play("chime", 1.6)
	Juice.float_on_player("识破！", ArtStyle.sw("gold"))
	Juice.sparkle(player.global_position + Vector3(0, 1.2, 0), ArtStyle.sw("gold"))
	# 残影
	var ghost: Node3D = player.avatar.duplicate()
	get_tree().current_scene.add_child(ghost)
	ghost.global_transform = player.avatar.global_transform
	var gm := StandardMaterial3D.new()
	gm.albedo_color = ArtStyle.sw("lamp_cool", 0.4)
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for c in ghost.find_children("*", "GeometryInstance3D", true, false):
		(c as GeometryInstance3D).material_override = gm
	var tw := ghost.create_tween()
	tw.tween_property(gm, "albedo_color:a", 0.0, 0.5)
	tw.tween_callback(ghost.queue_free)


func _update_dodge(delta: float) -> void:
	var dur := 0.4
	var k := 1.0 - _t / dur
	var spd := 13.0 * (0.4 + k * 0.9)
	player.velocity.x = _dodge_dir.x * spd
	player.velocity.z = _dodge_dir.z * spd
	player.avatar.rotation.y = atan2(_dodge_dir.x, _dodge_dir.z)
	player.avatar.scale = Vector3(1.1, 0.8 + 0.2 * (1.0 - k), 1.1)
	if _t >= dur:
		state = "free"
		player.avatar.scale = Vector3.ONE


# ================================================================ 法术 / 定身 / 葫芦 ====
func _cast_freeze() -> void:
	if _freeze_cd > 0.0:
		Juice.float_on_player("定身术冷却中 %d" % int(ceilf(_freeze_cd)), ArtStyle.sw("silver"))
		return
	var tgt := lock_target if lock_target and is_instance_valid(lock_target) and lock_target.alive else _nearest(10.0)
	if tgt == null:
		return
	_freeze_cd = 20.0
	tgt.freeze(3.0 if not tgt.is_in_group("bosses") else 2.2)
	Juice.play("chime", 0.8)
	Juice.float_text(tgt.global_position + Vector3(0, 2.8, 0), "定！", ArtStyle.sw("gold"), 110)
	Juice.hit_stop(0.1)
	spell_used.emit("定身术")


func _cast_spell() -> void:
	if spell.is_empty():
		Juice.float_on_player("还没有拜师学法术", ArtStyle.sw("silver"))
		return
	if _spell_cd > 0.0:
		Juice.float_on_player("%s冷却中 %d" % [str(spell.get("name", "")), int(ceilf(_spell_cd))], ArtStyle.sw("silver"))
		return
	_spell_cd = float(spell.get("cd", 12))
	state = "spell"
	_t = 0.0
	var id := str(spell.get("id", ""))
	spell_used.emit(str(spell.get("name", "")))
	Juice.play("chapter", 1.2)
	match id:
		"hearth_fire":
			_spell_fire()
		"tide_ring":
			_spell_tide()
		"herb_mist":
			_spell_herb()


func _spell_fire() -> void:
	var dur := float(spell.get("duration", 1.6))
	var tick := float(spell.get("tick", 0.2))
	var n := int(dur / tick)
	for i in n:
		get_tree().create_timer(i * tick).timeout.connect(func():
			if not enabled:
				return
			var hits := Hitbox.sector(get_tree(), player.global_position, player.avatar.rotation.y, float(spell.get("range", 7)), 50, "player")
			for e in hits:
				e.take_hit(float(spell.get("dmg", 14)), 3.0, player.global_position, false)
				if e.has_method("apply_burn"):
					e.apply_burn(4.0, 2.0)
			Hitbox.spark(get_tree().current_scene, player.global_position + Vector3(0, 1.2, 0) + _forward() * 1.5, _forward(), true, ArtStyle.sw("orange")))


func _spell_tide() -> void:
	var r := float(spell.get("radius", 5))
	for e in Hitbox.circle(get_tree(), player.global_position, r, "player"):
		e.take_hit(float(spell.get("dmg", 22)), 20.0, player.global_position, true)
		if e.has_method("apply_slow"):
			e.apply_slow(float(spell.get("slow", 0.5)), float(spell.get("duration", 3)))
		var kb: Vector3 = (e.global_position - player.global_position).normalized() * 9.0
		e.velocity.x = kb.x
		e.velocity.z = kb.z
	Juice.level_ring(player.global_position, ArtStyle.sw("water"))
	Juice.shake(0.15, 0.3)


func _spell_herb() -> void:
	var dur := float(spell.get("duration", 4))
	var tick := float(spell.get("tick", 0.5))
	var center := player.global_position
	Hitbox.warn_circle(get_tree().current_scene, center, float(spell.get("radius", 6)), dur, false)
	for i in int(dur / tick):
		get_tree().create_timer(i * tick).timeout.connect(func():
			if not enabled:
				return
			if player.global_position.distance_to(center) < float(spell.get("radius", 6)):
				_heal(float(spell.get("heal", 25)) * tick / dur)
			for e in Hitbox.circle(get_tree(), center, float(spell.get("radius", 6)), "player"):
				e.take_hit(float(spell.get("dmg", 4)), 0.0, center, false))


func _drink() -> void:
	if gourd <= 0:
		Juice.float_on_player("葫芦空了", ArtStyle.sw("silver"))
		return
	gourd -= 1
	state = "drink"
	_t = 0.0
	_anim("drink")
	Juice.play("chime", 1.1)


func _update_drink(delta: float) -> void:
	player.velocity.x = move_toward(player.velocity.x, 0, 30 * delta)
	player.velocity.z = move_toward(player.velocity.z, 0, 30 * delta)
	if _t >= 0.55 and _t - delta < 0.55:
		_heal(hp_max * heal_pct)
	if _t >= 0.8:
		state = "free"


func _heal(n: float) -> void:
	hp = minf(hp_max, hp + n)
	hp_changed.emit(hp, hp_max)
	Hitbox.number(get_tree().current_scene, player.global_position + Vector3(0, 2.2, 0), n, "heal")


# ================================================================ 受击 ====
func take_enemy_hit(dmg: float, from: Vector3, unblockable: bool, _src: Node) -> void:
	if not enabled or state == "dead":
		return
	# 不可闪避攻击（金光）：闪身无敌无效，只能离开范围（范围判定在敌人那边已完成）
	if _iframe > 0.0 and not unblockable:
		return
	var d := dmg
	if _calm_t > 0.0:
		d *= 0.6
	hp -= d
	hp_changed.emit(hp, hp_max)
	Hitbox.number(get_tree().current_scene, player.global_position + Vector3(0, 2.0, 0), d, "hurt")
	Hitbox.flash(player.avatar, ArtStyle.sw("red", 0.6), 0.1)
	Juice.shake(0.15, 0.25)
	Juice.hit_stop(0.05)
	Juice.play("error", 0.8)
	if hp <= 0.0:
		_die()
		return
	state = "hurt"
	_t = 0.0
	if player.avatar.anim_state.has_skeletal():
		player.avatar.set_local_anim("hit")
	var kb := (player.global_position - from)
	kb.y = 0
	kb = kb.normalized() * 6.0
	player.velocity.x = kb.x
	player.velocity.z = kb.z
	_buffer = ""


func knockback(v: Vector3) -> void:
	player.velocity.x = v.x
	player.velocity.z = v.z
	state = "hurt"
	_t = 0.0


func _die() -> void:
	state = "dead"
	player.set_meta("dead", true)
	_anim("sleep")
	Juice.slowmo(0.3, 0.6)
	died.emit()


func revive() -> void:
	player.set_meta("dead", false)
	state = "free"
	rest()


# ================================================================ 锁定 ====
func _toggle_lock() -> void:
	if lock_target:
		lock_target = null
		return
	lock_target = _nearest(20.0)
	if lock_target:
		Juice.play("click", 1.3)


func _nearest(r: float) -> Node3D:
	var best: Node3D = null
	var bd := r
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or not e.alive:
			continue
		var d := player.global_position.distance_to(e.global_position)
		if d < bd:
			bd = d
			best = e
	return best


func _face_target() -> void:
	var t := lock_target if lock_target and is_instance_valid(lock_target) and lock_target.alive else _nearest(5.0)
	if t:
		var to := t.global_position - player.global_position
		player.avatar.rotation.y = atan2(to.x, to.z)
	else:
		var i := _input_dir()
		if i != Vector3.ZERO:
			player.avatar.rotation.y = atan2(i.x, i.z)


func _forward() -> Vector3:
	var y: float = player.avatar.rotation.y
	return Vector3(sin(y), 0, cos(y))


func _input_dir() -> Vector3:
	var input := Vector2.ZERO
	if Input.is_key_pressed(KEY_W):
		input.y -= 1
	if Input.is_key_pressed(KEY_S):
		input.y += 1
	if Input.is_key_pressed(KEY_A):
		input.x -= 1
	if Input.is_key_pressed(KEY_D):
		input.x += 1
	if input == Vector2.ZERO:
		return Vector3.ZERO
	input = input.normalized()
	var yaw: float = player.yaw
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	return (right * input.x + fwd * -input.y).normalized()


func _anim(a: String) -> void:
	# v26：骨骼角色用真实的攻击 / 翻滚 / 倒地动作（程序化小人沿用旧的近似姿势）
	if player.avatar.anim_state.has_skeletal():
		a = {"work": "attack", "lift": "heavy" if state == "heavy" else "attack2", "jog": "roll", "sleep": "die"}.get(a, a)
	player.avatar.set_local_anim(a)


# ================================================================ 每帧 ====
## 由 PlayerController 调用：返回 true 表示本帧战斗接管了移动（玩家控制器跳过常规移动）
func step(delta: float) -> bool:
	if not enabled:
		return false
	var rd := delta / maxf(0.05, Engine.time_scale) if Engine.time_scale < 0.99 else delta
	_t += delta
	_iframe = maxf(0.0, _iframe - delta)
	_perfect_t = maxf(0.0, _perfect_t - rd)
	_calm_t = maxf(0.0, _calm_t - delta)
	_freeze_cd = maxf(0.0, _freeze_cd - rd)
	_spell_cd = maxf(0.0, _spell_cd - rd)
	_combo_reset = maxf(0.0, _combo_reset - delta)
	_buffer_t = maxf(0.0, _buffer_t - delta)
	_stam_regen_delay = maxf(0.0, _stam_regen_delay - delta)
	if state in ["free"] and _stam_regen_delay <= 0.0:
		stamina = minf(stamina_max, stamina + 32.0 * delta)
	# 锁定目标失效
	if lock_target and (not is_instance_valid(lock_target) or not lock_target.alive or player.global_position.distance_to(lock_target.global_position) > 30.0):
		lock_target = null
	if trail and is_instance_valid(trail):
		trail.set("active", state in ["light", "heavy"])
	preload("res://scripts/combat/execution.gd").hint(self)      # v71：处决提示
	match state:
		"light":
			_update_light(delta)
		"heavy_charge", "heavy":
			_update_heavy(delta)
		"dodge":
			_update_dodge(delta)
		"drink":
			_update_drink(delta)
		"spell":
			player.velocity.x = move_toward(player.velocity.x, 0, 30 * delta)
			player.velocity.z = move_toward(player.velocity.z, 0, 30 * delta)
			if _t > 0.45:
				state = "free"
		"hurt":
			player.velocity.x = move_toward(player.velocity.x, 0, 20 * delta)
			player.velocity.z = move_toward(player.velocity.z, 0, 20 * delta)
			if _t > 0.35:
				state = "free"
		"dead":
			player.velocity = Vector3(0, player.velocity.y, 0)
		"free":
			if _buffer != "" and _buffer_t > 0.0:
				var b := _buffer
				_buffer = ""
				_do(b)
			# 锁定时面向目标
			if lock_target and is_instance_valid(lock_target):
				var to := lock_target.global_position - player.global_position
				player.avatar.rotation.y = lerp_angle(player.avatar.rotation.y, atan2(to.x, to.z), clampf(delta * 12, 0, 1))
			return false
	if not player.is_on_floor():
		player.velocity.y -= 20.0 * delta
	else:
		player.velocity.y = -0.5
	player.move_and_slide()
	return true
