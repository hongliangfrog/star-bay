extends Control
## 创建主人公（游戏开场）：氛围背景 + 左侧大幅实时头像预览 + 右侧分步表单（身份 / 外观 / 背景）。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const BACKDROP := preload("res://shaders/ui_backdrop.gdshader")

signal created
signal cancelled

const SKINS := ["#f7e0cc", "#f2d2b6", "#ecc9ab", "#dcb28f", "#c99a76", "#8f6547"]
const HAIRS := ["#1b1b1b", "#3a2a20", "#6b3b1f", "#a8683a", "#c9a14a", "#bdbdbd", "#b04a5a"]
const TOPS := ["#4fb3bf", "#e07a5f", "#3d405b", "#81b29a", "#f2cc8f", "#b56576", "#457b9d", "#f4f1ea", "#2b2d42"]
const BOTTOMS := ["#2f3b4a", "#3b3a36", "#4a5a78", "#1e1e24", "#7d93a8", "#6b5a44"]
const STYLES := [["short", "短发"], ["long", "长发"], ["ponytail", "马尾"], ["bun", "丸子头"], ["cap", "帽子"], ["bald", "光头"]]
const ACCS := [["none", "无"], ["glasses", "眼镜"], ["backpack", "背包"], ["cap", "鸭舌帽"]]
const BG_ICONS := {"graduate": "🎓", "returnee": "🏪", "parent": "👨‍👧"}

var look := {"skin": SKINS[1], "hair": HAIRS[0], "top": TOPS[0], "bottom": BOTTOMS[0], "hair_style": "short",
	"shoes": "#f2f2f2", "build": "normal", "height": 1.0, "accessory": "none"}
var bg := "graduate"
var gender := "男"
var _name: LineEdit
var _age: HSlider
var _age_lbl: Label
var _bg_box: VBoxContainer
var _preview: FX.Portrait
var _preview_name: Label
var _preview_sub: Label
var _gender_btns: Array = []
var _style_btns: Dictionary = {}
var _swatch_groups: Dictionary = {}
var _bgs: Array = []
var _start_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bm := ShaderMaterial.new()
	bm.shader = BACKDROP
	bm.set_shader_parameter("blur_bg", 0.55)
	bm.set_shader_parameter("alpha", 0.94)
	back.material = bm
	add_child(back)

	var root := W.hbox(40)
	root.anchor_left = 0.5
	root.anchor_right = 0.5
	root.anchor_top = 0.5
	root.anchor_bottom = 0.5
	root.offset_left = -560
	root.offset_right = 560
	root.offset_top = -360
	root.offset_bottom = 360
	add_child(root)

	# ---- 左：标题 + 预览 ----
	var left := W.vbox(18)
	left.custom_minimum_size = Vector2(380, 0)
	var title := W.vbox(2)
	title.add_child(UITheme.label("STARBAY · 星湾镇", "CapsLabel", 13, Palette.ACCENT))
	title.add_child(UITheme.label("开启你的新生活", "DisplayLabel", 42))
	var sub := UITheme.label("你将以居民身份生活在这里。镇上的每个人都会记住你、议论你，与你成为朋友、对手、恋人或家人。", "DimLabel", 14)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_child(sub)
	left.add_child(title)
	var pc := W.hero_card(24, Palette.ACCENT)
	pc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var pv := W.vbox(12)
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	_preview = FX.Portrait.new(look, 220)
	_preview.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_preview.ring = Palette.ACCENT
	pv.add_child(_preview)
	_preview_name = UITheme.label("", "HeadLabel", 26)
	_preview_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_preview_name)
	_preview_sub = UITheme.label("", "DimLabel")
	_preview_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_preview_sub)
	pc.add_child(pv)
	left.add_child(pc)
	root.add_child(left)

	# ---- 右：表单 ----
	var form_panel := W.modal_panel(24, 24)
	form_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var form := W.vbox(14)
	form_panel.add_child(form)
	root.add_child(form_panel)

	form.add_child(W.section("① 身份", Palette.ACCENT))
	var row := W.hbox(10)
	_name = LineEdit.new()
	_name.placeholder_text = "你的名字"
	_name.text = Settings.player_name if Settings.player_name != "旅人" else "林小舟"
	_name.max_length = 8
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_changed.connect(func(_t): _update_preview())
	row.add_child(_name)
	for g in ["男", "女"]:
		var b := W.toggle(("♂ " if g == "男" else "♀ ") + g, g == gender, _on_gender.bind(g))
		b.custom_minimum_size = Vector2(64, 0)
		_gender_btns.append([b, g])
		row.add_child(b)
	form.add_child(row)
	var ar := W.hbox(12)
	ar.add_child(UITheme.label("年龄", "DimLabel"))
	_age = HSlider.new()
	_age.min_value = 18
	_age.max_value = 60
	_age.value = 26
	_age.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_age.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_age.value_changed.connect(func(_v): _update_preview())
	ar.add_child(_age)
	_age_lbl = UITheme.label("26 岁", "NumLabel")
	_age_lbl.custom_minimum_size = Vector2(52, 0)
	ar.add_child(_age_lbl)
	form.add_child(ar)

	form.add_child(W.section("② 外观", Palette.LOVE))
	form.add_child(_swatches("肤色", SKINS, "skin"))
	form.add_child(_swatches("发色", HAIRS, "hair"))
	form.add_child(_swatches("上衣", TOPS, "top"))
	form.add_child(_swatches("下装", BOTTOMS, "bottom"))
	form.add_child(_options("发型", STYLES, "hair_style"))
	form.add_child(_options("配饰", ACCS, "accessory"))

	form.add_child(W.section("③ 起点", Palette.GOLD))
	_bg_box = W.vbox(8)
	form.add_child(_bg_box)

	var bottom := W.hbox(10)
	bottom.add_child(W.button("先看看小镇（观察者模式）", func(): cancelled.emit(), "TabButton"))
	bottom.add_child(W.spacer())
	_start_btn = W.button("开始生活   →", _create, "AccentButton")
	_start_btn.custom_minimum_size = Vector2(180, 46)
	_start_btn.add_theme_font_size_override("font_size", 16)
	bottom.add_child(_start_btn)
	form.add_child(bottom)

	_update_preview()
	_refresh_selection()
	TownClient.request("get_view", {"system": "player", "name": "player"}, _on_bgs)
	await get_tree().process_frame
	FX.slide_in(left, Vector2(-30, 0), 0.45)
	FX.slide_in(form_panel, Vector2(30, 0), 0.45, 0.08)


func _on_gender(_on: bool, g: String) -> void:
	gender = g
	look["hair_style"] = "short" if g == "男" else "long"
	_refresh_selection()
	_update_preview()


func _swatches(label: String, cols: Array, key: String) -> HBoxContainer:
	var h := W.hbox(8)
	var l := UITheme.label(label, "DimLabel")
	l.custom_minimum_size = Vector2(44, 0)
	h.add_child(l)
	var btns := []
	for c in cols:
		var b := Button.new()
		b.custom_minimum_size = Vector2(30, 30)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.toggle_mode = true
		var col := Color.html(c)
		b.add_theme_stylebox_override("normal", UITheme.outline_box(col, col.lightened(0.25), 15, 0, 0))
		b.add_theme_stylebox_override("hover", UITheme.outline_box(col.lightened(0.1), Color.WHITE, 15, 0, 0))
		var sel := UITheme.outline_box(col, Color.WHITE, 15, 0, 0, 3)
		sel.shadow_color = Color(col, 0.6)
		sel.shadow_size = 8
		b.add_theme_stylebox_override("pressed", sel)
		b.add_theme_stylebox_override("hover_pressed", sel)
		b.pressed.connect(_set_look.bind(key, c))
		FX.hover_scale(b, 1.12)
		btns.append([b, c])
		h.add_child(b)
	_swatch_groups[key] = btns
	return h


func _options(label: String, opts: Array, key: String) -> HBoxContainer:
	var h := W.hbox(4)
	var l := UITheme.label(label, "DimLabel")
	l.custom_minimum_size = Vector2(48, 0)
	h.add_child(l)
	var btns := []
	for s in opts:
		var b := W.toggle(s[1], look.get(key) == s[0], func(_on): _set_look(key, s[0]))
		btns.append([b, s[0]])
		h.add_child(b)
	_style_btns[key] = btns
	return h


func _set_look(key: String, value) -> void:
	look[key] = value
	_refresh_selection()
	_update_preview()


func _refresh_selection() -> void:
	for key in _swatch_groups:
		for pair in _swatch_groups[key]:
			(pair[0] as Button).set_pressed_no_signal(look.get(key) == pair[1])
	for key in _style_btns:
		for pair in _style_btns[key]:
			(pair[0] as Button).set_pressed_no_signal(look.get(key) == pair[1])
	for pair in _gender_btns:
		(pair[0] as Button).set_pressed_no_signal(pair[1] == gender)


func _update_preview() -> void:
	_preview.look = look
	_preview.queue_redraw()
	var nm := _name.text.strip_edges()
	_preview_name.text = nm if nm != "" else "未命名"
	_age_lbl.text = "%d 岁" % int(_age.value)
	var bgn := ""
	for b in _bgs:
		if str(b.get("id")) == bg:
			bgn = str(b.get("name", ""))
	_preview_sub.text = "%s · %d 岁%s" % [gender, int(_age.value), ("  ·  " + bgn) if bgn != "" else ""]


func _on_bgs(m: Dictionary) -> void:
	var d = m.get("data")
	if not (d is Dictionary):
		return
	_bgs = d.get("backgrounds", [])
	W.clear(_bg_box)
	for b in _bgs:
		var id := str(b["id"])
		var btn := Button.new()
		btn.theme_type_variation = "ListButton"
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.button_pressed = id == bg
		btn.custom_minimum_size = Vector2(0, 74)
		btn.set_meta("bg", id)
		btn.pressed.connect(_pick_bg.bind(id))
		var h := W.hbox(14)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 14
		h.offset_right = -14
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := UITheme.label(BG_ICONS.get(id, "✨"), "", 30)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(ic)
		var tv := W.vbox(2)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var nl := UITheme.label(str(b.get("name", "")), "TitleLabel", 15)
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(nl)
		# 1.2 修复：自动换行的 Label 在这里被压成 0 高，描述看不见（试玩截图）；改用 fit_content 的 RichTextLabel
		var dl := W.rich("[color=#%s]%s[/color]" % [Palette.TEXT_MUTED.to_html(false), W.esc(str(b.get("desc", "")))], true, 12)
		dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(dl)
		h.add_child(tv)
		var cv := GridContainer.new()          # 1.2：标签两列排，卡片不至于太高把「开始生活」挤出屏幕
		cv.columns = 2
		cv.add_theme_constant_override("h_separation", 4)
		cv.add_theme_constant_override("v_separation", 3)
		cv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(UITheme.chip("💰 %s" % W.fmt_money(float(b.get("money", 0)) + float(b.get("deposit", 0))), Palette.GOLD))
		if b.get("car"):
			cv.add_child(UITheme.chip("🚗 有车", Palette.ACCENT))
		if b.get("job"):
			cv.add_child(UITheme.chip("💼 有工作", Palette.GOOD))
		if b.get("child"):
			cv.add_child(UITheme.chip("🧒 有孩子", Palette.LOVE))
		for c in cv.get_children():
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 1.2 修复：标签多的起点（单亲家长 4 个）会溢出卡片底部；按标签数给卡片高度
		btn.custom_minimum_size.y = maxf(66.0, ceilf(cv.get_child_count() / 2.0) * 26.0 + 18.0)
		h.add_child(cv)
		btn.add_child(h)
		_bg_box.add_child(btn)
	FX.stagger(_bg_box.get_children(), 0.05)
	_update_preview()


func _pick_bg(id: String) -> void:
	bg = id
	for c in _bg_box.get_children():
		(c as Button).set_pressed_no_signal(str(c.get_meta("bg")) == id)
	_update_preview()


func _create() -> void:
	var nm := _name.text.strip_edges()
	if nm == "":
		nm = "林小舟"
	_start_btn.disabled = true
	Settings.set_value("player_name", nm)
	TownClient.request("player_create", {"name": nm, "gender": gender, "age": int(_age.value), "appearance": look, "background": bg}, func(m):
		if m.get("ok", false):
			State.player_id = str(m.get("id", "player"))
			var tw := create_tween()
			tw.tween_property(self, "modulate:a", 0.0, 0.4)
			tw.tween_callback(func(): created.emit())
		else:
			_start_btn.disabled = false
			State.toast.emit(str(m.get("error", "创建失败")), "error"))
