extends Node3D
## v37 霓虹夜城：商铺霓虹招牌 / 路灯柔光光晕 / 夜宵小推车（E 光顾，只发 progress_ping）。
## 纯表现层，由 main 挂载；室内隐藏。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const Character := preload("res://scripts/world/character.gd")

## kind → [招牌文字, 霓虹色]
const SIGNS := {
	"cafe": ["☕ CAFÉ", Color(1.0, 0.55, 0.25)], "restaurant": ["🍜 食堂", Color(1.0, 0.3, 0.3)],
	"bar": ["🍸 BAR", Color(0.85, 0.3, 1.0)], "milk_tea": ["🧋 奶茶", Color(1.0, 0.45, 0.75)],
	"convenience": ["24H", Color(0.3, 1.0, 0.6)], "supermarket": ["MART", Color(0.3, 0.8, 1.0)],
	"boutique": ["✦ STYLE", Color(1.0, 0.8, 0.3)], "barber": ["✂ 理发", Color(0.4, 0.7, 1.0)],
	"pharmacy": ["✚ 药房", Color(0.3, 1.0, 0.4)], "theater": ["🎭 剧场", Color(1.0, 0.85, 0.35)],
	"robot_cafe": ["🤖 ROBO CAFÉ", Color(0.3, 0.95, 1.0)], "holo_theater": ["◈ HOLO", Color(0.6, 0.4, 1.0)],
	"gym": ["💪 GYM", Color(1.0, 0.4, 0.2)], "market": ["🛒 市集", Color(1.0, 0.7, 0.2)],
}
const CARTS := [
	{"name": "🍢 烤串小推车", "col": "coral", "lines": ["刚出炉的烤串～", "多放孜然？", "夜宵来一串！"]},
	{"name": "🍥 关东煮", "col": "amber", "lines": ["萝卜炖得正入味", "暖暖胃吧", "汤底熬了一下午"]},
	{"name": "🍧 糖水铺", "col": "pink", "lines": ["杨枝甘露还有最后几碗", "双皮奶要不要？", "夏夜来碗糖水"]},
]

var main: Node
var _signs: Array = []            # [{mats:[StandardMaterial3D], glow:MeshInstance3D, base:float, flicker:bool, pos}]
var _sig := ""
var _halo_mm: MultiMeshInstance3D
var _halo_mat: StandardMaterial3D
var _carts: Array = []            # [{node, pos, name, owner, lines, steam}]
var _cart_root: Node3D
var _label: Label3D
var _on := 0.0
var _rng := RandomNumberGenerator.new()
var _rebuild_t := 0.0
var _tick_t := 0.0


func setup(m: Node) -> void:
	main = m
	name = "NightCity"
	_rng.seed = 3701
	_label = FX.label(self, "", Vector3.ZERO, 36, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


# ================================================================ 招牌 ====
func _signature() -> String:
	var s := ""
	for b in State.buildings.values():
		if SIGNS.has(str(b.get("kind", ""))) and str(b.get("status", "open")) != "construction":
			s += str(b.get("id", "")) + ","
	return s


func _rebuild_signs() -> void:
	for s in _signs:
		if is_instance_valid(s["node"]):
			(s["node"] as Node).queue_free()
	_signs.clear()
	for b in State.buildings.values():
		var kind := str(b.get("kind", ""))
		if not SIGNS.has(kind) or str(b.get("status", "open")) == "construction":
			continue
		var f := FX.facing_vec(b)
		var half := (float(b["d"]) if absf(f.z) > 0.5 else float(b["w"])) / 2.0
		var y := clampf(float(b.get("h", 8)) * 0.55, 3.2, 6.5)
		var n := Node3D.new()
		add_child(n)
		n.global_position = Vector3(float(b["x"]), y, float(b["z"])) + f * (half + 0.25)
		n.rotation.y = atan2(f.x, f.z)
		var col: Color = SIGNS[kind][1]
		var txt := str(SIGNS[kind][0])
		# 霓虹字（Label3D 的 modulate 超过 1 → HDR 发光，配合 glow 后处理）
		var l := FX.label(n, txt, Vector3.ZERO, 72, col, false)
		l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		l.outline_modulate = col.darkened(0.5)
		l.outline_size = 18
		l.double_sided = false
		# 灯管边框（四根细发光条）
		var w := clampf(txt.length() * 0.42, 1.6, 4.6)
		var tm := FX.mat(col, 0.3, 0.2)
		for e in [[Vector3(w, 0.05, 0.05), Vector3(0, 0.42, -0.02)], [Vector3(w, 0.05, 0.05), Vector3(0, -0.42, -0.02)],
				[Vector3(0.05, 0.84, 0.05), Vector3(-w / 2, 0, -0.02)], [Vector3(0.05, 0.84, 0.05), Vector3(w / 2, 0, -0.02)]]:
			FX.box(n, e[0], e[1], tm, false)
		# 背板
		FX.box(n, Vector3(w + 0.2, 1.0, 0.06), Vector3(0, 0, -0.08), FX.mat(Color(0.06, 0.06, 0.08), 0.5), false)
		# 墙面辉光（非广告牌：贴在墙上的柔光面）
		var glow := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(w * 2.2, 2.6)
		glow.mesh = q
		glow.material_override = FX.glow_mat(Color(col.r, col.g, col.b, 0.0), null, false)
		glow.position = Vector3(0, 0, -0.03)
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(glow)
		_signs.append({"node": n, "label": l, "tube": tm, "glow": glow, "col": col,
			"flicker": _rng.randf() < 0.12, "ph": _rng.randf() * 10.0, "pos": n.global_position})


# ================================================================ 路灯光晕 ====
func _near_cross(v: float, roads: Array, key: String) -> bool:
	for r in roads:
		if absf(float(r[key]) - v) < float(r["width"]) / 2 + 5.0:
			return true
	return false


## 与 town_builder._build_lamps 相同的灯泡位置
func _build_halos() -> void:
	var roads: Dictionary = State.map.get("roads", {})
	var pts: Array = []
	for r in roads.get("vertical", []):
		var x := float(r["x"]) + float(r["width"]) / 2 + 2.4
		var z := float(r["span"][0]) + 14.0
		while z < float(r["span"][1]) - 8:
			if not _near_cross(z, roads.get("horizontal", []), "z"):
				pts.append(Vector3(x - 0.6, 4.8, z))
			z += 26.0
	for r in roads.get("horizontal", []):
		var z := float(r["z"]) + float(r["width"]) / 2 + 2.4
		var x := float(r["span"][0]) + 14.0
		while x < float(r["span"][1]) - 8:
			if not _near_cross(x, roads.get("vertical", []), "x"):
				pts.append(Vector3(x, 4.8, z - 0.6))
			x += 26.0
	if pts.is_empty():
		return
	var q := QuadMesh.new()
	q.size = Vector2(3.2, 3.2)
	_halo_mat = FX.glow_mat(Color(1.0, 0.82, 0.55, 0.0))
	q.material = _halo_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	mm.instance_count = pts.size()
	for i in pts.size():
		mm.set_instance_transform(i, Transform3D(Basis(), pts[i]))
	_halo_mm = MultiMeshInstance3D.new()
	_halo_mm.multimesh = mm
	_halo_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_halo_mm)


# ================================================================ 夜宵小推车 ====
func _build_carts() -> void:
	_cart_root = Node3D.new()
	_cart_root.name = "NightCarts"
	add_child(_cart_root)
	var plaza := FX.plaza_center()
	var spots := [plaza + Vector3(-18, 0.2, 20), plaza + Vector3(20, 0.2, 18)]
	var roads: Dictionary = State.map.get("roads", {})
	for rv in roads.get("vertical", []):
		if str(rv.get("name", "")) != "":
			var sp: Array = rv["span"]
			spots.append(Vector3(float(rv["x"]) + float(rv["width"]) / 2 + 1.8, 0.2, (float(sp[0]) + float(sp[1])) / 2 + 6.0))
			break
	for i in mini(CARTS.size(), spots.size()):
		var c: Dictionary = CARTS[i]
		var col := ArtStyle.sw(str(c["col"]))
		var n := Node3D.new()
		_cart_root.add_child(n)
		n.global_position = spots[i]
		n.rotation.y = _rng.randf() * TAU
		var wood := FX.mat(ArtStyle.sw("wood"), 0.8)
		FX.box(n, Vector3(1.8, 0.9, 0.9), Vector3(0, 0.75, 0), FX.mat(col, 0.6))
		FX.box(n, Vector3(1.9, 0.06, 1.0), Vector3(0, 1.22, 0), wood)
		for sx in [-0.85, 0.85]:
			FX.box(n, Vector3(0.05, 1.3, 0.05), Vector3(sx, 1.9, 0.42), wood)
			FX.box(n, Vector3(0.05, 1.3, 0.05), Vector3(sx, 1.9, -0.42), wood)
		# 条纹顶棚
		for s in 5:
			FX.box(n, Vector3(0.4, 0.05, 1.2), Vector3(-0.8 + s * 0.4, 2.58, 0), FX.mat(col if s % 2 == 0 else ArtStyle.sw("white"), 0.8))
		# 车轮
		for sx in [-0.6, 0.6]:
			var wh := FX.cyl(n, 0.28, 0.28, 0.08, Vector3(sx, 0.3, 0.48), FX.mat(ArtStyle.sw("charcoal"), 0.5))
			wh.rotation.x = PI / 2
		# 串灯（6 颗小球，夜里发光）
		var bulbs := FX.mat(Color(1.0, 0.85, 0.5), 0.3, 3.0)
		for k in 6:
			FX.sphere(n, 0.06, Vector3(-0.85 + k * 0.34, 2.45 - sin(k / 5.0 * PI) * 0.12, 0.6), bulbs, 6)
		var lamp := OmniLight3D.new()
		lamp.omni_range = 6.0
		lamp.light_color = Color(1.0, 0.75, 0.45)
		lamp.light_energy = 1.2
		lamp.shadow_enabled = false
		lamp.position = Vector3(0, 2.2, 0.3)
		n.add_child(lamp)
		# 锅 + 热气
		FX.cyl(n, 0.3, 0.26, 0.25, Vector3(0.3, 1.38, 0), FX.mat(ArtStyle.sw("graphite"), 0.3, 0.0, 0.8))
		var steam := _steam()
		steam.position = Vector3(0.3, 1.6, 0)
		n.add_child(steam)
		FX.label(n, str(c["name"]), Vector3(0, 3.0, 0), 52, Color(1.4, 1.2, 0.9))
		var owner := Character.new()
		n.add_child(owner)
		owner.setup({"id": "night_cart_%d" % i, "name": "", "pos": [0, 0], "anim": "cook", "visible": true, "alive": true},
			{"top": col.to_html(), "skin": ["#f1c9a5", "#e0ac84", "#c68a62"][i % 3], "hair": "#2b1b12", "accessory": "apron"})
		owner.set_show_name(false)
		owner.position = Vector3(0, 0, -0.9)
		owner.set_local_anim("cook")
		_carts.append({"node": n, "pos": n.global_position + n.global_basis * Vector3(0, 0, 1.3), "name": c["name"],
			"owner": owner, "lines": c["lines"], "steam": steam})


func _steam() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 14
	p.lifetime = 2.2
	p.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 5, 4))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.6
	pm.gravity = Vector3(0.05, 0.25, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.5, 0.5)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.vertex_color_use_as_albedo = true
	qm.albedo_texture = FX.radial_tex()
	q.material = qm
	p.draw_pass_1 = q
	return p


# ================================================================ 交互 ====
func try_interact() -> bool:
	if _cart_root == null or not _cart_root.visible:
		return false
	var p := FX.player(main)
	if p == null:
		return false
	var c := FX.nearest(_carts, p.global_position, 2.2)
	if c.is_empty():
		return false
	var lines: Array = c["lines"]
	State.toast.emit("%s：摊主递来一份'老顾客尝鲜'，热乎乎的～" % str(c["name"]), "ok")
	FX.ping(main, "night_snack")
	var o = c.get("owner")
	if o and is_instance_valid(o):
		o._set_bubble(str(lines[_rng.randi() % lines.size()]), State.game_t + 3.0, "say")
	if p.get("avatar"):
		p.avatar.set_local_anim("eat")
	FX.sfx(self, "coin", 1.2)
	return true


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	_rebuild_t -= delta
	if _rebuild_t <= 0.0:
		_rebuild_t = 5.0
		var s := _signature()
		if s != _sig:
			_sig = s
			_rebuild_signs()
		if _halo_mm == null:
			_build_halos()
		if _cart_root == null:
			_build_carts()
	var h := State.hour_f()
	var env = main.get("env")
	var night: float = float(env.night) if env else (1.0 if h >= 19.0 or h < 5.5 else 0.0)
	_on = move_toward(_on, clampf((night - 0.2) / 0.5, 0.0, 1.0), delta * 0.5)
	var t := Time.get_ticks_msec() / 1000.0
	var cp := FX.cam_pos(self)
	# v77：招牌 / 光晕每 0.1 秒更新一次（闪烁节奏仍可辨）
	_tick_t -= delta
	var do_signs := _tick_t <= 0.0
	if do_signs:
		_tick_t = 0.1
	# 招牌：点亮 + 接触不良闪烁；远处（>160m）隐藏
	for s in (_signs if do_signs else []):
		var n: Node3D = s["node"]
		n.visible = cp.distance_to(s["pos"]) < 160.0
		if not n.visible:
			continue
		var k := _on
		if s["flicker"] and _on > 0.5:
			var ft := fmod(t + float(s["ph"]), 7.0)
			if ft < 0.5 and fmod(ft, 0.12) < 0.06:
				k = 0.15
		var col: Color = s["col"]
		(s["label"] as Label3D).modulate = col.lerp(col * 2.6, k) if k > 0.05 else col.darkened(0.35)
		(s["tube"] as StandardMaterial3D).emission_energy_multiplier = 0.2 + k * 4.0
		var gm: StandardMaterial3D = (s["glow"] as MeshInstance3D).material_override
		gm.albedo_color.a = 0.35 * k
		(s["glow"] as MeshInstance3D).visible = k > 0.02
	# 路灯光晕：雨 / 雾 → 更大更亮
	if _halo_mm:
		var kind := str(State.weather.get("kind", "sunny"))
		var wet := 1.0 if kind in ["rain", "storm", "fog", "snow"] else 0.0
		_halo_mat.albedo_color.a = _on * (0.35 + wet * 0.25)
		(_halo_mm.multimesh.mesh as QuadMesh).size = Vector2.ONE * (3.2 + wet * 2.0)
		_halo_mm.visible = _on > 0.02
	# 夜宵推车：19:00~02:00
	if _cart_root:
		var open := h >= 19.0 or h < 2.0
		_cart_root.visible = open
		_label.visible = false
		if open:
			var p := FX.player(main)
			if p:
				var c := FX.nearest(_carts, p.global_position, 2.2)
				if not c.is_empty():
					_label.text = "%s（E 光顾）" % str(c["name"])
					_label.global_position = (c["pos"] as Vector3) + Vector3(0, 2.2, 0)
					_label.visible = true
