extends "res://scripts/story/set_piece.gd"
## v47 跑酷关卡：按顺序穿过发光光环（可以在屋顶 / 半空），跑酷动作（player.flow_combo）加分。
## 参数：rings: [[x,z,y],...]  time  radius(默认 2.2)  s/a/b
## 评分 = 剩余秒 × 20 + 跑酷连击分 + 每环 50

var _rings: Array = []          # [{node, pos}]
var _i := 0
var _score := 0
var _combo := 0
var _arrow: Label3D
var _radius := 2.2


func _build() -> void:
	_radius = float(p.get("radius", 2.2))
	var pts: Array = p.get("rings", [])
	for i in pts.size():
		var pos := vec(pts[i])
		var n := Node3D.new()
		add_child(n)
		n.global_position = pos
		var col := Color.from_hsv(0.52 + 0.3 * i / maxf(1.0, pts.size() - 1), 0.75, 1.0)
		var tor := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = _radius - 0.25
		tm.outer_radius = _radius
		tm.rings = 32
		tm.ring_segments = 8
		tor.mesh = tm
		tor.material_override = FX.mat(col, 0.3, 3.0)
		tor.rotation.x = PI / 2
		tor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(tor)
		var num := FX.label(n, str(i + 1), Vector3(0, _radius + 0.6, 0), 72, col * 1.6, false)
		num.no_depth_test = true
		_rings.append({"node": n, "pos": pos, "mesh": tor})
	# 朝向下一环
	for i in _rings.size() - 1:
		var a: Vector3 = _rings[i]["pos"]
		var b: Vector3 = _rings[i + 1]["pos"]
		var dir := b - a
		(_rings[i]["node"] as Node3D).rotation.y = atan2(dir.x, dir.z)
	_arrow = FX.label(self, "▼", Vector3.ZERO, 96, Color(1.0, 0.9, 0.4) * 1.5, false)
	_arrow.no_depth_test = true
	var pl := player()
	if pl and pl.has_signal("flow_combo"):
		pl.flow_combo.connect(_on_flow)
	_refresh()


func _on_flow(chain: int, score: int) -> void:
	if not running:
		return
	_combo = chain
	_score += score
	if chain >= 3:
		big("连击 ×%d" % chain, Color(0.6, 1.0, 1.0), 0.6)


func _refresh() -> void:
	for i in _rings.size():
		var n: Node3D = _rings[i]["node"]
		n.visible = i >= _i and i <= _i + 2
		n.scale = Vector3.ONE * (1.0 if i == _i else 0.7)


func _extra_status() -> String:
	return "光环 %d / %d   分数 %d%s" % [_i, _rings.size(), _score, ("   连击 ×%d" % _combo) if _combo >= 2 else ""]


func _tick(delta: float) -> void:
	var pl := player()
	if pl == null or _i >= _rings.size():
		return
	var r: Dictionary = _rings[_i]
	var pos: Vector3 = r["pos"]
	(r["node"] as Node3D).rotation.z = sin(t * 3.0) * 0.1
	_arrow.global_position = pos + Vector3(0, _radius + 2.0 + sin(t * 4.0) * 0.3, 0)
	if pl.global_position.distance_to(pos) < _radius + 0.4 or (pl.global_position + Vector3(0, 1, 0)).distance_to(pos) < _radius + 0.4:
		_i += 1
		_score += 50
		FX.sfx(self, "coin", 1.0 + _i * 0.05)
		Juice.sparkle(pos, ArtStyle.sw("gold"))
		if _i >= _rings.size():
			slowmo(0.6, 0.3)
			var left := maxf(0.0, time_limit - t) if time_limit > 0.0 else 0.0
			win(_score + int(left * 20.0))
			return
		_refresh()
