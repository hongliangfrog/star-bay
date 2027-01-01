extends Node3D
## 弹体（v17）：炮弹（抛物线）/ 导弹（追踪 + 尾烟）/ 酸液（抛物线，落地留持续伤害区）/ 能量弹。
## 命中地面或目标时爆炸（FX.explode）。

const FX := preload("res://scripts/invasion/fx.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var vel := Vector3.ZERO
var gravity := 0.0
var dmg := 50.0
var radius := 3.0
var team := "player"
var target: Node3D
var homing := 0.0
var life := 6.0
var kind := "shell"      # shell / missile / acid / bolt
var _mesh: MeshInstance3D
var _trail: CPUParticles3D


func setup(k: String, pos: Vector3, v: Vector3, d: float, r: float, t: String, col: Color) -> void:
	kind = k
	global_position = pos
	vel = v
	dmg = d
	radius = r
	team = t
	gravity = {"shell": 18.0, "acid": 14.0}.get(k, 0.0)
	homing = 5.0 if k == "missile" else 0.0
	_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.18 if k != "shell" else 0.25
	sm.height = sm.radius * 2
	_mesh.mesh = sm
	_mesh.material_override = FX.glow(col, 5.0)
	add_child(_mesh)
	_trail = CPUParticles3D.new()
	_trail.amount = 30
	_trail.lifetime = 0.6 if k == "missile" else 0.3
	_trail.local_coords = false
	_trail.gravity = Vector3(0, 0.5, 0)
	_trail.initial_velocity_max = 0.3
	_trail.scale_amount_min = 0.6
	_trail.scale_amount_max = 1.2
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	_trail.mesh = q
	var m := FX.glow(ArtStyle.sw("mist") if k == "missile" else col, 1.5 if k == "missile" else 3.0, 0.7)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	_trail.material_override = m
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.9))
	g.set_color(1, Color(1, 1, 1, 0))
	_trail.color_ramp = g
	add_child(_trail)


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		_boom(global_position)
		return
	if homing > 0.0 and target and is_instance_valid(target) and bool(target.get("alive")):
		var want := (target.global_position + Vector3(0, 1.0, 0) - global_position).normalized() * vel.length()
		vel = vel.lerp(want, clampf(homing * delta, 0, 1))
	vel.y -= gravity * delta
	var nxt := global_position + vel * delta
	var q := PhysicsRayQueryParameters3D.create(global_position, nxt, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		_boom(hit["position"])
		return
	for n in get_tree().get_nodes_in_group("combatants"):
		if not is_instance_valid(n) or str(n.get("team")) == team or not bool(n.get("alive")):
			continue
		var r := float(n.get("radius")) if n.get("radius") != null else 0.5
		var c: Vector3 = n.global_position + Vector3(0, float(n.get("aim_h")) if n.get("aim_h") != null else 1.0, 0)
		if c.distance_to(nxt) < r + 0.4:
			_boom(nxt)
			return
	global_position = nxt
	if nxt.y < -50.0:
		queue_free()


func _boom(p: Vector3) -> void:
	set_physics_process(false)
	if kind == "acid":
		_acid_pool(p)
	else:
		FX.explode(get_parent(), p, radius, dmg, team, kind == "shell" and radius > 5.0)
	queue_free()


## 酸液：落地留下 4 秒的持续伤害区（红圈），只伤玩家一方
func _acid_pool(p: Vector3) -> void:
	var host := get_parent()
	var pool := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.05
	pool.mesh = cm
	pool.material_override = FX.glow(ArtStyle.sw("neon_green"), 1.5, 0.45)
	host.add_child(pool)
	pool.global_position = p + Vector3(0, 0.05, 0)
	# 注意：弹体本身马上会被释放，这里只捕获局部值（lambda 内不能引用 self 的成员）
	var my_team := team
	var tick_dmg := dmg * 0.25
	var r := radius
	pool.set_meta("t", 0.0)
	var tick := Timer.new()
	tick.wait_time = 0.5
	tick.autostart = true
	tick.timeout.connect(func():
		if not is_instance_valid(pool):
			return
		pool.set_meta("t", float(pool.get_meta("t")) + 0.5)
		for n in pool.get_tree().get_nodes_in_group("combatants"):
			if is_instance_valid(n) and str(n.get("team")) != my_team and bool(n.get("alive")) \
					and Vector2(n.global_position.x - p.x, n.global_position.z - p.z).length() < r and n.has_method("take_enemy_hit"):
				n.take_enemy_hit(tick_dmg, p, true, null)
		if float(pool.get_meta("t")) >= 4.0:
			pool.queue_free())
	pool.add_child(tick)       # autostart 需要在进树之前设置
	FX.spark(host, p, ArtStyle.sw("neon_green"))


