extends Node3D
## 手持物品（v4）：挂在角色右手位置的程序化小模型（雨伞 / 相机 / 钓竿 / 球 / 画板 / 书 / 工具箱）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
static func build(kind: String) -> Node3D:
	var n := Node3D.new()
	n.name = "HandItem"
	match kind:
		"umbrella":
			_cyl(n, 0.015, 1.1, Vector3(0, 0.55, 0), ArtStyle.sw("graphite"))
			var cone := CylinderMesh.new()
			cone.top_radius = 0.02
			cone.bottom_radius = 0.75
			cone.height = 0.32
			cone.radial_segments = 8
			_mesh(n, cone, ArtStyle.sw("blue"), Vector3(0, 1.15, 0))
		"camera":
			_box(n, Vector3(0.18, 0.11, 0.08), Vector3(0, 0, 0.05), ArtStyle.sw("ink"))
			var lens := _cyl(n, 0.035, 0.06, Vector3(0, 0, 0.11), ArtStyle.sw("stone_dark"))
			lens.rotation.x = PI / 2
		"rod":
			var r := _cyl(n, 0.012, 2.4, Vector3(0, 1.0, 0.5), ArtStyle.sw("wood"))
			r.rotation.x = 0.8
			_cyl(n, 0.004, 1.8, Vector3(0, 1.1, 1.6), ArtStyle.sw("mist"))
		"ball":
			var s := SphereMesh.new()
			s.radius = 0.12
			s.height = 0.24
			_mesh(n, s, ArtStyle.sw("orange"), Vector3(0, -0.05, 0.1))
		"board":
			_box(n, Vector3(0.45, 0.35, 0.02), Vector3(0, 0.1, 0.12), ArtStyle.sw("offwhite"))
		"book":
			_box(n, Vector3(0.18, 0.24, 0.04), Vector3(0, 0.05, 0.1), ArtStyle.sw("red"))
		"toolbox":
			_box(n, Vector3(0.4, 0.2, 0.18), Vector3(0, -0.15, 0), ArtStyle.sw("signal_red"))
	return n


static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	return m


static func _mesh(p: Node3D, mesh: Mesh, c: Color, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(c)
	mi.position = pos
	p.add_child(mi)
	return mi


static func _box(p: Node3D, s: Vector3, pos: Vector3, c: Color) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = s
	return _mesh(p, b, c, pos)


static func _cyl(p: Node3D, r: float, h: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 8
	return _mesh(p, m, c, pos)
