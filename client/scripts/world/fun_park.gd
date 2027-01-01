extends Node3D
## v42 星湾游乐园：在摩天轮"星湾之眼"旁加旋转木马 + 棉花糖车 + 灯串；E 乘坐摩天轮（一圈 60 秒，舱内镜头俯瞰全城）/ 骑木马（30 秒）。
## 乘坐方式参照 rail.gd：独立 Camera3D，隐藏玩家并停物理，结束时 player.make_current()。只发 progress_ping。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const Landmarks := preload("res://scripts/world/landmarks.gd")
const SAVE := "user://funpark.json"

const WHEEL_BASE := Vector3(120, 0, Landmarks.RIVER_Z - Landmarks.RIVER_W / 2 - Landmarks.BANK_W - 20)
const WHEEL_R := 22.0
const WHEEL_HUB_Y := WHEEL_R + 4.0

var main: Node
var _root: Node3D
var _carousel: Node3D
var _horses: Array = []
var _carousel_lights: Array = []
var _bulbs: Array = []
var _label: Label3D
var _cam: Camera3D
var _ride := ""                # "" / "wheel" / "carousel"
var _ride_t := 0.0
var _ride_len := 0.0
var _horse_i := 0
var _built := false
var _save: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _music_t := 0.0

var carousel_pos: Vector3:
	get:
		return WHEEL_BASE + Vector3(-26, 0.2, 2)
var wheel_gate: Vector3:
	get:
		return WHEEL_BASE + Vector3(0, 0.2, 11)
var candy_pos: Vector3:
	get:
		return WHEEL_BASE + Vector3(-14, 0.2, 14)


func setup(m: Node) -> void:
	main = m
	name = "FunPark"
	_rng.seed = 4201
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


# ================================================================ 构建 ====
func _build() -> void:
	_built = true
	_root = Node3D.new()
	_root.name = "FunParkDecor"
	add_child(_root)
	_build_carousel()
	# 棉花糖车（E 买：只 ping）
	var cn := Node3D.new()
	_root.add_child(cn)
	cn.global_position = candy_pos
	FX.box(cn, Vector3(1.6, 1.0, 0.9), Vector3(0, 0.7, 0), FX.mat(ArtStyle.sw("pink"), 0.6))
	FX.cyl(cn, 0.5, 0.5, 0.25, Vector3(0, 1.35, 0), FX.mat(ArtStyle.sw("silver"), 0.3, 0.0, 0.7))
	for k in 3:
		FX.sphere(cn, 0.22, Vector3(-0.5 + k * 0.5, 1.9, 0.3), FX.mat([Color(1, 0.75, 0.88), Color(0.7, 0.85, 1.0), Color(1, 0.95, 0.7)][k], 0.95), 8)
		FX.box(cn, Vector3(0.02, 0.4, 0.02), Vector3(-0.5 + k * 0.5, 1.6, 0.3), FX.mat(ArtStyle.sw("wood_light"), 0.9), false)
	FX.label(cn, "🍭 棉花糖", Vector3(0, 2.6, 0), 48, Color(1.3, 1.0, 1.2))
	# 园区灯串（摩天轮入口 → 木马 → 棉花糖）
	var pts := [wheel_gate + Vector3(0, 3.2, 0), candy_pos + Vector3(0, 3.2, 0), carousel_pos + Vector3(6, 4.0, 4)]
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		for k in 14:
			var tt := (k + 0.5) / 14.0
			var p := a.lerp(b, tt) - Vector3(0, sin(tt * PI) * 0.8, 0)
			var bm := FX.mat(Color.from_hsv(fmod(k * 0.13, 1.0), 0.6, 1.0), 0.3, 0.0)
			FX.sphere(_root, 0.09, p, bm, 6).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_bulbs.append(bm)
	for p in pts:
		FX.cyl(_root, 0.08, 0.1, (p as Vector3).y, Vector3((p as Vector3).x, (p as Vector3).y / 2, (p as Vector3).z), FX.mat(ArtStyle.sw("charcoal"), 0.4), 6)
	# 摩天轮售票亭
	var gn := Node3D.new()
	_root.add_child(gn)
	gn.global_position = wheel_gate
	FX.box(gn, Vector3(2.0, 2.4, 1.6), Vector3(2.4, 1.2, 0), FX.mat(ArtStyle.sw("sky"), 0.5))
	FX.box(gn, Vector3(2.3, 0.2, 1.9), Vector3(2.4, 2.5, 0), FX.mat(ArtStyle.sw("white"), 0.5))
	FX.label(gn, "🎡 星湾之眼 · 入口", Vector3(0, 3.2, 0), 48, Color(1.2, 1.1, 1.3))


func _build_carousel() -> void:
	_carousel = Node3D.new()
	_root.add_child(_carousel)
	_carousel.global_position = carousel_pos
	var gold := FX.mat(ArtStyle.sw("gold"), 0.3, 0.3, 0.7)
	FX.cyl(_carousel, 6.2, 6.4, 0.5, Vector3(0, 0.25, 0), FX.mat(ArtStyle.sw("paper"), 0.6), 32)
	# 转盘（旋转部分）
	var spin := Node3D.new()
	spin.name = "Spin"
	_carousel.add_child(spin)
	FX.cyl(spin, 5.8, 5.8, 0.2, Vector3(0, 0.6, 0), FX.mat(ArtStyle.sw("wood_light"), 0.7), 32)
	FX.cyl(spin, 1.1, 1.1, 4.6, Vector3(0, 2.9, 0), FX.mat(ArtStyle.sw("pink"), 0.4), 16)
	# 顶棚：条纹锥
	for k in 12:
		var a := TAU * k / 12.0
		var seg := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(3.2, 2.0, 0.08)
		seg.mesh = pr
		seg.material_override = FX.mat(ArtStyle.sw("signal_red") if k % 2 == 0 else ArtStyle.sw("white"), 0.6)
		seg.position = Vector3(cos(a) * 3.0, 6.1, sin(a) * 3.0)
		seg.rotation = Vector3(0.95, -a + PI / 2, 0)
		spin.add_child(seg)
	FX.cyl(spin, 6.2, 6.2, 0.35, Vector3(0, 5.25, 0), gold, 32)
	FX.sphere(spin, 0.4, Vector3(0, 7.3, 0), gold, 10)
	# 顶沿灯泡
	for k in 24:
		var a := TAU * k / 24.0
		var bm := FX.mat(Color(1.0, 0.85, 0.5), 0.3, 0.0)
		FX.sphere(spin, 0.1, Vector3(cos(a) * 6.25, 5.05, sin(a) * 6.25), bm, 6).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_carousel_lights.append(bm)
	# 木马 ×8（杆 + 身体 + 头）
	for k in 8:
		var a := TAU * k / 8.0
		var hn := Node3D.new()
		hn.position = Vector3(cos(a) * 4.2, 0, sin(a) * 4.2)
		hn.rotation.y = -a
		spin.add_child(hn)
		FX.cyl(hn, 0.05, 0.05, 4.6, Vector3(0, 2.9, 0), gold, 6)
		var body := Node3D.new()
		body.name = "Body"
		hn.add_child(body)
		var col: Color = [ArtStyle.sw("white"), ArtStyle.sw("sand"), ArtStyle.sw("sky"), ArtStyle.sw("pink")][k % 4]
		var bm := FX.mat(col, 0.5)
		FX.box(body, Vector3(0.45, 0.5, 1.3), Vector3(0, 0, 0), bm)
		FX.box(body, Vector3(0.3, 0.6, 0.3), Vector3(0, 0.4, 0.6), bm).rotation.x = -0.4
		FX.box(body, Vector3(0.28, 0.28, 0.5), Vector3(0, 0.7, 0.8), bm)
		FX.box(body, Vector3(0.06, 0.4, 0.4), Vector3(0, 0.62, 0.45), FX.mat(ArtStyle.sw("gold"), 0.4)).rotation.x = -0.3     # 鬃毛
		for lx in [-0.15, 0.15]:
			for lz in [-0.45, 0.45]:
				FX.box(body, Vector3(0.1, 0.6, 0.1), Vector3(lx, -0.5, lz), bm).rotation.x = 0.4 if lz > 0 else -0.3
		FX.box(body, Vector3(0.5, 0.08, 0.5), Vector3(0, 0.28, -0.05), FX.mat(ArtStyle.sw("signal_red"), 0.5))       # 鞍
		_horses.append(hn)
	FX.label(_carousel, "🎠 旋转木马", Vector3(0, 8.4, 0), 64, Color(1.3, 1.1, 0.8))
	var l := OmniLight3D.new()
	l.omni_range = 14.0
	l.light_color = Color(1.0, 0.8, 0.55)
	l.shadow_enabled = false
	l.position = Vector3(0, 4.5, 0)
	l.name = "Light"
	_carousel.add_child(l)


# ================================================================ 乘坐 ====
func _life():
	return main.get("life") if main else null


func _start_ride(kind: String) -> void:
	var life = _life()
	if life == null or life.player == null:
		return
	# v80：剧情关卡 / 保卫战进行中不能上游乐设施（否则玩家被隐藏后关卡结束无法恢复）
	var sd = main.get_node_or_null("StoryDirector")
	var inv = main.get("invasion")
	if (sd and sd.active()) or (inv and inv.active):
		State.toast.emit("现在有更要紧的事……", "info")
		return
	_ride = kind
	_ride_t = 0.0
	_ride_len = 60.0 if kind == "wheel" else 30.0
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 62.0
		add_child(_cam)
	_cam.current = true
	life.player.visible = false
	life.player.set_physics_process(false)
	_horse_i = _rng.randi() % _horses.size()
	State.toast.emit("🎡 摩天轮缓缓升起……（E 提前下来）" if kind == "wheel" else "🎠 叮叮当当，木马转起来啦（E 下来）", "info")
	var sfx = get_tree().get_first_node_in_group("sfx")
	if sfx and sfx.has_method("play_melody"):
		sfx.play_melody([7, 12, 16, 12, 7, 12, 16, 19, 16, 12], 0.22)
	_save[kind] = int(_save.get(kind, 0)) + 1
	FX.write_json(SAVE, _save)
	FX.ping(main, "ride_" + kind)
	FX.stamp_check(main)


func _end_ride() -> void:
	var life = _life()
	var back: Vector3 = wheel_gate if _ride == "wheel" else carousel_pos + Vector3(0, 0, 7.5)
	_ride = ""
	if life and life.player:
		life.player.visible = true
		life.player.set_physics_process(true)
		life.player.place_safely(back + Vector3(0, 0.5, 0))       # v80
		life.player.make_current()
	State.toast.emit("欢迎下次再来～", "info")


func riding() -> bool:
	return _ride != ""


func try_interact() -> bool:
	if _ride != "":
		_end_ride()
		return true
	var life = _life()
	if life and life.interior and life.interior.inside:
		return false
	var p := FX.player(main)
	if p == null or not _built:
		return false
	var pp := p.global_position
	if pp.distance_to(wheel_gate) < 3.0:
		_start_ride("wheel")
		return true
	if pp.distance_to(carousel_pos) < 7.5 and pp.distance_to(carousel_pos) > 5.0:
		_start_ride("carousel")
		return true
	if pp.distance_to(candy_pos) < 2.2:
		State.toast.emit("🍭 你举着一朵比脸还大的棉花糖，甜甜的", "ok")
		FX.ping(main, "cotton_candy")
		if p.get("avatar"):
			p.avatar.set_local_anim("eat")
		return true
	return false


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	var t := Time.get_ticks_msec() / 1000.0
	var env = main.get("env")
	var night: float = float(env.night) if env else 0.0
	var cp := FX.cam_pos(self)
	var near := cp.distance_to(carousel_pos) < 200.0 or _ride != ""
	_root.visible = near
	if not near:
		return
	# 木马旋转 + 上下起伏
	var spin := _carousel.get_node("Spin") as Node3D
	spin.rotation.y += delta * (0.55 if _ride == "carousel" else 0.35)
	for i in _horses.size():
		var body := (_horses[i] as Node3D).get_node("Body") as Node3D
		body.position.y = 1.6 + sin(t * 2.2 + i * PI / 2) * 0.35
	var lk := 0.4 + night * 3.0
	for i in _carousel_lights.size():
		var m: StandardMaterial3D = _carousel_lights[i]
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = lk * (0.6 + 0.4 * float((int(t * 3.0) + i) % 2))
	for i in _bulbs.size():
		var m: StandardMaterial3D = _bulbs[i]
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = lk * (0.5 + 0.5 * sin(t * 2.0 + i * 0.5))
	(_carousel.get_node("Light") as OmniLight3D).light_energy = night * 2.0
	# 乘坐镜头
	if _ride == "wheel":
		_ride_t += delta
		var a := -PI / 2 + TAU * clampf(_ride_t / _ride_len, 0.0, 1.0)       # 从底部出发转一圈
		var cab := WHEEL_BASE + Vector3(0, WHEEL_HUB_Y + sin(a) * WHEEL_R - 1.4, cos(a) * WHEEL_R)
		_cam.global_position = cab + Vector3(0.8, 0.4, 0)
		var look := Vector3(cab.x - 200.0, cab.y * 0.35, cab.z - 180.0)      # 看向城市中心（西北）
		_cam.look_at(look + Vector3(sin(t * 0.1) * 20.0, 0, 0), Vector3.UP)
		if _ride_t > _ride_len * 0.5 and _ride_t - delta <= _ride_len * 0.5:
			State.toast.emit("🌇 到达最高点！整座星湾尽收眼底", "ok")
		if _ride_t >= _ride_len:
			_end_ride()
	elif _ride == "carousel":
		_ride_t += delta
		var hn: Node3D = _horses[_horse_i]
		var body := hn.get_node("Body") as Node3D
		var seat := body.global_position + Vector3(0, 1.5, 0)
		var fwd := -hn.global_basis.x          # 转盘切向
		_cam.global_position = seat - fwd * 0.6
		_cam.look_at(seat + fwd * 4.0 + Vector3(0, -0.4, 0), Vector3.UP)
		_music_t -= delta
		if _music_t <= 0.0:
			_music_t = 3.2
			var sfx = get_tree().get_first_node_in_group("sfx")
			if sfx and sfx.has_method("play_melody"):
				sfx.play_melody([12, 16, 19, 24, 19, 16, 12, 7], 0.2)
		if _ride_t >= _ride_len:
			_end_ride()
	# 提示
	_label.visible = false
	var p := FX.player(main)
	if p and _ride == "":
		var pp := p.global_position
		var txt := ""
		var at := Vector3.ZERO
		if pp.distance_to(wheel_gate) < 3.0:
			txt = "🎡 E 乘坐摩天轮（一圈 60 秒）"
			at = wheel_gate
		elif pp.distance_to(carousel_pos) < 7.5 and pp.distance_to(carousel_pos) > 5.0:
			txt = "🎠 E 骑旋转木马"
			at = pp
		elif pp.distance_to(candy_pos) < 2.2:
			txt = "🍭 E 买棉花糖"
			at = candy_pos
		if txt != "":
			_label.text = txt
			_label.global_position = at + Vector3(0, 2.8, 0)
			_label.visible = true
