extends Node3D
## v45 剧情导演：监听服务器 story_state。当前目标 trigger 为 "ev:<名字>" 且带 piece 参数时：
##   1) 在 piece.at 处放一个剧情光柱入口（"❗ 剧情"），玩家走进 4m 内按 E（或 auto: true 直接开始）
##   2) 按 piece.kind 实例化 story/sp_<kind>.gd，开始关卡
##   3) 完成 → FX.ping("ev:<名字>")（服务器推进剧情）；失败 → 可在入口重试
## 关卡结果（评级）存 user://story_grades.json，供章节结算卡 / 称号使用。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const SAVE := "user://story_grades.json"

var main: Node
var obj: Dictionary = {}
var piece: Node3D                # 进行中的关卡
var _entry: Node3D
var _entry_pos := Vector3.ZERO
var _entry_lbl: Label3D
var _ev := ""
var _grades: Dictionary = {}
var _auto_started := ""


func setup(m: Node) -> void:
	main = m
	name = "StoryDirector"
	_grades = FX.read_json(SAVE)
	State.server_msg.connect(_on_msg)


func _on_msg(m: Dictionary) -> void:
	if str(m.get("type", "")) != "story_state":
		return
	var o = m.get("objective")
	obj = o if o is Dictionary else {}
	var trig := str(obj.get("trigger", ""))
	var pc = obj.get("piece")
	if trig.begins_with("ev:") and pc is Dictionary:
		if trig != _ev:
			_ev = trig
			_place_entry(pc)
	elif trig != _ev:
		_ev = ""
		_clear_entry()


func active() -> bool:
	return piece != null and is_instance_valid(piece)


func flags() -> Dictionary:
	var f = obj.get("flags", {})
	return f if f is Dictionary else {}


# ================================================================ 入口 ====
func _place_entry(pc: Dictionary) -> void:
	_clear_entry()
	var a = pc.get("at", [0, 0])
	_entry_pos = Vector3(float(a[0]), 0.2, float(a[1])) if a is Array and a.size() >= 2 else Vector3.ZERO
	_entry = Node3D.new()
	add_child(_entry)
	_entry.global_position = _entry_pos
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.2
	cm.bottom_radius = 1.6
	cm.height = 40.0
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.albedo_color = Color(0.4, 0.8, 1.0, 0.18)
	beam.material_override = bm
	beam.position.y = 20.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_entry.add_child(beam)
	var ring := FX.cyl(_entry, 2.0, 2.0, 0.05, Vector3(0, 0.05, 0), FX.mat(Color(0.4, 0.85, 1.0), 0.3, 3.0), 32)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_entry_lbl = FX.label(_entry, "❗ %s（E 开始）" % str(pc.get("title", "剧情")), Vector3(0, 3.2, 0), 56, Color(0.8, 1.3, 1.6), false)
	_entry_lbl.no_depth_test = true
	_entry_lbl.pixel_size = 0.012
	if bool(pc.get("auto", false)):
		_auto_started = ""


func _clear_entry() -> void:
	if _entry:
		_entry.queue_free()
		_entry = null


## 小地图 / 导航用：当前剧情关卡入口
func entry_pos() -> Variant:
	return _entry_pos if _entry else null


# ================================================================ 关卡 ====
func start_piece() -> bool:
	var pc = obj.get("piece")
	if not (pc is Dictionary) or active():
		return false
	var path := "res://scripts/story/sp_%s.gd" % str(pc.get("kind", ""))
	if not ResourceLoader.exists(path):
		# 关卡脚本缺失：直接判定完成，避免剧情卡死
		push_warning("StoryDirector: 缺少关卡脚本 %s，自动跳过" % path)
		_on_done(true, "B", 0)
		return true
	piece = load(path).new()
	add_child(piece)
	piece.finished.connect(_on_done)
	piece.begin(main, pc)
	if _entry:
		_entry.visible = false
	var bud = main.get_node_or_null("RobotBuddy")
	if bud and bud.get("active") and pc.has("buddy_line"):
		bud._say_text(str(pc["buddy_line"]), 4.0)
	return true


func _on_done(ok: bool, grade: String, score: int) -> void:
	var ev := _ev
	if active():
		piece.cleanup()
	piece = null
	if ok:
		var cc = main.get_node_or_null("ChapterCard")
		if cc:
			cc.call_deferred("check_now")
		var prev := str(_grades.get(ev, ""))
		if prev == "" or "SABC".find(grade) < "SABC".find(prev):
			_grades[ev] = grade
		_grades["_score_" + ev] = maxi(int(_grades.get("_score_" + ev, 0)), score)
		FX.write_json(SAVE, _grades)
		_clear_entry()
		FX.ping(main, ev)
		FX.stamp_check(main)
	else:
		if _entry:
			_entry.visible = true
		State.toast.emit("可以回到光柱处按 E 重试", "info")


func grade(ev: String) -> String:
	return str(_grades.get(ev, ""))


func all_grades() -> Dictionary:
	return _grades


# ================================================================ 交互 / 每帧 ====
func try_interact() -> bool:
	if active() or _entry == null:
		return false
	var pl := FX.player(main)
	if pl == null or pl.global_position.distance_to(_entry_pos) > 4.0:
		return false
	return start_piece()


## 关卡进行中由 life_mode 优先转交按键
func key(k: int) -> bool:
	if not active():
		return false
	if k == KEY_ESCAPE:
		piece.fail("已放弃")
		return true
	return piece._key(k)


func _process(_delta: float) -> void:
	if _entry == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	_entry.rotation.y = t * 0.3
	var pc = obj.get("piece")
	if pc is Dictionary and bool(pc.get("auto", false)) and _auto_started != _ev and not active():
		var pl := FX.player(main)
		if pl and pl.global_position.distance_to(_entry_pos) < 4.0:
			_auto_started = _ev
			start_piece()
