extends RefCounted
## 统一调色板：3D 场景与 UI 共用，保证整体风格一致。
## UI 采用「深海玻璃」风格：深蓝黑基底 + 冷青主色 + 暖金点缀，层级分为 BG0（最深）~ BG3（最浅）。

# ---------- UI · 基底层级 ----------
const BG0 := Color(0.030, 0.040, 0.065, 0.96)     # 全屏面板 / 模态
const BG1 := Color(0.050, 0.065, 0.100, 0.82)     # HUD 玻璃面板
const BG2 := Color(1, 1, 1, 0.045)                # 卡片
const BG3 := Color(1, 1, 1, 0.085)                # 卡片悬停 / 输入框
const BG := BG1
const BG_SOLID := Color(0.060, 0.075, 0.110, 0.97)
const BG_LIGHT := Color(1, 1, 1, 0.06)
const BORDER := Color(1, 1, 1, 0.09)
const BORDER_HI := Color(1, 1, 1, 0.18)
const HAIRLINE := Color(1, 1, 1, 0.06)

# ---------- UI · 文字 ----------
const TEXT := Color(0.94, 0.96, 0.99)
const TEXT_DIM := Color(0.68, 0.73, 0.82)
const TEXT_MUTED := Color(0.47, 0.52, 0.61)
const TEXT_DARK := Color(0.04, 0.07, 0.10)

# ---------- UI · 强调 ----------
const ACCENT := Color(0.40, 0.82, 0.92)            # 冷青（主色）
const ACCENT_DEEP := Color(0.17, 0.52, 0.66)
const ACCENT_2 := Color(1.00, 0.74, 0.40)          # 暖金（点缀 / 金钱）
const GOLD := Color(1.00, 0.82, 0.46)
const GOOD := Color(0.42, 0.87, 0.60)
const WARN := Color(1.00, 0.78, 0.36)
const BAD := Color(0.98, 0.45, 0.47)
const LOVE := Color(1.00, 0.55, 0.72)
const VIOLET := Color(0.66, 0.58, 1.00)

# 需求配色（HUD 圆环 / 条）
const NEED_COLORS := {
	"hunger": Color(1.00, 0.66, 0.38), "energy": Color(0.52, 0.72, 1.00), "social": Color(1.00, 0.56, 0.72),
	"fun": Color(0.70, 0.60, 1.00), "hygiene": Color(0.42, 0.86, 0.88), "safety": Color(0.56, 0.86, 0.56),
}
const NEED_ICONS := {"hunger": "🍜", "energy": "⚡", "social": "💬", "fun": "🎮", "hygiene": "🫧", "safety": "🛡"}
const NEED_NAMES := {"hunger": "饱腹", "energy": "精力", "social": "社交", "fun": "娱乐", "hygiene": "卫生", "safety": "安全感"}

# ---------- 3D ----------
const GRASS := Color(0.53, 0.72, 0.42)
const GRASS_DARK := Color(0.40, 0.60, 0.34)
const ROAD := Color(0.23, 0.25, 0.28)
const SIDEWALK := Color(0.78, 0.76, 0.72)
const CURB := Color(0.62, 0.61, 0.58)
const LANE := Color(0.95, 0.92, 0.78)
const WATER := Color(0.30, 0.62, 0.78)
const WINDOW_DAY := Color(0.55, 0.70, 0.82)
const WINDOW_NIGHT := Color(1.0, 0.82, 0.52)

# 建筑主题色（按 kind）
const KIND_COLORS := {
	"apartment": [Color(0.93, 0.87, 0.78), Color(0.85, 0.74, 0.64), Color(0.80, 0.84, 0.88)],
	"house": [Color(0.97, 0.92, 0.84), Color(0.93, 0.83, 0.72), Color(0.86, 0.90, 0.86)],
	"cafe": [Color(0.91, 0.55, 0.40)],
	"restaurant": [Color(0.78, 0.36, 0.30)],
	"supermarket": [Color(0.40, 0.70, 0.55)],
	"convenience": [Color(0.30, 0.60, 0.85)],
	"boutique": [Color(0.88, 0.50, 0.66)],
	"theater": [Color(0.50, 0.36, 0.62)],
	"bar": [Color(0.30, 0.28, 0.45)],
	"gym": [Color(0.95, 0.62, 0.25)],
	"community": [Color(0.72, 0.80, 0.52)],
	"news": [Color(0.40, 0.46, 0.70)],
	"cityhall": [Color(0.92, 0.90, 0.86)],
	"police": [Color(0.32, 0.45, 0.68)],
	"school": [Color(0.94, 0.78, 0.50)],
	"library": [Color(0.66, 0.50, 0.38)],
	"clinic": [Color(0.95, 0.96, 0.97)],
	"office": [Color(0.62, 0.74, 0.84), Color(0.52, 0.62, 0.74), Color(0.70, 0.78, 0.82)],
	"incubator": [Color(0.55, 0.78, 0.76)],
	"bank": [Color(0.80, 0.76, 0.66)],
}
const ROOF_COLORS := [Color(0.72, 0.36, 0.30), Color(0.35, 0.40, 0.48), Color(0.55, 0.42, 0.34), Color(0.30, 0.48, 0.46)]

const KIND_ICONS := {
	"apartment": "🏢", "house": "🏠", "cafe": "☕", "restaurant": "🍜", "supermarket": "🛒", "convenience": "🏪",
	"boutique": "👗", "theater": "🎭", "bar": "🍸", "gym": "🏋", "community": "🤝", "news": "📰", "cityhall": "🏛",
	"police": "🚓", "school": "🏫", "library": "📚", "clinic": "🏥", "office": "💼", "incubator": "🚀", "bank": "🏦",
	"plaza": "⛲", "park": "🌳",
}

const EMOTION_ICON := {
	"兴奋": "🤩", "幸福": "🥰", "开心": "😄", "愉快": "🙂", "平静": "😌", "紧张": "😬", "烦躁": "😤",
	"低落": "😔", "愤怒": "😠", "难过": "😢", "生气": "😠", "害羞": "😊", "感动": "🥹", "惊喜": "😲",
	"震惊": "😱", "怀疑": "🤨", "期待": "✨", "温暖": "☺", "关切": "🤗", "为难": "😅", "冷淡": "😐",
	"轻松": "😎", "认真": "🧐", "好奇": "🤔", "谨慎": "🤔", "无奈": "😮‍💨", "恼火": "😤", "抱歉": "🙏", "犹豫": "😶",
}

const WEATHER_ICON := {"sunny": "☀️", "cloudy": "⛅", "rain": "🌧️", "storm": "⛈️", "snow": "❄️", "fog": "🌫️"}
const WEATHER_NAME := {"sunny": "晴", "cloudy": "多云", "rain": "雨", "storm": "暴雨", "snow": "雪", "fog": "雾"}
const SEASON_COLORS := [Color(0.62, 0.90, 0.62), Color(1.00, 0.80, 0.40), Color(1.00, 0.62, 0.38), Color(0.70, 0.84, 1.00)]

const EVENT_COLORS := {
	"talk": Color(0.55, 0.70, 0.95), "dating": LOVE, "marriage": LOVE, "birth": LOVE, "confess_fail": Color(0.75, 0.6, 0.8),
	"argue": BAD, "crime": BAD, "business_closed": BAD, "fired": BAD, "death": Color(0.6, 0.6, 0.65), "departure": Color(0.65, 0.65, 0.7),
	"election": ACCENT_2, "campaign": ACCENT_2, "policy": ACCENT_2, "proposal": ACCENT_2, "debate": ACCENT_2,
	"startup": GOOD, "hired": GOOD, "construction": GOOD, "investment": GOOD, "org": GOOD, "migration": ACCENT,
	"festival": Color(0.98, 0.85, 0.40), "gathering": Color(0.98, 0.85, 0.40), "random": Color(0.95, 0.65, 0.35),
	"news": Color(0.62, 0.66, 0.95), "rumor": Color(0.80, 0.62, 0.95), "weather": TEXT_MUTED,
	"city.level_up": GOLD, "city.era": VIOLET, "district.opened": GOLD, "traffic.fine": BAD,
}
const EVENT_ICONS := {
	"talk": "💬", "dating": "💕", "marriage": "💍", "birth": "👶", "argue": "⚡", "crime": "🚨", "business_closed": "📉",
	"fired": "📦", "death": "🕯", "departure": "🧳", "election": "🗳", "campaign": "📣", "policy": "📜", "proposal": "📝",
	"startup": "🚀", "hired": "💼", "construction": "🏗", "investment": "💰", "org": "🤝", "migration": "🧭",
	"festival": "🎉", "gathering": "🎪", "random": "🎲", "news": "📰", "rumor": "🗯", "city.level_up": "🏆",
	"city.era": "✨", "district.opened": "🗺", "traffic.fine": "🚓", "loan": "🏦",
}


static func emotion_icon(label: String) -> String:
	return EMOTION_ICON.get(label, "🙂")


static func event_icon(t: String) -> String:
	return EVENT_ICONS.get(t, "•")


static func valence_color(v: float) -> Color:
	if v >= 0.0:
		return Color(0.75, 0.8, 0.85).lerp(GOOD, clampf(v * 1.6, 0.0, 1.0))
	return Color(0.75, 0.8, 0.85).lerp(BAD, clampf(-v * 1.6, 0.0, 1.0))


static func event_color(t: String) -> Color:
	return EVENT_COLORS.get(t, TEXT_DIM)


## 数值 0~100 → 红 / 黄 / 绿
static func level_color(v: float) -> Color:
	if v >= 60:
		return GOOD
	if v >= 30:
		return WARN
	return BAD


static func hexc(s, fallback := Color(0.6, 0.6, 0.6)) -> Color:
	if typeof(s) == TYPE_STRING and s.begins_with("#"):
		return Color.html(s)
	return fallback
