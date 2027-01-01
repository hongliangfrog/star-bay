extends Node
## 调试：加载 EXTRA_SYSTEMS 与 story/combat 下所有脚本，打印无法实例化的（由 main 在 --parse-check 参数下挂载后退出）

func _ready() -> void:
	var files: Array = preload("res://scripts/world/fx_util.gd").EXTRA_SYSTEMS.duplicate()
	for dir in ["res://scripts/story", "res://scripts/combat", "res://scripts/world"]:
		var d := DirAccess.open(dir)
		if d:
			for f in d.get_files():
				if f.ends_with(".gd"):
					files.append(dir.path_join(f))
	var bad := 0
	for f in files:
		var s = load(f)
		if not (s is GDScript) or not (s as GDScript).can_instantiate():
			print("[PARSE] BAD ", f)
			bad += 1
	print("[PARSE] DONE %d files, %d bad" % [files.size(), bad])
	get_tree().quit(1 if bad > 0 else 0)
