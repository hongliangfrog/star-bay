extends Node
## v68 性能调度：
##  1) 帧时间 EMA 超预算（低 33ms / 中 22ms / 高 18ms）连续 3 秒 → 按优先级依次关闭"装饰型"系统；回落 10 秒后逐个恢复
##  2) 画质 0 时直接关闭高开销装饰（SkyTraffic 鸟群 / Kites NPC / PlayerFX 贴花）
##  3) F10 显示调度状态（F9 是沙盘面板）
## 只切换 visible + process_mode，不销毁节点（恢复零成本）。

const SHEDDABLE := ["SkyTraffic", "Kites", "Performers", "SeasonDecor", "RiverLife", "CityCats", "NightCity", "AmbientLife", "StreetRobots"]
const BUDGET := [33.0, 22.0, 18.0]

var main: Node
var _ema := 16.0
var _over := 0.0
var _under := 0.0
var shed: Array = []
var _hud: Label
var _layer: CanvasLayer


func setup(m: Node) -> void:
	main = m
	name = "PerfGovernor"
	_layer = CanvasLayer.new()
	_layer.layer = 9
	add_child(_layer)
	_hud = Label.new()
	_hud.position = Vector2(12, 120)
	_hud.add_theme_font_size_override("font_size", 14)
	_hud.add_theme_constant_override("outline_size", 4)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.visible = false
	_layer.add_child(_hud)
	if Settings.quality <= 0:
		for n in LOW_LOCK:
			shed.append(n)
		call_deferred("_apply")


## v79：低画质常关的装饰；安全模式额外常关街头机器人与氛围小生命
var LOW_LOCK: Array:
	get:
		return ["SkyTraffic", "Kites", "AmbientLife", "StreetRobots"] if Settings.safe_mode else ["SkyTraffic", "Kites"]


func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k and k.pressed and not k.echo and k.keycode == KEY_F10:
		_hud.visible = not _hud.visible


func _apply() -> void:
	var indoor := bool(main.get("indoor"))
	for n in SHEDDABLE:
		var nd := main.get_node_or_null(n)
		if nd == null:
			continue
		var off: bool = n in shed
		if nd is Node3D and not indoor:
			(nd as Node3D).visible = not off
		if not indoor:
			nd.process_mode = Node.PROCESS_MODE_DISABLED if off else Node.PROCESS_MODE_INHERIT


func _process(delta: float) -> void:
	var ms := delta * 1000.0
	_ema = lerpf(_ema, ms, 0.05)
	var budget: float = BUDGET[clampi(Settings.quality, 0, 2)]
	if _ema > budget:
		_over += delta
		_under = 0.0
	else:
		_under += delta
		_over = 0.0
	if _over > 3.0:
		_over = 0.0
		for n in SHEDDABLE:
			if not (n in shed) and main.get_node_or_null(n):
				shed.append(n)
				_apply()
				break
	elif _under > 10.0 and not shed.is_empty():
		_under = 0.0
		if not (Settings.quality <= 0 and shed.back() in LOW_LOCK):
			shed.pop_back()
			_apply()
	if _hud.visible:
		_hud.text = "⚙ 帧 %.1fms / 预算 %.0fms · 脚本 %.1fms · 节点 %d · 绘制 %d · 休眠：%s" % [_ema, budget,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), ", ".join(PackedStringArray(shed)) if not shed.is_empty() else "无"]
