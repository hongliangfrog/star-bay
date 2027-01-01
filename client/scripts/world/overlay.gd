extends Node3D
## 城市信息视图（v9，对标天际线）：V 键循环 幸福度 → 地价 → 服务覆盖 → 建设 → 人口密度 → 关闭。
## 建筑位置画热力柱（颜色 = 数值，红 → 黄 → 绿），服务覆盖画地面半透明圆；右上角显示图例。

const ArtStyle := preload("res://scripts/core/art_style.gd")
signal mode_changed(mode: String, title: String)

const MODES := [["happiness", "幸福度"], ["land", "地价"], ["service", "服务覆盖"], ["construction", "建设"], ["density", "人口密度"]]

var mode := ""
var _root: Node3D
var _idx := -1


func cycle() -> void:
	_idx += 1
	if _idx >= MODES.size():
		_idx = -1
		mode = ""
		_clear()
		mode_changed.emit("", "")
		return
	mode = MODES[_idx][0]
	mode_changed.emit(mode, MODES[_idx][1])
	TownClient.request("get_view", {"system": "life", "name": "overlay", "args": {"mode": mode}}, func(m):
		if m.get("data") is Dictionary and str(m["data"].get("mode", "")) == mode:
			_draw(m["data"]))


func _clear() -> void:
	if _root:
		_root.queue_free()
		_root = null


static func heat(v: float) -> Color:
	v = clampf(v, 0.0, 1.0)
	if v < 0.5:
		return ArtStyle.sw("signal_red").lerp(Color(0.98, 0.85, 0.2), v * 2.0)
	return Color(0.98, 0.85, 0.2).lerp(ArtStyle.sw("neon_green"), (v - 0.5) * 2.0)


func _mat(c: Color, a: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c, a)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _draw(d: Dictionary) -> void:
	_clear()
	_root = Node3D.new()
	add_child(_root)
	var vals: Dictionary = d.get("values", {})
	for bid in vals:
		var b: Dictionary = State.buildings.get(bid, {})
		if b.is_empty():
			continue
		var v := float(vals[bid])
		var h := maxf(4.0, float(b.get("h", 8))) + 2.0
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(float(b.get("w", 10)) + 1.0, h, float(b.get("d", 10)) + 1.0)
		mi.mesh = bm
		mi.material_override = _mat(heat(v) if mode != "construction" else ArtStyle.sw("cyan"), 0.42)
		mi.position = Vector3(float(b["x"]), h / 2, float(b["z"]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_root.add_child(mi)
		var l := Label3D.new()
		l.text = "%d%%" % int(v * 100) if mode != "construction" else ("🏗" if v >= 1.0 else "🤖")
		l.font_size = 64
		l.pixel_size = 0.03
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.position = mi.position + Vector3(0, h / 2 + 3, 0)
		_root.add_child(l)
	var kcols := {"school": ArtStyle.sw("blue"), "hospital": ArtStyle.sw("red"), "clinic": ArtStyle.sw("coral"), "park": ArtStyle.sw("neon_green"),
		"pocket_park": ArtStyle.sw("neon_green"), "bus_stop": ArtStyle.sw("blue"), "metro_station": ArtStyle.sw("neon_violet"), "police": ArtStyle.sw("neon_violet"),
		"fire_station": ArtStyle.sw("orange"), "library": ArtStyle.sw("gold"), "sky_garden": ArtStyle.sw("neon_green"), "kindergarten": ArtStyle.sw("lamp_warm")}
	for c in d.get("circles", []):
		var mi2 := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = float(c["r"])
		cm.bottom_radius = float(c["r"])
		cm.height = 0.3
		cm.radial_segments = 48
		mi2.mesh = cm
		mi2.material_override = _mat(kcols.get(str(c.get("kind", "")), ArtStyle.sw("lamp_cool")), 0.16)
		mi2.position = Vector3(float(c["x"]), 0.5, float(c["z"]))
		mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_root.add_child(mi2)
