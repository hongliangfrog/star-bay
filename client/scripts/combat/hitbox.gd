extends RefCounted
## 判定与伤害（v14）：扇形 / 圆形范围检测 + 伤害数字 + 命中特效。纯静态工具。
## 所有战斗单位（玩家 / 敌人 / Boss）都在 "combatants" 组里，并实现：
##   team: String（"player" / "enemy"）、alive: bool、take_hit(dmg, poise, from: Vector3, heavy: bool) -> bool

const ArtStyle := preload("res://scripts/core/art_style.gd")


## 扇形判定：返回命中的目标（不重复）
static func sector(tree: SceneTree, origin: Vector3, facing: float, rng: float, arc_deg: float, team: String, exclude: Array = []) -> Array:
	var out := []
	var half := deg_to_rad(arc_deg) / 2.0
	for n in tree.get_nodes_in_group("combatants"):
		if not is_instance_valid(n) or n in exclude or str(n.team) == team or not bool(n.alive):
			continue
		var to: Vector3 = (n as Node3D).global_position - origin
		var r := float(n.get("radius")) if n.get("radius") != null else 0.5
		var d := Vector2(to.x, to.z).length()
		if d > rng + r or absf(to.y) > 3.0:
			continue
		if arc_deg < 359.0 and d > 0.4:
			var ang := wrapf(atan2(to.x, to.z) - facing, -PI, PI)
			if absf(ang) > half + atan2(r, maxf(d, 0.1)):
				continue
		out.append(n)
	return out


## 圆形判定
static func circle(tree: SceneTree, center: Vector3, radius: float, team: String) -> Array:
	return sector(tree, center, 0.0, radius, 360.0, team)


## 伤害数字：暴击 / 破防更大更亮
static func number(host: Node, pos: Vector3, dmg: float, kind := "normal") -> void:
	var l := Label3D.new()
	l.text = str(int(round(dmg)))
	l.font = preload("res://scripts/ui/ui_theme.gd").font(900)
	var col: Color = {"normal": ArtStyle.sw("white"), "heavy": ArtStyle.sw("gold"), "break": ArtStyle.sw("orange"),
		"hurt": ArtStyle.sw("red"), "heal": ArtStyle.sw("green"), "fire": ArtStyle.sw("coral"), "crit": ArtStyle.sw("yellow")}.get(kind, ArtStyle.sw("white"))
	l.modulate = col
	l.font_size = {"normal": 56, "heavy": 84, "break": 100, "hurt": 60, "heal": 60, "fire": 52, "crit": 128}.get(kind, 56)
	if kind == "crit":
		l.text = "暴击 " + l.text + "!"
	l.outline_size = 14
	l.outline_modulate = ArtStyle.sw("ink", 0.85)
	l.pixel_size = 0.006
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 8
	host.add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	l.scale = Vector3.ONE * 1.6
	if kind == "crit":
		# 暴击：放大弹出 + 黄白闪烁渐变（与主动画并行，真实时间，不受 hit-stop 影响）
		l.scale = Vector3.ONE * 2.4
		var fl := l.create_tween().set_loops(4)
		fl.set_ignore_time_scale(true)
		fl.tween_property(l, "modulate", ArtStyle.sw("white"), 0.06)
		fl.tween_property(l, "modulate", ArtStyle.sw("yellow"), 0.06)
		l.outline_modulate = ArtStyle.sw("orange", 0.95)
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "position:y", l.position.y + 1.4, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.25)
	tw.parallel().tween_property(l, "outline_modulate:a", 0.0, 0.25)
	tw.tween_callback(l.queue_free)


## 命中火花（方向性）
static func spark(host: Node, pos: Vector3, dir: Vector3, heavy: bool, color := Color(1, 0.85, 0.5)) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 18 if heavy else 10
	p.lifetime = 0.35
	p.explosiveness = 1.0
	p.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.spread = 55.0
	p.initial_velocity_min = 5.0
	p.initial_velocity_max = 12.0 if heavy else 8.0
	p.gravity = Vector3(0, -12, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var q := QuadMesh.new()
	q.size = Vector2(0.08, 0.3)
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 4.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p.material_override = m
	host.add_child(p)
	p.global_position = pos
	p.emitting = true
	host.get_tree().create_timer(0.8, true, false, true).timeout.connect(p.queue_free)


## 地面预警圈（红 = 可闪避，金 = 不可闪避，必须离开范围）
static func warn_circle(host: Node, center: Vector3, radius: float, dur: float, unblockable: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.05
	cm.radial_segments = 48
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	var c := ArtStyle.sw("gold", 0.35) if unblockable else ArtStyle.sw("red", 0.3)
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = Color(c, 1.0)
	m.emission_energy_multiplier = 1.5
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = false
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(mi)
	mi.global_position = center + Vector3(0, 0.06, 0)
	mi.scale = Vector3(0.1, 1, 0.1)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE, dur).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(mi.queue_free)
	return mi


## 闪白：给目标所有网格叠一层白色 overlay 一小段时间
static func flash(n: Node, color := Color(1, 1, 1, 0.8), dur := 0.08) -> void:
	if not Settings.flashes:     # v14.1 无障碍：关闭闪白
		return
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var list := []
	for c in n.find_children("*", "GeometryInstance3D", true, false):
		if c is Label3D or c is Sprite3D or c is CPUParticles3D or c is GPUParticles3D:
			continue
		(c as GeometryInstance3D).material_overlay = m
		list.append(c)
	n.get_tree().create_timer(dur, true, false, true).timeout.connect(func():
		for c in list:
			if is_instance_valid(c):
				(c as GeometryInstance3D).material_overlay = null)
