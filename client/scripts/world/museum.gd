extends "res://scripts/world/landmark_base.gd"
## v29 星湾博物馆：新古典主义——三角山花 + 8 根柱廊 + 宽台阶 + 玻璃穹顶；
## 门前广场立一座巨齿鲨化石骨架雕塑、两侧展旗（"2056 人机共生特展"）。


func _build() -> void:
	h = 16.0
	var stone := mat(Color(0.93, 0.91, 0.86), 0.85)
	var trim := mat(Color(0.82, 0.79, 0.72), 0.8)
	plaza(14.0)
	# 主体
	box(Vector3(w, h, d), Vector3(0, h / 2, 0), stone)
	solid(Vector3(w, h, d), Vector3(0, h / 2, 0))
	box(Vector3(w + 1.0, 1.0, d + 1.0), Vector3(0, h + 0.5, 0), trim)
	# 柱廊（前方 4 米）
	var portico_d := 4.0
	box(Vector3(w * 0.72, 0.6, portico_d + 1.0), Vector3(0, 0.3, d / 2 + portico_d / 2), trim)
	for i in 8:
		var x := -w * 0.34 + i * (w * 0.68 / 7.0)
		cyl(0.55, 0.62, h - 2.0, Vector3(x, (h - 2.0) / 2 + 0.6, d / 2 + portico_d - 0.6), stone, 16)
		cyl(0.75, 0.75, 0.4, Vector3(x, h - 1.2, d / 2 + portico_d - 0.6), trim, 16)
	box(Vector3(w * 0.74, 1.2, portico_d + 1.2), Vector3(0, h - 0.4, d / 2 + portico_d / 2), trim)
	# 三角山花（用压扁的棱柱）
	var ped := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(w * 0.76, 3.6, portico_d + 1.2)
	ped.mesh = pm
	ped.material_override = stone
	ped.position = Vector3(0, h + 2.0, d / 2 + portico_d / 2)
	add_child(ped)
	# 玻璃穹顶（中后部）
	var dome := sph(6.0, Vector3(0, h + 1.0, -2.0), glass(Color(0.6, 0.8, 0.9), 0.5), Vector3(1, 0.55, 1))
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cyl(6.2, 6.2, 0.5, Vector3(0, h + 1.0, -2.0), trim, 28)
	# 侧窗 + 正门
	for sx in [-1, 1]:
		for i in 4:
			box(Vector3(0.1, 3.2, 1.6), Vector3(sx * (w / 2 + 0.05), 6.0, -d / 2 + 4.0 + i * (d - 8.0) / 3.0), glow(ArtStyle.sw("lamp_soft")), false)
	box(Vector3(4.0, 5.0, 0.1), Vector3(0, 3.1, d / 2 + 0.06), glow(ArtStyle.sw("lamp_warm")), false)
	# 门前：巨齿鲨化石骨架雕塑（脊椎节 + 肋骨弧 + 下颌）
	var fossil := Node3D.new()
	fossil.position = Vector3(-w * 0.32, 0.6, d / 2 + 10.0)
	add_child(fossil)
	var bone := mat(Color(0.9, 0.86, 0.74), 0.7)
	box(Vector3(2.6, 0.5, 1.2), Vector3(0, 0.25, 0), trim, true, fossil)
	for i in 14:
		var z := -4.0 + i * 0.6
		var y := 2.2 + sin(i * 0.35) * 0.4
		sph(0.22 - i * 0.008, Vector3(0, y, z), bone, Vector3.ONE, fossil)
		if i > 2 and i < 11:
			for s in [-1, 1]:
				var rib := box(Vector3(0.08, 1.4 - absf(i - 6) * 0.12, 0.08), Vector3(s * 0.45, y - 0.6, z), bone, true, fossil)
				rib.rotation.z = s * 0.45
	for s in [-1, 1]:
		var jaw := box(Vector3(0.12, 0.12, 1.8), Vector3(s * 0.3, 2.0, 4.8), bone, true, fossil)
		jaw.rotation = Vector3(-0.3 * s, s * 0.25, 0)
	cyl(0.08, 0.08, 2.0, Vector3(0, 1.0, 0), mat(ArtStyle.sw("silver"), 0.3, 0.8), 8, fossil)
	solid(Vector3(2.6, 3.0, 9.0), fossil.position + Vector3(0, 1.5, 0))
	# 展旗
	for sx in [-1, 1]:
		var px: float = sx * (w * 0.5 + 2.0)
		cyl(0.08, 0.1, 8.0, Vector3(px, 4.0, d / 2 + 6.0), mat(ArtStyle.sw("graphite"), 0.4, 0.5), 8)
		box(Vector3(0.05, 4.0, 1.6), Vector3(px, 5.4, d / 2 + 6.8), glow(ArtStyle.sw("neon_cyan") if sx < 0 else ArtStyle.sw("coral")), false)
	big_sign("星 湾 博 物 馆", h + 4.3, "🏛")
	var sub := Label3D.new()
	sub.text = "2056 人机共生特展 · 进行中"
	sub.font_size = 64
	sub.pixel_size = 0.014
	sub.outline_size = 10
	sub.modulate = ArtStyle.sw("neon_cyan")
	sub.position = Vector3(0, 7.0, d / 2 + portico_d + 0.2)
	add_child(sub)
