extends Node3D
## v44 每日委托板：广场告示板，每天按种子抽 3 条委托；进度由 FX.ping → on_ping(what) 驱动。
## 无金钱奖励，只记录连续天数 user://daily.json（streak / best / done_days）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const SAVE := "user://daily.json"

## [id, 文本, ping 名列表, 需要次数]
const POOL := [
	["cat2", "撸 2 只猫", ["pet_cat"], 2],
	["busker", "给街头艺人捧场", ["busker"], 1],
	["boat", "在星湾河放一只纸船", ["paper_boat"], 1],
	["duck", "喂一次鸭子", ["duck_feed"], 1],
	["snack", "吃一份夜宵", ["night_snack"], 1],
	["photo", "用照片模式（F12）拍一张发星湾圈", ["photo_free"], 1],
	["wheel", "坐一次摩天轮", ["ride_wheel"], 1],
	["carousel", "骑一次旋转木马", ["ride_carousel"], 1],
	["treasure", "打开 1 个宝箱", ["treasure"], 1],
	["checkin", "打卡 1 处风景", ["checkin"], 1],
	["mini", "玩一局小游戏", ["minigame_balloon", "minigame_courier"], 1],
	["market", "逛一次节庆摊位", ["festival_market"], 1],
	["candy", "买一朵棉花糖", ["cotton_candy"], 1],
	["piano", "弹一次街头钢琴", ["street_piano"], 1],
	["kite", "放一次风筝", ["kite"], 1],
	["star", "用望远镜看星星", ["stargaze"], 1],
	["story", "完成一场主线剧情关卡", ["ev:*"], 1],
	["route", "跑完一条屋顶跑酷线路", ["route_rookie", "route_pro", "route_king"], 1],
	["season", "体验一次季节限定（冰淇淋 / 落叶 / 雪人）", ["ice_cream", "leaf_pile", "snowman"], 1],
	["cbd_coffee", "在 CBD 喝一杯咖啡", ["cbd_coffee"], 1],
	["cbd_stock", "去 CBD 看一眼星湾指数", ["cbd_stock"], 1],
	["meal", "在城里吃点东西（夜宵 / 棉花糖 / 冰淇淋）", ["night_snack", "cotton_candy", "ice_cream"], 2],
]

var main: Node
var _day := -1
var tasks: Array = []          # [{id, text, whats, need, have}]
var _board: Node3D
var _board_lbl: Label3D
var _hint: Label3D
var _save: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "DailyBoard"
	_save = FX.read_json(SAVE)
	_hint = FX.label(self, "📋 E 查看今日委托", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_hint.no_depth_test = true
	_hint.pixel_size = 0.007
	_hint.visible = false


func _board_pos() -> Vector3:
	return FX.plaza_center() + Vector3(8, 0.2, -16)


func _build_board() -> void:
	_board = Node3D.new()
	add_child(_board)
	_board.global_position = _board_pos()
	var wood := FX.mat(ArtStyle.sw("wood"), 0.8)
	for sx in [-1.2, 1.2]:
		FX.box(_board, Vector3(0.14, 2.6, 0.14), Vector3(sx, 1.3, 0), wood)
	FX.box(_board, Vector3(2.8, 1.6, 0.1), Vector3(0, 1.8, 0), FX.mat(ArtStyle.sw("wood_light"), 0.9))
	FX.box(_board, Vector3(3.0, 0.18, 0.3), Vector3(0, 2.7, 0), wood)
	for k in 5:
		var note := FX.box(_board, Vector3(0.5, 0.45, 0.02), Vector3(-1.0 + k * 0.5, 1.75 + (k % 2) * 0.35, 0.07),
			FX.mat([ArtStyle.sw("yellow"), ArtStyle.sw("pink"), ArtStyle.sw("sky"), ArtStyle.sw("mint"), ArtStyle.sw("white")][k], 0.9), false)
		note.rotation.z = (k - 2) * 0.06
	_board_lbl = FX.label(_board, "", Vector3(0, 3.3, 0), 48, Color(1.2, 1.1, 0.8))


func _roll(day: int) -> void:
	_day = day
	_rng.seed = day * 7349 + 3
	var idx: Array = range(POOL.size())
	for i in range(idx.size() - 1, 0, -1):
		var j := _rng.randi() % (i + 1)
		var tmp = idx[i]
		idx[i] = idx[j]
		idx[j] = tmp
	var prog: Dictionary = _save.get("prog_%d" % day, {})
	tasks.clear()
	for k in 3:
		var d: Array = POOL[idx[k]]
		tasks.append({"id": d[0], "text": d[1], "whats": d[2], "need": int(d[3]), "have": int(prog.get(str(d[0]), 0))})


func on_ping(what: String) -> void:
	if tasks.is_empty():
		return
	var changed := false
	for t in tasks:
		var hit: bool = what in t["whats"] or (what.begins_with("ev:") and "ev:*" in t["whats"])
		if int(t["have"]) >= int(t["need"]) or not hit:
			continue
		t["have"] = int(t["have"]) + 1
		changed = true
		if int(t["have"]) >= int(t["need"]):
			State.toast.emit("📋 委托完成：%s（%d / 3）" % [str(t["text"]), done_count()], "ok")
			Juice.play("achievement")
	if not changed:
		return
	var prog := {}
	for t in tasks:
		prog[str(t["id"])] = int(t["have"])
	_save["prog_%d" % _day] = prog
	if done_count() == 3 and int(_save.get("last_full", -99)) != _day:
		_save["streak"] = int(_save.get("streak", 0)) + 1 if int(_save.get("last_full", -99)) == _day - 1 else 1
		_save["best"] = maxi(int(_save.get("best", 0)), int(_save["streak"]))
		_save["done_days"] = int(_save.get("done_days", 0)) + 1
		_save["last_full"] = _day
		State.toast.emit("🌟 今日委托全勤！连续 %d 天" % int(_save["streak"]), "ok")
	FX.write_json(SAVE, _save)
	FX.stamp_check(main)


func done_count() -> int:
	var n := 0
	for t in tasks:
		if int(t["have"]) >= int(t["need"]):
			n += 1
	return n


func summary() -> String:
	var lines: Array = []
	for t in tasks:
		lines.append("%s %s（%d/%d）" % ["✔" if int(t["have"]) >= int(t["need"]) else "□", str(t["text"]), mini(int(t["have"]), int(t["need"])), int(t["need"])])
	return "\n".join(lines)


func try_interact() -> bool:
	var p := FX.player(main)
	if p == null or _board == null or p.global_position.distance_to(_board.global_position) > 3.0:
		return false
	var s := "📋 今日委托：" + " / ".join(summary().split("\n"))
	var tr = main.get_node_or_null("Treasure")
	if tr and tr.has_method("clues") and not tr.clues().is_empty():
		s += "\n🗺 寻宝线索：" + str(tr.clues()[0])
	State.toast.emit(s, "info")
	FX.sfx(self, "click")
	return true


func _process(_delta: float) -> void:
	if not State.ready_world:
		return
	if _board == null:
		_build_board()
	var day := int(State.game_t / 1440.0)
	if day != _day:
		_roll(day)
	_board_lbl.text = "📋 今日委托 %d / 3" % done_count()
	var p := FX.player(main)
	_hint.visible = p != null and p.global_position.distance_to(_board.global_position) < 3.0
	if _hint.visible:
		_hint.global_position = _board.global_position + Vector3(0, 3.9, 0)
