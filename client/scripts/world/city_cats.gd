extends Node3D
## v40 城市猫咪：12 只有名字的猫，晒太阳 / 踱步 / 甩尾巴，雨天躲门廊；E 撸猫 → 猫咪图鉴 user://cats.json。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const ModelCache := preload("res://scripts/world/model_cache.gd")
const Interior := preload("res://scripts/interior/interior_manager.gd")
const SAVE := "user://cats.json"

## [id, 名字, 主色, 花色, 性格]
const CATS := [
	["dajv", "大橘", Color(0.95, 0.6, 0.25), Color(1.0, 0.92, 0.8), "胖乎乎的，总在等人喂"],
	["mashu", "麻薯", Color(0.98, 0.95, 0.9), Color(0.9, 0.55, 0.25), "三花，爱在花坛里打滚"],
	["meiqiu", "煤球", Color(0.08, 0.08, 0.1), Color(0.08, 0.08, 0.1), "黑猫，夜里眼睛会发光"],
	["nainiu", "奶牛", Color(0.97, 0.97, 0.97), Color(0.1, 0.1, 0.1), "黑白花，走路六亲不认"],
	["xianluo", "暹罗", Color(0.92, 0.86, 0.75), Color(0.3, 0.22, 0.18), "话痨，会一直'喵喵'回应你"],
	["huihui", "灰灰", Color(0.55, 0.57, 0.6), Color(0.75, 0.77, 0.8), "蓝猫，高冷，只让摸三下"],
	["tudou", "土豆", Color(0.6, 0.45, 0.3), Color(0.35, 0.25, 0.15), "狸花，城里的老大"],
	["xuegao", "雪糕", Color(1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0), "异瞳白猫，博物馆的非正式馆员"],
	["jiaotang", "焦糖", Color(0.8, 0.5, 0.3), Color(0.95, 0.85, 0.7), "码头的猫，爱看渔船"],
	["xiaohu", "小虎", Color(0.9, 0.65, 0.3), Color(0.45, 0.25, 0.1), "虎斑，喜欢追蝴蝶"],
	["zhima", "芝麻", Color(0.25, 0.22, 0.2), Color(0.95, 0.95, 0.9), "白手套，会和机器人玩"],
	["yuanbao", "元宝", Color(0.97, 0.85, 0.55), Color(1.0, 0.95, 0.85), "金渐层，大学里的学霸猫"],
]

var main: Node
var _cats: Array = []        # [{id, name, desc, node, home, pos, target, state, t, tail, head, heart}]
var _label: Label3D
var _built := false
var _rng := RandomNumberGenerator.new()
var _save: Dictionary = {}


func setup(m: Node) -> void:
	main = m
	name = "CityCats"
	_rng.seed = 4001
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


func _homes() -> Array:
	var out: Array = []
	for c in FX.park_centers():
		out.append(c + Vector3(_rng.randf_range(-8, 8), 0.2, _rng.randf_range(-8, 8)))
	var plaza := FX.plaza_center()
	out.append(plaza + Vector3(10, 0.2, -12))
	out.append(plaza + Vector3(-14, 0.2, 8))
	# 地标门口（门在西侧 x - w/2）
	for bid in ["museum_main", "university_main", "castle_main", "gallery_main"]:
		var b: Dictionary = Interior.STATIC_BUILDINGS.get(bid, {})
		if not b.is_empty():
			out.append(Vector3(float(b["x"]) - float(b["w"]) / 2 - 6.0, 0.2, float(b["z"]) + _rng.randf_range(-6, 6)))
	out.append(Vector3(418, 1.2, -58))               # 码头（v82：随码头东移 +128，原 290）
	out.append(Vector3(-6, 0.2, -70))                # 钟楼
	# 商店门口
	for b in FX.buildings(["cafe", "restaurant", "convenience", "milk_tea", "market"]):
		var f := FX.facing_vec(b)
		var half := (float(b["d"]) if absf(f.z) > 0.5 else float(b["w"])) / 2.0
		out.append(Vector3(float(b["x"]), 0.2, float(b["z"])) + f * (half + 1.5))
	return out


func _cat_model(parent: Node3D, main_c: Color, spot_c: Color) -> Dictionary:
	var n := Node3D.new()
	parent.add_child(n)
	var mdl := ModelCache.make("props_v53", "cat")
	if mdl:
		n.add_child(mdl)
		return {"root": n, "tail": null, "head": null}
	var fur := FX.mat(main_c, 0.95)
	var spot := FX.mat(spot_c, 0.95)
	var body := FX.sphere(n, 0.16, Vector3(0, 0.2, 0), fur, 10)
	body.scale = Vector3(0.9, 0.85, 1.7)
	FX.sphere(n, 0.1, Vector3(0, 0.22, -0.12), spot, 8).scale = Vector3(1.2, 0.8, 1.6)
	var head := Node3D.new()
	head.position = Vector3(0, 0.34, 0.26)
	n.add_child(head)
	FX.sphere(head, 0.12, Vector3.ZERO, fur, 10)
	for s in [-1, 1]:
		var ear := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(0.07, 0.09, 0.03)
		ear.mesh = pr
		ear.material_override = fur
		ear.position = Vector3(s * 0.065, 0.11, 0)
		ear.rotation.z = -s * 0.25
		head.add_child(ear)
		# 眼睛（夜里微微发光）
		FX.sphere(head, 0.018, Vector3(s * 0.045, 0.02, 0.105), FX.mat(Color(0.7, 0.9, 0.3), 0.2, 0.6), 6)
	FX.sphere(head, 0.015, Vector3(0, -0.02, 0.12), FX.mat(Color(0.95, 0.55, 0.6), 0.5), 6)
	for k in 4:
		FX.cyl(n, 0.035, 0.035, 0.16, Vector3((k % 2) * 0.16 - 0.08, 0.08, 0.16 if k < 2 else -0.16), fur, 6)
	var tail := Node3D.new()
	tail.position = Vector3(0, 0.26, -0.26)
	n.add_child(tail)
	var tm := FX.cyl(tail, 0.025, 0.035, 0.32, Vector3(0, 0.14, -0.04), spot if spot_c != main_c else fur, 6)
	tm.rotation.x = -0.3
	return {"root": n, "tail": tail, "head": head}


func _build() -> void:
	_built = true
	var homes := _homes()
	for i in CATS.size():
		var c: Array = CATS[i]
		var home: Vector3 = homes[i % homes.size()] if not homes.is_empty() else Vector3(i * 4.0, 0.2, 0)
		var m := _cat_model(self, c[2], c[3])
		var root: Node3D = m["root"]
		root.global_position = home
		root.rotation.y = _rng.randf() * TAU
		var heart := FX.label(root, "❤", Vector3(0, 0.8, 0), 64, Color(1.4, 0.4, 0.5), false)
		heart.visible = false
		_cats.append({"id": c[0], "name": c[1], "desc": c[4], "node": root, "home": home, "pos": home,
			"target": home, "state": "rest", "t": _rng.randf_range(4, 20), "tail": m["tail"], "head": m["head"],
			"heart": heart, "heart_t": 0.0})


func try_interact() -> bool:
	var p := FX.player(main)
	if p == null or not _built:
		return false
	var c := FX.nearest(_cats, p.global_position, 1.8)
	if c.is_empty():
		return false
	c["state"] = "rest"
	c["t"] = 8.0
	c["heart_t"] = 2.5
	(c["heart"] as Label3D).visible = true
	FX.sfx(self, "chime", 0.55)
	var first := not _save.has(str(c["id"]))
	if first:
		_save[str(c["id"])] = State.game_t
		FX.write_json(SAVE, _save)
		State.toast.emit("🐱 认识了新朋友「%s」：%s（猫咪图鉴 %d / %d）" % [str(c["name"]), str(c["desc"]), _save.size(), CATS.size()], "ok")
		FX.stamp_check(main)
	else:
		State.toast.emit("🐱 %s 舒服地眯起眼睛，发出呼噜声～" % str(c["name"]), "info")
	FX.ping(main, "pet_cat")
	var bud = main.get_node_or_null("RobotBuddy")
	if bud and bud.get("active") and bud.has_method("_say_text"):
		bud._say_text("是%s！它好像很喜欢你" % str(c["name"]), 3.5)
	return true


static func total() -> int:
	return CATS.size()


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
	var t := Time.get_ticks_msec() / 1000.0
	var cp := FX.cam_pos(self)
	var raining := str(State.weather.get("kind", "sunny")) in ["rain", "storm", "snow"]
	for c in _cats:
		var n: Node3D = c["node"]
		var far := cp.distance_to(n.global_position) > 120.0
		n.visible = not far
		if far:
			continue
		c["t"] = float(c["t"]) - delta
		if float(c["heart_t"]) > 0.0:
			c["heart_t"] = float(c["heart_t"]) - delta
			var hl: Label3D = c["heart"]
			hl.position.y = 0.8 + (2.5 - float(c["heart_t"])) * 0.2
			hl.visible = float(c["heart_t"]) > 0.0
		match str(c["state"]):
			"rest":
				n.scale.y = move_toward(n.scale.y, 0.8, delta)       # 趴下
				if float(c["t"]) <= 0.0:
					c["state"] = "walk"
					var r := 2.5 if raining else 6.0
					var h: Vector3 = c["home"]
					c["target"] = h + Vector3(_rng.randf_range(-r, r), 0, _rng.randf_range(-r, r))
					c["t"] = 12.0
			"walk":
				n.scale.y = move_toward(n.scale.y, 1.0, delta * 2.0)
				var to: Vector3 = (c["target"] as Vector3) - n.global_position
				to.y = 0
				if to.length() < 0.2 or float(c["t"]) <= 0.0:
					c["state"] = "rest"
					c["t"] = _rng.randf_range(10.0, 30.0)
				else:
					n.global_position += to.normalized() * minf(to.length(), 0.7 * delta)
					n.rotation.y = lerp_angle(n.rotation.y, atan2(to.x, to.z), clampf(delta * 4.0, 0.0, 1.0))
					n.position.y = (c["home"] as Vector3).y + absf(sin(t * 9.0)) * 0.015
		var tail = c["tail"]
		if tail:
			(tail as Node3D).rotation.y = sin(t * (1.5 if str(c["state"]) == "rest" else 4.0) + n.position.x) * 0.6
		var head = c["head"]
		if head and p_near(n):
			(head as Node3D).rotation.x = -0.25          # 看向玩家（抬头）
		elif head:
			(head as Node3D).rotation.x = sin(t * 0.4 + n.position.z) * 0.1
	# 提示
	_label.visible = false
	var p := FX.player(main)
	if p:
		var c := FX.nearest(_cats, p.global_position, 1.8)
		if not c.is_empty():
			var known := _save.has(str(c["id"]))
			_label.text = "🐱 %s（E 撸猫）" % (str(c["name"]) if known else "???")
			_label.global_position = (c["node"] as Node3D).global_position + Vector3(0, 1.1, 0)
			_label.visible = true


func p_near(n: Node3D) -> bool:
	var p := FX.player(main)
	return p != null and p.global_position.distance_to(n.global_position) < 4.0
