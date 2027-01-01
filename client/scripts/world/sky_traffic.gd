extends Node3D
## v41 天空交通：热气球 / 广告飞艇（LED 滚动字幕）/ 飞机尾迹 + 航灯 / 城市鸟群。纯表现。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")

# v82（§9.3 L685）：星湾机场跑道端点（与 city_elements_zones.gd _geom 收拢后结果一致：
# airport rect x∈[-420,-300]→收拢后中心 x=-327，z∈[-320,-200]）
const RW_X := -327.0
const RW_Z_N := -320.0          # v82：跑道北端
const RW_Z_S := -200.0          # v82：跑道南端

var main: Node
var _balloons: Array = []     # [{node, flame_m, light, start, dir, speed, ph}]
var _blimp: Node3D
var _blimp_lbl: Label3D
var _blimp_ang := 0.0
var _blimp_lights: Array = []
var _msg_i := 0
var _msg_t := 0.0
var _plane: Node3D
var _plane_t := -1.0
var _plane_from := Vector3.ZERO
var _plane_dir := Vector3.RIGHT
var _plane_next := 40.0
var _plane_nav: Array = []
var _trail: MeshInstance3D
var _trail_mat: StandardMaterial3D
var _trail_pts: Array = []
var _birds: MultiMeshInstance3D
var _bird_ph: Array = []
var _rng := RandomNumberGenerator.new()
var _built := false


func setup(m: Node) -> void:
	main = m
	name = "SkyTraffic"
	_rng.seed = 4101


# ================================================================ 构建 ====
func _balloon(i: int) -> Dictionary:
	var n := Node3D.new()
	add_child(n)
	var cols: Array = [[ArtStyle.sw("coral"), ArtStyle.sw("yellow")], [ArtStyle.sw("sky"), ArtStyle.sw("white")], [ArtStyle.sw("mint"), ArtStyle.sw("pink")]][i % 3]
	# 气囊：8 瓣交替色（缩放球体）
	for k in 8:
		var s := FX.sphere(n, 6.0, Vector3(0, 9.0, 0), FX.mat(cols[k % 2], 0.7), 16)
		s.scale = Vector3(0.42, 1.15, 1.0)
		s.rotation.y = TAU * k / 8.0
	var neck := FX.cyl(n, 1.8, 0.9, 3.0, Vector3(0, 2.6, 0), FX.mat(cols[0].darkened(0.2), 0.7), 12)
	neck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 吊绳 + 吊篮
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4
		var r := FX.box(n, Vector3(0.05, 2.4, 0.05), Vector3(cos(a) * 0.7, 0.2, sin(a) * 0.7), FX.mat(ArtStyle.sw("wood_dark"), 0.9), false)
		r.rotation = Vector3(sin(a) * 0.12, 0, -cos(a) * 0.12)
	FX.box(n, Vector3(1.4, 1.0, 1.4), Vector3(0, -1.4, 0), FX.mat(ArtStyle.sw("wood"), 0.9))
	var flame_m := FX.mat(Color(1.0, 0.6, 0.2), 0.3, 4.0)
	var flame := FX.sphere(n, 0.3, Vector3(0, 1.0, 0), flame_m, 8)
	flame.scale = Vector3(1, 1.8, 1)
	var l := OmniLight3D.new()
	l.omni_range = 12.0
	l.light_color = Color(1.0, 0.65, 0.3)
	l.light_energy = 0.0
	l.shadow_enabled = false
	l.position = Vector3(0, 3.0, 0)
	n.add_child(l)
	var ang := _rng.randf() * TAU
	return {"node": n, "flame_m": flame_m, "flame": flame, "light": l, "start": Vector3(cos(ang) * -260, 70 + i * 12, sin(ang) * -260),
		"dir": Vector3(cos(ang), 0, sin(ang)), "speed": _rng.randf_range(1.6, 2.4), "ph": _rng.randf() * 10.0, "burn": 0.0}


func _build_blimp() -> void:
	_blimp = Node3D.new()
	add_child(_blimp)
	var hull := FX.sphere(_blimp, 5.0, Vector3.ZERO, FX.mat(ArtStyle.sw("offwhite"), 0.4, 0.0, 0.2), 20)
	hull.scale = Vector3(1, 1, 3.4)
	# 尾翼
	for k in 4:
		var f := FX.box(_blimp, Vector3(0.3, 4.0, 3.0), Vector3(0, 0, -15.0), FX.mat(ArtStyle.sw("signal_red"), 0.5))
		f.rotation.z = PI / 2 * k
		f.position = Vector3(sin(PI / 2 * k) * 2.4, cos(PI / 2 * k) * 2.4, -15.0)
	# 吊舱
	FX.box(_blimp, Vector3(2.0, 1.4, 5.0), Vector3(0, -5.3, 2.0), FX.mat(ArtStyle.sw("graphite"), 0.3, 0.0, 0.5))
	# 侧屏（两侧 LED）
	for s in [-1, 1]:
		var scr := FX.box(_blimp, Vector3(0.1, 3.0, 14.0), Vector3(s * 5.05, 0, 0), FX.mat(Color(0.03, 0.04, 0.06), 0.3), false)
		scr.name = "Screen"
	_blimp_lbl = Label3D.new()
	_blimp_lbl.font_size = 200
	_blimp_lbl.pixel_size = 0.02
	_blimp_lbl.outline_size = 0
	_blimp_lbl.modulate = Color(0.4, 1.6, 2.0)
	_blimp_lbl.double_sided = true
	_blimp_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_blimp_lbl.position = Vector3(5.2, 0, 0)
	_blimp_lbl.rotation.y = PI / 2
	_blimp.add_child(_blimp_lbl)
	var l2 := _blimp_lbl.duplicate() as Label3D
	l2.position = Vector3(-5.2, 0, 0)
	l2.rotation.y = -PI / 2
	l2.name = "Lbl2"
	_blimp.add_child(l2)
	# 航灯
	for p in [Vector3(0, -6.1, 2.0), Vector3(0, 5.0, 0), Vector3(0, 0, -17.0)]:
		var lm := FX.mat(Color(1.0, 0.15, 0.1), 0.3, 0.0)
		FX.sphere(_blimp, 0.25, p, lm, 6)
		_blimp_lights.append(lm)


func _build_plane() -> void:
	_plane = Node3D.new()
	add_child(_plane)
	var body := FX.mat(ArtStyle.sw("white"), 0.4, 0.0, 0.1)
	FX.cyl(_plane, 0.8, 0.8, 12.0, Vector3.ZERO, body, 10).rotation.x = PI / 2
	FX.box(_plane, Vector3(16.0, 0.2, 2.2), Vector3(0, 0, 0.5), body)
	FX.box(_plane, Vector3(5.0, 0.15, 1.2), Vector3(0, 0, -5.4), body)
	FX.box(_plane, Vector3(0.15, 2.2, 1.6), Vector3(0, 1.1, -5.4), FX.mat(ArtStyle.sw("sky"), 0.5))
	for d in [[Vector3(-8.0, 0, 0.5), Color(1, 0.1, 0.1)], [Vector3(8.0, 0, 0.5), Color(0.1, 1, 0.2)], [Vector3(0, 0.9, 0), Color(1, 1, 1)]]:
		var lm := FX.mat(d[1], 0.3, 0.0)
		FX.sphere(_plane, 0.3, d[0], lm, 6)
		_plane_nav.append(lm)
	_plane.visible = false
	# 尾迹
	_trail = MeshInstance3D.new()
	_trail.mesh = ImmediateMesh.new()
	_trail_mat = StandardMaterial3D.new()
	_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_mat.vertex_color_use_as_albedo = true
	_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail.material_override = _trail_mat
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.extra_cull_margin = 2000.0
	add_child(_trail)


func _build_birds() -> void:
	var q := PrismMesh.new()
	q.size = Vector3(0.9, 0.08, 0.35)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.12, 0.12, 0.14)
	m.roughness = 0.9
	q.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	mm.instance_count = [10, 18, 26][clampi(Settings.quality, 0, 2)]
	_birds = MultiMeshInstance3D.new()
	_birds.multimesh = mm
	_birds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_birds.extra_cull_margin = 200.0
	add_child(_birds)
	for i in mm.instance_count:
		_bird_ph.append([_rng.randf() * TAU, _rng.randf_range(18, 36), _rng.randf_range(-4, 4), _rng.randf_range(0.8, 1.2)])


func _build() -> void:
	_built = true
	for i in 3:
		_balloons.append(_balloon(i))
	_build_blimp()
	_build_plane()
	_build_birds()


# ================================================================ 字幕 ====
func _messages() -> Array:
	var out: Array = ["★ 欢迎来到星湾 STARBAY 2056 ★"]
	var fest = main.get_node_or_null("Festivals")
	if fest and str(fest.get("today")) != "":
		for f in fest.FESTS:
			if str(f["id"]) == str(fest.today):
				out.append("今日节庆 %s" % str(f["name"]))
	out.append("天气 %s  %d°C" % [{"sunny": "☀ 晴", "cloudy": "☁ 多云", "rain": "🌧 雨", "storm": "⛈ 雷雨", "snow": "❄ 雪", "fog": "🌫 雾"}.get(str(State.weather.get("kind", "sunny")), "☀"),
		int(State.weather.get("temp", 18))])
	for e in State.events.slice(-3):
		var txt := str(e.get("text", "")) if e is Dictionary else str(e)
		if txt != "":
			out.append(txt.substr(0, 22))
	out.append("🎡 游乐园 · 🏰 城堡 · 🏛 博物馆 欢迎光临")
	return out


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	var t := Time.get_ticks_msec() / 1000.0
	var h := State.hour_f()
	var kind := str(State.weather.get("kind", "sunny"))
	var calm := kind in ["sunny", "cloudy"]
	var env = main.get("env")
	var night: float = float(env.night) if env else 0.0
	# ---- 热气球：清晨 / 傍晚 + 天气好 ----
	var show_b := calm and ((h >= 6.0 and h < 9.5) or (h >= 16.0 and h < 19.5))
	var dayt := fmod(State.game_t, 1440.0) / 60.0
	for b in _balloons:
		var n: Node3D = b["node"]
		n.visible = show_b
		if not show_b:
			continue
		var phase := fmod(dayt - (6.0 if h < 12.0 else 16.0), 3.5) / 3.5        # 0→1 穿过城市
		var p: Vector3 = (b["start"] as Vector3) + (b["dir"] as Vector3) * 520.0 * phase
		p.y = (b["start"] as Vector3).y + sin(t * 0.2 + float(b["ph"])) * 3.0
		n.global_position = p
		n.rotation.y = sin(t * 0.05 + float(b["ph"])) * 0.4
		# 间歇喷火
		b["burn"] = maxf(0.0, float(b["burn"]) - delta)
		if float(b["burn"]) <= 0.0 and _rng.randf() < delta * 0.15:
			b["burn"] = 1.6
		var k := clampf(float(b["burn"]), 0.0, 1.0)
		(b["flame_m"] as StandardMaterial3D).emission_energy_multiplier = 1.0 + k * 6.0
		(b["flame"] as Node3D).scale = Vector3(1, 1.2 + k * 1.4, 1)
		(b["light"] as OmniLight3D).light_energy = k * 2.0 * maxf(0.3, night)
	# ---- 飞艇：绕城 ----
	_blimp_ang += delta * 0.012
	var bp := Vector3(cos(_blimp_ang) * 230.0, 95.0 + sin(t * 0.1) * 2.0, sin(_blimp_ang) * 200.0)
	_blimp.global_position = bp
	_blimp.look_at(bp + Vector3(-sin(_blimp_ang) * 230.0, 0, cos(_blimp_ang) * 200.0).normalized(), Vector3.UP)
	_blimp.rotate_object_local(Vector3.UP, PI)          # 模型头朝 +Z
	_msg_t -= delta
	if _msg_t <= 0.0:
		_msg_t = 8.0
		var msgs := _messages()
		_msg_i = (_msg_i + 1) % msgs.size()
		_blimp_lbl.text = str(msgs[_msg_i])
		(_blimp.get_node("Lbl2") as Label3D).text = _blimp_lbl.text
	var scr_k := 1.0 + night * 1.2
	_blimp_lbl.modulate = Color(0.4, 1.6, 2.0) * scr_k
	(_blimp.get_node("Lbl2") as Label3D).modulate = _blimp_lbl.modulate
	var blink := fmod(t, 1.4) < 0.15
	for lm in _blimp_lights:
		(lm as StandardMaterial3D).emission_enabled = true
		(lm as StandardMaterial3D).emission = Color(1.0, 0.15, 0.1)
		(lm as StandardMaterial3D).emission_energy_multiplier = 6.0 if blink else 0.3
	# ---- 飞机 + 尾迹 ----
	_plane_next -= delta
	if _plane_t < 0.0 and _plane_next <= 0.0:
		_plane_t = 0.0
		if _rng.randf() < 0.30:
			# v82（§9.3 L685）：30% 概率机场起降分支——起降点为跑道两端；
			# _plane_dir 取竖直分量后，现有飞行公式 pp = from + dir*45*t 自然爬升/下滑（位置线不改）
			if _rng.randf() < 0.5:
				_plane_from = Vector3(RW_X, 6.0, RW_Z_S - 2.0)            # v82：起飞——南端离地
				_plane_dir = Vector3(0, 0.12, -1).normalized()            # v82：向北爬升
			else:
				_plane_from = Vector3(RW_X, 200.0, RW_Z_N - 1790.0)       # v82：降落——北方高空进场
				_plane_dir = Vector3(0, -0.10, 1).normalized()            # v82：约 40 秒后低空掠过跑道北端
		else:
			var a := _rng.randf() * TAU
			_plane_dir = Vector3(cos(a), 0, sin(a))
			_plane_from = -_plane_dir * 900.0 + Vector3(_rng.randf_range(-200, 200), 260.0, _rng.randf_range(-200, 200))
		_trail_pts.clear()
		_plane.visible = true
	if _plane_t >= 0.0:
		_plane_t += delta
		var pp := _plane_from + _plane_dir * 45.0 * _plane_t
		_plane.global_position = pp
		_plane.look_at(pp + _plane_dir, Vector3.UP)
		_plane.rotate_object_local(Vector3.UP, PI)
		var pb := fmod(t, 1.0) < 0.12
		for i in _plane_nav.size():
			var lm: StandardMaterial3D = _plane_nav[i]
			lm.emission_enabled = true
			lm.emission = lm.albedo_color
			lm.emission_energy_multiplier = (5.0 if (i < 2 or pb) else 0.2)
		if night < 0.5 and int(_plane_t * 4.0) > _trail_pts.size():
			_trail_pts.append([pp - _plane_dir * 7.0, _plane_t])
		if _plane_t > 40.0:
			_plane_t = -1.0
			_plane.visible = false
			_plane_next = _rng.randf_range(60.0, 150.0)
	_draw_trail()
	# ---- 鸟群 ----
	var show_birds := calm and h >= 6.0 and h < 19.0
	_birds.visible = show_birds
	if show_birds:
		var cp := FX.cam_pos(self)
		var center := Vector3(cp.x + sin(t * 0.03) * 40.0, 38.0, cp.z + cos(t * 0.03) * 40.0)
		var mm := _birds.multimesh
		for i in mm.instance_count:
			var ph: Array = _bird_ph[i]
			var a := float(ph[0]) + t * 0.35 * float(ph[3])
			var r := float(ph[1])
			var pos := center + Vector3(cos(a) * r, float(ph[2]) + sin(t * 0.7 + i) * 2.0, sin(a) * r)
			var fwd := Vector3(-sin(a), 0, cos(a))
			var flap := sin(t * 12.0 + i) * 0.5
			var basis := Basis.looking_at(fwd, Vector3.UP).rotated(fwd, flap * 0.3)
			basis = basis.scaled(Vector3(1.0 + flap * 0.3, 1, 1))
			mm.set_instance_transform(i, Transform3D(basis, pos))


func _draw_trail() -> void:
	var im := _trail.mesh as ImmediateMesh
	im.clear_surfaces()
	if _trail_pts.size() < 2:
		return
	var cp := FX.cam_pos(self)
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var now := _plane_t if _plane_t >= 0.0 else 999.0
	for i in _trail_pts.size():
		var p: Vector3 = _trail_pts[i][0]
		var age := now - float(_trail_pts[i][1])
		var w := 0.8 + age * 0.35
		var a := clampf(1.0 - age / 36.0, 0.0, 1.0) * 0.6
		var side := _plane_dir.cross((cp - p).normalized()).normalized() * w
		im.surface_set_color(Color(1, 1, 1, a))
		im.surface_add_vertex(p - side)
		im.surface_set_color(Color(1, 1, 1, a))
		im.surface_add_vertex(p + side)
	im.surface_end()
	if _plane_t < 0.0:
		_trail_pts.clear()
