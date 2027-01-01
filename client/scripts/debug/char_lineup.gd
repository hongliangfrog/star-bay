extends Node3D
## 调试：--char-lineup[=out.png] —— 在一个干净的影棚里并排摆 6 个角色（同一套人设颜色），
## 依次用 toon / real 两种画风各拍一张 → <repo>/shots/lineup_toon.png / lineup_real.png，然后退出。
## 用于：1）人物是否发黑（统计角色像素亮度）2）给用户看两种画风的对比图。

const Character := preload("res://scripts/world/character.gd")
const LOOKS := [
	{"top": "#3b6fb6", "bottom": "#2a2f3a", "skin": "#f1c9a5", "hair": "#2b1b12"},
	{"top": "#c8553d", "bottom": "#3a3a3a", "skin": "#e0ac84", "hair": "#1a1a1a"},
	{"top": "#e9c46a", "bottom": "#264653", "skin": "#f4d2b8", "hair": "#6b3a1e"},
	{"top": "#2a9d8f", "bottom": "#1d3557", "skin": "#c68a62", "hair": "#111111"},
	{"top": "#f4f1de", "bottom": "#3d405b", "skin": "#e8b796", "hair": "#d9b36a"},
	{"top": "#6d597a", "bottom": "#2b2d42", "skin": "#8d5a3b", "hair": "#0b0b0b"},
]

var _chars: Array = []
var _cam: Camera3D


func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.62, 0.7)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.88)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.5, 0.48, 0.45)
	ground.material_override = gm
	add_child(ground)
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.position = Vector3(0, 1.4, 9.5)
	add_child(_cam)
	_cam.look_at(Vector3(0, 0.95, 0))
	_cam.current = true
	await _shoot("toon")
	for c in _chars:
		print("[LINEUP] model ", c.get("_skel_root").get_child(0).scene_file_path if c.get("_skel_root") and c.get("_skel_root").get_child_count() > 0 else "-", " ", c.get("_skel_root").scene_file_path if c.get("_skel_root") else "none")
	get_tree().quit()


func _shoot(style: String) -> void:
	Settings.art_style = style
	for c in _chars:
		c.queue_free()
	_chars.clear()
	for i in LOOKS.size():
		var c := Character.new()
		add_child(c)
		c.setup({"id": "lineup_%d" % i, "name": "", "pos": [0, 0], "anim": "idle", "visible": true, "alive": true}, LOOKS[i])
		c.set_show_name(false)
		c.position = Vector3(-3.75 + i * 1.5, 0, 0)
		c.rotation.y = 0.0
		c.set_local_anim("idle")
		_chars.append(c)
	for k in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var base := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var out := base + "/shots/lineup_%s.png" % style
	img.save_png(out)
	print("[LINEUP] ", out)
