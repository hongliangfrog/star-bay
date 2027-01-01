extends SceneTree
## v82 探针：对比 hero_m 与 adult_a 导入后 Idle 轨道全集与骨骼名（临时调试用）


func _dump(p: String) -> void:
	var ps := load(p)
	var n: Node3D = ps.instantiate()
	var skel: Skeleton3D = null
	var ap: AnimationPlayer = null
	for c in n.find_children("*", "Skeleton3D", true, false):
		skel = c
		break
	for c in n.find_children("*", "AnimationPlayer", true, false):
		ap = c
		break
	var bn := PackedStringArray()
	for i in skel.get_bone_count():
		bn.append(skel.get_bone_name(i))
	print("DUMP ", p, " bones=", skel.get_bone_count(), " bones[", ",".join(bn), "]")
	var a := ap.get_animation("Idle")
	var tp := PackedStringArray()
	for i in a.get_track_count():
		var path: NodePath = a.track_get_path(i)
		tp.append(str(path) + "|" + str(a.track_get_type(i)))
	print("DUMP tracks(", a.get_track_count(), ")=", ",".join(tp))
	n.free()


func _initialize() -> void:
	_dump("res://assets/models/characters/adult_a.glb")
	_dump("res://assets/models/characters/v82/hero_m.glb")
	quit(0)
