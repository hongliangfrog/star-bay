extends RefCounted
## 全局 Theme（代码构建）：磨砂玻璃面板、分级字体（Light/Regular/Medium/Bold/Black）、彩色 emoji 回退、
## 统一的按钮 / 输入框 / 滑条 / 进度条 / 滚动条 / 下拉 / 提示样式。

const Palette := preload("res://scripts/core/palette.gd")
const GLASS_SHADER := preload("res://shaders/ui_glass.gdshader")

static var _theme: Theme
static var _fonts: Dictionary = {}
static var _emoji: Font
static var _glass_cache: Dictionary = {}

const FAMILIES := ["Noto Sans CJK SC", "Noto Sans SC", "Source Han Sans SC", "WenQuanYi Micro Hei", "Microsoft YaHei", "PingFang SC", "sans-serif"]

## v82 设计令牌（设计 §6.1）：所有 UI 统一引用，字号 / 间距 / 圆角 / 屏幕安全边距
const FS := {"xs": 12, "sm": 14, "md": 16, "lg": 20, "xl": 28}        # 字号
const SP := {"xs": 4, "sm": 8, "md": 12, "lg": 16, "xl": 24}          # 间距
const RADIUS := {"sm": 8, "md": 12, "lg": 16}                        # 圆角
const SAFE := 18                                                     # 屏幕安全边距


# ================================================================ 字体 ====
static func font(weight: int = 400) -> Font:
	if not _fonts.has(weight):
		_fonts[weight] = _make_font(weight)
	return _fonts[weight]


static func font_bold() -> Font:
	return font(700)


static func font_medium() -> Font:
	return font(500)


static func font_light() -> Font:
	return font(300)


static func font_black() -> Font:
	return font(900)


## v11：有性格的标题字体（站酷快乐体，OFL）；没有下载时回落到 Black 字重
static var _title_font: Font


static func font_title() -> Font:
	if _title_font == null:
		var p := "res://assets/fonts/ZCOOLKuaiLe-Regular.ttf"
		if ResourceLoader.exists(p):
			var f: Font = load(p)
			f.fallbacks = [font(700), emoji_font()]
			_title_font = f
		else:
			_title_font = font(900)
	return _title_font


## v11：线性图标（Phosphor，MIT）：res://assets/icons/<name>.svg；缺失时返回 null（调用方继续用 emoji）
static var _icons: Dictionary = {}


static func icon(name: String) -> Texture2D:
	if not _icons.has(name):
		var p := "res://assets/icons/%s.svg" % name
		_icons[name] = load(p) if ResourceLoader.exists(p) else null
	return _icons[name]


static func emoji_font() -> Font:
	if _emoji == null:
		var e := SystemFont.new()
		e.font_names = PackedStringArray(["Noto Color Emoji", "Apple Color Emoji", "Segoe UI Emoji", "Twemoji"])
		e.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_emoji = e
	return _emoji


static func _make_font(weight: int) -> Font:
	var files := {300: "Light", 400: "Regular", 500: "Medium", 700: "Bold", 900: "Black"}
	var bundled := "res://assets/fonts/NotoSansSC-%s.otf" % files.get(weight, "Regular")
	var f: Font = null
	if ResourceLoader.exists(bundled):
		f = load(bundled)
	if f == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(FAMILIES)
		sf.font_weight = weight
		sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		sf.hinting = TextServer.HINTING_LIGHT
		sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		sf.allow_system_fallback = true
		sf.oversampling = 1.0
		f = sf
	# 彩色 emoji 回退（图标一律彩色显示）
	f.fallbacks = [emoji_font()]
	return f


# ================================================================ 样式盒 ====
static func panel_box(bg: Color = Palette.BG, radius: int = 16, border: Color = Palette.BORDER, pad: int = 12, shadow := true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 10
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	if shadow:
		sb.shadow_color = Color(0, 0, 0, 0.38)
		sb.shadow_size = 18
		sb.shadow_offset = Vector2(0, 6)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.8
	return sb


static func flat_box(bg: Color, radius: int = 10, pad_h: int = 12, pad_v: int = 7) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 8
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb


static func outline_box(bg: Color, border: Color, radius: int = 10, pad_h: int = 12, pad_v: int = 7, width: int = 1) -> StyleBoxFlat:
	var sb := flat_box(bg, radius, pad_h, pad_v)
	sb.border_color = border
	sb.set_border_width_all(width)
	return sb


## 带左侧色条的卡片（事件行、通知）
static func accent_box(bg: Color, accent: Color, radius: int = 10, pad_h: int = 12, pad_v: int = 8) -> StyleBoxFlat:
	var sb := flat_box(bg, radius, pad_h + 3, pad_v)
	sb.border_color = accent
	sb.border_width_left = 3
	return sb


## 下划线式（标签页选中）
static func underline_box(color: Color, pad_h: int = 12, pad_v: int = 8) -> StyleBoxFlat:
	var sb := flat_box(Color(color, 0.10), 8, pad_h, pad_v)
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	sb.border_color = color
	sb.border_width_bottom = 2
	return sb


# ================================================================ 磨砂玻璃 ====
## 把一个面板变成实时模糊背景的磨砂玻璃（高画质时启用；低画质或关闭时退化为半透明面板）。
static func make_glass(p: Control, radius: int = 18, pad: int = 14, tint: float = 0.66) -> void:
	var on := Settings.glass_blur and Settings.quality >= 1
	if not on:
		p.add_theme_stylebox_override("panel", panel_box(Palette.BG, radius, Palette.BORDER, pad))
		p.material = null
		return
	var body_a := 0.62
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, body_a)
	sb.border_color = Color(1, 1, 1, 1)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 10
	sb.anti_aliasing = true
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		sb.set_content_margin(side, pad)
	p.add_theme_stylebox_override("panel", sb)
	var key := "%d" % int(tint * 100)
	var m: ShaderMaterial
	if _glass_cache.has(key):
		m = _glass_cache[key].duplicate()
	else:
		m = ShaderMaterial.new()
		m.shader = GLASS_SHADER
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("body_alpha", body_a)
		_glass_cache[key] = m
		m = m.duplicate()
	p.material = m
	# 子节点不继承玻璃材质
	p.use_parent_material = false
	if not p.resized.is_connected(_on_glass_resized.bind(p)):
		p.resized.connect(_on_glass_resized.bind(p))
	_on_glass_resized(p)
	# 阴影另起一层（shader 面板不能自带阴影）
	if not p.has_node("__shadow"):
		var sh := Panel.new()
		sh.name = "__shadow"
		sh.show_behind_parent = true
		sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sh.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var ss := StyleBoxFlat.new()
		ss.bg_color = Color(0, 0, 0, 0)
		ss.set_corner_radius_all(radius)
		ss.shadow_color = Color(0, 0, 0, 0.40)
		ss.shadow_size = 20
		ss.shadow_offset = Vector2(0, 8)
		sh.add_theme_stylebox_override("panel", ss)
		sh.use_parent_material = false
		sh.material = CanvasItemMaterial.new()
		p.add_child(sh, false, Node.INTERNAL_MODE_FRONT)


static func _on_glass_resized(p: Control) -> void:
	if p.material is ShaderMaterial:
		(p.material as ShaderMaterial).set_shader_parameter("panel_size", p.size)


# ================================================================ Theme ====
static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font(400)
	t.default_font_size = 14

	# ---- 文字 ----
	t.set_color("font_color", "Label", Palette.TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0))

	# ---- 面板 ----
	t.set_stylebox("panel", "PanelContainer", panel_box())
	t.set_stylebox("panel", "Panel", panel_box())

	# ---- 按钮（幽灵按钮：细描边 + 悬停提亮）----
	var bn := outline_box(Color(1, 1, 1, 0.055), Color(1, 1, 1, 0.07), 10)
	var bh := outline_box(Color(1, 1, 1, 0.11), Color(1, 1, 1, 0.20), 10)
	var bp := outline_box(Color(Palette.ACCENT, 0.24), Color(Palette.ACCENT, 0.65), 10)
	var bd := outline_box(Color(1, 1, 1, 0.025), Color(1, 1, 1, 0.04), 10)
	var bf := outline_box(Color(0, 0, 0, 0), Color(Palette.ACCENT, 0.7), 10)
	for s in [["normal", bn], ["hover", bh], ["pressed", bp], ["disabled", bd], ["focus", bf], ["hover_pressed", bp]]:
		t.set_stylebox(s[0], "Button", s[1])
	t.set_color("font_color", "Button", Palette.TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_hover_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Palette.TEXT_MUTED)
	t.set_color("font_focus_color", "Button", Palette.TEXT)
	t.set_font("font", "Button", font(500))
	t.set_constant("h_separation", "Button", 8)

	# 主按钮：青色渐变感（亮面 + 深色描边）
	t.add_type("AccentButton")
	t.set_type_variation("AccentButton", "Button")
	var an := outline_box(Palette.ACCENT, Palette.ACCENT.lightened(0.35), 11, 18, 9)
	an.shadow_color = Color(Palette.ACCENT, 0.35)
	an.shadow_size = 10
	var ah := outline_box(Palette.ACCENT.lightened(0.14), Color.WHITE, 11, 18, 9)
	ah.shadow_color = Color(Palette.ACCENT, 0.55)
	ah.shadow_size = 14
	var ap := outline_box(Palette.ACCENT.darkened(0.15), Palette.ACCENT, 11, 18, 9)
	t.set_stylebox("normal", "AccentButton", an)
	t.set_stylebox("hover", "AccentButton", ah)
	t.set_stylebox("pressed", "AccentButton", ap)
	t.set_stylebox("hover_pressed", "AccentButton", ap)
	t.set_stylebox("disabled", "AccentButton", outline_box(Color(Palette.ACCENT, 0.25), Color(0, 0, 0, 0), 11, 18, 9))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(k, "AccentButton", Palette.TEXT_DARK)
	t.set_font("font", "AccentButton", font(700))

	# 金色按钮（重要 / 花钱）
	t.add_type("GoldButton")
	t.set_type_variation("GoldButton", "Button")
	var gn := outline_box(Palette.GOLD, Palette.GOLD.lightened(0.3), 11, 18, 9)
	gn.shadow_color = Color(Palette.GOLD, 0.3)
	gn.shadow_size = 10
	t.set_stylebox("normal", "GoldButton", gn)
	t.set_stylebox("hover", "GoldButton", outline_box(Palette.GOLD.lightened(0.12), Color.WHITE, 11, 18, 9))
	t.set_stylebox("pressed", "GoldButton", outline_box(Palette.GOLD.darkened(0.15), Palette.GOLD, 11, 18, 9))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(k, "GoldButton", Color(0.16, 0.10, 0.02))
	t.set_font("font", "GoldButton", font(700))

	# 危险按钮
	t.add_type("DangerButton")
	t.set_type_variation("DangerButton", "Button")
	t.set_stylebox("normal", "DangerButton", outline_box(Color(Palette.BAD, 0.14), Color(Palette.BAD, 0.45), 10))
	t.set_stylebox("hover", "DangerButton", outline_box(Color(Palette.BAD, 0.26), Palette.BAD, 10))
	t.set_stylebox("pressed", "DangerButton", outline_box(Color(Palette.BAD, 0.36), Palette.BAD, 10))
	t.set_color("font_color", "DangerButton", Palette.BAD.lightened(0.3))
	t.set_color("font_hover_color", "DangerButton", Color.WHITE)

	# 标签页 / 分段按钮：未选中透明，选中青色底 + 下划线
	t.add_type("TabButton")
	t.set_type_variation("TabButton", "Button")
	t.set_stylebox("normal", "TabButton", flat_box(Color(0, 0, 0, 0), 9))
	t.set_stylebox("hover", "TabButton", flat_box(Color(1, 1, 1, 0.07), 9))
	t.set_stylebox("pressed", "TabButton", underline_box(Palette.ACCENT))
	t.set_stylebox("hover_pressed", "TabButton", underline_box(Palette.ACCENT.lightened(0.2)))
	t.set_stylebox("focus", "TabButton", StyleBoxEmpty.new())
	t.set_color("font_color", "TabButton", Palette.TEXT_DIM)
	t.set_color("font_hover_color", "TabButton", Palette.TEXT)
	t.set_color("font_pressed_color", "TabButton", Palette.ACCENT.lightened(0.35))
	t.set_color("font_hover_pressed_color", "TabButton", Palette.ACCENT.lightened(0.45))

	# 图标按钮（圆形，工具栏）
	t.add_type("IconButton")
	t.set_type_variation("IconButton", "Button")
	t.set_stylebox("normal", "IconButton", flat_box(Color(1, 1, 1, 0.0), 12, 8, 6))
	t.set_stylebox("hover", "IconButton", outline_box(Color(1, 1, 1, 0.10), Color(1, 1, 1, 0.18), 12, 8, 6))
	t.set_stylebox("pressed", "IconButton", outline_box(Color(Palette.ACCENT, 0.24), Color(Palette.ACCENT, 0.7), 12, 8, 6))
	t.set_stylebox("hover_pressed", "IconButton", outline_box(Color(Palette.ACCENT, 0.30), Palette.ACCENT, 12, 8, 6))
	t.set_stylebox("focus", "IconButton", StyleBoxEmpty.new())

	# 列表项按钮（左对齐大块）
	t.add_type("ListButton")
	t.set_type_variation("ListButton", "Button")
	t.set_stylebox("normal", "ListButton", outline_box(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0.05), 12, 12, 9))
	t.set_stylebox("hover", "ListButton", outline_box(Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.16), 12, 12, 9))
	t.set_stylebox("pressed", "ListButton", outline_box(Color(Palette.ACCENT, 0.16), Color(Palette.ACCENT, 0.55), 12, 12, 9))
	t.set_stylebox("hover_pressed", "ListButton", outline_box(Color(Palette.ACCENT, 0.20), Palette.ACCENT, 12, 12, 9))
	t.set_stylebox("focus", "ListButton", StyleBoxEmpty.new())
	t.set_stylebox("disabled", "ListButton", outline_box(Color(1, 1, 1, 0.02), Color(1, 1, 1, 0.03), 12, 12, 9))

	# ---- 输入框 ----
	var le := outline_box(Color(0, 0, 0, 0.32), Color(1, 1, 1, 0.10), 10, 12, 8)
	var leh := outline_box(Color(0, 0, 0, 0.36), Color(1, 1, 1, 0.18), 10, 12, 8)
	var lef := outline_box(Color(0, 0, 0, 0.40), Color(Palette.ACCENT, 0.85), 10, 12, 8)
	lef.shadow_color = Color(Palette.ACCENT, 0.25)
	lef.shadow_size = 6
	for cls in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", cls, le)
		t.set_stylebox("hover", cls, leh)
		t.set_stylebox("focus", cls, lef)
		t.set_stylebox("read_only", cls, le)
		t.set_color("font_color", cls, Palette.TEXT)
		t.set_color("font_placeholder_color", cls, Palette.TEXT_MUTED)
		t.set_color("caret_color", cls, Palette.ACCENT)
		t.set_color("selection_color", cls, Color(Palette.ACCENT, 0.35))
	t.set_constant("caret_width", "LineEdit", 2)

	# SpinBox 内的 LineEdit 继承上面样式；上下箭头交给默认图标

	# ---- 富文本 ----
	t.set_color("default_color", "RichTextLabel", Palette.TEXT)
	t.set_font("normal_font", "RichTextLabel", font(400))
	t.set_font("bold_font", "RichTextLabel", font(700))
	t.set_font("italics_font", "RichTextLabel", font(300))
	t.set_font("mono_font", "RichTextLabel", font(500))
	t.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	t.set_stylebox("focus", "RichTextLabel", StyleBoxEmpty.new())
	t.set_constant("line_separation", "RichTextLabel", 4)
	t.set_color("selection_color", "RichTextLabel", Color(Palette.ACCENT, 0.3))

	# ---- 进度条（胶囊）----
	t.set_stylebox("background", "ProgressBar", flat_box(Color(1, 1, 1, 0.07), 6, 0, 0))
	t.set_stylebox("fill", "ProgressBar", flat_box(Palette.ACCENT, 6, 0, 0))
	t.set_color("font_color", "ProgressBar", Color(0, 0, 0, 0))

	# ---- 滑条 ----
	var sl := flat_box(Color(1, 1, 1, 0.10), 4, 0, 3)
	var sla := flat_box(Palette.ACCENT, 4, 0, 3)
	t.set_stylebox("slider", "HSlider", sl)
	t.set_stylebox("grabber_area", "HSlider", sla)
	t.set_stylebox("grabber_area_highlight", "HSlider", flat_box(Palette.ACCENT.lightened(0.15), 4, 0, 3))
	t.set_icon("grabber", "HSlider", knob_icon(18, Color.WHITE, Palette.ACCENT))
	t.set_icon("grabber_highlight", "HSlider", knob_icon(20, Color.WHITE, Palette.ACCENT.lightened(0.3)))
	t.set_icon("tick", "HSlider", ImageTexture.new())

	# ---- 滚动条（细、悬停变宽亮）----
	var sbg := flat_box(Color(0, 0, 0, 0), 4, 0, 0)
	var sgr := flat_box(Color(1, 1, 1, 0.13), 4, 3, 3)
	var sgh := flat_box(Color(1, 1, 1, 0.26), 4, 3, 3)
	var sgp := flat_box(Color(Palette.ACCENT, 0.6), 4, 3, 3)
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, sbg)
		t.set_stylebox("scroll_focus", cls, sbg)
		t.set_stylebox("grabber", cls, sgr)
		t.set_stylebox("grabber_highlight", cls, sgh)
		t.set_stylebox("grabber_pressed", cls, sgp)
	t.set_constant("scrollbar_h_separation", "ScrollContainer", 6)

	# ---- 开关 / 复选 ----
	t.set_icon("checked", "CheckButton", switch_icon(true))
	t.set_icon("unchecked", "CheckButton", switch_icon(false))
	t.set_icon("checked_disabled", "CheckButton", switch_icon(true, 0.4))
	t.set_icon("unchecked_disabled", "CheckButton", switch_icon(false, 0.4))
	t.set_icon("checked", "CheckBox", check_icon(true))
	t.set_icon("unchecked", "CheckBox", check_icon(false))
	for cls in ["CheckButton", "CheckBox"]:
		t.set_color("font_color", cls, Palette.TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Palette.TEXT)
		t.set_color("font_hover_pressed_color", cls, Color.WHITE)
		t.set_stylebox("normal", cls, flat_box(Color(0, 0, 0, 0), 8, 6, 5))
		t.set_stylebox("hover", cls, flat_box(Color(1, 1, 1, 0.05), 8, 6, 5))
		t.set_stylebox("pressed", cls, flat_box(Color(0, 0, 0, 0), 8, 6, 5))
		t.set_stylebox("hover_pressed", cls, flat_box(Color(1, 1, 1, 0.05), 8, 6, 5))
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_constant("h_separation", cls, 10)

	# ---- 下拉 / 弹出菜单 ----
	t.set_stylebox("normal", "OptionButton", bn)
	t.set_stylebox("hover", "OptionButton", bh)
	t.set_stylebox("pressed", "OptionButton", bp)
	t.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	t.set_icon("arrow", "OptionButton", chevron_icon(Palette.TEXT_DIM))
	t.set_stylebox("panel", "PopupMenu", panel_box(Palette.BG0, 12, Palette.BORDER_HI, 6))
	t.set_stylebox("hover", "PopupMenu", flat_box(Color(Palette.ACCENT, 0.20), 8))
	t.set_color("font_color", "PopupMenu", Palette.TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_constant("v_separation", "PopupMenu", 8)

	# ---- 提示框 ----
	t.set_stylebox("panel", "TooltipPanel", panel_box(Palette.BG0, 9, Palette.BORDER_HI, 9))
	t.set_color("font_color", "TooltipLabel", Palette.TEXT)
	t.set_font_size("font_size", "TooltipLabel", 13)

	# ---- 分隔线 ----
	var sep := StyleBoxLine.new()
	sep.color = Palette.HAIRLINE
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 12)
	var vsep := StyleBoxLine.new()
	vsep.color = Palette.HAIRLINE
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)

	# ---- Label 变体 ----
	_label_var(t, "TitleLabel", font(700), 17, Palette.TEXT)
	_label_var(t, "HeadLabel", font(900), 22, Palette.TEXT)
	_label_var(t, "BigLabel", font(700), 24, Palette.TEXT)
	_label_var(t, "DisplayLabel", font(900), 40, Palette.TEXT)
	_label_var(t, "DimLabel", font(400), 12, Palette.TEXT_DIM)
	_label_var(t, "MutedLabel", font(400), 11, Palette.TEXT_MUTED)
	_label_var(t, "CapsLabel", font(700), 11, Palette.TEXT_MUTED)   # 小节标题（大写 / 字间距风格）
	_label_var(t, "NumLabel", font(700), 15, Palette.TEXT)
	_label_var(t, "MoneyLabel", font(700), 15, Palette.GOLD)
	t.set_constant("outline_size", "DisplayLabel", 0)

	_theme = t
	return t


static func _label_var(t: Theme, name: String, f: Font, size: int, color: Color) -> void:
	t.add_type(name)
	t.set_type_variation(name, "Label")
	t.set_font("font", name, f)
	t.set_font_size("font_size", name, size)
	t.set_color("font_color", name, color)


# ================================================================ 程序化图标 ====
static func _aa_disc(img: Image, cx: float, cy: float, r: float, col: Color) -> void:
	var x0 := maxi(0, int(cx - r - 1))
	var x1 := mini(img.get_width() - 1, int(cx + r + 1))
	var y0 := maxi(0, int(cy - r - 1))
	var y1 := mini(img.get_height() - 1, int(cy + r + 1))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(x + 0.5 - cx, y + 0.5 - cy).length()
			var a := clampf(r - d + 0.5, 0.0, 1.0) * col.a
			if a <= 0.0:
				continue
			var dst := img.get_pixel(x, y)
			var out_a := a + dst.a * (1.0 - a)
			if out_a <= 0.0:
				continue
			var rgb := (Color(col.r, col.g, col.b) * a + Color(dst.r, dst.g, dst.b) * dst.a * (1.0 - a)) / out_a
			img.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, out_a))


static func knob_icon(size: int, fill: Color, ring: Color) -> ImageTexture:
	var img := Image.create(size + 6, size + 6, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := (size + 6) / 2.0
	_aa_disc(img, c, c + 1.2, size / 2.0 + 1.5, Color(0, 0, 0, 0.35))
	_aa_disc(img, c, c, size / 2.0, ring)
	_aa_disc(img, c, c, size / 2.0 - 3.0, fill)
	return ImageTexture.create_from_image(img)


static func switch_icon(on: bool, alpha: float = 1.0) -> ImageTexture:
	var w := 40
	var h := 22
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var track := Color(Palette.ACCENT, 0.95 * alpha) if on else Color(1, 1, 1, 0.16 * alpha)
	var r := h / 2.0
	for x in range(int(r), int(w - r) + 1):
		_aa_disc(img, x, r, r - 1, track)
	var kx := w - r if on else r
	_aa_disc(img, kx, r + 0.8, r - 3.2, Color(0, 0, 0, 0.25 * alpha))
	_aa_disc(img, kx, r, r - 3.5, Color(1, 1, 1, alpha))
	return ImageTexture.create_from_image(img)


static func check_icon(on: bool) -> ImageTexture:
	var s := 18
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var bg := Palette.ACCENT if on else Color(1, 1, 1, 0.10)
	for y in s:
		for x in s:
			var dx := maxf(absf(x + 0.5 - s / 2.0) - (s / 2.0 - 5), 0.0)
			var dy := maxf(absf(y + 0.5 - s / 2.0) - (s / 2.0 - 5), 0.0)
			var d := Vector2(dx, dy).length()
			var a := clampf(4.0 - d + 0.5, 0.0, 1.0)
			if a > 0:
				img.set_pixel(x, y, Color(bg, a * bg.a))
	if on:
		var pts := [Vector2(4.5, 9.5), Vector2(7.5, 12.5), Vector2(13.5, 5.5)]
		for i in 2:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			for k in 24:
				var p := a.lerp(b, k / 23.0)
				_aa_disc(img, p.x, p.y, 1.3, Palette.TEXT_DARK)
	return ImageTexture.create_from_image(img)


static func chevron_icon(col: Color) -> ImageTexture:
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for k in 20:
		var t := k / 19.0
		_aa_disc(img, lerpf(3, 7, t), lerpf(5, 9, t), 1.0, col)
		_aa_disc(img, lerpf(7, 11, t), lerpf(9, 5, t), 1.0, col)
	return ImageTexture.create_from_image(img)


static func _circle_icon(size: int, color: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_aa_disc(img, size / 2.0, size / 2.0, size / 2.0 - 0.5, color)
	return ImageTexture.create_from_image(img)


# ================================================================ 便捷构件 ====
static func label(text: String, variation: String = "", size: int = 0, color: Color = Color(0, 0, 0, 0)) -> Label:
	var l := Label.new()
	l.text = text
	# v82（§6.3-1）：默认防溢出——单行文本超出宽度时省略号；需多行的调用方自行设 autowrap_mode
	l.clip_text = false
	# 1.2 修复：带省略号的 Label 最小宽度是 0，放进横排 / 不撑满的容器会被压成看不见（试玩截图：左下心情条、
	# 左上状态卡、建角选项都是空框）。短文字（≤ 16 字）不截断，长文字仍然省略。
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if text.length() > 16 else TextServer.OVERRUN_NO_TRIMMING
	if variation != "":
		l.theme_type_variation = variation
	if size > 0:
		l.add_theme_font_size_override("font_size", size)
	if color.a > 0:
		l.add_theme_color_override("font_color", color)
	return l


static func progress(value: float, color: Color, height: int = 6) -> ProgressBar:
	var p := ProgressBar.new()
	p.min_value = 0
	p.max_value = 100
	p.value = value
	p.show_percentage = false
	p.custom_minimum_size = Vector2(0, height)
	var fill := flat_box(color, int(height / 2.0) + 1, 0, 0)
	fill.border_color = color.lightened(0.35)
	fill.border_width_top = 1 if height >= 6 else 0
	p.add_theme_stylebox_override("fill", fill)
	p.add_theme_stylebox_override("background", flat_box(Color(1, 1, 1, 0.07), int(height / 2.0) + 1, 0, 0))
	return p


static func chip(text: String, color: Color, filled := false) -> PanelContainer:
	var pc := PanelContainer.new()
	if filled:
		pc.add_theme_stylebox_override("panel", flat_box(color, 10, 9, 2))
	else:
		pc.add_theme_stylebox_override("panel", outline_box(Color(color, 0.14), Color(color, 0.35), 10, 9, 2))
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Palette.TEXT_DARK if filled else color.lightened(0.4))
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_font_override("font", font(500))
	pc.add_child(l)
	pc.mouse_filter = Control.MOUSE_FILTER_PASS
	return pc
