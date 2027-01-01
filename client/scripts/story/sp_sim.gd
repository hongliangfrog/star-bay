extends "res://scripts/story/set_piece.gd"
## v56 AI 推演关卡（城市议会 / 共生协议）：四个政策滑杆（机器人部署 / 隐私保护 / 就业保障 / 绿色发展，0~100），
## Enter 提交 → 服务器 story_ai 推演五项指标 + 三条"未来新闻"（有大模型时再追加一段"十年后的星湾"）。
## 同时在城市上空投射全息"沙盘"：五根指标光柱升降。可推演 rounds 次（默认 3），取最高分结算。
## 结果的结局倾向（lean）写入 user://story_sim.json，终章按它显示不同尾声。
## 参数：rounds  target（指标最低值要求，默认 0）  title  s/a/b

const SAVE := "user://story_sim.json"
const LABELS := ["🤖 机器人部署", "🔒 隐私保护", "👷 就业保障", "🌿 绿色发展"]
const KEYS := ["robots", "privacy", "jobs", "green"]
const METRICS := ["效率", "幸福", "信任", "生态", "经济"]

var _vals := [50, 50, 50, 50]
var _sel := 0
var _rounds := 3
var _used := 0
var _best := 0
var _best_lean := ""
var _panel: PanelContainer
var _txt: RichTextLabel
var _waiting := false
var _last: Dictionary = {}
var _future := ""
var _holo: Node3D
var _bars: Array = []


func _build() -> void:
	_rounds = int(p.get("rounds", 3))
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.05
	_panel.anchor_right = 0.42
	_panel.anchor_top = 0.22
	_panel.anchor_bottom = 0.88
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.14, 0.92)
	sb.border_color = Color(0.3, 0.8, 1.0, 0.6)
	sb.set_border_width_all(2)
	for c in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		sb.set("corner_radius_" + c, 12)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	_panel.add_theme_stylebox_override("panel", sb)
	_txt = RichTextLabel.new()
	_txt.bbcode_enabled = true
	_txt.add_theme_font_size_override("normal_font_size", 17)
	_panel.add_child(_txt)
	hud.add_child(_panel)
	# 全息沙盘：at 上方五根光柱
	_holo = Node3D.new()
	add_child(_holo)
	_holo.global_position = at() + Vector3(0, 1.0, 0)
	FX.cyl(_holo, 4.0, 4.0, 0.06, Vector3.ZERO, FX.mat(Color(0.3, 0.8, 1.0), 0.2, 2.0), 32)
	for i in METRICS.size():
		var a := TAU * i / METRICS.size()
		var bar := FX.box(_holo, Vector3(0.6, 1.0, 0.6), Vector3(cos(a) * 2.6, 0.5, sin(a) * 2.6),
			FX.mat(Color.from_hsv(0.5 + i * 0.08, 0.7, 1.0), 0.2, 2.5), false)
		var lb := FX.label(_holo, METRICS[i], Vector3(cos(a) * 2.6, 0.3, sin(a) * 2.6), 40, Color(0.7, 1.2, 1.5))
		lb.no_depth_test = true
		_bars.append({"mesh": bar, "label": lb, "h": 1.0, "want": 1.0})
	var pl := player()
	if pl:
		pl.active = false
	State.server_msg.connect(_on_msg)
	_render()


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "story_ai" or not running:
		return
	match str(m.get("kind", "")):
		"sim":
			_waiting = false
			_last = m
			_future = ""
			var met: Dictionary = m.get("metrics", {})
			for i in METRICS.size():
				_bars[i]["want"] = 0.4 + float(met.get(METRICS[i], 50)) / 100.0 * 6.0
			var sc := int(m.get("score", 0))
			var ok := true
			for k in met:
				if int(met[k]) < int(p.get("target", 0)):
					ok = false
			if ok and sc > _best:
				_best = sc
				_best_lean = str(m.get("lean", ""))
			big("推演完成 · %d 分" % sc, Color(0.6, 0.9, 1.0), 0.8)
			FX.sfx(self, "chime")
			_render()
		"sim_llm":
			_future = str(m.get("future", ""))
			_render()


func _render() -> void:
	var s := "[b]🏛 %s[/b]   推演 %d / %d\n\n" % [str(p.get("title", "城市议会 · 政策推演")), _used, _rounds]
	for i in LABELS.size():
		var bar := "█".repeat(_vals[i] / 10) + "░".repeat(10 - _vals[i] / 10)
		s += "%s %s\n   [color=#5fd0ff]%s[/color] %d\n" % ["▶" if i == _sel else "  ", LABELS[i], bar, _vals[i]]
	s += "\n[color=#8b97a8]↑↓ 选择 · ←→ 调整 · Enter 推演 · F 定稿[/color]\n"
	if _waiting:
		s += "\n[color=#ffd060]深湾正在推演未来……[/color]\n"
	if not _last.is_empty():
		s += "\n[b]📊 推演结果[/b]\n"
		var met: Dictionary = _last.get("metrics", {})
		for k in METRICS:
			var v := int(met.get(k, 0))
			s += "  %s %s %d\n" % [k, "▮".repeat(v / 10), v]
		s += "\n[b]📰 十年后的新闻[/b]\n"
		for n in _last.get("news", []):
			s += "  · %s\n" % str(n)
		if _future != "":
			s += "\n[color=#b8f0ff]🔮 %s[/color]\n" % _future
	s += "\n最高分 %d" % _best
	_txt.text = s


func _key(k: int) -> bool:
	if _waiting:
		return true
	match k:
		KEY_UP, KEY_W:
			_sel = posmod(_sel - 1, LABELS.size())
		KEY_DOWN, KEY_S:
			_sel = posmod(_sel + 1, LABELS.size())
		KEY_LEFT, KEY_A:
			_vals[_sel] = clampi(_vals[_sel] - 10, 0, 100)
		KEY_RIGHT, KEY_D:
			_vals[_sel] = clampi(_vals[_sel] + 10, 0, 100)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if _used >= _rounds:
				_finalize()
				return true
			_used += 1
			_waiting = true
			var pol := {}
			for i in KEYS.size():
				pol[KEYS[i]] = _vals[i]
			TownClient.request("story_sim", {"policy": pol, "chapter": str(p.get("title", ""))})
			var u0 := _used
			get_tree().create_timer(4.0).timeout.connect(func():
				if running and _waiting and _used == u0:
					_waiting = false
					_best = maxi(_best, 50)
					_render())
			if _used >= _rounds:
				say("推演次数用完，按 F 定稿", 3.0)
		KEY_F:
			_finalize()
		_:
			return true
	_render()
	return true


func _finalize() -> void:
	if _best <= 0:
		say("先推演至少一次（Enter）", 2.0)
		return
	var d := FX.read_json(SAVE)
	d[str(p.get("title", "sim"))] = {"score": _best, "lean": _best_lean, "policy": _vals}
	d["lean"] = _best_lean
	FX.write_json(SAVE, d)
	win(_best * 10)


func _tick(delta: float) -> void:
	_holo.rotation.y += delta * 0.3
	for b in _bars:
		b["h"] = lerpf(float(b["h"]), float(b["want"]), clampf(delta * 3.0, 0.0, 1.0))
		var mi: MeshInstance3D = b["mesh"]
		mi.scale.y = float(b["h"])
		mi.position.y = float(b["h"]) / 2.0
		(b["label"] as Label3D).position.y = float(b["h"]) + 0.4


func cleanup() -> void:
	var pl := player()
	if pl:
		pl.active = true
	super.cleanup()
