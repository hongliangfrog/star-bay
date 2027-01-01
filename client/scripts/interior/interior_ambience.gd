extends Node
## 室内氛围（v24）：让房间随时间"活"起来。挂在 interior_manager 的室内根节点下，只在室内时运行。
##   · 窗光：窗玻璃颜色和亮度随游戏时间变化（白天明亮 / 黄昏橙 / 夜里暗蓝），雨天偏灰
##   · 白天光柱 + 浮尘：后墙窗户投下的斜光和漂浮的尘粒
##   · 夜晚：住宅的床头灯 / 落地灯自动亮，晚上电视亮起（屏幕闪烁）；室内主灯略暖
##   · 挂钟：指针显示游戏时间
##   · 吊扇转 / 霓虹闪 / 服务器指示灯闪 / 全息投影转 / 机械臂动 / 无人机悬停 / 鱼缸里的鱼游 / 音箱振动
##   · 常驻蒸汽：水壶、关东煮、茶水台每隔几秒冒一次热气
## 性能：所有更新 0.1 秒一次（挂钟 / 窗光）或按组逐帧轻量更新；分组查询只在 setup 时做一次。

const F := preload("res://scripts/interior/furniture.gd")

var root: Node3D
var kind := ""
var _clocks: Array = []
var _fans: Array = []
var _neons: Array = []
var _blinks: Array = []
var _holos: Array = []
var _robots: Array = []
var _bot_faces: Array = []
var _drones: Array = []
var _fish: Array = []
var _speakers: Array = []
var _screens: Array = []
var _nightlamps: Array = []
var _reactors: Array = []
var _steams: Array = []
var _windows: Array = []          # 窗玻璃材质（每个房间独立一份）
var _win_mat: StandardMaterial3D
var _beams: Node3D
var _slow_t := 0.0
var _steam_t := 0.0
var _t := 0.0
var _home := false


func setup(r: Node3D, k: String, w: float, d: float, h: float) -> void:
	root = r
	kind = k
	_home = k in ["apartment", "house", "villa", "eco_tower"]
	_clocks = _group(r, "interior_clock")
	_fans = _group(r, "interior_fan")
	_neons = _group(r, "interior_neon")
	_blinks = _group(r, "interior_blink")
	_holos = _group(r, "interior_holo")
	_robots = _group(r, "interior_robot")
	_bot_faces = _group(r, "interior_bot_face")
	_drones = _group(r, "interior_drone")
	_fish = _group(r, "interior_aquarium")
	_speakers = _group(r, "interior_speaker")
	_screens = _group(r, "interior_screen")
	_nightlamps = _group(r, "interior_nightlamp")
	_reactors = _group(r, "interior_reactor")
	_steams = _group(r, "interior_steam")
	_hook_windows(r)
	_build_beams(w, d, h)
	_slow_update()


static func _group(r: Node3D, g: String) -> Array:
	return r.get_tree().get_nodes_in_group(g).filter(func(n): return r.is_ancestor_of(n))


## 窗玻璃：furniture._window 用发光的 lamp_cool 材质；这里换成本房间独立的一份，便于按时间调色
func _hook_windows(r: Node3D) -> void:
	_win_mat = StandardMaterial3D.new()
	_win_mat.emission_enabled = true
	_win_mat.roughness = 0.2
	var sky := F.m(ArtStyle_sw("lamp_cool"), 0.2, 0.0, 1.2)
	for mi in r.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).material_override == sky:
			(mi as MeshInstance3D).material_override = _win_mat
			_windows.append(mi)


static func ArtStyle_sw(k: String) -> Color:
	return preload("res://scripts/core/art_style.gd").sw(k)


## 光柱：后墙窗户向房间内斜射的半透明体 + 浮尘粒子（白天可见）
func _build_beams(w: float, d: float, h: float) -> void:
	_beams = Node3D.new()
	_beams.name = "SunBeams"
	root.add_child(_beams)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.95, 0.8, 0.07)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var nwin := maxi(1, int(w / 5.0))
	for i in nwin:
		var x := -w / 2.0 + (i + 0.5) * w / nwin
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(minf(2.0, w / nwin * 0.55), 0.02, d * 0.55)
		b.mesh = bm
		b.material_override = m
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.position = Vector3(x, h * 0.35, -d / 2.0 + d * 0.28)
		b.rotation.x = -0.75
		_beams.add_child(b)
	var dust := CPUParticles3D.new()
	dust.amount = 40
	dust.lifetime = 8.0
	dust.preprocess = 8.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(w * 0.4, h * 0.3, d * 0.3)
	dust.gravity = Vector3(0, -0.01, 0)
	dust.initial_velocity_min = 0.02
	dust.initial_velocity_max = 0.08
	dust.direction = Vector3(0.3, 0.2, 0.1)
	dust.spread = 180.0
	var q := QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(1, 0.95, 0.8, 0.6)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = dm
	dust.mesh = q
	dust.position = Vector3(0, h * 0.45, -d * 0.1)
	_beams.add_child(dust)


func _process(delta: float) -> void:
	if root == null or not is_instance_valid(root):
		return
	_t += delta
	_slow_t -= delta
	if _slow_t <= 0.0:
		_slow_t = 0.1
		_slow_update()
	for f in _fans:
		if is_instance_valid(f):
			var bl = f.get_node_or_null("Blades")
			if bl:
				bl.rotation.y += delta * 5.0
	for n in _neons:
		if is_instance_valid(n):
			# 霓虹：偶尔闪一下（像接触不良）
			var on := not (fmod(_t * 0.7 + float(n.get_instance_id() % 13), 9.0) < 0.12)
			n.visible = on
	for s in _blinks:
		if is_instance_valid(s):
			var i := 0
			for c in s.get_children():
				if str(c.name).begins_with("Led"):
					c.visible = sin(_t * (3.0 + i * 0.7) + i) > -0.3
					i += 1
	for hl in _holos:
		if is_instance_valid(hl):
			var hn = hl.get_node_or_null("Holo")
			if hn:
				hn.rotation.y += delta * 0.8
				hn.scale = Vector3.ONE * (1.0 + sin(_t * 2.0) * 0.05)
	for r in _robots:
		if is_instance_valid(r):
			var a = r.get_node_or_null("Arm")
			if a:
				a.rotation.y = sin(_t * 0.8) * 1.2
				a.rotation.x = sin(_t * 1.3) * 0.3
	# v29：2056 人机共生机器人展品——呼吸灯（柔光屏"脸"明暗起伏）
	for b in _bot_faces:
		if is_instance_valid(b):
			var f = b.get_node_or_null("Face")
			if f and f.material_override:
				(f.material_override as StandardMaterial3D).emission_energy_multiplier = 1.0 + sin(_t * 1.6 + float(b.get_instance_id() % 7)) * 0.7
	for dn in _drones:
		if is_instance_valid(dn):
			var dr = dn.get_node_or_null("Drone")
			if dr:
				dr.position.y = 1.05 + 0.35 + sin(_t * 1.7) * 0.25
				dr.rotation.y += delta * 0.6
	for aq in _fish:
		if is_instance_valid(aq):
			var i2 := 0
			for c in aq.get_children():
				if str(c.name).begins_with("Fish"):
					c.position.x = sin(_t * (0.4 + i2 * 0.13) + i2 * 1.7) * 0.5
					c.rotation.y = PI / 2 if cos(_t * (0.4 + i2 * 0.13) + i2 * 1.7) > 0 else -PI / 2
					i2 += 1
	for sp in _speakers:
		if is_instance_valid(sp):
			for c in sp.get_children():
				if str(c.name).begins_with("Cone"):
					c.scale = Vector3.ONE * (1.0 + absf(sin(_t * 9.0)) * 0.06)
	for rc in _reactors:
		if is_instance_valid(rc):
			var core = rc.get_node_or_null("Core")
			if core:
				core.rotation.y += delta * 0.5
			for i3 in 3:
				var ring = rc.get_node_or_null("Ring%d" % i3)
				if ring:
					ring.position.y = 0.9 + i3 * 0.8 + sin(_t * 1.2 + i3) * 0.15
	# 常驻蒸汽：每 4 秒挑一个冒一次
	_steam_t -= delta
	if _steam_t <= 0.0 and not _steams.is_empty():
		_steam_t = 4.0
		var s: Node3D = _steams[randi() % _steams.size()]
		if is_instance_valid(s):
			_puff(s, s.get_meta("steam", Vector3(0, 0.3, 0)))


func _slow_update() -> void:
	var h := State.hour_f()
	# v26：窗景跟随时段
	load("res://scripts/interior/furniture.gd").set_window_time(h)
	# 挂钟
	var mins := fmod(h * 60.0, 60.0)
	for c in _clocks:
		if is_instance_valid(c):
			var hh = c.get_node_or_null("HourHand")
			var mh = c.get_node_or_null("MinHand")
			if hh:
				hh.rotation.z = -TAU * fmod(h, 12.0) / 12.0
			if mh:
				mh.rotation.z = -TAU * mins / 60.0
	# 窗光：白天 lamp_cool 亮；黄昏橙；夜里暗蓝
	var day := clampf(1.0 - absf(h - 13.0) / 7.0, 0.0, 1.0)             # 6 点 → 20 点
	var dusk := clampf(1.0 - absf(h - 18.3) / 1.4, 0.0, 1.0) + clampf(1.0 - absf(h - 6.3) / 1.0, 0.0, 1.0) * 0.6
	var rain := str(State.weather.get("kind", "sunny")) in ["rain", "storm", "snow", "fog"]
	var col := Color(0.12, 0.16, 0.3).lerp(Color(0.72, 0.86, 0.98), day).lerp(Color(1.0, 0.6, 0.35), clampf(dusk, 0.0, 0.8))
	if rain:
		col = col.lerp(Color(0.6, 0.64, 0.7), 0.5)
	if _win_mat:
		_win_mat.albedo_color = col
		_win_mat.emission = col
		_win_mat.emission_energy_multiplier = 0.25 + day * 1.3 + dusk * 0.5
	if _beams:
		_beams.visible = day > 0.35 and not rain
		for b in _beams.get_children():
			if b is MeshInstance3D:
				((b as MeshInstance3D).material_override as StandardMaterial3D).albedo_color = Color(1.0, 0.93 - dusk * 0.2, 0.78 - dusk * 0.3, 0.03 + day * 0.05)
	var night := h >= 19.0 or h < 6.5
	# 住宅：夜里床头灯亮；晚上 19~23 点电视亮
	for nl in _nightlamps:
		if is_instance_valid(nl):
			_lamp(nl, night and _home)
	var tv_on := _home and h >= 19.0 and h < 23.0 or kind in ["bar", "gym", "milk_tea", "news", "bank", "hospital", "clinic"]
	for sc in _screens:
		if is_instance_valid(sc):
			var s = sc.get_node_or_null("Screen")
			if s:
				var mat = (s as MeshInstance3D).material_override
				if mat is StandardMaterial3D:
					# 屏幕内容变化 → 颜色随机闪（像在播节目）
					var k := sin(_t * 0.7 + float(sc.get_instance_id() % 7)) * 0.5 + 0.5
					(mat as StandardMaterial3D).emission_energy_multiplier = (0.8 + k * 0.8) if tv_on else 0.05


func _lamp(n: Node3D, on: bool) -> void:
	var l = n.get_node_or_null("NightLight")
	if l == null and on:
		l = OmniLight3D.new()
		l.name = "NightLight"
		l.light_color = ArtStyle_sw("lamp_warm")
		l.light_energy = 1.2
		l.omni_range = 3.5
		l.position = Vector3(-0.1, 0.85, 0)
		n.add_child(l)
	if l:
		(l as Light3D).visible = on


func _puff(node: Node3D, at: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 10
	p.lifetime = 1.8
	p.explosiveness = 0.1
	p.direction = Vector3.UP
	p.spread = 10.0
	p.gravity = Vector3(0, 0.35, 0)
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.5
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.14)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 0.3)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.45))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	p.position = at
	node.add_child(p)
	p.emitting = true
	get_tree().create_timer(2.6).timeout.connect(p.queue_free)


