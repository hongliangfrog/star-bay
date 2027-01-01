extends Control
## 任务交互窗口（v16，对标魔兽的任务窗口 + 宣纸书卷）：
##   offer   ：标题、委托人、描述（第一段目标）、目标列表、奖励、【接受】【婉拒】
##   step    ：对白逐句（点击 / 空格继续），然后显示"任务进度更新"
##   done    ：对白 + 奖励 + 【完成】（朱印"毕"盖下）
##   vendor  ：声望商人（声望等级、灵蕴、商品：品质色、需要等级、价格、【兑换】）
## 打开时暂停玩家移动；Esc 关闭。

const P := preload("res://scripts/ui/parchment.gd")
const Tip := preload("res://scripts/ui/item_tooltip.gd")

signal accepted(id: String)

var _panel: PanelContainer
var _v: VBoxContainer
var _tip: Tip
var _lines: Array = []
var _li := 0
var _after: Callable
var _seal: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", P.box(10, 26))
	_panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_panel.offset_left = 60
	_panel.offset_right = 60 + 460
	_panel.offset_top = -270
	_panel.offset_bottom = 270
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_v = VBoxContainer.new()
	_v.add_theme_constant_override("separation", 10)
	_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_v)
	_panel.add_child(sc)
	add_child(_panel)
	_seal = P.label("毕", 64, P.SEAL, 900)
	_seal.visible = false
	_seal.position = Vector2(400, 380)
	_panel.add_child.call_deferred(_seal)
	_tip = Tip.new()
	add_child(_tip)
	_panel.visible = false


func is_open() -> bool:
	return _panel.visible


func _open() -> void:
	for c in _v.get_children():
		c.queue_free()
	_seal.visible = false
	Juice.pop_in(_panel, 0.94)
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set("active", false)


func close() -> void:
	Juice.pop_out(_panel)
	_tip.hide_tip()
	var p = get_tree().get_first_node_in_group("player")
	if p:
		p.set("active", true)


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo or not _panel.visible:
		return
	if k.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
	elif k.keycode in [KEY_SPACE, KEY_ENTER, KEY_E] and _li < _lines.size():
		_next_line()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------ 公共部件 ----
func _header(title: String, giver: String) -> void:
	_v.add_child(P.title(title, 22))
	if giver != "":
		_v.add_child(P.label("委托人：%s" % giver, 13, P.INK_SOFT))
	_v.add_child(P.rule())


func _objectives(q: Dictionary) -> void:
	_v.add_child(P.label("目标", 15, P.GOLD, 900))
	for o in q.get("objectives", []):
		var done := bool(o.get("done", false))
		var txt := "%s %s" % ["✔" if done else ("▸" if o.get("current", false) else "·"), str(o.get("text", ""))]
		if int(o.get("count", 1)) > 1 and not done:
			txt += "  %d/%d" % [int(o.get("progress", 0)), int(o.get("count", 1))]
		_v.add_child(P.label(txt, 14, Color("#3d6b3a") if done else P.INK))


func _rewards(rw: Dictionary) -> void:
	if rw.is_empty():
		return
	_v.add_child(P.label("奖励", 15, P.GOLD, 900))
	var parts := []
	if rw.has("xp"):
		parts.append("经验 %d" % int(rw["xp"]))
	for f in (rw.get("rep", {}) as Dictionary):
		parts.append("%s声望 %d" % [{"town": "星湾镇民", "realm": "山海界", "sect": "门派"}.get(f, f), int(rw["rep"][f])])
	for a in (rw.get("awaken", {}) as Dictionary):
		parts.append("%s的前世记忆 +%d" % [State.agent_name(a), int(rw["awaken"][a])])
	_v.add_child(P.label("  ·  ".join(parts), 13, P.INK_SOFT))
	if rw.has("item"):
		_v.add_child(P.label("◆ 物品：%s" % str(rw["item"]), 13, Color("#6a3fa0"), 700))


# ------------------------------------------------------------ 接任务 ----
func show_offer(q: Dictionary) -> void:
	_open()
	_header(str(q.get("title", "")), str(q.get("giver_name", "")))
	_v.add_child(P.label(str(q.get("desc", "")), 15, P.INK))
	_objectives(q)
	_rewards(q.get("reward", {}))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.add_child(P.button("接受", func():
		TownClient.request("saga_accept", {"id": q["id"]}, func(m):
			Juice.play("success", 1.1)
			accepted.emit(str(q["id"]))
			if m.get("lines") is Array and not (m["lines"] as Array).is_empty():
				show_lines(str(q.get("title", "")), m["lines"], func(): close())
			else:
				close())))
	h.add_child(P.button("婉拒", close, false))
	_v.add_child(h)


# ------------------------------------------------------------ 对白 ----
func show_lines(title: String, lines: Array, after: Callable = Callable()) -> void:
	_open()
	_header(title, "")
	_lines = lines
	_li = 0
	_after = after
	_next_line()


func _next_line() -> void:
	if _li >= _lines.size():
		if _after.is_valid():
			_after.call()
		return
	var ln: Dictionary = _lines[_li]
	_li += 1
	var who := str(ln.get("who", ""))
	var narr := str(ln.get("role", "")) == "narrator" or who == ""
	var box := VBoxContainer.new()
	if not narr:
		box.add_child(P.label(who, 14, P.SEAL, 900))
	var l := P.label(str(ln.get("text", "")), 16, P.INK_SOFT if narr else P.INK, 300 if narr else 500)
	box.add_child(l)
	_v.add_child(box)
	l.visible_ratio = 0.0
	create_tween().tween_property(l, "visible_ratio", 1.0, clampf(l.text.length() * 0.035, 0.3, 2.2))
	Juice.play("type", 1.2)
	if _li >= _lines.size():
		_v.add_child(P.label("（空格 / 点击继续）", 11, P.PAPER_DARK.darkened(0.4)))


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and _panel.visible and _li <= _lines.size():
		_next_line()


# ------------------------------------------------------------ 完成 ----
func show_done(title: String, lines: Array, rewards: Array) -> void:
	show_lines(title, lines, func():
		_v.add_child(P.rule())
		_v.add_child(P.label("任务完成", 17, P.SEAL, 900))
		for r in rewards:
			_v.add_child(P.label("✦ " + str(r), 14, P.GOLD, 700))
		_v.add_child(P.button("完成", close))
		_stamp())
	if lines.is_empty():
		_next_line()


func _stamp() -> void:
	_seal.visible = true
	_seal.pivot_offset = Vector2(32, 40)
	_seal.scale = Vector2.ONE * 2.6
	_seal.modulate.a = 0.0
	_seal.rotation = -0.3
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_seal, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_seal, "modulate:a", 0.9, 0.12)
	tw.tween_property(_seal, "rotation", -0.12, 0.22)
	Juice.play("chapter")
	Juice.shake(0.06, 0.2)


# ------------------------------------------------------------ 声望商人 ----
func show_vendor(v: Dictionary) -> void:
	_open()
	_header("🏮 " + str(v.get("name", "")), State.agent_name(str(v.get("npc", ""))))
	_v.add_child(P.label("声望：%s（%d）    灵蕴：%d" % [str(v.get("tier", "")), int(v.get("rep", 0)), int(v.get("lingyun", 0))], 14, P.INK_SOFT, 700))
	for s in v.get("stock", []):
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var col := Color.html(str(s.get("color", "#ffffff"))).darkened(0.35)
		var nm := P.label("%s %s" % [P.quality_mark(str(s.get("quality", ""))), str(s.get("name", ""))], 15, col, 900)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.mouse_filter = Control.MOUSE_FILTER_PASS
		nm.mouse_entered.connect(func(): _tip.show_for(s, {}, get_viewport().get_mouse_position()))
		nm.mouse_exited.connect(func(): _tip.hide_tip())
		h.add_child(nm)
		if s.get("owned", false):
			h.add_child(P.label("已拥有", 13, Color("#3d6b3a"), 700))
		elif not s.get("unlocked", false):
			h.add_child(P.label("需要%s" % str(s.get("tier", "")), 13, P.SEAL, 700))
		else:
			h.add_child(P.button("%d 灵蕴" % int(s.get("cost", 0)), func():
				TownClient.request("saga_buy", {"vendor": v["id"], "item": s["id"]}, func(m):
					if m.get("ok", false):
						Juice.play("coin")
						show_vendor(m)
					else:
						State.toast.emit(str(m.get("error", "")), "error"))))
		_v.add_child(h)
	_v.add_child(P.button("离开", close, false))
