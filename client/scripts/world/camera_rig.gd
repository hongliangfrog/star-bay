extends Node3D
## RTS 式镜头：WASD/方向键平移、鼠标中键或右键拖拽旋转、左键拖拽平移、滚轮缩放、Q/E 旋转；
## 跟随选中居民；热点事件自动运镜（可在设置中开关）。

signal picked(agent_id: String)
signal picked_ground(pos: Vector3)

@export var min_dist := 14.0
@export var max_dist := 320.0
@export var bounds := 230.0

var cam: Camera3D
var yaw := deg_to_rad(-35.0)
var pitch := deg_to_rad(-48.0)
var dist := 150.0
var _target_dist := 150.0
var _focus := Vector3.ZERO
var _focus_target := Vector3.ZERO
var follow: Node3D = null
var _drag_rot := false
var _drag_pan := false
var _drag_moved := 0.0
var _press_pos := Vector2.ZERO
var ui_blocking := false
var _tour_until := 0.0
var _intro := true


func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 45.0
	cam.near = 0.5
	cam.far = 1600.0
	add_child(cam)
	_focus = Vector3(-10, 0, -10)
	_focus_target = _focus
	dist = 360.0
	_target_dist = 170.0
	_apply()


func focus_on(p: Vector3, d: float = -1.0) -> void:
	_focus_target = Vector3(p.x, 0, p.z)
	if d > 0:
		_target_dist = clampf(d, min_dist, max_dist)


func follow_node(n: Node3D) -> void:
	follow = n
	if n and _target_dist > 60.0:
		_target_dist = 40.0


func tour_to(p: Vector3, seconds: float = 6.0) -> void:
	if follow != null:
		return
	focus_on(p, 55.0)
	_tour_until = Time.get_ticks_msec() / 1000.0 + seconds


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_target_dist = clampf(_target_dist * 0.88, min_dist, max_dist)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_target_dist = clampf(_target_dist * 1.13, min_dist, max_dist)
		elif mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_drag_rot = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag_pan = true
				_drag_moved = 0.0
				_press_pos = mb.position
			else:
				_drag_pan = false
				if _drag_moved < 6.0:
					_pick(mb.position)
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if _drag_rot:
			yaw -= mm.relative.x * 0.006
			pitch = clampf(pitch - mm.relative.y * 0.004, deg_to_rad(-85.0), deg_to_rad(-12.0))
		elif _drag_pan:
			_drag_moved += mm.relative.length()
			if _drag_moved >= 6.0:
				follow = null
				var k := dist * 0.0022
				var right := Vector3(cos(yaw), 0, -sin(yaw))
				var fwd := Vector3(sin(yaw), 0, cos(yaw))
				_focus_target -= right * mm.relative.x * k
				_focus_target -= fwd * mm.relative.y * k
	elif ev is InputEventPanGesture:
		var pg := ev as InputEventPanGesture
		_target_dist = clampf(_target_dist * (1.0 + pg.delta.y * 0.05), min_dist, max_dist)
	elif ev is InputEventMagnifyGesture:
		var mg := ev as InputEventMagnifyGesture
		_target_dist = clampf(_target_dist / mg.factor, min_dist, max_dist)


func _pick(screen_pos: Vector2) -> void:
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 2000.0)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	q.collision_mask = 2 | 32    # v82：点选射线同时探测 32 层（角色点选区已从 2 迁到 32）
	var hit := space.intersect_ray(q)
	var col = hit.get("collider")
	if col != null and col.has_meta("agent_id"):
		picked.emit(str(col.get_meta("agent_id")))
		return
	# 屏幕空间兜底：选离点击最近的角色（角色很小，便于点中）
	var best := ""
	var best_d := 38.0
	for node in get_tree().get_nodes_in_group("characters"):
		var n = node
		if not n.visible:
			continue
		var p: Vector3 = n.global_position + Vector3(0, 1.0, 0)
		if cam.is_position_behind(p):
			continue
		var sp := cam.unproject_position(p)
		var d := sp.distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = n.id
	if best != "":
		picked.emit(best)
		return
	# 地面
	if dir.y < -0.001:
		var t := -from.y / dir.y
		picked_ground.emit(from + dir * t)


func _process(delta: float) -> void:
	if not ui_blocking:
		var move := Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			move.y -= 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			move.y += 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			move.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			move.x += 1
		if Input.is_key_pressed(KEY_Q):
			yaw += delta * 1.4
		if Input.is_key_pressed(KEY_E):
			yaw -= delta * 1.4
		if move != Vector2.ZERO:
			follow = null
			var sp := dist * 0.9 * (2.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
			var right := Vector3(cos(yaw), 0, -sin(yaw))
			var fwd := Vector3(sin(yaw), 0, cos(yaw))
			_focus_target += (right * move.x + fwd * move.y) * sp * delta
	if follow != null and is_instance_valid(follow):
		_focus_target = follow.global_position
	elif follow != null:
		follow = null
	_focus_target.x = clampf(_focus_target.x, -bounds, bounds)
	_focus_target.z = clampf(_focus_target.z, -bounds, bounds)
	var k := clampf(delta * (4.0 if follow else 6.0), 0.0, 1.0)
	_focus = _focus.lerp(_focus_target, k)
	dist = lerpf(dist, _target_dist, clampf(delta * (1.2 if _intro else 6.0), 0.0, 1.0))
	if _intro:
		yaw += delta * 0.12
		if absf(dist - _target_dist) < 3.0:
			_intro = false
	_apply()


func _apply() -> void:
	var off := Vector3(0, 0, dist).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)
	cam.global_position = _focus + off
	cam.look_at(_focus + Vector3(0, 1.5, 0), Vector3.UP)


func focus_point() -> Vector3:
	return _focus


func is_touring() -> bool:
	return Time.get_ticks_msec() / 1000.0 < _tour_until


