extends VBoxContainer
## 右侧任务追踪器（v16，对标魔兽）：主线 + 支线 + 世界事件，多条目标 + 进度；完成时打勾动画 + 音效。
## 数据：myth_journal（主线 / 师门 / 冒险 / 心结 / 生活）+ saga_state（支线 / 世界事件），每 4 秒或有事件时刷新。

const P := preload("res://scripts/ui/parchment.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var _acc := 99.0
var _last: Dictionary = {}      # key → progress 文本（检测变化 → 闪一下）


func _ready() -> void:
	# v82（D6b，HudZones 方案落地）：本体（根 VBox）由 saga_hub 迁入 HudLayout「TR 右上」区，位置由容器排布；
	#   旧 anchor/offset（§6.2 允许删除，原值，回退时由 saga_hub 重设）：
	#   set_anchors_preset(PRESET_TOP_RIGHT); offset_left=-320; offset_right=-18; offset_top=240
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	State.server_msg.connect(func(m):
		if str(m.get("type", "")) in ["saga_event", "myth_event", "myth_state", "words_moved", "words_solved"]:
			_acc = 99.0)


func _process(delta: float) -> void:
	_acc += delta
	if _acc < 4.0 or not State.ready_world:
		return
	_acc = 0.0
	if not Tuning.feature("adventure"):   # 1.2：冒险线停放时服务器没有 saga 系统，只取任务日志
		TownClient.request("myth_journal", {}, func(j):
			_render(j.get("items", []) if j.get("ok", false) else [], {}))
		return
	TownClient.request("myth_journal", {}, func(j):
		TownClient.request("saga_state", {}, func(s):
			_render(j.get("items", []) if j.get("ok", false) else [], s if s.get("ok", false) else {})))


func _row(key: String, head: String, head_col: Color, lines: Array) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := P.label(head, 14, head_col, 900)
	h.add_theme_constant_override("outline_size", 6)
	h.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	box.add_child(h)
	for ln in lines:
		var done := bool(ln[1])
		var l := P.label(("  ✔ " if done else "  - ") + str(ln[0]), 13, Color("#9fdc8a") if done else Color("#f2eee6"), 500)
		l.add_theme_constant_override("outline_size", 5)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		box.add_child(l)
		var k := key + "|" + str(ln[0]).get_slice("  ", 0)
		var sig := str(ln[0]) + str(done)
		if _last.has(k) and _last[k] != sig:
			l.pivot_offset = Vector2(0, 8)
			l.scale = Vector2.ONE * 1.12
			l.modulate = Color(1.6, 1.5, 1.0)
			var tw := l.create_tween().set_parallel(true)
			tw.tween_property(l, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK)
			tw.tween_property(l, "modulate", Color.WHITE, 0.6)
			if done:
				Juice.play("success", 1.3)
		_last[k] = sig
	add_child(box)


var _sig := ""


func _render(items: Array, s: Dictionary) -> void:
	# v25：内容没变就不重建（原先每 4 秒销毁并新建全部 Label，一次 100~200 ms）
	var sig := str(hash([items, s.get("world"), s.get("side")]))
	if sig == _sig:
		return
	_sig = sig
	for c in get_children():
		c.queue_free()
	var n := 0
	var we: Dictionary = s.get("world", {}) if s.get("world") is Dictionary else {}
	if not we.is_empty() and not bool(we.get("done", false)):
		_row("world", "🌕 " + str(we.get("title", "")), Color.html(str(we.get("color", "#ffd28a"))),
			[["%s  %d/%d" % [str(we.get("desc", "")).substr(0, 16), int(we.get("progress", 0)), int(we.get("goal", 1))], false]])
		n += 1
	for it in items:
		if n >= 5:
			break
		_row(str(it.get("title", "")), "%s · %s" % [str(it.get("cat", "")), str(it.get("title", ""))], Color.html(str(it.get("color", "#f5cf6b"))),
			[[str(it.get("text", "")), false]])
		n += 1
	for q in s.get("side", []):
		if n >= 6 or str(q.get("status", "")) != "active":
			continue
		var lines := []
		for o in q.get("objectives", []):
			if o.get("current", false) or o.get("done", false):
				var t := str(o.get("text", ""))
				if int(o.get("count", 1)) > 1 and not o.get("done", false):
					t += "  %d/%d" % [int(o.get("progress", 0)), int(o.get("count", 1))]
				lines.append([t, bool(o.get("done", false))])
		_row(str(q.get("id", "")), "支线 · " + str(q.get("title", "")), Color("#f7e27a"), lines.slice(maxi(0, lines.size() - 2)))
		n += 1


