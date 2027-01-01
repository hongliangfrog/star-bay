extends Node3D
## v27 星湾海岸（场景总控）：小镇东侧边缘的一片海。见 海滨场景_方案_v27.md
##   地形：滨海路 → 木栈步道 → 沙滩（沙地着色器，干湿过渡 + 浪线）→ 海面（Gerstner 波）
##   设施：牌坊、栈桥码头 + 游艇、排球场、遮阳伞 + 躺椅、救生塔、冰淇淋车、冲浪板架、沙堡、棕榈树、淋浴柱、垃圾桶
##   生物：sea_life.gd；人：beach_life.gd；游艇：yacht.gd
##   交互（E）：上 / 下游艇、加入排球 / 击球、买冰淇淋、躺椅晒太阳、堆沙堡、捡海星贝壳
##   下水：水深 > 1.2 米减速（游泳），> 3 米推回岸边
## 性能：玩家（或镜头）离海岸 > 260 米时生物与 NPC 停止更新。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")        # v82：海堤路灯占位
const ModelCache := preload("res://scripts/world/model_cache.gd")  # v82：海堤路灯模型
const SeaLife := preload("res://scripts/beach/sea_life.gd")
const BeachLife := preload("res://scripts/beach/beach_life.gd")
const Yacht := preload("res://scripts/beach/yacht.gd")

# 布局（世界坐标）
const OFFSET_X := 128.0        # v82：海滨整体东移，避开 CBD（海湾国际 / 创智中心 x=300、道路 x=340）
const WALK_X := 232.0 + OFFSET_X   # 木栈步道西沿
var shore_x := SHORE_BASE      # 水线（海面着色器 / 浮力 / 生物都以此为准）
const SAND_X0 := 238.0 + OFFSET_X
const Z0 := -200.0
const Z1 := 200.0
const DOCK_Z := -60.0

var main: Node3D
var sea_life: Node3D
var beach_life: Node3D
var yacht: Node3D
var ocean_mat: ShaderMaterial
var sand_mat: ShaderMaterial
var amp := 1.0
var court_center := Vector3(SAND_X0 + 16.0, 0.2, 30)  # v82：随沙滩东移（原 254 = 旧 SAND_X0 238 + 16）
var lounge_spots: Array = []   # [{pos, face}]
var castle_spots: Array = []
var lifeguard_seat := Vector3.ZERO
var icecream_pos := Vector3.ZERO
var _castles: Dictionary = {}  # key(Vector3) -> Node3D
var _picks: Array = []         # 可捡的海星 / 贝壳
var _hotspots: Array = []      # [{kind, pos, r, label}]
var _label: Label3D
var _focus: Dictionary = {}
var _awake := true
var _shells := 0
var _lounging := false
var _swim_warn := 0.0
var _splash_pool: Array = []
var _splash_i := 0
var _sfx: Node
# v28：子模块（钓鱼 / 珊瑚礁 + 浮潜 / 冲浪 / 杂项 / 事件 / 图鉴）
var fishing: Node3D
var reef: Node3D
var surf: Node3D
var extras: Node3D
var events: Node3D
var log_ui: Node
var bioluminescent := false          # 夜光海（beach_events 决定）
var tide := 0.0                      # 潮汐偏移（米，+ = 涨潮，水线往岸上推）
const SHORE_BASE := 272.0 + OFFSET_X
var dock_end := Vector3.ZERO


func _m(c: Color, r := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	return m


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	return mi


func _cyl(p: Node3D, rt: float, rb: float, h: float, pos: Vector3, m: Material, seg := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _solid(p: Node3D, s: Vector3, pos: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = s
	cs.shape = bs
	b.position = pos
	b.add_child(cs)
	p.add_child(b)


# ================================================================ 构建 ====
func setup(m: Node3D) -> void:
	main = m
	name = "Beach"
	add_to_group("beach")
	var q := int(Settings.quality)
	_build_ground(q)
	_build_ocean(q)
	_build_seawall()   # v82：海堤 + 木栈道 + 护栏 + 台阶口 + 路灯
	_build_boardwalk()
	_build_dock()
	_build_court()
	_build_lounges()
	_build_facilities()
	_build_palms()
	_build_splash_pool()
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 36
	_label.pixel_size = 0.007
	_label.outline_size = 10
	_label.modulate = ArtStyle.sw("gold")
	_label.visible = false
	add_child(_label)
	sea_life = SeaLife.new()
	sea_life.name = "SeaLife"
	add_child(sea_life)
	sea_life.setup(self, q)
	beach_life = BeachLife.new()
	beach_life.name = "BeachLife"
	add_child(beach_life)
	beach_life.setup(self, q)
	yacht = Yacht.new()
	add_child(yacht)
	yacht.setup(self, Vector3(shore_x + 22.0, 0.0, DOCK_Z + 5.0))
	yacht.exited.connect(_on_yacht_exit)
	# v28
	for pair in [["fishing", "res://scripts/beach/fishing.gd"], ["reef", "res://scripts/beach/reef.gd"], ["surf", "res://scripts/beach/surf.gd"],
			["extras", "res://scripts/beach/beach_extras.gd"], ["events", "res://scripts/beach/beach_events.gd"]]:
		var n: Node3D = load(pair[1]).new()
		n.name = str(pair[0]).capitalize()
		add_child(n)
		set(pair[0], n)
		n.call("setup", self, q)
	log_ui = load("res://scripts/beach/beach_log.gd").new()
	log_ui.name = "BeachLog"
	add_child(log_ui)
	log_ui.call("setup", self)


# ================================================================ v28 公共接口 ====
## 潮汐：一天两次（周期 12 游戏小时），振幅 4 米；返回当前水线 x
func tide_x() -> float:
	return shore_x


func _update_tide(delta: float) -> void:
	var h := State.hour_f()
	var want := sin(h / 12.0 * TAU) * 4.0
	tide = lerpf(tide, want, clampf(delta * 0.5, 0, 1))
	shore_x = SHORE_BASE - tide
	ocean_mat.set_shader_parameter("shore_x", shore_x)
	sand_mat.set_shader_parameter("shore_x", shore_x)
	ocean_mat.set_shader_parameter("glow", 1.0 if bioluminescent else 0.0)


## 图鉴登记（首次发现时提示）
func register_log(id: String, title: String, rare := false) -> void:
	if log_ui:
		log_ui.call("add", id, title, rare)


## 海滨范围内的额外按键（F 钓鱼 / G 浮潜 / B 图鉴）；返回 true 表示已处理
func on_key(key: int) -> bool:
	var pp := player_position()
	var in_area := driving_yacht() or (pp != Vector3.INF and pp.x > WALK_X - 10.0)
	if not in_area and not (reef and reef.get("diving")):
		return false
	match key:
		KEY_F:
			return fishing != null and fishing.call("toggle")
		KEY_G:
			return reef != null and reef.call("toggle_dive")
		KEY_B:
			if log_ui:
				log_ui.call("toggle")
				return true
	return false


func is_busy() -> bool:
	return (fishing != null and bool(fishing.get("active"))) or (reef != null and bool(reef.get("diving"))) or (surf != null and bool(surf.get("active")))


func _build_ground(q: int) -> void:
	# 沙滩（从步道到水下 12 米，入水部分向下倾斜，海面着色器透出浅滩）
	sand_mat = ShaderMaterial.new()
	sand_mat.shader = preload("res://shaders/sand.gdshader")
	sand_mat.set_shader_parameter("shore_x", shore_x)
	var sand := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(shore_x - SAND_X0 + 14.0, Z1 - Z0 + 40.0)
	pm.subdivide_width = 16
	pm.subdivide_depth = 8
	sand.mesh = pm
	sand.material_override = sand_mat
	sand.position = Vector3((SAND_X0 + shore_x + 14.0) / 2.0, 0.1, (Z0 + Z1) / 2.0)
	sand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sand)
	# 浅滩坡（水下的沙，倾斜伸入海里）
	var slope := MeshInstance3D.new()
	var sm := PlaneMesh.new()
	sm.size = Vector2(60.0, Z1 - Z0 + 40.0)
	slope.mesh = sm
	slope.material_override = sand_mat
	slope.position = Vector3(shore_x + 14.0 + 28.0, -3.0, (Z0 + Z1) / 2.0)
	slope.rotation.z = -0.1
	add_child(slope)
	# 碰撞：沙滩可走（到水线外 12 米）；草地到沙滩之间补地面
	_solid(self, Vector3(shore_x + 12.0 - 200.0, 2.0, Z1 - Z0 + 40.0), Vector3((200.0 + shore_x + 12.0) / 2.0, -0.85, (Z0 + Z1) / 2.0))
	# 沙丘：步道与沙滩之间几个低矮的沙堆 + 沙丘草
	var dune_m := _m(Color(0.9, 0.8, 0.62), 1.0)
	var grass_m := _m(ArtStyle.sw("sage"), 0.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = 27
	for i in 22:
		var z := Z0 + 10.0 + i * (Z1 - Z0 - 20.0) / 22.0 + rng.randf_range(-3, 3)
		if absf(z - DOCK_Z) < 10.0 or absf(z - court_center.z) < 12.0:
			continue
		var d := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = rng.randf_range(2.5, 4.5)
		s.height = s.radius * 0.6
		s.radial_segments = 12
		s.rings = 4
		d.mesh = s
		d.material_override = dune_m
		d.position = Vector3(SAND_X0 + 2.5, 0.0, z)
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(d)
		for k in 6:
			var g := _box(self, Vector3(0.05, rng.randf_range(0.5, 0.9), 0.05), Vector3(SAND_X0 + 2.5 + rng.randf_range(-2, 2), 0.7, z + rng.randf_range(-2, 2)),
				grass_m, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), false)
			g.name = "DuneGrass"


func _build_seawall() -> void:
	# v82：海堤（石砌墙，高出沙滩 0.6 米）+ 木栈道 + 护栏 + 台阶口 + 路灯，带碰撞
	# 剖面：海堤墙 x=350（高 1.2 米），木栈道 x 352~360 顶面 y=0.62，护栏在 x=360，台阶口每 40 米留 4 米缺口下到沙滩
	var stone := _m(ArtStyle.sw("slate").lightened(0.15), 0.9)
	var wood := _m(ArtStyle.sw("wood_light"), 0.75)
	var dark := _m(ArtStyle.sw("wood_dark"), 0.8)
	var root := Node3D.new()
	root.name = "Seawall"
	add_child(root)
	# 海堤墙（石砌，西侧面向城区）
	_box(root, Vector3(4.0, 1.2, Z1 - Z0 + 40.0), Vector3(350.0, 0.6, (Z0 + Z1) / 2.0), stone)
	_solid(root, Vector3(4.0, 1.2, Z1 - Z0 + 40.0), Vector3(350.0, 0.6, (Z0 + Z1) / 2.0))
	# 木栈道（x 352~360，顶面 y=0.62，带碰撞）
	_box(root, Vector3(8.0, 0.24, Z1 - Z0 + 40.0), Vector3(356.0, 0.5, (Z0 + Z1) / 2.0), wood)
	_solid(root, Vector3(8.0, 0.24, Z1 - Z0 + 40.0), Vector3(356.0, 0.5, (Z0 + Z1) / 2.0))
	# 护栏：x=360 处立柱（MultiMesh，每 2 米一根）+ 扶手横杆；台阶口（z = -160、-120、…每 40 米）留 4 米缺口
	var post_cols: Array = []
	var zc := Z0
	while zc <= Z1:
		var in_gap := false
		var gz := -160.0
		while gz <= Z1:
			if absf(zc - gz) < 2.0:
				in_gap = true
				break
			gz += 40.0
		if not in_gap:
			post_cols.append(Vector3(360.0, 0.62 + 0.55, zc))
		zc += 2.0
	if not post_cols.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.12, 1.1, 0.12)
		post_mesh.material = dark
		mm.mesh = post_mesh
		mm.instance_count = post_cols.size()
		for i in post_cols.size():
			mm.set_instance_transform(i, Transform3D(Basis(), post_cols[i]))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		root.add_child(mmi)
		# 扶手横杆：分段铺设，每段避开台阶口
		var seg_z := Z0
		while seg_z < Z1:
			var gap_next := Z1
			var gz2 := -160.0
			while gz2 <= Z1:
				if gz2 > seg_z + 0.5 and gz2 - 2.0 < gap_next:
					gap_next = gz2 - 2.0
				gz2 += 40.0
			var seg_end: float = minf(Z1, gap_next)
			if seg_end > seg_z + 0.5:
				_box(root, Vector3(0.12, 0.12, seg_end - seg_z), Vector3(360.0, 1.62, (seg_z + seg_end) / 2.0), dark)
			seg_z = seg_end + 4.0
	# 台阶：每个缺口 3 级（每级高 0.2、深 0.6），从栈道顶面 y 0.62 下到沙滩 y 0.1
	var gz3 := -160.0
	while gz3 <= Z1:
		for k in 3:
			_box(root, Vector3(0.6, 0.2, 4.0), Vector3(354.0 - k * 0.6, 0.62 - (k + 1) * 0.2, gz3), stone)
		_solid(root, Vector3(1.8, 0.6, 4.0), Vector3(353.4, 0.32, gz3))
		gz3 += 40.0
	# 路灯：每 20 米一盏，复用街灯模型，缺失时用 FX.cyl 画
	var zl := Z0 + 10.0
	while zl < Z1:
		var lamp := ModelCache.make("props", "street_lamp")
		if lamp == null:
			FX.cyl(root, 0.06, 0.08, 4.0, Vector3(356.0, 2.6, zl), _m(ArtStyle.sw("charcoal"), 0.4, 0.6), 8)
		else:
			lamp.position = Vector3(356.0, 0.62, zl)
			root.add_child(lamp)
		zl += 20.0


func _build_ocean(q: int) -> void:
	ocean_mat = ShaderMaterial.new()
	ocean_mat.shader = preload("res://shaders/ocean.gdshader")
	ocean_mat.set_shader_parameter("shore_x", shore_x)
	var o := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(900.0, 520.0)
	var sub: int = [64, 128, 200][clampi(q, 0, 2)]
	pm.subdivide_width = sub
	pm.subdivide_depth = int(sub * 0.6)
	o.mesh = pm
	o.material_override = ocean_mat
	o.position = Vector3(shore_x - 6.0 + 450.0, 0.0, 0.0)
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	o.name = "Ocean"
	# 顶点位移会超出原包围盒，扩大剔除边界
	o.extra_cull_margin = 4.0
	add_child(o)
	# 远海：更粗的一圈，接到雾里（不做位移，只着色）
	var far := MeshInstance3D.new()
	var fm := PlaneMesh.new()
	fm.size = Vector2(2400.0, 2400.0)
	far.mesh = fm
	far.material_override = ocean_mat
	far.position = Vector3(shore_x + 900.0 + 1150.0, -0.2, 0.0)
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(far)


func _build_boardwalk() -> void:
	var wood := _m(ArtStyle.sw("wood_light"), 0.75)
	var dark := _m(ArtStyle.sw("wood_dark"), 0.8)
	var root := Node3D.new()
	root.name = "Boardwalk"
	add_child(root)
	# 木栈道（沿 z，宽 5 米），木板 MultiMesh
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var plank := BoxMesh.new()
	plank.size = Vector3(5.0, 0.12, 0.32)
	plank.material = wood
	mm.mesh = plank
	var n := int((Z1 - Z0) / 0.36)
	mm.instance_count = n
	for i in n:
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(WALK_X + 2.5, 0.32, Z0 + i * 0.36)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	root.add_child(mmi)
	# 栏杆（海侧）+ 路灯
	_box(root, Vector3(0.1, 0.1, Z1 - Z0), Vector3(WALK_X + 5.0, 1.2, 0), dark)
	var lamp_m := _m(ArtStyle.sw("lamp_soft"))
	lamp_m.emission_enabled = true
	lamp_m.emission = ArtStyle.sw("lamp_warm")
	lamp_m.emission_energy_multiplier = 0.0
	set_meta("lamp_mat", lamp_m)
	var z := Z0 + 6.0
	while z < Z1:
		_box(root, Vector3(0.1, 1.0, 0.1), Vector3(WALK_X + 5.0, 0.8, z), dark)
		if int(z) % 24 == 0 or fmod(z - Z0, 24.0) < 3.0:
			_cyl(root, 0.06, 0.08, 4.0, Vector3(WALK_X + 0.3, 2.3, z), _m(ArtStyle.sw("charcoal"), 0.4, 0.6), 6)
			var bulb := _cyl(root, 0.25, 0.18, 0.4, Vector3(WALK_X + 0.3, 4.4, z), lamp_m, 8)
			bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		z += 3.0
	# 滨海路：x = 160 路东端延伸到步道（z = 0 中山路 / z = -80 两条）
	var road_m := _m(ArtStyle.sw("charcoal"), 0.9)
	for rz in [0.0, -80.0]:
		_box(root, Vector3(WALK_X - 164.0, 0.08, 9.0), Vector3((164.0 + WALK_X) / 2.0, 0.03, rz), road_m, Vector3.ZERO, false)
	# 牌坊"星湾海岸"
	var gate := Node3D.new()
	gate.position = Vector3(WALK_X - 2.0, 0, 0)
	root.add_child(gate)
	var white := _m(ArtStyle.sw("offwhite"), 0.6)
	var teal := _m(ArtStyle.sw("water"), 0.5)
	for s in [-1, 1]:
		_box(gate, Vector3(0.6, 6.0, 0.6), Vector3(0, 3.0, s * 5.0), white)
		_solid(gate, Vector3(0.6, 6.0, 0.6), Vector3(0, 3.0, s * 5.0))
	_box(gate, Vector3(0.8, 1.2, 11.5), Vector3(0, 6.3, 0), teal)
	var lbl := Label3D.new()
	lbl.text = "🌊 星 湾 海 岸 🌊"
	lbl.font_size = 110
	lbl.pixel_size = 0.014
	lbl.outline_size = 16
	lbl.position = Vector3(-0.45, 6.3, 0)
	lbl.rotation.y = -PI / 2
	gate.add_child(lbl)


func _build_dock() -> void:
	# 栈桥码头：从沙滩伸入海里 34 米，末端 T 形平台，系着游艇
	var root := Node3D.new()
	root.name = "Dock"
	add_child(root)
	var wood := _m(ArtStyle.sw("wood"), 0.8)
	var post := _m(ArtStyle.sw("wood_dark"), 0.9)
	var x0 := shore_x - 8.0
	var len_ := 34.0
	_box(root, Vector3(len_, 0.2, 3.2), Vector3(x0 + len_ / 2, 1.1, DOCK_Z), wood)
	_box(root, Vector3(4.0, 0.2, 12.0), Vector3(x0 + len_ + 1.0, 1.1, DOCK_Z), wood)
	_solid(root, Vector3(len_ + 6.0, 0.3, 3.2), Vector3(x0 + len_ / 2 + 2.0, 1.05, DOCK_Z))
	_solid(root, Vector3(4.0, 0.3, 12.0), Vector3(x0 + len_ + 1.0, 1.05, DOCK_Z))
	var k := 0.0
	while k <= len_:
		for s in [-1, 1]:
			_cyl(root, 0.15, 0.15, 4.0, Vector3(x0 + k, -0.8, DOCK_Z + s * 1.5), post, 6)
		k += 4.0
	# 缆桩 + 救生圈
	var ring_m := _m(ArtStyle.sw("signal_red"), 0.6)
	for s in [-1, 1]:
		_cyl(root, 0.18, 0.2, 0.5, Vector3(x0 + len_ + 2.5, 1.45, DOCK_Z + s * 5.0), _m(ArtStyle.sw("graphite"), 0.4, 0.6), 8)
	var tor := TorusMesh.new()
	tor.inner_radius = 0.25
	tor.outer_radius = 0.4
	var ring := MeshInstance3D.new()
	ring.mesh = tor
	ring.material_override = ring_m
	ring.position = Vector3(x0 + 10.0, 1.6, DOCK_Z + 1.62)
	ring.rotation.x = PI / 2
	root.add_child(ring)
	var sign := Label3D.new()
	sign.text = "🛥 星湾游艇码头"
	sign.font_size = 64
	sign.pixel_size = 0.012
	sign.outline_size = 12
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign.position = Vector3(x0 + 2.0, 3.2, DOCK_Z)
	root.add_child(sign)
	_hotspots.append({"kind": "yacht", "pos": Vector3(x0 + len_ + 1.0, 1.2, DOCK_Z + 4.0), "r": 4.5, "label": "🛥 星湾号（E 上船）"})
	_hotspots.append({"kind": "fish_spot", "pos": Vector3(x0 + len_ + 1.0, 1.2, DOCK_Z - 4.0), "r": 3.0, "label": "🎣 钓鱼点（E 抛竿）"})
	dock_end = Vector3(x0 + len_ + 1.0, 1.2, DOCK_Z)


func _build_court() -> void:
	var root := Node3D.new()
	root.name = "VolleyCourt"
	add_child(root)
	root.position = court_center
	var line := _m(ArtStyle.sw("white"), 0.6)
	# 边线（12 x 8 米，网在 x 中线，沿 z）
	for s in [-1, 1]:
		_box(root, Vector3(12.0, 0.02, 0.08), Vector3(0, -0.12, s * 4.0), line, Vector3.ZERO, false)
		_box(root, Vector3(0.08, 0.02, 8.0), Vector3(s * 6.0, -0.12, 0), line, Vector3.ZERO, false)
	var pole := _m(ArtStyle.sw("silver"), 0.3, 0.8)
	for s in [-1, 1]:
		_cyl(root, 0.05, 0.05, 2.6, Vector3(0, 1.1, s * 4.6), pole, 8)
	var net := StandardMaterial3D.new()
	net.albedo_color = Color(0.1, 0.1, 0.12, 0.55)
	net.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net.cull_mode = BaseMaterial3D.CULL_DISABLED
	_box(root, Vector3(0.02, 0.9, 9.2), Vector3(0, 1.9, 0), net, Vector3.ZERO, false)
	_box(root, Vector3(0.04, 0.06, 9.2), Vector3(0, 2.35, 0), line, Vector3.ZERO, false)
	_hotspots.append({"kind": "volley", "pos": court_center + Vector3(-7.0, 0, 0), "r": 4.0, "label": "🏐 沙滩排球（E 加入 / 退出）"})


func _build_lounges() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2727
	var cols := [ArtStyle.sw("coral"), ArtStyle.sw("water"), ArtStyle.sw("yellow"), ArtStyle.sw("pink"), ArtStyle.sw("mint")]
	var root := Node3D.new()
	root.name = "Lounges"
	add_child(root)
	var z := Z0 + 14.0
	while z < Z1 - 10.0:
		if absf(z - DOCK_Z) < 8.0 or absf(z - court_center.z) < 9.0:
			z += 9.0
			continue
		var x := rng.randf_range(SAND_X0 + 7.0, shore_x - 12.0)
		var c: Color = cols[rng.randi() % cols.size()]
		# 遮阳伞（伞面：8 瓣彩条圆锥）
		var um := _m(c, 0.8)
		var um2 := _m(ArtStyle.sw("white"), 0.8)
		_cyl(root, 0.04, 0.04, 2.6, Vector3(x, 1.3, z), _m(ArtStyle.sw("offwhite")), 6)
		for k in 8:
			var seg := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.02
			cm.bottom_radius = 1.4
			cm.height = 0.55
			cm.radial_segments = 3
			seg.mesh = cm
			seg.material_override = um if k % 2 == 0 else um2
			seg.position = Vector3(x, 2.65, z)
			seg.rotation.y = TAU * k / 8.0
			root.add_child(seg)
		# 两把躺椅 / 或毛巾
		for s in [-1, 1]:
			var lp := Vector3(x + 0.4, 0.2, z + s * 0.9)
			if rng.randf() < 0.6:
				var ch := Node3D.new()
				ch.position = lp
				root.add_child(ch)
				_box(ch, Vector3(1.8, 0.08, 0.6), Vector3(0, 0.3, 0), _m(ArtStyle.sw("offwhite"), 0.7))
				_box(ch, Vector3(0.6, 0.08, 0.6), Vector3(-0.95, 0.55, 0), _m(ArtStyle.sw("offwhite"), 0.7), Vector3(0, 0, -0.7))
				_box(ch, Vector3(1.7, 0.03, 0.55), Vector3(0, 0.36, 0), _m(c.lightened(0.2), 0.95))
				for sx in [-0.8, 0.8]:
					_box(ch, Vector3(0.05, 0.3, 0.55), Vector3(sx, 0.15, 0), _m(ArtStyle.sw("silver"), 0.3, 0.7))
			else:
				_box(root, Vector3(1.8, 0.02, 0.9), lp + Vector3(0, -0.08, 0), _m(c.lightened(0.1), 0.95), Vector3.ZERO, false)
			lounge_spots.append({"pos": lp, "face": PI / 2 if s > 0 else PI / 2})
			_hotspots.append({"kind": "lounge", "pos": lp, "r": 1.6, "label": "⛱ 躺椅（E 晒太阳）"})
		# 偶尔一个沙堡 / 冲浪板 / 小桶
		if rng.randf() < 0.35:
			var sc := Vector3(x + 3.0, 0.1, z + rng.randf_range(-2, 2))
			castle_spots.append(sc)
			_make_castle(sc, 0.4)
			_hotspots.append({"kind": "castle", "pos": sc, "r": 1.8, "label": "🏰 沙堡（E 堆高）"})
		z += rng.randf_range(9.0, 14.0)


func _make_castle(p: Vector3, h: float) -> void:
	var n := Node3D.new()
	n.position = p
	add_child(n)
	var sand := _m(Color(0.86, 0.74, 0.54), 1.0)
	_cyl(n, 0.5, 0.6, 0.3, Vector3(0, 0.15, 0), sand, 10)
	for k in 4:
		var a := TAU * k / 4.0
		var t := _cyl(n, 0.14, 0.17, 0.5, Vector3(cos(a) * 0.45, 0.4, sin(a) * 0.45), sand, 8)
		t.name = "Tower"
	_cyl(n, 0.25, 0.3, 0.6, Vector3(0, 0.55, 0), sand, 8).name = "Keep"
	var flag := _box(n, Vector3(0.02, 0.12, 0.18), Vector3(0, 1.0, 0.09), _m(ArtStyle.sw("signal_red")), Vector3.ZERO, false)
	flag.name = "Flag"
	n.scale = Vector3(1, h / 0.4, 1)
	_castles[p] = n


func grow_castle(p: Vector3, dh: float) -> void:
	var n = _castles.get(p)
	if n and is_instance_valid(n):
		(n as Node3D).scale.y = minf((n as Node3D).scale.y + dh, 2.2)


func _build_facilities() -> void:
	var root := Node3D.new()
	root.name = "Facilities"
	add_child(root)
	# 救生塔（高脚座 + 遮阳顶 + 红旗）
	var lt := Vector3(shore_x - 14.0, 0, 70.0)
	var white := _m(ArtStyle.sw("white"), 0.6)
	var red := _m(ArtStyle.sw("signal_red"), 0.6)
	for sx in [-0.8, 0.8]:
		for sz in [-0.8, 0.8]:
			_box(root, Vector3(0.12, 2.4, 0.12), lt + Vector3(sx, 1.2, sz), white)
	_box(root, Vector3(2.0, 0.12, 2.0), lt + Vector3(0, 2.4, 0), white)
	_box(root, Vector3(2.0, 0.8, 0.08), lt + Vector3(0, 2.8, -0.96), red)
	_box(root, Vector3(2.4, 0.1, 2.4), lt + Vector3(0, 3.9, 0), red)
	_box(root, Vector3(0.06, 1.8, 0.06), lt + Vector3(0.9, 4.7, 0.9), white)
	_box(root, Vector3(0.04, 0.5, 0.8), lt + Vector3(0.9, 5.3, 1.3), red, Vector3.ZERO, false).name = "LifeFlag"
	_solid(root, Vector3(2.0, 2.4, 2.0), lt + Vector3(0, 1.2, 0))
	lifeguard_seat = lt + Vector3(0, 2.5, 0)
	var ll := Label3D.new()
	ll.text = "🛟 救生站"
	ll.font_size = 56
	ll.pixel_size = 0.01
	ll.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	ll.position = lt + Vector3(0, 6.0, 0)
	root.add_child(ll)
	# 冰淇淋车（粉白条纹小货车 + 大甜筒招牌）
	icecream_pos = Vector3(SAND_X0 + 3.0, 0.2, -20.0)
	var ic := Node3D.new()
	ic.position = icecream_pos
	root.add_child(ic)
	var pink := _m(ArtStyle.sw("pink"), 0.4)
	_box(ic, Vector3(2.2, 1.9, 4.2), Vector3(0, 1.3, 0), white)
	_box(ic, Vector3(2.25, 0.35, 4.25), Vector3(0, 1.6, 0), pink)
	_box(ic, Vector3(0.05, 0.9, 2.0), Vector3(1.12, 1.6, 0.3), _m(ArtStyle.sw("ink"), 0.2))       # 售卖窗
	_box(ic, Vector3(0.6, 0.06, 2.2), Vector3(1.4, 1.1, 0.3), pink)
	for sz in [-1.4, 1.4]:
		for sx in [-1, 1]:
			var w := _cyl(ic, 0.36, 0.36, 0.25, Vector3(sx * 1.05, 0.36, sz), _m(ArtStyle.sw("ink")), 12)
			w.rotation.z = PI / 2
	_cyl(ic, 0.0, 0.35, 0.9, Vector3(0, 2.9, 0), _m(ArtStyle.sw("sand")), 10).rotation.x = PI
	var scoop := MeshInstance3D.new()
	var ss := SphereMesh.new()
	ss.radius = 0.42
	ss.height = 0.84
	scoop.mesh = ss
	scoop.material_override = pink
	scoop.position = Vector3(0, 3.5, 0)
	ic.add_child(scoop)
	_solid(ic, Vector3(2.2, 2.2, 4.2), Vector3(0, 1.1, 0))
	_hotspots.append({"kind": "icecream", "pos": icecream_pos + Vector3(1.8, 0, 0.3), "r": 2.2, "label": "🍦 冰淇淋车（E 来一支）"})
	# 冲浪板架 + 淋浴柱 + 垃圾桶
	var rack := Vector3(SAND_X0 + 5.0, 0.2, 50.0)
	_box(root, Vector3(0.3, 1.6, 3.0), rack + Vector3(0, 0.8, 0), _m(ArtStyle.sw("wood")))
	_hotspots.append({"kind": "surfrack", "pos": rack + Vector3(0.8, 0, 0), "r": 2.2, "label": "🏄 冲浪板架（E 取板去冲浪）"})
	var bcols := [ArtStyle.sw("coral"), ArtStyle.sw("cyan"), ArtStyle.sw("yellow"), ArtStyle.sw("mint")]
	for i in 4:
		_box(root, Vector3(0.08, 2.2, 0.55), rack + Vector3(0.25, 1.1, -1.1 + i * 0.73), _m(bcols[i], 0.4), Vector3(0, 0, -0.15))
	for sz in [-120.0, 10.0, 120.0]:
		_cyl(root, 0.08, 0.08, 2.6, Vector3(SAND_X0 + 1.0, 1.5, sz), _m(ArtStyle.sw("silver"), 0.3, 0.8), 8)
		_cyl(root, 0.2, 0.05, 0.12, Vector3(SAND_X0 + 1.25, 2.75, sz), _m(ArtStyle.sw("silver"), 0.3, 0.8), 8)
		_cyl(root, 0.35, 0.3, 0.9, Vector3(SAND_X0 + 1.0, 0.65, sz + 3.0), _m(ArtStyle.sw("water"), 0.6), 10)


func _build_palms() -> void:
	# 棕榈树：弯曲的分段树干 + 7 片下垂叶
	var rng := RandomNumberGenerator.new()
	rng.seed = 2777
	var trunk := _m(ArtStyle.sw("wood"), 0.9)
	var leaf := _m(ArtStyle.sw("leaf").darkened(0.05), 0.8)
	leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	var z := Z0 + 5.0
	while z < Z1:
		if absf(z) < 7.0:
			z += 8.0
			continue
		var base := Vector3(SAND_X0 + rng.randf_range(0.5, 4.5), 0.1, z)
		var tree := Node3D.new()
		tree.position = base
		tree.rotation.y = rng.randf() * TAU
		add_child(tree)
		var h := rng.randf_range(6.0, 9.0)
		var lean := rng.randf_range(0.05, 0.14)
		var p := Vector3.ZERO
		for k in 8:
			var seg := _cyl(tree, 0.17 - k * 0.01, 0.2 - k * 0.01, h / 8.0 + 0.05, p + Vector3(0, h / 16.0, 0), trunk, 7)
			seg.rotation.z = -lean * k * 0.5
			p += Vector3(sin(lean * k * 0.5) * h / 8.0, h / 8.0, 0)
		var crown := Node3D.new()
		crown.position = p
		crown.name = "Crown"
		tree.add_child(crown)
		for k in 7:
			var fr := Node3D.new()
			fr.rotation = Vector3(0, TAU * k / 7.0, 0)
			crown.add_child(fr)
			var lf := _box(fr, Vector3(0.6, 0.04, 3.0), Vector3(0, -0.4, 1.4), leaf, Vector3(0.45, 0, 0))
			lf.name = "Frond"
		# 椰子
		for k in 3:
			var cn := MeshInstance3D.new()
			var cs := SphereMesh.new()
			cs.radius = 0.16
			cs.height = 0.32
			cn.mesh = cs
			cn.material_override = _m(ArtStyle.sw("cocoa"), 0.7)
			cn.position = p + Vector3(cos(k * 2.1) * 0.25, -0.25, sin(k * 2.1) * 0.25)
			tree.add_child(cn)
		_solid(tree, Vector3(0.4, h, 0.4), Vector3(0, h / 2, 0))
		z += rng.randf_range(10.0, 18.0)


func _build_splash_pool() -> void:
	# 水花粒子池（海豚入水 / 冲浪摔 / 玩家下水）
	for i in 6:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.one_shot = true
		p.amount = 36
		p.lifetime = 0.9
		p.explosiveness = 0.9
		p.direction = Vector3(0, 1, 0)
		p.spread = 50.0
		p.initial_velocity_min = 3.0
		p.initial_velocity_max = 6.0
		p.gravity = Vector3(0, -12, 0)
		p.scale_amount_min = 0.2
		p.scale_amount_max = 0.5
		var q := QuadMesh.new()
		q.size = Vector2(0.35, 0.35)
		var qm := StandardMaterial3D.new()
		qm.albedo_color = Color(0.95, 0.98, 1.0, 0.8)
		qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		q.material = qm
		p.mesh = q
		add_child(p)
		_splash_pool.append(p)


# ================================================================ 公共接口（生物 / 游艇 / NPC 调用）====
## 海面高度：与 ocean.gdshader 的 4 组 Gerstner 波一致（只取竖直分量，忽略水平位移带来的微小误差）
const WAVES := [[0.9, 0.3, 38.0, 0.22], [0.6, -0.7, 21.0, 0.18], [1.0, 0.1, 11.0, 0.14], [0.3, 0.95, 6.5, 0.10]]


func wave_height(x: float, z: float) -> float:
	var t := Time.get_ticks_msec() / 1000.0   # 着色器 TIME 与引擎启动时间同步（近似）
	var shore_k := lerpf(0.25, 1.0, clampf((x - shore_x) / 40.0, 0.0, 1.0))
	var y := 0.0
	for w in WAVES:
		var d := Vector2(float(w[0]), float(w[1])).normalized()
		var k := TAU / float(w[2])
		var c := sqrt(9.8 / k)
		var a := float(w[3]) / k * amp
		y += a * sin(k * (d.x * x + d.y * z - c * t))
	return y * shore_k


func splash(p: Vector3, s := 1.0) -> void:
	if _splash_pool.is_empty():
		return
	var e: CPUParticles3D = _splash_pool[_splash_i]
	_splash_i = (_splash_i + 1) % _splash_pool.size()
	e.global_position = p
	e.initial_velocity_max = 6.0 * s
	e.restart()


func sfx_at(kind: String, p: Vector3, vol := 1.0) -> void:
	if _sfx == null:
		_sfx = get_tree().get_first_node_in_group("sfx")
	if _sfx == null:
		return
	var pp = player_position()
	if pp != Vector3.INF and (pp as Vector3).distance_to(p) > 80.0:
		return
	if _sfx.has_method("play"):
		_sfx.play(kind, vol)


func boat_position() -> Vector3:
	return yacht.global_position if yacht and yacht.driver != null else Vector3.INF


func player_position() -> Vector3:
	var p = _player()
	return (p as Node3D).global_position if p else Vector3.INF


func register_pick(n: Node3D) -> void:
	_picks.append(n)


func _player():
	var life = main.get("life") if main else null
	return life.player if life and life.active else null


# ================================================================ 交互 ====
## E 键：返回 true 表示已处理
func interact() -> bool:
	var p = _player()
	if p == null and not (reef and reef.get("diving")):
		return false
	# v28：进行中的活动优先（钓鱼收杆 / 浮潜开宝箱或上浮 / 冲浪下板）
	for sub in [fishing, reef, surf]:
		if sub and sub.call("interact"):
			return true
	if p == null:
		return false
	# 在船上：E = 下船
	if yacht and yacht.driver != null:
		yacht.leave()
		return true
	if extras and extras.call("interact", p):
		return true
	if events and events.call("interact", p):
		return true
	if _lounging:
		_lounging = false
		p.set_meta("seated", false)
		p.set_meta("anim_lock", "")
		p.avatar.set_local_anim("idle")
		return true
	# 排球进行中：E 击球
	if beach_life and beach_life.player_in_game and beach_life.player_hit(p):
		return true
	var pos: Vector3 = p.global_position
	# 捡海星 / 贝壳
	for n in _picks:
		if is_instance_valid(n) and (n as Node3D).visible and (n as Node3D).global_position.distance_to(pos) < 1.4:
			(n as Node3D).visible = false
			_shells += 1
			var what := "海星" if str(n.get_meta("pick", "")) == "starfish" else "贝壳"
			Juice.float_text(pos + Vector3(0, 2.2, 0), "🐚 捡到%s（收藏 %d）" % [what, _shells], ArtStyle.sw("gold"), 38)
			sfx_at("chime", pos, 0.6)
			p.avatar.set_local_anim("lift")
			# 10 分钟后被浪冲回来
			get_tree().create_timer(600.0).timeout.connect(func():
				if is_instance_valid(n):
					(n as Node3D).visible = true)
			return true
	if _focus.is_empty():
		return false
	match str(_focus["kind"]):
		"yacht":
			if yacht.can_board(pos) or pos.distance_to(_focus["pos"]) < 8.0:
				_board(p)
		"surfrack":
			if surf:
				surf.call("start", p)
		"fish_spot":
			if fishing:
				fishing.call("toggle")
		"volley":
			beach_life.toggle_player(p)
		"icecream":
			State.toast.emit("🍦 买了一支海盐冰淇淋，凉快！", "ok")
			# 与自动售货机一致：只上报进度（服务器没有小额消费接口，不凭空扣钱，保持经济守恒）
			TownClient.send({"type": "progress_ping", "what": "icecream"})
			p.avatar.set_local_anim("drink")
			p.set_meta("anim_lock", "drink")
			get_tree().create_timer(3.0).timeout.connect(func():
				if is_instance_valid(p):
					p.set_meta("anim_lock", ""))
			sfx_at("chime", pos, 0.7)
		"lounge":
			_lounging = true
			p.global_position = (_focus["pos"] as Vector3) + Vector3(0, 0.35, 0)
			p.avatar.rotation.y = PI / 2
			p.set_meta("seated", true)
			p.set_meta("anim_lock", "sleep")
			p.avatar.set_local_anim("sleep")
			State.toast.emit("☀ 躺在沙滩椅上晒太阳……（再按 E 起身）", "info")
		"castle":
			grow_castle(_focus["pos"], 0.2)
			p.avatar.set_local_anim("work")
			Juice.sparkle((_focus["pos"] as Vector3) + Vector3(0, 1, 0), ArtStyle.sw("sand"))
	return true


func _board(p: Node3D) -> void:
	yacht.enter(p)
	p.set_meta("on_yacht", true)
	p.set("driving", true)          # 玩家控制器停止移动 / 输入（与开车一致）
	p.velocity = Vector3.ZERO
	if p.get("avatar"):
		p.avatar.visible = false
	sfx_at("door", p.global_position, 0.8)


func _on_yacht_exit(out: Vector3) -> void:
	var p = _player()
	if p == null:
		return
	p.global_position = out
	p.velocity = Vector3.ZERO
	p.set_meta("on_yacht", false)
	p.set("driving", false)
	if p.get("avatar"):
		p.avatar.visible = true
	var cam = p.get("cam")
	if cam is Camera3D:
		(cam as Camera3D).current = true
	State.set_meta("speed_lines", 0.0)


func driving_yacht() -> bool:
	return yacht != null and yacht.driver != null


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var ref: Vector3 = cam.global_position if cam else Vector3.ZERO
	var pp := player_position()
	if pp != Vector3.INF:
		ref = pp
	# 离海岸 260 米以内才更新生物 / NPC
	var near := ref.x > shore_x - 260.0 or driving_yacht()
	if near != _awake:
		_awake = near
		sea_life.visible = near
		beach_life.visible = near
	var env = main.get("env") if main else null
	var night: float = float(env.night) if env else 0.0
	var wet: float = float(env.wet) if env else 0.0
	var kind := str(State.weather.get("kind", "sunny"))
	var wind := float(State.weather.get("wind", 0.2))
	# 浪高：风 + 暴雨
	var want_amp := 0.7 + wind * 1.2 + (0.8 if kind == "storm" else (0.3 if kind == "rain" else 0.0))
	amp = lerpf(amp, want_amp, clampf(delta * 0.2, 0, 1))
	ocean_mat.set_shader_parameter("amp", amp)
	ocean_mat.set_shader_parameter("night", night * 0.85)
	ocean_mat.set_shader_parameter("wet", wet)
	sand_mat.set_shader_parameter("rain", wet)
	sand_mat.set_shader_parameter("night", night * 0.8)
	var lm = get_meta("lamp_mat", null)
	if lm:
		(lm as StandardMaterial3D).emission_energy_multiplier = clampf((night - 0.25) / 0.5, 0.0, 1.0) * 3.0
	_update_tide(delta)
	if not _awake:
		return
	sea_life.tick(delta, night)
	beach_life.tick(delta, State.hour_f(), kind in ["rain", "storm"])
	for sub in [fishing, reef, surf, extras, events]:
		if sub:
			sub.call("tick", delta, night)
	if is_busy():
		_label.visible = false
		return
	_update_focus(pp)
	_swim_check(delta)


func _update_focus(pp: Vector3) -> void:
	_focus = {}
	if pp == Vector3.INF or driving_yacht():
		_label.visible = false
		return
	var best := 999.0
	for h in _hotspots:
		var d := pp.distance_to(h["pos"])
		if d < float(h["r"]) and d < best:
			best = d
			_focus = h
	if _lounging:
		_label.text = "☀ 再按 E 起身"
		_label.global_position = pp + Vector3(0, 2.4, 0)
		_label.visible = true
		return
	if not _focus.is_empty():
		_label.text = str(_focus["label"])
		_label.global_position = (_focus["pos"] as Vector3) + Vector3(0, 2.6, 0)
		_label.visible = true
		return
	# 海星 / 贝壳提示
	for n in _picks:
		if is_instance_valid(n) and (n as Node3D).visible and (n as Node3D).global_position.distance_to(pp) < 1.4:
			_label.text = "🐚 E 捡起" + ("海星" if str(n.get_meta("pick", "")) == "starfish" else "贝壳")
			_label.global_position = (n as Node3D).global_position + Vector3(0, 1.0, 0)
			_label.visible = true
			return
	_label.visible = false


## 下水：浅水减速（游泳动作），深水推回岸边
func _swim_check(delta: float) -> void:
	var p = _player()
	if p == null or driving_yacht() or p.get_meta("on_yacht", false):
		return
	var pos: Vector3 = p.global_position
	var into := pos.x - shore_x
	_swim_warn -= delta
	if into <= 0.5:
		if p.has_meta("swimming"):
			p.remove_meta("swimming")
			p.set_meta("anim_lock", "")
		return
	# 码头上不算下水
	if absf(pos.z - DOCK_Z) < 2.0 and pos.y > 0.9:
		return
	if not p.has_meta("swimming"):
		p.set_meta("swimming", true)
		splash(Vector3(pos.x, 0.1, pos.z), 0.7)
		sfx_at("splash", pos, 0.6)
	p.velocity.x *= 0.55
	p.velocity.z *= 0.55
	if into > 3.0:
		p.set_meta("anim_lock", "jog")
	if into > 10.0:
		p.global_position.x = shore_x + 9.5
		p.velocity = Vector3.ZERO
		if _swim_warn <= 0.0:
			_swim_warn = 4.0
			State.toast.emit("🌊 水太深了——去码头坐游艇吧", "info")
