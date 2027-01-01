extends CharacterBody3D
## 敌人（v14）：小妖 / 精英的状态机 AI。Boss 继承自本类（boss.gd）。
## 状态：idle 巡逻 → alert 发现（头顶"！"）→ chase 追击 → windup 前摇（身上红光 / 金光）→ active 判定 → recover 后摇
##       stagger 硬直 → broken 破防倒地（承伤 ×1.5）→ frozen 定身 → dead
## 招式来自 content/myth/enemies.yaml（服务器下发）。包围：同一目标的多个敌人错开角度站位，最多 2 个同时出招（其它观望）。

signal died(enemy: Node)

const Hitbox := preload("res://scripts/combat/hitbox.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

static var _attack_tokens := 0       # 同时出招的敌人数（公平的围攻）

var team := "enemy"
var alive := true
var radius := 0.6
var spec: Dictionary = {}
var eid := ""
var hp := 60.0
var hp_max := 60.0
var poise := 30.0
var poise_max := 30.0
var state := "idle"
var target: Node3D
var home := Vector3.ZERO
var _t := 0.0
var _move: Dictionary = {}
var _hits_left := 0
var _hit_done: Array = []
var _cool := 0.0
var _slot_angle := 0.0
var _has_token := false
var _frozen_t := 0.0
var _mesh_root: Node3D
var _body_mat: StandardMaterial3D
var _glow: OmniLight3D
var _label: Label3D
var _hp_bar: Node3D
var _hp_fill: MeshInstance3D
var _born := 0.0
var fight_t0 := 0.0
var slow := 1.0
var _slow_t := 0.0
var _burn_t := 0.0
var _burn_dps := 0.0
var _poison_t := 0.0


func setup(s: Dictionary, pos: Vector3) -> void:
	spec = s
	eid = str(s.get("id", ""))
	hp_max = float(s.get("hp", 60))
	hp = hp_max
	poise_max = float(s.get("poise", 30))
	poise = poise_max
	add_to_group("combatants")
	add_to_group("enemies")
	collision_layer = 8
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = 1.6 * _scale()
	cs.shape = cap
	cs.position.y = cap.height / 2.0
	add_child(cs)
	_build_mesh()
	global_position = pos
	home = pos
	_slot_angle = randf() * TAU
	_born = Time.get_ticks_msec() / 1000.0


func _scale() -> float:
	return {"minion": 1.0, "elite": 1.5, "boss": 2.6}.get(str(spec.get("kind", "minion")), 1.0)


func _build_mesh() -> void:
	var k := _scale()
	_mesh_root = Node3D.new()
	add_child(_mesh_root)
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color.html(str(spec.get("color", "#9aa0a6")))
	_body_mat.roughness = 0.7
	_body_mat.rim_enabled = true
	_body_mat.rim = 0.5
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.45 * k
	cm.height = 1.5 * k
	body.mesh = cm
	body.material_override = _body_mat
	body.position.y = 0.75 * k
	_mesh_root.add_child(body)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.32 * k
	sm.height = 0.64 * k
	head.mesh = sm
	head.material_override = _body_mat
	head.position = Vector3(0, 1.6 * k, 0.1 * k)
	_mesh_root.add_child(head)
	# 眼睛（发光，暗处也能看到）
	var em := StandardMaterial3D.new()
	em.albedo_color = ArtStyle.sw("amber")
	em.emission_enabled = true
	em.emission = ArtStyle.sw("amber")
	em.emission_energy_multiplier = 4.0
	em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for s in [-1, 1]:
		var e := MeshInstance3D.new()
		var es := SphereMesh.new()
		es.radius = 0.06 * k
		es.height = 0.12 * k
		e.mesh = es
		e.material_override = em
		e.position = Vector3(0.12 * s * k, 1.66 * k, 0.38 * k)
		_mesh_root.add_child(e)
	# 爪 / 兵器
	var arm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.14, 0.9) * k
	arm.mesh = bm
	arm.material_override = _body_mat
	arm.position = Vector3(0.5 * k, 1.0 * k, 0.4 * k)
	arm.name = "Arm"
	_mesh_root.add_child(arm)
	_glow = OmniLight3D.new()
	_glow.light_energy = 0.0
	_glow.omni_range = 3.0 * k
	_glow.position.y = 1.0 * k
	_mesh_root.add_child(_glow)
	_label = Label3D.new()
	_label.text = ""
	_label.font_size = 72
	_label.pixel_size = 0.008
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.modulate = ArtStyle.sw("red")
	_label.outline_size = 12
	_label.position.y = 2.3 * k
	add_child(_label)
	if str(spec.get("kind", "")) != "boss":
		_build_hp_bar(k)


func _build_hp_bar(k: float) -> void:
	_hp_bar = Node3D.new()
	_hp_bar.position.y = 2.05 * k
	add_child(_hp_bar)
	var bg := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 0.1)
	bg.mesh = qm
	var bgm := StandardMaterial3D.new()
	bgm.albedo_color = ArtStyle.sw("ink", 0.7)
	bgm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bgm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bgm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bgm.no_depth_test = true
	bg.material_override = bgm
	_hp_bar.add_child(bg)
	_hp_fill = MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(0.96, 0.07)
	_hp_fill.mesh = fq
	var fm := StandardMaterial3D.new()
	fm.albedo_color = ArtStyle.sw("red")
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.no_depth_test = true
	fm.render_priority = 1
	_hp_fill.material_override = fm
	_hp_bar.add_child(_hp_fill)
	_hp_bar.visible = false


# ================================================================ 受击 ====
func take_hit(dmg: float, poise_dmg: float, from: Vector3, heavy: bool) -> bool:
	if not alive:
		return false
	var mult := 1.5 if state == "broken" else 1.0
	var real := dmg * mult
	hp -= real
	var kind := "heavy" if heavy else "normal"
	if state != "broken":
		poise -= poise_dmg
		if poise <= 0.0 and state != "dead":
			_break()
			kind = "break"
	Hitbox.number(get_tree().current_scene, global_position + Vector3(0, 2.0 * _scale(), 0), real, kind)
	Hitbox.flash(_mesh_root)
	var dir := (global_position - from)
	dir.y = 0
	Hitbox.spark(get_tree().current_scene, global_position + Vector3(0, 1.0 * _scale(), 0), dir + Vector3.UP * 0.5, heavy)
	if _hp_bar:
		_hp_bar.visible = true
	if fight_t0 <= 0.0:
		fight_t0 = Time.get_ticks_msec() / 1000.0
	if target == null:
		_aggro_player()
	if hp <= 0.0:
		_die()
		return true
	# 硬直：小妖轻击就硬直；精英 / Boss 只在重击或破防时硬直（霸体）
	var kind_s := str(spec.get("kind", "minion"))
	if state != "broken" and state != "frozen" and (kind_s == "minion" or (heavy and kind_s == "elite")):
		_enter("stagger")
		var kb := dir.normalized() * (4.0 if heavy else 1.5) / _scale()
		velocity.x = kb.x
		velocity.z = kb.z
	return true


func _break() -> void:
	_enter("broken")
	poise = poise_max
	Juice.hit_stop(0.18)
	Juice.shake(0.18, 0.3)
	Juice.play("door", 0.6)
	_label.text = "破"
	_label.modulate = ArtStyle.sw("orange")


func freeze(sec: float) -> void:
	if not alive:
		return
	_frozen_t = sec
	_enter("frozen")
	_body_mat.albedo_color = Color.html(str(spec.get("color", "#9aa0a6"))).lerp(ArtStyle.sw("gold"), 0.6)
	_glow.light_color = ArtStyle.sw("gold")
	_glow.light_energy = 2.0


func apply_slow(k: float, sec: float) -> void:
	slow = k
	_slow_t = sec


func apply_burn(dps: float, sec: float) -> void:
	_burn_dps = dps
	_burn_t = sec


func apply_poison(dps: float, sec: float) -> void:
	_burn_dps = maxf(_burn_dps, dps)
	_poison_t = sec


func _die() -> void:
	alive = false
	state = "dead"
	_release_token()
	remove_from_group("combatants")
	collision_layer = 0
	if _hp_bar:
		_hp_bar.visible = false
	_label.text = ""
	died.emit(self)
	Juice.sparkle(global_position + Vector3(0, 1.0, 0), ArtStyle.sw("lamp_cool"))
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_mesh_root, "scale", Vector3(1.3, 0.05, 1.3), 0.5).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_property(_body_mat, "albedo_color:a", 0.0, 0.5)
	_body_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tw.chain().tween_callback(queue_free)


# ================================================================ AI ====
func _aggro_player() -> void:
	target = get_tree().get_first_node_in_group("player") as Node3D
	if target and state == "idle":
		_enter("alert")


func _enter(s: String) -> void:
	state = s
	_t = 0.0
	if s not in ["windup", "active"]:
		_glow.light_energy = 0.0
	if s in ["stagger", "broken", "frozen", "dead", "idle", "recover"]:
		if s != "recover":
			_release_token()
	if s == "alert":
		_label.text = "！"
		_label.modulate = ArtStyle.sw("red")
		get_tree().create_timer(0.8).timeout.connect(func():
			if is_instance_valid(self) and _label.text == "！":
				_label.text = "")


func _release_token() -> void:
	if _has_token:
		_has_token = false
		_attack_tokens = maxi(0, _attack_tokens - 1)


func _physics_process(delta: float) -> void:
	if not alive:
		return
	_t += delta
	_cool = maxf(0.0, _cool - delta)
	if _slow_t > 0.0:
		_slow_t -= delta
		if _slow_t <= 0.0:
			slow = 1.0
	if _burn_t > 0.0 or _poison_t > 0.0:
		_burn_t -= delta
		_poison_t -= delta
		hp -= _burn_dps * delta
		if hp <= 0.0:
			_die()
			return
	if _hp_fill:
		var r := clampf(hp / hp_max, 0, 1)
		_hp_fill.scale.x = maxf(0.001, r)
		_hp_fill.position.x = -(1.0 - r) * 0.48
	var dist := 999.0
	if target and is_instance_valid(target):
		dist = Vector2(target.global_position.x - global_position.x, target.global_position.z - global_position.z).length()
		if bool(target.get_meta("dead", false)):
			target = null
			_enter("idle")
	match state:
		"idle":
			_patrol(delta)
			var p := get_tree().get_first_node_in_group("player") as Node3D
			if p and p.global_position.distance_to(global_position) < float(spec.get("aggro", 12)) and not bool(p.get_meta("dead", false)):
				_aggro_player()
		"alert":
			_face(delta, 10.0)
			if _t > 0.45:
				_enter("chase")
		"chase":
			_chase(delta, dist)
		"windup":
			_face(delta, 4.0 if _move.get("lunge") == null else 2.0)
			_windup_fx()
			velocity.x = move_toward(velocity.x, 0, 20 * delta)
			velocity.z = move_toward(velocity.z, 0, 20 * delta)
			if _t >= float(_move.get("windup", 0.5)) / slow:
				_enter("active")
				_hits_left = int(_move.get("hits", 1))
				_hit_done = []
				_on_active_start()
		"active":
			_active(delta)
		"recover":
			velocity.x = move_toward(velocity.x, 0, 25 * delta)
			velocity.z = move_toward(velocity.z, 0, 25 * delta)
			if _t >= float(_move.get("recover", 0.6)) / slow:
				_release_token()
				_cool = randf_range(0.3, 1.0)
				_enter("chase")
		"stagger":
			velocity.x = move_toward(velocity.x, 0, 18 * delta)
			velocity.z = move_toward(velocity.z, 0, 18 * delta)
			if _t > 0.4:
				_enter("chase")
		"broken":
			velocity = Vector3(0, velocity.y, 0)
			_mesh_root.rotation.x = lerpf(_mesh_root.rotation.x, -1.2, clampf(delta * 10, 0, 1))
			if _t > 2.0:
				_mesh_root.rotation.x = 0.0
				_label.text = ""
				_enter("chase")
		"frozen":
			velocity = Vector3(0, velocity.y, 0)
			_frozen_t -= delta
			if _frozen_t <= 0.0:
				_body_mat.albedo_color = Color.html(str(spec.get("color", "#9aa0a6")))
				_glow.light_energy = 0.0
				_enter("chase")
			move_and_slide()
			return
	if not is_on_floor():
		velocity.y -= 24.0 * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	if state != "broken":
		_mesh_root.rotation.x = lerpf(_mesh_root.rotation.x, 0.0, clampf(delta * 8, 0, 1))


func _patrol(delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0 + _slot_angle * 3.0
	var goal := home + Vector3(cos(t * 0.3), 0, sin(t * 0.3)) * 3.0
	var to := goal - global_position
	to.y = 0
	var v := to.normalized() * 1.2 if to.length() > 0.5 else Vector3.ZERO
	velocity.x = v.x
	velocity.z = v.z
	if v != Vector3.ZERO:
		rotation.y = lerp_angle(rotation.y, atan2(v.x, v.z), clampf(delta * 4, 0, 1))


func _chase(delta: float, dist: float) -> void:
	if target == null:
		_enter("idle")
		return
	var spd := float(spec.get("speed", 3.5)) * slow
	var moves: Array = spec.get("moves", [])
	# 选招：距离合适的招式按权重随机
	if _cool <= 0.0:
		var cands := []
		var total := 0.0
		for m in moves:
			if int(m.get("min_phase", 1)) > phase():
				continue
			var rng := float(m.get("range", 2.0))
			var ok := (float(m.get("aoe", 0)) > 0.0 and rng == 0.0 and dist < float(m.get("aoe", 3)) * 0.9) or (rng > 0.0 and dist <= rng)
			if ok:
				cands.append(m)
				total += float(m.get("weight", 1))
		if not cands.is_empty() and (_has_token or _attack_tokens < 2 or str(spec.get("kind", "")) == "boss"):
			var r := randf() * total
			for m in cands:
				r -= float(m.get("weight", 1))
				if r <= 0.0:
					_start_move(m)
					return
	# 站位：围绕目标的一个角度（多个敌人错开），没有攻击令牌时保持距离观望
	var want_d := 2.0 if (_attack_tokens < 2 or _has_token) else 4.5
	var tp := target.global_position + Vector3(sin(_slot_angle), 0, cos(_slot_angle)) * want_d
	var to := tp - global_position
	to.y = 0
	var v := to.normalized() * spd if to.length() > 0.4 else Vector3.ZERO
	velocity.x = move_toward(velocity.x, v.x, 20 * delta)
	velocity.z = move_toward(velocity.z, v.z, 20 * delta)
	_face(delta, 8.0)
	if dist > float(spec.get("aggro", 12)) * 2.5:
		target = null
		_enter("idle")


func phase() -> int:
	return 1


func _start_move(m: Dictionary) -> void:
	_move = m
	if not _has_token and str(spec.get("kind", "")) != "boss":
		_has_token = true
		_attack_tokens += 1
	_enter("windup")
	var ub := bool(m.get("unblockable", false))
	_glow.light_color = ArtStyle.sw("gold") if ub else ArtStyle.sw("red")
	if float(m.get("aoe", 0)) > 0.0:
		var c: Vector3 = global_position
		if float(m.get("range", 0)) > 0.0 and target != null and is_instance_valid(target):
			c = target.global_position
		Hitbox.warn_circle(get_tree().current_scene, c, float(m["aoe"]), float(m.get("windup", 0.8)) / slow, ub)
		_move = m.duplicate()
		_move["_center"] = c


func _windup_fx() -> void:
	var k := clampf(_t / maxf(0.05, float(_move.get("windup", 0.5))), 0, 1)
	_glow.light_energy = k * (3.0 if bool(_move.get("unblockable", false)) else 2.0)
	_mesh_root.scale = Vector3(1.0 + k * 0.08, 1.0 - k * 0.06, 1.0 + k * 0.08)
	var arm := _mesh_root.get_node_or_null("Arm")
	if arm:
		arm.rotation.x = lerpf(0.0, -1.4, k)


func _on_active_start() -> void:
	_mesh_root.scale = Vector3.ONE
	var arm := _mesh_root.get_node_or_null("Arm")
	if arm:
		var tw := create_tween()
		tw.tween_property(arm, "rotation:x", 0.9, 0.08)
		tw.tween_property(arm, "rotation:x", 0.0, 0.3)
	var lunge := float(_move.get("lunge", 0.0))
	if lunge > 0.0:
		var f := Vector3(sin(rotation.y), 0, cos(rotation.y))
		var dur := maxf(0.1, float(_move.get("active", 0.3)))
		velocity.x = f.x * lunge / dur
		velocity.z = f.z * lunge / dur
	Juice.play("door", 1.3 if str(spec.get("kind", "")) == "minion" else 0.9)


func _active(delta: float) -> void:
	var act := float(_move.get("active", 0.12))
	var hits := int(_move.get("hits", 1))
	var per := act / maxf(1, hits)
	# 多段：每段一次判定
	var seg := int(_t / maxf(0.01, per))
	if seg < hits and not (seg in _hit_done):
		_hit_done.append(seg)
		_strike()
	if float(_move.get("lunge", 0.0)) <= 0.0:
		velocity.x = move_toward(velocity.x, 0, 30 * delta)
		velocity.z = move_toward(velocity.z, 0, 30 * delta)
	if _t >= act:
		velocity.x *= 0.2
		velocity.z *= 0.2
		_glow.light_energy = 0.0
		_enter("recover")


func _strike() -> void:
	var dmg := float(_move.get("dmg", 10))
	var ub := bool(_move.get("unblockable", false))
	var hitlist := []
	if float(_move.get("aoe", 0)) > 0.0:
		hitlist = Hitbox.circle(get_tree(), _move.get("_center", global_position), float(_move["aoe"]), team)
	else:
		hitlist = Hitbox.sector(get_tree(), global_position, rotation.y, float(_move.get("range", 2.0)) if float(_move.get("lunge", 0)) <= 0.0 else 2.2 * _scale(),
			float(_move.get("arc", 90)), team)
	for n in hitlist:
		if n.has_method("take_enemy_hit"):
			n.take_enemy_hit(dmg, global_position, ub, self)


func _face(delta: float, rate: float) -> void:
	if target == null:
		return
	var to := target.global_position - global_position
	rotation.y = lerp_angle(rotation.y, atan2(to.x, to.z), clampf(delta * rate, 0, 1))


## 敌人的攻击是否正在判定前 0.12 秒（供玩家"完美闪身"判断）
func threat_imminent(to: Vector3) -> bool:
	if state != "windup" or _move.is_empty():
		return false
	var left := float(_move.get("windup", 0.5)) / slow - _t
	if left > 0.16:
		return false
	var reach := float(_move.get("aoe", 0)) if float(_move.get("aoe", 0)) > 0.0 else float(_move.get("range", 2.0)) + 1.0
	var c: Vector3 = _move.get("_center", global_position)
	return Vector2(to.x - c.x, to.z - c.z).length() < reach + 1.0


