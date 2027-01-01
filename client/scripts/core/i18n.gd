extends Node
## 多语言（Autoload: I18n，v14.1）：I18n.t("key", {"n": 3}) → 当前语言文本；缺失时回落到中文，再回落到键名。
## 文本：content/i18n/<lang>.yaml（一行一个 key: "文本"，支持 {占位符}）。切换：Settings.set_value("language", "en")。

signal changed

var lang := "zh"
var _tables: Dictionary = {}


func _ready() -> void:
	lang = str(Settings.get("language")) if Settings.get("language") else "zh"
	_load("zh")
	if lang != "zh":
		_load(lang)
	Settings.changed.connect(func():
		var l := str(Settings.language)
		if l != lang:
			lang = l
			_load(l)
			changed.emit())


static func content_dir() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir() + "/content/i18n"


func _load(l: String) -> void:
	var p := content_dir() + "/%s.yaml" % l
	var t := {}
	if FileAccess.file_exists(p):
		for raw in FileAccess.get_file_as_string(p).split("\n"):
			var s := raw.strip_edges()
			if s == "" or s.begins_with("#"):
				continue
			var c := s.find(":")
			if c <= 0:
				continue
			var k := s.substr(0, c).strip_edges()
			var v := s.substr(c + 1).strip_edges()
			if v.begins_with("\"") and v.ends_with("\"") and v.length() >= 2:
				v = v.substr(1, v.length() - 2).replace("\\n", "\n").replace("\\\"", "\"")
			t[k] = v
	_tables[l] = t


func t(key: String, args: Dictionary = {}) -> String:
	var s = (_tables.get(lang, {}) as Dictionary).get(key)
	if s == null:
		s = (_tables.get("zh", {}) as Dictionary).get(key, key)
	var out := str(s)
	for k in args:
		out = out.replace("{%s}" % k, str(args[k]))
	return out


func languages() -> Array:
	return [["zh", "简体中文"], ["en", "English"]]
