extends Node3D
## v39 街头艺人：吉他手 / 画家 / 街舞 / 魔术师，10~22 点表演、雨天收摊；观众围观；E 互动（只发 progress_ping）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const Character := preload("res://scripts/world/character.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")
const SAVE := "user://performers.json"

const SONGS := [
	["🎵《星湾晚风》", [0, 4, 7, 12, 11, 7, 9, 7, 4, 5, 4, 2, 0]],
	["🎵《小湾的歌》", [7, 7, 9, 7, 12, 11, 7, 7, 9, 7, 14, 12]],
	["🎵《海边的夏天》", [4, 4, 5, 7, 7, 5, 4, 2, 0, 0, 2, 4, 4, 2, 2]],
	["🎵《2056》", [0, 3, 7, 10, 12, 10, 7, 3, 5, 8, 12, 15]],
]
const PAINTINGS := ["一片橘粉色的海边日落，天边有一只小小的白鸟", "雨后的中央大街，路面倒映着霓虹招牌", "城堡塔尖上停着一台巡检无人机",
	"博物馆门口排队的小朋友和机器人导览员", "星湾大桥上的晚霞，车灯像一串流动的珍珠", "秋天公园里的一只橘猫，正盯着一片落叶"]
const MAGIC := ["他从你耳朵后面变出了一枚硬币！", "帽子里飞出一只白鸽！", "你选的牌竟然出现在他的鞋底……", "一张纸巾在他手里变成了一朵玫瑰"]

var main: Node
var _acts: Array = []          # [{id, name, node, pos, actor, extra, crowd:[]}]
var _root: Node3D
var _label: Label3D
var _notes: GPUParticles3D
var _doves: GPUParticles3D
var _canvas_mat: StandardMaterial3D
var _dance_lights: Array = []
var _open := false
var _song := 0
var _built := false
var _rng := RandomNumberGenerator.new()
var _save: Dictionary = {}


func setup(m: Node) -> void:
	main = m
	name = "Performers"
	_rng.seed = 3901
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


func _person(parent: Node3D, id: String, col: Color, anim: String, acc := "") -> Node3D:
	var c := Character.new()
	parent.add_child(c)
	c.setup({"id": id, "name": "", "pos": [0, 0], "anim": anim, "visible": true, "alive": true},
		{"top": col.to_html(), "skin": ["#f1c9a5", "#e0ac84", "#c68a62", "#8d5a3b"][_rng.randi() % 4],
		"hair": ["#2b1b12", "#6b3a1e", "#d9b36a", "#1a1a1a"][_rng.randi() % 4], "accessory": acc})
	c.set_show_name(false)
	c.set_local_anim(anim)
	return c


func _build() -> void:
	_built = true
	_root = Node3D.new()
	_root.name = "Acts"
	add_child(_root)
	var plaza := FX.plaza_center()
	var parks := FX.park_centers()
	var painter_pos: Vector3 = (parks[0] + Vector3(6, 0.2, 6)) if not parks.is_empty() else plaza + Vector3(-22, 0.2, 0)
	var defs := [
		["guitar", "🎸 吉他手阿宁", plaza + Vector3(22, 0.2, -4), "E 点歌"],
		["painter", "🎨 街头画家老周", painter_pos, "E 请他画速写"],
		["dance", "🕺 街舞组合 NOVA", plaza + Vector3(0, 0.2, 24), "E 一起欢呼"],
		["magic", "🎩 魔术师 Mr.K", Vector3(6, 0.2, -60), "E 看魔术"]     # 钟楼下（避开 (-6,-66) 的打卡点）,
	]
	for d in defs:
		var n := Node3D.new()
		_root.add_child(n)
		n.global_position = d[2]
		n.rotation.y = _rng.randf() * TAU
		var act := {"id": d[0], "name": d[1], "node": n, "pos": n.global_position, "hint": d[3], "crowd": [], "extra": []}
		match str(d[0]):
			"guitar":
				act["actor"] = _person(n, "busker_guitar", ArtStyle.sw("coral"), "work")
				var g := Node3D.new()
				g.position = Vector3(0.15, 1.0, 0.25)
				g.rotation = Vector3(0, 0, -0.9)
				(act["actor"] as Node3D).add_child(g)
				FX.box(g, Vector3(0.36, 0.44, 0.1), Vector3(0, -0.2, 0), FX.mat(ArtStyle.sw("wood"), 0.5))
				FX.box(g, Vector3(0.06, 0.55, 0.04), Vector3(0, 0.28, 0), FX.mat(ArtStyle.sw("wood_dark"), 0.5))
				# 琴盒（打开放地上）
				FX.box(n, Vector3(0.9, 0.12, 0.35), Vector3(0.2, 0.06, 0.9), FX.mat(ArtStyle.sw("charcoal"), 0.6))
				FX.box(n, Vector3(0.8, 0.02, 0.28), Vector3(0.2, 0.13, 0.9), FX.mat(ArtStyle.sw("signal_red").darkened(0.3), 0.9))
				_notes = _note_particles()
				_notes.position = Vector3(0, 2.2, 0)
				n.add_child(_notes)
			"painter":
				act["actor"] = _person(n, "busker_painter", ArtStyle.sw("lavender"), "work", "glasses")
				(act["actor"] as Node3D).position = Vector3(0, 0, -0.6)
				var wood := FX.mat(ArtStyle.sw("wood_light"), 0.8)
				for k in 3:
					var leg := FX.box(n, Vector3(0.04, 1.7, 0.04), Vector3(-0.35 + k * 0.35, 0.85, 0.1 * (k % 2)), wood)
					leg.rotation.x = -0.12 if k != 1 else 0.2
				_canvas_mat = StandardMaterial3D.new()
				_canvas_mat.albedo_texture = _painting_tex(int(State.game_t / 1440.0))
				_canvas_mat.roughness = 0.9
				FX.box(n, Vector3(0.9, 0.7, 0.03), Vector3(0, 1.35, 0.05), _canvas_mat)
				# 调色板小桌
				FX.cyl(n, 0.3, 0.3, 0.04, Vector3(0.7, 0.8, -0.3), wood)
				for k in 4:
					FX.sphere(n, 0.05, Vector3(0.6 + (k % 2) * 0.18, 0.84, -0.4 + (k / 2) * 0.18),
						FX.mat([ArtStyle.sw("coral"), ArtStyle.sw("sky"), ArtStyle.sw("yellow"), ArtStyle.sw("leaf")][k], 0.5), 6)
			"dance":
				act["actor"] = _person(n, "busker_dance_a", ArtStyle.sw("sky"), "cheer")
				(act["actor"] as Node3D).position = Vector3(-0.8, 0, 0)
				var b := _person(n, "busker_dance_b", ArtStyle.sw("pink"), "cheer")
				b.position = Vector3(0.8, 0, 0)
				act["extra"].append(b)
				# 地面彩灯圈
				for k in 8:
					var a := TAU * k / 8.0
					var lm := FX.mat(Color.from_hsv(k / 8.0, 0.8, 1.0), 0.4, 2.0)
					FX.cyl(n, 0.18, 0.18, 0.04, Vector3(cos(a) * 3.0, 0.03, sin(a) * 3.0), lm, 8)
					_dance_lights.append(lm)
				# 小音箱
				FX.box(n, Vector3(0.5, 0.7, 0.4), Vector3(0, 0.35, -2.2), FX.mat(ArtStyle.sw("charcoal"), 0.4))
				FX.cyl(n, 0.14, 0.14, 0.02, Vector3(0, 0.45, -1.99), FX.mat(ArtStyle.sw("graphite"), 0.3), 10).rotation.x = PI / 2
			"magic":
				act["actor"] = _person(n, "busker_magic", ArtStyle.sw("charcoal"), "talk")
				var hat := FX.cyl(act["actor"], 0.16, 0.16, 0.32, Vector3(0, 2.05, 0), FX.mat(Color(0.05, 0.05, 0.06), 0.4), 12)
				FX.cyl(hat, 0.26, 0.26, 0.02, Vector3(0, -0.15, 0), FX.mat(Color(0.05, 0.05, 0.06), 0.4), 14)
				FX.box(n, Vector3(0.9, 0.8, 0.5), Vector3(0, 0.4, 0.7), FX.mat(ArtStyle.sw("signal_red").darkened(0.2), 0.6))
				_doves = _dove_particles()
				_doves.position = Vector3(0, 1.8, 0.4)
				n.add_child(_doves)
		# 招牌
		FX.label(n, str(d[1]), Vector3(0, 2.9, 0), 44, Color(1.2, 1.1, 0.9))
		# 观众
		var nc := _rng.randi_range(4, 6)
		for k in nc:
			var a := PI * 0.3 + (PI * 1.4) * k / float(nc) + _rng.randf_range(-0.1, 0.1)
			var r := _rng.randf_range(3.2, 4.4)
			var cw := _person(n, "crowd_%s_%d" % [d[0], k], Color.from_hsv(_rng.randf(), 0.45, 0.85), "idle")
			cw.position = Vector3(sin(a) * r, 0, cos(a) * r)
			cw.rotation.y = a + PI
			act["crowd"].append(cw)
		_acts.append(act)


func _painting_tex(day: int) -> ImageTexture:
	var r := RandomNumberGenerator.new()
	r.seed = day * 131 + 7
	var img := Image.create(64, 48, false, Image.FORMAT_RGB8)
	var top := Color.from_hsv(r.randf(), 0.5, 0.95)
	var bot := Color.from_hsv(r.randf(), 0.6, 0.7)
	for y in 48:
		var c := top.lerp(bot, y / 47.0)
		for x in 64:
			img.set_pixel(x, y, c)
	# 几块色块（"远山 / 太阳 / 房子"）
	for k in r.randi_range(3, 6):
		var col := Color.from_hsv(r.randf(), r.randf_range(0.4, 0.9), r.randf_range(0.4, 1.0))
		var cx := r.randi_range(4, 60)
		var cy := r.randi_range(10, 44)
		var rad := r.randi_range(3, 9)
		for y in range(maxi(0, cy - rad), mini(48, cy + rad)):
			for x in range(maxi(0, cx - rad), mini(64, cx + rad)):
				if Vector2(x - cx, y - cy).length() < rad:
					img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _note_particles() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 8
	p.lifetime = 2.4
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 30.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, 0.1, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.color = Color(1.0, 0.85, 0.4)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	# 音符用 TextMesh（♪）
	var tm := TextMesh.new()
	tm.text = "♪"
	tm.font_size = 48
	tm.pixel_size = 0.008
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.emission_enabled = true
	m.emission = Color(1.0, 0.8, 0.4)
	tm.material = m
	p.draw_pass_1 = tm
	return p


func _dove_particles() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 6
	p.lifetime = 3.0
	p.one_shot = true
	p.explosiveness = 0.8
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-20, -2, -20), Vector3(40, 30, 40))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0.3)
	pm.spread = 40.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 5.0
	pm.gravity = Vector3(0, 0.5, 0)
	pm.angular_velocity_min = -90.0
	pm.angular_velocity_max = 90.0
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.18)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.97, 0.97, 0.97)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = m
	p.draw_pass_1 = q
	return p


# ================================================================ 交互 ====
func try_interact() -> bool:
	if not _open:
		return false
	var p := FX.player(main)
	if p == null:
		return false
	var a := FX.nearest(_acts, p.global_position, 5.0)
	if a.is_empty():
		return false
	var actor: Node3D = a["actor"]
	match str(a["id"]):
		"guitar":
			var s: Array = SONGS[_song % SONGS.size()]
			_song += 1
			var sfx = get_tree().get_first_node_in_group("sfx")
			if sfx and sfx.has_method("play_melody"):
				sfx.play_melody(s[1], 0.26)
			State.toast.emit("阿宁为你弹了一曲 %s" % str(s[0]), "ok")
			actor._set_bubble("这首送给你～", State.game_t + 3.0, "say")
			if _notes:
				_notes.amount_ratio = 1.0
		"painter":
			var line: String = PAINTINGS[_rng.randi() % PAINTINGS.size()]
			State.toast.emit("🎨 老周给你画了张速写：%s" % line, "ok")
			actor._set_bubble("别动别动，马上好！", State.game_t + 3.0, "say")
			if _canvas_mat:
				_canvas_mat.albedo_texture = _painting_tex(_rng.randi())
		"dance":
			State.toast.emit("🕺 你跟着节奏一起欢呼，NOVA 冲你比了个心", "ok")
			if p.get("avatar"):
				p.avatar.set_local_anim("cheer")
			for c in a["crowd"]:
				(c as Node).call("set_local_anim", "cheer")
		"magic":
			State.toast.emit("🎩 %s" % MAGIC[_rng.randi() % MAGIC.size()], "ok")
			actor._set_bubble("见证奇迹的时刻！", State.game_t + 3.0, "say")
			if _doves:
				_doves.restart()
			FX.sfx(self, "chime", 1.5)
	_save[str(a["id"])] = int(_save.get(str(a["id"]), 0)) + 1
	FX.write_json(SAVE, _save)
	FX.ping(main, "busker")
	FX.stamp_check(main)
	return true


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	var h := State.hour_f()
	var kind := str(State.weather.get("kind", "sunny"))
	_open = h >= 10.0 and h < 22.0 and not (kind in ["rain", "storm", "snow"])
	_root.visible = _open
	_label.visible = false
	if not _open:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var cp := FX.cam_pos(self)
	for a in _acts:
		var near: bool = cp.distance_to(a["pos"]) < 140.0
		(a["node"] as Node3D).visible = near
		if not near:
			continue
		# 观众偶尔欢呼 / 回到站立
		for i in (a["crowd"] as Array).size():
			var c: Node = a["crowd"][i]
			var ph := fmod(t * 0.2 + i * 0.37, 1.0)
			c.call("set_local_anim", "cheer" if ph < 0.12 else "idle")
		if str(a["id"]) == "dance":
			var freeze := fmod(t, 20.0) > 18.5          # 每 20 秒定格 1.5 秒
			for d in [a["actor"]] + a["extra"]:
				(d as Node).call("set_local_anim", "idle" if freeze else "cheer")
				(d as Node3D).rotation.y = 0.0 if freeze else sin(t * 2.0) * 0.6
			for k in _dance_lights.size():
				(_dance_lights[k] as StandardMaterial3D).emission_energy_multiplier = 0.5 + 2.5 * (0.5 + 0.5 * sin(t * 6.0 + k * 0.8))
	var p := FX.player(main)
	if p:
		var a := FX.nearest(_acts, p.global_position, 5.0)
		if not a.is_empty():
			_label.text = "%s（%s）" % [str(a["name"]), str(a["hint"])]
			_label.global_position = (a["pos"] as Vector3) + Vector3(0, 3.4, 0)
			_label.visible = true
