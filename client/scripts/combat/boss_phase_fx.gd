extends Node
## Boss 转阶段演出（v16，对标《黑神话》）：
##   1) 顿帧 0.15 秒 + 屏幕碎裂（combat_post.shatter）
##   2) 书法大字副标题（第二 / 三阶段各一句，从 boss 的 phase_titles 取，否则默认）
##   3) 场地变化：按 Boss 类型在场地生成火圈 / 潮水环 / 墨迹（持续到战斗结束）
##   4) 专属音色 + 镜头拉远 1 秒

const ArtStyle := preload("res://scripts/core/art_style.gd")

const DEFAULT_TITLES := {2: "怒", 3: "狂"}
const ARENA := {
	"fox_king": ["orange", "火"], "sea_jiao": ["water", "潮"], "painted_wraith": ["ink", "墨"],
	"faceless_judge": ["purple", "判"], "plague_lord": ["olive", "瘟"],
}

var hud: Node
var post: Node
var _arena_nodes: Array = []


func setup(h: Node, p: Node) -> void:
	hud = h
	post = p


func on_phase(boss: Node, phase: int) -> void:
	var sp = boss.get("spec")
	var bid: String = str((sp as Dictionary).get("id", "")) if sp is Dictionary else ""
	Juice.hit_stop(0.15)
	if post:
		post.shatter()
	Juice.shake(0.3, 0.6)
	Juice.play("horn", 0.45)
	var titles = (sp as Dictionary).get("phase_titles", {}) if sp is Dictionary else {}
	var word: String = str(DEFAULT_TITLES.get(phase, "变"))
	if titles is Dictionary:
		word = str((titles as Dictionary).get(str(phase), (titles as Dictionary).get(phase, word)))
	if hud and hud.has_method("big_word"):
		hud.big_word(word, ArtStyle.sw("crimson") if phase >= 3 else ArtStyle.sw("gold"), 1.6)
	_arena(boss, bid, phase)


func _arena(boss: Node, bid: String, phase: int) -> void:
	var a: Array = ARENA.get(bid, ["red", "煞"])
	var col: Color = ArtStyle.sw(str(a[0])) if str(a[0]) != "ink" else Color(0.05, 0.05, 0.06)
	var center := (boss as Node3D).global_position
	var parent := (boss as Node3D).get_parent()
	if parent == null:
		return
	var n := 6 + phase * 3
	var radius := 9.0 + phase * 1.5
	for i in n:
		var ang := TAU * i / n
		var p := center + Vector3(cos(ang) * radius, 0.05, sin(ang) * radius)
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.9
		cm.height = 1.6 if str(a[0]) != "water" else 0.4
		mi.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(col, 0.75)
		m.emission_enabled = str(a[0]) != "ink"
		m.emission = col
		m.emission_energy_multiplier = 2.5
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		mi.global_position = p
		mi.scale = Vector3.ONE * 0.1
		var tw := mi.create_tween()
		tw.tween_interval(i * 0.04)
		tw.tween_property(mi, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK)
		tw.tween_callback(func():
			var t2 := mi.create_tween().set_loops()
			t2.tween_property(mi, "scale:y", 1.25, 0.4 + randf() * 0.3).set_trans(Tween.TRANS_SINE)
			t2.tween_property(mi, "scale:y", 0.85, 0.4 + randf() * 0.3).set_trans(Tween.TRANS_SINE))
		_arena_nodes.append(mi)
	if boss.has_signal("died") and not boss.died.is_connected(_clear):
		boss.died.connect(_clear)


func _clear(_b = null) -> void:
	for n in _arena_nodes:
		if is_instance_valid(n):
			var tw: Tween = n.create_tween()
			tw.tween_property(n, "scale", Vector3.ONE * 0.01, 0.4)
			tw.tween_callback(n.queue_free)
	_arena_nodes.clear()
