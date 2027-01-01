extends RefCounted
## v35 精修模型缓存：res://assets/models/<dir>/<name>.glb 存在就实例化，不存在返回 null（调用方走程序化版本）。
## 材质名以 "Glow" 开头的表面自动换成可调亮度的发光材质，返回的根节点带 meta "glow_mats"（Array）。

static var _cache: Dictionary = {}
static var _missing: Dictionary = {}


static func make(dir: String, name: String, glow_color: Color = Color(1, 0.3, 0.2)) -> Node3D:
	if not Settings.kit_art:
		return null
	var p := "res://assets/models/%s/%s.glb" % [dir, name]
	if _missing.has(p):
		return null
	var ps: PackedScene = _cache.get(p)
	if ps == null:
		if not ResourceLoader.exists(p):
			_missing[p] = true
			return null
		var r = load(p)
		if not (r is PackedScene):
			_missing[p] = true
			return null
		ps = r
		_cache[p] = ps
	var inst: Node3D = ps.instantiate()
	var glows: Array = []
	for c in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var sm := mi.mesh.surface_get_material(i)
			if sm and String(sm.resource_name).begins_with("Glow"):
				var gm := StandardMaterial3D.new()
				gm.albedo_color = glow_color
				gm.emission_enabled = true
				gm.emission = glow_color
				gm.emission_energy_multiplier = 0.3
				mi.set_surface_override_material(i, gm)
				glows.append(gm)
	inst.set_meta("glow_mats", glows)
	return inst
