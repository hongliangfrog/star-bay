extends Control
## 关系网络力导向图：节点 = 居民（颜色来自服装），边 = 关系（颜色 = 好感，粗细 = 熟悉度，粉色 = 恋爱）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

signal node_clicked(id: String)

var nodes: Array = []
var edges: Array = []
var pos: Dictionary = {}
var vel: Dictionary = {}
var _drag := ""
var _hover := ""
var _settle := 0.0


func set_graph(g: Dictionary) -> void:
	nodes = g.get("nodes", [])
	edges = g.get("edges", [])
	var c := size / 2.0
	var i := 0
	for n in nodes:
		var nid := str(n["id"])
		if not pos.has(nid):
			var a := TAU * i / maxf(1, nodes.size())
			pos[nid] = c + Vector2(cos(a), sin(a)) * minf(size.x, size.y) * 0.3
			vel[nid] = Vector2.ZERO
		i += 1
	_settle = 6.0
	queue_redraw()


func _process(delta: float) -> void:
	if _settle <= 0.0 or nodes.is_empty():
		return
	_settle -= delta
	var c := size / 2.0
	var k := minf(size.x, size.y) * 0.22
	var force: Dictionary = {}
	for n in nodes:
		force[str(n["id"])] = (c - pos[str(n["id"])]) * 0.02
	for i in nodes.size():
		var a := str(nodes[i]["id"])
		for j in range(i + 1, nodes.size()):
			var b := str(nodes[j]["id"])
			var d: Vector2 = pos[a] - pos[b]
			var l := maxf(8.0, d.length())
			var f := d / l * (k * k / l) * 0.06
			force[a] += f
			force[b] -= f
	for e in edges:
		var a := str(e["a"])
		var b := str(e["b"])
		if not pos.has(a) or not pos.has(b):
			continue
		var d: Vector2 = pos[b] - pos[a]
		var l := maxf(1.0, d.length())
		var strength := 0.3 + float(e.get("familiarity", 0)) / 100.0 + maxf(0.0, float(e.get("affinity", 0))) / 150.0
		var ideal := k * (1.4 - strength * 0.6)
		var f := d / l * (l - ideal) * 0.015 * strength
		force[a] += f
		force[b] -= f
	for n in nodes:
		var nid := str(n["id"])
		if nid == _drag:
			continue
		vel[nid] = (vel[nid] + force[nid]) * 0.82
		pos[nid] += vel[nid] * delta * 60.0
		pos[nid] = pos[nid].clamp(Vector2(30, 30), size - Vector2(30, 30))
	queue_redraw()


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_drag = _hit(ev.position)
			if _drag != "" and ev.double_click:
				node_clicked.emit(_drag)
		else:
			if _drag != "":
				_settle = 2.0
			_drag = ""
	elif ev is InputEventMouseMotion:
		if _drag != "":
			pos[_drag] = ev.position
			_settle = 1.0
			queue_redraw()
		else:
			var h := _hit(ev.position)
			if h != _hover:
				_hover = h
				queue_redraw()


func _hit(p: Vector2) -> String:
	for n in nodes:
		var nid := str(n["id"])
		if pos.has(nid) and (pos[nid] as Vector2).distance_to(p) < 22:
			return nid
	return ""


func _draw() -> void:
	var f := UITheme.font()
	var fb := UITheme.font_bold()
	for e in edges:
		var a := str(e["a"])
		var b := str(e["b"])
		if not pos.has(a) or not pos.has(b):
			continue
		var aff := float(e.get("affinity", 0))
		var fam := float(e.get("familiarity", 0))
		var col := Palette.valence_color(aff / 60.0)
		if float(e.get("romance", 0)) > 40 or str(e.get("tag")) in ["恋人", "配偶"]:
			col = Palette.LOVE
		var hl := _hover != "" and (a == _hover or b == _hover)
		var alpha := 0.18 + fam / 160.0
		if _hover != "" and not hl:
			alpha *= 0.25
		draw_line(pos[a], pos[b], Color(col, clampf(alpha, 0.05, 0.9)), 1.0 + fam / 25.0, true)
		if hl:
			var mid: Vector2 = (pos[a] + pos[b]) / 2
			var tag := str(e.get("tag", ""))
			var tw := f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_rect(Rect2(mid - Vector2(tw / 2 + 5, 9), Vector2(tw + 10, 18)), ArtStyle.sw("deep_navy", 0.85))
			draw_string(f, mid + Vector2(-tw / 2, 4), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col.lightened(0.3))
	for n in nodes:
		var nid := str(n["id"])
		if not pos.has(nid):
			continue
		var p: Vector2 = pos[nid]
		var c := Palette.hexc(n.get("color"), Palette.ACCENT)
		var r := 14.0 + float(n.get("happiness", 50)) / 20.0
		var dim := _hover != "" and nid != _hover and not _connected(nid, _hover)
		var a := 0.35 if dim else 1.0
		draw_circle(p, r + 3, Color(1, 1, 1, 0.15 * a))
		draw_circle(p, r, Color(c, a))
		var nm := str(n.get("name", ""))
		var w := fb.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(fb, p + Vector2(-w / 2, r + 16), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(Palette.TEXT, a))
		if nid == _hover:
			var job := str(n.get("job", ""))
			var jw := f.get_string_size(job, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string(f, p + Vector2(-jw / 2, r + 30), job, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT_DIM)
	draw_string(f, Vector2(10, size.y - 10), "拖拽节点调整布局 · 双击查看居民 · 线越粗越熟悉 · 绿=好感 红=敌意 粉=恋爱", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT_MUTED)


func _connected(a: String, b: String) -> bool:
	for e in edges:
		if (str(e["a"]) == a and str(e["b"]) == b) or (str(e["a"]) == b and str(e["b"]) == a):
			return true
	return false


