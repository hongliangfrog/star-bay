extends Node3D
## v72 城市跑酷线路：按 State.buildings 屋顶自动生成 3 条线路（新手 / 进阶 / 屋脊之王），起点地面发光旗帜，E 开跑。
## 光环在屋顶上方 1.5m，依次穿过；每穿过一个 +1.5 秒（时间奖励）；流畅连击额外加分；到终点结算 S/A/B/C，最佳纪录 user://routes.json。
## 与剧情 sp_parkour 相互独立（这是自由玩法）；跑的时候按 Esc 放弃。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const SAVE := "user://routes.json"
const SKIP := ["park", "plaza", "parking_lot", "bus_stop", "sports_court", "pocket_park", "zoo", "villa", "metro_station", "train_station"]

var main: Node
var routes: Array = []        # [{id, name, pts:[Vector3], start, time, par}]
var _flags: Array = []
var _cur := -1
var _i := 0
var _t := 0.0
var _left := 0.0
var _flow := 0
var _rings: Array = []
var _hud: Label
var _layer: CanvasLayer
var _label: Label3D
var _built_sig := ""
var _save: Dictionary = {}
var _rebuild_t := 0.0


func setup(m: Node) -> void:
	main = m
	name = "CityRoutes"
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false
	_layer = CanvasLayer.new()
	_layer.layer = 6
	add_child(_layer)
	_hud = Label.new()
	_hud.anchor_left = 0.5
	_hud.anchor_right = 0.5
	_hud.offset_left = -300
	_hud.offset_right = 300
	_hud.offset_top = 70
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.add_theme_font_size_override("font_size", 30)
	_hud.add_theme_constant_override("outline_size", 8)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.visible = false
	_layer.add_child(_hud)


# ================================================================ 生成 ====
func _tops() -> Array:
	var out: Array = []
	for b in State.buildings.values():
		if str(b.get("kind", "")) in SKIP or str(b.get("status", "open")) == "construction":
			continue
		var h := float(b.get("h", 8))
		if h < 3.0:
			continue
		out.append({"p": Vector3(float(b["x"]), h, float(b["z"])), "h": h})
	return out


## 贪心链：从起点出发，每次挑 8~22m 内、高度差 ≤ max_dh 的最近未用屋顶
func _chain(tops: Array, start: Dictionary, n: int, max_dh: float) -> Array:
	var pts: Array = [start["p"]]
	var used := {str(start["p"]): true}
	var cur: Vector3 = start["p"]
	for k in n - 1:
		var best = null
		var bd := 1e9
		for t in tops:
			var p: Vector3 = t["p"]
			if used.has(str(p)):
				continue
			var dxz := Vector2(p.x - cur.x, p.z - cur.z).length()
			if dxz < 8.0 or dxz > 22.0 or absf(p.y - cur.y) > max_dh:
				continue
			if dxz < bd:
				bd = dxz
				best = p
		if best == null:
			break
		pts.append(best)
		used[str(best)] = true
		cur = best
	return pts


func _generate() -> void:
	for f in _flags:
		(f as Node).queue_free()
	_flags.clear()
	routes.clear()
	var tops := _tops()
	if tops.size() < 6:
		return
	tops.sort_custom(func(a, b): return float(a["h"]) < float(b["h"]))
	var defs := [["rookie", "🟢 新手线 · 小楼跳跳", 0.15, 6, 4.0], ["pro", "🟡 进阶线 · 商业街飞檐", 0.5, 8, 7.0], ["king", "🔴 屋脊之王", 0.9, 10, 14.0]]
	for d in defs:
		var start: Dictionary = tops[clampi(int(tops.size() * float(d[2])), 0, tops.size() - 1)]
		var pts := _chain(tops, start, int(d[3]), float(d[4]))
		if pts.size() < 4:
			continue
		var ring_pts: Array = []
		for p in pts:
			ring_pts.append((p as Vector3) + Vector3(0, 1.5, 0))
		var first: Vector3 = pts[0]
		var ground := Vector3(first.x + 6.0, 0.2, first.z + 6.0)
		var par := 0.0
		for i in range(1, ring_pts.size()):
			par += (ring_pts[i] as Vector3).distance_to(ring_pts[i - 1]) / 7.0
		par += first.y / 3.0 + 4.0          # 爬上第一栋楼
		routes.append({"id": d[0], "name": d[1], "pts": ring_pts, "start": ground, "par": par})
		_flag(ground, str(d[1]))


func _flag(p: Vector3, title: String) -> void:
	var n := Node3D.new()
	add_child(n)
	n.global_position = p
	FX.cyl(n, 0.05, 0.06, 3.2, Vector3(0, 1.6, 0), FX.mat(ArtStyle.sw("silver"), 0.3, 0.0, 0.8), 6)
	var col := Color(0.3, 1.0, 0.5) if title.begins_with("🟢") else (Color(1.0, 0.85, 0.3) if title.begins_with("🟡") else Color(1.0, 0.35, 0.3))
	var fm := FX.mat(col, 0.5, 1.5)
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fl := FX.box(n, Vector3(1.0, 0.6, 0.02), Vector3(0.52, 2.85, 0), fm, false)
	fl.name = "Cloth"
	var ring := FX.cyl(n, 1.4, 1.4, 0.03, Vector3(0, 0.03, 0), FX.mat(col, 0.3, 2.0), 24)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	FX.label(n, "🏃 " + title, Vector3(0, 3.8, 0), 44, col * 1.3)
	_flags.append(n)


# ================================================================ 进行 ====
func running() -> bool:
	return _cur >= 0


func _start(i: int) -> void:
	_cur = i
	_i = 0
	_t = 0.0
	_flow = 0
	var r: Dictionary = routes[i]
	_left = float(r["par"]) * 1.25
	for x in _rings:
		(x as Node).queue_free()
	_rings.clear()
	for k in (r["pts"] as Array).size():
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 1.5
		tm.outer_radius = 1.75
		tm.rings = 32
		tm.ring_segments = 6
		mi.mesh = tm
		mi.material_override = FX.mat(Color(0.4, 0.9, 1.0) if k < (r["pts"] as Array).size() - 1 else Color(1.0, 0.85, 0.3), 0.3, 3.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = r["pts"][k]
		mi.rotation.x = PI / 2
		_rings.append(mi)
	var pl := FX.player(main)
	if pl and pl.has_signal("flow_combo") and not pl.flow_combo.is_connected(_on_flow):
		pl.flow_combo.connect(_on_flow)
	_hud.visible = true
	Music.force("boss")
	State.toast.emit("🏃 %s 开跑！先爬上第一栋楼（Esc 放弃）" % str(r["name"]), "info")
	Juice.play("win")


func _on_flow(chain: int, _score: int) -> void:
	if _cur >= 0:
		_flow = maxi(_flow, chain)


func _end(ok: bool) -> void:
	var r: Dictionary = routes[_cur]
	_cur = -1
	_hud.visible = false
	Music.release()
	for x in _rings:
		(x as Node).queue_free()
	_rings.clear()
	if not ok:
		State.toast.emit("⏱ 超时 / 放弃了，下次再来", "info")
		return
	var par := float(r["par"])
	var grade := "S" if _t < par * 0.8 else ("A" if _t < par else ("B" if _t < par * 1.25 else "C"))
	var key := str(r["id"])
	var prev: Dictionary = _save.get(key, {})
	var best := float(prev.get("t", 1e9))
	var nb := _t < best
	if nb:
		_save[key] = {"t": _t, "grade": grade, "flow": _flow}
		FX.write_json(SAVE, _save)
	State.toast.emit("🏁 %s 完成！用时 %.1f 秒 · 评级 %s · 最高流畅 ×%d%s" % [str(r["name"]), _t, grade, _flow, " · 🆕 个人纪录！" if nb else ""], "ok")
	Juice.play("chapter" if grade == "S" else "win")
	if grade == "S":
		Juice.slowmo(0.4, 0.6)
	FX.ping(main, "route_" + key)
	FX.stamp_check(main)


func key(k: int) -> bool:
	if _cur < 0:
		return false
	if k == KEY_ESCAPE:
		_end(false)
		return true
	return false


func try_interact() -> bool:
	if _cur >= 0:
		return false
	var p := FX.player(main)
	if p == null:
		return false
	for i in routes.size():
		if p.global_position.distance_to(routes[i]["start"]) < 2.5:
			_start(i)
			return true
	return false


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	_rebuild_t -= delta
	if _rebuild_t <= 0.0 and _cur < 0:
		_rebuild_t = 10.0
		var sig := str(State.buildings.size())
		if sig != _built_sig:
			_built_sig = sig
			_generate()
	var t := Time.get_ticks_msec() / 1000.0
	for f in _flags:
		var cl := (f as Node3D).get_node_or_null("Cloth") as Node3D
		if cl:
			cl.rotation.y = sin(t * 3.0 + (f as Node3D).position.x) * 0.25
	if _cur >= 0:
		_t += delta
		_left -= delta
		var r: Dictionary = routes[_cur]
		var pts: Array = r["pts"]
		for k in _rings.size():
			var mi: MeshInstance3D = _rings[k]
			mi.visible = k >= _i and k <= _i + 2
			mi.rotation.y = t * 1.5
			mi.scale = Vector3.ONE * (1.0 + (0.15 * sin(t * 6.0) if k == _i else 0.0))
		var p := FX.player(main)
		if p and p.global_position.distance_to(pts[_i]) < 2.4:
			_i += 1
			_left += 1.5
			Juice.play("coin", 1.0 + _i * 0.05)
			Juice.sparkle(p.global_position + Vector3(0, 1, 0), Color(0.5, 0.9, 1.0))
			if _i >= pts.size():
				_end(true)
				return
		_hud.text = "🏃 %s   %d / %d   ⏱ %.1f   剩余 %.1f" % [str(r["name"]), _i, pts.size(), _t, maxf(0.0, _left)]
		_hud.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3) if _left < 5.0 else Color(1, 1, 1))
		if _left <= 0.0:
			_end(false)
		return
	_label.visible = false
	var pl := FX.player(main)
	if pl:
		for r in routes:
			if pl.global_position.distance_to(r["start"]) < 2.5:
				var best: Dictionary = _save.get(str(r["id"]), {})
				_label.text = "🏃 E 开跑 · 标准 %.0f 秒%s" % [float(r["par"]), (" · 最佳 %.1f（%s）" % [float(best["t"]), str(best["grade"])]) if not best.is_empty() else ""]
				_label.global_position = (r["start"] as Vector3) + Vector3(0, 4.4, 0)
				_label.visible = true
