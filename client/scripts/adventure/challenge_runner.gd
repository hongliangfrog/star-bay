extends Node
## 冒险挑战运行时（v13）：接委托 → 倒计时 → 进行 → 结算。
##   courier  信使：带着物品跑到目标居民身边（2.5 米内）
##   stars    屋顶星星：收集所有发光星星（1.6 米内）
##   rush     飞车：驾驶挑战飞车按顺序穿过空中光环（4 米内）
##   treasure 寻宝：根据谜语找宝箱；越近"热度"越高（屏幕提示 + 宝箱发光），1.8 米内按 E 挖出
##   chase    追逐：追上逃跑的橘猫（沿路径逃跑，速度随距离调整），1.5 米内抓住
## 入口：居民委托弹窗（adv_offer）/ 对话中大模型拜托（words → adv_offer）/ 手机"冒险"（open_list）
## 按键：Y 接受 · N 以后再说 · 挑战中 Esc 放弃

const ArtStyle := preload("res://scripts/core/art_style.gd")
const HUD := preload("res://scripts/adventure/challenge_hud.gd")
const RushCar := preload("res://scripts/adventure/rush_car.gd")

var main: Node3D
var hud: HUD
var active := false
var spec: Dictionary = {}
var _t := 0.0
var _left := 0.0
var _idx := 0
var _misses := 0
var _nodes: Array = []
var _car: CharacterBody3D
var _cat: Node3D
var _cat_i := 0
var _started := false
var _heat_t := 0.0


func setup(m: Node3D, layer: CanvasLayer) -> void:
	main = m
	hud = HUD.new()
	layer.add_child(hud)
	hud.accept_pressed.connect(_accept)
	hud.later_pressed.connect(func(_id): hud.hide_offer())
	State.server_msg.connect(_on_msg)


func _player():
	var life = main.life if main else null
	return life.player if life and life.active else null


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"adv_offer":
			if active or _player() == null:
				return
			hud.show_offer(str(m.get("id", "")), str(m.get("name", "")), str(m.get("title", "")), str(m.get("line", "")))
		"adv_line":
			if str(m.get("kind", "")) == "intro":
				hud.update_offer_line(str(m.get("id", "")), str(m.get("text", "")))
			else:
				hud.update_result_line(str(m.get("name", "")), str(m.get("text", "")))


## 按键由 life_mode.handle_key 统一分发（避免与互动 / 暂停冲突）


func open(cid: String) -> void:
	_accept(cid)


func _accept(cid: String) -> void:
	hud.hide_offer()
	if active or _player() == null:
		return
	TownClient.request("adv_accept", {"id": cid}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "现在不行")), "error")
			return
		var p = _player()
		if p and m.get("abilities") is Array:
			p.parkour.set_abilities(m["abilities"])
		_begin(m["spec"]))


# ------------------------------------------------------------ 开始 ----
func _begin(sp: Dictionary) -> void:
	spec = sp
	active = true
	_started = false
	_idx = 0
	_misses = 0
	_t = 0.0
	_left = float(sp.get("time", 60))
	_clear()
	var pts: Array = sp.get("points", [])
	match str(sp.get("type", "")):
		"stars":
			for p in pts:
				_nodes.append(_star(Vector3(p[0], p[1], p[2])))
		"rush":
			for i in pts.size():
				_nodes.append(_ring(Vector3(pts[i][0], pts[i][1] + 2.0, pts[i][2]), i == 0))
			_spawn_car()
		"tank_rush":
			for i in pts.size():
				_nodes.append(_ring(Vector3(pts[i][0], pts[i][1] + 2.0, pts[i][2]), i == 0))
			_spawn_tank(pts)
		"courier":
			State.toast.emit("🎁 你拿到了：%s → 送给%s" % [str(sp.get("item", "")), str(sp.get("target_name", ""))], "info")
		"treasure":
			State.toast.emit("📜 线索：%s" % str(sp.get("riddle", "")), "info")
			_nodes.append(_chest(Vector3(pts[0][0], pts[0][1], pts[0][2])))
		"chase":
			_spawn_cat(pts)
	Music.force("heart" if str(sp.get("type")) == "treasure" else "day")
	hud.start(str(sp.get("title", "")))
	await get_tree().create_timer(3.2, true, false, true).timeout
	_started = true


func _clear() -> void:
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	for b in _bugs:
		if is_instance_valid(b):
			b.queue_free()
	_bugs.clear()
	if _tank and is_instance_valid(_tank):
		if _tank.driver:
			_tank.leave()
		_tank.queue_free()
	_tank = null


# ------------------------------------------------------------ v18：全城狂飙 ----
var _tank: Node
var _bugs: Array = []
var _crushed := 0


func _spawn_tank(pts: Array) -> void:
	var p = _player()
	_crushed = 0
	_tank = preload("res://scripts/invasion/tank.gd").new()
	main.add_child(_tank)
	var first := _pt(0)
	var start: Vector3 = p.global_position + Vector3(0, 0.5, 0)
	_tank.setup("tank", {"name": "坦克「石猿」", "icon": "🛡", "hp": 3000, "speed": 18, "turn": 1.8,
		"main": {"dmg": 140, "radius": 6.0, "cd": 1.6, "speed": 60}, "mg": {"dmg": 6, "rate": 12}}, start, atan2(first.x - start.x, first.z - start.z))
	_tank.enter(p)
	# 路线上散落噬能虫：每压碎一只 +2 秒
	var spec_bug := {"name": "噬能虫", "hp": 10, "dmg": 0, "speed": 1.5, "range": 1.0, "windup": 9.0, "cd": 99.0, "scale": 0.7, "color": "neon_violet"}
	for i in range(pts.size() - 1):
		var a := Vector3(pts[i][0], 0.5, pts[i][2])
		var b := Vector3(pts[i + 1][0], 0.5, pts[i + 1][2])
		for k in 3:
			var m := preload("res://scripts/invasion/monster.gd").new()
			main.add_child(m)
			m.setup("gnawer", spec_bug, a.lerp(b, (k + 1) / 4.0) + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)))
			m.died.connect(func(_m):
				_crushed += 1
				_left += 2.0
				Juice.float_text(_tank.global_position + Vector3(0, 4, 0) if is_instance_valid(_tank) else Vector3.ZERO, "+2 秒", ArtStyle.sw("mint"), 44))
			_bugs.append(m)
	if _car and is_instance_valid(_car):
		_car.queue_free()
	_car = null
	if _cat and is_instance_valid(_cat):
		_cat.queue_free()
	_cat = null


# ------------------------------------------------------------ 每帧 ----
func _process(delta: float) -> void:
	if not active:
		return
	var p = _player()
	if p == null:
		_end(false)
		return
	if not _started:
		return
	_t += delta
	_left -= delta
	var me: Vector3 = _car.global_position if _car and is_instance_valid(_car) else (_tank.global_position if _tank and is_instance_valid(_tank) else p.global_position)
	var prog := ""
	match str(spec.get("type", "")):
		"stars":
			var got := 0
			for n in _nodes:
				if not is_instance_valid(n) or n.get_meta("got", false):
					got += 1
					continue
				n.rotation.y += delta * 2.5
				if me.distance_to(n.global_position) < 1.8:
					n.set_meta("got", true)
					_pickup(n)
					got += 1
			prog = "⭐ %d / %d" % [got, _nodes.size()]
			hud.target_pos = _nearest_open(me)
			if got >= _nodes.size():
				_end(true)
				return
		"tank_rush":
			if _idx < _nodes.size():
				var r2: Node3D = _nodes[_idx]
				r2.rotation.y += delta
				hud.target_pos = r2.global_position
				if me.distance_to(r2.global_position) < 5.5:
					_pass_ring(r2)
			prog = "⭕ %d / %d   碾碎 %d 只（+%d 秒）" % [_idx, _nodes.size(), _crushed, _crushed * 2]
			if _idx >= _nodes.size():
				_end(true)
				return
		"rush":
			if _idx < _nodes.size():
				var r: Node3D = _nodes[_idx]
				r.rotation.y += delta
				hud.target_pos = r.global_position
				if me.distance_to(r.global_position) < 4.5:
					_pass_ring(r)
			prog = "⭕ %d / %d   氮气 %d%%" % [_idx, _nodes.size(), int(_car.nitro) if _car else 0]
			if _idx >= _nodes.size():
				_end(true)
				return
		"courier":
			var tgt := _target_char()
			var tp: Vector3 = tgt.global_position if tgt else _pt(0)
			hud.target_pos = tp
			var dist := Vector2(me.x - tp.x, me.z - tp.z).length()
			prog = "📍 %d 米" % int(dist)
			if dist < 2.8 and absf(me.y - tp.y) < 3.0:
				Juice.hearts(tp + Vector3(0, 1.8, 0))
				_end(true)
				return
		"treasure":
			var c: Node3D = _nodes[0] if not _nodes.is_empty() else null
			if c:
				var d := me.distance_to(c.global_position)
				var heat := clampf(1.0 - d / 60.0, 0.0, 1.0)
				prog = ["❄ 冷", "🌤 有点暖", "🔥 热", "🔥🔥 很热！按 E 挖"][clampi(int(heat * 3.99), 0, 3)] if d > 1.8 else "✨ 就在脚下！按 E 挖"
				(c.get_meta("glow") as OmniLight3D).light_energy = heat * heat * 3.0
				_heat_t -= delta
				if _heat_t <= 0.0 and heat > 0.3:
					_heat_t = lerpf(1.2, 0.2, heat)
					Juice.play("click", 0.6 + heat)
		"chase":
			if _cat and is_instance_valid(_cat):
				_move_cat(delta, me)
				hud.target_pos = _cat.global_position
				var dc := me.distance_to(_cat.global_position)
				prog = "🐈 %d 米" % int(dc)
				if dc < 1.6:
					Juice.float_text(_cat.global_position + Vector3(0, 1.0, 0), "抓到了！", ArtStyle.sw("gold"), 64)
					_end(true)
					return
	hud.tick(maxf(0.0, _left), prog)
	if _left <= 0.0:
		_end(false)


func _pt(i: int) -> Vector3:
	var pts: Array = spec.get("points", [])
	if i >= pts.size():
		return Vector3.ZERO
	return Vector3(pts[i][0], pts[i][1], pts[i][2])


func _target_char() -> Node3D:
	var id := str(spec.get("target", ""))
	if id != "" and main.chars.has(id):
		var c: Node3D = main.chars[id]
		if is_instance_valid(c) and c.visible:
			return c
	return null


func _nearest_open(from: Vector3) -> Vector3:
	var best := Vector3.INF
	var bd := 1e9
	for n in _nodes:
		if is_instance_valid(n) and not n.get_meta("got", false):
			var d := from.distance_to(n.global_position)
			if d < bd:
				bd = d
				best = n.global_position
	return best


# ------------------------------------------------------------ 物体 ----
func _glow_mat(c: Color, e := 3.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _star(p: Vector3) -> Node3D:
	var root := Node3D.new()
	main.add_child(root)
	root.global_position = p + Vector3(0, 0.8, 0)
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.7, 0.7, 0.18)
	mi.mesh = pm
	mi.material_override = _glow_mat(ArtStyle.sw("gold"))
	root.add_child(mi)
	var mi2 := mi.duplicate()
	mi2.rotation.z = PI
	mi2.position.y = -0.15
	root.add_child(mi2)
	var l := OmniLight3D.new()
	l.light_color = ArtStyle.sw("lamp_warm")
	l.omni_range = 4.0
	l.light_energy = 1.2
	root.add_child(l)
	# 光柱：远处也能看见
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.08
	cm.bottom_radius = 0.08
	cm.height = 14.0
	beam.mesh = cm
	var bm := _glow_mat(ArtStyle.sw("gold", 0.35), 1.5)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam.material_override = bm
	beam.position.y = 7.0
	root.add_child(beam)
	return root


func _pickup(n: Node3D) -> void:
	Juice.sparkle(n.global_position, ArtStyle.sw("gold"))
	Juice.play("coin", 1.0 + _idx * 0.05)
	_idx += 1
	var tw := n.create_tween().set_parallel(true)
	tw.tween_property(n, "scale", Vector3.ONE * 0.01, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(n, "position:y", n.position.y + 1.2, 0.25)
	tw.chain().tween_callback(func(): n.visible = false)


func _ring(p: Vector3, first: bool) -> Node3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 3.0
	tm.outer_radius = 3.5
	tm.rings = 32
	mi.mesh = tm
	mi.material_override = _glow_mat(ArtStyle.sw("neon_cyan") if first else ArtStyle.sw("neon_violet"), 2.5)
	mi.rotation.x = PI / 2
	main.add_child(mi)
	mi.global_position = p
	return mi


func _pass_ring(r: Node3D) -> void:
	Juice.play("coin", 1.0 + _idx * 0.08)
	Juice.sparkle(r.global_position, ArtStyle.sw("neon_cyan"))
	var tw := r.create_tween().set_parallel(true)
	tw.tween_property(r, "scale", Vector3.ONE * 1.8, 0.3)
	tw.chain().tween_callback(r.queue_free)
	_idx += 1
	if _idx < _nodes.size():
		(_nodes[_idx] as MeshInstance3D).material_override = _glow_mat(ArtStyle.sw("neon_cyan"), 3.0)


func _spawn_car() -> void:
	var p = _player()
	_car = RushCar.new()
	main.add_child(_car)
	var start: Vector3 = p.global_position + Vector3(0, 0.5, 0)
	var first := _pt(0)
	_car.setup(start, atan2(first.x - start.x, first.z - start.z))
	_car.stunt.connect(func(stunt_name: String, score: int):
		Juice.float_text(_car.global_position + Vector3(0, 3.0, 0), "%s  +%d" % [stunt_name, score], ArtStyle.sw("gold"), 48)
		if score >= 200:
			Juice.play("achievement"))
	p.active = false
	p.visible = false


func _chest(p: Vector3) -> Node3D:
	var root := Node3D.new()
	main.add_child(root)
	root.global_position = p
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.9, 0.55, 0.6)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("wood")
	mi.material_override = m
	mi.position.y = -0.2      # 半埋在土里
	root.add_child(mi)
	var lid := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.95, 0.12, 0.65)
	lid.mesh = lm
	lid.material_override = _glow_mat(ArtStyle.sw("gold"), 0.8)
	lid.position.y = 0.1
	root.add_child(lid)
	var l := OmniLight3D.new()
	l.light_color = ArtStyle.sw("lamp_warm")
	l.omni_range = 6.0
	l.light_energy = 0.0
	root.add_child(l)
	root.set_meta("glow", l)
	root.set_meta("lid", lid)
	return root


func _try_dig() -> void:
	var p = _player()
	if p == null or _nodes.is_empty():
		return
	var c: Node3D = _nodes[0]
	if p.global_position.distance_to(c.global_position) < 2.2:
		var lid: Node3D = c.get_meta("lid")
		c.create_tween().tween_property(lid, "rotation:x", -1.6, 0.4).set_trans(Tween.TRANS_BACK)
		Juice.level_ring(c.global_position, ArtStyle.sw("gold"))
		Juice.play("chapter")
		_end(true)
	else:
		_misses += 1
		Juice.dust(p.global_position)
		Juice.float_on_player("这里没有……", ArtStyle.sw("silver"))


func _spawn_cat(pts: Array) -> void:
	_cat = Node3D.new()
	main.add_child(_cat)
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.2
	cm.height = 0.7
	body.mesh = cm
	body.rotation.x = PI / 2
	body.position.y = 0.3
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("orange")
	body.material_override = m
	_cat.add_child(body)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.17
	sm.height = 0.34
	head.mesh = sm
	head.material_override = m
	head.position = Vector3(0, 0.45, 0.35)
	_cat.add_child(head)
	var lbl := Label3D.new()
	lbl.text = "🩺"
	lbl.font_size = 48
	lbl.pixel_size = 0.006
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0, 0.9, 0.3)
	_cat.add_child(lbl)
	_cat.global_position = Vector3(pts[0][0], pts[0][1], pts[0][2]) if not pts.is_empty() else _player().global_position + Vector3(6, 0, 0)
	_cat_i = 1


func _move_cat(delta: float, me: Vector3) -> void:
	var pts: Array = spec.get("points", [])
	if pts.is_empty():
		return
	var tgt := Vector3(pts[_cat_i % pts.size()][0], pts[_cat_i % pts.size()][1], pts[_cat_i % pts.size()][2])
	var d := _cat.global_position.distance_to(me)
	# 橡皮筋：离得远就放慢，离得近就加速逃
	var spd := clampf(lerpf(9.0, 4.0, clampf((d - 3.0) / 15.0, 0, 1)), 3.5, 9.0)
	var to := tgt - _cat.global_position
	if to.length() < 0.6:
		_cat_i += 1
		if randf() < 0.5:
			Juice.float_text(_cat.global_position + Vector3(0, 1.0, 0), "喵～", ArtStyle.sw("orange"), 40)
		return
	var step := to.normalized() * spd * delta
	_cat.global_position += step
	_cat.rotation.y = atan2(step.x, step.z)
	_cat.position.y = lerpf(_cat.position.y, tgt.y + absf(sin(Time.get_ticks_msec() / 90.0)) * 0.15, clampf(delta * 8, 0, 1))


# ------------------------------------------------------------ 结束 ----
func _end(ok: bool) -> void:
	if not active:
		return
	active = false
	var p = _player()
	if _car and is_instance_valid(_car):
		if p:
			p.global_position = _car.global_position + Vector3(2.5, 0.5, 0)
			p.visible = true
			p.active = true
			p.make_current()
	var cid := str(spec.get("id", ""))
	var used := _t
	_clear()
	Juice.reset_time()
	Music.release()
	TownClient.request("adv_finish", {"id": cid, "time": used, "ok": ok, "misses": _misses}, func(m):
		if not m.get("ok", false):
			hud.stop()
			return
		var extra := []
		if m.has("xp"):
			extra.append("经验 +%d" % int(m["xp"]))
		if m.has("affinity"):
			extra.append("好感 +%s" % str(m["affinity"]))
		if m.get("record", false):
			extra.append("🏆 新纪录")
		for u in m.get("unlocked", []):
			extra.append("🔓 解锁：%s" % _ability_name(str(u)))
		hud.show_result(str(m.get("grade", "F")), str(m.get("text", "")), float(m.get("used", used)), str(m.get("giver_name", "")), extra)
		if p and m.get("abilities") is Array:
			p.parkour.set_abilities(m["abilities"])
		for u in m.get("unlocked", []):
			State.toast.emit("🔓 新能力：%s（%s）" % [_ability_name(str(u)), _ability_hint(str(u))], "ok"))


static func _ability_name(a: String) -> String:
	return {"wall_jump": "蹬墙跳", "slide": "滑铲", "glider": "滑翔伞", "double_jump": "二段跳", "nitro": "氮气加速"}.get(a, a)


static func _ability_hint(a: String) -> String:
	return {"wall_jump": "空中贴墙按空格", "slide": "奔跑中按 Ctrl", "glider": "高处空中按住空格", "double_jump": "空中再按空格",
		"nitro": "飞车时按 Shift"}.get(a, "")


