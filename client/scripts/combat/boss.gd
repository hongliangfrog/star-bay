extends "res://scripts/combat/enemy.gd"
## Boss（v14，对标《黑神话》）：多阶段状态机 + 电影化登场 + 阶段转换演出 + 专属招式。
##   phases：血量阈值（如 [1.0, 0.5] = 两阶段）；阶段转换时：无敌咆哮 1.5 秒、震屏、全屏冲击波、名号副标题
##   专属招式：foxfire 狐火弹幕（追踪火球）/ water_pillar 水柱（在玩家脚下预警）/ split 分身（画魇）
##   combat_hud 显示底部大血条 + 名号；击败：慢动作 + 水墨大字「降伏」

signal phase_changed(boss: Node, phase: int)
signal intro_done

var _phase := 1
var _phases: Array = [1.0]
var _roaring := 0.0
var intro_playing := false
var _clones: Array = []


func setup(s: Dictionary, pos: Vector3) -> void:
	super.setup(s, pos)
	add_to_group("bosses")
	_phases = s.get("phases", [1.0])
	radius = 1.4


func phase() -> int:
	return _phase


func take_hit(dmg: float, poise_dmg: float, from: Vector3, heavy: bool) -> bool:
	if intro_playing or _roaring > 0.0:
		Hitbox.spark(get_tree().current_scene, global_position + Vector3(0, 2.5, 0), Vector3.UP, false, ArtStyle.sw("silver"))
		return false
	var r := super.take_hit(dmg, poise_dmg, from, heavy)
	_check_phase()
	return r


func _check_phase() -> void:
	if not alive:
		return
	var ratio := hp / hp_max
	var next := 1
	for i in _phases.size():
		if ratio <= float(_phases[i]) + 0.0001:
			next = i + 1
	if next > _phase:
		_phase = next
		_phase_transition()


func _phase_transition() -> void:
	_roaring = 1.6
	_enter("recover")
	_move = {"recover": 1.6}
	_release_token()
	Juice.hit_stop(0.2)
	Juice.shake(0.4, 1.2)
	Juice.play("horn", 0.6)
	_glow.light_color = ArtStyle.sw("red")
	_glow.light_energy = 6.0
	# 冲击波：把玩家推开
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p and p.has_method("knockback"):
		p.knockback((p.global_position - global_position).normalized() * 12.0)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	ring.mesh = tm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("red", 0.8)
	m.emission_enabled = true
	m.emission = ArtStyle.sw("red")
	m.emission_energy_multiplier = 3.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = m
	get_tree().current_scene.add_child(ring)
	ring.global_position = global_position + Vector3(0, 0.3, 0)
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(14, 1, 14), 0.8).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.8)
	tw.chain().tween_callback(ring.queue_free)
	# 二阶段：体型变大、颜色加深
	var tw2 := create_tween()
	tw2.tween_property(_mesh_root, "scale", Vector3.ONE * (1.0 + 0.12 * (_phase - 1)), 0.6).set_trans(Tween.TRANS_BACK)
	_body_mat.albedo_color = Color.html(str(spec.get("color", "#e0574f"))).darkened(0.15 * (_phase - 1))
	_body_mat.emission_enabled = true
	_body_mat.emission = Color.html(str(spec.get("color", "#e0574f")))
	_body_mat.emission_energy_multiplier = 0.4 * (_phase - 1)
	phase_changed.emit(self, _phase)


func _physics_process(delta: float) -> void:
	if intro_playing:
		velocity = Vector3.ZERO
		return
	if _roaring > 0.0:
		_roaring -= delta
		_mesh_root.rotation.x = sin(_roaring * 30.0) * 0.05
		if _roaring <= 0.0:
			_glow.light_energy = 0.0
			_enter("chase")
		return
	super._physics_process(delta)


## 电影化登场：镜头环绕 → 落地震屏 → 名号大字（由 combat_hud 显示）
func play_intro(cam: Camera3D) -> void:
	intro_playing = true
	var c0 := cam.global_transform
	var center := global_position + Vector3(0, 2.5, 0)
	var dur := 3.2
	var tw := create_tween()
	tw.tween_method(func(t: float):
		var ang := lerpf(-0.9, 0.7, t)
		var dist := lerpf(12.0, 7.5, t)
		cam.global_position = center + Vector3(sin(ang + rotation.y) * dist, lerpf(1.0, 2.5, t), cos(ang + rotation.y) * dist)
		cam.look_at(center, Vector3.UP), 0.0, 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 1.2 秒时咆哮
	get_tree().create_timer(1.2).timeout.connect(func():
		Juice.shake(0.35, 0.9)
		Juice.play("horn", 0.5)
		_glow.light_color = Color.html(str(spec.get("color", "#e0574f")))
		_glow.light_energy = 5.0
		var t2 := create_tween()
		t2.tween_property(_mesh_root, "scale", Vector3(1.15, 0.9, 1.15), 0.15)
		t2.tween_property(_mesh_root, "scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC))
	await tw.finished
	_glow.light_energy = 0.0
	cam.global_transform = c0
	intro_playing = false
	fight_t0 = Time.get_ticks_msec() / 1000.0
	_aggro_player()
	intro_done.emit()


# ================================================================ 专属招式 ====
func _on_active_start() -> void:
	var id := str(_move.get("id", ""))
	match id:
		"foxfire":
			_foxfire(int(_move.get("projectiles", 5)))
		"water_pillar":
			_water_pillar()
		"split":
			_split(int(_move.get("clones", 2)))
		_:
			super._on_active_start()


func _strike() -> void:
	var id := str(_move.get("id", ""))
	if id in ["foxfire", "split"]:
		return
	super._strike()


func _foxfire(n: int) -> void:
	Juice.play("chime", 0.5)
	for i in n:
		var ang := rotation.y + (float(i) - (n - 1) / 2.0) * 0.35
		var orb := _Proj.new()
		get_tree().current_scene.add_child(orb)
		orb.launch(global_position + Vector3(0, 2.2, 0), Vector3(sin(ang), 0, cos(ang)), float(_move.get("dmg", 10)), self, i * 0.08)


func _water_pillar() -> void:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null:
		return
	# 水柱在玩家当前位置 + 前方两处预警后爆发（逼玩家移动）
	var spots := [p.global_position, p.global_position + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))]
	for s in spots:
		Hitbox.warn_circle(get_tree().current_scene, s, 3.0, 0.7, false)
		var sp: Vector3 = s
		get_tree().create_timer(0.7).timeout.connect(func():
			if not is_instance_valid(self):
				return
			for n in Hitbox.circle(get_tree(), sp, 3.0, team):
				if n.has_method("take_enemy_hit"):
					n.take_enemy_hit(float(_move.get("dmg", 20)), sp, false, self)
			Hitbox.spark(get_tree().current_scene, sp, Vector3.UP, true, ArtStyle.sw("water"))
			Juice.shake(0.12, 0.25))


func _split(n: int) -> void:
	for c in _clones:
		if is_instance_valid(c):
			c.queue_free()
	_clones.clear()
	var s := spec.duplicate(true)
	s["hp"] = 1
	s["poise"] = 1
	s["kind"] = "minion"
	var mv := []
	for m in spec.get("moves", []):
		if str(m.get("id", "")) in ["ink_slash"]:
			mv.append(m)
	s["moves"] = mv
	s["name"] = "墨影"
	for i in n:
		var e = load("res://scripts/combat/enemy.gd").new()
		get_tree().current_scene.add_child(e)
		var ang := TAU * i / n
		e.setup(s, global_position + Vector3(sin(ang), 0, cos(ang)) * 4.0)
		e.set_meta("clone", true)
		e._aggro_player()
		_clones.append(e)
	Juice.play("switch", 0.6)


# 追踪火球
class _Proj extends Node3D:
	var dir := Vector3.FORWARD
	var dmg := 10.0
	var owner_node: Node3D
	var life := 3.0
	var speed := 9.0
	var delay := 0.0
	var mi: MeshInstance3D

	func launch(p: Vector3, d: Vector3, damage: float, own: Node3D, dly: float) -> void:
		global_position = p
		dir = d
		dmg = damage
		owner_node = own
		delay = dly
		mi = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.35
		sm.height = 0.7
		mi.mesh = sm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.4, 0.8, 1.0)
		m.emission_enabled = true
		m.emission = Color(0.4, 0.8, 1.0)
		m.emission_energy_multiplier = 5.0
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = m
		add_child(mi)
		var l := OmniLight3D.new()
		l.light_color = Color(0.4, 0.8, 1.0)
		l.omni_range = 4.0
		l.light_energy = 1.5
		add_child(l)

	func _physics_process(delta: float) -> void:
		if delay > 0.0:
			delay -= delta
			return
		life -= delta
		var p := get_tree().get_first_node_in_group("player") as Node3D
		if p:
			var to := (p.global_position + Vector3(0, 1.0, 0) - global_position).normalized()
			dir = dir.lerp(to, clampf(delta * 1.4, 0, 1)).normalized()
			if global_position.distance_to(p.global_position + Vector3(0, 1.0, 0)) < 1.0:
				if p.has_method("take_enemy_hit"):
					p.take_enemy_hit(dmg, global_position, false, owner_node)
				queue_free()
				return
		global_position += dir * speed * delta
		mi.scale = Vector3.ONE * (1.0 + sin(life * 20.0) * 0.1)
		if life <= 0.0:
			queue_free()


