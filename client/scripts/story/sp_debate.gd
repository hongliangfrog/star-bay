extends "res://scripts/story/set_piece.gd"
## v57 辩论 / 谈判关卡：对手连续抛出论点，每回合 3 个回应选项（1/2/3 选择），限时 12 秒。
## 选项质量：3 = 击中要害（引用证据 / 共情）、2 = 合理、1 = 情绪化、0 = 离题。
## "说服力"条随选择升降；对手"动摇"条满即胜利。回合结束后请求服务器 story_debate 给出评委点评（大模型可选）。
## 参数：opponent  topic  rounds: [{say, opts: [[text, quality], ...]}]  s/a/b
## 选"证据"类选项需要此前收集的线索（flag）：opts 第三项为所需 flag，无该 flag 时显示为 🔒 并不可选。

var _rounds: Array = []
var _ri := 0
var _persuade := 50.0
var _shake := 0.0
var _q: Array = []
var _picked: Array = []
var _timer := 0.0
var _panel: PanelContainer
var _txt: RichTextLabel
var _waiting := false
var _judge := ""


func _build() -> void:
	_rounds = p.get("rounds", [])
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.18
	_panel.anchor_right = 0.82
	_panel.anchor_top = 0.55
	_panel.anchor_bottom = 0.94
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.07, 0.1, 0.94)
	sb.border_color = Color(1.0, 0.75, 0.35, 0.5)
	sb.set_border_width_all(2)
	for c in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		sb.set("corner_radius_" + c, 12)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	_panel.add_theme_stylebox_override("panel", sb)
	_txt = RichTextLabel.new()
	_txt.bbcode_enabled = true
	_txt.add_theme_font_size_override("normal_font_size", 18)
	_panel.add_child(_txt)
	hud.add_child(_panel)
	var pl := player()
	if pl:
		pl.active = false
	State.server_msg.connect(_on_msg)
	_timer = 12.0
	_render()


func _flags() -> Dictionary:
	var sd = main.get_node_or_null("StoryDirector")
	return sd.flags() if sd else {}


func _opt_locked(o: Array) -> bool:
	return o.size() > 2 and str(o[2]) != "" and not bool(_flags().get(str(o[2]), false))


func _render() -> void:
	if _ri >= _rounds.size():
		return
	var r: Dictionary = _rounds[_ri]
	var s := "[b]⚖ %s[/b]   回合 %d / %d   ⏱ %d\n" % [str(p.get("topic", "辩论")), _ri + 1, _rounds.size(), int(ceil(_timer))]
	s += "说服力 [color=#7be495]%s[/color]%s  对手动摇 [color=#ffb454]%s[/color]%s\n\n" % [
		"█".repeat(int(_persuade / 10)), "░".repeat(10 - int(_persuade / 10)), "█".repeat(int(_shake / 10)), "░".repeat(10 - int(_shake / 10))]
	s += "[color=#ff9a8a]%s：[/color]「%s」\n\n" % [str(p.get("opponent", "对手")), str(r.get("say", ""))]
	var opts: Array = r.get("opts", [])
	for i in opts.size():
		var o: Array = opts[i]
		if _opt_locked(o):
			s += "  %d. [color=#666]🔒 （需要线索）%s[/color]\n" % [i + 1, str(o[0]).substr(0, 6) + "……"]
		else:
			s += "  %d. %s\n" % [i + 1, str(o[0])]
	if _judge != "":
		s += "\n[color=#b8c8ff]🎙 %s[/color]" % _judge
	_txt.text = s


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "story_ai":
		return
	if str(m.get("kind", "")) == "debate_llm":
		State.toast.emit("🎙 主持人：%s" % str(m.get("comment", "")), "info")


func _choose(i: int) -> void:
	var r: Dictionary = _rounds[_ri]
	var opts: Array = r.get("opts", [])
	if i >= opts.size():
		return
	var o: Array = opts[i]
	if _opt_locked(o):
		FX.sfx(self, "error")
		return
	var q := int(o[1])
	_q.append(q)
	_picked.append(str(o[0]))
	var d: float = [-18.0, -6.0, 8.0, 18.0][clampi(q, 0, 3)]
	_persuade = clampf(_persuade + d, 0.0, 100.0)
	_shake = clampf(_shake + maxf(0.0, d) * 1.6 + (10.0 if q == 3 else 0.0), 0.0, 100.0)
	if q == 3:
		big("一针见血！", Color(1.0, 0.85, 0.35), 0.6)
		shake(0.25, 0.25)
		FX.sfx(self, "win")
	elif q == 0:
		big("跑题了……", Color(1, 0.5, 0.4), 0.5)
		FX.sfx(self, "error")
	else:
		FX.sfx(self, "click")
	_judge = str(o[3]) if o.size() > 3 else ""
	_ri += 1
	_timer = 12.0
	if _persuade <= 0.0:
		fail("你被驳倒了……")
		return
	if _shake >= 100.0 or _ri >= _rounds.size():
		_end()
		return
	_render()


func _end() -> void:
	TownClient.request("story_debate", {"topic": str(p.get("topic", "")), "args": _picked, "quality": _q})
	var avg := 0.0
	for q in _q:
		avg += float(q)
	avg /= maxf(1.0, _q.size())
	if _shake >= 100.0 or avg >= 2.0:
		win(int(_persuade * 6.0 + _shake * 4.0))
	else:
		fail("没能说服对方……")


func _key(k: int) -> bool:
	if k >= KEY_1 and k <= KEY_3:
		_choose(k - KEY_1)
	return true


func _tick(delta: float) -> void:
	if _ri >= _rounds.size():
		return
	_timer -= delta
	if _timer <= 0.0:
		# 超时 = 沉默（质量 1）
		_q.append(1)
		_persuade = clampf(_persuade - 8.0, 0.0, 100.0)
		say("你沉默了……", 1.5)
		_ri += 1
		_timer = 12.0
		if _ri >= _rounds.size():
			_end()
			return
	_render()


func cleanup() -> void:
	var pl := player()
	if pl:
		pl.active = true
	super.cleanup()
