extends RefCounted
## v26 PBR 贴图库：client/assets/textures/<key>/{albedo,normal,rough,ao}.jpg（ambientCG，CC0）。
## 由 tools/stage_assets.py 从 assets_src/textures 拷入。缺失时返回 null，调用方保留程序化外观。

const ROOT := "res://assets/textures/"
static var _cache: Dictionary = {}
static var _mats: Dictionary = {}


static func tex(key: String, map: String) -> Texture2D:
	var p := ROOT + key + "/" + map + ".jpg"
	if _cache.has(p):
		return _cache[p]
	var t: Texture2D = load(p) if ResourceLoader.exists(p) else null
	_cache[p] = t
	return t


static func has(key: String) -> bool:
	return tex(key, "albedo") != null


## 把一套贴图装到 ShaderMaterial（参数名前缀 prefix：albedo / normal / rough）
static func bind(m: ShaderMaterial, key: String, prefix := "") -> bool:
	var a := tex(key, "albedo")
	if a == null:
		return false
	m.set_shader_parameter(prefix + "albedo" + ("" if prefix != "" else "_tex"), a)
	var n := tex(key, "normal")
	if n:
		m.set_shader_parameter(prefix + "normal" + ("" if prefix != "" else "_tex"), n)
	var r := tex(key, "rough")
	if r:
		m.set_shader_parameter(prefix + "rough" + ("" if prefix != "" else "_tex"), r)
	return true


## 标准 PBR 材质（室内地板 / 墙面 / 家具面料）：tint 乘色，uv 按世界坐标三平面投影平铺（无需模型 UV）
static func material(key: String, tint: Color = Color.WHITE, tile := 0.5, rough_k := 1.0) -> StandardMaterial3D:
	var ck := "%s|%s|%.2f|%.2f" % [key, tint.to_html(), tile, rough_k]
	if _mats.has(ck):
		return _mats[ck]
	var a := tex(key, "albedo")
	if a == null:
		return null
	var m := StandardMaterial3D.new()
	m.albedo_texture = a
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * tile
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var n := tex(key, "normal")
	if n:
		m.normal_enabled = true
		m.normal_texture = n
		m.normal_scale = 0.9
	var r := tex(key, "rough")
	if r:
		m.roughness_texture = r
		m.roughness = rough_k
	var o := tex(key, "ao")
	if o:
		m.ao_enabled = true
		m.ao_texture = o
		m.ao_light_affect = 0.3
	_mats[ck] = m
	return m
