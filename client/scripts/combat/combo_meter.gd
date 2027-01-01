extends CanvasLayer
## v69 连击计量：所有战斗（山海界 / 保卫战 / 剧情 fight·boss）共用。
##   hit(pos, dmg, heavy, crit) → 伤害数字飘字（暴击放大 + 金色）+ 连击数 +1
##   连击 2.2 秒不续则结算；段位 D→C→B→A→S→SSS（屏幕右侧大字，升段时弹跳 + 音效）
##   kill() → 击杀 +3 连击，并记录最高连击 user://combo.json
## 单例式：组 "combo_meter"，由 main 挂载；其它脚本 get_first_node_in_group("combo_meter")。

const FX := preload("res://scripts/world/fx_util.gd")
const SAVE := "user://combo.json"
const RANKS := [[0, "", Color.WHITE], [5, "D", Color(0.7, 0.75, 0.8)], [12, "C", Color(0.5, 0.85, 1.0)], [22, "B", Color(0.5, 1.0, 0.6)],
	[35, "A", Color(1.0, 0.85, 0.3)], [55, "S", Color(1.0, 0.45, 0.25)], [90, "SSS", Color(1.0, 0.3, 0.8)]]
const WORDS := {"D": "不错", "C": "漂亮", "B": "精彩", "A": "华丽", "S": "无双", "SSS": "星湾传说"}

var count := 0
var best := 0
var _t := 0.0
var _rank_i := 0
var _root: Control
var _num: Label
var _rank: Label
var _word: Label
var _bar: ColorRect
var _save: Dictionary = {}


func setup(_m: Node) -> void:
	name = "ComboMeter"
	layer = 8
	add_to_group("combo_meter")
	_save = FX.read_json(SAVE)
	best = int(_save.get("best", 0))
	_root = Control.new()
	_root.anchor_left = 1.0
	_root.anchor_right = 1.0
	_root.anchor_top = 0.3
	_root.offset_left = -300
	_root.offset_right = -30
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_rank = _lbl(96, Vector2(0, 0))
	_num = _lbl(40, Vector2(0, 110))
	_word = _lbl(26, Vector2(0, 160))
	_bar = ColorRect.new()
	_bar.position = Vector2(20, 200)
	_bar.size = Vector2(250, 6)
	_bar.color = Color(1, 1, 1, 0.8)
	_root.add_child(_bar)
	_root.modulate.a = 0.0


func _lbl(size: int, pos: Vector2) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(270, size + 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_root.add_child(l)
	return l


func hit(pos: Vector3, dmg: float, heavy: bool, crit := false) -> void:
	count += 1
	_t = 2.2
	var col := Color(1.0, 0.85, 0.3) if crit else (Color(1.0, 0.55, 0.3) if heavy else Color(1, 1, 1))
	var txt := ("💥%d" if crit else "%d") % int(round(dmg))
	Juice.float_text(pos + Vector3(randf_range(-0.4, 0.4), 1.8, randf_range(-0.4, 0.4)), txt, col, 96 if crit else (76 if heavy else 60))
	_refresh(true)


## 只计数不飘字（枪械 / 已有伤害数字的系统）
func bump(killed := false) -> void:
	count += 3 if killed else 1
	_t = 2.2
	_refresh(true)


func kill(pos: Vector3) -> void:
	count += 3
	_t = 2.6
	Juice.float_text(pos + Vector3(0, 2.4, 0), "KO!", Color(1.0, 0.35, 0.3), 110)
	_refresh(true)


func _refresh(bump: bool) -> void:
	var ri := 0
	for i in RANKS.size():
		if count >= int(RANKS[i][0]):
			ri = i
	_num.text = "%d HIT" % count if count > 1 else ""
	var r: String = RANKS[ri][1]
	_rank.text = r
	_rank.add_theme_color_override("font_color", RANKS[ri][2])
	_word.text = str(WORDS.get(r, ""))
	_root.modulate.a = 1.0 if count > 1 else 0.0
	if bump:
		_num.pivot_offset = _num.size / 2
		var tw := create_tween()
		tw.tween_property(_num, "scale", Vector2(1.25, 1.25), 0.05)
		tw.tween_property(_num, "scale", Vector2.ONE, 0.12)
	if ri > _rank_i:
		_rank.pivot_offset = _rank.size / 2
		_rank.scale = Vector2(1.8, 1.8)
		var tw2 := create_tween()
		tw2.tween_property(_rank, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		Juice.play("win" if ri < 5 else "chapter")
		if ri >= 5:
			Juice.slowmo(0.35, 0.4)
	_rank_i = ri


func reset() -> void:
	if count > best:
		best = count
		_save["best"] = best
		FX.write_json(SAVE, _save)
		if best >= 20:
			State.toast.emit("🔥 新的最高连击：%d" % best, "ok")
	count = 0
	_rank_i = 0
	_refresh(false)


func _process(delta: float) -> void:
	if count <= 0:
		return
	_t -= delta
	_bar.size.x = 250.0 * clampf(_t / 2.2, 0.0, 1.0)
	if _t <= 0.0:
		reset()
