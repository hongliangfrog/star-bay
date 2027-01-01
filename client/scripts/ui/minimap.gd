extends Control
## 小地图：道路、建筑、居民点、镜头位置。点击跳转。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")

signal jump(pos: Vector3)

var cam_focus := Vector3.ZERO
var cam_yaw := 0.0
var world_size := 400.0
var _acc := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(200, 200)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(delta: float) -> void:
	_acc += delta
	if _acc > 0.1:
		_acc = 0.0
		queue_redraw()


func _w2m(x: float, z: float) -> Vector2:
	var s := size.x / (world_size + 40.0)
	return size / 2.0 + Vector2(x, z) * s


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var s := size.x / (world_size + 40.0)
		var p: Vector2 = (ev.position - size / 2.0) / s
		jump.emit(Vector3(p.x, 0, p.y))
		accept_event()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, ArtStyle.sw("ink", 0.85))
	var m: Dictionary = State.map
	if m.is_empty():
		return
	world_size = float(m.get("size", 400))
	var s := size.x / (world_size + 40.0)
	for z in m.get("zones", []):
		var rc: Array = z["rect"]
		var a := _w2m(float(rc[0]), float(rc[1]))
		var b := _w2m(float(rc[2]), float(rc[3]))
		var c := Palette.hexc(z.get("color", "#888888"))
		draw_rect(Rect2(a, b - a), Color(c.darkened(0.55), 0.8))
	var roads: Dictionary = m.get("roads", {})
	for rv in roads.get("vertical", []):
		var a := _w2m(float(rv["x"]), float(rv["span"][0]))
		var b := _w2m(float(rv["x"]), float(rv["span"][1]))
		draw_line(a, b, ArtStyle.sw("gray"), maxf(1.5, float(rv["width"]) * s))
	for rh in roads.get("horizontal", []):
		var a := _w2m(float(rh["span"][0]), float(rh["z"]))
		var b := _w2m(float(rh["span"][1]), float(rh["z"]))
		draw_line(a, b, ArtStyle.sw("gray"), maxf(1.5, float(rh["width"]) * s))
	for b in State.buildings.values():
		var k := str(b.get("kind", ""))
		var c: Color
		if k == "park":
			c = ArtStyle.sw("leaf")
		elif k == "plaza":
			c = ArtStyle.sw("gray")
		else:
			var cols: Array = Palette.KIND_COLORS.get(k, [ArtStyle.sw("silver")])
			c = cols[0]
		if str(b.get("status", "open")) == "construction":
			c = ArtStyle.sw("amber")
		elif str(b.get("status", "open")) == "closed":
			c = c.darkened(0.6)
		var p := _w2m(float(b["x"]) - float(b["w"]) / 2, float(b["z"]) - float(b["d"]) / 2)
		draw_rect(Rect2(p, Vector2(float(b["w"]), float(b["d"])) * s), c)
	# v29.1：静态地标（城堡 / 博物馆 / 展览馆 / 大学 / 美术馆）+ v27 海滨（沙滩 / 海面）
	var Pois = load("res://scripts/world/map_pois.gd")
	for area in Pois.areas():
		var a0 := _w2m(float(area["x0"]), float(area["z0"]))
		var a1 := _w2m(float(area["x1"]), float(area["z1"]))
		draw_rect(Rect2(a0, a1 - a0), area["color"])
	for poi in Pois.landmarks():
		var p0 := _w2m(float(poi["x"]) - float(poi["w"]) / 2, float(poi["z"]) - float(poi["d"]) / 2)
		draw_rect(Rect2(p0, Vector2(float(poi["w"]), float(poi["d"])) * s), poi["color"])
		draw_rect(Rect2(p0, Vector2(float(poi["w"]), float(poi["d"])) * s), ArtStyle.sw("gold", 0.9), false, 1.0)
	for a in State.agents.values():
		var pp: Array = a.get("pos", [0, 0])
		var p := _w2m(float(pp[0]), float(pp[1]))
		var look: Dictionary = State.appearance.get(str(a["id"]), {})
		var col := Palette.hexc(look.get("top"), Palette.ACCENT)
		if str(a["id"]) == State.selected:
			draw_circle(p, 5.0, Color.WHITE)
		draw_circle(p, 3.2, col.lightened(0.2))
	# 镜头
	var cp := _w2m(cam_focus.x, cam_focus.z)
	var dir := Vector2(sin(cam_yaw + PI), cos(cam_yaw + PI))
	draw_circle(cp, 4.0, Color(Palette.ACCENT, 0.9))
	draw_line(cp, cp + dir * 14.0, Palette.ACCENT, 2.0)
	draw_rect(r, ArtStyle.sw("white", 0.12), false, 1.0)


