extends "res://scripts/story/sp_fight.gd"
## v49 Boss 关卡：复用 combat/boss.gd（多阶段 + 登场演出 + 阶段转换），外加剧情台词与小怪增援。
## 参数：boss: {id,name,epithet,hp,phases,moves...}（或 boss_id 取 BOSSES 预设）  adds: [[敌人id, 数量]]（阶段 2 召唤）
##       lines: {intro, phase2, down}  time  s/a/b

const Boss := preload("res://scripts/combat/boss.gd")

const BOSSES := {
	"mothership": {"name": "蜂巢母舰 HIVE", "epithet": "零的空中堡垒", "kind": "boss", "level": 10, "hp": 900, "poise": 200, "speed": 2.6,
		"aggro": 40, "color": "#3a3f4a", "phases": [1.0, 0.55], "xp": 0,
		"moves": [{"id": "slam", "windup": 0.9, "active": 0.2, "recover": 0.8, "dmg": 18, "range": 3.2, "arc": 140, "weight": 3},
			{"id": "shock", "windup": 1.2, "active": 0.35, "recover": 1.0, "dmg": 24, "range": 5.0, "aoe": 5.0, "arc": 360, "unblockable": true, "weight": 1},
			{"id": "foxfire", "windup": 0.8, "active": 1.2, "recover": 1.0, "dmg": 8, "range": 12.0, "arc": 360, "weight": 2, "min_phase": 2}]},
	"zero_mech": {"name": "零 · 机甲形态", "epithet": "不愿被理解的天才", "kind": "boss", "level": 14, "hp": 1300, "poise": 260, "speed": 3.4,
		"aggro": 40, "color": "#8a1f3a", "phases": [1.0, 0.6, 0.3], "xp": 0,
		"moves": [{"id": "slam", "windup": 0.7, "active": 0.15, "recover": 0.6, "dmg": 20, "range": 3.0, "arc": 150, "weight": 3},
			{"id": "roll", "windup": 0.6, "active": 0.4, "recover": 0.8, "dmg": 22, "range": 8.0, "arc": 40, "lunge": 8.0, "weight": 2},
			{"id": "water_pillar", "windup": 1.0, "active": 0.5, "recover": 1.0, "dmg": 26, "range": 14.0, "arc": 360, "weight": 1, "min_phase": 2},
			{"id": "split", "windup": 1.2, "active": 0.2, "recover": 1.2, "dmg": 0, "range": 14.0, "arc": 360, "weight": 1, "min_phase": 3}]},
	"deep_bay": {"name": "深湾 DEEP BAY", "epithet": "城市的第一个梦", "kind": "boss", "level": 18, "hp": 1800, "poise": 320, "speed": 3.0,
		"aggro": 50, "color": "#1d4d8a", "phases": [1.0, 0.7, 0.4, 0.15], "xp": 0,
		"moves": [{"id": "slam", "windup": 0.8, "active": 0.2, "recover": 0.7, "dmg": 22, "range": 3.6, "arc": 160, "weight": 3},
			{"id": "shock", "windup": 1.1, "active": 0.35, "recover": 1.0, "dmg": 28, "range": 6.0, "aoe": 6.0, "arc": 360, "unblockable": true, "weight": 2},
			{"id": "foxfire", "windup": 0.7, "active": 1.4, "recover": 0.9, "dmg": 10, "range": 14.0, "arc": 360, "weight": 2, "min_phase": 2},
			{"id": "water_pillar", "windup": 0.9, "active": 0.5, "recover": 0.9, "dmg": 28, "range": 16.0, "arc": 360, "weight": 2, "min_phase": 3}]},
}

var _boss: Node3D
var _adds_done := false
var _phase_fx: Node


func _build() -> void:
	p["waves"] = []
	super._build()


func _next_wave() -> void:
	# 覆写：不走波次，直接登场 Boss
	if _boss != null:
		return
	var spec: Dictionary = (p.get("boss") if p.get("boss") is Dictionary else BOSSES.get(str(p.get("boss_id", "mothership")), BOSSES["mothership"])).duplicate(true)
	spec["kind"] = "boss"
	spec["id"] = "story_boss_" + str(p.get("boss_id", "x"))
	_boss = Boss.new()
	add_child(_boss)
	_boss.setup(spec, at() + Vector3(0, 0.5, -6))
	_boss.died.connect(_on_boss_down)
	if _boss.has_signal("phase_changed"):
		_boss.phase_changed.connect(_on_phase)
	_chud.set_boss(_boss)
	_alive.append(_boss)
	var pl := player()
	var lines: Dictionary = p.get("lines", {})
	_chud.boss_intro(str(spec.get("name", "")), str(spec.get("epithet", "")))
	if pl:
		pl.active = false
	var cam := get_viewport().get_camera_3d()
	if _boss.has_method("play_intro"):
		await _boss.play_intro(cam)
	if pl and is_instance_valid(pl):
		pl.active = true
	if lines.has("intro"):
		say(str(lines["intro"]), 3.5)
	_boss._aggro_player()


func _on_phase(_b: Node, ph: int) -> void:
	var lines: Dictionary = p.get("lines", {})
	var key := "phase%d" % ph
	if lines.has(key):
		say(str(lines[key]), 3.5)
	shake(0.5, 0.6)
	big("第 %d 阶段" % ph, Color(1.0, 0.4, 0.35), 0.8)
	# 阶段 2 召唤增援
	if ph == 2 and not _adds_done:
		_adds_done = true
		var list: Array = p.get("adds", [])
		var k := 0
		for e in list:
			var spec: Dictionary = ROBOTS.get(str(e[0]), ROBOTS["drone"]).duplicate(true)
			spec["id"] = "story_add_" + str(e[0])
			for i in int(e[1]):
				var a := TAU * k / 6.0
				var en := Enemy.new()
				add_child(en)
				en.setup(spec, at() + Vector3(cos(a) * 8.0, 0.3, sin(a) * 8.0))
				en.died.connect(func(x): _alive.erase(x); _kills += 1)
				en._aggro_player()
				_alive.append(en)
				k += 1


func _on_boss_down(_e: Node) -> void:
	_alive.erase(_boss)
	var lines: Dictionary = p.get("lines", {})
	# v70：终结特写（环绕镜头 + 黑边 + 白闪 + 冲击波），替代原先的慢动作 + 大字
	var pl := player()
	if _boss and is_instance_valid(_boss) and pl:
		preload("res://scripts/combat/finisher_cam.gd").run(get_tree(), _boss.global_position, pl.global_position, str(p.get("down_word", "击破")))
	else:
		slowmo(1.2, 0.2)
		shake(0.8, 0.8)
		_chud.big_word(str(p.get("down_word", "击破")), Color(1.0, 0.9, 0.6), 2.0)
	if lines.has("down"):
		say(str(lines["down"]), 4.0)
	for e in _alive.duplicate():
		if is_instance_valid(e) and (e as Node).has_method("take_hit"):
			(e as Node).call("take_hit", 9999.0, 999.0, at(), true)
	_kills += 5
	var tw := create_tween()
	tw.tween_interval(1.8)
	tw.tween_callback(_victory)


func _extra_status() -> String:
	if _boss and is_instance_valid(_boss):
		return "最高连击 %d" % _max_combo
	return ""


func _tick(delta: float) -> void:
	_combo_t -= delta
	if _combo_t <= 0.0:
		_combo = 0
	_arena_ring.rotation.y += delta * 0.2
