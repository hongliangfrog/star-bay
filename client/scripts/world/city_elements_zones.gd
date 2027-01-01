extends RefCounted
## v82（I8，§9.3 L683~684）：城市元素区块级增建——机场跑道 + runway_light 两排整齐化、
## 北环高架两端接地引道。从 city_elements.gd 拆出（"新文件不超过 800 行"，同 I7 交互拆分先例）。
## host（CityElements）提供 _zones / _root / _world_half() / _mk_item()。

const FX := preload("res://scripts/world/fx_util.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var host
var main: Node


func setup(h, m: Node) -> void:
	host = h
	main = m


func build_extras() -> void:
	# v82：_build 末尾调用；跑道与引道不依赖元素清单是否摆满
	_build_runway()
	_build_viaduct_access()


func _geom() -> Dictionary:
	# v82：机场跑道几何（按世界边界收拢后；airport x 向收拢后仅 54 米 → 跑道取 z 向）
	var zn = host._zones.get("airport")
	if not (zn is Dictionary) or not zn.has("rect"):
		return {}
	var rect: Array = zn["rect"]
	var hw: float = host._world_half()
	var x0 := clampf(minf(float(rect[0]), float(rect[2])), -hw, hw)
	var x1 := clampf(maxf(float(rect[0]), float(rect[2])), -hw, hw)
	var z0 := clampf(minf(float(rect[1]), float(rect[3])), -hw, hw)
	var z1 := clampf(maxf(float(rect[1]), float(rect[3])), -hw, hw)
	var len := minf(600.0, z1 - z0)          # v82：⚠ 设计 600×30 在 120×120 区块与世界 ±354 内放不下，收长为区块 z 跨度 120
	if x1 - x0 < 32.0 or len < 20.0:
		return {}
	var zc := (z0 + z1) * 0.5
	return {"cx": (x0 + x1) * 0.5, "z0": zc - len * 0.5, "z1": zc + len * 0.5, "len": len}


func place_runway_lights(e: Dictionary, pl: Dictionary, plan: Array) -> void:
	# v82（§9.3 L684）：跑道灯沿跑道两侧各一排、等距整齐化（替代 zone 随机散布）
	var g := _geom()
	if g.is_empty():
		return
	var n := maxi(2, int(pl.get("count", 24)) / 2)
	for i in n:
		var zz: float = float(g["z0"]) + float(g["len"]) * (float(i) + 0.5) / float(n)
		for sx in [-16.5, 16.5]:             # v82：跑道半宽 15 + 0.5~2 米灯位边距
			plan.append(host._mk_item(e, Vector3(float(g["cx"]) + sx, 0, zz), 0.0))


func _build_runway() -> void:
	# v82（§9.3 L684）：跑道 = FX.box 深灰长条（可走，layer1 碰撞）；色用 ArtStyle road 语义色（零硬编码）
	var g := _geom()
	if g.is_empty():
		return
	# v82：I8 跑道占地登记（含两侧灯位边距），供主文件 _blocked 避让——terminal/客机等不摆进跑道
	host._extra_block.append({"x0": float(g["cx"]) - 18.0, "z0": float(g["z0"]) - 2.0,
		"x1": float(g["cx"]) + 18.0, "z1": float(g["z1"]) + 2.0})
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	host._root.add_child(sb)
	sb.position = Vector3(float(g["cx"]), 0.03, (float(g["z0"]) + float(g["z1"])) * 0.5)
	FX.box(sb, Vector3(30.0, 0.06, float(g["len"])), Vector3.ZERO, ArtStyle.mat("road"))
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(30.0, 0.06, float(g["len"]))
	cs.shape = sh
	sb.add_child(cs)


func _build_viaduct_access() -> void:
	# v82（§9.3 L683"玩家可以步行/开车上去"）：匝道模型只降 1.2 米、低端悬空 8 米，
	# 两端各补一条 40 米接地引道薄板（11.3° 缓坡，layer1 可行走 / 可行驶；车流不走上桥为设计内）
	var zn = host._zones.get("viaduct")
	if not (zn is Dictionary) or not zn.has("path"):
		return
	var pts: Array = zn["path"]
	if pts.size() < 2:
		return
	var a := Vector3(float(pts[0][0]), 0, float(pts[0][1]))
	var b := Vector3(float(pts[1][0]), 0, float(pts[1][1]))
	var h := float(zn.get("height", 9))
	var lo_y := maxf(1.0, h - 1.0)           # v82：匝道低端面高度（m_viaduct_ramp 中心 8.6 ∓ 0.6 → ≈8）
	var run := 40.0                          # v82：引道接地水平长度（坡度 atan(8/40)≈11.3°）
	var m := ArtStyle.mat("pave")            # v82：桥面同色系混凝土
	for i in 2:
		var end_p: Vector3 = a if i == 0 else b
		var other: Vector3 = b if i == 0 else a
		var away := (end_p - other).normalized()   # v82：背离桥体的方向（引道向外下坡）
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		host._root.add_child(sb)
		# v82：引道从匝道低端（end_p + away*20，高 lo_y）下坡到地面（away*60）；中心 away*40、高 lo_y/2
		sb.position = end_p + away * 40.0 + Vector3(0, lo_y * 0.5, 0)
		sb.rotation.y = atan2(away.x, away.z)      # v82：局部 +Z 对齐 away（Basis(Vector3.UP, rot) 同款映射）
		sb.rotation.x = atan2(lo_y, run)           # v82：YXZ 欧拉序下 +Z 端（away 向）朝下
		var l := sqrt(run * run + lo_y * lo_y)
		FX.box(sb, Vector3(12.0, 0.5, l + 0.6), Vector3.ZERO, m)   # v82：宽 12 与桥面一致
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(12.0, 0.5, l + 0.6)
		cs.shape = sh
		sb.add_child(cs)
