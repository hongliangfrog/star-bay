extends SceneTree
## v82 探针：检查 v82/v82_hero 人物资产接入链（临时调试用）


func _initialize() -> void:
	var AL = load("res://scripts/world/asset_library.gd")
	AL.call("load_manifest", true)
	for k in ["v82", "v82_hero", "default"]:
		var s: Dictionary = AL.call("spec", "characters", k)
		print("spec[%s]=%s" % [k, JSON.stringify(s)])
		if not s.is_empty():
			var p: String = AL.call("_pick_path", s, "player" if k == "v82_hero" else "a")
			print("  pick_path=", p, " exists=", ResourceLoader.exists(p) if p != "" else false)
	var got: Dictionary = AL.call("character", "player", "abc123")
	print("character(player) empty=", got.is_empty())
	if not got.is_empty():
		var n = got["node"]
		print("  node=", n.name, " meshes=", n.find_children("*", "MeshInstance3D", true, false).size(),
			" skel=", n.find_children("*", "Skeleton3D", true, false).size())
	quit(0)
