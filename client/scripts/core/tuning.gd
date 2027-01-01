extends Node
## 手感参数（Autoload: Tuning，v11）：读取 content/tuning.yaml（两级 section.key = 数值）。
## Tuning.f("camera", "fov", 60.0) 取值；set_value() 实时修改；save() 写回；F5 热重载。
## 另外负责读取 content/world.yaml 的 features: 特性开关（Tuning.feature("vehicles")）。

signal changed

var data: Dictionary = {}
var features: Dictionary = {}
var _comments: Dictionary = {}    # section.key → 行尾注释（保存时保留）


static func content_dir() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir() + "/content"


func _ready() -> void:
	reload()


func reload() -> void:
	data = {}
	_comments = {}
	var p := content_dir() + "/tuning.yaml"
	if FileAccess.file_exists(p):
		var sec := ""
		for raw in FileAccess.get_file_as_string(p).split("\n"):
			var line := raw
			var cmt := ""
			var hi := line.find("#")
			if hi >= 0:
				cmt = line.substr(hi)
				line = line.substr(0, hi)
			if line.strip_edges() == "":
				continue
			var ind := line.length() - line.lstrip(" ").length()
			var s := line.strip_edges()
			var c := s.find(":")
			if c < 0:
				continue
			var k := s.substr(0, c).strip_edges()
			var v := s.substr(c + 1).strip_edges()
			if ind == 0:
				sec = k
				data[sec] = {}
			elif sec != "":
				data[sec][k] = _val(v)
				_comments[sec + "." + k] = cmt
	_load_features()
	changed.emit()


func _load_features() -> void:
	features = {}
	var p := content_dir() + "/world.yaml"
	if not FileAccess.file_exists(p):
		return
	var inside := false
	for raw in FileAccess.get_file_as_string(p).split("\n"):
		var line := raw
		var hi := line.find("#")
		if hi >= 0:
			line = line.substr(0, hi)
		if line.strip_edges() == "":
			continue
		var ind := line.length() - line.lstrip(" ").length()
		var s := line.strip_edges()
		if ind == 0:
			inside = s.begins_with("features:")
			continue
		if inside:
			var c := s.find(":")
			if c > 0:
				features[s.substr(0, c).strip_edges()] = _val(s.substr(c + 1).strip_edges())
	# 1.2：命令行覆盖 --features=adventure=1,saga_2056=1（冒险套冒烟用；服务器对应环境变量 TOWN_FEATURES）
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--features="):
			for kv in a.substr(11).split(",", false):
				var p2: PackedStringArray = kv.split("=")
				if p2.size() == 2:
					features[p2[0].strip_edges()] = p2[1].strip_edges() in ["1", "true", "yes", "on"]


static func _val(v: String):
	if v in ["true", "True", "yes"]:
		return true
	if v in ["false", "False", "no"]:
		return false
	if v.is_valid_float():
		return float(v)
	return v


func f(sec: String, key: String, def := 0.0) -> float:
	var s = data.get(sec)
	if s is Dictionary and s.has(key):
		return float(s[key])
	return def


## 特性开关：未登记的特性默认开启
func feature(name: String) -> bool:
	return bool(features.get(name, true))


func set_value(sec: String, key: String, v: float) -> void:
	if not data.has(sec):
		data[sec] = {}
	data[sec][key] = v
	changed.emit()


func save() -> bool:
	var out := "# 手感参数（v11）：F4 面板实时调整，\"保存\"写回本文件；F5 热重载。\n# 格式：两级 section: key: 数值（只支持数字 / 布尔）\n"
	for sec in data:
		out += "\n%s:\n" % sec
		for k in data[sec]:
			var v = data[sec][k]
			var vs := ("true" if v else "false") if v is bool else str(snappedf(float(v), 0.001))
			var line := "  %s: %s" % [k, vs]
			var cm := str(_comments.get(sec + "." + k, ""))
			if cm != "":
				line = line.rpad(23) + cm
			out += line + "\n"
	var fa := FileAccess.open(content_dir() + "/tuning.yaml", FileAccess.WRITE)
	if fa == null:
		return false
	fa.store_string(out)
	fa.close()
	return true


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k and k.pressed and not k.echo and k.keycode == KEY_F5:
		reload()
		State.toast.emit("已重新加载手感参数与特性开关（F5）", "info")
