extends Node3D
## v28 珊瑚礁 + 浮潜。
##  珊瑚礁（码头南侧 x 岸+28~岸+68、z -150~-90，水深 3~6 米）：分枝珊瑚 / 脑珊瑚 / 扇形珊瑚 / 海葵（MultiMesh，按颜色分组）、
##   风动海草（着色器摇摆）、礁石、礁石鱼（小丑鱼 / 蓝唐王鱼 / 鹦鹉鱼，各自绕一块礁游）、章鱼（礁石间爬，受惊喷墨逃走）、
##   沉船（半埋的船体 + 桅杆）+ 宝箱（E 打开：收藏品 + 图鉴）。
##  浮潜（游艇停在礁区附近按 G）：自由移动的水下相机（WASD 游、空格上浮、C 下潜、鼠标方向跟随原相机朝向），
##   水下后期（蓝绿雾 + 焦散光斑 + 深度压暗 + 气泡）。E 或 G 上浮回船。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var beach: Node3D
var rng := RandomNumberGenerator.new()
var center := Vector3.ZERO
var diving := false
var _cam: Camera3D
var _prev_cam: Camera3D
var _yaw := 0.0
var _pitch := -0.2
var _post: MeshInstance3D
var _post_mat: ShaderMaterial
var _bubbles: CPUParticles3D
var _reef_fish: Array = []        # {node, c, r, ang, speed, y, kind}
var _octo: Dictionary = {}
var _chest: Node3D
var _chest_open := false
var _seaweed_mat: ShaderMaterial
var _hint: Label3D
var _mouse_prev := Vector2.ZERO


func _m(c: Color, r := 0.7, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func setup(b: Node3D, q: int) -> void:
	beach = b
	rng.seed = 2828
	center = Vector3(float(beach.shore_x) + 48.0, -4.5, -120.0)
	_build_floor()
	_build_corals(q)
	_build_seaweed(q)
	_build_rocks()
	_build_wreck()
	for i in 6 + q * 3:
		_make_reef_fish(i)
	_make_octopus()
	_hint = Label3D.new()
	_hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hint.no_depth_test = true
	_hint.font_size = 40
	_hint.pixel_size = 0.007
	_hint.outline_size = 10
	_hint.modulate = ArtStyle.sw("gold")
	_hint.visible = false
	add_child(_hint)
	# 礁区海面标记浮标（让玩家知道开船来这里）
	for k in 4:
		var a := TAU * k / 4.0
		var buoy := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.4
		sm.height = 0.8
		buoy.mesh = sm
		buoy.material_override = _m(ArtStyle.sw("amber"), 0.5, 0.3)
		buoy.position = Vector3(center.x + cos(a) * 24.0, 0.2, center.z + sin(a) * 24.0)
		buoy.name = "Buoy"
		add_child(buoy)
	var lbl := Label3D.new()
	lbl.text = "🤿 珊瑚礁浮潜区（开船到这里按 G）"
	lbl.font_size = 64
	lbl.pixel_size = 0.014
	lbl.outline_size = 12
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(center.x, 4.0, center.z)
	add_child(lbl)


func _build_floor() -> void:
	var f := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(70, 80)
	pm.subdivide_width = 12
	pm.subdivide_depth = 12
	f.mesh = pm
	f.material_override = _m(Color(0.78, 0.7, 0.52), 1.0)
	f.position = center + Vector3(0, -1.5, 0)
	add_child(f)


func _mm(mesh: Mesh, mat: Material, xs: Array) -> void:
	if xs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _rand_floor(r: float) -> Vector3:
	var a := rng.randf() * TAU
	var d := sqrt(rng.randf()) * r
	return center + Vector3(cos(a) * d, -1.5, sin(a) * d * 1.2)


func _build_corals(q: int) -> void:
	var cols := [ArtStyle.sw("coral"), ArtStyle.sw("pink"), ArtStyle.sw("purple"), ArtStyle.sw("amber"), ArtStyle.sw("mint"), ArtStyle.sw("yellow")]
	var n: int = [60, 110, 160][clampi(q, 0, 2)]
	# 分枝珊瑚：细圆柱（每簇 5 根）；脑珊瑚：压扁的球；扇形珊瑚：薄片；海葵：短圆柱 + 顶部小球
	var branch := CylinderMesh.new()
	branch.top_radius = 0.04
	branch.bottom_radius = 0.07
	branch.height = 0.9
	branch.radial_segments = 5
	branch.rings = 1
	var brain := SphereMesh.new()
	brain.radius = 0.5
	brain.height = 0.6
	brain.radial_segments = 10
	brain.rings = 5
	var fan := BoxMesh.new()
	fan.size = Vector3(1.0, 1.1, 0.04)
	var anem := CylinderMesh.new()
	anem.top_radius = 0.18
	anem.bottom_radius = 0.12
	anem.height = 0.3
	anem.radial_segments = 8
	for ci in cols.size():
		var mat := _m(cols[ci], 0.6, 0.15)
		var bx: Array = []
		var br: Array = []
		var fx: Array = []
		var ax: Array = []
		for i in n / cols.size():
			var p := _rand_floor(28.0)
			match rng.randi() % 4:
				0:
					for k in 5:
						var tilt := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.1, 0.6))
						bx.append(Transform3D(tilt.scaled(Vector3.ONE * rng.randf_range(0.7, 1.4)), p + Vector3(rng.randf_range(-0.3, 0.3), 0.4, rng.randf_range(-0.3, 0.3))))
				1:
					br.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.6, 1.6)), p + Vector3(0, 0.15, 0)))
				2:
					fx.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.6)), p + Vector3(0, 0.55, 0)))
				_:
					ax.append(Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.8, 1.5)), p + Vector3(0, 0.15, 0)))
		_mm(branch, mat, bx)
		_mm(brain, mat, br)
		_mm(fan, mat, fx)
		_mm(anem, mat, ax)


func _build_seaweed(q: int) -> void:
	_seaweed_mat = ShaderMaterial.new()
	_seaweed_mat.shader = preload("res://shaders/seaweed.gdshader")
	var blade := QuadMesh.new()
	blade.size = Vector2(0.25, 2.2)
	blade.center_offset = Vector3(0, 1.1, 0)
	var xs: Array = []
	for i in [80, 150, 240][clampi(q, 0, 2)]:
		var p := _rand_floor(32.0)
		xs.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1, rng.randf_range(0.6, 1.5), 1)), p))
	_mm(blade, _seaweed_mat, xs)


func _build_rocks() -> void:
	var rock := SphereMesh.new()
	rock.radius = 1.0
	rock.height = 1.4
	rock.radial_segments = 7
	rock.rings = 4
	var xs: Array = []
	for i in 18:
		var p := _rand_floor(30.0)
		xs.append(Transform3D(Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU).scaled(Vector3(rng.randf_range(1.0, 2.5), rng.randf_range(0.6, 1.4), rng.randf_range(1.0, 2.2))), p))
	_mm(rock, _m(ArtStyle.sw("stone_dark"), 0.95), xs)


func _build_wreck() -> void:
	var w := Node3D.new()
	w.name = "Wreck"
	w.position = center + Vector3(14, -1.2, 12)
	w.rotation = Vector3(0.12, 0.8, 0.25)
	add_child(w)
	var wood := _m(ArtStyle.sw("wood_dark").darkened(0.3), 0.95)
	for i in 7:
		var rib := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 1.6
		tm.outer_radius = 1.8
		tm.rings = 12
		tm.ring_segments = 4
		rib.mesh = tm
		rib.material_override = wood
		rib.position = Vector3(0, 0.6, -4.0 + i * 1.3)
		rib.rotation = Vector3(PI / 2, 0, 0)
		rib.scale = Vector3(1.0, 1.0, 0.7)
		w.add_child(rib)
	var keel := MeshInstance3D.new()
	var km := BoxMesh.new()
	km.size = Vector3(0.4, 0.4, 9.5)
	keel.mesh = km
	keel.material_override = wood
	w.add_child(keel)
	var mast := MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.1
	mm.bottom_radius = 0.14
	mm.height = 4.5
	mast.mesh = mm
	mast.material_override = wood
	mast.position = Vector3(0, 2.0, 1.0)
	mast.rotation.z = 0.7
	w.add_child(mast)
	# 宝箱
	_chest = Node3D.new()
	_chest.position = Vector3(0.6, 0.25, -1.5)
	w.add_child(_chest)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.8, 0.5, 0.5)
	box.mesh = bm
	box.material_override = _m(ArtStyle.sw("wood"), 0.8)
	_chest.add_child(box)
	var lid := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.82, 0.16, 0.52)
	lid.mesh = lm
	lid.material_override = _m(ArtStyle.sw("gold"), 0.3, 0.4)
	lid.position = Vector3(0, 0.33, 0)
	lid.name = "Lid"
	_chest.add_child(lid)


func _make_reef_fish(i: int) -> void:
	var kinds := [["小丑鱼", ArtStyle.sw("orange"), ArtStyle.sw("white"), 0.14], ["蓝唐王鱼", ArtStyle.sw("blue"), ArtStyle.sw("yellow"), 0.18],
		["鹦鹉鱼", ArtStyle.sw("mint"), ArtStyle.sw("pink"), 0.3], ["神仙鱼", ArtStyle.sw("yellow"), ArtStyle.sw("ink"), 0.2]]
	var k: Array = kinds[i % kinds.size()]
	var school := Node3D.new()
	add_child(school)
	var n := 3 + rng.randi() % 5
	for j in n:
		var f := Node3D.new()
		school.add_child(f)
		var body := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = float(k[3])
		sm.height = float(k[3]) * 2.0
		sm.radial_segments = 8
		sm.rings = 4
		body.mesh = sm
		body.material_override = _m(k[1], 0.4, 0.2)
		body.scale = Vector3(0.5, 1.0, 1.6)
		f.add_child(body)
		var stripe := MeshInstance3D.new()
		var st := BoxMesh.new()
		st.size = Vector3(float(k[3]) * 1.05, float(k[3]) * 1.8, float(k[3]) * 0.3)
		stripe.mesh = st
		stripe.material_override = _m(k[2], 0.5)
		f.add_child(stripe)
		var tail := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.02, float(k[3]) * 1.4, float(k[3]) * 0.9)
		tail.mesh = tm
		tail.material_override = _m(k[1], 0.5)
		tail.position = Vector3(0, 0, -float(k[3]) * 1.8)
		tail.name = "Tail"
		f.add_child(tail)
		f.position = Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(-0.4, 0.4), rng.randf_range(-0.8, 0.8))
	var c := _rand_floor(24.0)
	_reef_fish.append({"node": school, "c": c, "r": rng.randf_range(2.0, 5.0), "ang": rng.randf() * TAU, "speed": rng.randf_range(0.3, 0.6),
		"y": c.y + rng.randf_range(0.8, 2.5), "kind": str(k[0])})


func _make_octopus() -> void:
	var o := Node3D.new()
	o.name = "Octopus"
	add_child(o)
	var m := _m(ArtStyle.sw("terracotta"), 0.6)
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.35
	hm.height = 0.8
	head.mesh = hm
	head.material_override = m
	head.position.y = 0.45
	o.add_child(head)
	var arms: Array = []
	for k in 8:
		var a := TAU * k / 8.0
		var arm := MeshInstance3D.new()
		var am := CylinderMesh.new()
		am.top_radius = 0.07
		am.bottom_radius = 0.02
		am.height = 0.8
		arm.mesh = am
		arm.material_override = m
		arm.position = Vector3(cos(a) * 0.3, 0.1, sin(a) * 0.3)
		arm.rotation = Vector3(sin(a) * 1.2, 0, -cos(a) * 1.2)
		o.add_child(arm)
		arms.append(arm)
	# 墨汁
	var ink := CPUParticles3D.new()
	ink.emitting = false
	ink.one_shot = true
	ink.amount = 50
	ink.lifetime = 2.5
	ink.explosiveness = 0.8
	ink.spread = 180.0
	ink.initial_velocity_min = 0.5
	ink.initial_velocity_max = 1.5
	ink.gravity = Vector3.ZERO
	ink.scale_amount_min = 1.0
	ink.scale_amount_max = 2.5
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.4)
	var qm := StandardMaterial3D.new()
	qm.albedo_color = Color(0.05, 0.03, 0.08, 0.7)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = qm
	ink.mesh = q
	o.add_child(ink)
	o.global_position = _rand_floor(18.0)
	_octo = {"node": o, "arms": arms, "ink": ink, "target": _rand_floor(18.0), "flee": 0.0}


# ================================================================ 浮潜 ====
func toggle_dive() -> bool:
	if diving:
		_surface()
		return true
	if not beach.driving_yacht():
		State.toast.emit("🤿 浮潜要先开游艇到珊瑚礁浮标区", "info")
		return true
	var yp: Vector3 = (beach.yacht as Node3D).global_position
	if Vector2(yp.x - center.x, yp.z - center.z).length() > 40.0:
		State.toast.emit("🤿 这里没什么可看的——去码头南边的珊瑚礁浮标区（橙色浮标）", "info")
		return true
	if absf(float(beach.yacht.speed)) > 1.5:
		State.toast.emit("🤿 先把船停稳", "info")
		return true
	_dive(yp)
	return true


func _dive(from: Vector3) -> void:
	diving = true
	_prev_cam = get_viewport().get_camera_3d()
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 70
		_cam.far = 120
		add_child(_cam)
		_post = MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2, 2)
		qm.flip_faces = true
		_post.mesh = qm
		_post.extra_cull_margin = 16384.0
		_post_mat = ShaderMaterial.new()
		_post_mat.shader = preload("res://shaders/underwater.gdshader")
		_post.material_override = _post_mat
		_cam.add_child(_post)
		_bubbles = CPUParticles3D.new()
		_bubbles.amount = 30
		_bubbles.lifetime = 2.5
		_bubbles.direction = Vector3(0, 1, 0)
		_bubbles.spread = 20.0
		_bubbles.initial_velocity_min = 0.6
		_bubbles.initial_velocity_max = 1.2
		_bubbles.gravity = Vector3(0, 0.4, 0)
		var bq := SphereMesh.new()
		bq.radius = 0.03
		bq.height = 0.06
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.9, 1, 1, 0.6)
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bq.material = bm
		_bubbles.mesh = bq
		_bubbles.position = Vector3(0, -0.3, -0.6)
		_cam.add_child(_bubbles)
	_cam.global_position = Vector3(from.x, -1.5, from.z)
	_yaw = float(beach.yacht.heading) + PI
	_pitch = -0.4
	_cam.current = true
	_post.visible = true
	_bubbles.emitting = true
	beach.splash(from, 1.0)
	beach.sfx_at("splash", from, 0.8)
	beach.register_log("dive", "🤿 第一次浮潜")
	State.toast.emit("🤿 下潜：WASD 游动 · 空格上浮 · C 下潜 · 方向键转向 · E 开宝箱 · G 回船", "info")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _surface() -> void:
	diving = false
	_post.visible = false
	_bubbles.emitting = false
	_hint.visible = false
	if beach.driving_yacht():
		(beach.yacht.cam as Camera3D).current = true
	elif _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	beach.splash(Vector3(_cam.global_position.x, 0.1, _cam.global_position.z), 0.8)


func interact() -> bool:
	if not diving:
		return false
	if _chest and not _chest_open and _chest.global_position.distance_to(_cam.global_position) < 3.0:
		_chest_open = true
		(_chest.get_node("Lid") as Node3D).rotation.x = -1.2
		var loot: String = ["古铜怀表", "海盗金币", "珍珠项链", "旧航海图", "星湾纪念徽章"][rng.randi() % 5]
		Juice.float_text(_chest.global_position + Vector3(0, 1, 0), "🏴‍☠️ 宝箱：%s" % loot, ArtStyle.sw("gold"), 48)
		Juice.sparkle(_chest.global_position, ArtStyle.sw("gold"))
		beach.register_log("treasure_" + loot, "🏴‍☠️ " + loot, true)
		beach.sfx_at("chime", _chest.global_position, 1.0)
		# 一个游戏日后重新填满
		get_tree().create_timer(1200.0).timeout.connect(func():
			_chest_open = false
			(_chest.get_node("Lid") as Node3D).rotation.x = 0.0)
		return true
	_surface()
	return true


# ================================================================ 每帧 ====
func tick(delta: float, night: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if _seaweed_mat:
		_seaweed_mat.set_shader_parameter("sway", 0.3 + float(beach.amp) * 0.2)
	for f in _reef_fish:
		f["ang"] = float(f["ang"]) + float(f["speed"]) * delta
		var a: float = f["ang"]
		var c: Vector3 = f["c"]
		var n: Node3D = f["node"]
		n.global_position = Vector3(c.x + cos(a) * float(f["r"]), float(f["y"]) + sin(t * 0.7 + a) * 0.3, c.z + sin(a) * float(f["r"]))
		n.rotation.y = -a
		for fish in n.get_children():
			var tl = fish.get_node_or_null("Tail")
			if tl:
				(tl as Node3D).rotation.y = sin(t * 12.0 + fish.position.x * 5.0) * 0.5
		if diving and not bool(f.get("seen", false)) and n.global_position.distance_to(_cam.global_position) < 6.0:
			f["seen"] = true
			beach.register_log("reef_" + str(f["kind"]), "🐠 " + str(f["kind"]))
	_tick_octopus(delta, t)
	for c in get_children():
		if c.name.begins_with("Buoy"):
			(c as Node3D).position.y = beach.wave_height((c as Node3D).position.x, (c as Node3D).position.z) + 0.1
	if diving:
		_tick_dive(delta, t, night)


func _tick_octopus(delta: float, t: float) -> void:
	if _octo.is_empty():
		return
	var o: Node3D = _octo["node"]
	var tgt: Vector3 = _octo["target"]
	_octo["flee"] = maxf(0.0, float(_octo["flee"]) - delta)
	if diving and float(_octo["flee"]) <= 0.0 and o.global_position.distance_to(_cam.global_position) < 3.5:
		_octo["flee"] = 6.0
		(_octo["ink"] as CPUParticles3D).restart()
		_octo["target"] = o.global_position + (o.global_position - _cam.global_position).normalized() * 10.0
		beach.register_log("octopus", "🐙 被章鱼喷了一脸墨")
	var sp := 2.8 if float(_octo["flee"]) > 0.0 else 0.35
	var d := tgt - o.global_position
	d.y = 0
	if d.length() < 0.5:
		_octo["target"] = _rand_floor(18.0)
	else:
		o.global_position += d.normalized() * sp * delta
	o.global_position.y = center.y - 1.5 + 0.1
	var k := 0
	for arm in _octo["arms"]:
		(arm as Node3D).rotation.x += sin(t * (6.0 if sp > 1.0 else 2.0) + k) * 0.01
		k += 1


func _tick_dive(delta: float, t: float, night: float) -> void:
	var fwd := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	var right := Vector3(cos(_yaw), 0, -sin(_yaw))
	var mv := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		mv += fwd
	if Input.is_key_pressed(KEY_S):
		mv -= fwd
	if Input.is_key_pressed(KEY_A):
		mv += right
	if Input.is_key_pressed(KEY_D):
		mv -= right
	if Input.is_key_pressed(KEY_SPACE):
		mv.y += 1.0
	if Input.is_key_pressed(KEY_C):
		mv.y -= 1.0
	if Input.is_key_pressed(KEY_LEFT):
		_yaw += delta * 1.6
	if Input.is_key_pressed(KEY_RIGHT):
		_yaw -= delta * 1.6
	if Input.is_key_pressed(KEY_UP):
		_pitch = clampf(_pitch + delta * 1.2, -1.3, 1.0)
	if Input.is_key_pressed(KEY_DOWN):
		_pitch = clampf(_pitch - delta * 1.2, -1.3, 1.0)
	# 鼠标拖拽转向（右键按住）
	var mp := get_viewport().get_mouse_position()
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var dm := mp - _mouse_prev
		_yaw -= dm.x * 0.005
		_pitch = clampf(_pitch - dm.y * 0.005, -1.3, 1.0)
	_mouse_prev = mp
	var p := _cam.global_position + mv.normalized() * 3.2 * delta if mv.length() > 0.01 else _cam.global_position
	p.y = clampf(p.y, center.y - 1.2, -0.4)
	# 不离开礁区太远（35 米），离开就温柔地推回
	var off := Vector2(p.x - center.x, p.z - center.z)
	if off.length() > 38.0:
		off = off.normalized() * 38.0
		p.x = center.x + off.x
		p.z = center.z + off.y
	_cam.global_position = p
	_cam.look_at(p + fwd, Vector3.UP)
	var depth := clampf(-p.y / 6.0, 0.0, 1.0)
	_post_mat.set_shader_parameter("depth", depth)
	_post_mat.set_shader_parameter("night", night)
	# 宝箱提示
	if _chest and not _chest_open and _chest.global_position.distance_to(p) < 3.0:
		_hint.text = "🏴‍☠️ E 打开宝箱"
		_hint.global_position = _chest.global_position + Vector3(0, 0.9, 0)
		_hint.visible = true
	else:
		_hint.visible = false
	if _chest and _chest.global_position.distance_to(p) < 8.0:
		beach.register_log("wreck", "⚓ 发现沉船")
