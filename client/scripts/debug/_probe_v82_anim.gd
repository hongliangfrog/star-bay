extends SceneTree
## v82 探针：检查 hero_m.glb 在 Godot 导入后的动画绑定（临时调试用）


func _initialize() -> void:
	var ps := load("res://assets/models/characters/v82/hero_m.glb")
	if ps == null:
		print("PROBE load FAIL")
		quit(1)
		return
	var n: Node3D = ps.instantiate()
	var skel: Skeleton3D = null
	var ap: AnimationPlayer = null
	for c in n.find_children("*", "Skeleton3D", true, false):
		skel = c
		break
	for c in n.find_children("*", "AnimationPlayer", true, false):
		ap = c
		break
	print("PROBE root=", n.name, " skel=", skel.name if skel else null, " ap=", ap.name if ap else null)
	if skel:
		var names := PackedStringArray()
		for i in range(mini(8, skel.get_bone_count())):
			names.append(skel.get_bone_name(i))
		print("PROBE bones=", skel.get_bone_count(), " list=", " ".join(names))
	if ap:
		var lst := ap.get_animation_list()
		print("PROBE anim_count=", lst.size(), " has_Idle=", lst.has("Idle"))
		if lst.has("Idle"):
			var a := ap.get_animation("Idle")
			var tp0 := a.track_get_path(0)
			print("PROBE Idle tracks=", a.get_track_count(), " t0=", tp0, " t0type=", a.track_get_type(0))
			# 检查轨道骨骼是否在 skeleton 里
			var miss := 0
			for i in a.get_track_count():
				var p: NodePath = a.track_get_path(i)
				var bone := str(p.get_name(p.get_name_count() - 1))
				if skel and skel.find_bone(bone) < 0:
					miss += 1
			print("PROBE Idle tracks bone-missing=", miss, "/", a.get_track_count())
			ap.play("Idle")
			print("PROBE after play current=", ap.current_animation, " playing=", ap.is_playing())
	quit(0)
