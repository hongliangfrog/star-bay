extends Node
## 山海界分区调色与氛围（v16，对标《黑神话》的"每个区域一种气质"）：
##   按玩家所在区域（相对 ORIGIN 的位置）切换：雾色 / 雾密度 / 高度雾 / 体积雾 / 环境光 / 调色（combat_post）/ 氛围粒子 / 光柱
##   区域：倒悬山（冷青，飘雪）· 狐火林（橙红，灰烬）· 潮音洞（深蓝，水泡 / 萤光）· 墨境（黑白，墨点）· 土地庙（暖金，萤火）
## 只改 WorldEnvironment 的数值，不新建环境；切换时 1.2 秒平滑过渡

const ArtStyle := preload("res://scripts/core/art_style.gd")
const GodRays := preload("res://scripts/combat/god_rays.gd")

# 区域：[名字, 中心(相对 ORIGIN), 半径, 雾色, 雾密度, 暗部, 高光, 调色强度, 饱和度, 粒子, 粒子色, 光柱色]
const ZONES := [
	["土地庙", Vector3(0, 0, 40), 18.0, Color("#3a3226"), 0.012, Color("#1a1510"), Color("#ffe2b0"), 0.55, 0.95, "firefly", Color("#ffd28a"), Color("#ffd9a0")],
	["狐火林", Vector3(-60, 0, -20), 45.0, Color("#4a2014"), 0.02, Color("#1a0806"), Color("#ffb070"), 0.7, 1.05, "ember", Color("#ff8a3c"), Color("#ff9a5a")],
	["潮音洞", Vector3(60, 0, -20), 45.0, Color("#0e2238"), 0.024, Color("#040a14"), Color("#9fd8ff"), 0.7, 0.85, "bubble", Color("#7fe0ff"), Color("#8fd0ff")],
	["墨境", Vector3(0, 0, -90), 50.0, Color("#161616"), 0.028, Color("#050505"), Color("#e8e2d6"), 0.95, 0.15, "ink", Color("#101010"), Color("#e8e2d6")],
	["倒悬山", Vector3(0, 0, 0), 999.0, Color("#1c2c34"), 0.016, Color("#070d12"), Color("#d8e8f0"), 0.6, 0.8, "snow", Color("#eaf4ff"), Color("#cfe6ff")],
]

var realm_origin := Vector3.ZERO
var env: Environment
var post: Node
var player: Node3D
var zone := ""
var _particles: GPUParticles3D
var _rays: Node3D
var _from: Dictionary = {}
var _to: Dictionary = {}
var _t := 1.0
var _check := 0.0


func setup(origin: Vector3, e: Environment, pp: Node, p: Node3D, parent: Node3D) -> void:
	realm_origin = origin
	env = e
	post = pp
	player = p
	_particles = GPUParticles3D.new()
	_particles.amount = 400 if Settings.quality >= 1 else 150
	_particles.lifetime = 6.0
	_particles.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 30, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(25, 8, 25)
	_particles.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.08, 0.08)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	_particles.draw_pass_1 = q
	parent.add_child(_particles)
	_rays = GodRays.new()
	parent.add_child(_rays)
	zone = ""


func _zone_at(p: Vector3) -> Array:
	var rel := p - realm_origin
	for z in ZONES:
		if Vector2(rel.x - z[1].x, rel.z - z[1].z).length() < float(z[2]):
			return z
	return ZONES[ZONES.size() - 1]


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player) or env == null:
		return
	_check -= delta
	if _check <= 0.0:
		_check = 0.5
		var z := _zone_at(player.global_position)
		if str(z[0]) != zone:
			_enter(z)
	if _particles:
		_particles.global_position = player.global_position + Vector3(0, 4, 0)
	if _t < 1.0:
		_t = minf(1.0, _t + delta / 1.2)
		var k := _t * _t * (3.0 - 2.0 * _t)
		env.fog_light_color = (_from["fog"] as Color).lerp(_to["fog"], k)
		env.fog_density = lerpf(_from["dens"], _to["dens"], k)
		if env.volumetric_fog_enabled:
			env.volumetric_fog_albedo = env.fog_light_color
			env.volumetric_fog_density = env.fog_density * 1.6
		env.ambient_light_color = (_from["amb"] as Color).lerp(_to["amb"], k)


func _enter(z: Array) -> void:
	zone = str(z[0])
	_from = {"fog": env.fog_light_color, "dens": env.fog_density, "amb": env.ambient_light_color}
	_to = {"fog": z[3], "dens": float(z[4]), "amb": (z[6] as Color).darkened(0.55)}
	_t = 0.0
	env.fog_enabled = true
	env.fog_height = realm_origin.y - 4.0
	env.fog_height_density = 0.12
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.8
	if post and post.has_method("set_grade"):
		post.set_grade(z[5], z[6], float(z[7]), float(z[8]))
	_set_particles(str(z[9]), z[10])
	if _rays:
		var center: Vector3 = realm_origin + (z[1] as Vector3)
		_rays.build(center, minf(float(z[2]), 40.0), 14 if Settings.quality >= 1 else 6, z[11], Vector3(-0.35, -1.0, -0.25))
	var zb = get_tree().current_scene.get("zone_banner")
	if zb and zb.has_method("show_zone"):
		zb.show_zone("山海界 · " + zone)



func _set_particles(kind: String, col: Color) -> void:
	var pm := _particles.process_material as ParticleProcessMaterial
	pm.color = col
	pm.turbulence_enabled = kind in ["ember", "firefly", "bubble"]
	pm.turbulence_noise_strength = 1.5
	match kind:
		"snow":
			pm.gravity = Vector3(0.3, -1.2, 0.2)
			pm.scale_min = 0.6
			pm.scale_max = 1.4
		"ember":
			pm.gravity = Vector3(0, 1.2, 0)
			pm.scale_min = 0.3
			pm.scale_max = 0.9
		"bubble":
			pm.gravity = Vector3(0, 0.8, 0)
			pm.scale_min = 0.4
			pm.scale_max = 1.2
		"firefly":
			pm.gravity = Vector3.ZERO
			pm.scale_min = 0.5
			pm.scale_max = 1.0
		"ink":
			pm.gravity = Vector3(0, -0.4, 0)
			pm.scale_min = 1.0
			pm.scale_max = 2.4
	var q := _particles.draw_pass_1 as QuadMesh
	var m := q.material as StandardMaterial3D
	m.emission_enabled = kind in ["ember", "firefly", "bubble"]
	m.emission = col
	m.emission_energy_multiplier = 3.0
	m.albedo_color = col
	_particles.emitting = true


func clear() -> void:
	if _particles and is_instance_valid(_particles):
		_particles.queue_free()
	if _rays and is_instance_valid(_rays):
		_rays.queue_free()
	if post and post.has_method("set_grade"):
		post.set_grade(Color(0.08, 0.1, 0.12), Color(1, 0.95, 0.86), 0.0, 1.0)
	zone = ""


