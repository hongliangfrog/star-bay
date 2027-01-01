extends Node
## 沉浸 HUD（v11）：默认只保留 3 项 —— 时间 / 天气（左上状态卡的时钟部分）、情绪（情绪栏）、交互提示。
## 其余（金钱、需求环、任务追踪、快捷栏、按键提示）：
##   - 按住 Tab 以外的 Alt（或短按 H）时全部淡入；
##   - 相关事件发生时（金钱变动 / 任务更新 / 切换物品）单独淡入，5 秒后淡出；
##   - 设置 features.hud_full = true（完整模式）时始终显示。

const SHOW_SECS := 5.0

var life: Node
var _until: Dictionary = {}      # 元素名 → 显示到的时间戳（秒）
var _peek := false
var _shown: Dictionary = {}


func setup(l: Node) -> void:
	life = l
	State.server_msg.connect(_on_msg)
	if life.hud.has_signal("money_changed"):
		life.hud.money_changed.connect(func(): reveal("money"))
	if life.hotbar.has_signal("hold_changed"):
		life.hotbar.hold_changed.connect(func(_h): reveal("hotbar"))


func full() -> bool:
	return Tuning.feature("hud_full")


func reveal(name: String, secs := SHOW_SECS) -> void:
	_until[name] = _now() + secs


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"quest_update", "story_state", "story_event", "quest_daily":
			reveal("tracker", 6.0)
		"life_event":
			if str(m.get("kind", "")) == "moodlet":
				reveal("needs")


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not life.active:
		return
	if k.keycode == KEY_ALT:
		_peek = k.pressed
	elif k.keycode == KEY_H and k.pressed and not k.echo:
		for n in ["money", "needs", "tracker", "hotbar", "hints"]:
			reveal(n, 6.0)


func _want(name: String) -> bool:
	return full() or _peek or _now() < float(_until.get(name, 0.0))


func _show(node: CanvasItem, name: String, on: bool) -> void:
	if node == null:
		return
	if _shown.has(name) and bool(_shown[name]) == on:
		return
	_shown[name] = on
	Juice.fade(node, 1.0 if on else 0.0, 0.25 if on else 0.4)


func update(_delta: float, modal: bool) -> void:
	if not life.active:
		return
	var hud = life.hud
	# 金钱行（状态卡下半部分）
	_show(hud.money_row, "money", _want("money") and not modal)
	_show(hud.money_divider, "money_div", _want("money") and not modal)
	_show(hud.needs_box, "needs", _want("needs") and not modal)
	_show(hud.hints_node(), "hints", _want("hints") and not modal)
	var tr_on: bool = _want("tracker") and not (life.service_ui.is_active() or life.pause_menu.visible or life.phone.visible)
	_show(life.tracker, "tracker", tr_on)
	_show(hud.tracker_node(), "hud_tracker", tr_on)
	_show(life.hotbar, "hotbar", _want("hotbar") and not modal)
