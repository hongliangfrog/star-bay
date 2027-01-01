extends Node3D
## 室内管理：进入 / 离开建筑、黑屏过渡、室内场景生成（房间 + 家具 + 灯光 + NPC）、室内镜头、家具交互。
## 室内空间位于世界坐标 y = INTERIOR_Y（远离城市）；主人公在室内时不向服务器上报位置（服务器仍认为 TA 在该建筑门口），
## 因此服务器的交互距离校验、AI 搭话、社交判定都照常生效。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Furniture := preload("res://scripts/interior/furniture.gd")
const Layouts := preload("res://scripts/interior/interior_layouts.gd")
const HomeSlots := preload("res://scripts/interior/home_slots.gd")   # v82：自购家具摆放槽位（§5.4）
const Character := preload("res://scripts/world/character.gd")
const Dressing := preload("res://scripts/interior/interior_dressing.gd")
const InteriorLife := preload("res://scripts/interior/interior_life.gd")
const InteriorAmbience := preload("res://scripts/interior/interior_ambience.gd")
const SeatHeights := preload("res://scripts/interior/seat_heights.gd")   # v82：主人公坐 / 躺高度与 NPC 同一套（§4.2-4）
const RunnerScript := preload("res://scripts/interior/interaction_runner.gd")     # v82：多步骤交互解释器（§4.3）
const InteractionScripts := preload("res://scripts/interior/interaction_scripts.gd")  # v82：交互脚本数据（§4.3）

signal entered(bid: String)
signal exited(bid: String)
signal focus_changed(kind: String, id: String, label: String)

const INTERIOR_Y := -500.0
const WALL_H := 3.4

var life: Node                  # life_mode
var bid := ""                   # 当前所在建筑
var inside := false
var busy := false
var _root: Node3D
var _hotspots: Array = []       # [{node, kind, iid, label, pos}]
var _npcs: Array = []           # 室内 NPC 表现
var _real: Dictionary = {}      # 室内真实 AI 居民 id -> Character
var _fade: ColorRect
var _title: Label
var _env: WorldEnvironment
var _focus_key := ""
var _exit_pos := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _sync_acc := 0.0
var _seat_slots: Array = []     # 可供真实 AI 居民落座的位置
var _saved_cam_len := 7.0
var _life: Node                  # v24：InteriorLife
var _amb: Node                   # v24：InteriorAmbience
var runner: Node                 # v82：InteractionRunner（_on_info 时创建，挂在 _root 下，§4.3）


func setup(l: Node, ui_layer: CanvasLayer) -> void:
	life = l
	_fade = ColorRect.new()
	_fade.color = ArtStyle.sw("black")
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.modulate.a = 0.0
	_fade.visible = false
	ui_layer.add_child(_fade)
	_title = UITheme.label("", "HeadLabel", 30)
	_title.anchor_left = 0.5
	_title.anchor_right = 0.5
	_title.anchor_top = 0.42
	_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.modulate.a = 0.0
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(_title)
	State.server_msg.connect(_on_service_msg)


func can_enter(b: Dictionary) -> bool:
	return str(b.get("status", "open")) == "open" and Layouts.enterable(str(b.get("kind", "")))


## v29：静态地标建筑（城堡 / 博物馆 / 大学 / 美术馆 / 城市展览馆）——不在服务器 State.buildings 里，
## 由 world/static_buildings.gd 登记 {id: {kind, name, x, z, w, d, facing}}；不上报服务器位置（这些建筑没有门口坐标语义）。
## 位置：x=160 南北路（东侧人行道到 x≈167）与海滨步道（x=232）之间的空地，全部面朝西（门朝 x=160 路）。
## w / d 是世界坐标下的 x / z 尺寸（与服务器建筑一致）；外观脚本里朝西时"正面宽度 = d、进深 = w"。
const STATIC_BUILDINGS := {
	# 可用东西向空间：x 167（160 路人行道外沿）~ 228（海滨步道前留 4 米）；建筑贴东侧，西侧留门前广场
	"castle_main": {"kind": "castle", "name": "星湾城堡", "x": 200.0, "z": -165.0, "w": 36.0, "d": 36.0, "facing": "W"},
	"museum_main": {"kind": "museum", "name": "星湾博物馆", "x": 210.0, "z": -110.0, "w": 28.0, "d": 40.0, "facing": "W"},
	"expo_main": {"kind": "expo", "name": "星湾城市展览馆", "x": 212.0, "z": -30.0, "w": 24.0, "d": 36.0, "facing": "W"},
	"university_main": {"kind": "university", "name": "星湾大学", "x": 208.0, "z": 45.0, "w": 34.0, "d": 60.0, "facing": "W"},
	"gallery_main": {"kind": "gallery", "name": "星湾美术馆", "x": 212.0, "z": 115.0, "w": 24.0, "d": 34.0, "facing": "W"},
}
const STATIC_ICONS := {"castle": "🏰", "museum": "🏛", "expo": "🏙", "university": "🎓", "gallery": "🖼"}


static func is_static(building_id: String) -> bool:
	return STATIC_BUILDINGS.has(building_id)


## v29：静态地标里的展品 / 家具：本地讲解气泡 + 玩家动作 + 参观记录
func _static_interact(hs: Dictionary) -> void:
	var Ex = load("res://scripts/interior/landmark_exhibits.gd")
	var node: Node3D = hs["node"]
	var fk := str(hs.get("fk", ""))
	var lbl_text := ""
	if node:
		for c in node.get_children():
			if c is Label3D:
				lbl_text = (c as Label3D).text
				break
	var kind := str(STATIC_BUILDINGS.get(bid, {}).get("kind", ""))
	var r: Array = Ex.describe(kind, fk, lbl_text)
	var n: int = Ex.record(bid, str(r[0]))
	State.toast.emit("📜 %s：%s" % [str(r[0]), str(r[1])], "info")
	var el = life.get("explore_log")
	if el:
		el.check()
	if life.player and life.player.avatar:
		life.player.avatar.set_local_anim(str(r[2]))
		if node:
			_face_player_to(node)
	if n in [5, 10]:
		State.toast.emit("🧭 在%s已看过 %d 件展品" % [str(STATIC_BUILDINGS[bid]["name"]), n], "ok")


## v29：静态地标里的 NPC（讲解员 / 学生 / 游客）：本地台词
const STATIC_LINES := {
	"castle": {"staff": ["这座城堡是 1920 年代的仿古建筑，现在是星湾的婚礼圣地。", "瞭望塔顶能看到整片星湾海岸。"],
		"guest": ["下个月我们就在那片草坪上办婚礼！", "长桌那边的挂毯是手工织的，好厉害。"]},
	"museum": {"staff": ["机器人厅里的六台样机都是真的退役机型哦。", "巨齿鲨骨架是 2019 年在外海找到的。"],
		"guest": ["我爷爷那一代，家里第一次有陪伴机器人时，全家都舍不得关机。", "原来星湾以前只是个渔村。"]},
	"university": {"staff": ["今天这节课讲'机器的边界'：什么事必须留给人类来决定？"],
		"student": ["实验楼的机械臂会给你递咖啡，就是有点慢。", "期末周的图书分馆一座难求。", "我在做海洋垃圾识别的毕业设计，用四足机器人去海滩捡塑料。"],
		"worker": ["这台机械臂学会'轻拿轻放'花了三个月。"]},
	"gallery": {"staff": ["《共生》那件雕塑，两只手之间的空隙是作者故意留的。", "光影墙是观众和算法一起画出来的。"],
		"guest": ["我看不懂，但我觉得很美。", "这幅画的蓝色好像星湾凌晨的海。"], "student": ["我在临摹那幅油画，笔触太难了。"]},
	"expo": {"staff": ["2056 年，星湾每三户家庭就有一台陪伴机器人。", "机器人不投票、不拥有财产——这是我们的共识。"],
		"guest": ["那台六足的救援机器人，救过我表哥。", "我想让我家的陪伴机器人学会做红烧鱼。"]},
}


## v29：讲解机器人（博物馆 / 城市展览馆 / 大学）：悬浮伴学型机身，在各展台之间巡游，
## 停在展台前 4 秒并播报讲解词；玩家靠近时转向玩家打招呼。
var _guide: Node3D
var _guide_stops: Array = []
var _guide_i := 0
var _guide_wait := 0.0
var _guide_hi := 0.0


func _spawn_guide() -> void:
	_guide = null
	_guide_stops.clear()
	if not (str(STATIC_BUILDINGS.get(bid, {}).get("kind", "")) in ["museum", "expo", "university", "gallery"]):
		return
	for c in _root.get_children():
		if c is Node3D and str(c.get_meta("fk", "")) in ["exhibit_pedestal", "holo_table", "display_case"]:
			_guide_stops.append(c)
	if _guide_stops.is_empty():
		return
	var PL = load("res://scripts/interior/props_lib.gd")
	var r: Array = PL.make("bot_tutor", {}, ArtStyle.sw("neon_cyan"), _rng)
	_guide = r[0]
	_guide.name = "GuideBot"
	var tag := Label3D.new()
	tag.text = "🤖 讲解员 小湾"
	tag.font_size = 36
	tag.pixel_size = 0.006
	tag.outline_size = 8
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, 1.3, 0)
	_guide.add_child(tag)
	_root.add_child(_guide)
	_guide.position = Vector3(0, 0.1, float(_root.get_meta("d")) / 2 - 3.0)
	_guide_i = 0
	_guide_wait = 1.0


func _tick_guide(delta: float, pp: Vector3) -> void:
	if not is_static(bid):
		return
	if _guide == null or not is_instance_valid(_guide):
		if _guide_stops.is_empty() and _root and not _root.has_meta("guide_tried"):
			_root.set_meta("guide_tried", true)
			_spawn_guide()
		return
	var t := Time.get_ticks_msec() / 1000.0
	_guide.position.y = 0.1 + sin(t * 2.0) * 0.06
	_guide_hi -= delta
	# 玩家靠近：转向打招呼（冷却 20 秒）
	if _guide.global_position.distance_to(pp) < 2.2 and _guide_hi <= 0.0:
		_guide_hi = 20.0
		var d0 := pp - _guide.global_position
		_guide.rotation.y = atan2(d0.x, d0.z) + PI
		_bubble_guide("你好！我是讲解机器人小湾，跟着我逛一圈吧～")
		return
	if _guide_wait > 0.0:
		_guide_wait -= delta
		return
	var stop: Node3D = _guide_stops[_guide_i % _guide_stops.size()]
	if not is_instance_valid(stop):
		_guide_i += 1
		return
	var tgt := stop.position + Vector3(0, 0, 1.4)
	var dv := tgt - _guide.position
	dv.y = 0
	if dv.length() > 0.2:
		_guide.position += dv.normalized() * minf(dv.length(), 1.4 * delta)
		_guide.rotation.y = lerp_angle(_guide.rotation.y, atan2(dv.x, dv.z) + PI, clampf(delta * 5.0, 0, 1))
		return
	# 到站：面向展品，播报
	_guide.rotation.y = 0.0
	var lbl := ""
	for c in stop.get_children():
		if c is Label3D:
			lbl = (c as Label3D).text
			break
	var Ex = load("res://scripts/interior/landmark_exhibits.gd")
	var r: Array = Ex.describe(str(STATIC_BUILDINGS[bid]["kind"]), str(stop.get_meta("fk", "")), lbl)
	if str(r[1]) != "" and _guide.global_position.distance_to(pp) < 9.0:
		_bubble_guide("%s——%s" % [str(r[0]), str(r[1])])
	_guide_wait = 5.0
	_guide_i += 1


func _bubble_guide(text: String) -> void:
	var b := _guide.get_node_or_null("Say") as Label3D
	if b == null:
		b = Label3D.new()
		b.name = "Say"
		b.font_size = 34
		b.pixel_size = 0.006
		b.outline_size = 8
		b.width = 900.0
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		b.modulate = ArtStyle.sw("neon_cyan")
		b.position = Vector3(0, 1.75, 0)
		_guide.add_child(b)
	b.text = text
	b.visible = true
	var my := b
	get_tree().create_timer(4.5).timeout.connect(func():
		if is_instance_valid(my) and my.text == text:
			my.visible = false)


func _static_npc_talk(c: Node3D) -> void:
	var kind := str(STATIC_BUILDINGS.get(bid, {}).get("kind", ""))
	var role := str(c.get_meta("npc_role", "guest"))
	var pool: Array = (STATIC_LINES.get(kind, {}) as Dictionary).get(role, (STATIC_LINES.get(kind, {}) as Dictionary).get("guest", ["你好呀～"]))
	c._set_bubble(str(pool[_rng.randi() % pool.size()]), State.game_t + 6.0, "say")
	_face(c, life.player.global_position)
	c.set_local_anim("talk")
	_face_player_to(c)
	get_tree().create_timer(6.0).timeout.connect(func():
		if is_instance_valid(c):
			c.set_local_anim(str(c.get_meta("anim0", "idle"))))


static func static_door_world(building_id: String) -> Vector3:
	var b: Dictionary = STATIC_BUILDINGS.get(building_id, {})
	if b.is_empty():
		return Vector3.INF
	var d := _door(b)
	return Vector3(d.x, 0, d.y)


# ================================================================ 进入 / 离开 ====
func enter(building_id: String) -> void:
	if busy or inside:
		return
	var b: Dictionary = STATIC_BUILDINGS.get(building_id, State.buildings.get(building_id, {})).duplicate()
	if b.is_empty() or not can_enter(b):
		return
	b["id"] = building_id
	b["status"] = b.get("status", "open")
	var static_b := STATIC_BUILDINGS.has(building_id)
	busy = true
	bid = building_id
	var player: CharacterBody3D = life.player
	_exit_pos = _door_out(b)
	await _fade_to(1.0, 0.3)
	if not static_b:
		# 让服务器知道我们在门口（place = 该建筑）；静态地标不接入服务器建筑系统，跳过上报
		var door := _door(b)
		TownClient.send({"type": "player_pos", "pos": [door.x, door.y], "heading": 0.0, "mode": "walk", "anim": "idle"})
	_build(b)
	inside = true
	_place_own_furniture(b)   # v82：进入自己家时拉取服务器 view("home") 并摆放自购家具
	player.set_meta("indoor", true)
	player.global_position = _root.global_position + Vector3(0, 0.3, float(_root.get_meta("d")) / 2 - 1.2)
	player.velocity = Vector3.ZERO
	player.yaw = PI    # 面向屋内（-Z）
	_saved_cam_len = player.arm_len
	player.arm_len = 4.6
	player.pitch = -0.55
	life.main.set_indoor(true)
	_title.text = "%s %s" % [_icon(b), b.get("name", "")]
	_show_title()
	await _fade_to(0.0, 0.35)
	busy = false
	if static_b:
		load("res://scripts/ui/explore_log.gd").mark_entered(bid)
		var el = life.get("explore_log")
		if el:
			el.check()
	entered.emit(bid)


func leave() -> void:
	if busy or not inside:
		return
	busy = true
	await _fade_to(1.0, 0.28)
	var player: CharacterBody3D = life.player
	_clear()
	inside = false
	player.set_meta("indoor", false)
	# v80：先恢复室外世界（碰撞体重新进入物理空间），等一帧物理同步，再探测地面落脚——不会掉下去
	life.main.set_indoor(false)
	player.global_position = _exit_pos + Vector3(0, 1.0, 0)
	player.velocity = Vector3.ZERO
	player.set_meta("land_grace", 0.4)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if player.has_method("place_safely"):
		player.place_safely(_exit_pos)
	else:
		player.global_position = _exit_pos + Vector3(0, 0.3, 0)
	player.arm_len = _saved_cam_len
	player.pitch = -0.35
	var old := bid
	bid = ""
	_set_focus("", "", "")
	await _fade_to(0.0, 0.3)
	busy = false
	exited.emit(old)


func _fade_to(a: float, t: float) -> void:
	_fade.visible = true
	var tw := create_tween()
	tw.tween_property(_fade, "modulate:a", a, t)
	await tw.finished
	if a <= 0.0:
		_fade.visible = false


func _show_title() -> void:
	_title.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_title, "modulate:a", 1.0, 0.4).set_delay(0.2)
	tw.tween_interval(1.4)
	tw.tween_property(_title, "modulate:a", 0.0, 0.6)


static func _icon(b: Dictionary) -> String:
	if STATIC_ICONS.has(str(b.get("kind", ""))):
		return str(STATIC_ICONS[str(b.get("kind", ""))])
	return str((State.ftype(str(b.get("kind", ""))).get("appearance", {}) as Dictionary).get("icon", "🚪"))


static func _door(b: Dictionary) -> Vector2:
	var f := str(b.get("facing", "S"))
	var x := float(b["x"])
	var z := float(b["z"])
	var w := float(b["w"]) / 2.0
	var d := float(b["d"]) / 2.0
	match f:
		"N": return Vector2(x, z - d)
		"E": return Vector2(x + w, z)
		"W": return Vector2(x - w, z)
	return Vector2(x, z + d)


static func _door_out(b: Dictionary) -> Vector3:
	var d := _door(b)
	var dir := {"N": Vector2(0, -1), "S": Vector2(0, 1), "E": Vector2(1, 0), "W": Vector2(-1, 0)}.get(str(b.get("facing", "S")), Vector2(0, 1)) as Vector2
	var p := d + dir * 3.0          # v80：2m → 3m，离开 rooftops 的整栋碰撞盒和门口踏板
	return Vector3(p.x, 0, p.y)


# ================================================================ 生成 ====
## v82：进入主人公自己的住宅（apartment/house/villa）时，向服务器请求 view("homestead/home")，
## 若返回的 home 即当前建筑，则按 home_slots.gd 的坐标摆放玩家购买并放置的家具（§5.4 / C2）。
func _place_own_furniture(b: Dictionary) -> void:
	var kind := str(b.get("kind", ""))
	if not (kind in ["apartment", "house", "villa"]):
		return
	var my_root := _root
	var bid_here := str(b.get("id", ""))
	TownClient.request("get_view", {"system": "homestead", "name": "home"}, func(m):
		# 异步回调：可能已离开 / 房间已重建，逐重校验后再摆放
		if not inside or _root != my_root or not (m.get("data") is Dictionary):
			return
		var data: Dictionary = m["data"]
		if str(data.get("home", "")) != bid_here:
			return
		for s in (data.get("slots", []) as Array):
			if s is Dictionary:
				_spawn_slot_furniture(kind, s, my_root))


## v82：把一个已放置家具的槽位数据 {index, item, model} 按 home_slots 坐标生成到房间里。
func _spawn_slot_furniture(kind: String, s: Dictionary, room_root: Node3D) -> void:
	var model := str(s.get("model", ""))
	if model == "":
		return
	var idx := int(s.get("index", -1))
	var spot: Dictionary = HomeSlots.at(kind, idx)
	if spot.is_empty():
		return
	var accent := Palette.hexc(str(Layouts.get_layout(kind).get("accent", "#7fa7c9")))
	var node := Furniture.make(model, {}, accent, _rng)
	if node == null:
		return
	node.name = "own_%s" % str(s.get("item", model))
	node.set_meta("fk", model)
	var p: Vector3 = spot["pos"]
	node.position = p
	node.rotation.y = deg_to_rad(float(spot.get("rot", 0)))
	room_root.add_child(node)
	var fp := Furniture.footprint(model, {})
	node.set_meta("h", fp.y)
	if node.get_meta("solid", true):
		var body := StaticBody3D.new()
		body.collision_layer = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = fp
		cs.shape = bs
		cs.position = Vector3(0, fp.y / 2, 0)
		body.add_child(cs)
		node.add_child(body)


func _build(b: Dictionary) -> void:
	_clear()
	var kind := str(b.get("kind", ""))
	var lay: Dictionary = Layouts.get_layout(kind)
	_rng.seed = hash(str(b["id"]))
	var sz: Array = lay.get("size", [14, 10])
	var w := float(sz[0])
	var d := float(sz[1])
	var accent := Palette.hexc(lay.get("accent", "#7fa7c9"))
	_root = Node3D.new()
	_root.name = "Interior"
	_root.set_meta("w", w)
	_root.set_meta("d", d)
	add_child(_root)
	_root.global_position = Vector3(0, INTERIOR_Y, 0)
	var room := Furniture.room(w, d, WALL_H, str(lay.get("floor", "tile")), Palette.hexc(lay.get("wall", "#eeeeea")), accent, str(lay.get("light", "cool")), _rng)
	_root.add_child(room)
	# 店招（后墙上方）
	var sign := Label3D.new()
	sign.text = str(b.get("name", ""))
	sign.font = UITheme.font(900)
	sign.font_size = 96
	sign.pixel_size = 0.006
	sign.modulate = accent.lightened(0.1)
	sign.outline_size = 0
	sign.position = Vector3(0, WALL_H - 0.45, -d / 2 + 0.14)
	_root.add_child(sign)
	# 门垫 + 出口提示
	Furniture.box(_root, Vector3(2.2, 0.03, 1.0), Vector3(0, 0.015, d / 2 - 0.6), Furniture.m(accent.darkened(0.35), 0.95), false)
	var exit_lbl := Label3D.new()
	exit_lbl.text = "出口"
	exit_lbl.font = UITheme.font(700)
	exit_lbl.font_size = 48
	exit_lbl.pixel_size = 0.006
	exit_lbl.modulate = ArtStyle.sw("neon_green")
	exit_lbl.position = Vector3(0, 2.6, d / 2 + 0.05)
	exit_lbl.rotation.y = PI
	_root.add_child(exit_lbl)
	_hotspots.append({"node": null, "kind": "exit", "iid": "", "label": "离开 %s" % b.get("name", ""), "pos": _root.global_position + Vector3(0, 0, d / 2 - 0.6)})
	# 家具
	var inter: Dictionary = lay.get("interact", {})
	_seat_slots.clear()
	var placed: Array = []          # v24：[{node, fk, opts}]（布置 / 寻路 / 点位）
	for it in lay.get("items", []):
		var fk := str(it[0])
		var opts: Dictionary = it[4] if it.size() > 4 else {}
		var node := Furniture.make(fk, opts, accent, _rng)
		node.name = fk
		node.set_meta("fk", fk)
		# v29：opts.y 抬高（机器人站在展台上）
		node.position = Vector3(float(it[1]), float(opts.get("y", 0.0)), float(it[2]))
		node.rotation.y = deg_to_rad(float(it[3]))
		_root.add_child(node)
		placed.append({"node": node, "fk": fk, "opts": opts})
		if node.get_meta("solid", true):
			var fp := Furniture.footprint(fk, opts)
			var body := StaticBody3D.new()
			body.collision_layer = 1
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = fp
			cs.shape = bs
			cs.position = Vector3(0, fp.y / 2, 0)
			body.add_child(cs)
			node.add_child(body)
		var svc_label := ""
		for s in State.ftype(kind).get("services", []):
			if fk in (s.get("stations", []) as Array):
				svc_label = "%s %s" % [str(s.get("icon", "")), str(s.get("label", ""))]
				break
		node.set_meta("h", Furniture.footprint(fk, opts).y)
		if inter.has(fk) or svc_label != "":
			_hotspots.append({"node": node, "kind": "furniture", "iid": str(inter.get(fk, "*")), "fk": fk,
				"label": svc_label if svc_label != "" else _furn_label(fk, str(inter[fk])), "pos": node.global_position})
		else:
			_furn_nodes.append(node)      # 等 interior_info 到达后，按物品交互表补充为 prop 热点
		if fk in ["chair", "stool", "sofa", "bench", "seats", "barber_chair"]:
			_seat_slots.append(node.global_position)
	# v24：生活细节布置（桌面 / 墙面 / 地面 / 天花 / 业态招牌物件）
	var extra: Array = Dressing.dress(_root, kind, w, d, WALL_H, placed, accent, _rng)
	for e in extra:
		var en: Node3D = e["node"]
		var efp: Vector3 = Furniture.footprint(str(e["fk"]), e.get("opts", {}))
		var eb := StaticBody3D.new()
		eb.collision_layer = 1
		var ecs := CollisionShape3D.new()
		var ebs := BoxShape3D.new()
		ebs.size = efp
		ecs.shape = ebs
		ecs.position = Vector3(0, efp.y / 2, 0)
		eb.add_child(ecs)
		en.add_child(eb)
		en.set_meta("fk", str(e["fk"]))
		en.set_meta("h", efp.y)
		_furn_nodes.append(en)          # 可按 props.yaml 成为互动物件
		placed.append(e)
	# 墙面互动物件（挂钟 / 公告栏）也登记为候选
	for g in ["interior_clock"]:
		for n0 in get_tree().get_nodes_in_group(g):
			if _root.is_ancestor_of(n0):
				n0.set_meta("fk", "wall_clock")
				n0.set_meta("h", 0.2)
				_furn_nodes.append(n0)
	for n1 in _root.get_children():
		if n1 is Node3D and str(n1.name) == "notice_board":
			n1.set_meta("fk", "notice_board")
			n1.set_meta("h", 0.5)
			_furn_nodes.append(n1)
	# v24：室内生活（寻路 / 点位 / 日常 / 客流）+ 氛围（窗光 / 夜灯 / 挂钟 / 动态物件）
	_life = InteriorLife.new()
	_life.name = "Life"
	_root.add_child(_life)
	_life.setup(_root, kind, w, d, placed,
		func(role: String, lp: Vector3, rot: float, anim: String): return _spawn_npc(role, lp, rot, anim, kind),
		func(snd: String):
			if life and life.sfx:
				life.sfx.play(snd),
		hash(str(b["id"])))
	_amb = InteriorAmbience.new()
	_amb.name = "Ambience"
	_root.add_child(_amb)
	_amb.setup(_root, kind, w, d, WALL_H)
	# 装饰性 NPC（员工 / 顾客 / 学生……）
	var h := State.hour_f()
	for n in lay.get("npcs", []):
		if n.size() > 5:
			var span: Array = n[5]
			if not (h >= float(span[0]) and h < float(span[1])):
				continue
		var c = _spawn_npc(str(n[0]), Vector3(float(n[1]), 0, float(n[2])), deg_to_rad(float(n[3])), str(n[4]), kind)
		if c:
			_life.adopt(c, str(n[0]))
	_sync_real_agents()
	# v6：拉取室内交互信息（家具微交互 / 迎宾 / 闲聊）
	var my_root := _root
	if is_static(str(b["id"])):
		# v29：静态地标不向服务器请求，直接用本地空信息生成热点标记
		_on_info.call_deferred({}, b)
	else:
		TownClient.request("get_view", {"system": "interior", "name": "info", "args": {"target": str(b["id"])}}, func(m):
			if _root == my_root and m.get("data") is Dictionary:
				_on_info(m["data"], b))


func _furn_label(fk: String, iid: String) -> String:
	var names := {"sleep": "睡觉", "cook": "做饭", "shower": "洗漱", "relax": "休息", "coffee": "点杯咖啡", "eat": "吃饭", "drink": "喝一杯",
		"buy": "购物", "groceries": "买菜", "snack": "买零食", "shop": "逛逛", "haircut": "理发", "parcel": "取快递", "refuel": "加油 / 充电",
		"withdraw": "取钱", "work": "工作", "study": "学习", "read": "看书", "vote": "投票", "volunteer": "做志愿者", "doctor": "看病",
		"pickup": "接孩子", "movie": "看演出", "workout": "健身", "family": "陪家人", "buy_car": "看车买车", "*": "看看能做什么"}
	return names.get(iid, "互动")


func _spawn_npc(role: String, lp: Vector3, rot: float, anim: String, kind: String) -> Node3D:
	if _root == null:
		return null
	var look := _random_look(role)
	var info := {"id": "npc_%d" % _npcs.size(), "name": "", "pos": [0, 0], "anim": anim, "visible": true, "alive": true,
		"stage": "child" if role in ["kid"] else "adult"}
	var c := Character.new()
	_root.add_child(c)
	c.setup(info, look)
	c.set_show_name(false)
	c.position = lp
	c.rotation.y = rot
	c.set_local_anim(anim)
	c.set_meta("npc_role", role)
	c.set_meta("npc_idx", _npcs.size())
	c.set_meta("anim0", anim)
	c.set_meta("rot0", rot)
	c.set_meta("pos0", lp)
	# 可对话提示（靠近时显示）
	var tip := Label3D.new()
	tip.text = "💬"
	tip.font_size = 40
	tip.pixel_size = 0.006
	tip.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tip.no_depth_test = true
	tip.position = Vector3(0, 2.25 * c.scale_h, 0)
	tip.modulate.a = 0.0
	tip.name = "ChatTip"
	c.add_child(tip)
	_npcs.append(c)
	return c


func _random_look(role: String) -> Dictionary:
	var skins := ["#f5d9c2", "#f2d2b6", "#ecc9ab", "#dcb28f", "#c99a76"]
	var hairs := ["#1b1b1b", "#3a2a20", "#6b3b1f", "#c9a14a", "#8d5b3a", "#bdbdbd"]
	var tops := ["#e07a5f", "#3d405b", "#81b29a", "#f2cc8f", "#6d597a", "#b56576", "#457b9d", "#2a9d8f", "#e9c46a", "#8ecae6"]
	var look := {"skin": skins[_rng.randi() % skins.size()], "hair": hairs[_rng.randi() % hairs.size()],
		"hair_style": ["short", "long", "ponytail", "bun", "short"][_rng.randi() % 5], "top": tops[_rng.randi() % tops.size()],
		"bottom": ["#2f3b4a", "#3b3a36", "#4a5a78", "#1e1e24"][_rng.randi() % 4], "shoes": "#f0f0f0",
		"build": ["slim", "normal", "stout"][_rng.randi() % 3], "height": _rng.randf_range(0.94, 1.05), "accessory": "none"}
	match role:
		"staff":
			look["accessory"] = "apron" if _rng.randf() < 0.6 else "none"
		"worker":
			look["accessory"] = "glasses" if _rng.randf() < 0.4 else "none"
		"kid", "student":
			look["height"] = 0.6 if role == "kid" else 0.82
			look["accessory"] = "backpack" if role == "student" else "none"
		"patient":
			look["top"] = "#cfe3ea"
	return look


## 服务器上"此刻在这栋建筑里"的真实 AI 居民：显示在室内座位 / 工位上，可以对话
func _sync_real_agents() -> void:
	if _root == null:
		return
	var here := {}
	for aid in State.agents:
		var a: Dictionary = State.agents[aid]
		if str(aid) == State.player_id or str(a.get("place", "")) != bid or a.get("path") != null:
			continue
		here[str(aid)] = a
	for aid in _real.keys():
		if not here.has(aid):
			if _life:
				_life.release(_real[aid])
				_life.people.erase(_real[aid])
			(_real[aid] as Node).queue_free()
			_real.erase(aid)
	for aid in here:
		var act := str(here[aid].get("action", ""))
		if _real.has(aid):
			var rc: Node3D = _real[aid]
			# v24：换了行为 → 走到对应家具去
			if str(rc.get_meta("act", "")) != act:
				rc.set_meta("act", act)
				_place_real(rc, act, true)
			elif str(rc.get_meta("life_state", "")) != "walk":
				rc.set_local_anim(_anim_for(act))
			continue
		var c := Character.new()
		_root.add_child(c)
		c.add_to_group("interior_agents")
		c.setup(here[aid], State.appearance.get(aid, {}))
		c.set_show_name(true)
		c.use_indoor_label()
		c.set_meta("agent_id", aid)
		c.set_meta("act", act)
		_place_real(c, act, false)
		_real[aid] = c


## v24：按居民当前行为找家具：做饭 → 灶台、工作 → 工位 / 柜台后、吃喝 → 座位、看书 → 书架 / 座位、睡觉 → 床、健身 → 器械
const ACT_SPOT := {"cook": ["make"], "work": ["desk", "staff_counter", "staff_cashier", "make"], "volunteer": ["desk", "staff_counter", "play"],
	"interview": ["desk", "podium"], "coffee": ["seat"], "drink": ["seat"], "eat_out": ["seat"], "eat": ["seat"], "read": ["books", "seat"],
	"study": ["desk", "seat"], "sleep": ["bed"], "nap": ["bed", "seat"], "workout": ["gear"], "movie": ["seat"], "relax_home": ["seat"],
	"see_doctor": ["bed", "seat"], "haircut": ["chair_svc", "seat"], "shop": ["shelf"], "groceries": ["shelf"], "attend": ["seat"]}


func _place_real(c: Node3D, act: String, walk: bool) -> void:
	if _life == null:
		return
	_life.release(c)
	var s: Dictionary = {}
	for t in ACT_SPOT.get(act, ["seat"]):
		s = _life.take(t, c, c.position)
		if not s.is_empty():
			break
	var anim := _anim_for(act)
	if s.is_empty():
		var p := Vector3(_rng.randf_range(-2.5, 2.5), 0, _rng.randf_range(-1.5, 1.5))
		if walk:
			if not _life.people.has(c):
				_life.people.append(c)
			c.set_meta("life_role", "real")
			_life._walk_to(c, p, "real", anim)
		else:
			c.position = p
			c.set_local_anim(anim)
		return
	var fk := str(s["node"].get_meta("fk", "")) if s["node"] else ""
	if fk == "bed" or fk == "exam_bed":
		anim = "sleep" if act in ["sleep", "nap"] else "sit"
	if walk:
		# 让生活系统驱动这次走路（到达后停在 real 状态，不参与日常循环）
		if not _life.people.has(c):
			_life.people.append(c)
		c.set_meta("life_role", "real")
		_life._walk_to(c, s["pos"], "real", anim, s["face"])
	else:
		c.position = s["pos"]
		c.rotation.y = float(s["face"])
		c.set_local_anim(anim)


static func _anim_for(action: String) -> String:
	match action:
		"coffee", "drink":
			return "drink"
		"eat_out", "cook":
			return "eat"
		"read", "study":
			return "read"
		"work", "volunteer", "interview":
			return "work"
		"workout":
			return "workout"
		"sleep", "nap":
			return "sleep"
		"movie", "relax_home", "see_doctor", "haircut":
			return "sit"
		"attend":
			return "cheer"
	return "idle"


func _clear() -> void:
	if _root:
		_root.queue_free()
		_root = null
	_hotspots.clear()
	_npcs.clear()
	_real.clear()
	_life = null
	_amb = null
	runner = null   # v82：runner 是 _root 子节点，_root 已随 _clear 释放，这里只清引用
	_seat_slots.clear()
	_furn_nodes.clear()
	_guide = null
	_guide_stops.clear()
	_info = {}
	_served_key = ""
	if _card:
		_card.visible = false
	if life and life.npc_chat:
		life.npc_chat.close()


# ================================================================ v6：室内交互 ====
var _furn_nodes: Array = []
var _info: Dictionary = {}
var _card: PanelContainer
var _card_box: VBoxContainer
var _chatter_t := 3.0
var _served_key := ""
var _serving := false
var _focus_idx := -1


func _on_info(info: Dictionary, b: Dictionary) -> void:
	_info = info
	var props: Dictionary = info.get("props", {})
	for node in _furn_nodes:
		if not is_instance_valid(node):
			continue
		var fk := str(node.get_meta("fk", ""))
		if props.has(fk):
			_hotspots.append({"node": node, "kind": "prop", "iid": "", "fk": fk, "label": str(props[fk].get("label", "互动")),
				"pos": node.global_position})
	# v82：为当前建筑类型的每个交互脚本生成一个热点（§4.3 入口）
	_setup_runner()
	_add_script_hotspots(str(b.get("kind", "")))
	# 所有热点加上浮动标记
	for hs in _hotspots:
		var node: Node3D = hs["node"]
		if node == null:
			continue
		var mk := Label3D.new()
		mk.text = "◆"
		mk.font_size = 36
		mk.pixel_size = 0.006
		mk.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		mk.no_depth_test = true
		mk.modulate = ArtStyle.sw("neon_cyan", 0.0) if hs["kind"] == "prop" else ArtStyle.sw("gold", 0.0)
		mk.outline_size = 6
		mk.outline_modulate = ArtStyle.sw("black", 0.5)
		mk.position = hs["pos"] - _root.global_position + Vector3(0, float(node.get_meta("h", 1.0)) + 0.45, 0)
		_root.add_child(mk)
		hs["marker"] = mk
	# 迎宾：第一位店员打招呼 + 门铃
	var greet: Array = info.get("greet", [])
	if greet.is_empty() and is_static(str(b.get("id", ""))):
		greet = {"castle": ["欢迎来到星湾城堡！宴会厅和婚礼草坪都可以参观～"], "museum": ["欢迎！《2056 人机共生》特展在最里面的机器人厅。"],
			"university": ["欢迎参观星湾大学，AI 实验楼在右手边。"], "gallery": ["欢迎，展品可以拍照，请勿触摸哦。"],
			"expo": ["欢迎来到城市展览馆！六台共生机器人在中央展区等你。"]}.get(str(b.get("kind", "")), [])
	var staff = _first_npc("staff")
	if staff and not greet.is_empty():
		staff._set_bubble(str(greet[_rng.randi() % greet.size()]), State.game_t + 6.0, "say")
		_face(staff, life.player.global_position)
	if life.sfx:
		life.sfx.play("chime")
	_show_card(b)


## v82：首次进入本建筑时创建多步骤交互解释器，挂在室内根节点下（§4.3）
func _setup_runner() -> void:
	if runner != null and is_instance_valid(runner):
		return
	if _root == null:
		return
	runner = RunnerScript.new()
	runner.name = "InteractionRunner"
	_root.add_child(runner)
	runner.setup(self)


## v82：按建筑类型为每个脚本生成热点；位置 = 脚本第一步 walk 点位，没有则门口内（§4.3）
func _add_script_hotspots(kind: String) -> void:
	if _root == null or kind == "":
		return
	var ids: Array = InteractionScripts.for_kind(kind)
	for sid in ids:
		var sc: Dictionary = InteractionScripts.SCRIPTS.get(str(sid), {})
		var wp := _spot_world_pos(InteractionScripts.first_walk_spot(str(sid)))
		if wp == Vector3.INF:
			wp = _spot_world_pos("door")           # 第一步无点位：放门口内
		if wp == Vector3.INF:
			wp = _root.global_position             # 兜底：室内中心
		var anchor := Node3D.new()
		anchor.position = _root.to_local(wp)
		anchor.set_meta("h", 1.1)
		_root.add_child(anchor)
		_hotspots.append({"node": anchor, "kind": "script", "iid": str(sid), "fk": "",
			"label": str(sc.get("label", "互动")), "pos": wp})


## v82：取某个点位类型的世界坐标（该类型第一个点位）；无则返回 Vector3.INF
func _spot_world_pos(tag: String) -> Vector3:
	if _life == null or _root == null or tag == "":
		return Vector3.INF
	var sp: Dictionary = _life.spots
	var arr: Array = sp.get(tag, [])
	if arr.is_empty():
		return Vector3.INF
	var s: Dictionary = arr[0]
	var p: Vector3 = s["pos"]
	return _root.to_global(p)


func _first_npc(role: String):
	for c in _npcs:
		if is_instance_valid(c) and str(c.get_meta("npc_role", "")) == role:
			return c
	return null


func _face(c: Node3D, p: Vector3) -> void:
	var d := p - c.global_position
	c.rotation.y = atan2(d.x, d.z)


## 左侧信息卡：这里能做什么
func _show_card(b: Dictionary) -> void:
	if _card == null:
		_card = PanelContainer.new()
		_card.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.8), 16, ArtStyle.sw("white", 0.12), 12))
		_card.anchor_top = 0.3
		_card.anchor_bottom = 0.3
		_card.offset_left = 18
		_card.offset_right = 290
		_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_card_box = VBoxContainer.new()
		_card_box.add_theme_constant_override("separation", 6)
		_card.add_child(_card_box)
		_fade.get_parent().add_child(_card)
	for c in _card_box.get_children():
		c.queue_free()
	_card_box.add_child(UITheme.label("%s %s" % [_icon(b), str(b.get("name", ""))], "HeadLabel", 17))
	var svcs: Array = State.ftype(str(b.get("kind", ""))).get("services", [])
	if not svcs.is_empty():
		_card_box.add_child(UITheme.label("可以在这里：", "CapsLabel"))
		for s in svcs:
			_card_box.add_child(UITheme.label("  %s %s" % [str(s.get("icon", "")), str(s.get("label", ""))], "", 13, Palette.GOLD))
	var n_props := 0
	for hs in _hotspots:
		if hs["kind"] in ["prop", "furniture"]:
			n_props += 1
	_card_box.add_child(UITheme.label("◆ %d 处可互动   💬 %d 人可以聊天" % [n_props, _npcs.size() + _real.size()], "", 13, Palette.ACCENT))
	var hint := UITheme.label("靠近按 E 互动 · 坐下后按方向键起身", "MutedLabel")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_box.add_child(hint)
	_card.visible = true
	_card.modulate.a = 0.0
	var tw := _card.create_tween()
	tw.tween_property(_card, "modulate:a", 1.0, 0.4)
	tw.tween_interval(9.0)
	tw.tween_property(_card, "modulate:a", 0.35, 1.0)


## 每帧：标记淡入淡出 / NPC 注意你 / 闲聊
func _tick_v6(delta: float, pp: Vector3) -> void:
	for i in _hotspots.size():
		var hs: Dictionary = _hotspots[i]
		var mk = hs.get("marker")
		if not (mk is Label3D) or not is_instance_valid(mk):
			continue
		var dd := Vector2(hs["pos"].x - pp.x, hs["pos"].z - pp.z).length()
		var focused := i == _focus_idx
		var a := clampf(1.3 - dd / 7.0, 0.0, 0.9)
		(mk as Label3D).modulate.a = 1.0 if focused else a
		var s := 1.6 if focused else 1.0
		(mk as Label3D).scale = (mk as Label3D).scale.lerp(Vector3.ONE * s, clampf(delta * 10.0, 0, 1))
		(mk as Label3D).position.y = float(hs["node"].get_meta("h", 1.0)) + 0.45 + sin(State.game_t * 3.0 + i) * 0.05
		if focused:
			(mk as Label3D).text = "◆ " + str(hs["label"])
		elif (mk as Label3D).text != "◆":
			(mk as Label3D).text = "◆"
	for c in _npcs:
		if not is_instance_valid(c) or c.get_meta("busy", false):
			continue
		var dd: float = c.global_position.distance_to(pp)
		var tip = c.get_node_or_null("ChatTip")
		if tip:
			tip.modulate.a = clampf(1.2 - dd / 4.0, 0.0, 1.0)
		var anim0 := str(c.get_meta("anim0", "idle"))
		if anim0 in ["idle", "talk", "work"]:
			var target_rot: float = float(c.get_meta("rot0", 0.0))
			if dd < 3.5:
				var d: Vector3 = pp - c.global_position
				target_rot = atan2(d.x, d.z)
			c.rotation.y = lerp_angle(c.rotation.y, target_rot, clampf(delta * 4.0, 0, 1))
	_chatter_t -= delta
	if _chatter_t <= 0.0:
		_chatter_t = _rng.randf_range(4.0, 8.0)
		var lines: Array = _info.get("chatter", [])
		var guests := _npcs.filter(func(c): return is_instance_valid(c) and str(c.get_meta("npc_role", "")) != "staff" and not c.get_meta("busy", false))
		if not lines.is_empty() and not guests.is_empty():
			var g = guests[_rng.randi() % guests.size()]
			g._set_bubble(str(lines[_rng.randi() % lines.size()]), State.game_t + 4.0, "say")


## 家具微交互
func _use_prop(hs: Dictionary) -> void:
	var node: Node3D = hs["node"]
	var fk := str(hs["fk"])
	var spec: Dictionary = _info.get("props", {}).get(fk, {})
	var player: CharacterBody3D = life.player
	if spec.get("seat", false):
		_sit(node, str(spec.get("anim", "sit")), fk)   # v82：传入家具 fk 以取座面 / 床面高度
	var tg = spec.get("toggle")
	if tg != null:
		_toggle(node, str(tg))
		if life.sfx:
			life.sfx.play("switch")
	TownClient.request("prop_use", {"target": bid, "prop": fk}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "")), "error")
			return
		var txt := str(m.get("text", ""))
		if txt != "":
			State.toast.emit(txt, "info")
		var anim := str(m.get("anim", ""))
		if not spec.get("seat", false) and anim != "" and anim != "idle":
			player.avatar.set_local_anim(anim)
			player.set_meta("anim_lock", anim)
			_face_player_to(node)
		if m.has("melody") and life.sfx:
			life.sfx.play_melody(m["melody"])
		if m.has("win") and life.sfx:
			life.sfx.play("win" if m["win"] else "lose"))


func _face_player_to(node: Node3D) -> void:
	var player: CharacterBody3D = life.player
	var d := node.global_position - player.global_position
	player.avatar.rotation.y = atan2(d.x, d.z)


## 坐下：走到座位上，朝向最近的桌子（没有桌子就按座位朝向）
func _sit(node: Node3D, anim: String, fk := "") -> void:
	var player: CharacterBody3D = life.player
	var seat := node.global_position
	var face := node.rotation.y
	var best := 2.2
	for n in _root.get_children():
		if not (n is Node3D) or not n.has_meta("fk"):
			continue
		if str(n.get_meta("fk")) in ["table", "table_round", "coffee_table", "desk", "school_desk", "meeting_table", "bar", "counter", "chess", "tv", "stage"]:
			var dd: float = (n as Node3D).global_position.distance_to(seat)
			if dd < best and dd > 0.2:
				best = dd
				var d: Vector3 = (n as Node3D).global_position - seat
				face = atan2(d.x, d.z)
	var tw := player.create_tween()
	tw.tween_property(player, "global_position", Vector3(seat.x, player.global_position.y, seat.z), 0.35)
	player.avatar.rotation.y = face
	player.velocity = Vector3.ZERO
	player.set_meta("seated", true)
	player.set_meta("anim_lock", anim)
	player.avatar.set_local_anim(anim)
	# v82：与 NPC 同一套座面 / 床面高度（§4.2-4）；按家具类型取坐 / 躺偏移
	var sfk := fk if fk != "" else str(node.get_meta("fk", ""))
	if sfk in ["exam_bed", "bed", "hospital_bed"]:
		player.avatar.set_seat(SeatHeights.lie_lift(sfk))
	else:
		player.avatar.set_seat(SeatHeights.sit_lift(sfk))


## 电视 / 台灯开关
func _toggle(node: Node3D, kind: String) -> void:
	var on := not bool(node.get_meta("on", kind == "lamp"))
	node.set_meta("on", on)
	if kind == "tv":
		var scr = node.get_node_or_null("TVGlow")
		if scr == null:
			var q := QuadMesh.new()
			q.size = Vector2(1.3, 0.72)
			var mi := MeshInstance3D.new()
			mi.mesh = q
			var mt := StandardMaterial3D.new()
			mt.albedo_color = ArtStyle.sw("lamp_cool")
			mt.emission_enabled = true
			mt.emission = ArtStyle.sw("lamp_cool")
			mt.emission_energy_multiplier = 2.5
			mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mi.material_override = mt
			mi.position = Vector3(0, float(node.get_meta("h", 1.2)) * 0.75, 0.08)
			mi.name = "TVGlow"
			node.add_child(mi)
			var l := OmniLight3D.new()
			l.light_color = ArtStyle.sw("blue")
			l.light_energy = 0.8
			l.omni_range = 4.0
			l.position = Vector3(0, 1.0, 0.8)
			mi.add_child(l)
			scr = mi
		scr.visible = on
	else:
		var found := false
		for c in node.find_children("*", "Light3D", true, false):
			(c as Light3D).visible = on
			found = true
		if not found:
			var l := OmniLight3D.new()
			l.light_color = ArtStyle.sw("lamp_warm")
			l.light_energy = 1.4
			l.omni_range = 4.5
			l.position = Vector3(0, float(node.get_meta("h", 1.4)) + 0.1, 0)
			node.add_child(l)
			l.visible = on
		for mi in node.find_children("*", "MeshInstance3D", true, false):
			var mat = (mi as MeshInstance3D).material_override
			if mat is StandardMaterial3D and (mat as StandardMaterial3D).emission_enabled:
				(mat as StandardMaterial3D).emission_energy_multiplier = 2.2 if on else 0.0


## 服务联动：等餐 / 制作时，店员端着托盘走到你面前；上课时老师讲课
func _on_service_msg(m: Dictionary) -> void:
	if not inside or _root == null or str(m.get("type", "")) != "service_state":
		return
	var ui := str(m.get("ui", ""))
	var svc := str(m.get("service", ""))
	var key := "%s:%d" % [svc, int(m.get("step", 0))]
	var staff = _first_npc("staff")
	if staff == null:
		return
	if ui == "lecture":
		staff.set_local_anim("lecture")
		_face(staff, life.player.global_position)
		return
	if not m.get("active", true):
		staff.set_local_anim(str(staff.get_meta("anim0", "idle")))
		return
	if ui == "timer" and svc in ["dine_in", "cafe_order", "bar_drink"] and key != _served_key and not _serving:
		var lbl := str(m.get("step_label", ""))
		if lbl in ["等菜", "制作中"] or (svc == "bar_drink" and lbl == "小酌"):
			_served_key = key
			_serve(staff)


func _serve(staff) -> void:
	_serving = true
	staff.set_meta("busy", true)
	var player: Node3D = life.player
	var home: Vector3 = staff.position
	var target := player.global_position - _root.global_position
	var dir := (target - home)
	dir.y = 0
	var stop := target - dir.normalized() * 0.9
	# 托盘
	var tray := Node3D.new()
	tray.name = "Tray"
	tray.position = Vector3(0, 1.3 * float(staff.get("scale_h")), 0.45)
	Furniture.box(tray, Vector3(0.5, 0.03, 0.36), Vector3.ZERO, Furniture.m(ArtStyle.sw("cocoa"), 0.6), false)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.07
	cup.bottom_radius = 0.06
	cup.height = 0.12
	var ci := MeshInstance3D.new()
	ci.mesh = cup
	ci.material_override = Furniture.m(ArtStyle.sw("offwhite"), 0.4)
	ci.position = Vector3(0.1, 0.08, 0)
	tray.add_child(ci)
	var plate := CylinderMesh.new()
	plate.top_radius = 0.13
	plate.bottom_radius = 0.1
	plate.height = 0.04
	var pi := MeshInstance3D.new()
	pi.mesh = plate
	pi.material_override = Furniture.m(ArtStyle.sw("orange"), 0.6)
	pi.position = Vector3(-0.1, 0.04, 0)
	tray.add_child(pi)
	staff.add_child(tray)
	staff.set_local_anim("carry_tray")
	_face(staff, _root.global_position + stop)
	var t1 := clampf(home.distance_to(stop) / 1.6, 0.6, 5.0)
	var tw: Tween = staff.create_tween()
	tw.tween_property(staff, "position", stop, t1)
	tw.tween_callback(func():
		staff.set_local_anim("idle")
		_face(staff, player.global_position)
		staff._set_bubble(["您的餐好了，请慢用～", "久等啦，趁热吃！", "这是您点的，请慢用。"][_rng.randi() % 3], State.game_t + 5.0, "say")
		if life.sfx:
			life.sfx.play("notify"))
	tw.tween_interval(1.4)
	tw.tween_callback(func():
		if is_instance_valid(tray):
			tray.queue_free()
		staff.set_local_anim("walk")
		_face(staff, _root.global_position + home))
	tw.tween_property(staff, "position", home, t1)
	tw.tween_callback(func():
		staff.set_local_anim(str(staff.get_meta("anim0", "idle")))
		staff.rotation.y = float(staff.get_meta("rot0", 0.0))
		staff.set_meta("busy", false)
		_serving = false)


# ================================================================ 每帧 ====
func _process(delta: float) -> void:
	if not inside or _root == null or life.player == null:
		return
	var player: Node3D = life.player
	# 真实 AI 居民同步（进出建筑）
	_sync_acc += delta
	if _sync_acc > 1.5:
		_sync_acc = 0.0
		_sync_real_agents()
		# 保持服务器认为主人公在门口（防止被当作"走远"）
		var b: Dictionary = State.buildings.get(bid, {})
		if not b.is_empty():
			var door := _door(b)
			TownClient.send({"type": "player_pos", "pos": [door.x, door.y], "heading": 0.0, "mode": "walk", "anim": "idle"})
	# 焦点：室内真实居民 > 室内 NPC > 家具 / 出口
	var pp := player.global_position
	_tick_v6(delta, pp)
	_tick_guide(delta, pp)
	var best := ""
	var best_kind := ""
	var best_label := ""
	var bd := 2.4
	_focus_idx = -1
	for aid in _real:
		var c: Node3D = _real[aid]
		var dd := Vector2(c.global_position.x - pp.x, c.global_position.z - pp.z).length()
		if dd < bd:
			bd = dd
			best = aid
			best_kind = "agent"
			best_label = "和 %s 说话" % State.agent_name(aid)
	if best_kind == "":
		bd = 1.9
		for c in _npcs:
			if not is_instance_valid(c) or c.get_meta("busy", false):
				continue
			var dd := Vector2(c.global_position.x - pp.x, c.global_position.z - pp.z).length()
			if dd < bd:
				bd = dd
				best = str(c.get_meta("npc_idx", 0))
				best_kind = "npc"
				var roles: Dictionary = _info.get("roles", {})
				best_label = "和%s聊聊" % str(roles.get(str(c.get_meta("npc_role", "guest")), "TA"))
	if best_kind == "":
		bd = 2.0
		for i in _hotspots.size():
			var hs: Dictionary = _hotspots[i]
			var p: Vector3 = hs["pos"]
			var dd := Vector2(p.x - pp.x, p.z - pp.z).length()
			if dd < bd:
				bd = dd
				best = str(i)
				var hk := str(hs["kind"])
				best_kind = "exit" if hk == "exit" else ("script" if hk == "script" else "furniture")
				best_label = str(hs["label"])
				_focus_idx = i
	_set_focus(best_kind, best, best_label)


func _resume_npc(c) -> void:
	if is_instance_valid(c) and not _serving:
		c.set_meta("busy", false)
		c.set_meta("life_t", 1.0)


func _set_focus(kind: String, id: String, label: String) -> void:
	var key := kind + "|" + id
	if key == _focus_key:
		return
	_focus_key = key
	focus_changed.emit(kind, id, label)


## E 键：离开 / 家具交互 / 与室内居民对话
func activate(kind: String, id: String) -> void:
	match kind:
		"exit":
			leave()
		"script":
			# v82：多步骤交互：E 触发 runner.run（id 为 _hotspots 下标，取 iid）
			var j := int(id)
			if j < 0 or j >= _hotspots.size():
				return
			var sid := str(_hotspots[j].get("iid", ""))
			if runner != null and is_instance_valid(runner) and sid != "":
				runner.run(sid, bid)
		"agent":
			life._talk(id)
		"npc":
			var idx := int(id)
			for c in _npcs:
				if is_instance_valid(c) and int(c.get_meta("npc_idx", -1)) == idx and is_static(bid):
					_static_npc_talk(c)
					break
				if is_instance_valid(c) and int(c.get_meta("npc_idx", -1)) == idx:
					# v24：聊天期间暂停 TA 的日常，聊完继续
					c.set_meta("busy", true)
					if not life.npc_chat.closed.is_connected(_resume_npc.bind(c)):
						life.npc_chat.closed.connect(_resume_npc.bind(c), CONNECT_ONE_SHOT)
					_face(c, life.player.global_position)
					c.set_local_anim("talk")
					_face_player_to(c)
					life.npc_chat.open(bid, idx, str(c.get_meta("npc_role", "guest")), c)
					break
		"furniture":
			var i := int(id)
			if i < 0 or i >= _hotspots.size():
				return
			var hs: Dictionary = _hotspots[i]
			if hs["kind"] == "prop":
				_use_prop(hs)
				return
			var iid := str(hs["iid"])
			# v29：静态地标（城堡 / 博物馆 / 大学 / 美术馆 / 展览馆）没有服务器交互：本地展品讲解
			if is_static(bid):
				_static_interact(hs)
				return
			# v4：家具对应服务流程时，直接开始完整服务（点菜 / 上课 / 训练……）
			var fnode: Node3D = hs["node"]
			if fnode and life.service_ui:
				var sid: String = life.service_ui.service_for_station(bid, str(fnode.get_meta("fk", fnode.name)))
				if sid != "":
					life.start_service(bid, sid)
					return
			if iid == "*":
				life.interact.open_menu_for(bid)
				return
			if iid == "buy_car":
				life.interact.open_menu_for(bid)
				return
			life.interact.do_interaction(bid, iid, iid)
			# 坐下 / 躺下的表现
			var node: Node3D = hs["node"]
			if node and life.player:
				var fk := str(node.get_meta("fk", node.name))
				if fk in ["chair", "stool", "sofa", "bench", "barber_chair", "seats", "table_round", "table", "school_desk", "desk"]:
					life.player.avatar.set_local_anim("sit")
				elif fk in ["bed", "bed_single", "exam_bed"]:
					life.player.avatar.set_local_anim("sleep")
				elif fk in ["treadmill"]:
					life.player.avatar.set_local_anim("jog")
				elif fk in ["stove", "counter", "espresso"]:
					life.player.avatar.set_local_anim("work")


