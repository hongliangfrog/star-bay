extends RefCounted
## 资产库（v10）：读取 content/assets/manifest.yaml，把设施 / 道具 / 角色映射到 glTF 模型。
## 有模型 → 实例化并按占地适配；没有 → 返回 null，调用方回落到程序化外观。
## 模型加载后缓存（PackedScene），同一文件只加载一次。
##
## 清单是 YAML；客户端没有 YAML 解析器，这里实现一个只支持清单所需子集的极简解析器
## （顶层 key → 二级 key → 行内 {…} 或缩进字段，列表用 [..]）。也支持同名 .json 清单（优先）。

const MANIFEST_JSON := "res://../content/assets/manifest.json"

static var _data: Dictionary = {}
static var _loaded := false
static var _cache: Dictionary = {}
static var _missing: Dictionary = {}


static func _manifest_path() -> String:
	# 客户端工程在 client/，内容目录在 ../content/
	var base := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	return base + "/content/assets/manifest"


static func load_manifest(force := false) -> void:
	if _loaded and not force:
		return
	_loaded = true
	_data = {"facilities": {}, "props": {}, "characters": {}, "buildings": {}}
	var p := _manifest_path()
	if FileAccess.file_exists(p + ".json"):
		var j = JSON.parse_string(FileAccess.get_file_as_string(p + ".json"))
		if j is Dictionary:
			for k in _data:
				_data[k] = j.get(k, {}) if j.get(k) is Dictionary else {}
			return
	if FileAccess.file_exists(p + ".yaml"):
		_data = _parse_yaml(FileAccess.get_file_as_string(p + ".yaml"))


## 极简 YAML：支持 注释 / 两级映射 / 行内 {a: 1, b: [x, y]} / 缩进字段 / 列表 [..] / 数字 / 布尔 / 字符串
static func _parse_yaml(text: String) -> Dictionary:
	var out := {"facilities": {}, "props": {}, "characters": {}, "buildings": {}}
	var top := ""
	var key := ""
	for raw in text.split("\n"):
		var line := raw
		var hash_i := line.find("#")
		if hash_i >= 0:
			line = line.substr(0, hash_i)
		if line.strip_edges() == "":
			continue
		var indent := line.length() - line.lstrip(" ").length()
		var s := line.strip_edges()
		var colon := s.find(":")
		if colon < 0:
			continue
		var k := s.substr(0, colon).strip_edges()
		var v := s.substr(colon + 1).strip_edges()
		if indent == 0:
			top = k
			if not out.has(top):
				out[top] = {}
			key = ""
			continue
		if indent <= 2 and top != "":
			key = k
			out[top][key] = _value(v) if v != "" else {}
			if not (out[top][key] is Dictionary):
				out[top][key] = {"model": out[top][key]}
			continue
		if key != "" and out[top][key] is Dictionary:
			out[top][key][k] = _value(v)
	return out


static func _value(v: String):
	v = v.strip_edges()
	if v == "":
		return ""
	if v.begins_with("{") and v.ends_with("}"):
		var d := {}
		for part in _split_top(v.substr(1, v.length() - 2)):
			var c: int = part.find(":")
			if c > 0:
				d[part.substr(0, c).strip_edges()] = _value(part.substr(c + 1))
		return d
	if v.begins_with("[") and v.ends_with("]"):
		var arr := []
		for part in _split_top(v.substr(1, v.length() - 2)):
			if part.strip_edges() != "":
				arr.append(_value(part))
		return arr
	if v in ["true", "True"]:
		return true
	if v in ["false", "False"]:
		return false
	if v.is_valid_float():
		return float(v)
	return v.trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")


static func _split_top(s: String) -> Array:
	var parts := []
	var depth := 0
	var cur := ""
	for ch in s:
		if ch in ["{", "["]:
			depth += 1
		elif ch in ["}", "]"]:
			depth -= 1
		if ch == "," and depth == 0:
			parts.append(cur)
			cur = ""
		else:
			cur += ch
	if cur.strip_edges() != "":
		parts.append(cur)
	return parts


# ================================================================ 查询 / 实例化 ====
static func spec(group: String, key: String) -> Dictionary:
	load_manifest()
	var g: Dictionary = _data.get(group, {})
	var s = g.get(key)
	return s if s is Dictionary else {}


static func _scene(path: String) -> PackedScene:
	if path == "" or _missing.has(path):
		return null
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		_missing[path] = true
		return null
	var res = load(path)
	if res is PackedScene:
		_cache[path] = res
		return res
	_missing[path] = true
	return null


static func _pick_path(s: Dictionary, seed_key: String) -> String:
	var vs = s.get("variants")
	if vs is Array and not vs.is_empty():
		# v26：跳过不存在的变体（资产管线还没产出全部文件时也能用）
		var ok := []
		for v in vs:
			if not _missing.has(str(v)) and (_cache.has(str(v)) or ResourceLoader.exists(str(v))):
				ok.append(str(v))
		if ok.is_empty():
			return ""
		return str(ok[absi(hash(seed_key)) % ok.size()])
	return str(s.get("model", ""))


## 设施：有模型返回 Node3D（已定位、缩放、带碰撞），否则 null
## v11：先按建筑 id 查 buildings（样板街逐栋指定），再按类型查 facilities
static func facility(b: Dictionary) -> Node3D:
	var s := spec("buildings", str(b.get("id", "")))
	if s.is_empty():
		s = spec("facilities", str(b.get("kind", "")))
	if s.is_empty():
		return null
	var ps := _scene(_pick_path(s, str(b.get("id", ""))))
	if ps == null:
		return null
	var root := Node3D.new()
	root.position = Vector3(float(b["x"]), 0, float(b["z"]))
	root.rotation.y = {"S": 0.0, "N": PI, "E": PI / 2, "W": -PI / 2}.get(str(b.get("facing", "S")), 0.0)
	var inst: Node3D = ps.instantiate()
	root.add_child(inst)
	_apply_xform(inst, s)
	if bool(s.get("fit", false)):
		_fit(inst, float(b.get("w", 10)), float(b.get("d", 10)), float(b.get("h", 0)))
	var col := str(s.get("collide", "box"))
	if col == "box":
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var h := maxf(3.0, float(b.get("h", 8)))
		bs.size = Vector3(float(b.get("w", 10)) - 0.4, h, float(b.get("d", 10)) - 0.4)
		cs.shape = bs
		cs.position.y = h / 2
		body.add_child(cs)
		root.add_child(body)
	root.set_meta("from_asset", true)
	return root


## 是否有可用模型（不实例化）
static func has_facility(b: Dictionary) -> bool:
	var s := spec("buildings", str(b.get("id", "")))
	if s.is_empty():
		s = spec("facilities", str(b.get("kind", "")))
	return not s.is_empty() and _scene(_pick_path(s, str(b.get("id", "")))) != null


## 道具（树 / 长椅 / 路灯……）：返回实例或 null
static func prop(key: String, seed_key: String = "") -> Node3D:
	var s := spec("props", key)
	if s.is_empty():
		return null
	var ps := _scene(_pick_path(s, seed_key))
	if ps == null:
		return null
	var inst: Node3D = ps.instantiate()
	_apply_xform(inst, s)
	return inst


## 角色：返回 {node, anims} 或空字典
static func character(role: String = "default", seed_key: String = "") -> Dictionary:
	if not Settings.kit_art:
		return {}
	# v74：写实画风 → 优先 characters.real（real_<a..f>.glb，骨骼与 KayKit 同名，动作映射通用）；缺文件时回落卡通
	if Settings.is_real():
		var rs := spec("characters", "real")
		if not rs.is_empty():
			var rp := _pick_path(rs, seed_key if seed_key != "" else role)
			var rps := _scene(rp) if rp != "" else null
			if rps != null:
				var ri: Node3D = rps.instantiate()
				_apply_xform(ri, rs)
				var anims: Dictionary = rs.get("anims", {}) if rs.get("anims") is Dictionary else {}
				if anims.is_empty():
					var d := spec("characters", "default")
					anims = d.get("anims", {}) if d.get("anims") is Dictionary else {}
				return {"node": ri, "anims": anims, "tint": false, "real": true}
	# v82：卡通分支优先用标定新角色 v82 / v82_hero（骨骼与 KayKit 同名→沿用 default anims；材质名 real_*→走 _real_skeletal 换色）。
	# 缺文件时 _pick_path 返回空 / _scene 返回 null → 自动回落到下面的 adult_* 默认（§9.2 H4）。
	var vkey := "v82_hero" if role == "player" else "v82"
	var vs := spec("characters", vkey)
	if not vs.is_empty():
		var vp := _pick_path(vs, seed_key if seed_key != "" else role)
		var vps := _scene(vp) if vp != "" else null
		if vps != null:
			var vi: Node3D = vps.instantiate()
			_apply_xform(vi, vs)
			var vanims: Dictionary = vs.get("anims", {}) if vs.get("anims") is Dictionary else {}
			if vanims.is_empty():
				var d0 := spec("characters", "default")
				vanims = d0.get("anims", {}) if d0.get("anims") is Dictionary else {}
			return {"node": vi, "anims": vanims, "tint": false, "real": true}
	var s := spec("characters", role)
	if s.is_empty():
		s = spec("characters", "default")
	if s.is_empty():
		return {}
	# v26：单字母 seed_key 直接指定变体 townsfolk_<x>（外观映射用）
	var path := ""
	if seed_key.length() == 1:
		# v76：优先成熟比例 adult_<x>，缺失时回落 townsfolk_<x>
		for pre in ["adult", "townsfolk"]:
			var p: String = "res://assets/models/characters/" + pre + "_" + seed_key + ".glb"
			if ResourceLoader.exists(p):
				path = p
				break
	if path == "":
		path = _pick_path(s, seed_key if seed_key != "" else role)
	var ps := _scene(path)
	if ps == null:
		return {}
	var inst: Node3D = ps.instantiate()
	_apply_xform(inst, s)
	return {"node": inst, "anims": s.get("anims", {}) if s.get("anims") is Dictionary else {}, "tint": bool(s.get("tint", false))}


## v11：按人设给角色模型着色——材质名 skin / top / bottom / shoes / hair 对应 look 里的同名颜色
static func tint_character(n: Node, look: Dictionary) -> void:
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			var m := mi.mesh.surface_get_material(i) if mi.mesh else null
			if m == null:
				continue
			var key := String(m.resource_name).get_slice(".", 0)
			if look.has(key) and str(look[key]) != "":
				var dup := (m as BaseMaterial3D).duplicate() as BaseMaterial3D if m is BaseMaterial3D else null
				if dup:
					dup.albedo_color = Color.html(str(look[key]))
					mi.set_surface_override_material(i, dup)


static func _apply_xform(n: Node3D, s: Dictionary) -> void:
	var sc = s.get("scale", 1.0)
	if sc is Array and (sc as Array).size() == 3:
		n.scale = Vector3(float(sc[0]), float(sc[1]), float(sc[2]))
	else:
		n.scale = Vector3.ONE * float(sc)
	var off = s.get("offset")
	if off is Array and (off as Array).size() == 3:
		n.position = Vector3(float(off[0]), float(off[1]), float(off[2]))
	n.rotation.y += deg_to_rad(float(s.get("rot_y", 0.0)))


## 按占地适配：计算模型包围盒，缩放到 w×d（保持比例；指定楼高时按高度拉伸）
static func _fit(n: Node3D, w: float, d: float, h: float) -> void:
	var aabb := _aabb(n)
	if aabb.size.x < 0.01 or aabb.size.z < 0.01:
		return
	var k := minf(w * 0.92 / aabb.size.x, d * 0.92 / aabb.size.z)
	var ky := k
	if h > 0.5 and aabb.size.y > 0.01:
		ky = clampf(h / aabb.size.y, k * 0.5, k * 3.0)
	n.scale = Vector3(n.scale.x * k, n.scale.y * ky, n.scale.z * k)
	n.position -= Vector3((aabb.position.x + aabb.size.x / 2) * k, aabb.position.y * ky, (aabb.position.z + aabb.size.z / 2) * k)


static func _aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for c in n.find_children("*", "VisualInstance3D", true, false):
		var vi := c as VisualInstance3D
		var a := vi.get_aabb()
		var xf := (vi as Node3D).transform
		var p := vi.get_parent()
		while p != null and p != n and p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		a = xf * a
		if first:
			box = a
			first = false
		else:
			box = box.merge(a)
	return box


## 调试：已登记 / 已找到的资产数量
static func report() -> Dictionary:
	load_manifest()
	var n := 0
	var ok := 0
	for g in _data:
		for k in (_data[g] as Dictionary):
			n += 1
			var s: Dictionary = _data[g][k] if _data[g][k] is Dictionary else {}
			if _scene(_pick_path(s, k)) != null:
				ok += 1
	return {"registered": n, "found": ok}
