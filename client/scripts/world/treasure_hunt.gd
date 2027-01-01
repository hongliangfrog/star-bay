extends Node3D
## v43 城市寻宝：每个游戏日从 16 个候选地点中按日期种子挑 3 处藏宝箱，给出谜语线索（H 键之外，Z 手册与 toast 显示）。
## 靠近 15m 宝箱冒光柱提示，E 开箱 → 获得纪念品（收藏，不产生金钱）。记录 user://treasure.json。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")
const SAVE := "user://treasure.json"

## [id, 位置, 线索]
const SPOTS := [
	["clock", Vector3(-2, 0.2, -80), "我有脸却不会笑，有手却不会握——在我脚下找找"],
	["wheel", Vector3(132, 0.2, 180), "转了一圈又一圈，最高处能看见海——在它的脚边"],
	["lighthouse", Vector3(280, 0.2, 206), "夜里我替船只睁着眼——河口的高塔旁"],
	["lake", Vector3(-300, 0.2, 60), "鸭子一家的家门口，荷叶最密的那片岸边"],
	["castle", Vector3(172, 0.2, -150), "骑士早已离开，城墙还在守着——城堡的西门外"],
	["museum", Vector3(186, 0.2, -95), "过去的时光都被装进了玻璃柜——博物馆门前"],
	["uni", Vector3(184, 0.2, 70), "学霸猫元宝最喜欢待的地方"],
	["gallery", Vector3(190, 0.2, 130), "画框外的世界也很美——美术馆的台阶边"],
	["gate", Vector3(14, 0.2, -176), "进城第一眼看到的拱门"],
	["tv", Vector3(236, 0.2, 30), "城里最高的针，向天空发送信号"],
	["dock", Vector3(414, 1.2, -52), "焦糖在这里看渔船"],   # v82：随码头东移 +128（原 286）
	["bridge", Vector3(-70, 0.2, 196), "河面上的石头彩虹，桥头第一块石板旁"],
	["plaza", Vector3(-24, 0.2, -58), "城市的心脏，喷泉的歌声听得见的地方"],
	["hill", Vector3(-250, 0.2, -120), "城西的山坡下，风最大的地方"],
	["expo", Vector3(188, 0.2, -18), "2056 年的城市模型就在这栋楼里"],
	["beach", Vector3(378, 0.2, 60), "沙子最软、夕阳最红的那片海滩"],   # v82：随海滨东移 +128（原 250）
]
## 纪念品池（收藏品）
const SOUVENIRS := ["🐚 星湾海螺", "🪙 2056 纪念币", "🗝 城堡旧钥匙", "📜 泛黄的藏宝图残页", "🎐 风铃", "🧸 小湾玩偶",
	"💎 蓝色玻璃珠", "🌟 流星碎片", "📀 老唱片", "🖼 迷你油画", "🦆 橡皮鸭", "⚙ 第一代机器人齿轮", "🎫 摩天轮首航票根", "🪁 迷你风筝", "🏮 小灯笼", "🔭 黄铜望远镜目镜"]

var main: Node
var _day := -1
var _today: Array = []         # [{id, pos, clue, node, beam, opened}]
var _label: Label3D
var _save: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "Treasure"
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


func _chest(pos: Vector3) -> Dictionary:
	var n := Node3D.new()
	add_child(n)
	n.global_position = pos
	n.rotation.y = _rng.randf() * TAU
	var lid: Node3D
	var mdl := ModelCache.make("props_v53", "chest", Color(1.0, 0.8, 0.3))
	if mdl:
		n.add_child(mdl)
		lid = mdl.find_child("Lid", true, false) as Node3D
	else:
		var wood := FX.mat(ArtStyle.sw("wood"), 0.8)
		var gold := FX.mat(ArtStyle.sw("gold"), 0.3, 0.2, 0.8)
		FX.box(n, Vector3(0.8, 0.45, 0.5), Vector3(0, 0.22, 0), wood)
		FX.box(n, Vector3(0.84, 0.06, 0.54), Vector3(0, 0.1, 0), gold)
		lid = Node3D.new()
		lid.position = Vector3(0, 0.45, -0.25)
		n.add_child(lid)
		var lm := FX.box(lid, Vector3(0.82, 0.22, 0.52), Vector3(0, 0.1, 0.25), wood)
		lm.name = "LidMesh"
		FX.box(lid, Vector3(0.14, 0.14, 0.04), Vector3(0, 0.02, 0.52), gold)
	# 光柱（靠近才显示）
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.6
	cm.bottom_radius = 0.3
	cm.height = 14.0
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.albedo_color = Color(1.0, 0.8, 0.3, 0.25)
	beam.material_override = bm
	beam.position.y = 7.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visible = false
	n.add_child(beam)
	var sparkle := GPUParticles3D.new()
	sparkle.amount = 12
	sparkle.lifetime = 1.6
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.5
	pm.direction = Vector3(0, 1, 0)
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.8
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	sparkle.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	q.material = FX.glow_mat(Color(1.0, 0.85, 0.4, 0.9))
	sparkle.draw_pass_1 = q
	sparkle.position.y = 0.5
	n.add_child(sparkle)
	return {"node": n, "lid": lid, "beam": beam, "sparkle": sparkle}


func _roll(day: int) -> void:
	_day = day
	for c in _today:
		if is_instance_valid(c["node"]):
			(c["node"] as Node).queue_free()
	_today.clear()
	_rng.seed = day * 104729 + 43
	var idx: Array = range(SPOTS.size())
	for i in range(idx.size() - 1, 0, -1):
		var j := _rng.randi() % (i + 1)
		var tmp = idx[i]
		idx[i] = idx[j]
		idx[j] = tmp
	var opened: Array = _save.get("day_%d" % day, [])
	for k in 3:
		var s: Array = SPOTS[idx[k]]
		var c := _chest(s[1])
		c["id"] = s[0]
		c["pos"] = s[1]
		c["clue"] = s[2]
		c["opened"] = str(s[0]) in opened
		if c["opened"]:
			(c["node"] as Node3D).visible = false
		_today.append(c)
	var left := 0
	for c in _today:
		if not c["opened"]:
			left += 1
	if left > 0:
		State.toast.emit("🗺 今日寻宝（%d 处）：%s" % [left, " / ".join(clues())], "info")


## 未开启宝箱的线索（给 Z 手册 / 每日委托板用）
func clues() -> Array:
	var out: Array = []
	for c in _today:
		if not c["opened"]:
			out.append(str(c["clue"]))
	return out


func try_interact() -> bool:
	var p := FX.player(main)
	if p == null:
		return false
	for c in _today:
		if c["opened"]:
			continue
		if p.global_position.distance_to(c["pos"]) < 2.0:
			_open(c)
			return true
	return false


func _open(c: Dictionary) -> void:
	c["opened"] = true
	var key := "day_%d" % _day
	var arr: Array = _save.get(key, [])
	arr.append(str(c["id"]))
	_save[key] = arr
	var got: Array = _save.get("souvenirs", [])
	var pool: Array = []
	for s in SOUVENIRS:
		if not (s in got):
			pool.append(s)
	var item: String = pool[_rng.randi() % pool.size()] if not pool.is_empty() else SOUVENIRS[_rng.randi() % SOUVENIRS.size()]
	var dup := item in got
	if not dup:
		got.append(item)
	_save["souvenirs"] = got
	_save["opened"] = int(_save.get("opened", 0)) + 1
	FX.write_json(SAVE, _save)
	State.toast.emit("🎁 打开宝箱：%s%s（纪念品 %d / %d）" % [item, "（已有，放进了储物柜）" if dup else "", got.size(), SOUVENIRS.size()], "ok")
	Juice.play("achievement")
	FX.ping(main, "treasure")
	FX.stamp_check(main)
	# 开盖动画 → 1.5 秒后淡出
	var lid = c["lid"]
	var tw := create_tween()
	if lid:
		tw.tween_property(lid, "rotation:x", -1.9, 0.5).set_trans(Tween.TRANS_BACK)
	tw.tween_interval(1.5)
	tw.tween_property(c["node"], "scale", Vector3.ONE * 0.01, 0.4)
	tw.tween_callback(func(): (c["node"] as Node3D).visible = false)


static func souvenir_total() -> int:
	return SOUVENIRS.size()


func _process(_delta: float) -> void:
	if not State.ready_world:
		return
	var day := int(State.game_t / 1440.0)
	if day != _day:
		_roll(day)
	var p := FX.player(main)
	var pp: Vector3 = p.global_position if p else FX.cam_pos(self)
	var t := Time.get_ticks_msec() / 1000.0
	_label.visible = false
	for c in _today:
		if c["opened"]:
			continue
		var d := pp.distance_to(c["pos"])
		var n: Node3D = c["node"]
		n.visible = d < 60.0          # 远处看不见：靠线索找
		(c["beam"] as Node3D).visible = d < 15.0
		(c["sparkle"] as GPUParticles3D).emitting = d < 25.0
		n.position.y = (c["pos"] as Vector3).y + (sin(t * 2.0) * 0.03 if d < 15.0 else 0.0)
		if p and d < 2.0:
			_label.text = "🎁 E 打开宝箱"
			_label.global_position = (c["pos"] as Vector3) + Vector3(0, 1.4, 0)
			_label.visible = true
