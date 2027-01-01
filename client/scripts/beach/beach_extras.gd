extends Node3D
## v28 海滨杂项：让沙滩"满"起来。
##  🏖 寻宝点：沙面微光 → E 挖掘（硬币彩蛋 / 漂流瓶"瓶中信" / 收藏品），挖完换位置
##  🍢 海滨小吃街（步道西侧 4 个摊：椰子 / 烤鱿鱼 / 纪念品 / 冷饮）：彩旗串 + 暖色灯串（夜里亮），E 光顾（表现 + 进度上报，不扣钱）
##  ⚽ 沙滩球：被玩家 / NPC 靠近时踢飞（简易抛物线 + 弹跳 + 滚动）
##  👣 脚印：玩家走在沙滩上留下渐隐脚印（MultiMesh 环形缓冲）
##  🪁 风筝：3 只随风摆动的风筝（线连到沙滩上的放风筝人位置）
##  🚢 远航船只：货轮 / 帆船 / 渔船沿远海航线往返，夜里有航行灯
##  🦭 海豹：趴在码头平台上，偶尔滑下水再爬上来
##  🐟 飞鱼：游艇高速航行时从船头两侧跃出滑翔
##  🐦 鹈鹕：高空盘旋 → 俯冲扎水 → 浮起吞鱼
##  ✈ 横幅小飞机：偶尔拖着"欢迎来到星湾海岸"横幅从海上飞过
##  🌿 漂流木 / 海藻堆 / 潮池（退潮时露出，里面有小海星）

const ArtStyle := preload("res://scripts/core/art_style.gd")

var beach: Node3D
var rng := RandomNumberGenerator.new()
var _dig_spots: Array = []        # {node, pos}
var _stalls: Array = []           # {pos, kind, label}
var _balls: Array = []            # {node, v: Vector3}
var _prints_mm: MultiMesh
var _prints: Array = []
var _print_i := 0
var _last_print := Vector3.INF
var _kites: Array = []            # {node, line, anchor, phase}
var _ships: Array = []            # {node, z0, z1, x, dir, speed, lights}
var _seal: Dictionary = {}
var _flyfish: Array = []          # {node, v, t}
var _pelican: Dictionary = {}
var _plane: Dictionary = {}
var _string_mats: Array = []
var _tidepools: Array = []
var _label: Label3D
const PRINT_N := 160
const MESSAGES := ["\"今天的海好蓝，想把它装进瓶子里寄给你。\"", "\"如果你捡到这封信，请替我对星湾说声早安。\"",
	"\"灯塔下面埋着我们小时候的秘密。\"", "\"下次涨潮的时候，我就回来。\"", "\"愿你每天都有一片自己的海。\"",
	"\"鲸鱼唱歌的那晚，我在码头等了很久。\"", "\"别忘了涂防晒！——一个晒伤的人\""]


func _m(c: Color, r := 0.7, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	p.add_child(mi)
	return mi


func _sph(p: Node3D, r: float, pos: Vector3, m: Material, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 10
	s.rings = 5
	mi.mesh = s
	mi.material_override = m
	mi.position = pos
	mi.scale = scl
	p.add_child(mi)
	return mi


func setup(b: Node3D, q: int) -> void:
	beach = b
	rng.seed = 2838
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 36
	_label.pixel_size = 0.007
	_label.outline_size = 10
	_label.modulate = ArtStyle.sw("gold")
	_label.visible = false
	add_child(_label)
	for i in 5:
		_make_dig_spot()
	_build_stalls()
	for i in 3:
		_make_ball(Vector3(rng.randf_range(float(beach.SAND_X0) + 8.0, float(beach.shore_x) - 8.0), 0.35, rng.randf_range(-150, 150)))
	_build_prints()
	for i in 3:
		_make_kite(i)
	_make_ship("cargo", 620.0, -1.0, 3.5)
	_make_ship("sail", 380.0, 1.0, 2.2)
	_make_ship("fishing", 470.0, -1.0, 2.8)
	_make_seal()
	_make_pelican()
	_make_plane()
	_build_driftwood(q)


# ================================================================ 寻宝 ====
func _make_dig_spot() -> void:
	var n := Node3D.new()
	add_child(n)
	var p := Vector3(rng.randf_range(float(beach.SAND_X0) + 5.0, float(beach.shore_x) - 4.0), 0.12, rng.randf_range(-185, 185))
	n.global_position = p
	# 微微鼓起的沙包 + 闪光粒子
	_sph(n, 0.35, Vector3.ZERO, _m(Color(0.86, 0.76, 0.56), 1.0), Vector3(1, 0.3, 1))
	var sp := CPUParticles3D.new()
	sp.amount = 6
	sp.lifetime = 1.4
	sp.direction = Vector3(0, 1, 0)
	sp.spread = 30.0
	sp.initial_velocity_min = 0.3
	sp.initial_velocity_max = 0.6
	sp.gravity = Vector3.ZERO
	var q := QuadMesh.new()
	q.size = Vector2(0.08, 0.08)
	var qm := _m(ArtStyle.sw("gold"), 0.5, 3.0)
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = qm
	sp.mesh = q
	n.add_child(sp)
	_dig_spots.append({"node": n, "pos": p})


func _dig(spot: Dictionary, p: Node3D) -> void:
	var pos: Vector3 = spot["pos"]
	if p.get("avatar"):
		p.avatar.set_local_anim("lift")
	beach.splash(pos, 0.2)
	var r := rng.randf()
	if r < 0.35:
		var msg: String = MESSAGES[rng.randi() % MESSAGES.size()]
		State.toast.emit("🍾 挖到一个漂流瓶，里面有张字条：%s" % msg, "ok")
		beach.register_log("bottle", "🍾 漂流瓶")
	elif r < 0.7:
		var item: String = ["彩色玻璃海石", "螺旋海螺", "鲨鱼牙齿化石", "一枚旧硬币", "海胆壳"][rng.randi() % 5]
		Juice.float_text(pos + Vector3(0, 1.6, 0), "✨ 挖到 %s" % item, ArtStyle.sw("gold"), 40)
		beach.register_log("dig_" + item, "✨ " + item, item == "鲨鱼牙齿化石")
	else:
		Juice.float_text(pos + Vector3(0, 1.6, 0), "……只有沙子", ArtStyle.sw("silver"), 34)
	TownClient.send({"type": "progress_ping", "what": "beach_dig"})
	beach.sfx_at("chime", pos, 0.6)
	# 换个地方
	(spot["node"] as Node3D).queue_free()
	_dig_spots.erase(spot)
	get_tree().create_timer(rng.randf_range(40, 90)).timeout.connect(_make_dig_spot)


# ================================================================ 小吃街 ====
func _build_stalls() -> void:
	var x := float(beach.WALK_X) - 5.0
	var kinds := [["coconut", "🥥 椰子摊", ArtStyle.sw("leaf")], ["squid", "🦑 烤鱿鱼", ArtStyle.sw("coral")],
		["souvenir", "🐚 纪念品", ArtStyle.sw("water")], ["drink", "🧃 冷饮", ArtStyle.sw("yellow")]]
	var bulbs: Array = []
	for i in kinds.size():
		var k: Array = kinds[i]
		var z := 16.0 + i * 7.0
		var root := Node3D.new()
		root.position = Vector3(x, 0.2, z)
		add_child(root)
		var col: Color = k[2]
		_box(root, Vector3(2.6, 1.0, 1.4), Vector3(0, 0.5, 0), _m(ArtStyle.sw("wood_light"), 0.8))
		_box(root, Vector3(2.8, 0.06, 1.6), Vector3(0, 1.03, 0), _m(ArtStyle.sw("wood"), 0.6))
		for sx in [-1.25, 1.25]:
			_box(root, Vector3(0.08, 2.4, 0.08), Vector3(sx, 1.2, -0.6), _m(ArtStyle.sw("wood_dark")))
			_box(root, Vector3(0.08, 2.4, 0.08), Vector3(sx, 1.2, 0.6), _m(ArtStyle.sw("wood_dark")))
		# 条纹顶棚
		for s in 6:
			_box(root, Vector3(2.9 / 6.0, 0.06, 1.8), Vector3(-1.45 + (s + 0.5) * 2.9 / 6.0, 2.45, 0), _m(col if s % 2 == 0 else ArtStyle.sw("white"), 0.8), Vector3(0.12, 0, 0))
		# 摊上的货
		for j in 4:
			match str(k[0]):
				"coconut":
					_sph(root, 0.14, Vector3(-0.9 + j * 0.6, 1.2, 0.2), _m(ArtStyle.sw("forest"), 0.7))
				"squid":
					_box(root, Vector3(0.04, 0.4, 0.04), Vector3(-0.9 + j * 0.6, 1.3, 0.2), _m(ArtStyle.sw("terracotta"), 0.6))
				"souvenir":
					_sph(root, 0.1, Vector3(-0.9 + j * 0.6, 1.15, 0.2), _m([ArtStyle.sw("pink"), ArtStyle.sw("cream"), ArtStyle.sw("sky")][j % 3], 0.4))
				_:
					var c := _box(root, Vector3(0.12, 0.25, 0.12), Vector3(-0.9 + j * 0.6, 1.2, 0.2), _m([ArtStyle.sw("orange"), ArtStyle.sw("mint"), ArtStyle.sw("pink")][j % 3], 0.3))
					c.name = "Cup"
		var lbl := Label3D.new()
		lbl.text = str(k[1])
		lbl.font_size = 56
		lbl.pixel_size = 0.01
		lbl.outline_size = 10
		lbl.position = Vector3(0, 2.8, 0.95)
		lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		root.add_child(lbl)
		# 摊主（本地 NPC）
		var owner := preload("res://scripts/world/character.gd").new()
		root.add_child(owner)
		owner.setup({"id": "stall_%d" % i, "name": "", "pos": [0, 0], "anim": "idle", "visible": true, "alive": true},
			{"top": str(col.to_html()), "skin": "#e0ac84", "hair": "#2b1b12", "bottom": "#264653", "accessory": "apron"})
		owner.set_show_name(false)
		owner.position = Vector3(0, 0, -1.2)
		owner.set_local_anim("work")
		_stalls.append({"pos": root.global_position + Vector3(1.4, 0, 0), "kind": str(k[0]), "label": str(k[1]) + "（E 光顾）", "owner": owner})
		# 灯串挂点
		bulbs.append(root.global_position + Vector3(0, 2.5, 1.0))
	# 彩旗 + 灯串（沿摊位顶棚连成一串）
	var flag_cols := [ArtStyle.sw("coral"), ArtStyle.sw("yellow"), ArtStyle.sw("water"), ArtStyle.sw("pink"), ArtStyle.sw("mint")]
	for i in bulbs.size() - 1:
		var a: Vector3 = bulbs[i]
		var bb: Vector3 = bulbs[i + 1]
		for k in 8:
			var t := (k + 0.5) / 8.0
			var p := a.lerp(bb, t) + Vector3(0, -sin(t * PI) * 0.4, 0)
			var fl := _box(self, Vector3(0.02, 0.28, 0.22), p + Vector3(0, -0.15, 0), _m(flag_cols[k % flag_cols.size()], 0.8), Vector3(0, 0, 0))
			fl.name = "Flag"
			var bm := _m(ArtStyle.sw("lamp_warm"), 0.5, 0.0)
			bm.emission_enabled = true
			bm.emission = ArtStyle.sw("lamp_warm")
			_string_mats.append(bm)
			_sph(self, 0.05, p + Vector3(0, 0.05, 0.12), bm)


func _visit_stall(s: Dictionary, p: Node3D) -> void:
	var what: String = {"coconut": "🥥 插上吸管的冰椰子，清甜！", "squid": "🦑 滋滋冒油的烤鱿鱼串，香！",
		"souvenir": "🐚 摊主送了你一串贝壳手链当小礼物", "drink": "🧃 一杯百香果冰饮，透心凉"}.get(str(s["kind"]), "买到了！")
	State.toast.emit(what, "ok")
	if p.get("avatar"):
		p.avatar.set_local_anim("drink" if str(s["kind"]) in ["coconut", "drink"] else "eat")
		p.set_meta("anim_lock", "drink")
		get_tree().create_timer(2.5).timeout.connect(func():
			if is_instance_valid(p):
				p.set_meta("anim_lock", ""))
	var o = s.get("owner")
	if o and is_instance_valid(o):
		o._set_bubble(["欢迎光临～", "今天的特别新鲜！", "慢走，下次再来哦", "海边就要吃这个！"][rng.randi() % 4], State.game_t + 3.0, "say")
	TownClient.send({"type": "progress_ping", "what": "beach_" + str(s["kind"])})
	beach.register_log("stall_" + str(s["kind"]), str(s["label"]).split("（")[0])


# ================================================================ 沙滩球 ====
func _make_ball(p: Vector3) -> void:
	var n := Node3D.new()
	add_child(n)
	n.global_position = p
	var cols := [ArtStyle.sw("signal_red"), ArtStyle.sw("white"), ArtStyle.sw("blue"), ArtStyle.sw("yellow")]
	for k in 4:
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.35
		sm.height = 0.7
		sm.radial_segments = 16
		sm.rings = 8
		s.mesh = sm
		s.material_override = _m(cols[k], 0.4)
		s.scale = Vector3(1.0 - k * 0.001, 1.0, 1.0)
		s.rotation.y = k * PI / 4.0
		n.add_child(s)
		# 用 4 层轻微旋转的球近似条纹（远看有彩色感即可）
	_balls.append({"node": n, "v": Vector3.ZERO})


func _tick_balls(delta: float) -> void:
	var pp: Vector3 = beach.player_position()
	for b in _balls:
		var n: Node3D = b["node"]
		var v: Vector3 = b["v"]
		var p := n.global_position
		if pp != Vector3.INF:
			var d := Vector3(p.x - pp.x, 0, p.z - pp.z)
			if d.length() < 0.8 and v.length() < 2.0:
				v = d.normalized() * 6.0 + Vector3(0, 4.0, 0)
				beach.sfx_at("switch", p, 0.4)
		v.y -= 9.8 * delta
		p += v * delta
		if p.y < 0.35:
			p.y = 0.35
			v.y = -v.y * 0.45 if absf(v.y) > 1.0 else 0.0
			v.x *= 0.96
			v.z *= 0.96
		p.x = clampf(p.x, float(beach.SAND_X0) + 1.0, float(beach.shore_x) + 3.0)
		n.global_position = p
		if Vector2(v.x, v.z).length() > 0.05:
			n.rotate(Vector3(v.z, 0, -v.x).normalized(), Vector2(v.x, v.z).length() * delta / 0.35)
		b["v"] = v


# ================================================================ 脚印 ====
func _build_prints() -> void:
	var q := PlaneMesh.new()
	q.size = Vector2(0.14, 0.26)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.45, 0.32, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	q.material = m
	_prints_mm = MultiMesh.new()
	_prints_mm.transform_format = MultiMesh.TRANSFORM_3D
	_prints_mm.use_colors = true
	_prints_mm.mesh = q
	_prints_mm.instance_count = PRINT_N
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _prints_mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	for i in PRINT_N:
		_prints.append(99.0)
		_prints_mm.set_instance_color(i, Color(1, 1, 1, 0))


func _tick_prints(delta: float) -> void:
	var pp: Vector3 = beach.player_position()
	if pp != Vector3.INF and pp.x > float(beach.SAND_X0) and pp.x < float(beach.shore_x) and pp.y < 0.8:
		if _last_print == Vector3.INF or pp.distance_to(_last_print) > 0.55:
			var dir := (pp - _last_print) if _last_print != Vector3.INF else Vector3.FORWARD
			var side := 0.12 * (1.0 if _print_i % 2 == 0 else -1.0)
			var yaw := atan2(dir.x, dir.z)
			var off := Vector3(cos(yaw), 0, -sin(yaw)) * side
			_prints_mm.set_instance_transform(_print_i, Transform3D(Basis(Vector3.UP, yaw), Vector3(pp.x, 0.115, pp.z) + off))
			_prints[_print_i] = 0.0
			_print_i = (_print_i + 1) % PRINT_N
			_last_print = pp
	for i in PRINT_N:
		var a: float = _prints[i]
		if a > 60.0:
			continue
		a += delta
		_prints[i] = a
		_prints_mm.set_instance_color(i, Color(1, 1, 1, clampf(1.0 - a / 60.0, 0.0, 1.0)))


# ================================================================ 风筝 ====
func _make_kite(i: int) -> void:
	var n := Node3D.new()
	add_child(n)
	var col: Color = [ArtStyle.sw("coral"), ArtStyle.sw("yellow"), ArtStyle.sw("purple")][i]
	var body := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(1.2, 1.5, 0.02)
	body.mesh = pm
	var m := _m(col, 0.6)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	body.material_override = m
	n.add_child(body)
	for k in 5:
		_box(n, Vector3(0.18, 0.06, 0.02), Vector3(0, -0.9 - k * 0.35, 0), _m(ArtStyle.sw("white")), Vector3(0, 0, sin(k) * 0.4)).name = "Tail"
	var line := MeshInstance3D.new()
	line.mesh = ImmediateMesh.new()
	line.top_level = true
	var lm := _m(ArtStyle.sw("white"), 0.9)
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line.material_override = lm
	add_child(line)
	var anchor := Vector3(float(beach.SAND_X0) + 10.0 + i * 5.0, 1.2, -140.0 + i * 110.0)
	_kites.append({"node": n, "line": line, "anchor": anchor, "phase": i * 2.1})


func _tick_kites(t: float) -> void:
	var wind := float(State.weather.get("wind", 0.2))
	for k in _kites:
		var n: Node3D = k["node"]
		var a: Vector3 = k["anchor"]
		var ph: float = k["phase"]
		var p := a + Vector3(10.0 + sin(t * 0.3 + ph) * 3.0, 14.0 + wind * 8.0 + sin(t * 0.7 + ph) * 2.0, sin(t * 0.45 + ph) * 6.0)
		n.global_position = p
		n.look_at(a, Vector3.UP)
		n.rotate_object_local(Vector3.FORWARD, sin(t * 1.3 + ph) * 0.4)
		var im := (k["line"] as MeshInstance3D).mesh as ImmediateMesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for s in 9:
			var u := s / 8.0
			var q := a.lerp(p, u)
			q.y -= sin(u * PI) * 1.5
			im.surface_add_vertex(q)
		im.surface_end()


# ================================================================ 远航船只 ====
func _make_ship(kind: String, dx: float, dir: float, speed: float) -> void:
	var n := Node3D.new()
	add_child(n)
	var lights: Array = []
	match kind:
		"cargo":
			_box(n, Vector3(10, 4, 60), Vector3(0, 1.5, 0), _m(ArtStyle.sw("signal_red").darkened(0.3), 0.6))
			_box(n, Vector3(9, 6, 8), Vector3(0, 6, -24), _m(ArtStyle.sw("white"), 0.5))
			var cc := [ArtStyle.sw("blue"), ArtStyle.sw("amber"), ArtStyle.sw("mint"), ArtStyle.sw("coral")]
			for r in 4:
				for c in 2:
					_box(n, Vector3(4.2, 2.6, 11), Vector3(-2.2 + c * 4.4, 4.8, -10 + r * 11.5), _m(cc[(r + c) % 4], 0.8))
		"sail":
			_box(n, Vector3(3, 1.4, 12), Vector3(0, 0.5, 0), _m(ArtStyle.sw("white"), 0.4))
			_box(n, Vector3(0.2, 12, 0.2), Vector3(0, 7, 1), _m(ArtStyle.sw("wood_dark")))
			var sail := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3(0.05, 10, 7)
			pm.left_to_right = 0.0
			sail.mesh = pm
			var sm := _m(ArtStyle.sw("offwhite"), 0.9)
			sm.cull_mode = BaseMaterial3D.CULL_DISABLED
			sail.material_override = sm
			sail.position = Vector3(0, 7, -2.5)
			n.add_child(sail)
		_:
			_box(n, Vector3(4, 2, 14), Vector3(0, 0.8, 0), _m(ArtStyle.sw("steel_blue"), 0.6))
			_box(n, Vector3(3, 2.5, 3.5), Vector3(0, 3, -3), _m(ArtStyle.sw("white"), 0.6))
			_box(n, Vector3(0.12, 6, 0.12), Vector3(0, 5, 3), _m(ArtStyle.sw("charcoal")))
	for s in [-1, 1]:
		var lm := _m(ArtStyle.sw("signal_red") if s < 0 else ArtStyle.sw("neon_green"), 0.5, 0.0)
		lm.emission_enabled = true
		lm.emission = lm.albedo_color
		lights.append(lm)
		_sph(n, 0.3, Vector3(s * 2.0, 4.0, 5.0), lm)
	var z0 := -600.0
	n.global_position = Vector3(float(beach.shore_x) + dx, 0, rng.randf_range(-400, 400))
	_ships.append({"node": n, "dir": dir, "speed": speed, "lights": lights, "z0": z0})


func _tick_ships(delta: float, night: float, t: float) -> void:
	for s in _ships:
		var n: Node3D = s["node"]
		var p := n.global_position
		p.z += float(s["dir"]) * float(s["speed"]) * delta
		if absf(p.z) > 650.0:
			s["dir"] = -float(s["dir"])
		p.y = beach.wave_height(p.x, p.z) * 0.4
		n.global_position = p
		n.rotation = Vector3(sin(t * 0.4 + p.x) * 0.02, 0.0 if float(s["dir"]) > 0 else PI, sin(t * 0.5) * 0.03)
		for lm in s["lights"]:
			(lm as StandardMaterial3D).emission_energy_multiplier = night * 4.0


# ================================================================ 海豹 / 飞鱼 / 鹈鹕 / 小飞机 ====
func _make_seal() -> void:
	var n := Node3D.new()
	add_child(n)
	var m := _m(ArtStyle.sw("stone_dark").lightened(0.1), 0.4)
	_sph(n, 0.4, Vector3(0, 0.3, 0), m, Vector3(1, 0.8, 2.2))
	_sph(n, 0.25, Vector3(0, 0.55, 0.8), m)
	_sph(n, 0.04, Vector3(0.1, 0.62, 1.02), _m(ArtStyle.sw("ink")))
	_sph(n, 0.04, Vector3(-0.1, 0.62, 1.02), _m(ArtStyle.sw("ink")))
	for s in [-1, 1]:
		_box(n, Vector3(0.5, 0.05, 0.25), Vector3(s * 0.45, 0.1, 0.3), m, Vector3(0, s * 0.4, 0))
	var home: Vector3 = beach.dock_end + Vector3(1.0, 0.1, 3.5)
	n.global_position = home
	_seal = {"node": n, "home": home, "state": "rest", "t": rng.randf_range(20, 50)}


func _tick_seal(delta: float, t: float) -> void:
	if _seal.is_empty():
		return
	var n: Node3D = _seal["node"]
	var home: Vector3 = _seal["home"]
	_seal["t"] = float(_seal["t"]) - delta
	match str(_seal["state"]):
		"rest":
			n.global_position = home
			n.rotation.x = sin(t * 0.8) * 0.05            # 呼吸
			(n.get_child(1) as Node3D).position.y = 0.55 + maxf(0.0, sin(t * 0.3)) * 0.15   # 偶尔抬头
			var pp: Vector3 = beach.player_position()
			if float(_seal["t"]) <= 0.0 or (pp != Vector3.INF and pp.distance_to(home) < 2.0):
				_seal["state"] = "swim"
				_seal["t"] = rng.randf_range(15, 30)
				beach.splash(home + Vector3(2, -1, 0), 0.6)
				beach.register_log("seal", "🦭 码头上的海豹")
		"swim":
			var a := t * 0.3
			n.global_position = home + Vector3(8.0 + cos(a) * 6.0, -1.3 + beach.wave_height(home.x, home.z), sin(a) * 6.0)
			n.rotation.y = -a
			if float(_seal["t"]) <= 0.0:
				_seal["state"] = "rest"
				_seal["t"] = rng.randf_range(30, 60)


func _tick_flyfish(delta: float) -> void:
	if beach.driving_yacht() and absf(float(beach.yacht.speed)) > 12.0 and rng.randf() < delta * 1.5 and _flyfish.size() < 10:
		var y: Node3D = beach.yacht
		var h: float = beach.yacht.heading
		var fwd := Vector3(sin(h), 0, cos(h))
		var side := Vector3(fwd.z, 0, -fwd.x) * (1.0 if rng.randf() < 0.5 else -1.0)
		var f := Node3D.new()
		add_child(f)
		_sph(f, 0.1, Vector3.ZERO, _m(ArtStyle.sw("steel_blue"), 0.3), Vector3(0.6, 0.6, 2.0))
		for s in [-1, 1]:
			_box(f, Vector3(0.35, 0.01, 0.15), Vector3(s * 0.2, 0.03, 0.05), _m(ArtStyle.sw("sky"), 0.3))
		f.global_position = y.global_position + fwd * 5.0 + side * 2.5
		_flyfish.append({"node": f, "v": fwd * rng.randf_range(10, 14) + side * 3.0 + Vector3(0, 4.0, 0), "t": 0.0})
		beach.register_log("flyfish", "🐟 飞鱼")
	for i in range(_flyfish.size() - 1, -1, -1):
		var ff: Dictionary = _flyfish[i]
		var n: Node3D = ff["node"]
		var v: Vector3 = ff["v"]
		v.y -= 3.0 * delta             # 滑翔：重力小
		n.global_position += v * delta
		n.look_at(n.global_position + v, Vector3.UP)
		ff["v"] = v
		ff["t"] = float(ff["t"]) + delta
		if n.global_position.y < beach.wave_height(n.global_position.x, n.global_position.z) or float(ff["t"]) > 4.0:
			beach.splash(n.global_position, 0.25)
			n.queue_free()
			_flyfish.remove_at(i)


func _make_pelican() -> void:
	var n := Node3D.new()
	add_child(n)
	var w := _m(ArtStyle.sw("offwhite"), 0.7)
	_sph(n, 0.3, Vector3.ZERO, w, Vector3(1, 1, 2))
	_box(n, Vector3(0.1, 0.12, 0.7), Vector3(0, -0.05, 0.85), _m(ArtStyle.sw("amber"), 0.5))
	var wl := Node3D.new()
	var wr := Node3D.new()
	n.add_child(wl)
	n.add_child(wr)
	_box(wl, Vector3(1.4, 0.04, 0.4), Vector3(-0.7, 0, 0), w)
	_box(wr, Vector3(1.4, 0.04, 0.4), Vector3(0.7, 0, 0), w)
	_pelican = {"node": n, "wl": wl, "wr": wr, "state": "circle", "t": rng.randf_range(15, 30), "ang": 0.0,
		"c": Vector3(float(beach.shore_x) + 40.0, 0, 60.0), "dive_to": Vector3.ZERO}


func _tick_pelican(delta: float, t: float) -> void:
	var n: Node3D = _pelican["node"]
	_pelican["t"] = float(_pelican["t"]) - delta
	var wl: Node3D = _pelican["wl"]
	var wr: Node3D = _pelican["wr"]
	match str(_pelican["state"]):
		"circle":
			_pelican["ang"] = float(_pelican["ang"]) + delta * 0.25
			var a: float = _pelican["ang"]
			var c: Vector3 = _pelican["c"]
			var p := c + Vector3(cos(a) * 25.0, 22.0, sin(a) * 25.0)
			n.global_position = p
			n.look_at(p + Vector3(-sin(a), 0, cos(a)), Vector3.UP)
			n.rotate_object_local(Vector3.UP, PI)
			wl.rotation.z = sin(t * 2.0) * 0.2
			wr.rotation.z = -wl.rotation.z
			if float(_pelican["t"]) <= 0.0:
				_pelican["state"] = "dive"
				_pelican["dive_to"] = Vector3(p.x + 6.0, 0.0, p.z + 4.0)
		"dive":
			var tgt: Vector3 = _pelican["dive_to"]
			n.global_position = n.global_position.move_toward(tgt, delta * 24.0)
			n.look_at(tgt, Vector3.UP)
			n.rotate_object_local(Vector3.UP, PI)
			wl.rotation.z = 1.2
			wr.rotation.z = -1.2
			if n.global_position.distance_to(tgt) < 0.5:
				beach.splash(tgt, 1.0)
				beach.sfx_at("splash", tgt, 0.6)
				beach.register_log("pelican", "🐦 鹈鹕俯冲捕鱼")
				_pelican["state"] = "float"
				_pelican["t"] = 5.0
		"float":
			var p2 := n.global_position
			p2.y = beach.wave_height(p2.x, p2.z) + 0.2
			n.global_position = p2
			n.rotation = Vector3(0, n.rotation.y, 0)
			wl.rotation.z = 0.3
			wr.rotation.z = -0.3
			if float(_pelican["t"]) <= 0.0:
				_pelican["state"] = "circle"
				_pelican["t"] = rng.randf_range(20, 40)


func _make_plane() -> void:
	var n := Node3D.new()
	add_child(n)
	_box(n, Vector3(0.9, 0.9, 5.0), Vector3.ZERO, _m(ArtStyle.sw("white"), 0.4))
	_box(n, Vector3(7.0, 0.1, 1.2), Vector3(0, 0.3, 0.5), _m(ArtStyle.sw("signal_red"), 0.5))
	_box(n, Vector3(2.4, 0.08, 0.7), Vector3(0, 0.2, -2.3), _m(ArtStyle.sw("signal_red"), 0.5))
	var prop := _box(n, Vector3(1.6, 0.1, 0.05), Vector3(0, 0, 2.55), _m(ArtStyle.sw("ink")))
	prop.name = "Prop"
	# 横幅（拖在机尾后面）
	var banner := Label3D.new()
	banner.text = "🌊 欢迎来到星湾海岸 🌊"
	banner.font_size = 128
	banner.pixel_size = 0.03
	banner.outline_size = 16
	banner.modulate = ArtStyle.sw("navy")
	banner.outline_modulate = ArtStyle.sw("white")
	banner.double_sided = true
	banner.position = Vector3(0, -0.5, -16)
	banner.rotation.y = PI / 2
	n.add_child(banner)
	n.visible = false
	_plane = {"node": n, "t": rng.randf_range(60, 120), "active": false, "z": 0.0}


func _tick_plane(delta: float) -> void:
	var n: Node3D = _plane["node"]
	if not bool(_plane["active"]):
		_plane["t"] = float(_plane["t"]) - delta
		if float(_plane["t"]) <= 0.0 and int(State.hour_f()) in range(9, 18) and str(State.weather.get("kind", "")) not in ["rain", "storm"]:
			_plane["active"] = true
			_plane["z"] = -400.0
			n.visible = true
		return
	_plane["z"] = float(_plane["z"]) + 30.0 * delta
	n.global_position = Vector3(float(beach.shore_x) + 60.0, 45.0, float(_plane["z"]))
	n.rotation.y = 0.0
	(n.get_node("Prop") as Node3D).rotate_z(delta * 40.0)
	if float(_plane["z"]) > 400.0:
		_plane["active"] = false
		_plane["t"] = rng.randf_range(240, 480)
		n.visible = false


# ================================================================ 漂流木 / 海藻 / 潮池 ====
func _build_driftwood(_q: int) -> void:
	var wood := _m(Color(0.62, 0.55, 0.45), 0.95)
	var kelp := _m(ArtStyle.sw("forest").darkened(0.2), 0.9)
	for i in 14:
		var p := Vector3(float(beach.shore_x) - rng.randf_range(2, 10), 0.14, rng.randf_range(-190, 190))
		if i % 2 == 0:
			var log := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.12
			cm.bottom_radius = 0.16
			cm.height = rng.randf_range(1.2, 2.6)
			log.mesh = cm
			log.material_override = wood
			log.position = p
			log.rotation = Vector3(PI / 2, rng.randf() * TAU, 0)
			add_child(log)
		else:
			for k in 4:
				_box(self, Vector3(0.5, 0.03, 0.12), p + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), kelp, Vector3(0, rng.randf() * TAU, 0))
	# 潮池：低潮时露出（跟随潮汐显示）
	var pool_m := StandardMaterial3D.new()
	pool_m.albedo_color = Color(0.3, 0.6, 0.65, 0.7)
	pool_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pool_m.roughness = 0.05
	for i in 5:
		var n := Node3D.new()
		add_child(n)
		n.global_position = Vector3(float(beach.SHORE_BASE) + rng.randf_range(0.5, 3.0), 0.02, rng.randf_range(-170, 170))
		var w := MeshInstance3D.new()
		var cm2 := CylinderMesh.new()
		cm2.top_radius = rng.randf_range(0.8, 1.5)
		cm2.bottom_radius = cm2.top_radius
		cm2.height = 0.04
		w.mesh = cm2
		w.material_override = pool_m
		n.add_child(w)
		for k in 3:
			var a := TAU * k / 3.0
			var rock := _sph(n, 0.25, Vector3(cos(a) * cm2.top_radius, 0.05, sin(a) * cm2.top_radius), _m(ArtStyle.sw("stone_dark"), 0.9), Vector3(1.2, 0.6, 1.0))
			rock.name = "Rock"
		var star := _box(n, Vector3(0.18, 0.02, 0.05), Vector3(0.2, 0.03, 0.1), _m(ArtStyle.sw("orange")), Vector3(0, 0.6, 0))
		star.name = "Star"
		_tidepools.append(n)


func _tick_tidepools() -> void:
	# 退潮（水线后退 > 1.5 米）时露出
	var show: bool = float(beach.shore_x) > float(beach.SHORE_BASE) + 1.5
	for n in _tidepools:
		(n as Node3D).visible = show
	if show and not _tidepools.is_empty():
		var pp: Vector3 = beach.player_position()
		for n in _tidepools:
			if pp != Vector3.INF and pp.distance_to((n as Node3D).global_position) < 3.0:
				beach.register_log("tidepool", "🌊 退潮后的潮池")


# ================================================================ 交互 / 每帧 ====
func interact(p: Node3D) -> bool:
	var pos: Vector3 = p.global_position
	for s in _dig_spots:
		if pos.distance_to(s["pos"]) < 1.5:
			_dig(s, p)
			return true
	for s in _stalls:
		if pos.distance_to(s["pos"]) < 2.2:
			_visit_stall(s, p)
			return true
	return false


func tick(delta: float, night: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	_tick_balls(delta)
	_tick_prints(delta)
	_tick_kites(t)
	_tick_ships(delta, night, t)
	_tick_seal(delta, t)
	_tick_flyfish(delta)
	_tick_pelican(delta, t)
	_tick_plane(delta)
	_tick_tidepools()
	for m in _string_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = night * 3.0
	# 提示
	var pp: Vector3 = beach.player_position()
	_label.visible = false
	if pp == Vector3.INF or beach.is_busy():
		return
	for s in _dig_spots:
		if pp.distance_to(s["pos"]) < 1.5:
			_label.text = "✨ 沙子下面好像有东西（E 挖）"
			_label.global_position = (s["pos"] as Vector3) + Vector3(0, 1.2, 0)
			_label.visible = true
			return
	for s in _stalls:
		if pp.distance_to(s["pos"]) < 2.2:
			_label.text = str(s["label"])
			_label.global_position = (s["pos"] as Vector3) + Vector3(-1.4, 3.3, 0)
			_label.visible = true
			return
