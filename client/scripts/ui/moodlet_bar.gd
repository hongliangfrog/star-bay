extends Control
## 情绪加成栏（v9，对标模拟人生）：左下角的心情档位 + 情绪加成图标，悬停显示原因与剩余时间；
## 新加成出现时飘出提示；技能升级 / 生日 / 来信 / 图鉴等 life_event 以 toast 呈现；每日回顾卡片。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")

var sfx: Node
var _box: HBoxContainer
var _mood: Label
var _icons: HBoxContainer
var _recap: PanelContainer
var _recap_box: VBoxContainer
var _poll := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.outline_box(ArtStyle.sw("deep_navy", 0.75), ArtStyle.sw("white", 0.12), 14, 10, 6))
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = 18
	p.offset_top = -160
	p.offset_bottom = -116
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	_box = W.hbox(8)
	_mood = UITheme.label("🙂 平常", "TitleLabel", 14)
	_mood.mouse_filter = Control.MOUSE_FILTER_PASS
	_box.add_child(_mood)
	_icons = W.hbox(4)
	_box.add_child(_icons)
	p.add_child(_box)
	add_child(p)
	# 每日回顾
	_recap = W.modal_panel(22, 24)
	_recap.anchor_left = 0.5
	_recap.anchor_right = 0.5
	_recap.anchor_top = 0.5
	_recap.anchor_bottom = 0.5
	_recap.offset_left = -300
	_recap.offset_right = 300
	_recap.grow_vertical = Control.GROW_DIRECTION_BOTH
	_recap_box = W.vbox(8)
	_recap.add_child(_recap_box)
	_recap.visible = false
	add_child(_recap)
	State.server_msg.connect(_on_msg)


func _process(delta: float) -> void:
	if not visible:
		return
	_poll -= delta
	if _poll <= 0.0:
		_poll = 3.0
		TownClient.request("get_view", {"system": "life", "name": "mood"}, func(m):
			if m.get("data") is Dictionary:
				_render(m["data"]))


var _sig := 0


func _render(d: Dictionary) -> void:
	# v25：内容没变就不重建（剩余时间按 10 分钟取整，避免每次轮询都因为倒计时而重建）
	var ml: Array = []
	for mo in d.get("moodlets", []):
		ml.append([mo.get("name"), mo.get("power"), int(mo.get("left", 0)) / 10])
	var sig := hash([d.get("icon"), d.get("level"), d.get("score"), ml])
	if sig == _sig:
		return
	_sig = sig
	_mood.text = "%s %s" % [str(d.get("icon", "🙂")), str(d.get("level", ""))]
	_mood.add_theme_color_override("font_color", Color.html(str(d.get("color", "#9fc6e0"))))
	_mood.tooltip_text = "心情分 %d（所有情绪加成之和）" % int(d.get("score", 0))
	W.clear(_icons)
	for mo in d.get("moodlets", []):
		var pw := int(mo.get("power", 0))
		var chip := PanelContainer.new()
		var col := Palette.GOOD if pw > 0 else Palette.BAD
		chip.add_theme_stylebox_override("panel", UITheme.outline_box(Color(col, 0.14), Color(col, 0.55), 10, 5, 2))
		var l := UITheme.label(str(mo.get("icon", "")), "", 16)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(l)
		chip.mouse_filter = Control.MOUSE_FILTER_PASS
		var left := int(mo.get("left", 0))
		chip.tooltip_text = "%s  %s%d\n%s\n剩余 %s" % [str(mo.get("name", "")), "+" if pw > 0 else "", pw, str(mo.get("text", "")),
			("%d 小时" % (left / 60)) if left >= 60 else ("%d 分钟" % left)]
		_icons.add_child(chip)


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "life_event":
		return
	match str(m.get("kind", "")):
		"moodlet":
			var pw := int(m.get("power", 0))
			State.toast.emit("%s %s（心情 %s%d）" % [str(m.get("icon", "")), str(m.get("name", "")), "+" if pw > 0 else "", pw], "ok" if pw > 0 else "error")
			_poll = 0.0
		"skill":
			if sfx:
				sfx.play("level")
			State.toast.emit("⬆ " + str(m.get("text", "")), "ok")
		"collect":
			if sfx:
				sfx.play("coin")
			State.toast.emit("📔 " + str(m.get("text", "")), "ok")
		"birthday", "npc_birthday":
			if sfx:
				sfx.play("chime")
			State.toast.emit("🎂 " + str(m.get("text", "")), "ok")
		"letter":
			if sfx:
				sfx.play("notify")
			State.toast.emit("💌 %s%s" % [str(m.get("text", "")), ("，附赠：" + str(m["gift"])) if str(m.get("gift", "")) != "" else ""], "ok")
		"recap":
			_show_recap(m.get("recap", {}))


func _show_recap(r: Dictionary) -> void:
	W.clear(_recap_box)
	_recap_box.add_child(UITheme.label("☀ 昨天的你 · 第 %d 天" % int(r.get("day", 1)), "HeadLabel", 22, Palette.GOLD))
	var s := UITheme.label(str(r.get("summary", "")), "TitleLabel", 16)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_recap_box.add_child(s)
	var mood: Array = r.get("mood", [])
	if mood.size() >= 2:
		var line := "▁▂▃▄▅▆▇█"
		var t := ""
		for v in mood:
			t += line[clampi(int((float(v) + 30.0) / 60.0 * 7.0), 0, 7)]
		_recap_box.add_child(UITheme.label("心情曲线  " + t, "", 14, Palette.ACCENT))
	for it in (r.get("items", []) as Array).slice(0, 8):
		_recap_box.add_child(UITheme.label("· " + str(it), "", 13))
	var ml: Array = r.get("moodlets", [])
	if not ml.is_empty():
		var l := UITheme.label("难忘的感受：" + "、".join(ml), "DimLabel")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_recap_box.add_child(l)
	var fr: Array = r.get("friends", [])
	if not fr.is_empty():
		_recap_box.add_child(UITheme.label("🤝 新朋友：" + "、".join(fr), "", 13, Palette.GOOD))
	_recap_box.add_child(UITheme.label("💰 现有资产 %d 镇币" % int(r.get("money", 0)), "", 13, Palette.GOLD))
	var b := W.button("开始新的一天 ▸", func(): _recap.visible = false, "AccentButton")
	_recap_box.add_child(b)
	_recap.visible = true
	FX.pop_in(_recap, 0.3)
	if sfx:
		sfx.play("chime")


