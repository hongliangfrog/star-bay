extends Node3D
## 假体积光柱（v16，对标《黑神话》林间 / 庙宇的丁达尔光）：沿太阳方向斜插的一组半透明加色长条，
## 随机宽度、缓慢呼吸；靠近镜头时淡出（避免糊屏）。GTX 1060 友好：只是几十个 quad，无后处理。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var sun_dir := Vector3(-0.4, -1.0, -0.3).normalized()
var color := Color(1.0, 0.9, 0.7)
var _beams: Array = []


func build(center: Vector3, radius: float, count: int, col: Color, dir: Vector3) -> void:
	color = col
	sun_dir = dir.normalized()
	for b in _beams:
		b.queue_free()
	_beams.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(center.x * 13 + center.z * 7)
	var mat_base := StandardMaterial3D.new()
	mat_base.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_base.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_base.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat_base.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_base.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat_base.albedo_texture = _gradient_tex()
	for i in count:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		var w := rng.randf_range(1.2, 4.0)
		var h := rng.randf_range(18.0, 34.0)
		q.size = Vector2(w, h)
		mi.mesh = q
		var m := mat_base.duplicate() as StandardMaterial3D
		m.albedo_color = Color(col, rng.randf_range(0.05, 0.12))
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var p := center + Vector3(rng.randf_range(-radius, radius), h * 0.35, rng.randf_range(-radius, radius))
		mi.global_position = p
		# 沿光线方向倾斜
		var tilt := Vector3(-sun_dir.x, 0, -sun_dir.z)
		mi.rotation.z = clampf(atan2(tilt.x, -sun_dir.y) * 0.6, -0.7, 0.7)
		mi.set_meta("a0", m.albedo_color.a)
		mi.set_meta("ph", rng.randf() * TAU)
		_beams.append(mi)


func _process(_d: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var t := Time.get_ticks_msec() / 1000.0
	for mi in _beams:
		var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
		var a0 := float(mi.get_meta("a0"))
		var breathe := 0.7 + 0.3 * sin(t * 0.5 + float(mi.get_meta("ph")))
		var near := 1.0
		if cam:
			var d := Vector2(cam.global_position.x - mi.global_position.x, cam.global_position.z - mi.global_position.z).length()
			near = clampf((d - 3.0) / 10.0, 0.0, 1.0)
		m.albedo_color.a = a0 * breathe * near


static var _tex: Texture2D


static func _gradient_tex() -> Texture2D:
	if _tex:
		return _tex
	var img := Image.create(16, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 16:
			var fx := 1.0 - absf(x - 7.5) / 8.0
			var fy := sin(float(y) / 63.0 * PI)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(fx * fx * fy, 0, 1)))
	_tex = ImageTexture.create_from_image(img)
	return _tex


