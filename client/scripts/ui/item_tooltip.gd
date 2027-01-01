extends PanelContainer
## 物品提示框（v16，对标魔兽）：品质色名字 + 符号、部位、属性、与已装备对比（绿 ↑ / 红 ↓）、斜体描述。
## 用法：ItemTooltip.show_for(item, equipped_item_or_empty, screen_pos)；hide_tip()

const P := preload("res://scripts/ui/parchment.gd")

const SLOT_NAMES := {"staff": "武器 · 棍", "charm": "护符", "gourd": "葫芦"}

var _v: VBoxContainer


func _ready() -> void:
	add_theme_stylebox_override("panel", P.dark_box(8, 12))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 50
	custom_minimum_size = Vector2(260, 0)
	_v = VBoxContainer.new()
	_v.add_theme_constant_override("separation", 3)
	add_child(_v)
	visible = false


func show_for(it: Dictionary, cur: Dictionary, at: Vector2) -> void:
	for c in _v.get_children():
		c.queue_free()
	var col := Color.html(str(it.get("color", "#ffffff")))
	var item_name := str(it.get("name", ""))
	var mark := P.quality_mark(str(it.get("quality", "")))
	_v.add_child(P.label(("%s %s" % [mark, item_name]).strip_edges(), 17, col, 900))
	var qn := str(it.get("q_name", ""))
	_v.add_child(P.label("%s%s" % [(qn + "  ") if qn != "" else "", SLOT_NAMES.get(str(it.get("slot", "")), str(it.get("slot", "")))], 12, Color("#c9b99a")))
	var st: Dictionary = it.get("stats", {})
	var cs: Dictionary = cur.get("stats", {}) if not cur.is_empty() else {}
	var keys := st.keys()
	for k in cs.keys():
		if not keys.has(k):
			keys.append(k)
	for k in keys:
		var v := float(st.get(k, 0.0))
		var line := "%s %s" % [P.fmt_stat(str(k), v), P.stat_name(str(k))]
		var c := Color("#ffffff") if v != 0.0 else Color("#8a8a8a")
		var l := P.label(line, 14, c)
		if not cur.is_empty() and cur.get("id") != it.get("id"):
			var d := v - float(cs.get(k, 0.0))
			if absf(d) > 0.0001:
				var arrow := "  ↑ %s" % P.fmt_stat(str(k), d) if d > 0 else "  ↓ %s" % P.fmt_stat(str(k), d)
				var h := HBoxContainer.new()
				h.add_child(l)
				h.add_child(P.label(arrow, 13, Color("#3fdc6a") if d > 0 else Color("#ff5a4a"), 700))
				_v.add_child(h)
				continue
		_v.add_child(l)
	if not cur.is_empty() and cur.get("id") != it.get("id"):
		_v.add_child(P.label("当前装备：%s" % str(cur.get("name", "")), 11, Color("#9a8f7a")))
	elif not cur.is_empty():
		_v.add_child(P.label("已装备", 11, Color("#3fdc6a"), 700))
	var desc := str(it.get("desc", ""))
	if desc != "":
		var dl := P.label("「%s」" % desc, 12, Color("#e0c88a"))
		dl.add_theme_font_override("font", preload("res://scripts/ui/ui_theme.gd").font(300))
		_v.add_child(dl)
	visible = true
	reset_size()
	await get_tree().process_frame
	var vp := get_viewport_rect().size
	position = Vector2(clampf(at.x + 18, 0, vp.x - size.x - 8), clampf(at.y + 12, 0, vp.y - size.y - 8))


func hide_tip() -> void:
	visible = false
