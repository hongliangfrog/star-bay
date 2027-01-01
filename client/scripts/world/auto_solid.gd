extends Node
## 1.2 自动补碰撞（用户实机反馈「人能穿过公交车」后的全面排查，扫描工具 debug/clip_audit.gd）：
## 世界建好后扫一遍，「看得见、立在地上（底 < 0.6 m）、比膝盖高（≥ 0.9 m）、主角却能穿过去」的东西，
## 按它自己的朝向补一个静态碰撞盒（第 1 层 = 世界）。规则：
##   · 树（KitTrees / 程序化树）只补树干：半径约 0.3 m 的圆柱，树冠不挡人；
##   · 灌木 / 花丛 / 草（Undergrowth 里 1.2 m 以下）不补，允许走过去；岩石照补；
##   · 水平最长边 > 8 m 的大件不自动补（桥、塔基、平台，自动补容易把路堵死），只计数，见 skipped_big；
##   · 碰撞盒按网格自身包围盒、沿物体朝向放，长宽各缩 10%，避免把门口、路口卡得太死。
## 只对主角生效（居民走服务器寻路，不受物理影响）。冒险停放的节点不处理。
const MASK := 1 | 2
const MAX_FOOT := 8.0
var main: Node
var added := 0
var skipped_big := 0
var _seen := {}
var _root: Node3D
var _body: StaticBody3D          # 所有补的形状挂在同一个静态体上（一个物理对象，比几百个 StaticBody3D 便宜）
var _doors: Array = []
const FACING := {"N": Vector2(0, -1), "S": Vector2(0, 1), "E": Vector2(1, 0), "W": Vector2(-1, 0)}
const DOOR_CLEAR := 2.5          # 门前通道半宽（进门是核心交互）
const BOX_MIN_H := 1.15          # 1.15 m 以下的不补盒子：长椅 / 矮凳要能走到跟前坐下（E 坐下会把人放在坐面前 0.45 m）
var _passes := [5.0, 20.0]     # 世界就绪后 5 秒扫一遍，20 秒再扫一遍（晚挂载的城市元素 / 节庆装饰）
var _t := 0.0


func setup(m: Node) -> void:
	main = m
	name = "AutoSolid"
	_root = Node3D.new()
	_root.name = "AutoSolidBodies"
	m.add_child(_root)
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	_root.add_child(_body)


func _process(delta: float) -> void:
	if _passes.is_empty() or not State.ready_world:
		return
	_t += delta
	if _t >= float(_passes[0]):
		_passes.pop_front()
		var n0 := added
		sweep(main)
		print("[AutoSolid] 补碰撞 %d 个（累计 %d），过大未补 %d" % [added - n0, added, skipped_big])


## 门前通道（与 city_elements._covers_door 同一规则）：门外 12 m、两侧各 2.5 m 内不补
func _near_door(p: Vector3) -> bool:
	if _doors.is_empty():
		for b in State.buildings.values():
			var f: Vector2 = FACING.get(str(b.get("facing", "S")), Vector2(0, 1))
			_doors.append([Vector2(float(b.get("x", 0)) + f.x * float(b.get("w", 0)) / 2.0, float(b.get("z", 0)) + f.y * float(b.get("d", 0)) / 2.0), f])
	var q := Vector2(p.x, p.z)
	for e in _doors:
		var rel: Vector2 = q - (e[0] as Vector2)
		var f: Vector2 = e[1]
		var along := rel.dot(f)
		if along > -1.0 and along < 12.0 and absf(rel.dot(Vector2(-f.y, f.x))) < DOOR_CLEAR:
			return true
	return false


func sweep(root: Node) -> void:
	var space := (main as Node3D).get_world_3d().direct_space_state if main is Node3D else main.get_viewport().world_3d.direct_space_state
	var probe := BoxShape3D.new()
	probe.size = Vector3(0.3, 1.0, 0.3)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = probe
	q.collision_mask = MASK
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not (g is MeshInstance3D or g is MultiMeshInstance3D) or not g.is_visible_in_tree() or _skip(g):
			continue
		var tree := _is_tree(g)
		var under := _in(g, "Undergrowth")
		var items: Array = []      # [世界变换, 局部包围盒]
		if g is MultiMeshInstance3D:
			var mm := (g as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null or mm.instance_count > 6000:
				continue
			var cnt := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			for i in cnt:
				items.append([g.global_transform * mm.get_instance_transform(i), mm.mesh.get_aabb()])
		else:
			var mi := g as MeshInstance3D
			if mi.mesh == null:
				continue
			items.append([g.global_transform, mi.mesh.get_aabb()])
		for it in items:
			var xf: Transform3D = it[0]
			var la: AABB = it[1]
			var wa: AABB = xf * la
			var sz := wa.size
			if sz.y < 0.9 or wa.position.y > 0.6 or wa.position.y < -1.5 or minf(sz.x, sz.z) < 0.45:
				continue
			if under and sz.y < 1.2:
				continue
			var c := wa.get_center()
			var key := "%d_%d_%d" % [roundi(c.x * 2), roundi(c.z * 2), roundi(sz.y * 2)]
			if _seen.has(key):
				continue
			_seen[key] = true
			q.transform = Transform3D(Basis(), Vector3(c.x, wa.position.y + clampf(sz.y * 0.4, 0.4, 1.4), c.z))
			if not space.intersect_shape(q, 1).is_empty():
				continue
			if _near_door(c):
				continue
			if tree:
				_add_trunk(Vector3(xf.origin.x, wa.position.y, xf.origin.z), sz.y)
			elif sz.y < BOX_MIN_H:
				continue
			elif maxf(sz.x, sz.z) > MAX_FOOT and minf(sz.x, sz.z) > 2.0:   # 大平台 / 桥不补；薄而长的（塔腿、立柱、墙）照补
				skipped_big += 1
			else:
				_add_box(xf, la)


func _add_trunk(base: Vector3, h: float) -> void:
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = clampf(h * 0.04, 0.22, 0.45)
	cyl.height = minf(h, 3.0)
	cs.shape = cyl
	_body.add_child(cs)
	cs.global_position = base + Vector3(0, cyl.height / 2.0, 0)
	added += 1


func _add_box(xf: Transform3D, la: AABB) -> void:
	var sc := xf.basis.get_scale()
	var size := Vector3(absf(la.size.x * sc.x) * 0.9, absf(la.size.y * sc.y), absf(la.size.z * sc.z) * 0.9)
	if size.x < 0.2 or size.z < 0.2:
		return
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	cs.shape = bx
	_body.add_child(cs)
	cs.global_transform = Transform3D(xf.basis.orthonormalized(), xf * la.get_center())
	added += 1


static func _in(g: Node, nm: String) -> bool:
	var p := g
	while p != null:
		if String(p.name) == nm:
			return true
		p = p.get_parent()
	return false


static func _is_tree(g: Node) -> bool:
	return g.is_in_group("kit_trees") or _in(g, "KitTrees") or String(g.name).to_lower().contains("tree")


static func _skip(g: Node) -> bool:
	var p := g
	while p != null:
		if p.has_meta("parked") or p.is_in_group("player_avatar"):
			return true
		var nm := String(p.name)
		if nm in ["Characters", "SkyTraffic", "WeatherFX", "Kites", "AmbientLife", "PlayerFX", "Traffic", "Transit", "AutoSolidBodies"] \
				or nm.begins_with("Sky") or nm.begins_with("Interior"):
			return true
		p = p.get_parent()
	return false
