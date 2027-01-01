extends Node
## 1.2 全局文字修正（界面巡检 tools/playtest.sh --playtest-ui 发现 5 个面板 16 处文字被压没）：
## 1) 自动换行的 Label 如果还带「省略号截断」，Godot 不按文字算最小高度 → 高度 1 px，整段看不见。
##    自动换行的 Label 一律改成不截断（换行本身就解决溢出）。
## 2) 带省略号的 Label 放在横排（HBoxContainer）里、又没设横向撑满 → 最小宽度 0，被挤成 1 px。
##    这种情况给它横向撑满，让它吃掉剩余宽度（真放不下时照样显示省略号）。
## 每个 Label 进场景树时处理一次（下一帧，等调用方设完属性）。
func _ready() -> void:
	name = "LabelFix"
	get_tree().node_added.connect(_on_added)


func _on_added(n: Node) -> void:
	if n is Label:
		_fix.call_deferred(n)


static func _fix(l: Label) -> void:
	if not is_instance_valid(l):
		return
	if l.autowrap_mode != TextServer.AUTOWRAP_OFF and l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
		l.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	elif l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING and l.get_parent() is HBoxContainer \
			and not (l.size_flags_horizontal & Control.SIZE_EXPAND) and l.custom_minimum_size.x < 1.0:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
