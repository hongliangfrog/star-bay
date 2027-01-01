extends RefCounted
## 1.2 穿模扫描（自动试玩用）：找「看得见、站在地上、比膝盖高，但主角能直接穿过去」的东西。
## 规则：可见 MeshInstance3D / MultiMesh 实例，世界包围盒 高 ≥ 0.9 m、底 < 0.6 m、水平最短边 ≥ 0.45 m、最长边 ≤ 60 m；
## 在包围盒中心、离地 0.4~1.4 m 处用 0.3 m 的小盒做物理查询（掩码 = 主角的 1|2）。查不到 = 能穿过。
## 同一个物体的多个网格按「最近的带脚本 / 有名字的祖先」去重，结果按来源归类计数。
const MASK := 1 | 2


static func run(root: Node, near: Vector3 = Vector3.INF, radius := 1e9, cap := 400) -> Dictionary:
	var space := (root as Node3D).get_world_3d().direct_space_state if root is Node3D else root.get_viewport().world_3d.direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 1.0, 0.3)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = MASK
	q.collide_with_areas = false
	var seen := {}
	var groups := {}
	var samples := []
	var checked := 0
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not (g is MeshInstance3D or g is MultiMeshInstance3D) or not g.is_visible_in_tree() or _skip(g):
			continue
		var boxes: Array = []
		if g is MultiMeshInstance3D:
			var mm := (g as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null or mm.instance_count > 4000:
				continue
			var la := mm.mesh.get_aabb()
			for i in mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count:
				boxes.append(g.global_transform * mm.get_instance_transform(i) * la)
		else:
			boxes.append(g.global_transform * g.get_aabb())
		for bb in boxes:
			var a: AABB = bb
			var sz := a.size
			if sz.y < 0.9 or a.position.y > 0.6 or a.position.y < -1.5 or minf(sz.x, sz.z) < 0.45 or maxf(sz.x, sz.z) > 60.0:
				continue
			var c := a.get_center()
			if near != Vector3.INF and Vector2(c.x, c.z).distance_to(Vector2(near.x, near.z)) > radius:
				continue
			var key := "%d_%d_%d" % [roundi(c.x * 2), roundi(c.z * 2), roundi(sz.y * 2)]
			if seen.has(key):
				continue
			seen[key] = true
			checked += 1
			var y := a.position.y + clampf(sz.y * 0.4, 0.4, 1.4)
			q.transform = Transform3D(Basis(), Vector3(c.x, y, c.z))
			if not space.intersect_shape(q, 1).is_empty():
				continue
			var src := _source(g)
			groups[src] = int(groups.get(src, 0)) + 1
			if samples.size() < cap:
				samples.append({"src": src, "pos": [snappedf(c.x, 0.1), snappedf(c.z, 0.1)], "y0": snappedf(a.position.y, 0.01),
					"size": [snappedf(sz.x, 0.1), snappedf(sz.y, 0.1), snappedf(sz.z, 0.1)]})
	var rows := []
	for k in groups:
		rows.append([k, groups[k]])
	rows.sort_custom(func(x, y): return x[1] > y[1])
	var total := 0
	for r in rows:
		total += int(r[1])
	return {"checked": checked, "walkthrough": total, "by_source": rows, "samples": samples}


## 不算的：人物（居民 / 主角，另有规则）、停放的冒险节点、天空 / 水面 / 特效、UI 里的 3D 预览
static func _skip(g: Node) -> bool:
	var p := g
	while p != null:
		if p.has_meta("parked"):
			return true
		var nm := String(p.name)
		if nm in ["Characters", "SkyTraffic", "WeatherFX", "PostFX", "Kites", "AmbientLife", "PlayerFX", "Rain"] or nm.begins_with("Sky"):
			return true
		if p.is_in_group("player_avatar"):
			return true
		p = p.get_parent()
	return false


static func _source(g: Node) -> String:
	var p := g
	var named := ""
	while p != null and p.get_parent() != null:
		var sc = p.get_script()
		if sc != null and String(sc.resource_path) != "":
			return "%s/%s" % [String(sc.resource_path).get_file().get_basename(), named if named != "" else String(g.name)]
		if named == "" and not String(p.name).begins_with("@") and not String(p.name).contains("MeshInstance"):
			named = String(p.name)
		p = p.get_parent()
	return named if named != "" else String(g.name)
