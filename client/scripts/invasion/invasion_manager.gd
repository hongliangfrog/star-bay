extends Node
## 星湾保卫战运行时（v17）：警报 → 动员 → 刷怪（分批）→ 寻宝 → 武器库 / 载具 → Boss → 战报 → 进阶 → 下一潮。
## 入口：手机「冒险」页的「星湾保卫战」按钮 / 按 F8（调试直达）/ 居民委托（林晓）
## 按键：1/2/3 切换武器 · 左键射击 · 右键瞄准 · R 换弹 · E 上下载具 / 开宝箱 · U 进阶 · Esc 撤退（战斗中）

const FX := preload("res://scripts/invasion/fx.gd")
const Monster := preload("res://scripts/invasion/monster.gd")
const Gun := preload("res://scripts/invasion/gun.gd")
const HUD := preload("res://scripts/invasion/invasion_hud.gd")
const InvSky := preload("res://scripts/invasion/invasion_sky.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")
const VEHICLES := {"tank": preload("res://scripts/invasion/tank.gd"), "mech": preload("res://scripts/invasion/mech.gd"),
	"jet": preload("res://scripts/invasion/jet.gd"), "turret": preload("res://scripts/invasion/turret.gd"),
	"buggy": preload("res://scripts/invasion/buggy.gd")}

var main: Node3D
var hud: HUD
var sky: InvSky
var gun: Gun
var active := false
var sid := ""
var spec: Dictionary = {}
var _root: Node3D
var _t := 0.0
var _groups: Array = []
var _spawned := 0
var _alive := 0
var _kills := 0
var _boss: Node3D
var _boss_spawned := false
var _chests: Array = []
var _hp := 100.0
var _hp_max := 100.0
var _combo := 0
var _best_combo := 0
var _combo_t := 0.0
var _kill_batch: Dictionary = {}
var _batch_t := 0.0
var _vehicle: Node
var _saved := 0
var _ending := false


func setup(m: Node3D, layer: CanvasLayer) -> void:
	main = m
	hud = HUD.new()
	layer.add_child(hud)
	hud.upgrade_pressed.connect(_upgrade)
	hud.next_pressed.connect(func():
		hud.hide_report()
		start(""))
	hud.close_report.connect(func(): hud.hide_report())
	sky = InvSky.new()
	sky.name = "InvasionSky"
	m.add_child(sky)
	var envctl = m.get("env")
	sky.setup(envctl.env if envctl and envctl.get("env") is Environment else null, Vector3(-40, 0, -40))
	State.server_msg.connect(_on_msg)


func _player():
	var life = main.life if main else null
	return life.player if life and life.active else null


func _on_msg(m: Dictionary) -> void:
	var t := str(m.get("type", ""))
	if t == "inv_rally" and str(m.get("sid", "")) == sid and active:
		hud.play_lines(m.get("lines", []))
	elif t == "inv_call" and not active:
		# v19：林晓在对话中下令集合 → 关掉对话框，2 秒后开战
		var life = main.life
		if life and life.dialogue.visible:
			life.dialogue._close()
		State.toast.emit("🛸 %s：守备队集合！" % str(m.get("name", "林晓")), "info")
		get_tree().create_timer(2.0).timeout.connect(func(): start(str(m.get("wave", ""))))


# ------------------------------------------------------------ v19：关卡专属目标 ----
var _bonus_n := 0
var _vehicle_lost := false


## 击杀来源：当前驾驶的载具类型（tank / mech / jet / turret），徒步为 foot
func _kill_source() -> String:
	if _vehicle and is_instance_valid(_vehicle):
		return str(_vehicle.kind)
	return "foot"


func _bonus_track(mid: String) -> void:
	var bn = spec.get("wave", {}).get("bonus")
	if not (bn is Dictionary):
		return
	var kind := str(bn.get("kind", ""))
	if kind == "kill_by":
		var by = bn.get("by")
		var by_list: Array = by if by is Array else [str(by)]
		var ok_src: bool = _kill_source() in by_list
		if ok_src and mid == str(bn.get("target", "")):
			_bonus_n += 1
			_bonus_progress(bn)


func _bonus_progress(bn: Dictionary) -> void:
	var need := int(bn.get("count", 1))
	hud.set_bonus("★ %s  %d / %d" % [str(bn.get("text", "")), mini(_bonus_n, need), need], _bonus_n >= need)
	if _bonus_n == need:
		Juice.play("achievement")
		hud.big("★ 专属目标达成", "gold", 1.2)


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F8 and not active and _player():
		start("")
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_U and _player():
		hud.show_upgrades(not hud._upg.visible)
		get_viewport().set_input_as_handled()
	# E / Esc 由 life_mode.handle_key 统一分发（避免与互动 / 暂停冲突）


# ------------------------------------------------------------ 开始 ----
func start(wave: String, stars := 1) -> void:
	if active or _player() == null:
		return
	TownClient.request("inv_start", {"wave": wave, "stars": stars}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "现在不能开始")), "error")
			return
		_begin(m))


func _begin(m: Dictionary) -> void:
	var p = _player()
	sid = str(m["sid"])
	spec = m
	active = true
	_ending = false
	_t = 0.0
	_spawned = 0
	_alive = 0
	_kills = 0
	_saved = 0
	_combo = 0
	_best_combo = 0
	_boss = null
	_boss_spawned = false
	_kill_batch.clear()
	_bonus_n = 0
	_vehicle_lost = false
	_end_blood_moon()
	var bn0 = m["wave"].get("bonus")
	if bn0 is Dictionary:
		_bonus_progress(bn0)
	_root = Node3D.new()
	_root.name = "InvasionRoot"
	main.add_child(_root)
	_groups = []
	for g in m["wave"]["groups"]:
		_groups.append({"id": str(g[0]), "n": int(g[1]), "t": float(g[2]), "done": false})
	var ars: Dictionary = m.get("arsenal", {})
	_hp_max = float(ars.get("pilot_hp", 100))
	_hp = _hp_max
	p.invasion_hit = _on_player_hit
	p.add_to_group("combatants")
	p.alive = true
	# 武器
	if gun == null or not is_instance_valid(gun):
		gun = Gun.new()
		main.add_child(gun)
		gun.setup(p)
		gun.ammo_changed.connect(func(c, mg, rl):
			var w: Dictionary = gun.weapons.get(gun.cur, {})
			hud.set_ammo("%s %s   %s" % [str(w.get("icon", "")), str(w.get("name", "")), "换弹中…" if rl else ("∞" if str(w.get("kind", "")) == "melee" else "%d / %d" % [c, mg])]))
		gun.fired.connect(func(_w): pass)
	var owned := ["rifle"]
	for w in m["wave"].get("weapons", []):
		if w != "rifle" and w in (m.get("state", {}).get("unlocks", [])) and w not in owned:
			owned.append(w)
	gun.set_arsenal(ars.get("weapons", {}), owned)
	gun.refill()
	gun.enable(true)
	# 宝箱 / 武器库（本关武器里未解锁的，放在宝箱位置旁边的"武器库"）
	_chests.clear()
	for c in m.get("chests", []):
		_chests.append(_make_chest(c))
	var locked := []
	for w in m["wave"].get("weapons", []):
		if w not in owned:
			locked.append(w)
	var ci := 0
	for w in locked:
		_make_armory(w, Vector3(m["chests"][ci % m["chests"].size()]["pos"][0] + 3, 0.3, m["chests"][ci % m["chests"].size()]["pos"][1]))
		ci += 1
	# v18：队伍里的居民一起保卫星湾
	_spawn_party(p)
	# 载具
	var center := Vector3(m["wave"]["area"]["center"][0], 0.5, m["wave"]["area"]["center"][1])
	var vi := 0
	for vk in m["wave"].get("vehicles", []):
		var vs: Dictionary = ars.get("vehicles", {}).get(vk, {})
		if vs.is_empty() or not bool(vs.get("unlocked", false)) or not VEHICLES.has(vk):
			continue
		var v = VEHICLES[vk].new()
		_root.add_child(v)
		var ang := TAU * vi / 4.0
		v.setup(vk, vs, p.global_position + Vector3(cos(ang), 0, sin(ang)) * 9.0 + Vector3(0, 0.5, 0), ang)
		v.exited.connect(func(_v): _vehicle = null)
		v.destroyed.connect(func(_v):
			_vehicle = null
			_vehicle_lost = true)
		vi += 1
	# 演出
	sky.set_active(true)
	Music.force("boss")
	Juice.play("horn", 0.6)
	hud.visible = true
	hud.set_hp(_hp, _hp_max)
	hud.set_vehicle("", 0, 1)
	hud.big(str(m["wave"]["title"]), "coral", 2.4)
	var lines: Array = m.get("rally", []).duplicate()
	var hero: Dictionary = m.get("hero", {})
	if str(hero.get("line", "")) != "":
		lines.append(str(hero["line"]))
	hud.play_lines(lines)
	State.toast.emit("🛸 星湾保卫战开始！左键射击 · 右键瞄准 · R 换弹 · 1/2/3 换武器 · 靠近载具 / 宝箱按 E", "info")


# ------------------------------------------------------------ v18：同伴 ----
var _party: Array = []


func _spawn_party(p) -> void:
	_party.clear()
	TownClient.request("party_state", {}, func(m):
		if not active or _root == null:
			return
		var i := 0
		for info in m.get("party", []):
			var c := preload("res://scripts/combat/companion.gd").new()
			_root.add_child(c)
			c.setup(info, p, i)
			c.hp_source = func(): return [_hp, _hp_max]
			c.heal_sink = func(amt: float):
				_hp = minf(_hp_max, _hp + amt)
				hud.set_hp(_hp, _hp_max)
			c.global_position = p.global_position + Vector3(2.0 if i == 0 else -2.0, 0.5, 2.0)
			_party.append(c)
			i += 1
		if not _party.is_empty():
			var c0 = _party[0]
			get_tree().create_timer(4.0).timeout.connect(func():
				if is_instance_valid(c0):
					c0.say("enter")))


func _party_say(moment: String) -> void:
	for c in _party:
		if is_instance_valid(c) and not c.down:
			c.say(moment)
			return


# ------------------------------------------------------------ 物件 ----
func _make_chest(c: Dictionary) -> Node3D:
	var n := Node3D.new()
	_root.add_child(n)
	n.global_position = _ground(Vector3(c["pos"][0], 0.3, c["pos"][1])) - Vector3(0, 0.2, 0)
	var legend := str(c["kind"]) == "legend"
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, 0.8, 0.8) * (1.4 if legend else 1.0)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("gold") if legend else ArtStyle.sw("steel_blue")
	m.metallic = 0.7
	m.emission_enabled = true
	m.emission = ArtStyle.sw("gold") if legend else ArtStyle.sw("lamp_cool")
	m.emission_energy_multiplier = 0.6
	mi.material_override = m
	mi.position.y = 0.4
	n.add_child(mi)
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.2
	cm.bottom_radius = 0.2
	cm.height = 30.0 if legend else 12.0
	beam.mesh = cm
	beam.material_override = FX.glow(ArtStyle.sw("gold") if legend else ArtStyle.sw("lamp_cool"), 2.0, 0.3)
	beam.position.y = cm.height / 2
	n.add_child(beam)
	n.set_meta("chest", c)
	return n


func _make_armory(w: String, pos: Vector3) -> void:
	var n := Node3D.new()
	_root.add_child(n)
	n.global_position = pos
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.8, 1.2, 0.6)
	mi.mesh = bm
	mi.material_override = FX.glow(ArtStyle.sw("neon_pink"), 1.2)
	mi.position.y = 0.6
	n.add_child(mi)
	var l := Label3D.new()
	l.text = "🔓 武器库：%s（E 拿取）" % str(gun.weapons.get(w, {}).get("name", w))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 36
	l.pixel_size = 0.007
	l.outline_size = 10
	l.position.y = 2.2
	n.add_child(l)
	n.set_meta("armory", w)
	_chests.append(n)


func _try_open_chest() -> bool:
	var p = _player()
	for n in _chests:
		if not is_instance_valid(n) or n.get_meta("opened", false):
			continue
		if (n.global_position - p.global_position).length() > 2.6:
			continue
		n.set_meta("opened", true)
		if n.has_meta("armory"):
			var w := str(n.get_meta("armory"))
			gun.give(w)
			Juice.level_ring(n.global_position, ArtStyle.sw("neon_pink"))
			Juice.float_text(n.global_position + Vector3(0, 2.5, 0), "获得 %s！" % str(gun.weapons.get(w, {}).get("name", w)), ArtStyle.sw("neon_pink"), 56)
			n.queue_free()
			return true
		var c: Dictionary = n.get_meta("chest")
		TownClient.request("inv_chest", {"sid": sid, "i": int(c["i"])}, func(m):
			if not m.get("ok", false):
				return
			var bn = spec.get("wave", {}).get("bonus")
			if bn is Dictionary and str(bn.get("kind", "")) == "chests":
				_bonus_n += 1
				_bonus_progress(bn)
			var txt := ""
			if m.has("star"):
				txt = "✦ 星核 +%d" % int(m["star"])
			if m.get("ammo", false):
				gun.refill()
				txt = "弹药补满"
			if m.has("repair"):
				_hp = minf(_hp_max, _hp + _hp_max * float(m["repair"]))
				hud.set_hp(_hp, _hp_max)
				if _vehicle and is_instance_valid(_vehicle):
					_vehicle.repair(float(m["repair"]))
				txt = "修理 / 治疗 +50%"
			if m.has("upgrade"):
				var u: Dictionary = m["upgrade"]
				txt = "✨ 传说改装：%s（Lv.%d）" % [str(u.get("name", "")), int(u.get("level", 1))]
				hud.big("传说宝箱 · %s" % str(u.get("name", "")), "gold", 1.6)
				if m.get("arsenal") is Dictionary:
					gun.set_arsenal(m["arsenal"].get("weapons", {}), gun.owned)
			Juice.float_text(n.global_position + Vector3(0, 2.0, 0), txt, ArtStyle.sw("gold"), 48)
			Juice.sparkle(n.global_position + Vector3(0, 1, 0), ArtStyle.sw("gold"))
			Juice.play("coin"))
		n.queue_free()
		return true
	return false


func _try_enter_vehicle() -> bool:
	var p = _player()
	for v in get_tree().get_nodes_in_group("inv_vehicles"):
		if is_instance_valid(v) and v.can_enter(p):
			_vehicle = v
			gun.enable(false)
			v.enter(p)
			return true
	return false


# ------------------------------------------------------------ 每帧 ----
func _process(delta: float) -> void:
	if not active:
		return
	var p = _player()
	if p == null:
		_finish(false)
		return
	_t += delta
	# 刷怪
	var center := Vector3(spec["wave"]["area"]["center"][0], 0.5, spec["wave"]["area"]["center"][1])
	var rad := float(spec["wave"]["area"]["radius"])
	for g in _groups:
		if not g["done"] and _t >= float(g["t"]) + 4.0:
			g["done"] = true
			for i in int(g["n"]):
				var ang := randf() * TAU
				_spawn(str(g["id"]), center + Vector3(cos(ang), 0, sin(ang)) * rad * randf_range(0.9, 1.3))
	# 全部小怪清完 → Boss
	var all_done := true
	for g in _groups:
		all_done = all_done and bool(g["done"])
	if all_done and _alive <= 2 and not _boss_spawned and spec.get("boss") is Dictionary:
		_spawn_boss(center)
	# 胜利判定
	if all_done and _alive <= 0 and (_boss_spawned or not (spec.get("boss") is Dictionary)) and not _ending:
		if _boss == null or not is_instance_valid(_boss) or not bool(_boss.get("alive")):
			_ending = true
			get_tree().create_timer(2.0).timeout.connect(func(): _finish(true))
	# 批量上报击杀
	_batch_t += delta
	if _batch_t > 0.5 and not _kill_batch.is_empty():
		_batch_t = 0.0
		for mid in _kill_batch:
			TownClient.request("inv_kill", {"sid": sid, "mon": mid, "n": int(_kill_batch[mid])}, func(_m): pass)
		_kill_batch.clear()
	# 连击
	_combo_t -= delta
	if _combo_t <= 0.0 and _combo > 0:
		_combo = 0
		hud.set_combo(0)
	# HUD
	var left := float(spec["wave"].get("time", 600)) - _t
	hud.set_top("%s　·　剩余敌人 %d　·　%02d:%02d" % [str(spec["wave"]["title"]), _alive + _unspawned(), int(maxf(left, 0)) / 60, int(maxf(left, 0)) % 60])
	if _boss and is_instance_valid(_boss) and bool(_boss.get("alive")):
		hud.set_boss("%s · %s" % [str(spec["boss"].get("name", "")), str(spec["boss"].get("epithet", ""))], float(_boss.hp), float(_boss.hp_max))
	else:
		hud.set_boss("", 0, 1)
	if _vehicle and is_instance_valid(_vehicle):
		hud.set_vehicle(str(_vehicle.spec.get("name", "")), float(_vehicle.hp), float(_vehicle.hp_max))
	else:
		hud.set_vehicle("", 0, 1)
		if not gun.enabled:
			gun.enable(true)
	_update_heat(p)
	_pick_parts(p)
	# 血月检测：每 0.5 秒一次（遍历怪兽列表，不必每帧）
	_bm_t -= delta
	if _bm_t <= 0.0:
		_bm_t = 0.5
		_check_blood_moon()


var _bm_t := 0.0


func _unspawned() -> int:
	var n := 0
	for g in _groups:
		if not g["done"]:
			n += int(g["n"])
	return n


func _update_heat(p) -> void:
	var bd := 1e9
	var legend := false
	for n in _chests:
		if not is_instance_valid(n) or n.get_meta("opened", false):
			continue
		var d: float = (n.global_position - p.global_position).length()
		if d < bd:
			bd = d
			legend = n.has_meta("chest") and str(n.get_meta("chest").get("kind", "")) == "legend"
	if bd > 1e8:
		hud.set_heat("")
	else:
		var tag := "传说宝箱" if legend else "补给"
		hud.set_heat(("✨ " if legend else "📦 ") + tag + " " + (["❄ 很远", "🌤 附近", "🔥 很近", "🔥🔥 就在旁边！按 E"][clampi(int((1.0 - clampf(bd / 60.0, 0, 1)) * 3.99), 0, 3)] if bd > 2.6 else "按 E 打开"))


# ------------------------------------------------------------ 怪兽 ----
## 刷怪点贴地：从高处向下探测；落在建筑顶上（高于 3 米）时换一个随机方向，避免卡进 / 站上屋顶
func _ground(pos: Vector3) -> Vector3:
	var space := main.get_world_3d().direct_space_state
	for attempt in 6:
		var from := Vector3(pos.x, 60.0, pos.z)
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -120.0, 0), 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return Vector3(pos.x, 0.5, pos.z)
		var y: float = (hit["position"] as Vector3).y
		if y < 3.0:
			return Vector3(pos.x, y + 0.5, pos.z)
		pos += Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))
	return Vector3(pos.x, 0.5, pos.z)


func _spawn(mid: String, pos: Vector3) -> void:
	var s: Dictionary = spec.get("monsters", {}).get(mid, {})
	if s.is_empty():
		return
	var m := Monster.new()
	_root.add_child(m)
	m.setup(mid, s, _ground(pos))
	# v22：巡逻中心 = 战场中心附近（刷在外圈的怪会先向内游荡，而不是站桩）
	var c := Vector3(spec["wave"]["area"]["center"][0], m.global_position.y, spec["wave"]["area"]["center"][1])
	m.home = m.global_position.lerp(c, 0.5)
	_wire_monster(m)
	m.died.connect(_on_monster_died)
	m.spawn_request.connect(_on_spawn_request)
	_alive += 1
	_spawned += 1


# ------------------------------------------------------------ v22：生态（仇恨播报 / 部位掉落 / 血月 / NPC 行为） ----
const FEED_GAP := 3.5
var _feed_t := 0.0
var _blood_moon := false
var _hp_total0 := 0.0


func _wire_monster(m) -> void:
	m.aggro_locked.connect(_on_aggro)
	m.part_broken.connect(_on_part)


func _on_aggro(m: Node, who: Node, text: String) -> void:
	if not active:
		return
	hud.feed("⚠ " + text, "elite" if bool(m.get("boss")) or (m.get("spec") is Dictionary and m.get("spec").get("elite")) else "info")
	# 被锁定的是同伴：同伴按性格怒吼 / 惊慌（写入居民记忆 + 全城事件流）
	var npc_id := str(who.get("npc_id")) if who and who.get("npc_id") else ""
	var line := text
	var kind := "aggro"
	if npc_id != "":
		var brave := float(who.get("courage")) if who.get("courage") != null else 0.5
		kind = "hunt" if brave >= 0.5 else "panic"
		var nm := str(who.get("npc_name"))
		line = ("%s 怒吼：「冲我来！」——%s" % [nm, text]) if kind == "hunt" else ("%s 惊慌大喊：「它盯上我了！」——%s" % [nm, text])
		if who.has_method("bubble"):
			who.bubble("冲我来！" if kind == "hunt" else "救命——它盯上我了！")
	_push_feed(kind, line, npc_id)


func _push_feed(kind: String, text: String, npc_id := "") -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _feed_t < FEED_GAP:
		return
	_feed_t = now
	TownClient.request("inv_feed", {"sid": sid, "kind": kind, "text": text, "npc": npc_id}, func(_r): pass)


func _on_part(m: Node, part: String, at: Vector3) -> void:
	if not active or part != "tail":
		return
	# 掉落升级素材：发光碎片落地，靠近自动拾取
	var n := Node3D.new()
	_root.add_child(n)
	n.global_position = at
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.5, 0.7, 0.3)
	mi.mesh = pm
	mi.material_override = FX.glow(ArtStyle.sw("amber"), 4.0)
	n.add_child(mi)
	var tw := n.create_tween()
	tw.tween_property(n, "global_position", _ground(at) + Vector3(0, 0.6, 0), 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	n.set_meta("part_of", str(m.get("id")))
	_parts.append(n)


var _parts: Array = []


func _pick_parts(p) -> void:
	for n in _parts.duplicate():
		if not is_instance_valid(n):
			_parts.erase(n)
			continue
		(n as Node3D).rotation.y += get_process_delta_time() * 3.0
		var holder: Node3D = _vehicle if (_vehicle and is_instance_valid(_vehicle)) else p
		if holder.global_position.distance_to(n.global_position) < 3.0:
			_parts.erase(n)
			var mon := str(n.get_meta("part_of", ""))
			n.queue_free()
			Juice.play("coin", 1.3)
			TownClient.request("inv_part", {"sid": sid, "mon": mon}, func(r):
				if r.get("ok", false):
					Juice.float_on_player("升级素材 +1（星核 +%d）" % int(r.get("star", 0)), ArtStyle.sw("amber"))
					hud.feed("🔩 拾取升级素材（累计 %d）" % int(r.get("parts", 0)), "combo"))


## 血月：场上怪兽总血量 < 开战总量的 30% 时触发（只触发一次）
##   路面摩擦 ×0.6（漂移更滑）· 怪兽攻击 +50%（monster._env_k）· 天色转血红 · 同伴按勇气围剿或逃窜
func _check_blood_moon() -> void:
	if _blood_moon:
		return
	var cur := 0.0
	var n := 0
	for m in get_tree().get_nodes_in_group("monsters"):
		if is_instance_valid(m) and bool(m.get("alive")):
			cur += float(m.get("hp"))
			n += 1
	_hp_total0 = maxf(_hp_total0, cur + _dead_hp)
	if _hp_total0 <= 0.0 or n == 0 or not _all_spawned():
		return
	if cur / _hp_total0 < 0.3:
		_blood_moon = true
		State.set_meta("blood_moon", true)
		State.set_meta("road_mu", 0.6)
		sky.set_blood_moon(true)
		hud.big("血 月", "crimson", 2.2)
		Juice.play("horn", 0.4)
		Juice.shake(0.2, 0.8)
		hud.feed("🌕 血月升起：路面湿滑，怪兽攻击 +50%", "boss")
		_push_feed("blood_moon", "星湾上空升起血月：残存的虚噬族陷入疯狂")
		for c in _party:
			if is_instance_valid(c) and c.has_method("set_stance"):
				c.set_stance("hunt" if float(c.get("courage")) >= 0.5 else "flee")


var _dead_hp := 0.0


func _all_spawned() -> bool:
	for g in _groups:
		if not g["done"]:
			return false
	return true


func _end_blood_moon() -> void:
	_blood_moon = false
	_hp_total0 = 0.0
	_dead_hp = 0.0
	State.set_meta("blood_moon", false)
	State.set_meta("road_mu", 1.0)
	if sky:
		sky.set_blood_moon(false)
	for n in _parts:
		if is_instance_valid(n):
			n.queue_free()
	_parts.clear()


func _spawn_boss(center: Vector3) -> void:
	_boss_spawned = true
	var b: Dictionary = spec["boss"]
	_boss = Monster.new()
	_root.add_child(_boss)
	_boss.setup(str(b["id"]), b, _ground(center + Vector3(0, 0.5, -20)), true)
	_boss.home = center
	_wire_monster(_boss)
	_boss.died.connect(_on_boss_died)
	_boss.phase_changed.connect(func(_m, ph):
		hud.big("%s · 第 %s 阶段" % [str(b.get("name", "")), ["一", "二", "三", "四"][clampi(ph, 0, 3)]], "coral", 1.2)
		Juice.shake(0.3, 0.6)
		Juice.slowmo(0.3, 0.5))
	_boss.spawn_request.connect(_on_spawn_request)
	_alive += 1
	hud.set_boss_phases(b.get("phases", []) if b.get("phases") is Array else [])
	hud.feed("⚠ %s 降临" % str(b.get("name", "")), "boss")
	FX.explode(_root, _boss.global_position, 10.0, 0.0, "enemy", true)
	hud.big("%s\n%s" % [str(b.get("name", "")), str(b.get("epithet", ""))], "crimson", 2.4)
	hud.play_lines([str(b.get("line", ""))], 3.0)
	_party_say("boss")
	# v19：登场运镜——绕 Boss 半圈并推近（慢动作），结束后切回玩家镜头
	_cinematic(_boss, 2.4, 14.0, 7.0, PI * 0.9, 0.5)


func _on_boss_down_cam(pos: Vector3) -> void:
	# v19：胜利推近——从远处缓慢推向倒下的 Boss
	var dummy := Node3D.new()
	_root.add_child(dummy)
	dummy.global_position = pos
	_cinematic(dummy, 2.0, 16.0, 6.0, PI * 0.35, 0.35)
	get_tree().create_timer(2.4, true, false, true).timeout.connect(dummy.queue_free)


## 临时电影镜头：围绕 target 从 r0 推到 r1、转过 arc 弧度，持续 secs（真实时间），期间慢动作 slow
var _cine_cam: Camera3D
var _cine_back: Camera3D


func _cinematic(target: Node3D, secs: float, r0: float, r1: float, arc: float, slow: float) -> void:
	var p = _player()
	if p == null or target == null or not is_instance_valid(target):
		return
	if _cine_cam and is_instance_valid(_cine_cam):
		_cine_cam.queue_free()
	# 当前镜头可能是玩家的，也可能是载具的 → 记下当前镜头，结束后切回
	var back: Camera3D = _cine_back if (_cine_back and is_instance_valid(_cine_back)) else get_viewport().get_camera_3d()
	_cine_back = back
	var cam := Camera3D.new()
	cam.fov = 58.0
	_root.add_child(cam)
	_cine_cam = cam
	var center := target.global_position + Vector3(0, 2.5, 0)
	var to_p: Vector3 = (p.global_position - target.global_position) * Vector3(1, 0, 1)
	var a0: float = atan2(to_p.x, to_p.z) if to_p.length() > 0.1 else 0.0
	var place := func(k: float):
		if not is_instance_valid(cam):
			return
		var e := k * k * (3.0 - 2.0 * k)          # smoothstep
		var a := a0 + arc * e
		var r := lerpf(r0, r1, e)
		var c := center
		if is_instance_valid(target):
			c = target.global_position + Vector3(0, 2.5, 0)
		cam.global_position = c + Vector3(sin(a) * r, lerpf(5.0, 2.2, e), cos(a) * r)
		cam.look_at(c, Vector3.UP)
	place.call(0.0)
	cam.make_current()
	Juice.slowmo(slow, secs)
	# 慢动作下用真实时间驱动（ignore_time_scale）
	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_method(place, 0.0, 1.0, secs)
	tw.finished.connect(func():
		if not is_instance_valid(cam) or cam != _cine_cam:
			return        # 已被新的运镜接管
		if back and is_instance_valid(back):
			back.make_current()
		_cine_back = null
		_cine_cam = null
		cam.queue_free())


func _on_spawn_request(mid: String, pos: Vector3, n: int) -> void:
	for i in n:
		_spawn(mid, pos + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6)))


func _on_monster_died(m: Node) -> void:
	_alive = maxi(0, _alive - 1)
	_dead_hp += float(m.get("hp_max"))
	_kills += 1
	_kill_batch[str(m.id)] = int(_kill_batch.get(str(m.id), 0)) + 1
	_bonus_track(str(m.id))
	_combo += 1
	_best_combo = maxi(_best_combo, _combo)
	_combo_t = 3.0
	hud.set_combo(_combo)
	hud.hit_marker()
	if _combo % 10 == 0:
		Juice.play("coin", 1.0 + minf(_combo, 50) * 0.01)
	# v20：击杀播报（精英 / 连击里程碑）
	var ms = m.get("spec")
	var src: String = {"tank": "🛡 石猿", "mech": "🤖 镇海", "jet": "✈ 灯塔之翼", "turret": "🎯 炮台", "buggy": "🏎 追风", "foot": "🔫"}.get(_kill_source(), "")
	if ms is Dictionary and ms.get("elite"):
		hud.feed("%s 击杀 ★%s" % [src, str(ms.get("name", ""))], "elite")
	if _combo in [10, 25, 50, 100]:
		hud.feed("🔥 %d 连击！" % _combo, "combo")
	# 偶尔救下被困的居民（小彩蛋：每 15 杀）
	if _kills % 15 == 0:
		_saved += 1
		Juice.float_on_player("救下了一位被困的镇民！", ArtStyle.sw("mint"))


func _on_boss_died(m: Node) -> void:
	_alive = maxi(0, _alive - 1)
	_dead_hp += float(m.get("hp_max"))
	Juice.shake(0.4, 1.0)
	_on_boss_down_cam((m as Node3D).global_position)
	hud.feed("✦ 降伏 %s" % str(spec.get("boss", {}).get("name", "")), "boss")
	hud.big("降 伏", "gold", 2.0)
	get_tree().create_timer(1.5).timeout.connect(func(): _party_say("boss_down"))
	TownClient.request("inv_kill", {"sid": sid, "mon": str(m.id), "n": 1}, func(_r): pass)


# ------------------------------------------------------------ 受击 / 结束 ----
func _on_player_hit(dmg: float, from: Vector3) -> void:
	if not active:
		return
	_hp -= dmg
	hud.set_hp(_hp, _hp_max)
	_hurt_dir(from, dmg / maxf(1.0, _hp_max) * 5.0)
	Juice.shake(0.12, 0.2)
	Juice.play("error", 0.8)
	if _hp <= 0.0:
		hud.big("力 竭", "crimson", 1.6)
		_party_say("player_down")
		get_tree().create_timer(1.5).timeout.connect(func(): _finish(false))


## v20：受击方向指示——攻击来源相对当前镜头朝向的角度
func _hurt_dir(from: Vector3, strength: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to := from - cam.global_position
	to.y = 0
	if to.length() < 0.5:
		return
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0
	var right := cam.global_transform.basis.x
	right.y = 0
	var ang := atan2(to.normalized().dot(right.normalized()), to.normalized().dot(fwd.normalized()))
	hud.hurt_from(ang, strength)


func _finish(victory: bool) -> void:
	if not active:
		return
	active = false
	_end_blood_moon()
	Juice.reset_time()
	var p = _player()
	if _vehicle and is_instance_valid(_vehicle):
		_vehicle.leave()
	_vehicle = null
	if gun:
		gun.enable(false)
	if p:
		p.invasion_hit = Callable()
		if not (p.combat and p.combat.enabled):
			p.remove_from_group("combatants")
		p.make_current()
	for mid in _kill_batch:
		TownClient.request("inv_kill", {"sid": sid, "mon": mid, "n": int(_kill_batch[mid])}, func(_m): pass)
	_kill_batch.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var used := _t
	var bonus_n := _bonus_n
	var bn = spec.get("wave", {}).get("bonus")
	if bn is Dictionary and str(bn.get("kind", "")) == "no_vehicle_loss" and victory and not _vehicle_lost:
		bonus_n = int(bn.get("count", 1))
	hud.set_bonus("", false)
	get_tree().create_timer(0.6).timeout.connect(func():
		TownClient.request("inv_finish", {"sid": sid, "victory": victory, "time": used, "saved": _saved, "best_combo": _best_combo, "bonus": bonus_n}, func(m):
			sky.set_active(false)
			Music.release()
			if _root and is_instance_valid(_root):
				_root.queue_free()
			_root = null
			hud.set_boss("", 0, 1)
			hud.set_top("")
			hud.set_heat("")
			hud.set_ammo("")
			if m.get("ok", false):
				hud.show_report(m)
				if str(m.get("grade", "")) in ["S", "A"]:
					Juice.play("achievement")
			else:
				hud.visible = false))


func _upgrade(key: String) -> void:
	TownClient.request("inv_upgrade", {"key": key}, func(m):
		if m.get("ok", false):
			Juice.play("level")
			hud.render_upgrades(m.get("state", {}))
			if m.get("arsenal") is Dictionary and gun:
				gun.set_arsenal(m["arsenal"].get("weapons", {}), gun.owned)
		else:
			State.toast.emit(str(m.get("error", "")), "error"))


