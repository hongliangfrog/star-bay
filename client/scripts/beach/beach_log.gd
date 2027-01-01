extends CanvasLayer
## v28 海滨图鉴：见过 / 钓到 / 挖到 / 经历过的东西自动登记（首次发现时弹提示，稀有项金色）。
## 海滨范围内按 B 打开 / 关闭面板。存到 user://beach_log.json（纯本地收藏，不影响经济）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const PATH := "user://beach_log.json"
# 已知条目总数（用于"已收集 x / y"；新条目也会自动计入）
const KNOWN := 42

var beach: Node3D
var entries: Dictionary = {}       # id -> {title, rare, t}
var _panel: PanelContainer
var _list: RichTextLabel
var _title: Label


func setup(b: Node3D) -> void:
	beach = b
	layer = 7
	_load()
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.62
	_panel.anchor_right = 0.97
	_panel.anchor_top = 0.12
	_panel.anchor_bottom = 0.82
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.12, 0.18, 0.88)
	sb.corner_radius_top_left = 14
	sb.corner_radius_top_right = 14
	sb.corner_radius_bottom_left = 14
	sb.corner_radius_bottom_right = 14
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	_panel.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	_panel.add_child(vb)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	vb.add_child(_title)
	_list = RichTextLabel.new()
	_list.bbcode_enabled = true
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.add_theme_font_size_override("normal_font_size", 16)
	vb.add_child(_list)
	var tip := Label.new()
	tip.text = "B 关闭 · 钓鱼 F（码头尽头 / 船上）· 浮潜 G（珊瑚礁浮标区）"
	tip.add_theme_font_size_override("font_size", 13)
	tip.modulate = Color(1, 1, 1, 0.6)
	vb.add_child(tip)
	add_child(_panel)
	_panel.visible = false


func add(id: String, title: String, rare := false) -> void:
	if entries.has(id):
		return
	entries[id] = {"title": title, "rare": rare, "t": State.game_t}
	_save()
	State.toast.emit("📖 海滨图鉴 +1：%s%s（%d / %d）" % [title, "  ★稀有" if rare else "", entries.size(), maxi(KNOWN, entries.size())], "ok" if rare else "info")
	if rare:
		Juice.play("chime")
	if _panel.visible:
		_refresh()


func toggle() -> void:
	_panel.visible = not _panel.visible
	if _panel.visible:
		_refresh()


func _refresh() -> void:
	_title.text = "📖 星湾海岸图鉴  %d / %d" % [entries.size(), maxi(KNOWN, entries.size())]
	var groups := {"🐟 鱼获": [], "🐠 海洋生物": [], "✨ 收藏": [], "🌅 经历": []}
	for id in entries:
		var e: Dictionary = entries[id]
		var g := "🌅 经历"
		if str(id).begins_with("fish_"):
			g = "🐟 鱼获"
		elif str(id).begins_with("reef_") or str(id) in ["octopus", "seal", "flyfish", "pelican", "breach"]:
			g = "🐠 海洋生物"
		elif str(id).begins_with("dig_") or str(id).begins_with("treasure_") or str(id) == "bottle":
			g = "✨ 收藏"
		(groups[g] as Array).append(e)
	var s := ""
	for g in groups:
		var arr: Array = groups[g]
		s += "[b]%s[/b]  (%d)\n" % [g, arr.size()]
		if arr.is_empty():
			s += "  [color=#7a8a99]还没有发现……[/color]\n"
		for e in arr:
			s += "  %s%s\n" % [("[color=#ffd166]" + str(e["title"]) + " ★[/color]") if bool(e["rare"]) else str(e["title"]), ""]
		s += "\n"
	_list.text = s


func _save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(entries))


func _load() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var j = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if j is Dictionary:
		entries = j
