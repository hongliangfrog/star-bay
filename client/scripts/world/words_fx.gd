extends Node3D
## 话语即行动的 3D 反馈（v12）：
##   words_relay   传话：两位居民之间飞过一道发光弧线（💬 光点 + 拖尾），落地时目标头顶冒出"💬"
##   words_solved  心结解开：NPC 头顶金色光环 + 粒子
##   words_promise 约定兑现 / 爽约：头顶浮字（🤝 / 💧）
##   words_gift    送礼：最爱 → 爱心粒子；讨厌 → 小乌云
##   recall        记得你：头顶"💭 TA 记得……"

var main: Node3D


func setup(m: Node3D) -> void:
	main = m
	State.server_msg.connect(_on_msg)


func _char(id: String) -> Node3D:
	if main == null or not main.chars.has(id):
		return null
	var c: Node3D = main.chars[id]
	return c if is_instance_valid(c) and c.visible else null


func _head(id: String) -> Vector3:
	var c := _char(id)
	return c.global_position + Vector3(0, 2.1, 0) if c else Vector3.INF


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"words_relay":
			_relay(str(m.get("from", "")), str(m.get("to", "")))
		"words_solved":
			var p := _head(str(m.get("npc", "")))
			if p != Vector3.INF:
				Juice.level_ring(p - Vector3(0, 2.0, 0), ArtStyle.sw("gold"))
				Juice.float_text(p + Vector3(0, 0.4, 0), "✨ 心结解开", ArtStyle.sw("gold"), 56)
		"words_promise":
			var p2 := _head(str(m.get("npc", "")))
			if p2 != Vector3.INF:
				var kept := str(m.get("status", "")) == "kept"
				Juice.float_text(p2, "🤝 说到做到" if kept else "💧 失约了", ArtStyle.sw("mint") if kept else ArtStyle.sw("sky"), 48)
			if str(m.get("status", "")) == "broken":
				State.toast.emit("💧 %s等了你很久……（%s）" % [str(m.get("name", "")), str(m.get("what", ""))], "error")
			else:
				State.toast.emit("🤝 你和%s的约定兑现了" % str(m.get("name", "")), "ok")
		"words_gift":
			var p3 := _head(str(m.get("npc", "")))
			if p3 != Vector3.INF:
				if str(m.get("taste", "")) == "love":
					Juice.hearts(p3)
					Juice.float_text(p3 + Vector3(0, 0.5, 0), "最喜欢！", ArtStyle.sw("pink"), 56)
				else:
					Juice.float_text(p3, "☁ 不太喜欢", ArtStyle.sw("silver"), 44)


const ArtStyle := preload("res://scripts/core/art_style.gd")


## 传话光弧：从 A 头顶飞到 B 头顶（抛物线，0.9 秒），不在视野内时只提示
func _relay(a: String, b: String) -> void:
	var pa := _head(a)
	var pb := _head(b)
	if pa == Vector3.INF or pb == Vector3.INF:
		return
	var orb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	orb.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = ArtStyle.sw("lamp_cool")
	mat.emission_enabled = true
	mat.emission = ArtStyle.sw("lamp_cool")
	mat.emission_energy_multiplier = 4.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	orb.material_override = mat
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(orb)
	orb.global_position = pa
	var trail := CPUParticles3D.new()
	trail.amount = 24
	trail.lifetime = 0.5
	trail.local_coords = false
	trail.gravity = Vector3.ZERO
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.2
	trail.scale_amount_min = 0.5
	trail.scale_amount_max = 0.9
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.14)
	trail.mesh = q
	var tm := StandardMaterial3D.new()
	tm.albedo_color = ArtStyle.sw("lamp_cool", 0.7)
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	tm.vertex_color_use_as_albedo = true
	trail.material_override = tm
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.9))
	g.set_color(1, Color(1, 1, 1, 0))
	trail.color_ramp = g
	orb.add_child(trail)
	var dist := pa.distance_to(pb)
	var hgt := clampf(dist * 0.35, 1.0, 12.0)
	var dur := clampf(0.5 + dist / 40.0, 0.6, 1.6)
	var tw := create_tween()
	tw.tween_method(func(t: float):
		if is_instance_valid(orb):
			var pos := pa.lerp(pb, t)
			pos.y += sin(t * PI) * hgt
			orb.global_position = pos, 0.0, 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		Juice.float_text(pb + Vector3(0, 0.3, 0), "💬", ArtStyle.sw("lamp_cool"), 64)
		Juice.sparkle(pb, ArtStyle.sw("lamp_cool"))
		orb.queue_free())
