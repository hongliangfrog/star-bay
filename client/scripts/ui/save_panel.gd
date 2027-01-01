extends RefCounted
## 存档槽 UI（v19）：暂停菜单「💾 存档」页。
## 协议：save {name} → saved；list_saves → saves [{name, kind(slot/daily), size, mtime}]；load {name} → 服务器重发 hello
## 需要口令的指令走 TownClient.send_auth（服务器 check_token）。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")


## content：要渲染进去的容器；refresh：重新渲染本页的回调
static func render(content: VBoxContainer, refresh: Callable) -> void:
	W.clear(content)
	content.add_child(UITheme.label("💾 存档", "HeadLabel", 20))
	content.add_child(UITheme.label("手动存档保存在服务器 saves/slots；每天零点自动快照一份（daily）。读档会重新载入整个世界。", "DimLabel"))
	# 新建存档
	var row := W.hbox(8)
	var ed := LineEdit.new()
	ed.placeholder_text = "存档名（中英文 / 数字 / _ -）"
	ed.text = "存档_" + Time.get_datetime_string_from_system(false, true).replace(":", "").replace(" ", "_").replace("-", "").replace("T", "_")
	ed.max_length = 40
	ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ed)
	row.add_child(W.button("保存", func():
		var nm := ed.text.strip_edges()
		TownClient.send_auth("save", {"name": nm}, func(m):
			if str(m.get("type", "")) == "saved":
				State.toast.emit("已保存：%s" % str(m.get("name", nm)), "ok")
				refresh.call()
			else:
				State.toast.emit(str(m.get("error", "保存失败")), "error")), "AccentButton"))
	content.add_child(row)
	content.add_child(W.divider())
	var list_box := W.vbox(6)
	list_box.add_child(UITheme.label("读取中……", "DimLabel"))
	content.add_child(list_box)
	TownClient.request("list_saves", {}, func(m):
		if not is_instance_valid(list_box):
			return
		W.clear(list_box)
		var saves: Array = m.get("saves", []) if m.get("saves") is Array else []
		if saves.is_empty():
			list_box.add_child(UITheme.label("还没有存档。", "DimLabel"))
			return
		# 新的在前；手动存档在自动快照之前
		saves.sort_custom(func(a, b):
			if str(a.get("kind")) != str(b.get("kind")):
				return str(a.get("kind")) == "slot"
			return float(a.get("mtime", 0)) > float(b.get("mtime", 0)))
		var shown := {"daily": 0}
		for s in saves:
			var kind := str(s.get("kind", "slot"))
			if kind == "daily":
				shown["daily"] += 1
				if int(shown["daily"]) > 7:
					continue
			list_box.add_child(_row(s, refresh)))


static func _row(s: Dictionary, _refresh: Callable) -> Control:
	var nm := str(s.get("name", ""))
	var kind := str(s.get("kind", "slot"))
	var h := W.hbox(10)
	h.add_child(UITheme.chip("手动" if kind == "slot" else "自动", Palette.ACCENT if kind == "slot" else Palette.TEXT_MUTED))
	var l := UITheme.label(nm, "TitleLabel", 14)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var dt := Time.get_datetime_string_from_unix_time(int(float(s.get("mtime", 0))), true)
	h.add_child(UITheme.label("%s · %d KB" % [dt, int(float(s.get("size", 0)) / 1024.0)], "MutedLabel"))
	# lambda 按值捕获局部变量 → 用字典持有按钮引用
	var confirm := {"armed": false, "btn": null}
	var btn: Button = W.button("读取", func():
		# 二次确认：当前进度会被替换
		if not confirm["armed"]:
			confirm["armed"] = true
			if confirm["btn"]:
				(confirm["btn"] as Button).text = "确认读取？"
			return
		TownClient.send_auth("load", {"name": nm}, func(m):
			if str(m.get("type", "")) == "error":
				State.toast.emit(str(m.get("error", "读档失败")), "error"))
		State.toast.emit("正在读取 %s……" % nm, "info"), "TabButton")
	confirm["btn"] = btn
	h.add_child(btn)
	return h
