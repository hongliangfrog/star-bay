extends RefCounted
## 美术规范（v10）：全局唯一色板 + 材质规范 + 分时段调色曲线。
## 各系统统一用 ArtStyle.pick("wall", seed) / ArtStyle.mat("wall", seed) 取色，保证整体协调。
## 风格方向：风格化低多边形（参考 Townscaper / A Short Hike / 动森）——柔和、哑光、低饱和底色 + 少量高饱和点缀。

const PALETTE := {
	# 建筑墙面：暖奶油 / 灰粉 / 雾蓝 / 鼠尾草绿 / 砂岩
	"wall": [Color("#efe3cf"), Color("#e9cfc4"), Color("#cfdbe6"), Color("#d3dfc9"), Color("#e6d2b0"), Color("#f2ece4")],
	# 屋顶 / 檐口：陶土 / 石板 / 深墨绿
	"roof": [Color("#b86a4b"), Color("#5f6b78"), Color("#4f6a5a"), Color("#8a5a44")],
	# 强调色：招牌、雨棚、门（高饱和，少量使用）
	"accent": [Color("#e0574f"), Color("#f0b43c"), Color("#3f8fe0"), Color("#3fae7a"), Color("#c94f86"), Color("#5fb8d6")],
	# 自然：草地 / 树冠 / 水
	"grass": [Color("#8fbf6a"), Color("#7fb35e"), Color("#9ccb7a")],
	"leaf": [Color("#5e9e4e"), Color("#6fae58"), Color("#4f8a46"), Color("#88b85a")],
	"water": [Color("#5aa6c8")],
	# 道路 / 铺装
	"road": [Color("#4a4f57")],
	"pave": [Color("#cfc8bb"), Color("#d9d2c5")],
	# 夜灯
	"light": [Color("#ffd28a"), Color("#ffe4b0"), Color("#9fd8ff")],
	# 玻璃 / 金属
	"glass": [Color("#8fb6cf")],
	"metal": [Color("#9aa2ab")],
}

# v11 命名色板（SW = swatch）：全项目唯一的颜色来源。tools/unify_colors.py 会把脚本里的 Color(...) 字面量
# 吸附到这里最接近的色（感知色差 Lab ΔE），写成 ArtStyle.SW["名字"]。改这里 = 改全局观感。
const SW := {
	# 中性色
	"white": Color("#fbfaf7"), "offwhite": Color("#f2eee6"), "paper": Color("#e8e2d6"), "mist": Color("#d9dde2"),
	"silver": Color("#bfc4ca"), "gray": Color("#9aa0a6"), "slate": Color("#6f7780"), "stone_dark": Color("#565b62"),
	"charcoal": Color("#3a3e45"), "graphite": Color("#2a2d33"), "ink": Color("#1a1c21"), "black": Color("#0c0d10"),
	"night_blue": Color("#141a26"), "deep_navy": Color("#0a0f18"),
	# 暖色大地
	"cream": Color("#efe3cf"), "sand": Color("#e6d2b0"), "wheat": Color("#d8c08e"), "clay": Color("#c9a27a"),
	"wood_light": Color("#b98b5e"), "wood": Color("#8e6242"), "wood_dark": Color("#5c3d28"), "cocoa": Color("#3d2a1f"),
	"terracotta": Color("#b86a4b"), "brick": Color("#9b4a3a"), "rust": Color("#8a5a44"), "blush": Color("#e9cfc4"),
	"skin_light": Color("#f2d2b6"), "skin_mid": Color("#d9a883"), "skin_dark": Color("#8d5a3f"),
	# 冷色 / 自然
	"fog_blue": Color("#cfdbe6"), "sky": Color("#9cc6e6"), "glass": Color("#8fb6cf"), "steel_blue": Color("#5f7f9c"),
	"water": Color("#5aa6c8"), "blue": Color("#3f8fe0"), "navy": Color("#2f4a7a"), "teal": Color("#3a9e9a"),
	"cyan": Color("#5fb8d6"), "sage": Color("#d3dfc9"), "grass": Color("#8fbf6a"), "leaf": Color("#5e9e4e"),
	"moss": Color("#4f6a5a"), "forest": Color("#3d6b3a"), "olive": Color("#8a8c4a"), "roof_slate": Color("#5f6b78"),
	# 点缀（高饱和，少量使用）
	"red": Color("#e0574f"), "coral": Color("#ef8a6c"), "pink": Color("#f28fb0"), "rose": Color("#c94f86"),
	"orange": Color("#ef8e3c"), "amber": Color("#f0b43c"), "gold": Color("#f5cf6b"), "yellow": Color("#f7e27a"),
	"green": Color("#3fae7a"), "mint": Color("#8fdcc0"), "lavender": Color("#b7a8e8"), "purple": Color("#8a64c8"),
	"crimson": Color("#a3202e"), "velvet": Color("#8c1a26"), "signal_red": Color("#d8332a"), "signal_blue": Color("#3a64e8"),
	# 光 / 霓虹（发光材质用）
	"lamp_warm": Color("#ffd28a"), "lamp_soft": Color("#ffe4b0"), "lamp_cool": Color("#9fd8ff"),
	"neon_cyan": Color("#4fe6ff"), "neon_pink": Color("#ff5fc8"), "neon_violet": Color("#9a7bff"), "neon_green": Color("#6dff9e"),
	"metal": Color("#9aa2ab"), "chrome": Color("#d4d9de"),
	"pave": Color("#cfc8bb"),
}


## 按名字取色板色（不存在时返回 gray）
static func sw(name: String, alpha := 1.0) -> Color:
	var c: Color = SW.get(name, SW["gray"])
	return Color(c, alpha)


# 材质规范：roughness / metallic
const MATERIAL := {
	"wall": [0.85, 0.0], "roof": [0.8, 0.0], "accent": [0.6, 0.0], "grass": [0.95, 0.0], "leaf": [0.9, 0.0],
	"water": [0.08, 0.1], "road": [0.9, 0.0], "pave": [0.9, 0.0], "light": [0.4, 0.0], "glass": [0.06, 0.4], "metal": [0.35, 0.7],
}

# 分时段调色：小时 → 饱和度倍率 / 对比度 / 亮度 / 光色 / 体积雾密度
const GRADE_KEYS := [
	[0.0, 0.85, 1.06, 0.95, Color("#8fa0ff"), 0.010],
	[5.5, 0.90, 1.04, 0.97, Color("#b8c4ff"), 0.012],
	[7.0, 1.00, 1.03, 1.00, Color("#ffd2b0"), 0.008],
	[10.0, 1.04, 1.04, 1.00, Color("#fff4e6"), 0.003],
	[14.0, 1.03, 1.05, 1.01, Color("#ffffff"), 0.002],
	[17.0, 1.08, 1.06, 1.00, Color("#ffd9a8"), 0.004],
	[18.7, 1.18, 1.08, 1.00, Color("#ff9a60"), 0.009],
	[20.0, 0.95, 1.07, 0.96, Color("#b08aff"), 0.011],
	[24.0, 0.85, 1.06, 0.95, Color("#8fa0ff"), 0.010],
]


static func pick(role: String, seed: int = 0) -> Color:
	var arr: Array = PALETTE.get(role, PALETTE["wall"])
	return arr[absi(seed) % arr.size()]


static func mat(role: String, seed: int = 0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = pick(role, seed)
	var spec: Array = MATERIAL.get(role, [0.85, 0.0])
	m.roughness = float(spec[0])
	m.metallic = float(spec[1])
	# 轻微边缘高光：让低多边形体块更有体积感
	m.rim_enabled = role in ["wall", "roof", "leaf", "accent"]
	m.rim = 0.25
	m.rim_tint = 0.6
	return m


## 把任意颜色"拉回"到色板风格：降一点饱和，向最近的色板色靠拢
static func harmonize(c: Color, role: String = "wall", k: float = 0.35) -> Color:
	var arr: Array = PALETTE.get(role, PALETTE["wall"])
	var best: Color = arr[0]
	var bd := 1e9
	for p in arr:
		var d := Vector3(c.r - p.r, c.g - p.g, c.b - p.b).length()
		if d < bd:
			bd = d
			best = p
	var out := c.lerp(best, k)
	out.s = out.s * 0.9
	return out


static func grade(hour: float) -> Dictionary:
	var h := fposmod(hour, 24.0)
	for i in range(GRADE_KEYS.size() - 1):
		var a: Array = GRADE_KEYS[i]
		var b: Array = GRADE_KEYS[i + 1]
		if h >= float(a[0]) and h <= float(b[0]):
			var t := (h - float(a[0])) / maxf(0.001, float(b[0]) - float(a[0]))
			t = t * t * (3.0 - 2.0 * t)
			return {"sat": lerpf(a[1], b[1], t), "con": lerpf(a[2], b[2], t), "bri": lerpf(a[3], b[3], t),
				"tint": (a[4] as Color).lerp(b[4], t), "vfog": lerpf(a[5], b[5], t)}
	var z: Array = GRADE_KEYS[0]
	return {"sat": z[1], "con": z[2], "bri": z[3], "tint": z[4], "vfog": z[5]}
