extends PanelContainer
## 任务日志（v14，对标《魔兽世界》，按 L 打开）：
##   左侧分类（全部 / 主线 / 师门 / 冒险 / 心结 / 生活），右侧条目卡片（彩色分类角标 + 标题 + 目标）
##   顶部：称号、灵蕴、三方声望（星湾镇民 / 山海界 / 门派）+ 各居民前世觉醒度
## 数据：myth_journal + myth_state

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")
const W := preload("res://scripts/ui/widgets.gd")

const CATS := ["全部", "主线", "师门", "冒险", "心结", "生活"]

var _cat := "全部"
var _list: VBoxContainer
var _head: RichTextLabel
var _tabs: HBoxContainer
var _items: Array = []


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("deep_navy", 0.94), 18, ArtStyle.sw("gold", 0.4), 18))
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -440
	offset_right = 440
	offset_top = -300
	offset_bottom = 300
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	var top := HBoxContainer.new()
	var t := Label.new()
	t.text = "📜 任务日志"
	t.add_theme_font_override("font", UITheme.font(900))
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", ArtStyle.sw("gold"))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	var close := Button.new()
	close.text = "✕ 关闭（L）"
	close.pressed.connect(func(): visible = false)
	top.add_child(close)
	v.add_child(top)
	_head = RichTextLabel.new()
	_head.bbcode_enabled = true
	_head.fit_content = true
	_head.add_theme_font_size_override("normal_font_size", 13)
	v.add_child(_head)
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 6)
	for c in CATS:
		var b := Button.new()
		b.text = c
		b.toggle_mode = true
		b.button_pressed = c == _cat
		b.pressed.connect(func():
			_cat = c
			for x in _tabs.get_children():
				x.button_pressed = x.text == c
			_render())
		_tabs.add_child(b)
	v.add_child(_tabs)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	sc.add_child(_list)
	v.add_child(sc)
	add_child(v)
	visible = false


func toggle() -> void:
	if visible:
		Juice.pop_out(self)
		return
	Juice.pop_in(self)
	refresh()


func refresh() -> void:
	TownClient.request("myth_journal", {}, func(m):
		if m.get("ok", false):
			_items = m.get("items", [])
			_render())
	TownClient.request("myth_state", {}, func(m):
		if m.get("ok", false):
			_render_head(m))


func _render_head(s: Dictionary) -> void:
	var rep: Dictionary = s.get("rep", {})
	var names := {"town": "星湾镇民", "realm": "山海界", "sect": str(s.get("sect_name", "")) if s.get("sect_name", "") != "" else "门派"}
	var parts := []
	for k in ["town", "realm", "sect"]:
		if rep.has(k):
			parts.append("%s [color=#f5cf6b]%s[/color]（%d）" % [names[k], str(rep[k].get("tier", "")), int(rep[k].get("value", 0))])
	var aw := []
	for aid in s.get("awaken", {}):
		aw.append("%s %d%%" % [State.agent_name(aid), int(s["awaken"][aid])])
	_head.text = ("称号：[color=#f5cf6b][b]%s[/b][/color]    灵蕴：[color=#9fd8ff]%d[/color]\n声望：%s" % [
		str(s.get("title", "")) if str(s.get("title", "")) != "" else "—", int(s.get("lingyun", 0)), "　".join(parts)]) \
		+ ("\n前世觉醒：" + "　".join(aw) if not aw.is_empty() else "")


func _render() -> void:
	for c in _list.get_children():
		c.queue_free()
	var shown := 0
	for it in _items:
		if _cat != "全部" and str(it.get("cat", "")) != _cat:
			continue
		shown += 1
		var card := PanelContainer.new()
		var col := Color.html(str(it.get("color", "#ffffff")))
		card.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("black", 0.35), 12, Color(col, 0.5), 12))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		var tag := Label.new()
		tag.text = str(it.get("cat", ""))
		tag.add_theme_font_override("font", UITheme.font(900))
		tag.add_theme_color_override("font_color", col)
		tag.custom_minimum_size = Vector2(44, 0)
		h.add_child(tag)
		var vv := VBoxContainer.new()
		vv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tl := Label.new()
		tl.text = str(it.get("title", ""))
		tl.add_theme_font_override("font", UITheme.font(700))
		tl.add_theme_font_size_override("font_size", 16)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vv.add_child(tl)
		var dl := Label.new()
		dl.text = str(it.get("text", ""))
		dl.add_theme_color_override("font_color", ArtStyle.sw("silver"))
		dl.add_theme_font_size_override("font_size", 13)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vv.add_child(dl)
		h.add_child(vv)
		card.add_child(h)
		_list.add_child(card)
	if shown == 0:
		var e := Label.new()
		e.text = "这一栏暂时没有任务。"
		e.add_theme_color_override("font_color", ArtStyle.sw("slate"))
		_list.add_child(e)
