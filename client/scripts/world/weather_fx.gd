extends Node3D
## v36 天气事件：⚡ 雷暴闪电 + 雷声 / 🌈 雨后彩虹 / 🌫 晨雾 / 💧 路面雨滴涟漪（road.gdshader 的 ripple 参数）。
## 纯表现；由 main 挂载，室内隐藏。

const ArtStyle := preload("res://scripts/core/art_style.gd")

var main: Node
var _flash_t := 0.0
var _next_bolt := 8.0
var _bolt: MeshInstance3D
var _bolt_t := 0.0
var _thunder: Array = []          # [[t, vol]]
var _flash_boost := 0.0
var _rainbow: MeshInstance3D
var _rb_mat: ShaderMaterial
var _rb_t := 0.0
var _last_kind := ""
var _fog_k := 0.0
var _rain_night := false          # 夜里下过雨 → 清晨起雾
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "WeatherFX"
	_rng.randomize()
	_bolt = MeshInstance3D.new()
	_bolt.mesh = ImmediateMesh.new()
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(0.85, 0.9, 1.0)
	bm.emission_enabled = true
	bm.emission = Color(0.8, 0.88, 1.0)
	bm.emission_energy_multiplier = 8.0
	_bolt.material_override = bm
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.visible = false
	add_child(_bolt)
	_rainbow = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 180.0
	tm.outer_radius = 200.0
	tm.rings = 96
	tm.ring_segments = 6
	_rainbow.mesh = tm
	_rb_mat = ShaderMaterial.new()
	_rb_mat.shader = preload("res://shaders/rainbow.gdshader")
	_rainbow.material_override = _rb_mat
	_rainbow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rainbow.extra_cull_margin = 400.0
	_rainbow.visible = false
	add_child(_rainbow)


func _env():
	return main.get("env") if main else null


## 折线闪电：从高空到地面随机抖动 + 1~2 条分叉
func _make_bolt(from: Vector3) -> void:
	var im := _bolt.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var p := from
	var branches: Array = []
	var seg := 14
	for i in seg:
		var q := p + Vector3(_rng.randf_range(-6, 6), -from.y / seg, _rng.randf_range(-6, 6))
		im.surface_add_vertex(p)
		im.surface_add_vertex(q)
		if i in [4, 8] and _rng.randf() < 0.7:
			branches.append(q)
		p = q
	for b in branches:
		var bp: Vector3 = b
		for k in 5:
			var bq := bp + Vector3(_rng.randf_range(-8, 8), -_rng.randf_range(4, 9), _rng.randf_range(-8, 8))
			im.surface_add_vertex(bp)
			im.surface_add_vertex(bq)
			bp = bq
	im.surface_end()


func _strike(cp: Vector3) -> void:
	var a := _rng.randf() * TAU
	var dist := _rng.randf_range(120.0, 420.0)
	var top := Vector3(cp.x + cos(a) * dist, 120.0, cp.z + sin(a) * dist)
	_make_bolt(top)
	_bolt.visible = true
	_bolt_t = 0.15
	_flash_t = 0.25
	# 雷声延迟 ≈ 距离 / 340 m/s（游戏里压缩到 1~3 秒）
	_thunder.append([clampf(dist / 140.0, 0.8, 3.0), clampf(1.4 - dist / 420.0, 0.4, 1.2)])


func tick(delta: float) -> void:
	if not State.ready_world:
		return
	var env = _env()
	if env == null:
		return
	var cam := get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam else Vector3.ZERO
	var kind := str(State.weather.get("kind", "sunny"))
	var h := State.hour_f()
	# ---- 雷暴 ----
	if kind == "storm":
		_next_bolt -= delta
		if _next_bolt <= 0.0:
			_next_bolt = _rng.randf_range(6.0, 18.0)
			_strike(cp)
	if _bolt_t > 0.0:
		_bolt_t -= delta
		_bolt.visible = _bolt_t > 0.0 and fmod(_bolt_t, 0.06) > 0.02     # 闪两三下
	else:
		_bolt.visible = false
	if _flash_t > 0.0:
		_flash_t -= delta
		_flash_boost = 2.2 * clampf(_flash_t / 0.25, 0.0, 1.0)
	else:
		_flash_boost = move_toward(_flash_boost, 0.0, delta * 8.0)
	if env.env:
		# 在 environment_ctl.update 之后叠加（同帧覆盖一次）
		(env.env as Environment).ambient_light_energy += _flash_boost
		(env.env as Environment).background_energy_multiplier += _flash_boost * 0.6
	for i in range(_thunder.size() - 1, -1, -1):
		_thunder[i][0] = float(_thunder[i][0]) - delta
		if float(_thunder[i][0]) <= 0.0:
			var sfx = get_tree().get_first_node_in_group("sfx")
			if sfx:
				sfx.play("hit", 0.3 + 0.15 * float(_thunder[i][1]))     # 第二参是 pitch：压低音高 ≈ 闷雷
			Juice.shake(0.05 * float(_thunder[i][1]), 0.4)
			_thunder.remove_at(i)
	# ---- 雨后彩虹 ----
	if _last_kind in ["rain", "storm"] and kind in ["sunny", "cloudy"] and h > 7.0 and h < 17.5:
		_rb_t = 90.0
		var bud = main.get_node_or_null("RobotBuddy")
		if bud and bud.active:
			bud._say_text("快看！彩虹！🌈", 5.0)
			bud._set_face("surprised", 4.0)
	if (h >= 20.0 or h < 5.0) and kind in ["rain", "storm"]:
		_rain_night = true
	_last_kind = kind
	if _rb_t > 0.0:
		_rb_t -= delta
		var a := clampf(_rb_t / 10.0, 0.0, 1.0) * clampf((90.0 - _rb_t) / 5.0, 0.0, 1.0)
		_rb_mat.set_shader_parameter("alpha", a)
		# 背对太阳：彩虹中心在"反太阳点"，环面竖直、朝向镜头
		var sun: DirectionalLight3D = env.sun
		var anti := -sun.global_transform.basis.z if sun else Vector3(1, -0.3, 0)
		anti.y = 0
		anti = anti.normalized() if anti.length() > 0.01 else Vector3.FORWARD
		var c := Vector3(cp.x, -60.0, cp.z) + anti * 420.0
		_rainbow.global_position = c
		_rainbow.look_at(Vector3(cp.x, c.y, cp.z), Vector3.UP)
		_rainbow.rotate_object_local(Vector3.RIGHT, PI / 2)      # Torus 默认躺在 XZ → 立起来
		_rainbow.visible = a > 0.01
	else:
		_rainbow.visible = false
	# ---- 晨雾 ----
	var misty := h >= 5.0 and h < 8.5 and (_rain_night or int(State.time.get("season", 0)) in [0, 2]) and kind != "storm"
	var want := 0.0
	if misty:
		want = 1.0 - smoothstep(7.0, 8.5, h)
	elif h >= 8.5:
		_rain_night = false
	_fog_k = move_toward(_fog_k, want, delta * 0.1)
	if _fog_k > 0.001 and env.env:
		var e: Environment = env.env
		e.fog_density += 0.006 * _fog_k
		e.fog_light_color = e.fog_light_color.lerp(Color(0.95, 0.9, 0.85), _fog_k * 0.6)
		if e.volumetric_fog_enabled:
			e.volumetric_fog_density += 0.01 * _fog_k
	# ---- 路面涟漪 ----
	var town = main.get("town")
	if town and town.road_mat:
		var rip := 1.0 if kind in ["rain", "storm"] else 0.0
		town.road_mat.set_shader_parameter("ripple", rip)
		if town.walk_mat:
			town.walk_mat.set_shader_parameter("ripple", rip)
