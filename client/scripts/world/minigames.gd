extends Node3D
## v33 小游戏合集：🎯 海滨气球射击 / 🏅 博物馆寻徽章 / 📦 城市快递跑酷。
## 纪录存 user://minigames.json；不上报服务器金钱，只发 progress_ping。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Interior := preload("res://scripts/interior/interior_manager.gd")
const SAVE := "user://minigames.json"

const BALLOON_STALL := Vector3(370.0, 0.2, -40.0)   # v82：海滨气球摄击，随海滨东移 +128（原 242）
const BALLOON_TIME := 30.0
const COURIER_TIME := 60.0

var main: Node
var _rec: Dictionary = {}
var _hud: Label
var _hud_layer: CanvasLayer
var _hud_hide := 0.0
var _hint: Label3D
var _rng := RandomNumberGenerator.new()
# 气球
var _bal_on := false
var _bal_t := 0.0
var _bal_score := 0
var _bal_spawn := 0.0
var _balloons: Array = []        # {node, v, gold}
# 快递
var _cou_on := false
var _cou_t := 0.0
var _cou_target := ""
var _cou_pos := Vector3.ZERO
var _beam: MeshInstance3D
var _kiosk_pos := Vector3.ZERO
# 寻徽章
var _badge_root_id := 0
var _badges: Array = []
var _badge_found := 0


func setup(m: Node) -> void:
	main = m
	name = "MiniGames"
	_rng.randomize()
	_load()
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 6
	add_child(_hud_layer)
	_hud = Label.new()
	_hud.anchor_left = 0.5
	_hud.anchor_right = 0.5
	_hud.anchor_top = 0.08
	_hud.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.add_theme_font_size_override("font_size", 26)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_hud.add_theme_constant_override("outline_size", 8)
	_hud.visible = false
	_hud_layer.add_child(_hud)
	_hint = Label3D.new()
	_hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hint.no_depth_test = true
	_hint.font_size = 36
	_hint.pixel_size = 0.007
	_hint.outline_size = 10
	_hint.modulate = ArtStyle.sw("gold")
	_hint.visible = false
	add_child(_hint)
	_build_stall()
	_build_kiosk()
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.8
	cm.bottom_radius = 0.8
	cm.height = 80.0
	_beam.mesh = cm
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(1.0, 0.8, 0.3, 0.35)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.emission_enabled = true
	bm.emission = Color(1.0, 0.8, 0.3)
	bm.emission_energy_multiplier = 2.0
	_beam.material_override = bm
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false
	add_child(_beam)


func _player() -> Node3D:
	var life = main.get("life") if main else null
	return life.player if life and life.active else null


func _m(c: Color, r := 0.6, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	if e > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
	return m


func _box(p: Node3D, s: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


func _build_stall() -> void:
	var st := Node3D.new()
	st.name = "BalloonStall"
	st.position = BALLOON_STALL
	add_child(st)
	_box(st, Vector3(1.4, 1.0, 3.0), Vector3(0, 0.5, 0), _m(ArtStyle.sw("wood_light"), 0.8))
	for i in 6:
		_box(st, Vector3(1.8, 0.06, 0.5), Vector3(0.2, 2.6, -1.25 + i * 0.5), _m(ArtStyle.sw("coral") if i % 2 == 0 else ArtStyle.sw("white"), 0.8))
	for sz in [-1.4, 1.4]:
		_box(st, Vector3(0.08, 2.6, 0.08), Vector3(-0.6, 1.3, sz), _m(ArtStyle.sw("wood_dark")))
		_box(st, Vector3(0.08, 2.6, 0.08), Vector3(0.9, 1.3, sz), _m(ArtStyle.sw("wood_dark")))
	# 展示墙上的气球
	for i in 8:
		var b := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.18
		sm.height = 0.42
		b.mesh = sm
		b.material_override = _m(Color.from_hsv(i / 8.0, 0.7, 1.0), 0.3)
		b.position = Vector3(0.95, 1.4 + (i % 2) * 0.45, -1.2 + (i / 2) * 0.8)
		st.add_child(b)
	var lbl := Label3D.new()
	lbl.text = "🎯 气球射击"
	lbl.font_size = 64
	lbl.pixel_size = 0.01
	lbl.outline_size = 10
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(0, 3.2, 0)
	st.add_child(lbl)


func _build_kiosk() -> void:
	var door := Interior.static_door_world("expo_main")
	if door == Vector3.INF:
		return
	_kiosk_pos = door + Vector3(-4.0, 0.2, 6.0)
	var k := Node3D.new()
	k.name = "CourierKiosk"
	k.position = _kiosk_pos
	add_child(k)
	_box(k, Vector3(1.6, 1.1, 1.0), Vector3(0, 0.55, 0), _m(ArtStyle.sw("amber"), 0.5))
	_box(k, Vector3(1.8, 0.1, 1.2), Vector3(0, 2.3, 0), _m(ArtStyle.sw("graphite"), 0.4))
	for sx in [-0.8, 0.8]:
		_box(k, Vector3(0.06, 2.3, 0.06), Vector3(sx, 1.15, 0.5), _m(ArtStyle.sw("graphite")))
	for i in 3:
		_box(k, Vector3(0.4, 0.3, 0.4), Vector3(-0.45 + i * 0.45, 1.25, 0), _m(ArtStyle.sw("sand"), 0.8))
	var lbl := Label3D.new()
	lbl.text = "📦 快递跑酷"
	lbl.font_size = 64
	lbl.pixel_size = 0.01
	lbl.outline_size = 10
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(0, 2.9, 0)
	k.add_child(lbl)


# ================================================================ E 入口 ====
func try_interact() -> bool:
	var p := _player()
	if p == null:
		return false
	var pp := p.global_position
	if not _bal_on and pp.distance_to(BALLOON_STALL) < 3.5:
		_start_balloons()
		return true
	if not _cou_on and _kiosk_pos != Vector3.ZERO and pp.distance_to(_kiosk_pos) < 3.0:
		_start_courier()
		return true
	return false


func _show_hud(t: String) -> void:
	_hud.text = t
	_hud.visible = true
	_hud_hide = 0.0


func _end_hud(t: String) -> void:
	_hud.text = t
	_hud.visible = true
	_hud_hide = 4.0


# ================================================================ 🎯 气球射击 ====
func _start_balloons() -> void:
	_bal_on = true
	_bal_t = BALLOON_TIME
	_bal_score = 0
	_bal_spawn = 0.0
	State.toast.emit("🎯 气球射击：30 秒内用鼠标左键打气球，金色 3 分！", "info")


func _spawn_balloon() -> void:
	var gold := _rng.randf() < 0.15
	var b := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.8
	sm.radial_segments = 14
	sm.rings = 7
	b.mesh = sm
	b.material_override = _m(ArtStyle.sw("gold") if gold else Color.from_hsv(_rng.randf(), 0.75, 1.0), 0.25, 0.6 if gold else 0.0)
	add_child(b)
	b.global_position = BALLOON_STALL + Vector3(_rng.randf_range(6.0, 16.0), 0.4, _rng.randf_range(-7.0, 7.0))
	_balloons.append({"node": b, "v": Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(1.2, 2.2), _rng.randf_range(-0.4, 0.4)), "gold": gold})


func _unhandled_input(ev: InputEvent) -> void:
	if not _bal_on:
		return
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		var sp: Vector2 = (ev as InputEventMouseButton).position
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			sp = get_viewport().get_visible_rect().size / 2.0
		var o := cam.project_ray_origin(sp)
		var d := cam.project_ray_normal(sp)
		var best := -1
		var bd := 1e9
		for i in _balloons.size():
			var c: Vector3 = (_balloons[i]["node"] as Node3D).global_position
			var t := (c - o).dot(d)
			if t < 0.0:
				continue
			var dist := (o + d * t).distance_to(c)
			if dist < 0.5 and t < bd:
				bd = t
				best = i
		if best >= 0:
			var bb: Dictionary = _balloons[best]
			var n: Node3D = bb["node"]
			var pts := 3 if bool(bb["gold"]) else 1
			_bal_score += pts
			Juice.sparkle(n.global_position, ArtStyle.sw("gold") if bool(bb["gold"]) else ArtStyle.sw("white"))
			Juice.float_text(n.global_position + Vector3(0, 0.5, 0), "+%d" % pts, ArtStyle.sw("gold"), 48)
			Juice.play("hit")
			n.queue_free()
			_balloons.remove_at(best)
		get_viewport().set_input_as_handled()


func _tick_balloons(delta: float) -> void:
	_bal_t -= delta
	_bal_spawn -= delta
	if _bal_spawn <= 0.0:
		_bal_spawn = _rng.randf_range(0.35, 0.8)
		_spawn_balloon()
	var t := Time.get_ticks_msec() / 1000.0
	for i in range(_balloons.size() - 1, -1, -1):
		var b: Dictionary = _balloons[i]
		var n: Node3D = b["node"]
		var v: Vector3 = b["v"]
		n.global_position += (v + Vector3(sin(t * 2.0 + i) * 0.3, 0, 0)) * delta
		if n.global_position.y > 12.0:
			n.queue_free()
			_balloons.remove_at(i)
	_show_hud("🎯 气球射击  %d 分   剩余 %.0f 秒   纪录 %d" % [_bal_score, maxf(_bal_t, 0.0), int(_rec.get("balloon_best", 0))])
	if _bal_t <= 0.0:
		_bal_on = false
		for b in _balloons:
			(b["node"] as Node).queue_free()
		_balloons.clear()
		var best := int(_rec.get("balloon_best", 0))
		var msg := "🎯 结束：%d 分" % _bal_score
		if _bal_score > best:
			_rec["balloon_best"] = _bal_score
			msg += "  🏆 新纪录！"
			Juice.play("achievement")
			_save()
		_end_hud(msg)
		preload("res://scripts/world/fx_util.gd").ping(main, "minigame_balloon")


# ================================================================ 📦 快递跑酷 ====
func _start_courier() -> void:
	var ids: Array = Interior.STATIC_BUILDINGS.keys().filter(func(k): return k != "expo_main")
	_cou_target = str(ids[_rng.randi() % ids.size()])
	_cou_pos = Interior.static_door_world(_cou_target) + Vector3(-2.0, 0, 0)
	_cou_on = true
	_cou_t = COURIER_TIME
	_beam.global_position = Vector3(_cou_pos.x, 40.0, _cou_pos.z)
	_beam.visible = true
	var p := _player()
	if p and p.get("avatar"):
		p.avatar.hold("parcel")
	State.toast.emit("📦 把包裹送到【%s】！跟着金色光柱，60 秒内送达" % str(Interior.STATIC_BUILDINGS[_cou_target]["name"]), "info")


func _tick_courier(delta: float) -> void:
	_cou_t -= delta
	var p := _player()
	if p == null:
		return
	var d := Vector2(p.global_position.x - _cou_pos.x, p.global_position.z - _cou_pos.z).length()
	_show_hud("📦 送往 %s   %d m   剩余 %.0f 秒" % [str(Interior.STATIC_BUILDINGS[_cou_target]["name"]), int(d), maxf(_cou_t, 0.0)])
	if d < 4.0:
		var used := COURIER_TIME - _cou_t
		var best := float(_rec.get("courier_best", 999.0))
		var msg := "📦 送达！用时 %.1f 秒" % used
		if used < best:
			_rec["courier_best"] = used
			msg += "  🏆 新纪录！"
			Juice.play("achievement")
			_save()
		else:
			Juice.play("success")
		Juice.sparkle(p.global_position + Vector3(0, 1.5, 0), ArtStyle.sw("gold"))
		_finish_courier(msg)
		preload("res://scripts/world/fx_util.gd").ping(main, "minigame_courier")
	elif _cou_t <= 0.0:
		_finish_courier("📦 超时了……包裹还在手上")


func _finish_courier(msg: String) -> void:
	_cou_on = false
	_beam.visible = false
	var p := _player()
	if p and p.get("avatar"):
		p.avatar.hold("")
	_end_hud(msg)


# ================================================================ 🏅 博物馆寻徽章 ====
func _tick_badges(delta: float) -> void:
	var life = main.get("life")
	if life == null:
		return
	var itr = life.get("interior")
	if itr == null or not bool(itr.inside) or str(itr.bid) != "museum_main":
		_badge_root_id = 0
		_badges.clear()
		return
	var root: Node3D = itr.get("_root")
	if root == null or not is_instance_valid(root):
		return
	if root.get_instance_id() != _badge_root_id:
		_badge_root_id = root.get_instance_id()
		_badges.clear()
		_badge_found = 0
		var w := float(root.get_meta("w", 36.0))
		var dd := float(root.get_meta("d", 26.0))
		for i in 5:
			var b := Node3D.new()
			var coin := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.2
			cm.bottom_radius = 0.2
			cm.height = 0.04
			coin.mesh = cm
			coin.material_override = _m(ArtStyle.sw("gold"), 0.2, 2.0)
			coin.rotation.x = PI / 2
			b.add_child(coin)
			var star := Label3D.new()
			star.text = "★"
			star.font_size = 48
			star.pixel_size = 0.005
			star.modulate = ArtStyle.sw("amber")
			star.position.z = 0.03
			b.add_child(star)
			root.add_child(b)
			b.position = Vector3(_rng.randf_range(-w / 2 + 1.5, w / 2 - 1.5), _rng.randf_range(0.4, 1.4), _rng.randf_range(-dd / 2 + 1.5, dd / 2 - 2.5))
			_badges.append(b)
		State.toast.emit("🏅 博物馆里藏着 5 枚星湾徽章，找找看！", "info")
	var p := _player()
	var t := Time.get_ticks_msec() / 1000.0
	for i in range(_badges.size() - 1, -1, -1):
		var b: Node3D = _badges[i]
		if not is_instance_valid(b):
			_badges.remove_at(i)
			continue
		b.rotation.y = t * 2.0
		b.position.y += sin(t * 2.5 + i) * 0.002
		if p and p.global_position.distance_to(b.global_position) < 1.4:
			_badge_found += 1
			Juice.sparkle(b.global_position, ArtStyle.sw("gold"))
			Juice.play("chime")
			b.queue_free()
			_badges.remove_at(i)
			if _badge_found >= 5:
				_end_hud("🏅 5 / 5 集齐了！获得「徽章收藏家」")
				if not bool(_rec.get("museum_badges", false)):
					_rec["museum_badges"] = true
					_save()
					Juice.play("achievement")
			else:
				_end_hud("🏅 星湾徽章 %d / 5" % _badge_found)


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if _bal_on:
		_tick_balloons(delta)
	if _cou_on:
		_tick_courier(delta)
	_tick_badges(delta)
	if _hud_hide > 0.0:
		_hud_hide -= delta
		if _hud_hide <= 0.0:
			_hud.visible = false
	# 入口提示
	var p := _player()
	_hint.visible = false
	if p == null or bool(main.get("indoor")):
		return
	var pp := p.global_position
	if not _bal_on and pp.distance_to(BALLOON_STALL) < 3.5:
		_hint.text = "🎯 气球射击（E 开始 · 纪录 %d）" % int(_rec.get("balloon_best", 0))
		_hint.global_position = BALLOON_STALL + Vector3(0, 3.8, 0)
		_hint.visible = true
	elif not _cou_on and _kiosk_pos != Vector3.ZERO and pp.distance_to(_kiosk_pos) < 3.0:
		var cb := float(_rec.get("courier_best", 0.0))
		_hint.text = "📦 快递跑酷（E 开始%s）" % ("" if cb <= 0.0 else " · 纪录 %.1f 秒" % cb)
		_hint.global_position = _kiosk_pos + Vector3(0, 3.5, 0)
		_hint.visible = true


func records() -> Dictionary:
	return _rec


func _save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_rec))
		f.close()
	var life = main.get("life") if main else null
	var el = life.get("explore_log") if life else null
	if el:
		el.check()


func _load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var j = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if j is Dictionary:
		_rec = j
