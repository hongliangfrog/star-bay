extends RefCounted
## 「我的生活」页（v9，暂停菜单内）：心情、技能等级 1~10、好感心形、图鉴（鱼 / 地标 / 美食 / 心动事件）、纪念品。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")


static func render(box: VBoxContainer, d: Dictionary) -> void:
	W.clear(box)
	var mood: Dictionary = d.get("mood", {})
	var head := W.hbox(10)
	head.add_child(UITheme.label("🌈 我的生活", "HeadLabel", 20))
	head.add_child(W.spacer())
	head.add_child(UITheme.label("%s %s · 心情 %d" % [str(mood.get("icon", "")), str(mood.get("level", "")), int(mood.get("score", 0))], "TitleLabel", 15,
		Color.html(str(mood.get("color", "#9fc6e0")))))
	box.add_child(head)
	box.add_child(UITheme.label("🎂 你的生日：%s" % str(d.get("birthday", "")), "DimLabel"))
	# 情绪加成
	var ms: Array = mood.get("moodlets", [])
	if not ms.is_empty():
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		for m in ms:
			var pw := int(m.get("power", 0))
			flow.add_child(UITheme.chip("%s %s %s%d" % [str(m.get("icon", "")), str(m.get("name", "")), "+" if pw > 0 else "", pw], Palette.GOOD if pw > 0 else Palette.BAD))
		box.add_child(flow)
	box.add_child(W.divider())
	# 技能
	box.add_child(UITheme.label("📈 技能（1~10 级）", "TitleLabel", 16))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 20)
	for s in (d.get("skills", []) as Array).slice(0, 12):
		var row := W.hbox(6)
		var n := UITheme.label("%s  Lv.%d" % [str(s.get("name", "")), int(s.get("level", 1))], "", 13)
		n.custom_minimum_size = Vector2(110, 0)
		row.add_child(n)
		var bar := W.need_bar("", float(s.get("progress", 0)) * 100.0, Palette.ACCENT)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bar)
		row.custom_minimum_size = Vector2(300, 0)
		g.add_child(row)
	box.add_child(g)
	box.add_child(W.divider())
	# 好感心形
	box.add_child(UITheme.label("💗 好感（每 10 好感一颗心；2/4/6/8/10 心有专属心动事件）", "TitleLabel", 16))
	for h in d.get("hearts", []):
		var n2 := int(h.get("hearts", 0))
		var r := W.hbox(8)
		var nm := UITheme.label(str(h.get("name", "")), "", 14)
		nm.custom_minimum_size = Vector2(80, 0)
		r.add_child(nm)
		r.add_child(UITheme.label("♥".repeat(n2) + "♡".repeat(10 - n2), "", 14, Palette.LOVE))
		r.add_child(UITheme.label("%s · 生日 %s" % [str(h.get("tag", "")), str(h.get("birthday", ""))], "MutedLabel"))
		box.add_child(r)
	box.add_child(W.divider())
	# 图鉴
	box.add_child(UITheme.label("📔 图鉴", "TitleLabel", 16))
	var col: Dictionary = d.get("collect", {})
	for cat in [["fish", "🐟 鱼类"], ["landmarks", "📸 地标照片"], ["food", "🍜 美食"]]:
		var c: Dictionary = col.get(cat[0], {})
		var got: Array = c.get("got", [])
		var all_: Array = c.get("all", [])
		box.add_child(UITheme.label("%s  %d/%d" % [cat[1], got.size(), all_.size()], "", 14, Palette.GOLD))
		var flow2 := HFlowContainer.new()
		flow2.add_theme_constant_override("h_separation", 6)
		flow2.add_theme_constant_override("v_separation", 6)
		for it in all_:
			var has := got.has(it)
			flow2.add_child(UITheme.chip(str(it) if has else "？？？", Palette.GOOD if has else Palette.TEXT_MUTED))
		box.add_child(flow2)
	var hs: Dictionary = col.get("hearts", {})
	var he: Array = hs.get("got", [])
	box.add_child(UITheme.label("💞 心动事件  %d" % he.size(), "", 14, Palette.LOVE))
	for e in he:
		if e is Dictionary:
			box.add_child(UITheme.label("  · 第 %d 天  %s %d 心「%s」" % [int(e.get("day", 0)), str(e.get("name", "")), int(e.get("hearts", 0)), str(e.get("title", ""))], "", 13))
	var ks: Array = d.get("keepsakes", [])
	if not ks.is_empty():
		box.add_child(UITheme.label("🎁 纪念品", "", 14, Palette.GOLD))
		for k in ks:
			box.add_child(UITheme.label("  · %s（%s 送的）" % [str(k.get("name", "")), str(k.get("from", ""))], "", 13))
