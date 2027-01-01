extends Node3D
## 山海界（v14）：星湾之下的神话区域。独立空间（y = -1500），入口是夜里广场上的裂隙。
##   场景：倒悬山（悬浮岛）、水墨雾、竹林、土地庙（篝火：复活 / 休息 / 补满葫芦）、三处 Boss 场地
##   刷怪：按区域刷小妖（石精 / 雾狐 / 纸人）与精英（夜叉），击败后 45 秒重生
##   Boss：按主线进度开放（狐王 → 镇海蛟 → 画魇），进入场地触发登场演出
##   死亡：水墨转场 → 土地庙复活；一半灵蕴留在死亡点（发光的魂珠），走过去捡回
##   服务器：myth_enter / myth_kill / myth_death / myth_recover（奖励与校验）
## 进入时：隐藏星湾、换环境（夜色 + 雾 + 冷色调）、启用战斗控制器与 HUD；离开时还原。

const Enemy := preload("res://scripts/combat/enemy.gd")
const Boss := preload("res://scripts/combat/boss.gd")
const CombatHUD := preload("res://scripts/combat/combat_hud.gd")
const Ink := preload("res://scripts/ui/ink_transition.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

const ORIGIN := Vector3(0, -1500, 0)
const SHRINE := Vector3(0, 0, 40)           # 相对 ORIGIN
const RIFT_AT := Vector3(-40, 0, -40)        # 星湾：广场中心（裂隙位置）
const SPAWNS := [                            # [敌人 id, 位置（相对）, 数量]
	["stone_imp", Vector3(-30, 0, 10), 3],
	["mist_fox", Vector3(30, 0, 5), 3],
	["paper_man", Vector3(-20, 0, -30), 4],
	["yaksha", Vector3(40, 0, -30), 1],
]
const BOSS_ORDER := {1: "fox_king", 2: "sea_jiao", 3: "painted_wraith"}   # 主线章节 index → Boss

var main: Node3D
var life: Node
var hud: CombatHUD
var ink: Ink
var active := false
var specs: Dictionary = {}          # 敌人 / Boss 规格（服务器）
var state: Dictionary = {}          # myth_state
var _root: Node3D
var _env: WorldEnvironment
var _rift: Node3D
var _combat: Node
var _respawn: Array = []            # [[t, id, pos]]
var _boss: Node3D
var _boss_started := false
var _soul: Node3D
var _saved_pos := Vector3.ZERO
var _busy := false
var _fight_t0 := 0.0
var _rift_hint := false


func setup(m: Node3D, layer: CanvasLayer) -> void:
	main = m
	life = m.life
	hud = CombatHUD.new()
	layer.add_child(hud)
	ink = Ink.new()
	layer.add_child(ink)
	State.server_msg.connect(_on_msg)
	State.hello.connect(func(_d): _refresh())
	_build_rift()


func _refresh() -> void:
	TownClient.request("myth_state", {}, func(m):
		if m.get("ok", false):
			state = m)
	TownClient.request("myth_enemies", {}, func(m):
		if m.get("ok", false):
			specs = m)


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"myth_state":
			state = m
		"myth_event":
			_on_event(m)
		"party_say":
			_on_party_say(m)
		"party_update":
			if m.has("name") and m.has("joined"):
				State.toast.emit("⚔ %s加入了队伍——夜里进入山海界时会与你同行" % str(m.get("name", "")), "ok")


func _on_event(m: Dictionary) -> void:
	match str(m.get("kind", "")):
		"scene":
			var sui = life.story_ui
			sui._local = true
			sui._play_scene(m.get("lines", []))
			# 对白结束 → 通知服务器
			_wait_scene_end()
		"chapter":
			ink.chapter_card(str(m.get("title", "")), str(m.get("line", "")))
		"chapter_done":
			hud.big_word("章 终", ArtStyle.sw("gold"), 1.2)
		"loot":
			_loot_fx(m.get("item", {}))
		"title":
			State.toast.emit("🏷 获得称号「%s」" % str(m.get("title", "")), "ok")
			Juice.play("achievement")
		"rep":
			if float(m.get("delta", 0)) >= 40:
				State.toast.emit("%s 声望 +%d（%s）" % [str(m.get("name", "")), int(m.get("delta", 0)), str(m.get("tier", ""))], "info")
		"sect":
			ink.chapter_card("入 %s" % str(m.get("name", "")), "师父 · %s　　「%s」" % [str(m.get("master", "")), str(m.get("greet", ""))])
			_refresh()
		"boss_down":
			hud.big_word("降 伏", ArtStyle.sw("gold"), 2.0)
			Music.release()
		"ending":
			ink.chapter_card("山海录 · 终", str(m.get("text", "")), 4.5)
		"sect_daily_done":
			State.toast.emit("🏯 " + str(m.get("text", "")), "ok")
		"choice":
			_show_choice(m)


func _wait_scene_end() -> void:
	var sui = life.story_ui
	await get_tree().create_timer(0.3).timeout
	while is_instance_valid(sui) and sui.busy():
		await get_tree().create_timer(0.2).timeout
	TownClient.request("myth_scene_done", {}, func(m):
		if m.get("ok", false):
			state = m)


func _show_choice(m: Dictionary) -> void:
	var sui = life.story_ui
	var opts := []
	for o in m.get("options", []):
		opts.append({"i": o.get("id"), "label": o.get("label")})
	# 复用剧情抉择面板的外框，自己建按钮（回调 myth_choose_end）
	var box: VBoxContainer = sui._choice_box
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	var head := Label.new()
	head.text = "✦ 宿命抉择 · %s" % str(m.get("title", ""))
	head.add_theme_color_override("font_color", ArtStyle.sw("gold"))
	box.add_child(head)
	for o in opts:
		var cid := str(o["i"])
		var b := Button.new()
		b.text = "  " + str(o["label"])
		b.custom_minimum_size = Vector2(0, 52)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			sui._choice.visible = false
			TownClient.request("myth_choose_end", {"choice": cid}, func(_r): pass))
		box.add_child(b)
	sui._choice.visible = true
	Juice.pop_in(sui._choice)


# ================================================================ 裂隙（星湾入口）====
func _build_rift() -> void:
	_rift = Node3D.new()
	_rift.name = "Rift"
	main.add_child(_rift)
	_rift.global_position = RIFT_AT + Vector3(0, 3.0, 0)
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(3.2, 5.5)
	q.mesh = qm
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/ink_wipe.gdshader")
	sm.set_shader_parameter("progress", 0.55)
	sm.set_shader_parameter("ink", ArtStyle.sw("neon_violet"))
	q.material_override = sm
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rift.add_child(q)
	var q2 := q.duplicate()
	q2.rotation.y = PI / 2
	_rift.add_child(q2)
	var l := OmniLight3D.new()
	l.light_color = ArtStyle.sw("neon_violet")
	l.light_energy = 2.5
	l.omni_range = 14.0
	_rift.add_child(l)
	var lbl := Label3D.new()
	lbl.text = "山海裂隙"
	lbl.font_size = 64
	lbl.pixel_size = 0.01
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate = ArtStyle.sw("lavender")
	lbl.position.y = 3.6
	_rift.add_child(lbl)
	_rift.visible = false


func rift_near(p: Vector3) -> bool:
	return _rift.visible and Vector2(p.x - RIFT_AT.x, p.z - RIFT_AT.z).length() < 4.0


func _process(delta: float) -> void:
	# 裂隙：夜里（服务器 realm_open）才出现
	var open := bool(state.get("realm_open", false))
	var h := State.hour_f()
	open = open or h >= 20.0 or h < 5.0
	if _rift:
		_rift.visible = open and not active and not (main.indoor)
		if _rift.visible:
			_rift.rotation.y += delta * 0.4
			_rift.scale = Vector3.ONE * (1.0 + sin(Time.get_ticks_msec() / 500.0) * 0.04)
	# 裂隙提示
	if _rift and _rift.visible and life and life.player and life.active:
		var near: bool = rift_near(life.player.global_position)
		if near != _rift_hint:
			_rift_hint = near
			if near:
				State.toast.emit("🌀 山海裂隙：按 E 入界（夜里 20:00 ~ 05:00 开放）", "info")
	if not active:
		return
	_tick_respawn(delta)
	_check_boss()
	_check_soul()
	_check_shrine()
	# 掉出世界
	var p = life.player
	if p and p.global_position.y < ORIGIN.y - 40:
		p.global_position = ORIGIN + SHRINE + Vector3(0, 1, 0)
		p.velocity = Vector3.ZERO


# ================================================================ 进出 ====
func enter() -> void:
	if active or _busy:
		return
	_busy = true
	TownClient.request("myth_enter", {"realm": true}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "裂隙还没打开")), "error")
			_busy = false
			return
		_do_enter())


func _do_enter() -> void:
	await ink.cover(0.8)
	var p = life.player
	_saved_pos = p.global_position
	if specs.is_empty():
		_refresh()
		await get_tree().create_timer(0.5).timeout
	_build_world()
	main.set_indoor(true)          # 复用"室内"模式隐藏星湾
	p.global_position = ORIGIN + SHRINE + Vector3(0, 1.0, 0)
	p.velocity = Vector3.ZERO
	_ensure_combat()
	_combat.apply_stats(specs.get("stats", {}), specs.get("spell"), specs.get("passive"))
	_combat.enable(true)
	p.set_meta("in_realm", true)
	hud.combat = _combat
	hud.lingyun = int(state.get("lingyun", 0))
	hud.visible = true
	active = true
	Music.force("night")
	_spawn_all()
	_place_soul()
	_spawn_party()
	_v16_enter()
	await ink.reveal(1.0)
	_zone("山海界 · 倒悬山")
	_busy = false
	_party_say("enter")


# ================================================================ v14.1：AI 同伴 ====
var _party: Array = []


func _spawn_party() -> void:
	_clear_party()
	TownClient.request("party_state", {}, func(m):
		if not active:
			return
		var i := 0
		for info in m.get("party", []):
			var c := preload("res://scripts/combat/companion.gd").new()
			_root.add_child(c)
			c.setup(info, life.player, i)
			c.combat = _combat
			c.global_position = life.player.global_position + Vector3(2.0 if i == 0 else -2.0, 0.5, 2.0)
			_party.append(c)
			i += 1
		if not _party.is_empty():
			hud.set_meta("party", _party))


func _clear_party() -> void:
	for c in _party:
		if is_instance_valid(c):
			c.queue_free()
	_party.clear()


func _party_say(moment: String) -> void:
	if _party.is_empty():
		return
	var c = _party[randi() % _party.size()]
	if is_instance_valid(c) and not c.down:
		c.say(moment)


func _on_party_say(m: Dictionary) -> void:
	for c in _party:
		if is_instance_valid(c) and c.npc_id == str(m.get("npc", "")):
			c.bubble(str(m.get("text", "")))


func leave() -> void:
	if not active or _busy:
		return
	_busy = true
	TownClient.request("myth_enter", {"realm": false}, func(_m): pass)
	await ink.cover(0.7)
	_combat.enable(false)
	hud.visible = false
	hud.set_boss(null)
	active = false
	var p = life.player
	p.set_meta("in_realm", false)
	p.global_position = _saved_pos + Vector3(2, 0.5, 2)
	p.velocity = Vector3.ZERO
	main.set_indoor(false)
	if _root:
		_root.queue_free()
		_root = null
	_boss = null
	_boss_started = false
	_respawn.clear()
	_party.clear()     # 节点随 _root 一起释放
	_v16_leave()
	Music.release()
	await ink.reveal(0.8)
	_zone("星湾 · 中心广场")
	_busy = false


func _ensure_combat() -> void:
	var p = life.player
	if _combat and is_instance_valid(_combat):
		return
	_combat = p.get_node_or_null("Combat")
	if _combat == null:
		_combat = preload("res://scripts/combat/combat_controller.gd").new()
		_combat.name = "Combat"
		p.add_child(_combat)
		_combat.setup(p)
	p.set("combat", _combat)
	if not _combat.died.is_connected(_on_died):
		_combat.died.connect(_on_died)


func _zone(text: String) -> void:
	var zb = main.get("zone_banner")
	if zb:
		zb.show_zone(text)


# ================================================================ 场景 ====
func _build_world() -> void:
	if _root:
		_root.queue_free()
	_root = Node3D.new()
	_root.name = "Realm"
	add_child(_root)
	_root.global_position = ORIGIN
	# 环境：月夜 + 冷雾 + 低饱和
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0e1320")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#6b7fa8")
	env.ambient_light_energy = 0.55
	env.fog_enabled = true
	env.fog_light_color = Color("#3a4666")
	env.fog_density = 0.012
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.72
	env.adjustment_contrast = 1.12
	_env = WorldEnvironment.new()
	_env.environment = env
	_root.add_child(_env)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color("#b8c8ff")
	moon.light_energy = 0.9
	moon.shadow_enabled = true
	moon.rotation = Vector3(deg_to_rad(-55), deg_to_rad(30), 0)
	_root.add_child(moon)
	# 主岛（地面）
	_island(Vector3.ZERO, 95.0, 4.0, ArtStyle.sw("stone_dark"))
	# 悬浮岛 + 倒悬山（远景）
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf_range(120, 220)
		var y := rng.randf_range(10, 70)
		_float_rock(Vector3(cos(a) * r, y, sin(a) * r), rng.randf_range(8, 22), rng)
	for i in 6:
		var a2 := rng.randf() * TAU
		_hanging_mountain(Vector3(cos(a2) * 160, 120, sin(a2) * 160), rng.randf_range(30, 60))
	# 竹林（MultiMesh）
	_bamboo(rng)
	# 土地庙
	_shrine()
	# 出口：土地庙旁的回程光门
	var gate := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.6
	tm.outer_radius = 1.9
	gate.mesh = tm
	gate.rotation.x = PI / 2
	gate.material_override = _glow(ArtStyle.sw("lamp_warm"), 2.5)
	_root.add_child(gate)
	gate.position = SHRINE + Vector3(6, 2.2, 0)
	gate.set_meta("exit", true)
	_exit_gate = gate
	# Boss 场地标记（火圈 / 水纹 / 墨环）
	for bid in specs.get("bosses", {}):
		var b: Dictionary = specs["bosses"][bid]
		var ar: Array = b.get("arena", [0, 0, 60])
		var ring := MeshInstance3D.new()
		var rm := TorusMesh.new()
		rm.inner_radius = 11.5
		rm.outer_radius = 12.0
		ring.mesh = rm
		ring.material_override = _glow(Color.html(str(b.get("color", "#e0574f"))), 1.6)
		_root.add_child(ring)
		ring.position = Vector3(float(ar[0]), 0.15, float(ar[1]) - 40.0)


var _exit_gate: Node3D


func _glow(c: Color, e: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _island(center: Vector3, radius: float, thick: float, col: Color) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = thick
	cs.shape = cyl
	cs.position.y = -thick / 2
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius * 0.55
	cm.height = thick * 5
	cm.radial_segments = 40
	mi.mesh = cm
	mi.position.y = -thick * 2.5
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.95
	mi.material_override = m
	body.add_child(mi)
	# 地表：苔色
	var top := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = radius
	pm.bottom_radius = radius
	pm.height = 0.1
	pm.radial_segments = 40
	top.mesh = pm
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = ArtStyle.sw("moss")
	tmat.roughness = 1.0
	top.material_override = tmat
	top.position.y = 0.0
	body.add_child(top)
	_root.add_child(body)
	body.position = center


func _float_rock(p: Vector3, s: float, rng: RandomNumberGenerator) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = s
	cm.bottom_radius = s * 0.2
	cm.height = s * 1.6
	cm.radial_segments = 7
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("slate").darkened(rng.randf() * 0.3)
	m.roughness = 1.0
	mi.material_override = m
	_root.add_child(mi)
	mi.position = p
	mi.rotation.y = rng.randf() * TAU
	var tree := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = s * 0.4
	sp.height = s * 0.6
	tree.mesh = sp
	var tm := StandardMaterial3D.new()
	tm.albedo_color = ArtStyle.sw("forest")
	tree.material_override = tm
	mi.add_child(tree)
	tree.position.y = s * 0.9


func _hanging_mountain(p: Vector3, s: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = s
	cm.bottom_radius = 0.5
	cm.height = s * 2.4
	cm.radial_segments = 6
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#222a3a")
	m.roughness = 1.0
	mi.material_override = m
	_root.add_child(mi)
	mi.position = p
	mi.rotation.x = PI       # 倒悬


func _bamboo(rng: RandomNumberGenerator) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var cm := CylinderMesh.new()
	cm.top_radius = 0.09
	cm.bottom_radius = 0.12
	cm.height = 9.0
	cm.radial_segments = 6
	mm.mesh = cm
	var n := 420
	mm.instance_count = n
	for i in n:
		var a := rng.randf() * TAU
		var r := rng.randf_range(55, 92)
		var t := Transform3D(Basis().rotated(Vector3(1, 0, 0), rng.randf_range(-0.08, 0.08)).scaled(Vector3.ONE * rng.randf_range(0.7, 1.3)),
			Vector3(cos(a) * r, 4.5, sin(a) * r))
		mm.set_instance_transform(i, t)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("sage").darkened(0.35)
	mmi.material_override = m
	_root.add_child(mmi)


func _shrine() -> void:
	var s := Node3D.new()
	_root.add_child(s)
	s.position = SHRINE
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3, 0.4, 3)
	base.mesh = bm
	var sm := StandardMaterial3D.new()
	sm.albedo_color = ArtStyle.sw("stone_dark")
	base.material_override = sm
	s.add_child(base)
	var roof := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(3.6, 1.4, 3.2)
	roof.mesh = pm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = ArtStyle.sw("crimson")
	roof.material_override = rm
	roof.position.y = 3.0
	s.add_child(roof)
	for x in [-1.2, 1.2]:
		var post := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.12
		cm.bottom_radius = 0.12
		cm.height = 2.3
		post.mesh = cm
		post.material_override = rm
		post.position = Vector3(x, 1.35, 1.2)
		s.add_child(post)
	# 篝火
	var fire := CPUParticles3D.new()
	fire.amount = 40
	fire.lifetime = 0.8
	fire.direction = Vector3.UP
	fire.spread = 15
	fire.initial_velocity_min = 1.0
	fire.initial_velocity_max = 2.4
	fire.gravity = Vector3(0, 1.0, 0)
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.4)
	fire.mesh = q
	var fm := StandardMaterial3D.new()
	fm.albedo_color = ArtStyle.sw("orange")
	fm.emission_enabled = true
	fm.emission = ArtStyle.sw("orange")
	fm.emission_energy_multiplier = 3.0
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire.material_override = fm
	fire.position = Vector3(0, 0.4, 3.0)
	s.add_child(fire)
	var l := OmniLight3D.new()
	l.light_color = ArtStyle.sw("lamp_warm")
	l.light_energy = 2.5
	l.omni_range = 12
	l.position = Vector3(0, 1.2, 3.0)
	s.add_child(l)
	var lbl := Label3D.new()
	lbl.text = "土地庙\n（按 E 休息）"
	lbl.font_size = 44
	lbl.pixel_size = 0.01
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position.y = 4.4
	s.add_child(lbl)


# ================================================================ 刷怪 ====
func _spawn_all() -> void:
	for sp in SPAWNS:
		var id: String = sp[0]
		for i in int(sp[2]):
			var off := Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))
			_spawn(id, (sp[1] as Vector3) + off)


func _spawn(id: String, rel: Vector3) -> void:
	var s: Dictionary = specs.get("enemies", {}).get(id, {})
	if s.is_empty():
		return
	var e := Enemy.new()
	_root.add_child(e)
	e.setup(s.duplicate(true), ORIGIN + rel + Vector3(0, 0.5, 0))
	e.died.connect(func(en): _on_enemy_died(en, id, rel))
	# v16：精英词缀
	if str(s.get("kind", "")) == "elite":
		var ax := preload("res://scripts/combat/enemy_affix.gd").roll(0.6)
		if ax != "":
			var node := preload("res://scripts/combat/enemy_affix.gd").new()
			e.add_child(node)
			node.apply_to(e, ax)


func _on_enemy_died(e: Node, id: String, rel: Vector3) -> void:
	TownClient.request("myth_kill", {"enemy": id, "dur": 0}, func(m):
		if m.get("ok", false):
			hud.lingyun = int(m.get("total", hud.lingyun))
			Juice.float_text(e.global_position + Vector3(0, 2.2, 0) if is_instance_valid(e) else ORIGIN, "灵蕴 +%d" % int(m.get("lingyun", 0)), ArtStyle.sw("lamp_cool"), 44))
	_respawn.append([Time.get_ticks_msec() / 1000.0 + 45.0, id, rel])


func _tick_respawn(_d: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for r in _respawn.duplicate():
		if now >= float(r[0]):
			_respawn.erase(r)
			_spawn(str(r[1]), r[2])


# ================================================================ Boss ====
func _current_boss_id() -> String:
	var idx := int(state.get("index", 0))
	var st := str(state.get("stage", ""))
	if st != "objective":
		return ""
	var obj = state.get("objective")
	if obj is Dictionary and str(obj.get("trigger", "")).begins_with("defeat:"):
		return str(obj["trigger"]).substr(7)
	return str(BOSS_ORDER.get(idx, ""))


func _check_boss() -> void:
	if _boss_started:
		return
	var bid := _current_boss_id()
	if bid == "" or not specs.get("bosses", {}).has(bid):
		return
	var b: Dictionary = specs["bosses"][bid]
	var ar: Array = b.get("arena", [0, 0, 60])
	var center := ORIGIN + Vector3(float(ar[0]), 0, float(ar[1]) - 40.0)
	var p = life.player
	var pp: Vector3 = p.global_position
	if Vector2(pp.x - center.x, pp.z - center.z).length() > 12.0:
		return
	_boss_started = true
	_start_boss(bid, b, center)


func _start_boss(bid: String, b: Dictionary, center: Vector3) -> void:
	_boss = Boss.new()
	_root.add_child(_boss)
	var s := b.duplicate()
	s["kind"] = "boss"
	_boss.setup(s, center + Vector3(0, 0.5, -6))
	_boss.died.connect(func(_e): _on_boss_down(bid))
	if _phase_fx and _boss.has_signal("phase_changed"):
		_boss.phase_changed.connect(func(b, ph): _phase_fx.on_phase(b, ph))
	hud.set_boss(_boss)
	Music.force("boss")
	var cam := get_viewport().get_camera_3d()
	life.player.active = false
	hud.boss_intro(str(b.get("name", "")), str(b.get("epithet", "")))
	await _boss.play_intro(cam)
	life.player.active = true
	_fight_t0 = Time.get_ticks_msec() / 1000.0
	_party_say("boss")


func _on_boss_down(bid: String) -> void:
	var dur := Time.get_ticks_msec() / 1000.0 - _fight_t0
	Juice.slowmo(0.2, 0.8)
	TownClient.request("myth_kill", {"enemy": bid, "boss": true, "dur": dur}, func(m):
		if m.get("ok", false):
			hud.lingyun = int(m.get("total", hud.lingyun))
		_refresh())
	get_tree().create_timer(1.2).timeout.connect(func(): _party_say("boss_down"))


# ================================================================ 死亡 / 魂珠 / 土地庙 ====
func _on_died() -> void:
	var p = life.player
	var pos: Vector3 = (p.global_position as Vector3) - ORIGIN
	hud.big_word("身 殒", ArtStyle.sw("crimson"), 1.2)
	_party_say("player_down")
	TownClient.request("myth_death", {"pos": [pos.x, pos.y, pos.z]}, func(m):
		if m.get("ok", false):
			state["dropped"] = m.get("dropped")
			hud.lingyun -= int(m.get("lost", 0)))
	await get_tree().create_timer(2.0).timeout
	await ink.cover(0.8)
	p.global_position = ORIGIN + SHRINE + Vector3(0, 1.0, 0)
	p.velocity = Vector3.ZERO
	_combat.revive()
	for c in _party:
		if is_instance_valid(c):
			c.heal_full()
			c.global_position = p.global_position + Vector3(2, 0.5, 2)
	if _boss and is_instance_valid(_boss):
		_boss.queue_free()
		_boss = null
		_boss_started = false
		hud.set_boss(null)
		Music.force("night")
	_place_soul()
	await ink.reveal(0.9)


func _place_soul() -> void:
	if _soul and is_instance_valid(_soul):
		_soul.queue_free()
	_soul = null
	var dr = state.get("dropped")
	if not (dr is Dictionary) or _root == null:
		return
	var pos: Array = dr.get("pos", [0, 0, 0])
	_soul = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.7
	(_soul as MeshInstance3D).mesh = sm
	(_soul as MeshInstance3D).material_override = _glow(ArtStyle.sw("lamp_cool"), 4.0)
	_root.add_child(_soul)
	_soul.global_position = ORIGIN + Vector3(float(pos[0]), maxf(0.8, float(pos[1]) + 0.8), float(pos[2]))


func _check_soul() -> void:
	if _soul == null or not is_instance_valid(_soul):
		return
	_soul.position.y += sin(Time.get_ticks_msec() / 300.0) * 0.004
	if life.player.global_position.distance_to(_soul.global_position) < 1.6:
		var s := _soul
		_soul = null
		TownClient.request("myth_recover", {}, func(m):
			if m.get("ok", false):
				hud.lingyun = int(m.get("total", hud.lingyun))
				state["dropped"] = null
				Juice.float_on_player("灵蕴归来 +%d" % int(m.get("amount", 0)), ArtStyle.sw("lamp_cool"))
				Juice.play("achievement"))
		Juice.sparkle(s.global_position, ArtStyle.sw("lamp_cool"))
		s.queue_free()


var _shrine_hint := false


func _check_shrine() -> void:
	var p = life.player
	var near_shrine: bool = p.global_position.distance_to(ORIGIN + SHRINE + Vector3(0, 0, 3)) < 4.0
	var near_gate: bool = _exit_gate != null and p.global_position.distance_to(_exit_gate.global_position) < 3.2
	if near_shrine != _shrine_hint:
		_shrine_hint = near_shrine
		if near_shrine:
			State.toast.emit("🔥 土地庙：E 休息（补满生命与葫芦，重置妖物）", "info")
	if near_gate:
		leave()


## 由 life_mode 在山海界里按 E 时调用：返回 true 表示已处理
func interact() -> bool:
	if not active:
		return false
	# v16：处决优先（破防倒地的敌人在身边）
	if _exec and _exec.has_method("try_execute") and _exec.get("_target") != null:
		_exec.try_execute()
		return true
	var p = life.player
	if p.global_position.distance_to(ORIGIN + SHRINE + Vector3(0, 0, 3)) < 4.0:
		_combat.rest()
		Juice.level_ring(p.global_position, ArtStyle.sw("lamp_warm"))
		Juice.play("chime")
		# 重置妖物
		for e in get_tree().get_nodes_in_group("enemies"):
			if is_instance_valid(e) and not e.is_in_group("bosses"):
				e.queue_free()
		_respawn.clear()
		_spawn_all()
		State.toast.emit("🔥 休息片刻，气力已复。", "ok")
		return true
	return false


# ================================================================ 掉落光柱 ====
func _loot_fx(it: Dictionary) -> void:
	var p = life.player
	if p == null:
		return
	var col := Color.html(str(it.get("color", "#ffffff")))
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.25
	cm.bottom_radius = 0.25
	cm.height = 16.0
	beam.mesh = cm
	var m := _glow(Color(col, 0.6), 3.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam.material_override = m
	main.add_child(beam)
	beam.global_position = p.global_position + p.avatar.global_transform.basis.z * 2.0 + Vector3(0, 8, 0)
	var tw := beam.create_tween()
	tw.tween_interval(1.8)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.8)
	tw.tween_callback(beam.queue_free)
	Juice.float_text(beam.global_position - Vector3(0, 6, 0), "[%s] %s" % [str(it.get("q_name", "")), str(it.get("name", ""))], col, 48)
	Juice.play("achievement" if str(it.get("quality", "")) in ["epic", "legendary"] else "coin")


# ================================================================ v16：画面质感 / 战斗演出 ====
var _post: Node
var _post_layer: CanvasLayer
var _trail: Node
var _exec: Node
var _phase_fx: Node
var _grade: Node


func _v16_enter() -> void:
	var p = life.player
	# 战斗后期（径向模糊 / 低血去饱和 + 心跳 / 时间波纹 / 碎裂 / 分区调色）——放在 HUD 下面一层
	if _post_layer == null:
		_post_layer = CanvasLayer.new()
		_post_layer.layer = 2
		main.add_child(_post_layer)
		_post = preload("res://scripts/combat/combat_post.gd").new()
		_post_layer.add_child(_post)
	_post.combat = _combat
	_post.enable(true)
	if not _combat.hit_landed.is_connected(_on_hit):
		_combat.hit_landed.connect(_on_hit)
	if not _combat.perfect_dodged.is_connected(_on_perfect):
		_combat.perfect_dodged.connect(_on_perfect)
	# 棍身拖尾
	if _trail == null or not is_instance_valid(_trail):
		_trail = preload("res://scripts/combat/weapon_trail.gd").new()
		_root.add_child(_trail)
		_trail.attach(p.avatar)
	_combat.trail = _trail
	# 处决
	_exec = preload("res://scripts/combat/execution.gd").new()
	_root.add_child(_exec)
	_exec.setup(p, _combat, _post)
	# Boss 转阶段
	_phase_fx = preload("res://scripts/combat/boss_phase_fx.gd").new()
	_root.add_child(_phase_fx)
	_phase_fx.setup(hud, _post)
	# 分区调色 / 雾 / 氛围粒子 / 光柱
	_grade = preload("res://scripts/combat/realm_grade.gd").new()
	_root.add_child(_grade)
	_grade.setup(ORIGIN, _env.environment if _env else null, _post, p, _root)


func _v16_leave() -> void:
	if _post:
		_post.enable(false)
	if _grade and is_instance_valid(_grade):
		_grade.clear()
	if _combat and _combat.hit_landed.is_connected(_on_hit):
		_combat.hit_landed.disconnect(_on_hit)
	if _combat and _combat.perfect_dodged.is_connected(_on_perfect):
		_combat.perfect_dodged.disconnect(_on_perfect)
	_trail = null
	_exec = null
	_phase_fx = null
	_grade = null


func _on_hit(pos: Vector3, heavy: bool, layers: int) -> void:
	if _post:
		_post.hit(pos, heavy)
	if heavy and layers > 0:
		preload("res://scripts/combat/weapon_trail.gd").heavy_ring(_root, pos, layers)


func _on_perfect(pos: Vector3) -> void:
	if _post:
		_post.ripple(pos + Vector3(0, 1.2, 0))


