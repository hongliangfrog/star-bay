extends Node3D
## v34 打卡点：全城 12 处"最佳拍照位"。靠近按 E 打卡：闪白 + 快门 → 截图存 user://album/ → 生成明信片文字。
## 记录 user://checkins.json，供探索手册（Z）展示；集齐 12 处印章由 explore_log.check() 发放。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Interior := preload("res://scripts/interior/interior_manager.gd")
const SAVE := "user://checkins.json"
const ALBUM := "user://album"

## [id, 名称, 位置]（地标门前由注册表推导，见 _points()）
const FIXED := [
	["sunset_beach", "🌅 海滨日落位", Vector3(390.0, 0.2, 10.0)],   # v82：随海滨东移 +128（原 262）
	["dock_end", "🛥 码头尽头", Vector3(424.0, 1.2, -60.0)],        # v82：随游艇码头东移 +128（原 296）
	["plaza_fountain", "⛲ 中心广场喷泉", Vector3(-40.0, 0.2, -32.0)],
	["clock_tower", "🕰 钟楼下", Vector3(-6.0, 0.2, -66.0)],
	# 坐标取自 landmarks.gd：摩天轮 (120, 172)、灯塔 (292, 222，河口)、大桥北引桥起点 z≈155
	["ferris_wheel", "🎡 摩天轮下", Vector3(135.0, 0.2, 160.0)],
	["lighthouse", "🗼 望灯塔（沙滩南端）", Vector3(262.0, 0.2, 194.0)],
	["bridge_head", "🌉 星湾大桥桥头", Vector3(14.0, 0.2, 150.0)],
]
const WISHES := ["风很好，想你了。", "今天的星湾也很温柔。", "到此一游，心情 +100。", "如果你也在就好了。",
	"光线刚刚好，就是现在。", "把这一刻寄给未来的自己。", "走累了，就停下来看看天。", "下次一起来吧。"]

var main: Node
var points: Array = []          # [{id, name, pos, node, ring_mat}]
var data: Dictionary = {}
var _hint: Label3D
var _flash: ColorRect
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "CheckIns"
	_rng.randomize()
	_load()
	_hint = Label3D.new()
	_hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hint.no_depth_test = true
	_hint.font_size = 36
	_hint.pixel_size = 0.007
	_hint.outline_size = 10
	_hint.modulate = ArtStyle.sw("gold")
	_hint.visible = false
	add_child(_hint)
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_flash)
	for p in _points():
		_make_marker(p)


static func _points() -> Array:
	var out: Array = []
	for bid in Interior.STATIC_BUILDINGS:
		var b: Dictionary = Interior.STATIC_BUILDINGS[bid]
		var door := Interior.static_door_world(bid)
		out.append([bid, "%s %s门前" % [str(Interior.STATIC_ICONS.get(str(b["kind"]), "📍")), str(b["name"])], door + Vector3(-7.0, 0.2, 4.0)])
	for f in FIXED:
		out.append(f)
	return out


static func total() -> int:
	return _points().size()


func _make_marker(p: Array) -> void:
	var n := Node3D.new()
	n.name = "Check_" + str(p[0])
	add_child(n)
	n.global_position = p[2]
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.05
	tm.rings = 32
	tm.ring_segments = 4
	var ring := MeshInstance3D.new()
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.emission_enabled = true
	rm.emission_energy_multiplier = 1.8
	ring.material_override = rm
	ring.position.y = 0.05
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(ring)
	var icon := Label3D.new()
	icon.name = "Icon"
	icon.font_size = 96
	icon.pixel_size = 0.008
	icon.outline_size = 10
	icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	icon.position.y = 2.2
	n.add_child(icon)
	var e := {"id": str(p[0]), "name": str(p[1]), "pos": p[2], "node": n, "ring_mat": rm, "icon": icon}
	points.append(e)
	_refresh_marker(e)


func _refresh_marker(e: Dictionary) -> void:
	var done := data.has(str(e["id"]))
	var c := ArtStyle.sw("neon_green") if done else ArtStyle.sw("gold")
	(e["ring_mat"] as StandardMaterial3D).albedo_color = c
	(e["ring_mat"] as StandardMaterial3D).emission = c
	(e["icon"] as Label3D).text = "✔" if done else "📷"
	(e["icon"] as Label3D).modulate = c


func _player() -> Node3D:
	var life = main.get("life") if main else null
	return life.player if life and life.active else null


func _near(pp: Vector3) -> Dictionary:
	for e in points:
		if pp.distance_to(e["pos"]) < 2.2:
			return e
	return {}


func try_interact() -> bool:
	var p := _player()
	if p == null:
		return false
	var e := _near(p.global_position)
	if e.is_empty():
		return false
	_snap(e)
	return true


func _snap(e: Dictionary) -> void:
	var p := _player()
	if p and p.get("avatar"):
		p.avatar.set_local_anim("photo")
	Juice.play("switch", 1.6)
	# 等两帧让标记隐藏，再截图
	_hint.visible = false
	for pt in points:
		(pt["node"] as Node3D).visible = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for pt in points:
		(pt["node"] as Node3D).visible = true
	DirAccess.make_dir_recursive_absolute(ALBUM)
	var stamp := "%d_%02d%02d" % [int(State.game_t / 1440.0), int(State.hour_f()), int(fmod(State.hour_f() * 60.0, 60.0))]
	var file := "%s/%s_%s.png" % [ALBUM, str(e["id"]), stamp]
	if img:
		img.resize(img.get_width() / 2, img.get_height() / 2)
		img.save_png(file)
	# 快门闪白
	_flash.color = Color(1, 1, 1, 0.85)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.5)
	var first := not data.has(str(e["id"]))
	var wk := str(State.weather.get("kind", "sunny"))
	var wname: String = {"sunny": "晴", "cloudy": "多云", "rain": "雨", "storm": "暴雨", "snow": "雪", "fog": "雾"}.get(wk, wk)
	var card := "%s · %s · %s · %s" % [str(e["name"]), str(State.time.get("clock", "")), wname, WISHES[_rng.randi() % WISHES.size()]]
	data[str(e["id"])] = {"t": State.game_t, "weather": wk, "file": file, "card": card}
	_save()
	_refresh_marker(e)
	State.toast.emit("📮 明信片：%s" % card, "ok")
	if first:
		Juice.sparkle(e["pos"] + Vector3(0, 1.5, 0), ArtStyle.sw("gold"))
		State.toast.emit("📷 打卡 %d / %d" % [data.size(), points.size()], "info")
	preload("res://scripts/world/fx_util.gd").ping(main, "checkin")
	var life = main.get("life")
	var el = life.get("explore_log") if life else null
	if el:
		el.check()


func recent_cards(n := 3) -> Array:
	var arr: Array = []
	for k in data:
		arr.append(data[k])
	arr.sort_custom(func(a, b): return float(a.get("t", 0)) > float(b.get("t", 0)))
	return arr.slice(0, n).map(func(x): return str(x.get("card", "")))


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var cam := get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam else Vector3.ZERO
	for e in points:
		var n: Node3D = e["node"]
		n.visible = cp.distance_to(e["pos"]) < 160.0
		var ic: Label3D = e["icon"]
		ic.position.y = 2.2 + sin(t * 1.8) * 0.15
	var p := _player()
	_hint.visible = false
	if p == null or bool(main.get("indoor")):
		return
	var near := _near(p.global_position)
	if not near.is_empty():
		_hint.text = "📷 %s（E 打卡%s）" % [str(near["name"]), " · 已打卡" if data.has(str(near["id"])) else ""]
		_hint.global_position = (near["pos"] as Vector3) + Vector3(0, 3.0, 0)
		_hint.visible = true


func _save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))
		f.close()


func _load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var j = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if j is Dictionary:
		data = j
