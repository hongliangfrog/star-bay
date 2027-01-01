extends "res://scripts/story/set_piece.gd"
## v48 街头战斗关卡：复用山海界战斗系统（combat_controller + enemy.gd），在城市里打波次敌人。
## 敌人外观换成"2056 失控机器人"配色（spec.color + 名字），招式沿用 enemy.gd 的 moves 结构。
## 参数：waves: [[敌人id, 数量], ...]（每个子数组是一波；敌人 id 见 ROBOTS）  radius  time  s/a/b
## 评分 = 击败数 × 60 + 连击上限 × 20 + 剩余血量% × 3 + 剩余秒 × 5

const Enemy := preload("res://scripts/combat/enemy.gd")
const CombatHUD := preload("res://scripts/combat/combat_hud.gd")

## 剧情专用敌人（数值偏友好：城市战斗是爽，不是劝退）
const ROBOTS := {
	"sweeper": {"name": "失控清扫机", "kind": "minion", "level": 3, "hp": 50, "poise": 25, "speed": 3.4, "aggro": 30, "color": "#e0b43c", "xp": 0,
		"moves": [{"id": "slam", "windup": 0.6, "active": 0.12, "recover": 0.6, "dmg": 8, "range": 1.8, "arc": 90, "weight": 3},
			{"id": "roll", "windup": 0.45, "active": 0.4, "recover": 0.8, "dmg": 10, "range": 5.0, "arc": 40, "lunge": 5.0, "weight": 1}]},
	"drone": {"name": "劫持无人机", "kind": "minion", "level": 4, "hp": 36, "poise": 12, "speed": 5.2, "aggro": 30, "color": "#4a5260", "xp": 0,
		"moves": [{"id": "dive", "windup": 0.5, "active": 0.2, "recover": 0.7, "dmg": 9, "range": 4.0, "arc": 50, "lunge": 4.0, "weight": 2}]},
	"guard": {"name": "暴走安保机", "kind": "elite", "level": 6, "hp": 160, "poise": 70, "speed": 3.0, "aggro": 30, "color": "#2f6fd6", "xp": 0,
		"moves": [{"id": "slam", "windup": 0.8, "active": 0.15, "recover": 0.7, "dmg": 16, "range": 2.4, "arc": 120, "weight": 2},
			{"id": "shock", "windup": 1.0, "active": 0.3, "recover": 1.0, "dmg": 20, "range": 3.5, "aoe": 3.5, "arc": 360, "unblockable": true, "weight": 1}]},
	"thug": {"name": "零的打手", "kind": "minion", "level": 5, "hp": 70, "poise": 30, "speed": 4.2, "aggro": 30, "color": "#7a2a3a", "xp": 0,
		"moves": [{"id": "slam", "windup": 0.45, "active": 0.1, "recover": 0.45, "dmg": 9, "range": 1.8, "arc": 100, "weight": 3},
			{"id": "roll", "windup": 0.5, "active": 0.3, "recover": 0.7, "dmg": 12, "range": 4.0, "arc": 40, "lunge": 4.0, "weight": 1}]},
}

var _waves: Array = []
var _wave := -1
var _alive: Array = []
var _kills := 0
var _combat: Node
var _chud: Control
var _layer2: CanvasLayer
var _max_combo := 0
var _combo := 0
var _combo_t := 0.0
var _arena_ring: MeshInstance3D
var _radius := 14.0
var _between := 0.0


func _build() -> void:
	_waves = p.get("waves", [[["sweeper", 3]]])
	_radius = float(p.get("radius", 14.0))
	var pl := player()
	# 战斗控制器：与山海界共用（挂在玩家下的 "Combat"）
	_combat = pl.get_node_or_null("Combat")
	if _combat == null:
		_combat = preload("res://scripts/combat/combat_controller.gd").new()
		_combat.name = "Combat"
		pl.add_child(_combat)
		_combat.setup(pl)
	pl.set("combat", _combat)
	_combat.enable(true)
	if not _combat.died.is_connected(_on_player_died):
		_combat.died.connect(_on_player_died)
	if _combat.has_signal("hit_landed"):
		_combat.hit_landed.connect(_on_hit)
	_layer2 = CanvasLayer.new()
	_layer2.layer = 5
	add_child(_layer2)
	_chud = CombatHUD.new()
	_layer2.add_child(_chud)
	_chud.set("combat", _combat)
	# 场地圈
	_arena_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = _radius - 0.15
	tm.outer_radius = _radius
	tm.rings = 64
	tm.ring_segments = 4
	_arena_ring.mesh = tm
	_arena_ring.material_override = FX.mat(Color(1.0, 0.35, 0.3), 0.3, 2.5)
	_arena_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arena_ring)
	_arena_ring.global_position = at() + Vector3(0, 0.08, 0)
	Music.force("boss")
	_next_wave()


func _on_hit(_pos: Vector3, heavy: bool, _layers: int) -> void:
	_combo += 1
	_combo_t = 2.0
	_max_combo = maxi(_max_combo, _combo)
	if _combo in [5, 10, 20, 30]:
		big("%d 连击！" % _combo, Color(1.0, 0.85, 0.3), 0.5)
	if heavy:
		shake(0.2, 0.15)


func _next_wave() -> void:
	_wave += 1
	if _wave >= _waves.size():
		_victory()
		return
	var list: Array = _waves[_wave]
	var n_total := 0
	for e in list:
		n_total += int(e[1])
	big("第 %d 波" % (_wave + 1) if _waves.size() > 1 else "战斗开始！", Color(1.0, 0.6, 0.4), 0.9)
	var k := 0
	for e in list:
		var spec: Dictionary = ROBOTS.get(str(e[0]), ROBOTS["sweeper"]).duplicate(true)
		spec["id"] = "story_" + str(e[0])
		for i in int(e[1]):
			var a := TAU * k / maxf(1.0, n_total) + randf() * 0.3
			var pos := at() + Vector3(cos(a) * _radius * 0.75, 0.3, sin(a) * _radius * 0.75)
			var en := Enemy.new()
			add_child(en)
			en.setup(spec, pos)
			en.died.connect(_on_enemy_died)
			en._aggro_player()
			_alive.append(en)
			Juice.sparkle(pos + Vector3(0, 1, 0), Color(1, 0.4, 0.3))
			k += 1


func _on_enemy_died(e: Node) -> void:
	_alive.erase(e)
	_kills += 1
	FX.sfx(self, "coin", 0.8)
	if _alive.is_empty():
		_between = 1.6
		# v70：最后一波的最后一击 → 终结特写；否则短慢动作
		var pl := player()
		if _wave >= _waves.size() - 1 and pl and e is Node3D and _waves.size() > 0:
			preload("res://scripts/combat/finisher_cam.gd").run(get_tree(), (e as Node3D).global_position, pl.global_position, "清场！")
			_between = 2.0
		else:
			slowmo(0.35, 0.3)


func _on_player_died() -> void:
	fail("你被击倒了……")


func _victory() -> void:
	var hp_pct := 100.0 * float(_combat.hp) / maxf(1.0, float(_combat.hp_max))
	var left := maxf(0.0, time_limit - t) if time_limit > 0.0 else 0.0
	var score := _kills * 60 + _max_combo * 20 + int(hp_pct * 3.0) + int(left * 5.0)
	slowmo(0.8, 0.25)
	FX.ping(main, "ev:fight_win")
	win(score)


func _extra_status() -> String:
	return "波次 %d / %d   击败 %d   最高连击 %d" % [mini(_wave + 1, _waves.size()), _waves.size(), _kills, _max_combo]


func _tick(delta: float) -> void:
	_combo_t -= delta
	if _combo_t <= 0.0:
		_combo = 0
	if _between > 0.0:
		_between -= delta
		if _between <= 0.0:
			_next_wave()
	# 出圈警告：离开场地太远 → 拉回提示（不判负）
	var pl := player()
	if pl and pl.global_position.distance_to(at()) > _radius + 6.0:
		say("回到战斗区域！", 1.0)
	_arena_ring.rotation.y += delta * 0.2


func cleanup() -> void:
	for e in _alive:
		if is_instance_valid(e):
			(e as Node).queue_free()
	if _combat and is_instance_valid(_combat):
		_combat.enable(false)
		if _combat.has_signal("hit_landed") and _combat.hit_landed.is_connected(_on_hit):
			_combat.hit_landed.disconnect(_on_hit)
		if _combat.died.is_connected(_on_player_died):
			_combat.died.disconnect(_on_player_died)
	Music.release()
	super.cleanup()
