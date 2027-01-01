extends Node3D
## v27 沙滩活动（本地 NPC，不进服务器）：
##   🏐 沙滩排球：2v2 对打——球走抛物线（发球 / 垫球 / 扣球），接球人跑位，落地得分，记分牌；玩家可加入（E 击球）
##   🏄 冲浪者：在浪上横向滑行、偶尔摔下水再爬上板
##   ☀ 晒太阳：躺椅 / 毛巾上躺着，偶尔翻身坐起喝饮料
##   🏰 堆沙堡的小孩：蹲着（work 动作），旁边沙堡慢慢长高
##   🛟 救生员：在救生塔上瞭望（左右转头）
##   🍦 冰淇淋车前排队；🐕 遛狗 / 散步的人沿水线走
## 白天 8~18 点人多，傍晚散场，夜里只剩散步的人；下雨全部离场。

const Character := preload("res://scripts/world/character.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var beach: Node3D
var rng := RandomNumberGenerator.new()
var npcs: Array = []               # {node, role, home, face, anim, t}
var walkers: Array = []            # {node, z0, z1, x, dir, speed}
var surfers: Array = []            # {node, board, x0, z, dir, t, state}
# 排球
var court_c := Vector3.ZERO
var players: Array = []            # 4 个：0/1 西队（x < 中线）、2/3 东队
var ball: MeshInstance3D
var _ball_from := Vector3.ZERO
var _ball_to := Vector3.ZERO
var _ball_t := 0.0
var _ball_dur := 1.2
var _ball_h := 4.0
var _hitter := 0
var _score := [0, 0]
var _score_lbl: Label3D
var _rally := 0
var player_in_game := false
var _player_side := 0
var _crowd := 1.0
var _paused := false


func _look(role: String) -> Dictionary:
	var skins := ["#f1c9a5", "#e0ac84", "#c68a62", "#8d5a3b", "#f5d7bd"]
	var tops := ["#e84a5f", "#2a9d8f", "#f4a261", "#3a86ff", "#ffbe0b", "#8338ec", "#ff006e", "#06d6a0", "#ffffff"]
	var bottoms := ["#264653", "#1d3557", "#e9c46a", "#f1faee", "#023047"]
	var hairs := ["#2b1b12", "#5a3825", "#d8b26e", "#1a1a1a", "#8c5a3c"]
	var styles := ["short", "long", "ponytail", "bun", "short", "cap"]
	return {"skin": skins[rng.randi() % skins.size()], "top": tops[rng.randi() % tops.size()], "bottom": bottoms[rng.randi() % bottoms.size()],
		"shoes": "#f1faee", "hair": hairs[rng.randi() % hairs.size()], "hair_style": styles[rng.randi() % styles.size()],
		"height": 0.62 if role == "kid" else rng.randf_range(0.93, 1.07), "build": ["slim", "normal", "normal", "stout"][rng.randi() % 4],
		"accessory": "cap" if role == "lifeguard" else ""}


func _spawn(role: String, pos: Vector3, face: float, anim: String) -> Node3D:
	var c := Character.new()
	add_child(c)
	c.setup({"id": "beach_%s_%d" % [role, npcs.size() + walkers.size()], "name": "", "pos": [0, 0], "anim": anim,
		"visible": true, "alive": true, "stage": "child" if role == "kid" else "adult"}, _look(role))
	c.set_show_name(false)
	c.global_position = pos
	c.rotation.y = face
	c.set_local_anim(anim)
	c.set_meta("beach_role", role)
	return c


func setup(b: Node3D, quality: int) -> void:
	beach = b
	rng.seed = 2707
	var sx: float = beach.shore_x
	var cnt: float = [0.5, 0.8, 1.0][clampi(quality, 0, 2)]
	# 排球场（beach.gd 已画好场地与网，中心 court_c，网沿 z 方向、两队在 x 两侧）
	court_c = beach.court_center
	for i in 4:
		var side := 0 if i < 2 else 1
		var home := _court_home(i)
		var c := _spawn("volley", home, PI / 2 if side == 0 else -PI / 2, "idle")
		players.append({"node": c, "home": home, "side": side, "target": home})
	_make_ball()
	_serve(0)
	# 晒太阳（躺椅 / 毛巾位置由 beach 提供）
	for spot in beach.lounge_spots:
		if rng.randf() < 0.75 * cnt:
			var c := _spawn("sunbather", spot["pos"] + Vector3(0, 0.25, 0), float(spot["face"]), "sleep")
			npcs.append({"node": c, "role": "sunbather", "home": spot["pos"], "face": float(spot["face"]), "t": rng.randf_range(10, 30)})
	# 堆沙堡的小孩
	for sc in beach.castle_spots:
		var c := _spawn("kid", sc + Vector3(-0.7, 0, 0.3), PI / 2, "work")
		npcs.append({"node": c, "role": "kid", "home": sc, "face": PI / 2, "t": rng.randf_range(4, 9)})
	# 救生员
	var lg: Vector3 = beach.lifeguard_seat
	var lgc := _spawn("lifeguard", lg, PI / 2, "sit")
	npcs.append({"node": lgc, "role": "lifeguard", "home": lg, "face": PI / 2, "t": 3.0})
	# 冰淇淋车排队
	var ic: Vector3 = beach.icecream_pos
	for i in int(3 * cnt) + 1:
		var c := _spawn("queue", ic + Vector3(-2.2 - i * 0.9, 0, 0.8), PI / 2, "queue" if i > 0 else "talk")
		npcs.append({"node": c, "role": "queue", "home": ic + Vector3(-2.2 - i * 0.9, 0, 0.8), "face": PI / 2, "t": rng.randf_range(8, 14)})
	# 沿水线散步 / 遛狗
	for i in int(6 * cnt) + 2:
		var z0 := rng.randf_range(-180, 60)
		var c := _spawn("walker", Vector3(sx - rng.randf_range(2, 6), 0.2, z0), 0.0, "stroll")
		walkers.append({"node": c, "z0": z0, "z1": z0 + rng.randf_range(60, 120), "x": c.global_position.x, "dir": 1.0,
			"speed": rng.randf_range(1.1, 1.6), "dog": _make_dog(c) if rng.randf() < 0.4 else null})
	# 冲浪者（在离岸 20~35 米的浪上）
	for i in int(3 * cnt) + 1:
		var c := _spawn("surfer", Vector3(sx + 25, 0.5, rng.randf_range(-120, 120)), 0.0, "idle")
		var board := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.55, 0.07, 2.1)
		board.mesh = bm
		var mm := StandardMaterial3D.new()
		mm.albedo_color = [ArtStyle.sw("coral"), ArtStyle.sw("cyan"), ArtStyle.sw("yellow")][i % 3]
		board.material_override = mm
		add_child(board)
		surfers.append({"node": c, "board": board, "x0": sx + rng.randf_range(20, 34), "z": c.global_position.z, "dir": 1.0 if i % 2 == 0 else -1.0,
			"t": rng.randf() * 10.0, "state": "ride"})


func _make_dog(owner: Node3D) -> Node3D:
	var d := Node3D.new()
	add_child(d)
	var col: Color = [ArtStyle.sw("cocoa"), ArtStyle.sw("sand"), ArtStyle.sw("ink")][rng.randi() % 3]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	for part in [[Vector3(0.28, 0.25, 0.6), Vector3(0, 0.35, 0)], [Vector3(0.22, 0.22, 0.26), Vector3(0, 0.55, 0.36)],
			[Vector3(0.06, 0.06, 0.25), Vector3(0, 0.5, -0.38)]]:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = part[0]
		mi.mesh = b
		mi.material_override = m
		mi.position = part[1]
		d.add_child(mi)
	for sx in [-0.1, 0.1]:
		for sz in [-0.22, 0.22]:
			var leg := MeshInstance3D.new()
			var lb := BoxMesh.new()
			lb.size = Vector3(0.07, 0.25, 0.07)
			leg.mesh = lb
			leg.material_override = m
			leg.position = Vector3(sx, 0.12, sz)
			leg.name = "Leg"
			d.add_child(leg)
	d.set_meta("owner", owner)
	return d


# ================================================================ 排球 ====
func _court_home(i: int) -> Vector3:
	var side := -1.0 if i < 2 else 1.0
	var lane := -2.2 if i % 2 == 0 else 2.2
	return court_c + Vector3(side * 3.6, 0.2, lane)


func _make_ball() -> void:
	ball = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.12
	s.height = 0.24
	ball.mesh = s
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw("yellow")
	m.roughness = 0.5
	ball.material_override = m
	add_child(ball)
	_score_lbl = Label3D.new()
	_score_lbl.font_size = 72
	_score_lbl.pixel_size = 0.012
	_score_lbl.outline_size = 12
	_score_lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_score_lbl.position = court_c + Vector3(0, 3.6, 0)
	add_child(_score_lbl)
	_update_score()


func _update_score() -> void:
	_score_lbl.text = "🏐 %d : %d" % [_score[0], _score[1]]


func _serve(side: int) -> void:
	_hitter = side * 2
	var p: Dictionary = players[_hitter]
	var from: Vector3 = (p["node"] as Node3D).global_position + Vector3(0, 2.0, 0)
	_hit_to(from, 1 - side, 5.0, 1.5)
	_rally = 0


## 把球打到对面：落点随机（有一定概率出界 / 下网 → 丢分），更新接球人跑位
func _hit_to(from: Vector3, to_side: int, h: float, dur: float) -> void:
	_ball_from = from
	var sgn := -1.0 if to_side == 0 else 1.0
	var land := court_c + Vector3(sgn * rng.randf_range(1.2, 5.4), 0.12, rng.randf_range(-3.6, 3.6))
	# 出界（8%）
	if rng.randf() < 0.08:
		land = court_c + Vector3(sgn * rng.randf_range(6.5, 8.0), 0.12, rng.randf_range(-5.0, 5.0))
	_ball_to = land
	_ball_t = 0.0
	_ball_dur = dur
	_ball_h = h
	# 接球方：离落点最近的队员跑过去
	var best := -1
	var bd := INF
	for i in players.size():
		if int(players[i]["side"]) != to_side:
			continue
		var d := (players[i]["node"] as Node3D).global_position.distance_to(land)
		if d < bd:
			bd = d
			best = i
	for i in players.size():
		players[i]["target"] = Vector3(land.x, 0.2, land.z) if i == best else players[i]["home"]
	_hitter = best


func _tick_volley(delta: float) -> void:
	if ball == null or _paused:
		return
	_ball_t += delta
	var k := clampf(_ball_t / _ball_dur, 0.0, 1.0)
	var p := _ball_from.lerp(_ball_to, k)
	p.y = lerpf(_ball_from.y, _ball_to.y, k) + sin(k * PI) * _ball_h
	ball.global_position = p
	ball.rotate_x(delta * 8.0)
	# 队员跑位 + 朝向球
	for i in players.size():
		var pl: Dictionary = players[i]
		if player_in_game and i == _player_slot():
			continue
		var n: Node3D = pl["node"]
		var tgt: Vector3 = pl["target"]
		var d := tgt - n.global_position
		d.y = 0
		if d.length() > 0.3:
			n.global_position += d.normalized() * minf(d.length(), 4.5 * delta)
			n.set_local_anim("jog")
		else:
			n.set_local_anim("idle" if k < 0.75 or i != _hitter else "cheer")
		var to_ball := ball.global_position - n.global_position
		n.rotation.y = lerp_angle(n.rotation.y, atan2(to_ball.x, to_ball.z), clampf(delta * 6.0, 0, 1))
	if k < 1.0:
		return
	# 落点：接球人是否到位（1.3 米内）→ 回击；否则得分
	var in_court := absf(_ball_to.x - court_c.x) <= 6.0 and absf(_ball_to.z - court_c.z) <= 4.0
	var recv := _hitter
	var got := false
	if recv >= 0:
		var rn: Node3D = players[recv]["node"]
		got = rn.global_position.distance_to(Vector3(_ball_to.x, rn.global_position.y, _ball_to.z)) < 1.3 and rng.randf() < 0.88
		if player_in_game and recv == _player_slot():
			got = false   # 玩家需要自己按 E 击球（见 player_hit）
	if got and in_court:
		_rally += 1
		var side := int(players[recv]["side"])
		var spike := _rally > 2 and rng.randf() < 0.3
		_hit_to(_ball_to + Vector3(0, 1.8, 0), 1 - side, 2.0 if spike else rng.randf_range(3.5, 5.5), 0.7 if spike else rng.randf_range(1.1, 1.5))
		beach.call("sfx_at", "hit" if spike else "switch", _ball_to, 0.5)
		(players[recv]["node"] as Node3D).set_local_anim("cheer" if spike else "work")
	else:
		# 得分：出界 → 击球方失分；界内落地 → 击球方得分
		var land_side := 0 if _ball_to.x < court_c.x else 1
		var winner := (1 - land_side) if in_court else land_side
		_score[winner] += 1
		if _score[winner] >= 15:
			_score = [0, 0]
		_update_score()
		for i in players.size():
			(players[i]["node"] as Node3D).set_local_anim("cheer" if int(players[i]["side"]) == winner else "idle")
		_ball_to.y = 0.12
		_ball_from = _ball_to
		_paused = true      # 停 1.6 秒再发球
		get_tree().create_timer(1.6).timeout.connect(func():
			_paused = false
			_serve(winner))


func _player_slot() -> int:
	return 1 if _player_side == 0 else 3


## 玩家加入 / 离开排球（替换一个 NPC 队员）
func toggle_player(pl: Node3D) -> void:
	player_in_game = not player_in_game
	var slot := _player_slot()
	(players[slot]["node"] as Node3D).visible = not player_in_game
	if player_in_game:
		State.toast.emit("🏐 你加入了排球赛：球飞来时靠近落点按 E 击球", "ok")


## 玩家按 E 击球（球在 2.2 米内、正在飞向本方）
func player_hit(pl: Node3D) -> bool:
	if not player_in_game or ball == null:
		return false
	if ball.global_position.distance_to(pl.global_position + Vector3(0, 1.2, 0)) > 2.4:
		return false
	var spike := ball.global_position.y > pl.global_position.y + 2.0
	_rally += 1
	_hit_to(ball.global_position, 1 - _player_side, 2.0 if spike else 4.5, 0.75 if spike else 1.3)
	beach.call("sfx_at", "hit", pl.global_position, 0.6)
	if pl.get("avatar"):
		pl.avatar.set_local_anim("cheer")
	Juice.float_text(pl.global_position + Vector3(0, 2.4, 0), "扣杀！" if spike else "好球！", ArtStyle.sw("gold"), 40)
	return true


# ================================================================ 其他人 ====
func _tick_npcs(delta: float) -> void:
	for n in npcs:
		var c: Node3D = n["node"]
		n["t"] = float(n["t"]) - delta
		match str(n["role"]):
			"sunbather":
				if float(n["t"]) <= 0.0:
					var sitting := str(c.get("_anim")) == "sit"
					c.set_local_anim("sleep" if sitting else ("sit" if rng.randf() < 0.6 else "drink"))
					n["t"] = rng.randf_range(12, 30) if sitting else rng.randf_range(4, 8)
			"kid":
				if float(n["t"]) <= 0.0:
					c.set_local_anim(["work", "work", "cheer", "sit"][rng.randi() % 4])
					n["t"] = rng.randf_range(3, 7)
					beach.call("grow_castle", n["home"], 0.08)
			"lifeguard":
				c.rotation.y = float(n["face"]) + sin(Time.get_ticks_msec() / 1000.0 * 0.4) * 0.7
			"queue":
				if float(n["t"]) <= 0.0:
					c.set_local_anim(["queue", "idle", "talk", "drink"][rng.randi() % 4])
					n["t"] = rng.randf_range(5, 12)


func _tick_walkers(delta: float) -> void:
	for w in walkers:
		var c: Node3D = w["node"]
		var p := c.global_position
		p.z += float(w["dir"]) * float(w["speed"]) * delta
		if p.z > float(w["z1"]) or p.z < float(w["z0"]):
			w["dir"] = -float(w["dir"])
		p.y = 0.2
		c.global_position = p
		c.rotation.y = 0.0 if float(w["dir"]) > 0 else PI
		var dog = w.get("dog")
		if dog != null and is_instance_valid(dog):
			var dn := dog as Node3D
			var t := Time.get_ticks_msec() / 1000.0
			var want := p + Vector3(1.2 + sin(t * 0.7) * 0.8, -0.2, float(w["dir"]) * (1.5 + sin(t * 1.3)))
			dn.global_position = dn.global_position.lerp(want, clampf(delta * 3.0, 0, 1))
			dn.rotation.y = c.rotation.y
			for leg in dn.get_children():
				if leg.name.begins_with("Leg"):
					(leg as Node3D).rotation.x = sin(t * 14.0 + leg.position.z * 10.0) * 0.5


func _tick_surfers(delta: float) -> void:
	for s in surfers:
		var c: Node3D = s["node"]
		var b: MeshInstance3D = s["board"]
		s["t"] = float(s["t"]) + delta
		var z: float = s["z"]
		var x: float = s["x0"]
		match str(s["state"]):
			"ride":
				z += float(s["dir"]) * 5.5 * delta
				x = float(s["x0"]) + sin(float(s["t"]) * 0.6) * 4.0
				if absf(z) > 150.0:
					s["dir"] = -float(s["dir"])
				if rng.randf() < delta * 0.05:
					s["state"] = "fall"
					s["t"] = 0.0
					beach.call("splash", Vector3(x, 0.2, z), 0.8)
			"fall":
				if float(s["t"]) > 3.0:
					s["state"] = "ride"
		s["z"] = z
		var wh: float = beach.call("wave_height", x, z)
		b.global_position = Vector3(x, wh + 0.08, z)
		b.rotation = Vector3(0, 0.0 if float(s["dir"]) > 0 else PI, sin(float(s["t"]) * 1.7) * 0.12)
		if str(s["state"]) == "ride":
			c.global_position = b.global_position + Vector3(0, 0.05, 0)
			c.rotation.y = b.rotation.y + PI / 2       # 侧身站在板上
			c.set_local_anim("idle")
		else:
			c.global_position = b.global_position + Vector3(0.6, -0.9, 0)
			c.set_local_anim("jog")


# ================================================================ 每帧 ====
func tick(delta: float, hour: float, raining: bool) -> void:
	# 人流：白天全开、傍晚减半、夜里 / 雨天只剩散步的人
	var want := 0.0 if raining else (1.0 if hour >= 8.0 and hour < 18.0 else (0.5 if hour >= 6.5 and hour < 20.0 else 0.0))
	_crowd = move_toward(_crowd, want, delta * 0.2)
	var show := _crowd > 0.25
	for pl in players:
		(pl["node"] as Node3D).visible = show and not (player_in_game and pl == players[_player_slot()])
	if ball:
		ball.visible = show
		_score_lbl.visible = show
	for n in npcs:
		(n["node"] as Node3D).visible = show or (str(n["role"]) == "lifeguard" and _crowd > 0.1)
	for s in surfers:
		(s["node"] as Node3D).visible = show
		(s["board"] as Node3D).visible = show
	for w in walkers:
		(w["node"] as Node3D).visible = not raining
	if show:
		_tick_volley(delta)
		_tick_npcs(delta)
		_tick_surfers(delta)
	_tick_walkers(delta)
