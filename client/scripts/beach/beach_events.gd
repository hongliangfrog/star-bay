extends Node3D
## v28 海滨事件调度：
##  V1 🐋 座头鲸跃身击浪：每游戏日 1~2 次（白天随机时刻），远海整条鲸跃出 → 巨大水花 + 涟漪环
##  V2 🌅 日落 / 日出驻足：18:00~19:00、5:30~6:30 沙滩上的人转身面向海面；玩家在城里时提示"去海边看日落"
##  V3 🌩 风暴预警：暴雨天救生塔旗子变红并狂摆、提示游艇靠岸（驾驶中则强制减速并提示）
##  V4 🎆 周末海上烟花：周六 21:00 起 3 分钟
##  V5 🚨 救援小剧场：白天小概率——浅水区有人扑腾 → 救生员跑下塔游过去 → 拖回岸边
##  V6 ✨ 夜光海：每晚晴天 25% 概率开启（beach.bioluminescent）
##  🔥 篝火晚会（19~23 点，晴天）：篝火（火焰粒子 + 暖光）+ 围坐的 NPC + 吉他音符粒子；E 加入围坐

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Character := preload("res://scripts/world/character.gd")

var beach: Node3D
var rng := RandomNumberGenerator.new()
var _day := -1
var _breach_hours: Array = []
var _breach: Dictionary = {}
var _fire: Node3D
var _fire_light: OmniLight3D
var _fire_parts: CPUParticles3D
var _notes: CPUParticles3D
var _circle: Array = []
var _fire_pos := Vector3.ZERO
var _firework_t := -1.0
var _fw_day := -1
var _fw_pool: Array = []
var _rescue: Dictionary = {}
var _sunset_hint_day := -1
var _storm_warned := false
var _ring: MeshInstance3D
var _ring_t := 99.0
var _sit_label: Label3D
var _player_sitting := false


func setup(b: Node3D, _q: int) -> void:
	beach = b
	rng.randomize()
	_fire_pos = Vector3(float(beach.SAND_X0) + 14.0, 0.12, 100.0)
	_build_bonfire()
	_build_breach_whale()
	for i in 5:
		var fw := CPUParticles3D.new()
		fw.emitting = false
		fw.one_shot = true
		fw.amount = 90
		fw.lifetime = 1.8
		fw.explosiveness = 1.0
		fw.spread = 180.0
		fw.initial_velocity_min = 10.0
		fw.initial_velocity_max = 14.0
		fw.gravity = Vector3(0, -5, 0)
		fw.damping_min = 2.0
		fw.damping_max = 3.0
		var q := QuadMesh.new()
		q.size = Vector2(0.4, 0.4)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.vertex_color_use_as_albedo = true
		m.emission_enabled = true
		m.emission_energy_multiplier = 3.0
		q.material = m
		fw.mesh = q
		add_child(fw)
		_fw_pool.append(fw)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 4
	_ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(1, 1, 1, 0.6)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring.material_override = rm
	_ring.visible = false
	add_child(_ring)
	_sit_label = Label3D.new()
	_sit_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sit_label.no_depth_test = true
	_sit_label.font_size = 36
	_sit_label.pixel_size = 0.007
	_sit_label.outline_size = 10
	_sit_label.modulate = ArtStyle.sw("gold")
	_sit_label.visible = false
	add_child(_sit_label)


# ================================================================ 篝火 ====
func _build_bonfire() -> void:
	_fire = Node3D.new()
	_fire.name = "Bonfire"
	add_child(_fire)
	_fire.global_position = _fire_pos
	var wood := StandardMaterial3D.new()
	wood.albedo_color = ArtStyle.sw("wood_dark")
	for k in 6:
		var a := TAU * k / 6.0
		var lg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.08
		cm.bottom_radius = 0.1
		cm.height = 1.1
		lg.mesh = cm
		lg.material_override = wood
		lg.position = Vector3(cos(a) * 0.2, 0.35, sin(a) * 0.2)
		lg.rotation = Vector3(sin(a) * 0.6, 0, -cos(a) * 0.6)
		_fire.add_child(lg)
	# 石圈
	var stone := StandardMaterial3D.new()
	stone.albedo_color = ArtStyle.sw("stone_dark")
	for k in 10:
		var a := TAU * k / 10.0
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.16
		sm.height = 0.24
		s.mesh = sm
		s.material_override = stone
		s.position = Vector3(cos(a) * 0.7, 0.08, sin(a) * 0.7)
		_fire.add_child(s)
	_fire_parts = CPUParticles3D.new()
	_fire_parts.amount = 60
	_fire_parts.lifetime = 0.9
	_fire_parts.direction = Vector3(0, 1, 0)
	_fire_parts.spread = 18.0
	_fire_parts.initial_velocity_min = 1.2
	_fire_parts.initial_velocity_max = 2.4
	_fire_parts.gravity = Vector3(0, 1.5, 0)
	_fire_parts.scale_amount_min = 0.5
	_fire_parts.scale_amount_max = 1.1
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 0.9, 0.5, 1), Color(1.0, 0.45, 0.1, 0.9), Color(0.3, 0.1, 0.05, 0)])
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	_fire_parts.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.45)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.vertex_color_use_as_albedo = true
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	q.material = fm
	_fire_parts.mesh = q
	_fire_parts.position = Vector3(0, 0.4, 0)
	_fire_parts.emitting = false
	_fire.add_child(_fire_parts)
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1.0, 0.6, 0.3)
	_fire_light.omni_range = 11.0
	_fire_light.light_energy = 0.0
	_fire_light.shadow_enabled = false
	_fire_light.position = Vector3(0, 1.2, 0)
	_fire.add_child(_fire_light)
	# 吉他音符
	_notes = CPUParticles3D.new()
	_notes.amount = 8
	_notes.lifetime = 2.5
	_notes.direction = Vector3(0, 1, 0)
	_notes.spread = 25.0
	_notes.initial_velocity_min = 0.5
	_notes.initial_velocity_max = 0.9
	_notes.gravity = Vector3.ZERO
	var nq := QuadMesh.new()
	nq.size = Vector2(0.18, 0.18)
	var nm := StandardMaterial3D.new()
	nm.albedo_color = ArtStyle.sw("gold")
	nm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	nm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	nq.material = nm
	_notes.mesh = nq
	_notes.position = Vector3(1.6, 1.4, 0)
	_notes.emitting = false
	_fire.add_child(_notes)
	# 围坐的人（6 个，面朝篝火；1 个弹吉他）
	for k in 6:
		var a := TAU * k / 6.0 + 0.3
		var c := Character.new()
		_fire.add_child(c)
		c.setup({"id": "fire_%d" % k, "name": "", "pos": [0, 0], "anim": "sit", "visible": true, "alive": true},
			{"top": ["#e84a5f", "#2a9d8f", "#f4a261", "#3a86ff", "#ffbe0b", "#8338ec"][k], "skin": ["#f1c9a5", "#e0ac84", "#c68a62"][k % 3],
			"hair": ["#2b1b12", "#5a3825", "#1a1a1a"][k % 3], "bottom": "#264653"})
		c.set_show_name(false)
		c.position = Vector3(cos(a) * 2.0, 0, sin(a) * 2.0)
		c.rotation.y = atan2(-cos(a), -sin(a))
		c.set_local_anim("sit" if k != 0 else "work")
		c.visible = false
		_circle.append(c)
	_notes.position = (_circle[0] as Node3D).position + Vector3(0, 1.4, 0)


func _tick_bonfire(delta: float, hour: float, raining: bool) -> void:
	var on := hour >= 19.0 and hour < 23.0 and not raining
	_fire_parts.emitting = on
	_notes.emitting = on
	var t := Time.get_ticks_msec() / 1000.0
	_fire_light.light_energy = lerpf(_fire_light.light_energy, (2.2 + sin(t * 13.0) * 0.3 + sin(t * 7.3) * 0.2) if on else 0.0, clampf(delta * 3.0, 0, 1))
	_fire_light.visible = _fire_light.light_energy > 0.05
	for i in _circle.size():
		var c: Node3D = _circle[i]
		c.visible = on
		if on and rng.randf() < delta * 0.1 and i != 0:
			c.set_local_anim(["sit", "talk", "cheer", "drink"][rng.randi() % 4])
	if on:
		beach.register_log("bonfire", "🔥 海滩篝火晚会")
	# 玩家围坐提示
	var pp: Vector3 = beach.player_position()
	_sit_label.visible = on and pp != Vector3.INF and pp.distance_to(_fire_pos) < 4.0
	if _sit_label.visible:
		_sit_label.text = "🔥 E 起身" if _player_sitting else "🔥 篝火晚会（E 围坐）"
		_sit_label.global_position = _fire_pos + Vector3(0, 2.4, 0)


func interact(p: Node3D) -> bool:
	if not _sit_label.visible:
		return false
	_player_sitting = not _player_sitting
	if _player_sitting:
		var dir := (p.global_position - _fire_pos)
		dir.y = 0
		p.global_position = _fire_pos + dir.normalized() * 2.0 + Vector3(0, 0.3, 0)
		if p.get("avatar"):
			p.avatar.rotation.y = atan2(-dir.x, -dir.z)
			p.avatar.set_local_anim("sit")
		p.set_meta("seated", true)
		p.set_meta("anim_lock", "sit")
		State.toast.emit("🔥 你在篝火旁坐下，有人递来一串烤棉花糖", "ok")
		TownClient.send({"type": "progress_ping", "what": "beach_bonfire"})
	else:
		p.set_meta("seated", false)
		p.set_meta("anim_lock", "")
		if p.get("avatar"):
			p.avatar.set_local_anim("idle")
	return true


# ================================================================ 座头鲸跃身 ====
func _build_breach_whale() -> void:
	var n := Node3D.new()
	n.name = "BreachWhale"
	add_child(n)
	var body := StandardMaterial3D.new()
	body.albedo_color = ArtStyle.sw("slate").darkened(0.35)
	var belly := StandardMaterial3D.new()
	belly.albedo_color = ArtStyle.sw("mist")
	for part in [[2.6, Vector3(0, 0, 0), Vector3(1, 0.9, 3.0), body], [2.2, Vector3(0, -0.6, 0.5), Vector3(0.9, 0.5, 2.6), belly]]:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = float(part[0])
		sm.height = float(part[0]) * 2.0
		sm.radial_segments = 14
		sm.rings = 7
		mi.mesh = sm
		mi.material_override = part[3]
		mi.position = part[1]
		mi.scale = part[2]
		n.add_child(mi)
	# 长胸鳍（座头鲸标志）
	for s in [-1, 1]:
		var f := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(4.5, 0.2, 1.1)
		f.mesh = bm
		f.material_override = belly
		f.position = Vector3(s * 3.8, -0.4, 2.5)
		f.rotation = Vector3(0, s * 0.3, s * -0.5)
		n.add_child(f)
	n.visible = false
	_breach = {"node": n, "t": -1.0, "pos": Vector3.ZERO}


func _start_breach() -> void:
	var p := Vector3(float(beach.shore_x) + rng.randf_range(90, 220), -8.0, rng.randf_range(-120, 120))
	var pp: Vector3 = beach.player_position()
	if pp != Vector3.INF:
		p.z = clampf(pp.z + rng.randf_range(-60, 60), -180, 180)
	_breach["pos"] = p
	_breach["t"] = 0.0
	(_breach["node"] as Node3D).visible = true


func _tick_breach(delta: float) -> void:
	var t: float = _breach["t"]
	if t < 0.0:
		return
	t += delta
	_breach["t"] = t
	var n: Node3D = _breach["node"]
	var p: Vector3 = _breach["pos"]
	# 0~1.2 秒冲出水面（竖直）→ 1.2~2.6 秒在空中侧翻 → 2.6 秒砸回水面
	var y := 0.0
	var roll := 0.0
	var pitch := -1.35
	if t < 1.2:
		y = lerpf(-8.0, 6.0, t / 1.2)
	elif t < 2.6:
		var k := (t - 1.2) / 1.4
		y = 6.0 + sin(k * PI) * 2.0 - k * 6.0
		roll = k * 1.6
		pitch = lerpf(-1.35, -0.3, k)
	else:
		y = lerpf(0.0, -9.0, clampf((t - 2.6) / 1.5, 0, 1))
		roll = 1.6
		pitch = -0.1
	n.global_position = Vector3(p.x, y, p.z)
	n.rotation = Vector3(pitch, 0.6, roll)
	if t > 0.9 and not bool(_breach.get("s1", false)):
		_breach["s1"] = true
		beach.splash(Vector3(p.x, 0.2, p.z), 2.0)
	if t > 2.6 and not bool(_breach.get("s2", false)):
		_breach["s2"] = true
		for k in 3:
			beach.splash(Vector3(p.x + rng.randf_range(-3, 3), 0.2, p.z + rng.randf_range(-3, 3)), 2.5)
		beach.sfx_at("hit", p, 1.0)
		_ring.global_position = Vector3(p.x, 0.15, p.z)
		_ring_t = 0.0
		_ring.visible = true
		var pp: Vector3 = beach.player_position()
		var by: Vector3 = beach.boat_position()
		if (pp != Vector3.INF and pp.distance_to(p) < 260.0) or (by != Vector3.INF and by.distance_to(p) < 260.0):
			beach.register_log("breach", "🐋 座头鲸跃身击浪", true)
			State.toast.emit("🐋 哇——一头座头鲸跃出了海面！", "ok")
	if t > 4.2:
		_breach["t"] = -1.0
		_breach["s1"] = false
		_breach["s2"] = false
		n.visible = false


# ================================================================ 烟花 / 救援 / 日落 / 风暴 ====
func _tick_fireworks(delta: float, hour: float, weekday: int) -> void:
	# 周六（weekday 5）21:00 后开始一次（每天最多一场），持续 3 分钟真实时间
	var on := weekday == 5 and hour >= 21.0 and hour < 23.0 and str(State.weather.get("kind", "")) not in ["rain", "storm"]
	if on and _firework_t < 0.0 and _fw_day != _day:
		_fw_day = _day
		_firework_t = 0.0
		State.toast.emit("🎆 周末海上烟花开始了！", "info")
	if _firework_t < 0.0:
		return
	_firework_t += delta
	if rng.randf() < delta * 2.2:
		var fw: CPUParticles3D = _fw_pool[rng.randi() % _fw_pool.size()]
		fw.global_position = Vector3(float(beach.shore_x) + rng.randf_range(60, 120), rng.randf_range(35, 55), rng.randf_range(-60, 60))
		fw.color = Color.from_hsv(rng.randf(), 0.7, 1.0)
		fw.restart()
		beach.sfx_at("hit", fw.global_position, 0.3)
	if _firework_t > 180.0:
		_firework_t = -1.0
		beach.register_log("fireworks", "🎆 海上烟花")


func _tick_rescue(delta: float, hour: float) -> void:
	var bl = beach.beach_life
	if _rescue.is_empty():
		if hour >= 10.0 and hour < 17.0 and rng.randf() < delta * 0.004 and bl:
			# 找到救生员
			var guard: Node3D = null
			for n in bl.get("npcs"):
				if str(n["role"]) == "lifeguard":
					guard = n["node"]
			if guard == null:
				return
			var swimmer := Character.new()
			add_child(swimmer)
			swimmer.setup({"id": "swimmer", "name": "", "pos": [0, 0], "anim": "cheer", "visible": true, "alive": true}, {"top": "#ff006e", "hair": "#2b1b12"})
			swimmer.set_show_name(false)
			var sp := Vector3(float(beach.shore_x) + 9.0, -0.6, guard.global_position.z + rng.randf_range(-12, 12))
			swimmer.global_position = sp
			swimmer.set_local_anim("cheer")
			swimmer._set_bubble("救命！抽筋了！", State.game_t + 6.0, "say")
			_rescue = {"swimmer": swimmer, "guard": guard, "home": guard.global_position, "state": "call", "t": 0.0, "pos": sp}
		return
	var sw: Node3D = _rescue["swimmer"]
	var g: Node3D = _rescue["guard"]
	_rescue["t"] = float(_rescue["t"]) + delta
	var st := str(_rescue["state"])
	sw.global_position.y = beach.wave_height(sw.global_position.x, sw.global_position.z) - 0.8
	match st:
		"call":
			if float(_rescue["t"]) > 1.5:
				_rescue["state"] = "run"
				g._set_bubble("别慌！我来了！", State.game_t + 4.0, "say")
		"run":
			var tgt := sw.global_position + Vector3(-0.8, 0, 0)
			var d := tgt - g.global_position
			d.y = 0
			g.global_position += d.normalized() * minf(d.length(), 6.0 * delta)
			g.global_position.y = maxf(0.2, beach.wave_height(g.global_position.x, g.global_position.z) - 0.8) if g.global_position.x > float(beach.shore_x) else 0.2
			g.rotation.y = atan2(d.x, d.z)
			g.set_local_anim("jog")
			if d.length() < 1.0:
				_rescue["state"] = "tow"
		"tow":
			var shore := Vector3(float(beach.shore_x) - 3.0, 0.2, sw.global_position.z)
			var d2 := shore - g.global_position
			d2.y = 0
			g.global_position += d2.normalized() * 2.5 * delta
			g.rotation.y = atan2(d2.x, d2.z)
			sw.global_position = g.global_position + Vector3(1.0, 0, 0)
			sw.set_local_anim("sleep")
			if d2.length() < 0.8:
				_rescue["state"] = "done"
				_rescue["t"] = 0.0
				sw.global_position = shore + Vector3(0.8, 0, 0)
				sw.set_local_anim("sit")
				sw._set_bubble("谢谢你……", State.game_t + 4.0, "say")
				var pp: Vector3 = beach.player_position()
				if pp != Vector3.INF and pp.distance_to(shore) < 60.0:
					beach.register_log("rescue", "🚨 目击救生员救人")
					State.toast.emit("🛟 救生员把抽筋的游客救上了岸", "ok")
		"done":
			if float(_rescue["t"]) > 8.0:
				g.global_position = _rescue["home"]
				g.set_local_anim("sit")
				sw.queue_free()
				_rescue = {}


func _tick_sunset(hour: float) -> void:
	var golden := (hour >= 18.0 and hour < 19.0) or (hour >= 5.5 and hour < 6.5)
	var bl = beach.beach_life
	if golden and bl:
		for w in bl.get("walkers"):
			var c: Node3D = w["node"]
			if int(Time.get_ticks_msec() / 1000 + int(c.global_position.z)) % 20 < 6:
				c.rotation.y = PI / 2          # 面朝海（+X）
		var pp: Vector3 = beach.player_position()
		if pp != Vector3.INF and pp.x > float(beach.WALK_X) - 5.0 and hour >= 18.0:
			beach.register_log("sunset", "🌅 海上日落")
	var d := int(State.time.get("day", 0)) if State.time.has("day") else int(State.game_t / 1440.0)
	if hour >= 17.6 and hour < 17.7 and _sunset_hint_day != d:
		_sunset_hint_day = d
		var pp2: Vector3 = beach.player_position()
		if pp2 != Vector3.INF and pp2.x < float(beach.WALK_X) - 40.0:
			State.toast.emit("🌅 快到日落了——去东边的星湾海岸看海上落日吧", "info")


func _tick_storm(delta: float) -> void:
	var storm := str(State.weather.get("kind", "")) == "storm"
	var flag = beach.get_node_or_null("Facilities/LifeFlag")
	if flag:
		(flag as Node3D).rotation.y = sin(Time.get_ticks_msec() / 1000.0 * (9.0 if storm else 2.0)) * (0.8 if storm else 0.2)
	if storm and not _storm_warned:
		_storm_warned = true
		State.toast.emit("🌩 风暴预警：海滩临时关闭，游艇请尽快靠岸！", "error")
	elif not storm:
		_storm_warned = false
	if storm and beach.driving_yacht():
		var y = beach.yacht
		y.speed = move_toward(float(y.speed), minf(float(y.speed), 7.0), 6.0 * delta)


# ================================================================ 每帧 ====
func tick(delta: float, night: float) -> void:
	var hour := State.hour_f()
	var raining := str(State.weather.get("kind", "")) in ["rain", "storm"]
	var day := int(State.game_t / 1440.0)
	if day != _day:
		_day = day
		_breach_hours = []
		for i in rng.randi_range(1, 2):
			_breach_hours.append(rng.randf_range(8.0, 17.5))
		# V6 夜光海：每晚 25%
		beach.bioluminescent = rng.randf() < 0.25
	for h in _breach_hours.duplicate():
		if hour >= float(h) and float(_breach["t"]) < 0.0:
			_breach_hours.erase(h)
			if not raining:
				_start_breach()
	_tick_breach(delta)
	_tick_bonfire(delta, hour, raining)
	_tick_fireworks(delta, hour, day % 7)
	_tick_rescue(delta, hour)
	_tick_sunset(hour)
	_tick_storm(delta)
	if beach.bioluminescent and night > 0.5 and not raining:
		beach.register_log("biolum", "✨ 夜光海", true)
	# 击浪涟漪扩散
	if _ring.visible:
		_ring_t += delta
		var s := 1.0 + _ring_t * 9.0
		_ring.scale = Vector3(s, 1, s)
		((_ring.material_override) as StandardMaterial3D).albedo_color.a = clampf(0.6 - _ring_t * 0.15, 0, 1)
		if _ring_t > 4.0:
			_ring.visible = false
