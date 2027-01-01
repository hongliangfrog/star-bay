extends RefCounted
## 星湾保卫战特效与伤害工具（v17）：爆炸（多层）/ 曳光弹 / 能量束 / 范围伤害 / 射线命中。
## 对标《黑神话》的"层次感"：一次爆炸 = 闪光 + 火球 + 烟柱 + 碎片 + 冲击环 + 光源闪烁 + 震屏。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Hitbox := preload("res://scripts/combat/hitbox.gd")


static func glow(c: Color, e := 3.0, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c, alpha)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func _particles(host: Node, pos: Vector3, col: Color, n: int, spd: float, life: float, size: float, grav := -6.0, emit := 2.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = n
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 180
	p.initial_velocity_min = spd * 0.4
	p.initial_velocity_max = spd
	p.gravity = Vector3(0, grav, 0)
	p.damping_min = 1.0
	p.damping_max = 3.0
	p.scale_amount_min = size * 0.5
	p.scale_amount_max = size
	var q := QuadMesh.new()
	q.size = Vector2(0.3, 0.3)
	p.mesh = q
	var m := glow(col, emit, 1.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	p.material_override = m
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	host.add_child(p)
	p.global_position = pos
	p.emitting = true
	host.get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)


## 爆炸：视觉 + 范围伤害（team 以外的 combatants）
static func explode(host: Node, pos: Vector3, radius: float, dmg: float, team: String, big := false) -> void:
	var tree := host.get_tree()
	# 1 闪光光源
	var l := OmniLight3D.new()
	l.light_color = ArtStyle.sw("lamp_warm")
	l.light_energy = 8.0 if big else 4.0
	l.omni_range = radius * 3.0
	host.add_child(l)
	l.global_position = pos + Vector3(0, 1.0, 0)
	var tl := l.create_tween()
	tl.tween_property(l, "light_energy", 0.0, 0.45)
	tl.tween_callback(l.queue_free)
	# 2 火球
	var fb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	fb.mesh = sm
	var fm := glow(ArtStyle.sw("orange"), 5.0, 0.95)
	fb.material_override = fm
	fb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(fb)
	fb.global_position = pos
	fb.scale = Vector3.ONE * 0.2
	var tf := fb.create_tween().set_parallel(true)
	tf.tween_property(fb, "scale", Vector3.ONE * radius * 0.8, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tf.tween_property(fm, "albedo_color:a", 0.0, 0.5).set_delay(0.1)
	tf.tween_property(fm, "emission_energy_multiplier", 0.0, 0.5)
	tf.chain().tween_callback(fb.queue_free)
	# 3 冲击环
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	ring.mesh = tm
	var rm := glow(ArtStyle.sw("lamp_soft"), 3.0, 0.8)
	ring.material_override = rm
	host.add_child(ring)
	ring.global_position = pos + Vector3(0, 0.2, 0)
	var tr := ring.create_tween().set_parallel(true)
	tr.tween_property(ring, "scale", Vector3(radius * 1.6, 1, radius * 1.6), 0.4).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tr.tween_property(rm, "albedo_color:a", 0.0, 0.4)
	tr.chain().tween_callback(ring.queue_free)
	# 4 火星 / 碎片 / 烟柱
	_particles(host, pos, ArtStyle.sw("amber"), 30 if big else 16, radius * 5.0, 0.9, 0.6, -12.0, 4.0)
	_particles(host, pos, ArtStyle.sw("charcoal", 0.8), 12 if big else 6, radius * 1.2, 2.2, 3.0, 2.5, 0.2)
	# 5 震屏 + 声音
	var cam := host.get_viewport().get_camera_3d()
	var d := cam.global_position.distance_to(pos) if cam else 20.0
	Juice.shake(clampf((radius * (2.0 if big else 1.0)) / maxf(d, 4.0), 0.03, 0.4), 0.35)
	Juice.play("door", 0.5 if big else 0.7)
	# 伤害
	if dmg > 0.0:
		for n in Hitbox.circle(tree, pos, radius, team):
			var fall: float = 1.0 - clampf((n.global_position - pos).length() / maxf(radius, 0.1), 0.0, 0.7)
			if n.has_method("take_hit"):
				n.take_hit(dmg * fall, dmg * 0.5, pos, true)
			elif n.has_method("take_enemy_hit"):
				n.take_enemy_hit(dmg * fall * 0.4, pos, false, null)


## 曳光弹：从 a 到 b 的一道发光短线（0.06 秒）
static func tracer(host: Node, a: Vector3, b: Vector3, col: Color, width := 0.05) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var seg_len := a.distance_to(b)
	if seg_len < 0.05:
		return
	bm.size = Vector3(width, width, seg_len)
	mi.mesh = bm
	mi.material_override = glow(col, 6.0, 0.9)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(mi)
	mi.global_position = (a + b) / 2.0
	mi.look_at(b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.RIGHT)
	host.get_tree().create_timer(0.06).timeout.connect(mi.queue_free)


static func muzzle(host: Node, pos: Vector3, col: Color) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 3.0
	l.omni_range = 4.0
	host.add_child(l)
	l.global_position = pos
	host.get_tree().create_timer(0.05).timeout.connect(l.queue_free)
	_particles(host, pos, col, 4, 3.0, 0.12, 0.35, 0.0, 5.0)


static func spark(host: Node, pos: Vector3, col: Color) -> void:
	_particles(host, pos, col, 6, 5.0, 0.3, 0.3, -9.0, 4.0)


## 射线命中：返回第一个命中的 combatant（team 以外）或世界碰撞点
static func ray(host: Node3D, from: Vector3, dir: Vector3, rng: float, team: String, exclude: Array = []) -> Dictionary:
	var best: Node3D = null
	var best_t := rng
	for n in host.get_tree().get_nodes_in_group("combatants"):
		if not is_instance_valid(n) or n in exclude or str(n.get("team")) == team or not bool(n.get("alive")):
			continue
		var c: Vector3 = (n as Node3D).global_position + Vector3(0, float(n.get("aim_h")) if n.get("aim_h") != null else 1.0, 0)
		var r := float(n.get("radius")) if n.get("radius") != null else 0.5
		var t := (c - from).dot(dir)
		if t < 0.0 or t > best_t:
			continue
		if (from + dir * t).distance_to(c) <= r + 0.25:
			best_t = t
			best = n
	var space := host.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * best_t, 1)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return {"point": hit["position"], "node": null}
	return {"point": from + dir * best_t, "node": best}
