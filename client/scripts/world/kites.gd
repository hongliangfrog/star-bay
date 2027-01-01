extends Node3D
## v65 风筝：公园 / 海滩上空常驻几只 NPC 风筝（风越大飞越高）；风筝摊 E 放风筝 → 手里牵线，
## 风筝跟在玩家身后上空飘动，按 E 收线。风力 < 0.15 时飞不起来。ping "kite"。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")

const STYLES := [["🐟 鲤鱼", "coral"], ["🦅 老鹰", "wood"], ["🦋 蝴蝶", "lavender"], ["🐉 蜈蚣龙", "signal_red"], ["⭐ 星星", "yellow"], ["🤖 小湾", "sky"]]

var main: Node
var _npc: Array = []        # [{node, anchor, ph, line}]
var _mine: Node3D
var _mine_line: MeshInstance3D
var _mine_style := 0
var _flying := false
var _stall_pos := Vector3.ZERO
var _label: Label3D
var _built := false
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "Kites"
	_rng.seed = 6500
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


func _kite(style: int) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	var mdl := ModelCache.make("props_v53", "kite")
	var col := ArtStyle.sw(str(STYLES[style][1]))
	if mdl:
		n.add_child(mdl)
	else:
		var m := FX.mat(col, 0.7)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		var body := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(1.4, 1.0, 0.02)
		body.mesh = pr
		body.material_override = m
		body.position.y = 0.5
		n.add_child(body)
		var low := MeshInstance3D.new()
		var pr2 := PrismMesh.new()
		pr2.size = Vector3(1.4, 1.4, 0.02)
		low.mesh = pr2
		low.material_override = FX.mat(col.lightened(0.3), 0.7)
		(low.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
		low.rotation.z = PI
		low.position.y = -0.7
		n.add_child(low)
		FX.box(n, Vector3(0.04, 2.4, 0.04), Vector3(0, -0.1, 0.02), FX.mat(ArtStyle.sw("wood"), 0.8), false)
	# 尾巴：一串蝴蝶结
	var tail := Node3D.new()
	tail.name = "Tail"
	n.add_child(tail)
	for k in 6:
		var b := FX.box(tail, Vector3(0.25, 0.1, 0.02), Vector3(0, -1.5 - k * 0.45, 0), FX.mat([col, ArtStyle.sw("white")][k % 2], 0.7), false)
		b.name = "B%d" % k
	return n


func _line() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = ImmediateMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.95, 0.95, 0.9, 0.7)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _draw_line(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var im := mi.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for k in 13:
		var tt := k / 12.0
		var p := a.lerp(b, tt) - Vector3(0, sin(tt * PI) * a.distance_to(b) * 0.06, 0)   # 下垂
		im.surface_add_vertex(p)
	im.surface_end()


func _build() -> void:
	_built = true
	var anchors: Array = FX.park_centers()
	anchors.append(Vector3(378, 0.2, 40))          # 海滩（v82：随海滨东移 +128，原 250）
	anchors.append(Vector3(-252, 0.2, -110))       # 西山
	for i in mini(5, anchors.size() + 2):
		var a: Vector3 = anchors[i % anchors.size()] + Vector3(_rng.randf_range(-8, 8), 0.2, _rng.randf_range(-8, 8))
		_npc.append({"node": _kite(i % STYLES.size()), "anchor": a, "ph": _rng.randf() * TAU, "line": _line()})
	var parks := FX.park_centers()
	_stall_pos = (parks[0] as Vector3) + Vector3(-6, 0.2, 8) if not parks.is_empty() else FX.plaza_center() + Vector3(-12, 0.2, 16)
	var st := Node3D.new()
	add_child(st)
	st.global_position = _stall_pos
	FX.box(st, Vector3(1.8, 0.9, 0.8), Vector3(0, 0.45, 0), FX.mat(ArtStyle.sw("wood_light"), 0.8))
	for k in 4:
		var mini_k := _kite(k)
		mini_k.reparent(st)
		mini_k.position = Vector3(-0.6 + k * 0.4, 1.6, -0.3)
		mini_k.scale = Vector3.ONE * 0.3
	FX.label(st, "🪁 风筝摊", Vector3(0, 2.6, 0), 48, Color(1.2, 1.1, 0.9))


func _wind() -> float:
	return float(State.weather.get("wind", 0.2))


func try_interact() -> bool:
	var p := FX.player(main)
	if p == null or not _built:
		return false
	if _flying:
		_flying = false
		if _mine:
			_mine.queue_free()
			_mine = null
		if _mine_line:
			_mine_line.queue_free()
			_mine_line = null
		State.toast.emit("🪁 你把风筝收了回来", "info")
		return true
	if p.global_position.distance_to(_stall_pos) > 2.4:
		return false
	if _wind() < 0.15 or str(State.weather.get("kind", "sunny")) in ["rain", "storm"]:
		State.toast.emit("🪁 今天风太小（或下雨），风筝飞不起来", "info")
		return true
	_mine_style = (_mine_style + 1) % STYLES.size()
	_mine = _kite(_mine_style)
	_mine.global_position = p.global_position + Vector3(0, 3, 0)
	_mine_line = _line()
	_flying = true
	State.toast.emit("🪁 %s风筝飞起来啦！边走边放，E 收线" % str(STYLES[_mine_style][0]), "ok")
	FX.ping(main, "kite")
	return true


func fly_from(pos: Vector3) -> bool:
	# v82（§9.3 I7）：任意点起飞——城市元素风筝摊（CityElements）入口；风力检查与起飞逻辑同 try_interact
	if _flying or not _built:
		return false
	if _wind() < 0.15 or str(State.weather.get("kind", "sunny")) in ["rain", "storm"]:
		State.toast.emit("🪁 今天风太小（或下雨），风筝飞不起来", "info")
		return true
	_mine_style = (_mine_style + 1) % STYLES.size()
	_mine = _kite(_mine_style)
	_mine.global_position = pos + Vector3(0, 3, 0)
	_mine_line = _line()
	_flying = true
	State.toast.emit("🪁 %s风筝飞起来啦！边走边放，E 收线" % str(STYLES[_mine_style][0]), "ok")
	FX.ping(main, "kite")
	return true


func _sway(n: Node3D, target: Vector3, t: float, ph: float, delta: float) -> void:
	n.global_position = n.global_position.lerp(target, clampf(delta * 1.5, 0.0, 1.0))
	n.rotation = Vector3(-0.5 + sin(t * 1.3 + ph) * 0.15, sin(t * 0.4 + ph) * 0.3, sin(t * 1.9 + ph) * 0.25)
	var tail := n.get_node_or_null("Tail")
	if tail:
		for k in tail.get_child_count():
			var b := tail.get_child(k) as Node3D
			b.position.x = sin(t * 3.0 + k * 0.7 + ph) * 0.12 * k
			b.rotation.z = sin(t * 4.0 + k) * 0.5


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	var t := Time.get_ticks_msec() / 1000.0
	var w := _wind()
	var kind := str(State.weather.get("kind", "sunny"))
	var fly_ok := w >= 0.15 and not (kind in ["rain", "storm", "snow"]) and State.hour_f() > 7.0 and State.hour_f() < 18.5
	var wd := Vector3(0.8, 0, 0.6).normalized()
	var height := 14.0 + w * 30.0
	var cp := FX.cam_pos(self)
	for k in _npc:
		var n: Node3D = k["node"]
		var a: Vector3 = k["anchor"]
		var vis: bool = fly_ok and cp.distance_to(a) < 220.0
		n.visible = vis
		(k["line"] as MeshInstance3D).visible = vis
		if not vis:
			continue
		var ph: float = k["ph"]
		var target := a + wd * (10.0 + w * 10.0) + Vector3(sin(t * 0.3 + ph) * 4.0, height + sin(t * 0.5 + ph) * 2.0, cos(t * 0.27 + ph) * 3.0)
		_sway(n, target, t, ph, delta)
		_draw_line(k["line"], a + Vector3(0, 1.2, 0), n.global_position - Vector3(0, 0.2, 0))
	if _flying and _mine:
		var p := FX.player(main)
		if p == null or not fly_ok:
			try_interact()
		else:
			var hand := p.global_position + Vector3(0, 1.3, 0)
			var target := hand + wd * (6.0 + w * 8.0) + Vector3(sin(t * 0.6) * 2.5, height * 0.7 + sin(t * 0.8) * 1.5, 0)
			_sway(_mine, target, t, 0.0, delta)
			_draw_line(_mine_line, hand, _mine.global_position - Vector3(0, 0.2, 0))
	_label.visible = false
	var pl := FX.player(main)
	if pl and not _flying and pl.global_position.distance_to(_stall_pos) < 2.4:
		_label.text = "🪁 E 放风筝（风力 %d 级）" % int(w * 10.0)
		_label.global_position = _stall_pos + Vector3(0, 3.0, 0)
		_label.visible = true
