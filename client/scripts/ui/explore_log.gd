extends CanvasLayer
## v29.2 城市探索手册：把"去过的地标 / 看过的展品 / 海滨图鉴"汇总成一个进度面板（Z 键，海滨内仍可按 B 看海滨图鉴）。
##   - 地标：每座 5 座地标"到访 ✔ + 已看展品数 / 可看展品数"
##   - 海滨：读取 user://beach_log.json 条目数
##   - 印章：全部地标到访 → "星湾漫游者"；机器人展区 6 台都看过 → "2056 共生见证者"；海滨图鉴 ≥ 20 → "海的孩子"
## 纯本地收藏，不影响经济。首次获得印章时 toast + 音效。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Interior := preload("res://scripts/interior/interior_manager.gd")
const Layouts := preload("res://scripts/interior/interior_layouts.gd")
const VISITS := "user://landmark_visits.json"
const BEACH := "user://beach_log.json"
const STAMPS := "user://explore_stamps.json"
const CHECKINS := "user://checkins.json"
const MINIGAMES := "user://minigames.json"

var _panel: PanelContainer
var _text: RichTextLabel
var _stamps: Dictionary = {}


func _ready() -> void:
	layer = 7
	_stamps = _read(STAMPS)
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.3
	_panel.anchor_right = 0.7
	_panel.anchor_top = 0.12
	_panel.anchor_bottom = 0.86
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.14, 0.92)
	for c in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		sb.set("corner_radius_" + c, 16)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	_panel.add_theme_stylebox_override("panel", sb)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.add_theme_font_size_override("normal_font_size", 16)
	_text.add_theme_font_size_override("bold_font_size", 18)
	_panel.add_child(_text)
	add_child(_panel)
	_panel.visible = false


static func _read(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var j = JSON.parse_string(FileAccess.get_file_as_string(p))
	return j if j is Dictionary else {}


## 每座地标可看的展品数（配方里 interact 覆盖到的家具件数）
static func exhibit_total(bid: String) -> int:
	var kind := str(Interior.STATIC_BUILDINGS.get(bid, {}).get("kind", ""))
	var lay: Dictionary = Layouts.get_layout(kind)
	var inter: Dictionary = lay.get("interact", {})
	var seen := {}
	var n := 0
	for it in lay.get("items", []):
		var fk := str(it[0])
		if not inter.has(fk):
			continue
		# 展台按展签区分，其他同类家具只算一件
		var key := fk + "|" + str((it[4] if it.size() > 4 else {}).get("text", "")) if fk == "exhibit_pedestal" else fk
		if not seen.has(key):
			seen[key] = true
			n += 1
	return n


func toggle() -> void:
	_panel.visible = not _panel.visible
	if _panel.visible:
		refresh()


func refresh() -> void:
	var visits := _read(VISITS)
	var beach := _read(BEACH)
	var s := "[b]🧭 星湾探索手册[/b]\n\n[b]城市地标[/b]\n"
	var all_visited := true
	for bid in Interior.STATIC_BUILDINGS:
		var b: Dictionary = Interior.STATIC_BUILDINGS[bid]
		var arr: Array = visits.get(bid, [])
		var tot := exhibit_total(bid)
		var ok := bool(visits.get("_entered", {}).get(bid, false)) or not arr.is_empty()
		if not ok:
			all_visited = false
		s += "  %s %s  %s   展品 %d / %d\n" % [Interior.STATIC_ICONS.get(str(b["kind"]), "📍"), str(b["name"]),
			"[color=#7be495]✔ 到访[/color]" if ok else "[color=#8b97a8]未到访[/color]", mini(arr.size(), tot), tot]
	var robots := 0
	for bid in ["museum_main", "expo_main"]:
		for item in visits.get(bid, []):
			if str(item).find("型") >= 0:
				robots += 1
	s += "\n[b]2056 人机共生[/b]\n  已了解的机器人形态：%d / 6\n" % mini(robots, 6)
	s += "\n[b]星湾海岸[/b]\n  海滨图鉴：%d 条\n" % beach.size()
	# v34：打卡 / 明信片
	var ck := _read(CHECKINS)
	var ck_total: int = load("res://scripts/world/check_ins.gd").total()
	s += "\n[b]📷 打卡[/b]  %d / %d\n" % [ck.size(), ck_total]
	var cards: Array = []
	for k in ck:
		cards.append(ck[k])
	cards.sort_custom(func(a, b): return float(a.get("t", 0)) > float(b.get("t", 0)))
	for c in cards.slice(0, 3):
		s += "  [color=#c9d6e3]📮 %s[/color]\n" % str(c.get("card", ""))
	# v33：小游戏纪录
	var mg := _read(MINIGAMES)
	s += "\n[b]🎮 小游戏[/b]\n  🎯 气球射击纪录 %d 分 · 📦 快递跑酷纪录 %s · 🏅 徽章收藏家 %s\n" % [int(mg.get("balloon_best", 0)),
		("%.1f 秒" % float(mg["courier_best"])) if mg.has("courier_best") else "—", "✔" if bool(mg.get("museum_badges", false)) else "—"]
	# v77：城市收集（v40 猫 / v64 星座 / v67 乐谱 / v43 纪念品 / v72 跑酷 / v69 连击 / v44 委托）
	var col := _collections()
	s += "\n[b]📚 城市收集[/b]\n  🐱 猫咪 %d / %d · ✨ 星座 %d / %d · 🎼 乐谱 %d / %d · 🎁 纪念品 %d / %d\n" % [col["cats"], col["cats_t"], col["stars"], col["stars_t"],
		col["scores"], col["scores_t"], col["souv"], col["souv_t"]]
	s += "  🏃 跑酷线路 %d / 3 · 🔥 最高连击 %d · 📋 委托全勤 %d 天（最长连续 %d）\n" % [col["routes"], col["combo"], col["daily"], col["streak"]]
	s += "\n[b]印章[/b]\n"
	for st in _stamp_defs(all_visited, robots, beach.size()):
		s += "  %s %s  [color=#8b97a8]%s[/color]\n" % ["🏅" if st[2] else "⬜", st[0], st[1]]
	s += "\n[color=#8b97a8]Z 关闭 · 在海边按 B 看海滨图鉴[/color]"
	_text.text = s


func _stamp_defs(all_visited: bool, robots: int, beach_n: int) -> Array:
	var ck_n := _read(CHECKINS).size()
	var ck_total: int = load("res://scripts/world/check_ins.gd").total()
	var mg := _read(MINIGAMES)
	var c := _collections()
	return [["星湾漫游者", "五座城市地标全部到访", all_visited], ["2056 共生见证者", "了解全部 6 种共生机器人", robots >= 6],
		["海的孩子", "海滨图鉴 20 条", beach_n >= 20], ["星湾明信片", "全部 %d 个打卡点" % ck_total, ck_n >= ck_total],
		["徽章收藏家", "博物馆集齐 5 枚星湾徽章", bool(mg.get("museum_badges", false))],
		["神射手", "气球射击 30 分", int(mg.get("balloon_best", 0)) >= 30],
		# v77：城市收集印章
		["猫奴", "认识全部 %d 只城市猫咪" % int(c["cats_t"]), int(c["cats"]) >= int(c["cats_t"])],
		["观星者", "收录全部 %d 个星座" % int(c["stars_t"]), int(c["stars"]) >= int(c["stars_t"])],
		["街头音乐家", "解锁全部 %d 首钢琴乐谱" % int(c["scores_t"]), int(c["scores"]) >= int(c["scores_t"])],
		["寻宝猎人", "集齐全部 %d 件纪念品" % int(c["souv_t"]), int(c["souv"]) >= int(c["souv_t"])],
		["屋脊之王", "跑完全部 3 条屋顶线路", int(c["routes"]) >= 3],
		["星湾传说", "单次连击达到 90（SSS）", int(c["combo"]) >= 90],
		["全勤生", "每日委托连续全勤 7 天", int(c["streak_best"]) >= 7]]


## v77：读取各玩法自己的存档（只读），汇总收集进度
func _collections() -> Dictionary:
	var cats := _read("user://cats.json")
	var stars := _read("user://stars.json")
	var pianos := _read("user://pianos.json")
	var tr := _read("user://treasure.json")
	var routes := _read("user://routes.json")
	var combo := _read("user://combo.json")
	var daily := _read("user://daily.json")
	return {"cats": cats.size(), "cats_t": _total("res://scripts/world/city_cats.gd", 12),
		"stars": stars.size(), "stars_t": _total("res://scripts/world/stargazing.gd", 6),
		"scores": pianos.size(), "scores_t": _total("res://scripts/world/street_pianos.gd", 6),
		"souv": (tr.get("souvenirs", []) as Array).size(), "souv_t": _total("res://scripts/world/treasure_hunt.gd", 16, "souvenir_total"),
		"routes": routes.size(), "combo": int(combo.get("best", 0)),
		"daily": int(daily.get("done_days", 0)), "streak": int(daily.get("streak", 0)), "streak_best": int(daily.get("best", 0))}


static func _total(path: String, dflt: int, fn := "total") -> int:
	if not ResourceLoader.exists(path):
		return dflt
	var s = load(path)
	if s is GDScript and (s as GDScript).can_instantiate() and s.has_method(fn):
		return int(s.call(fn))
	return dflt


## 由 interior_manager / beach 在关键时刻调用：检查新印章
func check() -> void:
	var visits := _read(VISITS)
	var all_visited := true
	for bid in Interior.STATIC_BUILDINGS:
		if not bool(visits.get("_entered", {}).get(bid, false)) and (visits.get(bid, []) as Array).is_empty():
			all_visited = false
	var robots := 0
	for bid in ["museum_main", "expo_main"]:
		for item in visits.get(bid, []):
			if str(item).find("型") >= 0:
				robots += 1
	for st in _stamp_defs(all_visited, robots, _read(BEACH).size()):
		if st[2] and not _stamps.has(st[0]):
			_stamps[st[0]] = State.game_t
			var f := FileAccess.open(STAMPS, FileAccess.WRITE)
			if f:
				f.store_string(JSON.stringify(_stamps))
			State.toast.emit("🏅 获得印章「%s」：%s" % [st[0], st[1]], "ok")
			Juice.play("achievement")
	if _panel.visible:
		refresh()


## 记录"进入过某地标"
static func mark_entered(bid: String) -> void:
	var data := _read(VISITS)
	var e: Dictionary = data.get("_entered", {})
	e[bid] = true
	data["_entered"] = e
	var f := FileAccess.open(VISITS, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))
