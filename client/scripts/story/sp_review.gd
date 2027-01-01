extends "res://scripts/story/set_piece.gd"
## v51 测评关卡（"测评达人"）：依次去指定店铺体验（走进店门 8m 内停留 dwell 秒 = 体验），
## 然后弹出打分面板：口味 / 服务 / 氛围 / 机器人服务 四项 1~5 星（数字键 1~5 选择，Tab / ↑↓ 切换项，Enter 发布），
## 服务器 story_ai 返回老板回复 + 阅读量 / 点赞（有大模型时再追加一条 AI 生成回复）。
## 参数：shops: [{kind 或 id, name}]  dwell（默认 6 秒）  s/a/b（按总阅读量评级）

const SOCIAL := "user://social.json"
const ASPECTS := ["口味", "服务", "氛围", "机器人服务"]
const KEYS := ["taste", "service", "vibe", "robot"]

var _shops: Array = []         # [{name, pos, done}]
var _i := 0
var _stay := 0.0
var _dwell := 6.0
var _panel: PanelContainer
var _txt: RichTextLabel
var _rating := false
var _stars := [3, 3, 3, 3]
var _sel := 0
var _views := 0
var _marker: Label3D


func _build() -> void:
	_dwell = float(p.get("dwell", 6.0))
	for s in p.get("shops", []):
		var d: Dictionary = s
		var b: Dictionary = {}
		if d.has("id") and State.buildings.has(str(d["id"])):
			b = State.buildings[str(d["id"])]
		else:
			var list := FX.buildings([str(d.get("kind", "cafe"))])
			var used := _shops.map(func(x): return x.get("bid", ""))
			for c in list:
				if not (str(c.get("id", "")) in used):
					b = c
					break
		if b.is_empty():
			continue
		var f := FX.facing_vec(b)
		var half := (float(b["d"]) if absf(f.z) > 0.5 else float(b["w"])) / 2.0
		var door := Vector3(float(b["x"]), 0.2, float(b["z"])) + f * (half + 1.5)
		_shops.append({"name": str(d.get("name", b.get("name", "小店"))), "pos": door, "bid": str(b.get("id", "")), "done": false})
	_marker = FX.label(self, "", Vector3.ZERO, 64, Color(1.2, 1.0, 0.6), false)
	_marker.no_depth_test = true
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.33
	_panel.anchor_right = 0.67
	_panel.anchor_top = 0.3
	_panel.anchor_bottom = 0.72
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.13, 0.94)
	for c in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		sb.set("corner_radius_" + c, 14)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	_panel.add_theme_stylebox_override("panel", sb)
	_txt = RichTextLabel.new()
	_txt.bbcode_enabled = true
	_txt.add_theme_font_size_override("normal_font_size", 18)
	_panel.add_child(_txt)
	hud.add_child(_panel)
	_panel.visible = false
	State.server_msg.connect(_on_msg)
	if _shops.is_empty():
		win(300, "B")


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "story_ai" or not running:
		return
	match str(m.get("kind", "")):
		"review":
			_views += int(m.get("views", 0))
			var soc := FX.read_json(SOCIAL)
			soc["followers"] = int(soc.get("followers", 0)) + int(m.get("likes", 0)) / 4
			soc["reviews"] = int(soc.get("reviews", 0)) + 1
			FX.write_json(SOCIAL, soc)
			say("📝 发布成功 · 👀 %d 阅读  ❤ %d\n%s" % [int(m.get("views", 0)), int(m.get("likes", 0)), str(m.get("reply", ""))], 5.0)
			_next()
		"review_llm":
			State.toast.emit("💬 %s 老板：%s" % [str(m.get("shop", "")), str(m.get("reply", ""))], "info")


func _next() -> void:
	_shops[_i]["done"] = true
	_i += 1
	if _i >= _shops.size():
		win(_views / 10)


func _render() -> void:
	var s := "[b]✍ 测评 · %s[/b]\n\n" % str(_shops[_i]["name"])
	for k in ASPECTS.size():
		var stars := "★".repeat(_stars[k]) + "☆".repeat(5 - _stars[k])
		s += "%s %s  [color=#ffd060]%s[/color]\n" % ["▶" if k == _sel else "  ", ASPECTS[k], stars]
	s += "\n[color=#8b97a8]↑↓ 切换 · 1~5 打星 · Enter 发布[/color]"
	_txt.text = s


func _key(k: int) -> bool:
	if not _rating:
		return false
	if k >= KEY_1 and k <= KEY_5:
		_stars[_sel] = k - KEY_0
		FX.sfx(self, "click")
	elif k in [KEY_UP, KEY_W]:
		_sel = posmod(_sel - 1, ASPECTS.size())
	elif k in [KEY_DOWN, KEY_S, KEY_TAB]:
		_sel = posmod(_sel + 1, ASPECTS.size())
	elif k in [KEY_ENTER, KEY_KP_ENTER, KEY_E]:
		_rating = false
		_panel.visible = false
		var st := {}
		for i in KEYS.size():
			st[KEYS[i]] = _stars[i]
		TownClient.request("story_review", {"shop": _shops[_i]["name"], "stars": st, "text": ""})
		FX.sfx(self, "coin")
		# 离线保护：3 秒内没有回包就本地结算
		var i0 := _i
		get_tree().create_timer(3.0).timeout.connect(func():
			if running and _i == i0:
				_views += 500
				say("📝 发布成功（离线）", 2.0)
				_next())
		return true
	else:
		return true         # 打分时吞掉其它键
	_render()
	return true


func _extra_status() -> String:
	if _i >= _shops.size():
		return ""
	return "测评 %d / %d · 下一家：%s   👀 %d" % [_i, _shops.size(), str(_shops[_i]["name"]), _views]


func _tick(delta: float) -> void:
	if _i >= _shops.size() or _rating:
		_marker.visible = false
		return
	var s: Dictionary = _shops[_i]
	_marker.visible = true
	_marker.text = "✍ %s" % str(s["name"])
	_marker.global_position = (s["pos"] as Vector3) + Vector3(0, 4.0 + sin(t * 3.0) * 0.2, 0)
	var pl := player()
	if pl == null:
		return
	# 进店或门口附近停留 = 体验
	var life = main.get("life")
	var inside: bool = life and life.interior and life.interior.inside and str(life.interior.get("bid")) == str(s["bid"])
	if inside or pl.global_position.distance_to(s["pos"]) < 8.0:
		_stay += delta
		set_status("体验中… %d%%" % int(100.0 * _stay / _dwell))
		if _stay >= _dwell:
			_stay = 0.0
			_rating = true
			_stars = [3, 3, 3, 3]
			_sel = 0
			_panel.visible = true
			_render()
	else:
		_stay = maxf(0.0, _stay - delta)
