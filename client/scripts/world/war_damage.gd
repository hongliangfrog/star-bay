extends Node3D
## 战后受损建筑的可视化（v19）：服务器在 building.ext.inv_damage 标记受损 → 冒烟 + 焦黑罩 + 余火 + 修复进度牌。
## 修复完成（ext 里没有 inv_damage）时自动移除。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var _fx: Dictionary = {}     # bid -> Node3D
var _mat_char: StandardMaterial3D
var _mat_smoke: StandardMaterial3D


func _ready() -> void:
	_mat_char = StandardMaterial3D.new()
	_mat_char.albedo_color = Color(0.08, 0.07, 0.06, 0.45)
	_mat_char.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_char.roughness = 1.0
	_mat_char.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_smoke = StandardMaterial3D.new()
	_mat_smoke.albedo_color = Color(0.22, 0.21, 0.2, 0.55)
	_mat_smoke.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_smoke.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_smoke.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mat_smoke.vertex_color_use_as_albedo = true
	State.hello.connect(func(_d): _refresh_all.call_deferred())
	State.building_changed.connect(_on_building)


func _refresh_all() -> void:
	for b in State.buildings.values():
		_on_building(b)


func _on_building(b: Dictionary) -> void:
	var bid := str(b.get("id", ""))
	var ext = b.get("ext", {})
	var dm = ext.get("inv_damage") if ext is Dictionary else null
	if dm is Dictionary:
		if not _fx.has(bid):
			_fx[bid] = _make(b)
		_set_progress(_fx[bid], float(dm.get("progress", 0.0)))
	elif _fx.has(bid):
		var n: Node3D = _fx[bid]
		_fx.erase(bid)
		if is_instance_valid(n):
			_repaired_fx(n.global_position)
			n.queue_free()


func _make(b: Dictionary) -> Node3D:
	var x := float(b.get("x", 0))
	var z := float(b.get("z", 0))
	var w := float(b.get("w", 8))
	var d := float(b.get("d", 8))
	var h := maxf(2.0, float(b.get("h", 8)))
	var root := Node3D.new()
	root.name = "WarDamage_" + str(b.get("id", ""))
	add_child(root)
	root.position = Vector3(x, 0, z)
	# 焦黑罩：略大于建筑的半透明暗盒（下重上轻的错觉由两层实现）
	for i in 2:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var hh := h * (0.55 if i == 0 else 1.0)
		bm.size = Vector3(w + 0.15 + i * 0.05, hh, d + 0.15 + i * 0.05)
		mi.mesh = bm
		mi.material_override = _mat_char
		mi.position.y = hh / 2.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	# 屋顶冒烟（1~2 股）
	var n_smoke := 1 + absi(hash(str(b.get("id", ""))) % 2)
	for i in n_smoke:
		var p := CPUParticles3D.new()
		p.amount = 24
		p.lifetime = 4.0
		p.preprocess = 4.0
		var q := QuadMesh.new()
		q.size = Vector2(2.2, 2.2)
		q.material = _mat_smoke
		p.mesh = q
		p.direction = Vector3(0.15, 1, 0)
		p.spread = 12.0
		p.gravity = Vector3(0.4, 0.6, 0)
		p.initial_velocity_min = 1.2
		p.initial_velocity_max = 2.2
		p.scale_amount_min = 0.8
		p.scale_amount_max = 2.4
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.4))
		curve.add_point(Vector2(1, 1.6))
		p.scale_amount_curve = curve
		var grad := Gradient.new()
		grad.set_color(0, Color(0.15, 0.13, 0.12, 0.7))
		grad.set_color(1, Color(0.4, 0.4, 0.4, 0.0))
		p.color_ramp = grad
		p.position = Vector3((i - 0.5) * w * 0.4, h + 0.3, (0.5 - i) * d * 0.25)
		root.add_child(p)
	# 余火：门口一盏闪烁的橙光
	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.45, 0.15)
	fire.light_energy = 1.6
	fire.omni_range = 5.0
	fire.position = Vector3(0, 1.2, d / 2.0 + 0.6)
	fire.set_meta("flicker", true)
	root.add_child(fire)
	# 修复进度牌
	var lbl := Label3D.new()
	lbl.name = "Progress"
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 48
	lbl.pixel_size = 0.01
	lbl.outline_size = 10
	lbl.modulate = ArtStyle.sw("amber")
	lbl.position = Vector3(0, h + 2.2, 0)
	lbl.no_depth_test = true
	root.add_child(lbl)
	root.set_meta("fire", fire)
	root.set_meta("name", str(b.get("name", "")))
	return root


func _set_progress(n: Node3D, prog: float) -> void:
	var lbl := n.get_node_or_null("Progress") as Label3D
	if lbl:
		lbl.text = "🔧 %s 重建中 %d%%" % [str(n.get_meta("name", "")), int(round(prog * 100.0))]
	# 修得越多，焦黑越淡、火越小
	for c in n.get_children():
		if c is CPUParticles3D:
			var want := maxi(6, int(24 * (1.0 - prog * 0.7)))
			if (c as CPUParticles3D).amount != want:      # 改 amount 会重启粒子，只在进度变化时改
				(c as CPUParticles3D).amount = want


func _process(_delta: float) -> void:
	if _fx.is_empty():
		return
	var t := Time.get_ticks_msec() / 1000.0
	for n in _fx.values():
		if is_instance_valid(n):
			var f: OmniLight3D = n.get_meta("fire")
			if f:
				f.light_energy = 1.2 + sin(t * 13.0 + n.position.x) * 0.35 + sin(t * 7.3) * 0.25


func _repaired_fx(pos: Vector3) -> void:
	# 修好了：一圈金色光点 + 提示
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 40
	p.lifetime = 1.6
	p.explosiveness = 0.9
	var s := SphereMesh.new()
	s.radius = 0.12
	s.height = 0.24
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("gold")
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s.material = m
	p.mesh = s
	p.direction = Vector3.UP
	p.spread = 60.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 6.0
	add_child(p)
	p.global_position = pos + Vector3(0, 3, 0)
	get_tree().create_timer(2.5).timeout.connect(p.queue_free)
	State.toast.emit("🏗 大家一起把受损的建筑修好了", "info")


