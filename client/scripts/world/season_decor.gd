extends Node3D
## v63 季节装饰：春樱 / 夏洒水器 + 冰淇淋车 / 秋南瓜灯 + 落叶堆 / 冬圣诞树 + 雪人。季节变化时重建。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")

var main: Node
var _season := -1
var _root: Node3D
var _glows: Array = []          # 夜间发光材质
var _blink: Array = []          # 闪烁彩灯材质
var _spinners: Array = []       # 洒水器喷头
var _items: Array = []          # 可互动 [{pos, kind, node, ...}]
var _label: Label3D
var _rng := RandomNumberGenerator.new()
var _center := Vector3.ZERO


func setup(m: Node) -> void:
	main = m
	name = "SeasonDecor"
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


func _spots(n: int, radius: float) -> Array:
	var out: Array = []
	var centers: Array = [FX.plaza_center()] + FX.park_centers()
	for i in n:
		var c: Vector3 = centers[i % centers.size()]
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(radius * 0.5, radius)
		out.append(c + Vector3(cos(a) * r, 0.2, sin(a) * r))
	return out


func _particles(amount: int, life: float, col: Color, size: float, grav: Vector3, extents: Vector3, vel := Vector2(0.2, 0.6)) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.visibility_aabb = AABB(-extents - Vector3(2, 10, 2), extents * 2 + Vector3(4, 20, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = extents
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 40.0
	pm.initial_velocity_min = vel.x
	pm.initial_velocity_max = vel.y
	pm.gravity = grav
	pm.angular_velocity_min = -180.0
	pm.angular_velocity_max = 180.0
	pm.color = col
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(size, size * 0.8)
	var qm := StandardMaterial3D.new()
	qm.albedo_color = col
	qm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.vertex_color_use_as_albedo = true
	q.material = qm
	p.draw_pass_1 = q
	return p


# ================================================================ 构建 ====
func _rebuild(season: int) -> void:
	_season = season
	if _root:
		_root.queue_free()
	_root = Node3D.new()
	_root.name = "Season%d" % season
	add_child(_root)
	_glows.clear()
	_blink.clear()
	_spinners.clear()
	_items.clear()
	_rng.seed = 6300 + season
	_center = FX.plaza_center()
	match season:
		0: _spring()
		1: _summer()
		2: _autumn()
		3: _winter()


func _spring() -> void:
	var trunk := FX.mat(ArtStyle.sw("wood_dark"), 0.9)
	var blossom := [FX.mat(Color(1.0, 0.78, 0.86), 0.8), FX.mat(Color(1.0, 0.86, 0.92), 0.8), FX.mat(Color(0.98, 0.7, 0.8), 0.8)]
	for p in _spots(8, 18.0):
		var n := Node3D.new()
		_root.add_child(n)
		n.global_position = p
		FX.cyl(n, 0.18, 0.28, 3.0, Vector3(0, 1.5, 0), trunk, 8)
		for k in 6:
			var a := TAU * k / 6.0
			FX.sphere(n, _rng.randf_range(1.1, 1.6), Vector3(cos(a) * 1.2, 3.6 + _rng.randf_range(-0.3, 0.6), sin(a) * 1.2), blossom[k % 3], 10)
		FX.sphere(n, 1.5, Vector3(0, 4.4, 0), blossom[0], 10)
		# 落花圈
		var ring := FX.cyl(n, 3.0, 3.0, 0.02, Vector3(0, 0.03, 0), FX.mat(Color(1.0, 0.82, 0.88), 0.9), 20)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pt := _particles(30, 7.0, Color(1.0, 0.8, 0.88), 0.1, Vector3(0.2, -0.4, 0.1), Vector3(2.5, 0.5, 2.5))
		pt.position = Vector3(0, 4.0, 0)
		n.add_child(pt)


func _summer() -> void:
	# 洒水器
	for p in _spots(4, 14.0):
		var n := Node3D.new()
		_root.add_child(n)
		n.global_position = p
		FX.cyl(n, 0.06, 0.1, 0.5, Vector3(0, 0.25, 0), FX.mat(ArtStyle.sw("graphite"), 0.4, 0.0, 0.6), 8)
		var head := Node3D.new()
		head.position.y = 0.55
		n.add_child(head)
		var mist := _particles(60, 1.4, Color(0.8, 0.92, 1.0, 0.6), 0.08, Vector3(0, -6.0, 0), Vector3(0.05, 0.05, 0.05), Vector2(4.0, 5.5))
		(mist.process_material as ParticleProcessMaterial).direction = Vector3(1, 1.2, 0)
		(mist.process_material as ParticleProcessMaterial).spread = 8.0
		mist.preprocess = 0.0
		head.add_child(mist)
		_spinners.append(head)
	# 遮阳伞
	var cols := [ArtStyle.sw("coral"), ArtStyle.sw("sky"), ArtStyle.sw("yellow"), ArtStyle.sw("mint")]
	for i in 6:
		var a := TAU * i / 6.0
		var n := Node3D.new()
		_root.add_child(n)
		n.global_position = _center + Vector3(cos(a) * 11.0, 0.2, sin(a) * 11.0)
		FX.cyl(n, 0.04, 0.04, 2.4, Vector3(0, 1.2, 0), FX.mat(ArtStyle.sw("white"), 0.5), 6)
		FX.cyl(n, 0.05, 1.5, 0.5, Vector3(0, 2.5, 0), FX.mat(cols[i % 4], 0.7), 12)
		FX.cyl(n, 0.5, 0.5, 0.06, Vector3(0, 0.75, 0), FX.mat(ArtStyle.sw("white"), 0.5), 12)
	# 冰淇淋车
	var v := Node3D.new()
	_root.add_child(v)
	v.global_position = _center + Vector3(-6, 0.2, 16)
	FX.box(v, Vector3(2.2, 1.6, 1.2), Vector3(0, 1.0, 0), FX.mat(Color(0.75, 0.92, 1.0), 0.5))
	FX.box(v, Vector3(2.3, 0.1, 1.3), Vector3(0, 1.85, 0), FX.mat(ArtStyle.sw("pink"), 0.5))
	var cone := FX.cyl(v, 0.35, 0.02, 0.8, Vector3(0, 2.5, 0), FX.mat(ArtStyle.sw("amber"), 0.8), 10)
	cone.rotation.x = PI
	FX.sphere(v, 0.38, Vector3(0, 3.0, 0), FX.mat(Color(1.0, 0.8, 0.88), 0.7), 12)
	FX.label(v, "🍦 冰淇淋", Vector3(0, 3.7, 0), 48, Color(1.2, 1.2, 1.3))
	_items.append({"pos": v.global_position + Vector3(0, 0, 1.2), "kind": "ice", "node": v})


func _autumn() -> void:
	# 南瓜灯：商铺门口
	for b in FX.buildings(["cafe", "restaurant", "bar", "milk_tea", "convenience", "boutique", "market"]).slice(0, 16):
		var f := FX.facing_vec(b)
		var half := (float(b["d"]) if absf(f.z) > 0.5 else float(b["w"])) / 2.0
		var side := Vector3(f.z, 0, f.x)
		var p := Vector3(float(b["x"]), 0.2, float(b["z"])) + f * (half + 0.8) + side * 1.6
		var pm := FX.mat(Color(1.0, 0.5, 0.1), 0.6, 0.0)
		pm.emission_enabled = true
		pm.emission = Color(1.0, 0.55, 0.15)
		var pk := FX.sphere(_root, 0.35, p + Vector3(0, 0.3, 0), pm, 12)
		pk.scale = Vector3(1.2, 0.85, 1.2)
		FX.cyl(_root, 0.04, 0.05, 0.14, p + Vector3(0, 0.66, 0), FX.mat(ArtStyle.sw("leaf").darkened(0.3), 0.8), 6)
		_glows.append(pm)
	# 草垛 + 落叶堆
	for p in _spots(6, 16.0):
		var hay := FX.box(_root, Vector3(1.2, 0.8, 0.8), p + Vector3(0, 0.4, 0), FX.mat(Color(0.9, 0.78, 0.4), 1.0))
		hay.rotation.y = _rng.randf() * TAU
	for p in _spots(8, 20.0):
		var n := Node3D.new()
		_root.add_child(n)
		n.global_position = p
		for k in 5:
			var s := FX.sphere(n, 0.5, Vector3(_rng.randf_range(-0.4, 0.4), 0.12, _rng.randf_range(-0.4, 0.4)),
				FX.mat([Color(0.9, 0.45, 0.15), Color(0.85, 0.3, 0.1), Color(0.95, 0.7, 0.2)][k % 3], 1.0), 8)
			s.scale = Vector3(1.2, 0.35, 1.2)
		var burst := _particles(40, 1.6, Color(0.92, 0.5, 0.15), 0.14, Vector3(0, -2.0, 0), Vector3(0.3, 0.1, 0.3), Vector2(2.0, 4.0))
		burst.one_shot = true
		burst.emitting = false
		burst.preprocess = 0.0
		burst.explosiveness = 0.9
		(burst.process_material as ParticleProcessMaterial).direction = Vector3(0, 1, 0)
		(burst.process_material as ParticleProcessMaterial).spread = 60.0
		burst.position.y = 0.3
		n.add_child(burst)
		_items.append({"pos": p, "kind": "leaf", "node": n, "burst": burst})


func _winter() -> void:
	# 圣诞树
	var tree := Node3D.new()
	_root.add_child(tree)
	tree.global_position = _center + Vector3(0, 0.2, -6)
	FX.cyl(tree, 0.4, 0.5, 1.2, Vector3(0, 0.6, 0), FX.mat(ArtStyle.sw("wood_dark"), 0.9), 8)
	var green := FX.mat(Color(0.12, 0.42, 0.22), 0.9)
	for k in 4:
		FX.cyl(tree, 0.2 + k * 0.1, 3.6 - k * 0.75, 2.6, Vector3(0, 2.2 + (3 - k) * 0.0 + k * 1.7, 0), green, 14)
	for k in 36:
		var hgt := _rng.randf_range(1.4, 8.0)
		var r := (1.0 - (hgt - 1.2) / 8.0) * 3.3 + 0.15
		var a := _rng.randf() * TAU
		var lm := FX.mat(Color.from_hsv(_rng.randf(), 0.7, 1.0), 0.3, 2.0)
		FX.sphere(tree, 0.12, Vector3(cos(a) * r, hgt, sin(a) * r), lm, 6).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_blink.append(lm)
	var star := FX.mat(Color(1.0, 0.85, 0.3), 0.3, 4.0)
	FX.sphere(tree, 0.45, Vector3(0, 9.4, 0), star, 10)
	_glows.append(star)
	var tl := OmniLight3D.new()
	tl.light_color = Color(1.0, 0.8, 0.5)
	tl.omni_range = 14.0
	tl.shadow_enabled = false
	tl.position = Vector3(0, 5.0, 0)
	tl.name = "TreeLight"
	tree.add_child(tl)
	# 雪人
	var snow := FX.mat(Color(0.97, 0.98, 1.0), 0.9)
	for p in _spots(4, 14.0):
		var n := Node3D.new()
		_root.add_child(n)
		n.global_position = p
		n.rotation.y = _rng.randf() * TAU
		FX.sphere(n, 0.6, Vector3(0, 0.55, 0), snow, 12)
		FX.sphere(n, 0.42, Vector3(0, 1.4, 0), snow, 12)
		var head := FX.sphere(n, 0.3, Vector3(0, 2.0, 0), snow, 12)
		var nose := FX.cyl(head, 0.0, 0.06, 0.3, Vector3(0, 0, 0.35), FX.mat(Color(1.0, 0.5, 0.1), 0.6), 6)
		nose.rotation.x = PI / 2
		for s in [-1, 1]:
			FX.sphere(head, 0.04, Vector3(s * 0.1, 0.08, 0.27), FX.mat(Color(0.05, 0.05, 0.05), 0.4), 6)
		var scarf := FX.cyl(n, 0.36, 0.36, 0.12, Vector3(0, 1.75, 0), FX.mat(ArtStyle.sw("signal_red"), 0.8), 12)
		var hat := Node3D.new()
		hat.position = Vector3(0, 2.28, 0)
		hat.visible = false
		n.add_child(hat)
		FX.cyl(hat, 0.2, 0.2, 0.3, Vector3(0, 0.15, 0), FX.mat(Color(0.08, 0.08, 0.1), 0.5), 12)
		FX.cyl(hat, 0.32, 0.32, 0.03, Vector3.ZERO, FX.mat(Color(0.08, 0.08, 0.1), 0.5), 12)
		_items.append({"pos": p, "kind": "snowman", "node": n, "hat": hat, "scarf": scarf, "n": 0})
	# 主干道彩灯（路灯杆之间的发光串）
	var roads: Dictionary = State.map.get("roads", {})
	for rv in roads.get("vertical", []):
		if str(rv.get("name", "")) == "":
			continue
		var sp: Array = rv["span"]
		var x := float(rv["x"]) + float(rv["width"]) / 2 + 2.4
		var z := float(sp[0]) + 14.0
		while z < float(sp[1]) - 30:
			for k in 10:
				var tt := (k + 0.5) / 10.0
				var lm := FX.mat(Color.from_hsv(fmod(k * 0.1, 1.0), 0.6, 1.0), 0.3, 1.5)
				FX.sphere(_root, 0.08, Vector3(x - 0.6, 4.6 - sin(tt * PI) * 0.9, z + 26.0 * tt), lm, 6).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_blink.append(lm)
			z += 26.0


# ================================================================ 交互 ====
func try_interact() -> bool:
	var p := FX.player(main)
	if p == null or _items.is_empty():
		return false
	var it := FX.nearest(_items, p.global_position, 2.2)
	if it.is_empty():
		return false
	match str(it["kind"]):
		"ice":
			State.toast.emit("🍦 夏天就该来一支双球冰淇淋！", "ok")
			if p.get("avatar"):
				p.avatar.set_local_anim("eat")
			FX.ping(main, "ice_cream")
		"leaf":
			(it["burst"] as GPUParticles3D).restart()
			State.toast.emit("🍂 哗啦——落叶飞了一身", "ok")
			FX.sfx(self, "type", 0.6)
			FX.ping(main, "leaf_pile")
		"snowman":
			it["n"] = int(it["n"]) + 1
			var hat: Node3D = it["hat"]
			hat.visible = int(it["n"]) % 2 == 1
			(it["scarf"] as MeshInstance3D).material_override = FX.mat(Color.from_hsv(fmod(int(it["n"]) * 0.23, 1.0), 0.7, 0.9), 0.8)
			State.toast.emit("⛄ 你给雪人%s" % ("戴上了礼帽" if hat.visible else "换了一条新围巾"), "ok")
			FX.ping(main, "snowman")
	return true


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	var s := int(State.time.get("season", 0))
	if s != _season:
		_rebuild(s)
	var cp := FX.cam_pos(self)
	_root.visible = cp.distance_to(_center) < 260.0
	if not _root.visible:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var env = main.get("env")
	var night: float = float(env.night) if env else 0.0
	for m in _glows:
		(m as StandardMaterial3D).emission_energy_multiplier = 0.3 + night * 3.0
	for i in _blink.size():
		(_blink[i] as StandardMaterial3D).emission_energy_multiplier = (0.4 + night * 2.6) * (0.35 + 0.65 * float((int(t * 2.0) + i) % 3 != 0))
	var tl := _root.find_child("TreeLight", true, false) as OmniLight3D
	if tl:
		tl.light_energy = night * 2.0
	var hot := str(State.weather.get("kind", "sunny")) in ["sunny", "cloudy"]
	for h in _spinners:
		(h as Node3D).rotation.y += delta * 1.2
		((h as Node3D).get_child(0) as GPUParticles3D).emitting = hot and State.hour_f() > 8.0 and State.hour_f() < 18.0
	_label.visible = false
	var p := FX.player(main)
	if p:
		var it := FX.nearest(_items, p.global_position, 2.2)
		if not it.is_empty():
			_label.text = {"ice": "🍦 E 买冰淇淋", "leaf": "🍂 E 踢落叶堆", "snowman": "⛄ E 装扮雪人"}.get(str(it["kind"]), "")
			_label.global_position = (it["pos"] as Vector3) + Vector3(0, 2.6, 0)
			_label.visible = true
