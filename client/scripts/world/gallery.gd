extends "res://scripts/world/landmark_base.gd"
## v29 星湾美术馆：当代艺术馆造型——错落的白色方盒体块 + 斜切玻璃中庭 + 屋顶悬挑 +
## 广场上的大型抽象雕塑（缓慢旋转的"潮汐之环"）+ 彩色展讯立柱。


func _build() -> void:
	h = 14.0
	var white := mat(Color(0.96, 0.96, 0.94), 0.6)
	var dark := mat(ArtStyle.sw("graphite"), 0.5, 0.3)
	plaza(12.0, Color(0.9, 0.9, 0.88))
	# 三个错落体块
	var blocks := [[Vector3(w * 0.45, h, d), Vector3(-w * 0.27, h / 2, 0)], [Vector3(w * 0.35, h * 0.72, d * 0.8), Vector3(w * 0.2, h * 0.36, -d * 0.1)],
		[Vector3(w * 0.3, h * 0.5, d * 0.6), Vector3(w * 0.36, h * 0.25 + h * 0.72, -d * 0.2)]]
	for b in blocks:
		box(b[0], b[1], white)
	solid(Vector3(w, h, d), Vector3(0, h / 2, 0))
	# 屋顶悬挑（深色薄板伸出正面）
	box(Vector3(w * 0.5, 0.5, d + 5.0), Vector3(-w * 0.27, h + 0.25, 2.5), dark)
	# 斜切玻璃中庭（入口）
	var atrium := box(Vector3(8.0, h * 0.8, 0.2), Vector3(w * 0.02, h * 0.4, d / 2 + 0.6), glass(Color(0.7, 0.85, 0.95), 0.4), false)
	atrium.rotation.x = -0.12
	box(Vector3(8.4, 0.3, 0.3), Vector3(w * 0.02, h * 0.8, d / 2 + 0.9), dark, false)
	# 立面上的细长窗缝（艺术馆风格）
	for i in 6:
		box(Vector3(0.3, h * 0.7, 0.08), Vector3(-w * 0.45 + i * 1.8, h * 0.45, d / 2 + 0.05), glow(ArtStyle.sw("lamp_soft")), false)
	# 立面巨幅展讯
	var poster := box(Vector3(6.0, 7.0, 0.1), Vector3(-w * 0.27, h * 0.55, d / 2 + 0.08), glow(ArtStyle.sw("coral")), false)
	poster.name = "Poster"
	var pl := Label3D.new()
	pl.text = "《共生》\n人与机器\n当代艺术展"
	pl.font = UITheme.font_bold()
	pl.font_size = 96
	pl.pixel_size = 0.012
	pl.outline_size = 8
	pl.modulate = ArtStyle.sw("white")
	pl.position = Vector3(-w * 0.27, h * 0.55, d / 2 + 0.16)
	add_child(pl)
	# 广场雕塑：潮汐之环（三个倾斜的大环，缓慢旋转）
	var sculpt := Node3D.new()
	sculpt.position = Vector3(w * 0.25, 0, d / 2 + 7.0)
	add_child(sculpt)
	box(Vector3(3.0, 0.6, 3.0), Vector3(0, 0.3, 0), dark, true, sculpt)
	var ring_root := Node3D.new()
	ring_root.position.y = 3.6
	sculpt.add_child(ring_root)
	var cols := [ArtStyle.sw("coral"), ArtStyle.sw("water"), ArtStyle.sw("gold")]
	for i in 3:
		var tm := TorusMesh.new()
		tm.inner_radius = 2.2 - i * 0.5
		tm.outer_radius = 2.45 - i * 0.5
		tm.rings = 32
		tm.ring_segments = 8
		var r := MeshInstance3D.new()
		r.mesh = tm
		r.material_override = mat(cols[i], 0.25, 0.7)
		r.rotation = Vector3(PI / 2 + i * 0.5, i * 1.1, 0)
		ring_root.add_child(r)
		spin(r, 0.15 + i * 0.08)
	spin(ring_root, 0.1)
	solid(Vector3(3.0, 5.0, 3.0), sculpt.position + Vector3(0, 2.5, 0))
	# 彩色展讯立柱
	for i in 4:
		var px := -w * 0.45 + i * 3.2
		var c: Color = [ArtStyle.sw("coral"), ArtStyle.sw("yellow"), ArtStyle.sw("water"), ArtStyle.sw("purple")][i]
		box(Vector3(0.9, 3.2, 0.9), Vector3(px, 1.6, d / 2 + 10.0), mat(c, 0.5))
	big_sign("星 湾 美 术 馆", h * 0.72 + 1.6, "🖼", 96)
