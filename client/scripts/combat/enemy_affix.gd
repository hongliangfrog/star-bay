extends Node
## 精英词缀（v16，对标暗黑 / 魔兽大秘境）：挂在精英敌人下，按 content/myth/affixes.yaml 生效。
##   berserk  狂暴：血量 < 40% 时移动 / 出招更快、伤害更高（身上红光）
##   stalwart 坚韧：韧性 +80%
##   swift    迅捷：移动 +40%、前摇 -20%
##   splitter 分裂：死亡时分裂出 2 只同类小怪（生命 35%）
##   leech    吸血：命中时回复自身 30% 伤害量
## 名字前缀 + 光环颜色；击杀时服务器奖励按 xp_mult（客户端传 affix 字段）

const ArtStyle := preload("res://scripts/core/art_style.gd")

const AFFIXES := {
	"berserk": {"name": "狂暴", "color": "#e0574f"},
	"stalwart": {"name": "坚韧", "color": "#9aa2ab"},
	"swift": {"name": "迅捷", "color": "#5fb8d6"},
	"splitter": {"name": "分裂", "color": "#8fdcc0"},
	"leech": {"name": "吸血", "color": "#c94f86"},
}

var id := ""
var enemy: Node
var _ring: MeshInstance3D
var _raged := false


static func roll(chance := 0.6) -> String:
	if randf() > chance:
		return ""
	var keys := AFFIXES.keys()
	return str(keys[randi() % keys.size()])


func apply_to(e: Node, affix: String) -> void:
	enemy = e
	id = affix
	name = "Affix"
	var info: Dictionary = AFFIXES.get(affix, {})
	var col := Color.html(str(info.get("color", "#ffffff")))
	# 名字前缀：常驻的词缀名牌（敌人自身的 _label 用于"！""破"提示，这里另建一个）
	var tag := Label3D.new()
	tag.text = "【%s】%s" % [info.get("name", ""), str((e.get("spec") as Dictionary).get("name", "")) if e.get("spec") is Dictionary else ""]
	tag.font = preload("res://scripts/ui/ui_theme.gd").font(900)
	tag.font_size = 40
	tag.pixel_size = 0.006
	tag.outline_size = 10
	tag.modulate = col
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	var sc: float = float((e.get("spec") as Dictionary).get("scale", 1.0)) if e.get("spec") is Dictionary else 1.0
	tag.position.y = 2.8 * sc
	(e as Node3D).add_child(tag)
	e.set_meta("affix", affix)
	# 数值
	match affix:
		"stalwart":
			_scale_prop("poise_max", 1.8)
			_scale_prop("poise", 1.8)
		"swift":
			var sp: Dictionary = e.get("spec")
			sp["speed"] = float(sp.get("speed", 3.5)) * 1.4
			_scale_prop("slow", 1.0)
	# 光环
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.7
	tm.outer_radius = 0.8
	tm.rings = 32
	tm.ring_segments = 4
	_ring.mesh = tm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, 0.8)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 2.2
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring.material_override = m
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.1
	(e as Node3D).add_child(_ring)
	if e.has_signal("died"):
		e.died.connect(_on_died)


func _scale_prop(p: String, k: float) -> void:
	var v = enemy.get(p)
	if v is float or v is int:
		enemy.set(p, float(v) * k)


func _process(delta: float) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	if _ring:
		_ring.rotation.y += delta * 1.5
	if id == "berserk" and not _raged:
		var hp := float(enemy.get("hp"))
		var mx := maxf(1.0, float(enemy.get("hp_max")))
		if hp / mx < 0.4:
			_raged = true
			var sp: Dictionary = enemy.get("spec")
			sp["speed"] = float(sp.get("speed", 3.5)) * 1.5
			for mv in sp.get("moves", []):
				if mv is Dictionary:
					mv["dmg"] = float(mv.get("dmg", 10)) * 1.3
					mv["windup"] = float(mv.get("windup", 0.5)) * 0.7
			Juice.float_text((enemy as Node3D).global_position + Vector3(0, 2.6, 0), "狂暴！", ArtStyle.sw("red"), 56)
			Juice.play("horn", 0.6)
			(_ring.material_override as StandardMaterial3D).emission_energy_multiplier = 5.0


## 吸血：由敌人命中时调用（enemy._strike 之后），或者由 hitbox 通知
func on_hit_dealt(dmg: float) -> void:
	if id != "leech" or enemy == null:
		return
	var mx := float(enemy.get("hp_max"))
	enemy.set("hp", minf(mx, float(enemy.get("hp")) + dmg * 0.3))
	Juice.float_text((enemy as Node3D).global_position + Vector3(0, 2.2, 0), "+%d" % int(dmg * 0.3), ArtStyle.sw("rose"), 40)


func _on_died(_e = null) -> void:
	if id != "splitter" or enemy == null:
		return
	var parent := (enemy as Node3D).get_parent()
	var spec = enemy.get("spec")
	if parent == null or not (spec is Dictionary):
		return
	var small: Dictionary = (spec as Dictionary).duplicate()
	small["hp"] = float(small.get("hp", 60)) * 0.35
	small["kind"] = "minion"
	small["scale"] = float(small.get("scale", 1.0)) * 0.7
	small["name"] = "%s（分身）" % str(small.get("name", ""))
	var pos := (enemy as Node3D).global_position
	for i in 2:
		var e2 = load("res://scripts/combat/enemy.gd").new()
		parent.add_child(e2)
		e2.setup(small, pos + Vector3(-1.0 + i * 2.0, 0.3, 0.6))
		e2.set_meta("split_child", true)
	Juice.sparkle(pos + Vector3(0, 1, 0), ArtStyle.sw("mint"))


