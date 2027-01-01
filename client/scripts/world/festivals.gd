extends Node3D
## v32 城市节庆：按游戏日轮换 4 种节庆（灯笼夜 / 花节 / 周末集市 / 星湾烟火），装饰只在当天出现。
## 纯客户端表现；集市摊位 E 光顾只发 progress_ping（不扣钱，经济守恒）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Character := preload("res://scripts/world/character.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")

const FESTS := [
	{"id": "lantern", "name": "🏮 灯笼夜", "tip": "主干道挂满了灯笼，天黑后会亮起来"},
	{"id": "flower", "name": "🌸 花节", "tip": "花瓣从天上飘下来，广场上有花车"},
	{"id": "market", "name": "🎪 周末集市", "tip": "中心广场摆满了小摊，去逛逛吧（E 光顾）"},
	{"id": "fireworks", "name": "🎆 星湾烟火", "tip": "今晚 20:00~23:00 城市上空有烟花秀"},
]

var main: Node
var today := ""
var _day := -1
var _root: Node3D
var _lantern_mats: Array = []
var _lanterns: Array = []           # 摆动的灯笼节点
var _lantern_on := -1               # 上次写进材质的亮灭（-1 = 还没写）
var _sway_frame := 0
var _petals: GPUParticles3D
var _fw_pool: Array = []
var _stalls: Array = []             # [{pos, name, owner}]
var _label: Label3D
var _rng := RandomNumberGenerator.new()
var _plaza := Vector3(-40, 0, -40)


func setup(m: Node) -> void:
	main = m
	name = "Festivals"
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 36
	_label.pixel_size = 0.007
	_label.outline_size = 10
	_label.modulate = ArtStyle.sw("gold")
	_label.visible = false
	add_child(_label)


func _plaza_center() -> Vector3:
	for b in State.buildings.values():
		if str(b.get("kind", "")) == "plaza":
			return Vector3(float(b["x"]), 0, float(b["z"]))
	return _plaza


func _m(c: Color, r := 0.6, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


# ================================================================ 调度 ====
func _rebuild(day: int) -> void:
	_day = day
	if _root:
		_root.queue_free()
	_root = Node3D.new()
	_root.name = "FestivalDecor"
	add_child(_root)
	_lantern_mats.clear()
	_lanterns.clear()
	_lantern_on = -1
	_fw_pool.clear()
	_stalls.clear()
	_petals = null
	_rng.seed = day * 7919 + 13
	_plaza = _plaza_center()
	var f: Dictionary = FESTS[posmod(day, FESTS.size())]
	today = str(f["id"])
	match today:
		"lantern":
			_build_lanterns()
		"flower":
			_build_flowers()
		"market":
			_build_market()
		"fireworks":
			_build_fireworks()
	State.toast.emit("今日节庆：%s · %s" % [str(f["name"]), str(f["tip"])], "info")


func _main_roads() -> Array:
	var out: Array = []
	var roads: Dictionary = State.map.get("roads", {})
	for rv in roads.get("vertical", []):
		if str(rv.get("name", "")) != "":
			out.append({"axis": "z", "c": float(rv["x"]), "w": float(rv["width"]), "span": rv["span"]})
	for rh in roads.get("horizontal", []):
		if str(rh.get("name", "")) != "":
			out.append({"axis": "x", "c": float(rh["z"]), "w": float(rh["width"]), "span": rh["span"]})
	return out


# ---------------------------------------------------------------- 灯笼夜 ----
func _lantern(parent: Node3D, pos: Vector3, s := 1.0) -> void:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	# v35：Blender 精修灯笼（存在时优先；挂点在顶部 → 向下偏移一个灯身高度）
	var mdl := ModelCache.make("props_v35", "lantern", ArtStyle.sw("signal_red"))
	if mdl:
		mdl.scale = Vector3.ONE * s
		mdl.position.y = -1.0 * s
		n.add_child(mdl)
		for gm in mdl.get_meta("glow_mats", []):
			_lantern_mats.append(gm)
		_lanterns.append(n)
		return
	var lm := _m(ArtStyle.sw("signal_red"), 0.6, 0.2)
	_lantern_mats.append(lm)
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35 * s
	sm.height = 0.6 * s
	sm.radial_segments = 12
	sm.rings = 6
	body.mesh = sm
	body.material_override = lm
	body.position.y = -0.4 * s
	n.add_child(body)
	var gold := _m(ArtStyle.sw("gold"), 0.4)
	_box(n, Vector3(0.3, 0.06, 0.3) * s, Vector3(0, -0.08 * s, 0), gold)
	_box(n, Vector3(0.3, 0.06, 0.3) * s, Vector3(0, -0.72 * s, 0), gold)
	_box(n, Vector3(0.03, 0.3, 0.03) * s, Vector3(0, -0.9 * s, 0), _m(ArtStyle.sw("gold"), 0.6))    # 流苏
	_lanterns.append(n)


func _build_lanterns() -> void:
	for r in _main_roads():
		var span: Array = r["span"]
		var t := float(span[0]) + 8.0
		while t < float(span[1]) - 8.0:
			for side in [-1, 1]:
				var off: float = float(r["c"]) + side * (float(r["w"]) / 2 + 2.2)
				var p := Vector3(off, 5.2, t) if r["axis"] == "z" else Vector3(t, 5.2, off)
				_lantern(_root, p, 1.0)
			t += 8.0
	# 广场中央大灯笼 + 四角挂灯
	_lantern(_root, _plaza + Vector3(0, 9.0, 0), 3.0)
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4
		_lantern(_root, _plaza + Vector3(cos(a) * 14.0, 6.0, sin(a) * 14.0), 1.6)


# ---------------------------------------------------------------- 花节 ----
func _build_flowers() -> void:
	_petals = GPUParticles3D.new()
	_petals.amount = [80, 180, 300][clampi(Settings.quality, 0, 2)]
	_petals.lifetime = 9.0
	_petals.preprocess = 9.0
	_petals.visibility_aabb = AABB(Vector3(-60, -25, -60), Vector3(120, 40, 120))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(50, 1, 50)
	pm.direction = Vector3(0.5, -1, 0.2)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 1.0
	pm.gravity = Vector3(0.3, -0.6, 0.1)
	pm.angular_velocity_min = -200.0
	pm.angular_velocity_max = 200.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.0
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([Color(1.0, 0.75, 0.85), Color(1.0, 0.85, 0.9), Color(0.98, 0.65, 0.78)])
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	_petals.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.09)
	var qm := StandardMaterial3D.new()
	qm.vertex_color_use_as_albedo = true
	qm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.roughness = 0.8
	q.material = qm
	_petals.draw_pass_1 = q
	_root.add_child(_petals)
	# 广场花车：花坛拱门 + 四周花球
	var arch := Node3D.new()
	arch.position = _plaza + Vector3(0, 0, 10)
	_root.add_child(arch)
	var green := _m(ArtStyle.sw("leaf"), 0.9)
	var cols := [ArtStyle.sw("pink"), ArtStyle.sw("yellow"), ArtStyle.sw("coral"), ArtStyle.sw("lavender"), ArtStyle.sw("white")]
	var arch_mdl := ModelCache.make("props_v35", "flower_arch")
	if arch_mdl:
		arch.add_child(arch_mdl)
	for i in (0 if arch_mdl else 13):
		var a := PI * i / 12.0
		var p := Vector3(cos(a) * 4.0, sin(a) * 4.0 + 0.3, 0)
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.55
		sm.height = 1.1
		sm.radial_segments = 10
		sm.rings = 5
		s.mesh = sm
		s.material_override = _m(cols[i % cols.size()], 0.9) if i % 2 == 0 else green
		s.position = p
		arch.add_child(s)
	var lbl := Label3D.new()
	lbl.text = "🌸 星湾花节 🌸"
	lbl.font_size = 96
	lbl.pixel_size = 0.014
	lbl.outline_size = 12
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(0, 5.2, 0)
	arch.add_child(lbl)
	# 主干道花箱
	for r in _main_roads():
		var span: Array = r["span"]
		var t := float(span[0]) + 12.0
		while t < float(span[1]) - 12.0:
			var off: float = float(r["c"]) + (float(r["w"]) / 2 + 1.6)
			var p2 := Vector3(off, 0.2, t) if r["axis"] == "z" else Vector3(t, 0.2, off)
			_box(_root, Vector3(1.2, 0.5, 0.6), p2 + Vector3(0, 0.25, 0), _m(ArtStyle.sw("wood"), 0.8))
			for k in 3:
				var fl := MeshInstance3D.new()
				var fs := SphereMesh.new()
				fs.radius = 0.2
				fs.height = 0.4
				fl.mesh = fs
				fl.material_override = _m(cols[(k + int(t)) % cols.size()], 0.9)
				fl.position = p2 + Vector3(-0.35 + k * 0.35, 0.65, 0)
				_root.add_child(fl)
			t += 16.0


# ---------------------------------------------------------------- 集市 ----
func _build_market() -> void:
	var kinds := [["🍡 糖葫芦", "coral"], ["🧁 手工甜点", "pink"], ["🌽 烤玉米", "amber"], ["🎈 气球", "sky"],
		["🧣 手作围巾", "lavender"], ["🍵 茶饮", "mint"], ["📚 旧书摊", "wood"], ["🪴 多肉植物", "leaf"]]
	for i in kinds.size():
		var a := TAU * i / kinds.size()
		var p := _plaza + Vector3(cos(a) * 16.0, 0.2, sin(a) * 16.0)
		var st := Node3D.new()
		st.position = p
		st.rotation.y = -a - PI / 2          # 摊面朝向广场中心
		_root.add_child(st)
		var col := ArtStyle.sw(str(kinds[i][1]))
		# v35：Blender 精修摊位（存在时替代程序化摊架）
		var mdl := ModelCache.make("props_v35", "market_stall")
		if mdl:
			st.add_child(mdl)
		else:
			_box(st, Vector3(2.4, 0.9, 1.2), Vector3(0, 0.45, 0), _m(ArtStyle.sw("wood_light"), 0.8))
			for s in 6:
				_box(st, Vector3(0.44, 0.06, 1.7), Vector3(-1.1 + s * 0.44, 2.4, 0), _m(col if s % 2 == 0 else ArtStyle.sw("white"), 0.8)).rotation.x = 0.15
			for sx in [-1.1, 1.1]:
				_box(st, Vector3(0.07, 2.4, 0.07), Vector3(sx, 1.2, -0.5), _m(ArtStyle.sw("wood_dark"), 0.8))
				_box(st, Vector3(0.07, 2.4, 0.07), Vector3(sx, 1.2, 0.5), _m(ArtStyle.sw("wood_dark"), 0.8))
		for k in 5:
			_box(st, Vector3(0.24, 0.18, 0.24), Vector3(-0.9 + k * 0.45, 1.0, 0.1), _m(col.lightened(0.2 * (k % 2)), 0.5))
		var lbl := Label3D.new()
		lbl.text = str(kinds[i][0])
		lbl.font_size = 56
		lbl.pixel_size = 0.01
		lbl.outline_size = 10
		lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		lbl.position = Vector3(0, 2.9, 0)
		st.add_child(lbl)
		var owner := Character.new()
		st.add_child(owner)
		owner.setup({"id": "fest_%d" % i, "name": "", "pos": [0, 0], "anim": "work", "visible": true, "alive": true},
			{"top": col.to_html(), "skin": ["#f1c9a5", "#e0ac84", "#c68a62"][i % 3], "hair": "#2b1b12", "accessory": "apron"})
		owner.set_show_name(false)
		owner.position = Vector3(0, 0, -1.0)
		owner.set_local_anim("work")
		_stalls.append({"pos": st.global_position + (st.global_basis * Vector3(0, 0, 1.4)), "name": str(kinds[i][0]), "owner": owner})
	# 彩旗串（摊位之间）
	var flags := [ArtStyle.sw("coral"), ArtStyle.sw("yellow"), ArtStyle.sw("sky"), ArtStyle.sw("mint"), ArtStyle.sw("pink")]
	for i in kinds.size():
		var a0 := TAU * i / kinds.size()
		var a1 := TAU * (i + 1) / kinds.size()
		var p0 := _plaza + Vector3(cos(a0) * 16.0, 3.2, sin(a0) * 16.0)
		var p1 := _plaza + Vector3(cos(a1) * 16.0, 3.2, sin(a1) * 16.0)
		for k in 7:
			var t := (k + 0.5) / 7.0
			var pp := p0.lerp(p1, t) - Vector3(0, sin(t * PI) * 0.6, 0)
			var fl := MeshInstance3D.new()
			var pmh := PrismMesh.new()
			pmh.size = Vector3(0.3, 0.35, 0.02)
			fl.mesh = pmh
			fl.material_override = _m(flags[k % flags.size()], 0.8)
			fl.position = pp
			fl.rotation = Vector3(PI, atan2(p1.x - p0.x, p1.z - p0.z) + PI / 2, 0)
			_root.add_child(fl)


# ---------------------------------------------------------------- 烟火 ----
func _build_fireworks() -> void:
	for i in 6:
		var fw := GPUParticles3D.new()
		fw.amount = 120
		fw.lifetime = 2.2
		fw.one_shot = true
		fw.explosiveness = 0.95
		fw.emitting = false
		fw.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 180.0
		pm.initial_velocity_min = 12.0
		pm.initial_velocity_max = 16.0
		pm.gravity = Vector3(0, -4.0, 0)
		pm.damping_min = 3.0
		pm.damping_max = 4.0
		pm.scale_min = 0.6
		pm.scale_max = 1.2
		var grad := Gradient.new()
		grad.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
		grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)])
		var gt := GradientTexture1D.new()
		gt.gradient = grad
		pm.color_ramp = gt
		fw.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.45, 0.45)
		var qm := StandardMaterial3D.new()
		qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		qm.vertex_color_use_as_albedo = true
		q.material = qm
		fw.draw_pass_1 = q
		_root.add_child(fw)
		_fw_pool.append(fw)
	set_meta("fw_t", 0.0)


# ================================================================ 交互 / 每帧 ====
func try_interact() -> bool:
	if today != "market":
		return false
	var life = main.get("life")
	var p: Node3D = life.player if life and life.active else null
	if p == null:
		return false
	for s in _stalls:
		if p.global_position.distance_to(s["pos"]) < 2.2:
			State.toast.emit("%s：老板送了你一份试吃，说'下次再来！'" % str(s["name"]), "ok")
			preload("res://scripts/world/fx_util.gd").ping(main, "festival_market")
			var o = s.get("owner")
			if o and is_instance_valid(o):
				o._set_bubble(["欢迎欢迎～", "尝尝看！", "今天集市人真多！"][_rng.randi() % 3], State.game_t + 3.0, "say")
			if p.get("avatar"):
				p.avatar.set_local_anim("eat")
			return true
	return false


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	var day := int(State.game_t / 1440.0)
	if day != _day:
		_rebuild(day)
	var h := State.hour_f()
	var t := Time.get_ticks_msec() / 1000.0
	var kind := str(State.weather.get("kind", "sunny"))
	var raining := kind in ["rain", "storm", "snow"]
	var cam := get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam else Vector3.ZERO
	match today:
		"lantern":
			# v-perf（G2）：亮灭只在切换时写材质（每帧写材质参数会触发材质更新）；
			# 摇摆隔帧算，只摇镜头 90m 内的灯笼（远处看不出摆动，改 rotation 会触发变换传播）
			var on := h >= 18.0 or h < 5.0
			if int(on) != _lantern_on:
				_lantern_on = int(on)
				for m in _lantern_mats:
					(m as StandardMaterial3D).emission_energy_multiplier = 2.6 if on else 0.2
			_sway_frame = (_sway_frame + 1) % 2
			if _sway_frame == 0:
				var wind := float(State.weather.get("wind", 0.2))
				for i in _lanterns.size():
					var n: Node3D = _lanterns[i]
					if n.global_position.distance_squared_to(cp) < 8100.0:
						n.rotation.z = sin(t * 1.6 + i * 0.7) * (0.05 + wind * 0.15)
		"flower":
			if _petals:
				_petals.emitting = not raining
				_petals.global_position = Vector3(cp.x, 18.0, cp.z)
		"fireworks":
			if h >= 20.0 and h < 23.0 and not raining and not _fw_pool.is_empty():
				var ft := float(get_meta("fw_t", 0.0)) - delta
				if ft <= 0.0:
					ft = _rng.randf_range(0.4, 1.3)
					var fw: GPUParticles3D = _fw_pool[_rng.randi() % _fw_pool.size()]
					fw.global_position = _plaza + Vector3(_rng.randf_range(-60, 60), _rng.randf_range(45, 70), _rng.randf_range(-60, 60))
					(fw.process_material as ParticleProcessMaterial).color = Color.from_hsv(_rng.randf(), 0.75, 1.0)
					fw.restart()
					var sfx = get_tree().get_first_node_in_group("sfx")
					if sfx and cp.distance_to(fw.global_position) < 200.0:
						sfx.play("hit", 0.35)
				set_meta("fw_t", ft)
		"market":
			var life = main.get("life")
			var p: Node3D = life.player if life and life.active else null
			_label.visible = false
			if p:
				for s in _stalls:
					if p.global_position.distance_to(s["pos"]) < 2.2:
						_label.text = "%s（E 光顾）" % str(s["name"])
						_label.global_position = (s["pos"] as Vector3) + Vector3(0, 2.4, 0)
						_label.visible = true
						break
	# 远处隐藏（灯笼 / 摊位只有镜头附近才看得清）
	if _root:
		_root.visible = cp.distance_to(_plaza) < 320.0 or today == "lantern"
