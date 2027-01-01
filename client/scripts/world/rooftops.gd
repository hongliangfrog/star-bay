extends Node3D
## 屋顶与跑酷地形（v13）：让整座小镇"可以跑上去"。
##  - 每栋建筑一个与外形一致的碰撞盒（顶面 = 屋顶，可站立；侧面 = 墙，可攀爬 / 蹬墙）
##  - 可视的攀爬辅助：雨棚踏板、空调外机、屋顶围边（提示玩家"这里可以上去"）
##  - 屋顶之间的木板桥（相邻、高度相近的建筑）
##  - 飞车跳台（河边 / 广场台阶 / 停车场）
## 程序化生成，建筑变化（新建 / 竣工）时重建。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const SKIP := ["park", "plaza", "parking_lot", "bus_stop", "sports_court", "pocket_park", "metro_station", "train_station", "zoo", "villa"]

var _mat_ledge: StandardMaterial3D
var _mat_ac: StandardMaterial3D
var _mat_plank: StandardMaterial3D
var _mat_ramp: StandardMaterial3D
var ramps: Array = []        # [{pos, dir, len, h}] 供飞车挑战使用


func _ready() -> void:
	_mat_ledge = _m(ArtStyle.sw("offwhite"), 0.8)
	_mat_ac = _m(ArtStyle.sw("silver"), 0.5, 0.4)
	_mat_plank = _m(ArtStyle.sw("wood_light"), 0.8)
	_mat_ramp = _m(ArtStyle.sw("amber"), 0.6)
	State.hello.connect(func(_d): rebuild.call_deferred())
	State.map_changed.connect(func(): rebuild.call_deferred())
	State.building_changed.connect(_on_building)


var _sig: Dictionary = {}


## 只有外形 / 施工状态变化才重建（营业状态、现金等频繁更新不触发）
func _on_building(b: Dictionary) -> void:
	var s := "%s|%s|%s|%s|%s" % [b.get("x"), b.get("z"), b.get("w"), b.get("h"), str(b.get("status", "open")) == "construction"]
	var id := str(b.get("id", ""))
	if _sig.get(id, "") != s:
		_sig[id] = s
		_queue_rebuild()


static func _m(c: Color, r := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	m.metallic = metal
	return m


var _pending := false


func _queue_rebuild() -> void:
	if _pending:
		return
	_pending = true
	get_tree().create_timer(1.0).timeout.connect(func():
		_pending = false
		rebuild())


func rebuild() -> void:
	for c in get_children():
		c.queue_free()
	ramps.clear()
	var tops: Array = []
	for b in State.buildings.values():
		_sig[str(b.get("id", ""))] = "%s|%s|%s|%s|%s" % [b.get("x"), b.get("z"), b.get("w"), b.get("h"), str(b.get("status", "open")) == "construction"]
		if str(b.get("kind", "")) in SKIP or str(b.get("status", "open")) == "construction":
			continue
		var h := float(b.get("h", 8))
		if h < 2.0:
			continue
		var x := float(b["x"])
		var z := float(b["z"])
		var w := float(b["w"])
		var d := float(b["d"])
		_box_collider(Vector3(x, h / 2.0, z), Vector3(w - 0.3, h, d - 0.3))
		tops.append({"x": x, "z": z, "w": w, "d": d, "h": h, "facing": str(b.get("facing", "S"))})
		_climb_aids(x, z, w, d, h, str(b.get("facing", "S")), hash(str(b["id"])))
	_bridges(tops)
	_ramps()


func _box_collider(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	body.global_position = center


func _solid(center: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	add_child(mi)
	mi.global_position = center
	_box_collider(center, size)


## 攀爬辅助：侧墙两个空调外机（踏脚点）+ 屋顶一圈矮围边
func _climb_aids(x: float, z: float, w: float, d: float, h: float, facing: String, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# 侧墙（非正门方向）
	var side_x := facing in ["N", "S"]
	var sgn := 1.0 if rng.randf() < 0.5 else -1.0
	var floors := int(h / 3.0)
	for f in range(1, maxi(2, floors)):
		var y := f * 3.0 - 0.6
		if side_x:
			var px := x + sgn * (w / 2.0 + 0.35)
			var pz := z + rng.randf_range(-d / 4.0, d / 4.0)
			_solid(Vector3(px, y, pz), Vector3(0.7, 0.55, 1.0), _mat_ac)
		else:
			var pz2 := z + sgn * (d / 2.0 + 0.35)
			var px2 := x + rng.randf_range(-w / 4.0, w / 4.0)
			_solid(Vector3(px2, y, pz2), Vector3(1.0, 0.55, 0.7), _mat_ac)
	# 屋顶围边（视觉提示：屋顶可以站人）
	var th := 0.35
	for s in [-1.0, 1.0]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, th, 0.18)
		mi.mesh = bm
		mi.material_override = _mat_ledge
		add_child(mi)
		mi.global_position = Vector3(x, h + th / 2.0, z + s * (d / 2.0 - 0.1))
		var mi2 := MeshInstance3D.new()
		var bm2 := BoxMesh.new()
		bm2.size = Vector3(0.18, th, d)
		mi2.mesh = bm2
		mi2.material_override = _mat_ledge
		add_child(mi2)
		mi2.global_position = Vector3(x + s * (w / 2.0 - 0.1), h + th / 2.0, z)


## 相邻且高度差 < 3 米的屋顶之间架木板桥
func _bridges(tops: Array) -> void:
	for i in tops.size():
		for j in range(i + 1, tops.size()):
			var a: Dictionary = tops[i]
			var b: Dictionary = tops[j]
			if absf(float(a["h"]) - float(b["h"])) > 3.0:
				continue
			var dx := float(b["x"]) - float(a["x"])
			var dz := float(b["z"]) - float(a["z"])
			var gap_x := absf(dx) - (float(a["w"]) + float(b["w"])) / 2.0
			var gap_z := absf(dz) - (float(a["d"]) + float(b["d"])) / 2.0
			var y := minf(float(a["h"]), float(b["h"]))
			if absf(dz) < 3.0 and gap_x > 1.5 and gap_x < 22.0:
				var cx := float(a["x"]) + signf(dx) * (float(a["w"]) / 2.0 + gap_x / 2.0)
				_solid(Vector3(cx, y - 0.1, (float(a["z"]) + float(b["z"])) / 2.0), Vector3(gap_x + 1.0, 0.2, 1.4), _mat_plank)
			elif absf(dx) < 3.0 and gap_z > 1.5 and gap_z < 22.0:
				var cz := float(a["z"]) + signf(dz) * (float(a["d"]) / 2.0 + gap_z / 2.0)
				_solid(Vector3((float(a["x"]) + float(b["x"])) / 2.0, y - 0.1, cz), Vector3(1.4, 0.2, gap_z + 1.0), _mat_plank)


## 飞车跳台：楔形斜坡（旋转的盒子），沿主路方向
func _ramps() -> void:
	var spots := [[Vector3(-10, 0, -80), 0.0], [Vector3(80, 0, -80), 0.0], [Vector3(120, 0, -60), PI / 2], [Vector3(40, 0, 0), PI]]
	for s in spots:
		var p: Vector3 = s[0]
		var yaw: float = s[1]
		var length := 7.0
		var hgt := 2.2
		var ang := atan2(hgt, length)
		var body := StaticBody3D.new()
		body.collision_layer = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var slope := sqrt(length * length + hgt * hgt)
		bs.size = Vector3(4.0, 0.3, slope)
		cs.shape = bs
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = bs.size
		mi.mesh = bm
		mi.material_override = _mat_ramp
		body.add_child(mi)
		add_child(body)
		body.global_position = p + Vector3(0, hgt / 2.0, 0)
		body.rotation = Vector3(ang, yaw, 0)
		# 条纹
		for k in 3:
			var st := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(4.02, 0.32, 0.4)
			st.mesh = sm
			st.material_override = _m(ArtStyle.sw("charcoal"), 0.7)
			body.add_child(st)
			st.position = Vector3(0, 0, -slope / 2.0 + 1.0 + k * 2.2)
		ramps.append({"pos": p, "yaw": yaw, "len": length, "h": hgt})
