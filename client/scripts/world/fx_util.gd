extends RefCounted
## v37 公用小工具（v37~v55 新系统共用）：材质 / 基础网格 / 标签 / 玩家查询 / 存档读写。
## 全部 static，preload 后直接调用：const FX := preload("res://scripts/world/fx_util.gd")

const ArtStyle := preload("res://scripts/core/art_style.gd")

## v37~v55 新系统脚本（main 统一挂载，文件存在才挂）
const EXTRA_SYSTEMS := [
	"res://scripts/world/night_city.gd", "res://scripts/world/river_life.gd", "res://scripts/world/performers.gd",
	"res://scripts/world/city_cats.gd", "res://scripts/world/sky_traffic.gd", "res://scripts/world/fun_park.gd",
	"res://scripts/world/treasure_hunt.gd", "res://scripts/world/daily_board.gd", "res://scripts/world/season_decor.gd",
	"res://scripts/world/stargazing.gd", "res://scripts/world/kites.gd", "res://scripts/world/player_fx.gd",
	"res://scripts/world/street_pianos.gd", "res://scripts/world/perf_governor.gd",
	"res://scripts/story/story_director.gd", "res://scripts/story/chapter_card.gd",
	"res://scripts/combat/combo_meter.gd", "res://scripts/world/city_routes.gd",
	"res://scripts/world/cbd.gd",
	"res://scripts/ui/life_panels_v82.gd",   # v82：人生经营面板（钱包/零工/我的家/我的事业，M 键）
	"res://scripts/world/city_elements.gd",   # v82：I9 城市元素 60 种（§9.3，节点名 CityElements，setup 内自命名）
	"res://scripts/world/distance_cull.gd",   # v83：小物件按尺寸设可见距离（性能，G2）
	"res://scripts/world/auto_solid.gd",      # 1.2：看得见却能穿过去的东西自动补碰撞（树干 / 柱子 / 摊位……）
]
## 1.2：冒险线停放（features.adventure=false）时隐藏、停更、不响应按键的节点名（main._park_adventure）。
## 节点照常创建和 setup（别处的引用不会变成 null），只是不显示、不处理、不进 E 键链。
const ADVENTURE_NODES := ["Adventure", "MythRealm", "SagaHub", "Invasion", "WarDamage", "RobotBuddy", "StreetRobots",
	"Rooftops", "Treasure", "CityRoutes", "SkyTraffic", "ComboMeter"]
static func parked(n: Node) -> bool:
	return n != null and n.has_meta("parked")
## 进入室内时隐藏并停更的节点名（main.set_indoor）
const OUTDOOR_ONLY := ["StreetRobots", "AmbientLife", "Festivals", "CheckIns", "WeatherFX", "NightCity", "RiverLife",
	"Performers", "CityCats", "SkyTraffic", "FunPark", "Treasure", "SeasonDecor", "Stargazing", "Kites", "PlayerFX", "Pianos", "CityRoutes", "CBD",
	"CityElements"]   # v82：I9 户外装饰系统，进室内隐藏（§9.3 L676）
## E 键依次尝试 try_interact() 的节点名（life_mode）
const E_CHAIN := ["StoryDirector", "MiniGames", "CheckIns", "Festivals", "NightCity", "RiverLife", "Performers", "CityCats", "FunPark", "CBD",
	"Treasure", "DailyBoard", "SeasonDecor", "CityRoutes", "Stargazing", "Kites", "Pianos", "RobotBuddy",
	"CityElements"]   # v82：I9 接 E 键链末尾（风筝摊前序已有 Kites 响应，CityElements 内部同序兼容；kite/sit/atm/food 分发）


static func mat(c: Color, r := 0.6, e := 0.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


## 加法混合的发光面片材质（光晕 / 霓虹辉光）
static func glow_mat(c: Color, tex: Texture2D = null, billboard := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	m.albedo_texture = tex if tex else radial_tex()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	return m


static var _radial: GradientTexture2D


## 径向渐变贴图（中心白 → 边缘透明），缓存复用
static func radial_tex() -> GradientTexture2D:
	if _radial:
		return _radial
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	_radial = GradientTexture2D.new()
	_radial.gradient = g
	_radial.fill = GradientTexture2D.FILL_RADIAL
	_radial.fill_from = Vector2(0.5, 0.5)
	_radial.fill_to = Vector2(1.0, 0.5)
	_radial.width = 64
	_radial.height = 64
	return _radial


static func box(p: Node, s: Vector3, pos: Vector3, m: Material, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	return mi


static func sphere(p: Node, r: float, pos: Vector3, m: Material, seg := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg
	s.rings = maxi(4, seg / 2)
	mi.mesh = s
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


static func cyl(p: Node, r_top: float, r_bot: float, h: float, pos: Vector3, m: Material, seg := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = seg
	mi.mesh = c
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


static func label(p: Node, text: String, pos: Vector3, size := 48, col := Color.WHITE, fixed_y := true) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.01
	l.outline_size = 10
	l.modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y if fixed_y else BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos
	p.add_child(l)
	return l


## 生活模式下的玩家（非生活模式 / 未激活返回 null）
static func player(main: Node) -> Node3D:
	if main == null:
		return null
	var life = main.get("life")
	if life and life.active and life.player:
		return life.player
	return null


static func cam_pos(n: Node) -> Vector3:
	var cam := n.get_viewport().get_camera_3d() if n.is_inside_tree() else null
	return cam.global_position if cam else Vector3.ZERO


## 最近一项（items 为 Dictionary 数组，含 "pos": Vector3）；超出 r 返回 {}
static func nearest(items: Array, p: Vector3, r: float) -> Dictionary:
	var best: Dictionary = {}
	var bd := r
	for it in items:
		var d := p.distance_to(it["pos"])
		if d < bd:
			bd = d
			best = it
	return best


static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var j = JSON.parse_string(FileAccess.get_file_as_string(path))
	return j if j is Dictionary else {}


static func write_json(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))


static func sfx(n: Node, name: String, pitch := 1.0) -> void:
	var s = n.get_tree().get_first_node_in_group("sfx") if n.is_inside_tree() else null
	if s:
		s.play(name, pitch)


## v44：发 progress_ping 并广播给本地监听者（每日委托板）
static func ping(main: Node, what: String) -> void:
	TownClient.send({"type": "progress_ping", "what": what})
	var db = main.get_node_or_null("DailyBoard") if main else null
	if db and db.has_method("on_ping"):
		db.on_ping(what)


## 通知探索手册检查新印章
static func stamp_check(main: Node) -> void:
	var life = main.get("life") if main else null
	var el = life.get("explore_log") if life else null
	if el:
		el.check()


## 地图上的建筑（kinds 为空返回全部）
static func buildings(kinds: Array = []) -> Array:
	var out: Array = []
	for b in State.buildings.values():
		if kinds.is_empty() or str(b.get("kind", "")) in kinds:
			out.append(b)
	return out


## 建筑正门朝向的单位向量
static func facing_vec(b: Dictionary) -> Vector3:
	return {"S": Vector3(0, 0, 1), "N": Vector3(0, 0, -1), "E": Vector3(1, 0, 0), "W": Vector3(-1, 0, 0)}.get(str(b.get("facing", "S")), Vector3(0, 0, 1))


static func plaza_center() -> Vector3:
	for b in State.buildings.values():
		if str(b.get("kind", "")) == "plaza":
			return Vector3(float(b["x"]), 0, float(b["z"]))
	return Vector3(-40, 0, -40)


static func park_centers() -> Array:
	var out: Array = []
	for b in State.buildings.values():
		if str(b.get("kind", "")) in ["park", "pocket_park"]:
			out.append(Vector3(float(b["x"]), 0, float(b["z"])))
	return out
