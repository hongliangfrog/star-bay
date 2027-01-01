extends "res://scripts/invasion/vehicle_base.gd"
## 防空炮台（v17）：固定位置；鼠标瞄准，左键四联装连射，右键高爆弹（大范围，慢）

var _head: Node3D
var _spin := 0.0


func _ready() -> void:
	radius = 1.8
	aim_h = 2.0
	cam_dist = 7.0
	cam_height = 3.5


func _build_mesh() -> void:
	_cyl(1.6, 1.0, Vector3(0, 0.5, 0), "stone_dark")
	_cyl(1.0, 1.2, Vector3(0, 1.6, 0), "charcoal")
	_head = Node3D.new()
	_head.position.y = 2.6
	_mesh.add_child(_head)
	_box(Vector3(1.8, 1.0, 1.6), Vector3(0, 0, 0), "moss", 0.6, _head)
	for i in 4:
		var x := -0.45 + (i % 2) * 0.9
		var y := 0.2 - float(i >= 2) * 0.4
		_cyl(0.1, 2.4, Vector3(x, y, 1.6), "graphite", _head, Vector3(PI / 2, 0, 0))
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 1.6
	sh.height = 3.2
	cs.shape = sh
	cs.position.y = 1.6
	add_child(cs)


func _drive(delta: float) -> void:
	velocity = Vector3.ZERO
	var to := aim_point(250.0) - (global_position + Vector3(0, 2.6, 0))
	var want_yaw := atan2(to.x, to.z) - rotation.y
	_head.rotation.y = lerp_angle(_head.rotation.y, want_yaw, clampf(delta * 10, 0, 1))
	_head.rotation.x = lerpf(_head.rotation.x, -atan2(to.y, Vector2(to.x, to.z).length()), clampf(delta * 10, 0, 1))
	_spin = move_toward(_spin, 0.0, delta * 2.0)


func _barrels() -> Vector3:
	var yaw := rotation.y + _head.rotation.y
	var p := _head.rotation.x
	return global_position + Vector3(0, 2.6, 0) + Vector3(sin(yaw) * cos(p), -sin(p), cos(yaw) * cos(p)) * 2.8


func _fire_primary() -> void:
	var g: Dictionary = spec.get("gun", {"dmg": 14, "rate": 8})
	_cd1 = 1.0 / float(g.get("rate", 8))
	hitscan(_barrels(), aim_point(250.0), float(g.get("dmg", 14)), "lamp_warm")
	FX.muzzle(get_parent(), _barrels(), ArtStyle.sw("lamp_warm"))
	Juice.shake(0.03, 0.05)
	Juice.play("switch", 1.9)


func _fire_secondary() -> void:
	_cd2 = 3.0
	shoot_shell(_barrels(), aim_point(250.0), 55.0, 120.0, 7.0, true, "amber")
	Juice.shake(0.12, 0.2)


func _armor() -> float:
	return 0.5
