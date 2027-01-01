extends RefCounted
## 自绘游戏级 UI 构件与动效：需求圆环、平滑进度条、人物头像（程序化半身像）、昼夜表盘、车速仪表、
## 数字滚动、悬停缩放、入场动画、浮动提示。全部基于 Control._draw，无外部美术资源。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")


# ================================================================ 动效 ====
## 面板入场：从偏移位置滑入 + 淡入
static func slide_in(c: Control, from: Vector2 = Vector2(0, 16), dur: float = 0.28, delay: float = 0.0) -> void:
	if not is_instance_valid(c) or not c.is_inside_tree():
		return
	c.modulate.a = 0.0
	# 1.2 修复：容器里的子节点位置由容器排版，这里记下的 position 是排版之前的（多半是 0），
	# 把它们滑过去会全部叠在一起（试玩截图：建角「起点」两张卡重叠）。容器子节点只淡入。
	if c.get_parent() is Container:
		c.create_tween().tween_property(c, "modulate:a", 1.0, dur).set_delay(delay)
		return
	var target := c.position
	c.position = target + from
	var tw := c.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, dur).set_delay(delay)
	tw.tween_property(c, "position", target, dur).set_delay(delay)


## 弹出：缩放 0.94 → 1 + 淡入
static func pop_in(c: Control, dur: float = 0.22) -> void:
	if not is_instance_valid(c):
		return
	c.pivot_offset = c.size / 2.0
	c.scale = Vector2(0.94, 0.94)
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2.ONE, dur)
	tw.tween_property(c, "modulate:a", 1.0, dur * 0.8)


static func fade_out_free(c: Control, dur: float = 0.2) -> void:
	if not is_instance_valid(c):
		return
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", 0.0, dur)
	tw.tween_callback(c.queue_free)


## 列表依次入场
static func stagger(children: Array, step: float = 0.035, from := Vector2(0, 10)) -> void:
	var i := 0
	for c in children:
		if c is Control:
			slide_in(c, from, 0.24, i * step)
			i += 1


## 按钮悬停微缩放
static func hover_scale(b: Control, s: float = 1.04) -> void:
	b.mouse_entered.connect(func():
		b.pivot_offset = b.size / 2.0
		b.create_tween().tween_property(b, "scale", Vector2(s, s), 0.12).set_trans(Tween.TRANS_QUAD))
	b.mouse_exited.connect(func():
		b.create_tween().tween_property(b, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD))


## 数值变化时的闪光
static func flash(c: CanvasItem, col: Color = Color(1.6, 1.6, 1.6)) -> void:
	if not is_instance_valid(c):
		return
	c.modulate = col
	c.create_tween().tween_property(c, "modulate", Color.WHITE, 0.45)


# ================================================================ 平滑进度条 ====
class SmoothBar extends Control:
	var value := 0.0
	var target := 0.0
	var color := Palette.ACCENT
	var color2 := ArtStyle.sw("black", 0)     # 渐变末端（透明 = 自动提亮）
	var bar_h := 8.0
	var ghost := 0.0                     # 下降时的残影
	var show_ticks := false
	var glow := true

	func _init(v: float = 0.0, c: Color = Palette.ACCENT, h: float = 8.0) -> void:
		value = v
		target = v
		ghost = v
		color = c
		bar_h = h
		custom_minimum_size = Vector2(40, h)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_value(v: float, c: Color = Color(0, 0, 0, 0)) -> void:
		target = clampf(v, 0.0, 100.0)
		if c.a > 0:
			color = c
		set_process(true)

	func _process(delta: float) -> void:
		value = lerpf(value, target, clampf(delta * 7.0, 0, 1))
		if ghost < value:
			ghost = value
		else:
			ghost = move_toward(ghost, value, delta * 18.0)
		queue_redraw()
		if absf(value - target) < 0.05 and absf(ghost - value) < 0.05:
			value = target
			ghost = target
			set_process(false)

	func _draw() -> void:
		var h := minf(bar_h, size.y)
		var y := (size.y - h) / 2.0
		var r := h / 2.0
		var full := Rect2(0, y, size.x, h)
		_rrect(full, ArtStyle.sw("white", 0.07), r)
		if ghost > value + 0.3:
			_rrect(Rect2(0, y, size.x * ghost / 100.0, h), ArtStyle.sw("white", 0.22), r)
		var w := size.x * value / 100.0
		if w > 0.5:
			var c2 := color2 if color2.a > 0 else color.lightened(0.28)
			var steps := 10
			for i in steps:
				var x0 := w * i / steps
				var x1 := w * (i + 1) / steps
				var cc := color.lerp(c2, float(i) / steps)
				draw_rect(Rect2(x0 + (r if i == 0 else 0.0), y, x1 - x0 - (r if i == 0 else 0.0) - (r if i == steps - 1 else 0.0), h), cc)
			draw_circle(Vector2(r, y + r), r, color)
			draw_circle(Vector2(maxf(r, w - r), y + r), r, c2)
			if w < r * 2:
				draw_circle(Vector2(r, y + r), r, color)
			# 顶部高光
			draw_line(Vector2(r, y + 1.2), Vector2(maxf(r, w - r), y + 1.2), ArtStyle.sw("white", 0.28), 1.0, true)
			if glow and h >= 6:
				draw_circle(Vector2(maxf(r, w - r), y + r), r + 2.5, Color(c2, 0.18))
		if show_ticks:
			for i in range(1, 4):
				var tx := size.x * i / 4.0
				draw_line(Vector2(tx, y + 1), Vector2(tx, y + h - 1), ArtStyle.sw("black", 0.3), 1.0)

	func _rrect(rc: Rect2, c: Color, r: float) -> void:
		draw_rect(Rect2(rc.position.x + r, rc.position.y, maxf(0, rc.size.x - 2 * r), rc.size.y), c)
		draw_circle(Vector2(rc.position.x + r, rc.position.y + r), r, c)
		draw_circle(Vector2(rc.end.x - r, rc.position.y + r), r, c)


# ================================================================ 需求圆环 ====
class NeedRing extends Control:
	var value := 70.0
	var target := 70.0
	var color := Palette.ACCENT
	var icon := "🍜"
	var ring_w := 4.5
	var warn_pulse := 0.0

	func _init(ic: String = "", c: Color = Palette.ACCENT, sz: int = 46) -> void:
		icon = ic
		color = c
		custom_minimum_size = Vector2(sz, sz)
		mouse_filter = Control.MOUSE_FILTER_PASS

	func set_value(v: float) -> void:
		target = clampf(v, 0, 100)
		set_process(true)

	func _process(delta: float) -> void:
		value = lerpf(value, target, clampf(delta * 6.0, 0, 1))
		if target < 25:
			warn_pulse += delta * 4.0
		else:
			warn_pulse = 0.0
		queue_redraw()
		if absf(value - target) < 0.05 and target >= 25:
			value = target
			set_process(false)

	func _draw() -> void:
		var c := size / 2.0
		var r := minf(size.x, size.y) / 2.0 - ring_w
		draw_circle(c, r + ring_w * 0.5 + 1.5, ArtStyle.sw("black", 0.55))
		draw_arc(c, r, 0, TAU, 48, ArtStyle.sw("white", 0.08), ring_w, true)
		var col := color if value >= 25 else Palette.BAD
		if value >= 0.5:
			var a0 := -PI / 2
			var a1 := a0 + TAU * value / 100.0
			draw_arc(c, r, a0, a1, 48, col, ring_w, true)
			draw_circle(c + Vector2(cos(a1), sin(a1)) * r, ring_w * 0.62, col.lightened(0.35))
		if warn_pulse > 0:
			var p := 0.5 + 0.5 * sin(warn_pulse)
			draw_arc(c, r + ring_w, 0, TAU, 48, Color(Palette.BAD, 0.35 * p), 2.0, true)
		var f := UITheme.font()
		var fs := int(r * 0.95)
		var sz := f.get_string_size(icon, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string(f, c - Vector2(sz.x / 2.0, -fs * 0.36), icon, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)


# ================================================================ 昼夜表盘 ====
class DayDial extends Control:
	## 半圆轨道上太阳 / 月亮随时间移动；底部是时间
	var hour := 12.0
	var season := 0

	func _init(sz: Vector2 = Vector2(120, 62)) -> void:
		custom_minimum_size = sz
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_hour(h: float, s: int) -> void:
		hour = h
		season = s
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var c := Vector2(w / 2.0, h - 6)
		var r := minf(w / 2.0 - 8, h - 12)
		# 天空弧：白天暖、夜晚冷
		var n := 40
		for i in n:
			var a0 := PI + PI * i / n
			var a1 := PI + PI * (i + 1) / n
			var hh := 6.0 + 12.0 * i / n
			var col := _sky(hh)
			draw_arc(c, r, a0, a1, 3, col, 4.0, true)
		draw_line(Vector2(c.x - r - 6, c.y), Vector2(c.x + r + 6, c.y), ArtStyle.sw("white", 0.12), 1.0)
		# 太阳 / 月亮
		var day := hour >= 6.0 and hour < 18.0
		var t := (hour - 6.0) / 12.0 if day else fmod(hour + 6.0, 24.0) / 12.0
		var ang := PI + PI * clampf(t, 0, 1)
		var p := c + Vector2(cos(ang), sin(ang)) * r
		if day:
			draw_circle(p, 9.0, ArtStyle.sw("gold", 0.22))
			draw_circle(p, 6.0, ArtStyle.sw("gold"))
		else:
			draw_circle(p, 8.0, ArtStyle.sw("lamp_cool", 0.18))
			draw_circle(p, 5.5, ArtStyle.sw("fog_blue"))
			draw_circle(p + Vector2(2.2, -1.5), 4.5, ArtStyle.sw("night_blue"))

	func _sky(hh: float) -> Color:
		if hh < 7.5:
			return ArtStyle.sw("coral", 0.9)
		if hh < 16.5:
			return ArtStyle.sw("lamp_cool", 0.9)
		return ArtStyle.sw("coral", 0.9)


# ================================================================ 车速仪表 ====
class Speedometer extends Control:
	var kmh := 0.0
	var shown := 0.0
	var limit := 50.0
	var fuel := 100.0

	func _init() -> void:
		custom_minimum_size = Vector2(190, 190)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_speed(v: float, f: float = -1.0) -> void:
		kmh = maxf(0.0, v)
		if f >= 0:
			fuel = f
		set_process(true)

	func _process(delta: float) -> void:
		shown = lerpf(shown, kmh, clampf(delta * 9.0, 0, 1))
		queue_redraw()

	func _draw() -> void:
		var c := size / 2.0 + Vector2(0, 8)
		var r := minf(size.x, size.y) / 2.0 - 14
		var a0 := deg_to_rad(135.0)
		var sweep := deg_to_rad(270.0)
		var maxv := 80.0
		draw_circle(c, r + 12, ArtStyle.sw("black", 0.72))
		draw_arc(c, r + 12, 0, TAU, 64, ArtStyle.sw("white", 0.10), 1.5, true)
		draw_arc(c, r, a0, a0 + sweep, 64, ArtStyle.sw("white", 0.08), 9.0, true)
		# 超速区
		var la := a0 + sweep * limit / maxv
		draw_arc(c, r, la, a0 + sweep, 24, Color(Palette.BAD, 0.35), 9.0, true)
		# 当前
		var k := clampf(shown / maxv, 0, 1)
		var col := Palette.ACCENT if shown <= limit else Palette.BAD
		if k > 0.005:
			draw_arc(c, r, a0, a0 + sweep * k, 64, col, 9.0, true)
		# 刻度
		var f := UITheme.font(500)
		for i in 9:
			var v := i * 10.0
			var a := a0 + sweep * v / maxv
			var d := Vector2(cos(a), sin(a))
			draw_line(c + d * (r - 12), c + d * (r - 6), ArtStyle.sw("white", 0.45), 1.5, true)
			if i % 2 == 0:
				var s := str(int(v))
				var ss := f.get_string_size(s, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
				draw_string(f, c + d * (r - 24) - Vector2(ss.x / 2, -4), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Palette.TEXT_MUTED)
		# 指针
		var pa := a0 + sweep * k
		var pd := Vector2(cos(pa), sin(pa))
		draw_line(c, c + pd * (r - 8), col.lightened(0.3), 2.5, true)
		draw_circle(c, 5.0, col)
		# 数字
		var fb := UITheme.font(900)
		var num := str(int(round(shown)))
		var ns := fb.get_string_size(num, HORIZONTAL_ALIGNMENT_CENTER, -1, 34)
		draw_string(fb, c + Vector2(-ns.x / 2, 34), num, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Palette.TEXT)
		var unit := "km/h"
		var us := f.get_string_size(unit, HORIZONTAL_ALIGNMENT_CENTER, -1, 11)
		draw_string(f, c + Vector2(-us.x / 2, 50), unit, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT_MUTED)
		# 油量
		var fw := 60.0
		var fy := c.y + 60
		draw_rect(Rect2(c.x - fw / 2, fy, fw, 4), ArtStyle.sw("white", 0.1))
		draw_rect(Rect2(c.x - fw / 2, fy, fw * clampf(fuel / 100.0, 0, 1), 4), Palette.level_color(fuel))
		draw_string(f, Vector2(c.x - fw / 2 - 16, fy + 6), "⛽", HORIZONTAL_ALIGNMENT_LEFT, -1, 10)


# ================================================================ 头像 ====
## 程序化半身像：背景圆、肩膀（上衣色）、脖子、脸（肤色）、发型、眼睛；可选情绪角标和关系环
class Portrait extends Control:
	var look: Dictionary = {}
	var ring := ArtStyle.sw("black", 0)
	var badge := ""
	var ring_value := -1.0          # 0~100，绘制为外圈进度
	var dim := false
	var initials := ""

	func _init(appearance: Dictionary = {}, sz: int = 48, name_: String = "") -> void:
		look = appearance
		initials = name_.substr(name_.length() - 1, 1) if name_.length() > 0 else ""
		custom_minimum_size = Vector2(sz, sz)
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _draw() -> void:
		var s := minf(size.x, size.y)
		var c := Vector2(size.x / 2.0, size.y / 2.0)
		var r := s / 2.0 - 2.0
		var top := Palette.hexc(look.get("top"), Palette.ACCENT)
		var skin := Palette.hexc(look.get("skin"), ArtStyle.sw("skin_light"))
		var hair := Palette.hexc(look.get("hair"), ArtStyle.sw("cocoa"))
		var bg := top.darkened(0.55)
		bg.a = 1.0
		draw_circle(c, r, bg)
		draw_circle(c + Vector2(0, -r * 0.35), r * 0.9, Color(top.lightened(0.2), 0.18))
		# 裁切：简单用多边形近似 → 以小圆点叠画保持在圆内
		var hs := str(look.get("hair_style", "short"))
		var head_c := c + Vector2(0, -r * 0.08)
		var hr := r * 0.40
		# 肩膀
		var sh := PackedVector2Array()
		var sw := r * 0.86
		var sy := c.y + r * 0.44
		for i in 21:
			var a := PI + PI * i / 20.0
			var p := Vector2(c.x + cos(a) * sw, sy + sin(a) * r * 0.40)
			if (p - c).length() <= r - 0.5:
				sh.append(p)
			else:
				sh.append(c + (p - c).normalized() * (r - 0.5))
		sh.append(c + Vector2(r * 0.72, r * 0.69))
		sh.append(c + Vector2(0, r - 0.5))
		sh.append(c + Vector2(-r * 0.72, r * 0.69))
		draw_colored_polygon(sh, top)
		# 脖子
		draw_rect(Rect2(head_c.x - hr * 0.32, head_c.y + hr * 0.6, hr * 0.64, hr * 0.8), skin.darkened(0.08))
		# 长发在头后面
		if hs in ["long", "ponytail"]:
			draw_rect(Rect2(head_c.x - hr * 1.05, head_c.y - hr * 0.2, hr * 2.1, hr * 1.55), hair)
		# 脸
		draw_circle(head_c, hr, skin)
		# 发型
		match hs:
			"bald":
				pass
			"cap":
				draw_circle(head_c + Vector2(0, -hr * 0.35), hr * 0.98, top.lightened(0.15))
				draw_rect(Rect2(head_c.x - hr * 1.05, head_c.y - hr * 0.42, hr * 2.25, hr * 0.28), top.darkened(0.2))
			"bun":
				draw_circle(head_c + Vector2(0, -hr * 1.05), hr * 0.42, hair)
				_cap(head_c, hr, hair)
			_:
				_cap(head_c, hr, hair)
		# 眼睛
		var ey := head_c.y + hr * 0.05
		draw_circle(Vector2(head_c.x - hr * 0.36, ey), maxf(1.2, hr * 0.11), ArtStyle.sw("deep_navy"))
		draw_circle(Vector2(head_c.x + hr * 0.36, ey), maxf(1.2, hr * 0.11), ArtStyle.sw("deep_navy"))
		# 腮红
		draw_circle(Vector2(head_c.x - hr * 0.55, ey + hr * 0.3), hr * 0.14, ArtStyle.sw("coral", 0.25))
		draw_circle(Vector2(head_c.x + hr * 0.55, ey + hr * 0.3), hr * 0.14, ArtStyle.sw("coral", 0.25))
		if str(look.get("accessory", "")) == "glasses":
			draw_arc(Vector2(head_c.x - hr * 0.36, ey), hr * 0.22, 0, TAU, 16, ArtStyle.sw("ink"), 1.4, true)
			draw_arc(Vector2(head_c.x + hr * 0.36, ey), hr * 0.22, 0, TAU, 16, ArtStyle.sw("ink"), 1.4, true)
		# 外环
		draw_arc(c, r, 0, TAU, 48, ArtStyle.sw("white", 0.16), 1.5, true)
		if ring.a > 0:
			draw_arc(c, r + 1.5, 0, TAU, 48, ring, 2.5, true)
		if ring_value >= 0:
			draw_arc(c, r + 1.5, -PI / 2, -PI / 2 + TAU * clampf(ring_value / 100.0, 0, 1), 48, Palette.level_color(ring_value), 2.5, true)
		if dim:
			draw_circle(c, r, ArtStyle.sw("black", 0.45))
		if badge != "":
			var bs := s * 0.34
			var bp := c + Vector2(r * 0.72, r * 0.72)
			draw_circle(bp, bs / 2 + 1.5, ArtStyle.sw("deep_navy", 0.95))
			var f := UITheme.font()
			var fs := int(bs * 0.78)
			var ts := f.get_string_size(badge, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
			draw_string(f, bp - Vector2(ts.x / 2, -fs * 0.36), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)

	func _cap(hc: Vector2, hr: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in 21:
			var a := PI + PI * i / 20.0
			pts.append(hc + Vector2(cos(a) * hr * 1.06, sin(a) * hr * 1.08 - hr * 0.08))
		pts.append(hc + Vector2(hr * 1.06, hr * 0.1))
		pts.append(hc + Vector2(hr * 0.5, -hr * 0.28))
		pts.append(hc + Vector2(-hr * 0.3, -hr * 0.36))
		pts.append(hc + Vector2(-hr * 1.06, hr * 0.1))
		draw_colored_polygon(pts, col)


# ================================================================ 数字滚动 ====
class Counter extends Label:
	var value := 0.0
	var target := 0.0
	var prefix := ""
	var suffix := ""
	var money := true

	func set_target(v: float) -> void:
		if absf(v - target) < 0.5 and text != "":
			return
		var up := v > target
		target = v
		set_process(true)
		if text != "":
			add_theme_color_override("font_color", Palette.GOOD if up else Palette.BAD)
			var tw := create_tween()
			tw.tween_interval(0.6)
			tw.tween_callback(func(): remove_theme_color_override("font_color"))

	func _process(delta: float) -> void:
		value = lerpf(value, target, clampf(delta * 6.0, 0, 1))
		if absf(value - target) < 0.5:
			value = target
			set_process(false)
		text = prefix + (_fmt(value) if money else str(int(round(value)))) + suffix

	static func _fmt(v: float) -> String:
		var neg := v < 0
		var s := str(int(round(absf(v))))
		var out := ""
		var i := s.length()
		while i > 3:
			out = "," + s.substr(i - 3, 3) + out
			i -= 3
		return ("-" if neg else "") + s.substr(0, i) + out


# ================================================================ 小型折线（sparkline） ====
class Sparkline extends Control:
	var values: Array = []
	var color := Palette.ACCENT

	func _init(c: Color = Palette.ACCENT, sz := Vector2(80, 24)) -> void:
		color = c
		custom_minimum_size = sz
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_values(v: Array) -> void:
		values = v
		queue_redraw()

	func _draw() -> void:
		if values.size() < 2:
			return
		var lo := INF
		var hi := -INF
		for v in values:
			lo = minf(lo, float(v))
			hi = maxf(hi, float(v))
		if hi - lo < 1e-6:
			hi = lo + 1
		var pts := PackedVector2Array()
		for i in values.size():
			pts.append(Vector2(size.x * i / (values.size() - 1.0), size.y - 2 - (float(values[i]) - lo) / (hi - lo) * (size.y - 4)))
		var fill := PackedVector2Array(pts)
		fill.append(Vector2(size.x, size.y))
		fill.append(Vector2(0, size.y))
		draw_colored_polygon(fill, Color(color, 0.12))
		draw_polyline(pts, color, 1.6, true)
		draw_circle(pts[pts.size() - 1], 2.5, color.lightened(0.3))


# ================================================================ 分隔 / 标题 ====
## 小节标题：短色条 + 字 + 渐隐细线
class SectionHeader extends Control:
	var title := ""
	var color := Palette.ACCENT
	var right_text := ""

	func _init(t: String = "", c: Color = Palette.ACCENT, rt: String = "") -> void:
		title = t
		color = c
		right_text = rt
		custom_minimum_size = Vector2(0, 24)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var f := UITheme.font(700)
		var y := size.y / 2.0
		draw_rect(Rect2(0, y - 6, 3, 12), color)
		draw_string(f, Vector2(11, y + 5), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Palette.TEXT)
		var tw := f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var x0 := 11 + tw + 10
		var x1 := size.x
		if right_text != "":
			var fr := UITheme.font(400)
			var rw := fr.get_string_size(right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string(fr, Vector2(size.x - rw, y + 4), right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT_MUTED)
			x1 = size.x - rw - 10
		var n := 12
		for i in n:
			var a := 0.12 * (1.0 - float(i) / n)
			var xa := lerpf(x0, x1, float(i) / n)
			var xb := lerpf(x0, x1, float(i + 1) / n)
			draw_line(Vector2(xa, y), Vector2(xb, y), Color(1, 1, 1, a), 1.0)
