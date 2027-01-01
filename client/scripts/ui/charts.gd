extends RefCounted
## 自绘图表：折线图、柱状图。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")


class LineChart extends Control:
	var series: Array = []      # [{name, color, values:[float]}]
	var labels: Array = []
	var fmt := "%.0f"
	var title := ""
	var percent := false
	var _hover := -1

	func _init() -> void:
		custom_minimum_size = Vector2(300, 180)
		mouse_filter = Control.MOUSE_FILTER_PASS

	func set_data(s: Array, l: Array = []) -> void:
		series = s
		labels = l
		queue_redraw()

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseMotion:
			var n := _count()
			if n > 1:
				var r := _plot_rect()
				_hover = clampi(roundi((ev.position.x - r.position.x) / r.size.x * (n - 1)), 0, n - 1)
				queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			_hover = -1
			queue_redraw()

	func _count() -> int:
		var n := 0
		for s in series:
			n = maxi(n, (s["values"] as Array).size())
		return n

	func _plot_rect() -> Rect2:
		return Rect2(Vector2(48, 28), size - Vector2(60, 50))

	func _draw() -> void:
		var f := UITheme.font()
		draw_string(f, Vector2(4, 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Palette.TEXT)
		var r := _plot_rect()
		var n := _count()
		var lo := INF
		var hi := -INF
		for s in series:
			for v in s["values"]:
				lo = minf(lo, float(v))
				hi = maxf(hi, float(v))
		if n == 0 or lo == INF:
			draw_string(f, r.position + Vector2(0, r.size.y / 2), "暂无数据（每个游戏日结算一次）", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.TEXT_MUTED)
			return
		if absf(hi - lo) < 1e-6:
			hi += 1.0
			lo -= 1.0
		var pad := (hi - lo) * 0.1
		lo -= pad
		hi += pad
		if lo > 0 and lo < (hi - lo) * 0.6:
			lo = 0
		# 网格
		for i in 5:
			var y := r.position.y + r.size.y * i / 4.0
			draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), ArtStyle.sw("white", 0.05), 1.0)
			var v := hi - (hi - lo) * i / 4.0
			draw_string(f, Vector2(2, y + 4), _fmtv(v), HORIZONTAL_ALIGNMENT_RIGHT, 42, 11, Palette.TEXT_MUTED)
		# 折线
		for s in series:
			var vals: Array = s["values"]
			if vals.size() < 1:
				continue
			var pts := PackedVector2Array()
			for i in vals.size():
				var x := r.position.x + (r.size.x * i / maxf(1.0, n - 1.0))
				var y := r.end.y - (float(vals[i]) - lo) / (hi - lo) * r.size.y
				pts.append(Vector2(x, y))
			var c: Color = s["color"]
			if pts.size() >= 2:
				# 平滑曲线（Catmull-Rom）+ 渐变填充 + 外发光
				var smooth := PackedVector2Array()
				for i in range(pts.size() - 1):
					var p0: Vector2 = pts[maxi(0, i - 1)]
					var p1: Vector2 = pts[i]
					var p2: Vector2 = pts[i + 1]
					var p3: Vector2 = pts[mini(pts.size() - 1, i + 2)]
					for k in 8:
						var t := k / 8.0
						var t2 := t * t
						var t3 := t2 * t
						smooth.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
				smooth.append(pts[pts.size() - 1])
				for band in 6:
					var k0 := band / 6.0
					var poly := PackedVector2Array()
					for p in smooth:
						poly.append(Vector2(p.x, lerpf(p.y, r.end.y, k0)))
					for j in range(smooth.size() - 1, -1, -1):
						poly.append(Vector2(smooth[j].x, lerpf(smooth[j].y, r.end.y, (band + 1) / 6.0)))
					draw_colored_polygon(poly, Color(c, 0.14 * (1.0 - k0)))
				draw_polyline(smooth, Color(c, 0.18), 6.0, true)
				draw_polyline(smooth, c, 2.2, true)
			for p in pts:
				draw_circle(p, 3.0, ArtStyle.sw("black"))
				draw_circle(p, 2.0, c)
		# 图例
		var lx := r.end.x
		for i in range(series.size() - 1, -1, -1):
			var s: Dictionary = series[i]
			var w := f.get_string_size(str(s["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			lx -= w + 18
			draw_rect(Rect2(lx, 8, 8, 8), s["color"])
			draw_string(f, Vector2(lx + 12, 16), str(s["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT_DIM)
		# 悬停
		if _hover >= 0 and n > 1:
			var x := r.position.x + r.size.x * _hover / (n - 1.0)
			draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), ArtStyle.sw("white", 0.25), 1.0)
			var txt := ""
			if _hover < labels.size():
				txt = str(labels[_hover]) + "  "
			for s in series:
				var vals: Array = s["values"]
				if _hover < vals.size():
					txt += "%s %s  " % [s["name"], _fmtv(float(vals[_hover]))]
			var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14
			var bx := clampf(x + 8, r.position.x, r.end.x - tw)
			draw_rect(Rect2(bx, r.position.y + 2, tw, 22), ArtStyle.sw("deep_navy", 0.92))
			draw_string(f, Vector2(bx + 7, r.position.y + 18), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.TEXT)
		if labels.size() > 0:
			draw_string(f, Vector2(r.position.x, r.end.y + 16), str(labels[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT_MUTED)
			draw_string(f, Vector2(r.end.x - 60, r.end.y + 16), str(labels[labels.size() - 1]), HORIZONTAL_ALIGNMENT_RIGHT, 60, 11, Palette.TEXT_MUTED)

	func _fmtv(v: float) -> String:
		if percent:
			return "%.0f%%" % (v * 100)
		if absf(v) >= 10000:
			return "%.1f万" % (v / 10000.0)
		return fmt % v


class BarChart extends Control:
	var items: Array = []    # [{label, value, color}]
	var title := ""
	var unit := ""

	func _init() -> void:
		custom_minimum_size = Vector2(300, 200)

	func set_data(it: Array) -> void:
		items = it
		custom_minimum_size.y = 36 + items.size() * 24
		queue_redraw()

	func _draw() -> void:
		var f := UITheme.font()
		draw_string(f, Vector2(4, 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Palette.TEXT)
		var hi := 1.0
		var lo := 0.0
		for it in items:
			hi = maxf(hi, float(it["value"]))
			lo = minf(lo, float(it["value"]))
		var x0 := 80.0
		var wmax := size.x - x0 - 80
		var zero_x := x0 + (-lo) / (hi - lo) * wmax
		for i in items.size():
			var it: Dictionary = items[i]
			var y := 30 + i * 24
			draw_string(f, Vector2(4, y + 14), str(it["label"]), HORIZONTAL_ALIGNMENT_LEFT, 72, 12, Palette.TEXT_DIM)
			var v := float(it["value"])
			var w := absf(v) / (hi - lo) * wmax
			var c: Color = it.get("color", Palette.ACCENT)
			var rx := zero_x if v >= 0 else zero_x - w
			draw_rect(Rect2(rx, y + 3, maxf(2, w), 15), Color(c, 0.85))
			draw_string(f, Vector2(rx + w + 6 if v >= 0 else zero_x + 6, y + 15), "%s%s" % [_fmt(v), unit], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT)

	func _fmt(v: float) -> String:
		if absf(v) >= 10000:
			return "%.1f万" % (v / 10000.0)
		return "%d" % int(v)
