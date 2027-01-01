extends RefCounted
## v26 资产套件库：CC0 模型（Kenney / KayKit，见 client/assets/LICENSES.md）的加载、缓存、尺寸适配与网格提取。
##  - scene(path)            PackedScene（缓存；不存在返回 null，调用方回落到程序化外观）
##  - make(path, size, mode) 实例化并适配到目标尺寸：mode = "fit"（等比塞进 size）/ "height"（按 size.y 等比）/ "stretch"
##  - meshes(path)           提取 [[Mesh, Transform3D(相对根), 材质数组], ...]，供 MultiMesh 批量绘制
##  - aabb(path)             模型包围盒（缓存）
## 统一约定：模型正面朝 +Z（Kenney / KayKit 默认），原点在底面中心（这里按包围盒自动对齐，不依赖源文件）。

const ROOT := "res://assets/kit/"

static var _scenes: Dictionary = {}
static var _missing: Dictionary = {}
static var _aabbs: Dictionary = {}
static var _meshes: Dictionary = {}
static var enabled := true


static func path(pack: String, name: String) -> String:
	var ext := ".gltf" if pack.begins_with("kaykit") else ".glb"
	return ROOT + pack + "/" + name + ext


static func has(p: String) -> bool:
	return scene(p) != null


static func scene(p: String) -> PackedScene:
	if not enabled or p == "" or _missing.has(p):
		return null
	if _scenes.has(p):
		return _scenes[p]
	if not ResourceLoader.exists(p):
		_missing[p] = true
		return null
	var r = load(p)
	if r is PackedScene:
		_scenes[p] = r
		return r
	_missing[p] = true
	return null


## 模型包围盒（在模型根坐标系下）
static func aabb(p: String) -> AABB:
	if _aabbs.has(p):
		return _aabbs[p]
	var box := AABB()
	for e in meshes(p):
		var a: AABB = (e[1] as Transform3D) * (e[0] as Mesh).get_aabb()
		box = a if box.size == Vector3.ZERO else box.merge(a)
	_aabbs[p] = box
	return box


## 提取网格：[[mesh, xform, [surface materials]], ...]
static func meshes(p: String) -> Array:
	if _meshes.has(p):
		return _meshes[p]
	var out: Array = []
	var ps := scene(p)
	if ps == null:
		return out
	var inst := ps.instantiate()
	_collect(inst, Transform3D.IDENTITY, out)
	inst.free()
	_meshes[p] = out
	return out


static func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		var mats: Array = []
		for i in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(i)
			mats.append(m if m else mi.mesh.surface_get_material(i))
		out.append([mi.mesh, t, mats])
	for c in n.get_children():
		_collect(c, t, out)


## 实例化并适配尺寸。size 的某分量 <= 0 表示不约束。返回 Node3D（原点 = 底面中心），失败返回 null
static func make(p: String, size: Vector3, mode := "fit") -> Node3D:
	var ps := scene(p)
	if ps == null:
		return null
	var inst: Node3D = ps.instantiate()
	var root := Node3D.new()
	root.name = "Kit_" + p.get_file().get_basename()
	root.add_child(inst)
	var a := aabb(p)
	if a.size.x < 0.001 or a.size.y < 0.001:
		return root
	var k := scale_for(a, size, mode)
	inst.scale = k
	inst.position = -Vector3((a.position.x + a.size.x / 2) * k.x, a.position.y * k.y, (a.position.z + a.size.z / 2) * k.z)
	root.set_meta("kit_size", a.size * k)
	return root


static func scale_for(a: AABB, size: Vector3, mode: String) -> Vector3:
	match mode:
		"height":
			var s := size.y / maxf(a.size.y, 0.001)
			return Vector3.ONE * s
		"stretch":
			return Vector3(size.x / maxf(a.size.x, 0.001) if size.x > 0 else 1.0,
				size.y / maxf(a.size.y, 0.001) if size.y > 0 else 1.0,
				size.z / maxf(a.size.z, 0.001) if size.z > 0 else 1.0)
		_:
			var k := INF
			if size.x > 0:
				k = minf(k, size.x / maxf(a.size.x, 0.001))
			if size.y > 0:
				k = minf(k, size.y / maxf(a.size.y, 0.001))
			if size.z > 0:
				k = minf(k, size.z / maxf(a.size.z, 0.001))
			if k == INF:
				k = 1.0
			return Vector3.ONE * k


## 适配变换（给 MultiMesh 用）：把模型底面中心放到原点并按 size / mode 缩放
static func fit_xform(p: String, size: Vector3, mode := "fit") -> Transform3D:
	var a := aabb(p)
	var k := scale_for(a, size, mode)
	var off := -Vector3((a.position.x + a.size.x / 2) * k.x, a.position.y * k.y, (a.position.z + a.size.z / 2) * k.z)
	return Transform3D(Basis.from_scale(k), off)


## 批量绘制：把一个模型按一组世界变换画出来（每个子网格一个 MultiMeshInstance3D）。
## base 是模型适配变换（fit_xform），xforms 是每个实例的放置变换。mat_fn(材质) -> 材质 可替换材质（风动 / 季节）。
static func multimesh(parent: Node3D, p: String, base: Transform3D, xforms: Array, shadow := true, mat_fn: Callable = Callable(), vis_end := 0.0) -> Array:
	var made: Array = []
	if xforms.is_empty():
		return made
	for e in meshes(p):
		var mesh: Mesh = e[0]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = xforms.size()
		var local: Transform3D = base * (e[1] as Transform3D)
		for i in xforms.size():
			mm.set_instance_transform(i, (xforms[i] as Transform3D) * local)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if vis_end > 0.0:
			mmi.visibility_range_end = vis_end
			mmi.visibility_range_end_margin = vis_end * 0.1
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if mat_fn.is_valid():
			# MultiMesh 不支持逐表面覆盖：复制网格并替换表面材质
			var mats: Array = e[2]
			var dup := mesh.duplicate() as Mesh
			for si in dup.get_surface_count():
				var nm = mat_fn.call(mats[si] if si < mats.size() else null)
				if nm:
					dup.surface_set_material(si, nm)
			mm.mesh = dup
		parent.add_child(mmi)
		made.append(mmi)
	return made


## 给实例的所有网格开关投影
static func set_shadow(n: Node, on: bool) -> void:
	for c in n.find_children("*", "GeometryInstance3D", true, false):
		(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 稳定随机挑选
static func pick(list: Array, seed_key: String) -> String:
	if list.is_empty():
		return ""
	var ok: Array = []
	for p in list:
		if has(str(p)):
			ok.append(p)
	if ok.is_empty():
		return ""
	return str(ok[absi(hash(seed_key)) % ok.size()])
