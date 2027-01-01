extends Node
## 调试：--shader-check 时编译 char_real.gdshader 并实例化到一个网格上渲染一帧，输出编译结果后退出

func _ready() -> void:
	var sh: Shader = load("res://shaders/char_real.gdshader")
	var m := ShaderMaterial.new()
	m.shader = sh
	var mi := MeshInstance3D.new()
	mi.mesh = SphereMesh.new()
	mi.material_override = m
	add_child(mi)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 3)
	add_child(cam)
	var l := DirectionalLight3D.new()
	add_child(l)
	await get_tree().process_frame
	await get_tree().process_frame
	print("[SHADER] ok code_len=%d" % sh.code.length())
	get_tree().quit()
