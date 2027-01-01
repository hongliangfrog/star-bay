extends StaticBody3D
## 母巢护盾节点（v17）：只要还有节点在，母巢本体免疫伤害；节点之间用能量线连到母巢。

const FX := preload("res://scripts/invasion/fx.gd")
const Hitbox := preload("res://scripts/combat/hitbox.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var team := "enemy"
var alive := true
var radius := 1.2
var aim_h := 2.0
var hp := 500.0
var owner_m: Node3D
var _beam: MeshInstance3D
var _core: MeshInstance3D


func setup(pos: Vector3, m: Node3D) -> void:
	owner_m = m
	hp = float(m.spec.get("hp", 6000)) * 0.08
	add_to_group("combatants")
	collision_layer = 16
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 1.0
	sh.height = 4.0
	cs.shape = sh
	cs.position.y = 2.0
	add_child(cs)
	_core = MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(1.6, 4.0, 1.6)
	_core.mesh = pm
	_core.material_override = FX.glow(ArtStyle.sw("neon_cyan"), 3.0)
	_core.position.y = 2.0
	add_child(_core)
	_beam = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.2, 0.2, 1.0)
	_beam.mesh = bm
	_beam.material_override = FX.glow(ArtStyle.sw("neon_cyan"), 3.0, 0.6)
	_beam.top_level = true
	add_child(_beam)
	global_position = pos


func _process(_d: float) -> void:
	_core.rotation.y += _d * 1.5
	if owner_m and is_instance_valid(owner_m):
		var a := global_position + Vector3(0, 3.5, 0)
		var b := owner_m.global_position + Vector3(0, 3.0, 0)
		_beam.global_position = (a + b) / 2
		_beam.scale = Vector3(1, 1, a.distance_to(b))
		_beam.look_at(b, Vector3.UP)


func take_hit(dmg: float, _p: float, _from: Vector3, heavy: bool) -> bool:
	if not alive:
		return false
	hp -= dmg
	Hitbox.number(get_tree().current_scene, global_position + Vector3(0, 4.5, 0), dmg, "heavy" if heavy else "normal")
	if hp <= 0.0:
		alive = false
		remove_from_group("combatants")
		FX.explode(get_parent(), global_position + Vector3(0, 2, 0), 5.0, 0.0, team, true)
		Juice.float_text(global_position + Vector3(0, 5, 0), "护盾节点 已摧毁", ArtStyle.sw("gold"), 56)
		queue_free()
	return true


