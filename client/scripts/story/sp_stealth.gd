extends "res://scripts/story/set_piece.gd"
## v53 潜入关卡：巡逻机器人带黄色视锥（地面扇形）沿路点巡逻；玩家进入视锥 → 警觉条上涨（离得越近越快），
## 满了 → 被发现（失败 / 或 alarm 模式下转入追逐战斗）。视锥被建筑遮挡时不算（射线检测）。
## 按住 Ctrl 蹲行：更慢但警觉增长 ×0.4。到达 goal 即成功；拾取可选的 intel 情报点加分。
## 参数：guards: [{path: [[x,z],...], speed, range, fov}]  goal: [x,z]  intel: [[x,z],...]  time  s/a/b

var _guards: Array = []      # [{node, cone_mat, path, i, speed, range, fov, alert, look}]
var _goal := Vector3.ZERO
var _goal_node: Node3D
var _intel: Array = []
var _got := 0
var _spotted := 0
var _alert_max := 0.0


func _cone_mesh(r: float, fov_deg: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 16
	var half := deg_to_rad(fov_deg) / 2.0
	for i in seg:
		var a0 := -half + 2.0 * half * i / seg
		var a1 := -half + 2.0 * half * (i + 1) / seg
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(sin(a1) * r, 0, cos(a1) * r))
		st.add_vertex(Vector3(sin(a0) * r, 0, cos(a0) * r))
	return st.commit()


func _build() -> void:
	for g in p.get("guards", []):
		var d: Dictionary = g
		var path: Array = []
		for v in d.get("path", []):
			path.append(vec(v))
		if path.is_empty():
			continue
		var n := Node3D.new()
		add_child(n)
		n.global_position = path[0]
		# 巡逻机器人（圆柱身 + 眼灯）
		FX.cyl(n, 0.35, 0.45, 1.4, Vector3(0, 0.7, 0), FX.mat(ArtStyle.sw("offwhite"), 0.4, 0.0, 0.3), 14)
		FX.sphere(n, 0.32, Vector3(0, 1.55, 0), FX.mat(ArtStyle.sw("graphite"), 0.3), 12)
		var eye_m := FX.mat(Color(1.0, 0.85, 0.2), 0.2, 4.0)
		FX.box(n, Vector3(0.36, 0.08, 0.05), Vector3(0, 1.58, 0.3), eye_m, false)
		var r := float(d.get("range", 9.0))
		var fov := float(d.get("fov", 60.0))
		var cone := MeshInstance3D.new()
		cone.mesh = _cone_mesh(r, fov)
		var cm := StandardMaterial3D.new()
		cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cm.albedo_color = Color(1.0, 0.85, 0.2, 0.22)
		cm.cull_mode = BaseMaterial3D.CULL_DISABLED
		cone.material_override = cm
		cone.position.y = 0.08
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(cone)
		var al := FX.label(n, "", Vector3(0, 2.4, 0), 64, Color(1, 0.8, 0.2), false)
		al.no_depth_test = true
		_guards.append({"node": n, "cone_mat": cm, "eye": eye_m, "path": path, "i": 0, "speed": float(d.get("speed", 1.8)),
			"range": r, "fov": fov, "alert": 0.0, "wait": 0.0, "label": al})
	_goal = vec(p.get("goal", [0, 0]))
	_goal_node = Node3D.new()
	add_child(_goal_node)
	_goal_node.global_position = _goal
	FX.cyl(_goal_node, 1.4, 1.4, 0.05, Vector3(0, 0.05, 0), FX.mat(Color(0.4, 1.0, 0.6), 0.3, 3.0), 24)
	FX.label(_goal_node, "🎯 %s" % str(p.get("goal_name", "目标")), Vector3(0, 2.4, 0), 56, Color(0.7, 1.4, 0.8), false).no_depth_test = true
	for v in p.get("intel", []):
		var ip := vec(v)
		var inode := Node3D.new()
		add_child(inode)
		inode.global_position = ip
		FX.box(inode, Vector3(0.3, 0.05, 0.4), Vector3(0, 0.6, 0), FX.mat(Color(0.5, 0.8, 1.0), 0.3, 2.5), false)
		_intel.append({"node": inode, "pos": ip, "got": false})
	say("避开黄色视线 · 按住 Ctrl 蹲行更隐蔽", 4.0)


func _visible_to(g: Dictionary, pp: Vector3) -> float:
	var n: Node3D = g["node"]
	var to := pp - n.global_position
	to.y = 0
	var d := to.length()
	if d > float(g["range"]) or d < 0.01:
		return 0.0
	var fwd := n.global_basis.z
	var ang := rad_to_deg(fwd.angle_to(to.normalized()))
	if ang > float(g["fov"]) / 2.0:
		return 0.0
	# 遮挡：射线（碰撞层 1 = 建筑 / 地形）
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(n.global_position + Vector3(0, 1.5, 0), pp + Vector3(0, 1.0, 0), 1)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return 0.0
	return 1.0 - d / float(g["range"]) * 0.6


func _extra_status() -> String:
	return "🕵 情报 %d / %d   被发现 %d 次" % [_got, _intel.size(), _spotted]


func _tick(delta: float) -> void:
	var pl := player()
	if pl == null:
		return
	var pp := pl.global_position
	var crouch := Input.is_key_pressed(KEY_CTRL)
	for g in _guards:
		var n: Node3D = g["node"]
		var path: Array = g["path"]
		# 巡逻：到点停 1.2 秒左右张望
		if float(g["wait"]) > 0.0:
			g["wait"] = float(g["wait"]) - delta
			n.rotation.y += sin(t * 1.5) * delta * 0.8
		elif path.size() > 1:
			var goal: Vector3 = path[int(g["i"])]
			var to := goal - n.global_position
			to.y = 0
			if to.length() < 0.3:
				g["i"] = (int(g["i"]) + 1) % path.size()
				g["wait"] = 1.2
			else:
				var alert_k := 0.5 if float(g["alert"]) > 0.3 else 1.0
				n.global_position += to.normalized() * float(g["speed"]) * alert_k * delta
				n.rotation.y = lerp_angle(n.rotation.y, atan2(to.x, to.z), clampf(delta * 4.0, 0.0, 1.0))
		# 视线
		var v := _visible_to(g, pp)
		if v > 0.0:
			g["alert"] = float(g["alert"]) + delta * v * (0.4 if crouch else 1.0) * 1.1
			# 警觉时转头看向玩家
			if float(g["alert"]) > 0.35:
				var tp := pp - n.global_position
				n.rotation.y = lerp_angle(n.rotation.y, atan2(tp.x, tp.z), clampf(delta * 3.0, 0.0, 1.0))
		else:
			g["alert"] = maxf(0.0, float(g["alert"]) - delta * 0.35)
		var a := float(g["alert"])
		_alert_max = maxf(_alert_max, a)
		(g["cone_mat"] as StandardMaterial3D).albedo_color = Color(1.0, 0.85, 0.2, 0.22).lerp(Color(1.0, 0.2, 0.15, 0.4), clampf(a, 0.0, 1.0))
		var lb: Label3D = g["label"]
		lb.text = "❗" if a >= 1.0 else ("❓" if a > 0.2 else "")
		lb.modulate = Color(1, 0.3, 0.2) if a >= 1.0 else Color(1, 0.85, 0.2)
		if a >= 1.0:
			_spotted += 1
			g["alert"] = 0.0
			shake(0.3, 0.3)
			FX.sfx(self, "error")
			if _spotted >= int(p.get("max_spotted", 1)):
				fail(str(p.get("spotted_text", "被发现了！")))
				return
			say("被发现了！快躲起来！", 2.0)
	# 情报
	for it in _intel:
		if not it["got"] and pp.distance_to(it["pos"]) < 1.4:
			it["got"] = true
			_got += 1
			(it["node"] as Node3D).visible = false
			FX.sfx(self, "coin", 1.3)
			big("情报 +1", Color(0.6, 0.9, 1.0), 0.5)
	if pp.distance_to(_goal) < 1.8:
		var left := maxf(0.0, time_limit - t) if time_limit > 0.0 else 30.0
		var ghost := _alert_max < 0.2
		if ghost:
			big("👻 无影之人", Color(0.8, 0.9, 1.0), 1.0)
		win(int(left * 8.0) + _got * 150 + (400 if ghost else 0) - _spotted * 200)
