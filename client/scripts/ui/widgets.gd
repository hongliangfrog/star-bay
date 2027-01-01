extends RefCounted
## 常用 UI 构件工厂。所有面板都通过这里创建控件，因此视觉升级在这里统一生效。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const FX := preload("res://scripts/ui/fx.gd")


static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## HUD 玻璃面板（高画质下为实时模糊的磨砂玻璃）
static func glass_panel(pad: int = 14, radius: int = 18, alpha: float = -1.0) -> PanelContainer:
	var p := PanelContainer.new()
	if alpha >= 0 and alpha < 0.5:
		var bg := Palette.BG
		bg.a = alpha
		p.add_theme_stylebox_override("panel", UITheme.panel_box(bg, radius, Palette.BORDER, pad))
	else:
		UITheme.make_glass(p, radius, pad)
	return p


## 实色模态面板（全屏面板、对话框）
static func modal_panel(pad: int = 18, radius: int = 22) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UITheme.panel_box(Palette.BG0, radius, Palette.BORDER_HI, pad)
	sb.shadow_size = 40
	sb.shadow_color = ArtStyle.sw("black", 0.55)
	sb.shadow_offset = Vector2(0, 14)
	p.add_theme_stylebox_override("panel", sb)
	return p


static func card(pad: int = 12, accent: Color = Color(0, 0, 0, 0)) -> PanelContainer:
	var p := PanelContainer.new()
	var sb: StyleBoxFlat
	if accent.a > 0:
		sb = UITheme.accent_box(Palette.BG2, accent, 12, pad, pad)
	else:
		sb = UITheme.outline_box(Palette.BG2, ArtStyle.sw("white", 0.055), 12, pad, pad)
	p.add_theme_stylebox_override("panel", sb)
	return p


## 高亮卡片（渐变描边感：上亮下暗）
static func hero_card(pad: int = 16, color: Color = Palette.ACCENT) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UITheme.outline_box(Color(color, 0.08), Color(color, 0.35), 16, pad, pad)
	sb.shadow_color = Color(color, 0.12)
	sb.shadow_size = 16
	p.add_theme_stylebox_override("panel", sb)
	return p


static func button(text: String, cb: Callable = Callable(), variation: String = "", tooltip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	# v82（§6.3-2）：长文字省略号 + tooltip 补全文（未显式传 tooltip 时用按钮文字作 tooltip）
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# 1.2 修复：带省略号的按钮最小宽度不含文字，放进横排会被压成没有字的细条（试玩截图：对话面板「深聊」、
	# 建角发型 / 配饰）。短文字（≤ 12 字）按文字宽度给最小宽度；长文字仍然允许省略。
	if text.length() <= 12 and text.strip_edges() != "":
		b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 30)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if variation != "":
		b.theme_type_variation = variation
	if tooltip != "":
		b.tooltip_text = tooltip
	else:
		b.tooltip_text = text
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


static func icon_button(icon: String, cb: Callable, tooltip: String = "", size: int = 38) -> Button:
	var b := button(icon, cb, "IconButton", tooltip)
	b.custom_minimum_size = Vector2(size, size)
	b.add_theme_font_size_override("font_size", int(size * 0.46))
	FX.hover_scale(b, 1.08)
	return b


static func toggle(text: String, pressed: bool, cb: Callable) -> Button:
	var b := button(text, Callable(), "TabButton")
	b.toggle_mode = true
	b.button_pressed = pressed
	b.toggled.connect(cb)
	return b


static func scroll(child: Control, horizontal := false) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.follow_focus = true
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s


static func rich(bbcode: String = "", fit := true, size: int = 14) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = fit
	r.scroll_active = not fit
	r.selection_enabled = true
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	r.add_theme_font_size_override("italics_font_size", size)
	r.text = bbcode
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


## 居民头像：有外观数据时绘制程序化半身像，否则为字母圆
static func avatar(who: String, color: Color, size: int = 36, look: Dictionary = {}) -> Control:
	var lk := look
	if lk.is_empty():
		lk = {"top": "#" + color.to_html(false), "skin": "#f2d2b6", "hair": "#2b1d16"}
	var p := FX.Portrait.new(lk, size, who)
	p.tooltip_text = who
	return p


static func portrait_for(aid: String, size: int = 40) -> FX.Portrait:
	var look: Dictionary = State.appearance.get(aid, {})
	var p := FX.Portrait.new(look, size, State.agent_name(aid))
	var a: Dictionary = State.agents.get(aid, {})
	p.badge = Palette.emotion_icon(str(a.get("emotion", ""))) if not a.is_empty() else ""
	return p


static func stat_row(label: String, value: String, color: Color = Palette.TEXT) -> HBoxContainer:
	var h := hbox(6)
	var a := UITheme.label(label, "DimLabel")
	a.add_theme_font_size_override("font_size", 13)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a.clip_text = true
	a.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(a)
	var b := UITheme.label(value, "NumLabel", 13, color)
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(b)
	return h


## 需求 / 数值条：标签 + 平滑动画进度条 + 数值。结构保持 [Label, Bar, Label]，便于外部更新。
static func need_bar(label: String, value: float, color: Color = Color(0, 0, 0, 0)) -> HBoxContainer:
	var h := hbox(10)
	var l := UITheme.label(label, "DimLabel")
	l.add_theme_font_size_override("font_size", 12)
	l.custom_minimum_size = Vector2(48, 0)
	h.add_child(l)
	var c := color if color.a > 0 else Palette.level_color(value)
	var p := FX.SmoothBar.new(value, c, 7.0)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.custom_minimum_size = Vector2(40, 10)
	h.add_child(p)
	var v := UITheme.label("%d" % int(value), "NumLabel", 12, Palette.TEXT_DIM)
	v.custom_minimum_size = Vector2(28, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(v)
	return h


static func set_need_bar(bar: HBoxContainer, value: float, color: Color = Color(0, 0, 0, 0)) -> void:
	var p = bar.get_child(1)
	if p is FX.SmoothBar:
		p.set_value(value, color if color.a > 0 else Palette.level_color(value))
	(bar.get_child(2) as Label).text = "%d" % int(value)


static func section(title: String, color: Color = Palette.ACCENT, right: String = "") -> Control:
	return FX.SectionHeader.new(title, color, right)


static func kpi(title: String, value: String, color: Color = Palette.TEXT, sub: String = "", icon: String = "") -> PanelContainer:
	var c := card(14)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := vbox(2)
	var th := hbox(6)
	if icon != "":
		th.add_child(UITheme.label(icon, "", 13))
	th.add_child(UITheme.label(title, "CapsLabel"))
	v.add_child(th)
	var val := UITheme.label(value, "HeadLabel", 24, color)
	v.add_child(val)
	if sub != "":
		v.add_child(UITheme.label(sub, "MutedLabel"))
	c.add_child(v)
	return c


static func key_hint(key: String, text: String) -> HBoxContainer:
	var h := hbox(6)
	var k := PanelContainer.new()
	var sb := UITheme.outline_box(ArtStyle.sw("white", 0.08), ArtStyle.sw("white", 0.22), 6, 7, 1)
	sb.border_width_bottom = 2
	k.add_theme_stylebox_override("panel", sb)
	var kl := UITheme.label(key, "", 11, Palette.TEXT)
	kl.add_theme_font_override("font", UITheme.font(700))
	k.add_child(kl)
	h.add_child(k)
	h.add_child(UITheme.label(text, "DimLabel"))
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


static func divider() -> HSeparator:
	return HSeparator.new()


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()


static func esc(s: String) -> String:
	return s.replace("[", "[lb]")


static func fmt_money(v: float) -> String:
	var neg := v < 0
	var s := str(int(absf(v)))
	var out := ""
	var i := s.length()
	while i > 3:
		out = "," + s.substr(i - 3, 3) + out
		i -= 3
	out = s.substr(0, i) + out
	return ("-" if neg else "") + out
