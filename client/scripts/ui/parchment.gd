extends RefCounted
## 羊皮纸 / 宣纸 UI 风格（v16，对标魔兽任务窗口 + 东方书卷）：统一给 v16 的所有窗口用。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

const PAPER := Color("#efe3c8")
const PAPER_DARK := Color("#d9c7a0")
const INK := Color("#2a1f14")
const INK_SOFT := Color("#5a4631")
const SEAL := Color("#b0302a")
const GOLD := Color("#a8781f")


static func box(radius := 10, pad := 18) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(radius)
	sb.border_color = PAPER_DARK.darkened(0.25)
	sb.set_border_width_all(2)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 18
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


static func dark_box(radius := 10, pad := 12, border := Color("#6a5638")) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.06, 0.05, 0.9)
	sb.set_corner_radius_all(radius)
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


static func label(text: String, size := 15, color := INK, weight := 500) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", UITheme.font(weight))
	l.add_theme_font_size_override("font_size", int(size * Settings.subtitle_scale))
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func title(text: String, size := 22) -> Label:
	var l := label(text, size, INK, 900)
	return l


static func rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = PAPER_DARK.darkened(0.2)
	r.custom_minimum_size = Vector2(0, 2)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func button(text: String, cb: Callable, primary := true) -> Button:
	var b := Button.new()
	b.text = "  %s  " % text
	var n := StyleBoxFlat.new()
	n.bg_color = SEAL if primary else PAPER_DARK
	n.set_corner_radius_all(6)
	n.content_margin_left = 12
	n.content_margin_right = 12
	n.content_margin_top = 6
	n.content_margin_bottom = 6
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = n.bg_color.lightened(0.12)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", n)
	b.add_theme_stylebox_override("focus", h)
	b.add_theme_color_override("font_color", Color("#fff6e8") if primary else INK)
	b.add_theme_color_override("font_hover_color", Color("#ffffff") if primary else INK)
	b.add_theme_font_override("font", UITheme.font(700))
	b.pressed.connect(cb)
	return b


## 品质颜色 + 色弱友好的符号
static func quality_mark(q: String) -> String:
	return {"poor": "", "common": "·", "uncommon": "◆", "rare": "◆◆", "epic": "✦", "legendary": "✦✦"}.get(q, "")


const STAT_NAMES := {"atk": "攻击", "hp": "生命", "poise_dmg": "破防", "stamina": "体力", "heal": "治疗", "fire": "灼烧",
	"def": "防御", "crit": "暴击", "haste": "急速"}


static func stat_name(k: String) -> String:
	return str(STAT_NAMES.get(k, k))


static func fmt_stat(k: String, v: float) -> String:
	if k in ["fire", "crit", "haste", "heal"] and absf(v) < 1.0:
		return "%+d%%" % int(round(v * 100))
	return "%+d" % int(round(v))
