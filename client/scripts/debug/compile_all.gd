extends SceneTree
## v82：全量强制编译检查。headless --import 只编译场景/主链引用到的脚本，
## 运行期才 load 的脚本（如 EXTRA_SYSTEMS 动态注册的面板）里的 Parse Error 会漏检
## （实例：life_panels_v82 的 _on_close 未声明直到冒烟才暴露）。
## 本脚本把 res://scripts 与 res://scenes 下所有 .gd 逐个 load()，任何解析/编译错误
## 都会由 Godot 打到 stderr，同时这里汇总计数。
## 用法：timeout 300 "$GODOT" --headless --path client --script res://scripts/debug/compile_all.gd

func _initialize() -> void:
	var files: Array[String] = []
	_collect("res://scripts", files)
	_collect("res://scenes", files)
	files.sort()
	var fails := 0
	for f in files:
		if load(f) == null:
			push_error("COMPILE FAIL: " + f)
			fails += 1
	print("compile_all: checked=%d fails=%d" % [files.size(), fails])
	quit(1 if fails > 0 else 0)


func _collect(path: String, out: Array[String]) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	da.list_dir_begin()
	var n := da.get_next()
	while n != "":
		if n.begins_with("."):
			n = da.get_next()
			continue
		var p := path + "/" + n
		if da.current_is_dir():
			_collect(p, out)
		elif n.ends_with(".gd"):
			out.append(p)
		n = da.get_next()
	da.list_dir_end()
