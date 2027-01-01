extends CanvasLayer
## v62 章节结算卡 + 称号：服务器 story_event chapter_done 时弹出全屏卡片：
##   章节名 / 本章关卡评级（S A B C 大字依次砸下）/ 本章获得的称号 / 累计粉丝 / 猫咪 / 纪念品等收藏进度；空格 / Esc 关闭。
## 称号规则见 TITLES（按 story_grades / 各收藏存档判断），获得记录 user://titles.json；当前佩戴称号显示在 Z 手册。

const FX := preload("res://scripts/world/fx_util.gd")
const SAVE := "user://titles.json"

## [id, 名称, 说明, 判定函数名]
const TITLES := [
	["first_s", "✨ 初露锋芒", "第一次获得 S 评级", "_t_first_s"],
	["s5", "🌟 星湾之星", "累计 5 个 S 评级", "_t_s5"],
	["all_s", "👑 完美主义者", "主线所有关卡 S 评级", "_t_all_s"],
	["fighter", "🥊 街头守护者", "赢下 5 场战斗关卡", "_t_fighter"],
	["runner", "🏃 屋顶行者", "跑酷关卡全部 A 以上", "_t_runner"],
	["ghost", "👻 无影之人", "潜入关卡全部 S", "_t_ghost"],
	["influencer", "📱 星湾网红", "粉丝超过 5000", "_t_influencer"],
	["critic", "✍ 金牌测评官", "发布 5 篇测评", "_t_critic"],
	["cat_friend", "🐱 猫的朋友", "猫咪图鉴 12 / 12", "_t_cats"],
	["collector", "🎁 寻宝家", "纪念品收齐 16 件", "_t_collector"],
	["daily", "📋 勤勤恳恳", "每日委托连续全勤 7 天", "_t_daily"],
	["ending", "🌅 共生之城", "完成主线《星湾 2056》", "_t_ending"],
]

var main: Node
var _panel: Control
var _txt: RichTextLabel
var _grades_box: HBoxContainer
var _owned: Dictionary = {}
var _queue: Array = []


func setup(m: Node) -> void:
	main = m
	name = "ChapterCard"
	layer = 9
	_owned = FX.read_json(SAVE)
	_panel = ColorRect.new()
	(_panel as ColorRect).color = Color(0.02, 0.03, 0.06, 0.88)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_panel)
	var v := VBoxContainer.new()
	v.anchor_left = 0.2
	v.anchor_right = 0.8
	v.anchor_top = 0.15
	v.anchor_bottom = 0.9
	v.add_theme_constant_override("separation", 18)
	_panel.add_child(v)
	_txt = RichTextLabel.new()
	_txt.bbcode_enabled = true
	_txt.fit_content = true
	_txt.add_theme_font_size_override("normal_font_size", 20)
	_txt.add_theme_font_size_override("bold_font_size", 40)
	v.add_child(_txt)
	_grades_box = HBoxContainer.new()
	_grades_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_grades_box.add_theme_constant_override("separation", 30)
	v.add_child(_grades_box)
	_panel.visible = false
	State.server_msg.connect(_on_msg)


func _director():
	return main.get_node_or_null("StoryDirector")


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "story_event":
		return
	if str(m.get("kind", "")) == "chapter_done":
		var title := str(m.get("title", ""))
		# 章节 id（ch4 等）不在消息里：按评级键前缀 ev:chN_ 匹配章节序号
		var num := ""
		var r := RegEx.new()
		r.compile("第(.+?)章")
		var mm := r.search(title)
		if mm:
			num = mm.get_string(1)
		_queue.append({"title": title, "num": num})
		if not _panel.visible:
			_show_next()


const CN := {"四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10, "十一": 11, "十二": 12, "十三": 13, "十四": 14, "十五": 15,
	"十六": 16, "十七": 17, "十八": 18, "十九": 19, "二十": 20, "二十一": 21, "二十二": 22, "二十三": 23, "二十四": 24, "二十五": 25}


func _show_next() -> void:
	if _queue.is_empty():
		return
	var c: Dictionary = _queue.pop_front()
	var sd = _director()
	var grades: Dictionary = sd.all_grades() if sd else {}
	var n := int(CN.get(str(c["num"]), 0))
	if str(c["title"]).begins_with("终章"):
		n = 26
	var mine: Array = []
	for k in grades:
		if str(k).begins_with("ev:ch%d_" % n):
			mine.append(str(grades[k]))
	var new_titles := _check_titles()
	var soc := FX.read_json("user://social.json")
	var s := "[center][b]%s[/b]\n[color=#8b97a8]章节完成[/color][/center]\n\n" % str(c["title"])
	if not new_titles.is_empty():
		s += "[center][color=#ffd060]🏅 获得称号：%s[/color][/center]\n" % "、".join(new_titles)
	if Tuning.feature("adventure"):
		s += "[center][color=#c9d6e3]👥 粉丝 %d · 🐱 猫咪 %d / 12 · 🎁 纪念品 %d / 16 · 🏅 称号 %d / %d[/color][/center]\n" % [
			int(soc.get("followers", 0)), FX.read_json("user://cats.json").size(), (FX.read_json("user://treasure.json").get("souvenirs", []) as Array).size(),
			_owned.size(), TITLES.size()]
		s += "\n[center][color=#8b97a8]空格 继续[/color][/center]"
		_txt.text = s
	else:
		# 1.2 社交版：结算卡显示你和小镇的关系进度（试玩：原来显示猫咪 / 纪念品 / 称号，和社交主干无关）
		var base := s
		_txt.text = base + "\n[center][color=#8b97a8]空格 继续[/color][/center]"
		TownClient.request("get_view", {"system": "ledger", "name": "people"}, func(m):
			var rows: Array = (m.get("data", {}) if m.get("data") is Dictionary else {}).get("people", [])
			var known := 0
			var friends := 0
			var secrets := 0
			for r in rows:
				known += 0 if str(r.get("tag", "")) in ["陌生人", ""] else 1
				friends += 1 if str(r.get("tag", "")) in ["朋友", "挚友", "恋人", "配偶"] else 0
				secrets += (r.get("secrets", []) as Array).size()
			if is_instance_valid(_txt):
				_txt.text = base + "[center][color=#c9d6e3]👋 认识的人 %d · 💛 朋友 %d · 🔓 知道的秘密 %d / 20[/color][/center]\n" % [known, friends, secrets] \
					+ "\n[center][color=#8b97a8]空格 继续[/color][/center]")
	for ch in _grades_box.get_children():
		ch.queue_free()
	_panel.visible = true
	_panel.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_panel, "modulate:a", 1.0, 0.4)
	Juice.play("chapter")
	# 评级大字依次砸下
	for i in mine.size():
		var g := str(mine[i])
		var l := Label.new()
		l.text = g
		l.add_theme_font_size_override("font_size", 96)
		l.add_theme_color_override("font_color", {"S": Color(1.0, 0.84, 0.3), "A": Color(0.6, 0.9, 1.0), "B": Color(0.7, 1.0, 0.7), "C": Color(0.8, 0.8, 0.8)}.get(g, Color.WHITE))
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		l.add_theme_constant_override("outline_size", 12)
		l.modulate.a = 0.0
		l.pivot_offset = Vector2(40, 60)
		_grades_box.add_child(l)
		var t2 := create_tween()
		t2.tween_interval(0.6 + i * 0.35)
		t2.tween_callback(func():
			l.modulate.a = 1.0
			l.scale = Vector2(2.5, 2.5)
			Juice.shake(0.15, 0.15)
			Juice.play("hit", 1.2))
		t2.tween_property(l, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK)


func _unhandled_key_input(ev: InputEvent) -> void:
	if not _panel.visible:
		return
	var k := ev as InputEventKey
	if k and k.pressed and k.keycode in [KEY_SPACE, KEY_ESCAPE, KEY_ENTER]:
		get_viewport().set_input_as_handled()
		_panel.visible = false
		_show_next()


# ================================================================ 称号 ====
func _check_titles() -> Array:
	var got: Array = []
	for t in TITLES:
		if _owned.has(t[0]):
			continue
		if call(str(t[3])):
			_owned[t[0]] = State.game_t
			got.append(str(t[1]))
	if not got.is_empty():
		FX.write_json(SAVE, _owned)
	return got


func check_now() -> void:
	for g in _check_titles():
		State.toast.emit("🏅 获得称号「%s」" % g, "ok")
		Juice.play("achievement")


func owned() -> Array:
	var out: Array = []
	for t in TITLES:
		if _owned.has(t[0]):
			out.append(t)
	return out


func _grades() -> Dictionary:
	var sd = _director()
	var g: Dictionary = sd.all_grades() if sd else FX.read_json("user://story_grades.json")
	var out := {}
	for k in g:
		if str(k).begins_with("ev:"):
			out[k] = str(g[k])
	return out


func _count_grade(want: String) -> int:
	var n := 0
	for v in _grades().values():
		if v == want:
			n += 1
	return n


func _t_first_s() -> bool:
	return _count_grade("S") >= 1


func _t_s5() -> bool:
	return _count_grade("S") >= 5


func _t_all_s() -> bool:
	var g := _grades()
	if g.size() < 30:
		return false
	for v in g.values():
		if v != "S":
			return false
	return true


func _kind_grades(kw: Array) -> Array:
	var out: Array = []
	var g := _grades()
	for k in g:
		for w in kw:
			if str(k).find(w) >= 0:
				out.append(g[k])
				break
	return out


func _t_fighter() -> bool:
	return _kind_grades(["_fight", "_boss"]).size() >= 5


func _t_runner() -> bool:
	var a := _kind_grades(["_parkour", "_roof", "_tour"])
	if a.size() < 4:
		return false
	for v in a:
		if not (v in ["S", "A"]):
			return false
	return true


func _t_ghost() -> bool:
	var a := _kind_grades(["_stealth"])
	if a.size() < 2:
		return false
	for v in a:
		if v != "S":
			return false
	return true


func _t_influencer() -> bool:
	return int(FX.read_json("user://social.json").get("followers", 0)) >= 5000


func _t_critic() -> bool:
	return int(FX.read_json("user://social.json").get("reviews", 0)) >= 5


func _t_cats() -> bool:
	return FX.read_json("user://cats.json").size() >= 12


func _t_collector() -> bool:
	return (FX.read_json("user://treasure.json").get("souvenirs", []) as Array).size() >= 16


func _t_daily() -> bool:
	return int(FX.read_json("user://daily.json").get("best", 0)) >= 7


func _t_ending() -> bool:
	return _grades().has("ev:ch25_boss")
