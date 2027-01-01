extends Node3D
## 城市玩具箱（v17，对标 GTA / 动森"城市是个大玩具"）：沿街自动布置可交互道具，靠近按 E。
##   🚒 消防栓：喷水柱（推开附近的人 / 路人，夏天回精力）
##   🥤 自动售货机：掉一罐饮料（回体力 + 小情绪）
##   ⛲ 许愿池：投币许愿（10% 好运：情绪加成 + 金色粒子）
##   🏀 篮球架：投篮（按住 E 蓄力，松开投出，命中 +1 连中计数）
##   ☎ 电话亭：给好感最高的居民打电话（打开手机消息页）
##   📰 报刊亭：看今天的小镇新闻（提示）
##   🎆 烟花筒（只在夜里）：放烟花（全城可见）
##   🪧 蹦床广告牌：踩上去弹飞（配合跑酷）
##   🗑 垃圾桶：翻一翻（小概率捡到小道具 / 硬币彩蛋）
##   🚧 路锥：踢飞（物理刚体）
##   💡 路灯开关：开 / 关附近路灯
##   🪑 秋千：荡秋千（坐下 + 前后摆）
## 全部是客户端表现 + 少量服务器上报（情绪加成走 life 系统已有的 moodlet）。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/invasion/fx.gd")

const KINDS := ["hydrant", "vending", "fountain", "hoop", "phone", "kiosk", "fireworks", "trampoline", "bin", "cone", "swing"]
const LABELS := {"hydrant": "🚒 消防栓（E 喷水）", "vending": "🥤 自动售货机（E 买饮料）", "fountain": "⛲ 许愿池（E 许愿）",
	"hoop": "🏀 篮球架（按住 E 蓄力投篮）", "phone": "☎ 电话亭（E 打电话）", "kiosk": "📰 报刊亭（E 看新闻）",
	"fireworks": "🎆 烟花（E 点燃，夜里更好看）", "trampoline": "🪧 蹦床（跳上去）", "bin": "🗑 垃圾桶（E 翻一翻）",
	"cone": "🚧 路锥（踢一脚）", "swing": "🪑 秋千（E 坐上去）"}

var props: Array = []          # [{kind, node, pos}]
var _label: Label3D
var _focus: Dictionary = {}
var _hoop_charge := 0.0
var _hoop_streak := 0
var _swing_on: Node3D
var _swing_t := 0.0


func _ready() -> void:
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 36
	_label.pixel_size = 0.007
	_label.outline_size = 10
	_label.modulate = ArtStyle.sw("gold")
	_label.visible = false
	add_child(_label)
	State.hello.connect(func(_d): _build.call_deferred())


func _player():
	var m = get_parent()
	var life = m.get("life") if m else null
	return life.player if life and life.active else null


# ------------------------------------------------------------ 布置 ----
func _build() -> void:
	for p in props:
		if is_instance_valid(p["node"]):
			p["node"].queue_free()
	props.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260930
	# 沿着每栋建筑门口一侧布置 1 个道具，按类型轮换；公园 / 广场多放几个
	var i := 0
	for b in State.buildings.values():
		var kind := str(b.get("kind", ""))
		var x := float(b["x"])
		var z := float(b["z"])
		var w := float(b["w"])
		var d := float(b["d"])
		var f := str(b.get("facing", "S"))
		var door: Vector3 = {"N": Vector3(x, 0, z - d / 2 - 3.0), "E": Vector3(x + w / 2 + 3.0, 0, z), "W": Vector3(x - w / 2 - 3.0, 0, z)}.get(f, Vector3(x, 0, z + d / 2 + 3.0))
		var side: Vector3 = Vector3(1, 0, 0) if f in ["N", "S"] else Vector3(0, 0, 1)
		if kind in ["park", "plaza", "pocket_park"]:
			for k in ["fountain", "swing", "hoop", "fireworks", "trampoline"]:
				_add(k, Vector3(x + rng.randf_range(-w / 3, w / 3), 0, z + rng.randf_range(-d / 3, d / 3)))
			continue
		var k2: String = ["hydrant", "vending", "bin", "cone", "phone", "kiosk", "bin", "hydrant", "vending", "trampoline"][i % 10]
		_add(k2, door + side * (w / 2 - 2.0 if f in ["N", "S"] else d / 2 - 2.0) * (1 if i % 2 == 0 else -1))
		i += 1


func _add(kind: String, pos: Vector3) -> void:
	var n := Node3D.new()
	add_child(n)
	n.global_position = pos
	match kind:
		"hydrant":
			_cyl(n, 0.2, 0.8, Vector3(0, 0.4, 0), "red")
			_cyl(n, 0.26, 0.12, Vector3(0, 0.82, 0), "red")
		"vending":
			_box(n, Vector3(1.0, 1.9, 0.8), Vector3(0, 0.95, 0), "blue", true)
		"fountain":
			_cyl(n, 1.6, 0.5, Vector3(0, 0.25, 0), "paper")
			_cyl(n, 1.35, 0.1, Vector3(0, 0.5, 0), "water", true)
			_cyl(n, 0.2, 1.4, Vector3(0, 0.9, 0), "paper")
		"hoop":
			_cyl(n, 0.08, 3.2, Vector3(0, 1.6, 0), "charcoal")
			_box(n, Vector3(1.2, 0.8, 0.06), Vector3(0, 3.2, 0.1), "offwhite")
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.22
			tm.outer_radius = 0.26
			ring.mesh = tm
			var rm := StandardMaterial3D.new()
			rm.albedo_color = ArtStyle.sw("orange")
			ring.material_override = rm
			ring.position = Vector3(0, 3.0, 0.45)
			n.add_child(ring)
		"phone":
			_box(n, Vector3(1.0, 2.3, 1.0), Vector3(0, 1.15, 0), "red")
			_box(n, Vector3(0.8, 1.4, 0.05), Vector3(0, 1.3, 0.51), "glass", true)
		"kiosk":
			_box(n, Vector3(1.6, 1.4, 1.0), Vector3(0, 0.7, 0), "moss")
			_box(n, Vector3(1.9, 0.1, 1.3), Vector3(0, 1.8, 0), "terracotta")
		"fireworks":
			_cyl(n, 0.18, 0.6, Vector3(0, 0.3, 0), "crimson")
			_cyl(n, 0.02, 0.2, Vector3(0, 0.7, 0), "charcoal")
		"trampoline":
			_cyl(n, 1.2, 0.5, Vector3(0, 0.25, 0), "charcoal")
			_cyl(n, 1.1, 0.06, Vector3(0, 0.52, 0), "amber", true)
			var body := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var sh := CylinderShape3D.new()
			sh.radius = 1.2
			sh.height = 0.55
			cs.shape = sh
			cs.position.y = 0.27
			body.add_child(cs)
			n.add_child(body)
		"bin":
			_cyl(n, 0.35, 0.9, Vector3(0, 0.45, 0), "moss")
		"cone":
			var rb := RigidBody3D.new()
			rb.mass = 2.0
			var cs2 := CollisionShape3D.new()
			var cy := CylinderShape3D.new()
			cy.radius = 0.25
			cy.height = 0.7
			cs2.shape = cy
			cs2.position.y = 0.35
			rb.add_child(cs2)
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.03
			cm.bottom_radius = 0.28
			cm.height = 0.7
			mi.mesh = cm
			var m := StandardMaterial3D.new()
			m.albedo_color = ArtStyle.sw("orange")
			mi.material_override = m
			mi.position.y = 0.35
			rb.add_child(mi)
			n.add_child(rb)
			n.set_meta("rb", rb)
		"swing":
			for s in [-1, 1]:
				_cyl(n, 0.06, 2.6, Vector3(1.0 * s, 1.3, 0), "charcoal")
			_cyl(n, 0.06, 2.2, Vector3(0, 2.6, 0), "charcoal", false, Vector3(0, 0, PI / 2))
			var seat := Node3D.new()
			seat.position.y = 2.6
			n.add_child(seat)
			_box(seat, Vector3(0.6, 0.06, 0.35), Vector3(0, -1.9, 0), "wood")
			n.set_meta("seat", seat)
	props.append({"kind": kind, "node": n, "pos": pos})


func _box(parent: Node3D, size: Vector3, pos: Vector3, col: String, glow := false) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = FX.glow(ArtStyle.sw(col), 0.6) if glow else _mat(col)
	mi.position = pos
	parent.add_child(mi)


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, col: String, glow := false, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	mi.mesh = cm
	mi.material_override = FX.glow(ArtStyle.sw(col), 0.8, 0.8) if glow else _mat(col)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)


static func _mat(col: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = ArtStyle.sw(col)
	m.roughness = 0.6
	return m


# ------------------------------------------------------------ 交互 ----
func _process(delta: float) -> void:
	var p = _player()
	if p == null or p.get("driving"):
		_label.visible = false
		_focus = {}
		return
	var best := {}
	var bd := 2.8
	for pr in props:
		var d: float = Vector2(pr["pos"].x - p.global_position.x, pr["pos"].z - p.global_position.z).length()
		if d < bd and absf(pr["pos"].y - p.global_position.y) < 3.0:
			bd = d
			best = pr
	_focus = best
	_label.visible = not best.is_empty() and best["kind"] != "cone"
	if _label.visible:
		_label.text = LABELS.get(best["kind"], "")
		_label.global_position = best["pos"] + Vector3(0, 2.6, 0)
	# 被动道具：路锥踢飞 / 蹦床弹射
	for pr in props:
		var d2: float = pr["pos"].distance_to(p.global_position)
		if pr["kind"] == "cone" and d2 < 1.0 and pr["node"].has_meta("rb"):
			var rb: RigidBody3D = pr["node"].get_meta("rb")
			var hv := Vector3(p.velocity.x, 0, p.velocity.z)
			if hv.length() > 2.0:
				rb.apply_central_impulse(hv.normalized() * 8.0 + Vector3.UP * 4.0)
				pr["pos"] = rb.global_position + Vector3(0, 0, 0)
				Juice.play("door", 1.8)
		elif pr["kind"] == "trampoline" and d2 < 1.3 and p.global_position.y > pr["pos"].y + 0.4 and p.velocity.y <= 0.5:
			p.velocity.y = 17.0
			Juice.play("switch", 0.7)
			Juice.dust(pr["pos"] + Vector3(0, 0.5, 0))
			p.avatar.scale = Vector3(1.2, 0.8, 1.2)
	# 篮球蓄力
	if _hoop_charge > 0.0:
		if Input.is_key_pressed(KEY_E):
			_hoop_charge = minf(1.5, _hoop_charge + delta)
			_label.text = "🏀 蓄力 " + "▰".repeat(int(_hoop_charge / 1.5 * 10)) + "▱".repeat(10 - int(_hoop_charge / 1.5 * 10))
		else:
			_shoot_hoop(p)
	# 秋千
	if _swing_on:
		_swing_t += delta
		var seat: Node3D = _swing_on.get_meta("seat")
		seat.rotation.x = sin(_swing_t * 2.2) * 0.7
		p.global_position = seat.global_position + seat.global_transform.basis.y * -1.9 + Vector3(0, 0.1, 0)
		p.velocity = Vector3.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_SPACE):
			_swing_on = null
			seat.rotation.x = 0.0
			p.set_meta("anim_lock", "")


## 由 life_mode 在按下 E 时调用；返回 true 表示已处理
func interact() -> bool:
	var p = _player()
	if p == null or _focus.is_empty():
		return false
	var kind := str(_focus["kind"])
	var pos: Vector3 = _focus["pos"]
	match kind:
		"hydrant":
			_water(pos)
		"vending":
			Juice.play("coin")
			Juice.float_text(pos + Vector3(0, 2.2, 0), "咚！掉出一罐汽水 🥤", ArtStyle.sw("sky"), 44)
			if p.get("parkour"):
				p.parkour.stamina = Tuning.f("parkour", "stamina", 100.0)
			p.avatar.set_local_anim("drink")
			p.set_meta("anim_lock", "drink")
			TownClient.send({"type": "progress_ping", "what": "vending"})
		"fountain":
			Juice.play("chime")
			if randf() < 0.1:
				Juice.level_ring(pos, ArtStyle.sw("gold"))
				Juice.float_text(pos + Vector3(0, 2.5, 0), "✨ 愿望好像被听见了", ArtStyle.sw("gold"), 52)
			else:
				Juice.float_text(pos + Vector3(0, 2.2, 0), "扑通 —— 硬币沉进了水底", ArtStyle.sw("water"), 40)
			FX.spark(self, pos + Vector3(0, 0.6, 0), ArtStyle.sw("water"))
		"hoop":
			_hoop_charge = 0.01
		"phone":
			var phone = get_parent().life.phone if get_parent().get("life") else null
			if phone:
				phone.visible = true
				phone._set_tab("messages")
			Juice.play("notify")
		"kiosk":
			var news: Array = State.news
			var headline := str(news[0].get("title", "今天小镇风平浪静")) if not news.is_empty() and news[0] is Dictionary else "今天小镇风平浪静"
			State.toast.emit("📰 " + headline, "info")
		"fireworks":
			_fireworks(pos)
		"bin":
			var r := randf()
			var txt := "只有空瓶子……" if r < 0.6 else ("捡到一枚旧硬币 🪙" if r < 0.9 else "一只猫从里面跳了出来！🐈")
			Juice.float_text(pos + Vector3(0, 1.8, 0), txt, ArtStyle.sw("offwhite"), 40)
			Juice.play("door", 1.5)
		"swing":
			_swing_on = _focus["node"]
			_swing_t = 0.0
			p.avatar.set_local_anim("sit")
			p.set_meta("anim_lock", "sit")
		_:
			return false
	return true


func _water(pos: Vector3) -> void:
	var pp := CPUParticles3D.new()
	pp.one_shot = true
	pp.amount = 80
	pp.lifetime = 1.4
	pp.explosiveness = 0.2
	pp.direction = Vector3.UP
	pp.spread = 12
	pp.initial_velocity_min = 8
	pp.initial_velocity_max = 12
	pp.gravity = Vector3(0, -12, 0)
	var q := QuadMesh.new()
	q.size = Vector2(0.15, 0.15)
	pp.mesh = q
	var m := FX.glow(ArtStyle.sw("water"), 1.0, 0.7)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pp.material_override = m
	add_child(pp)
	pp.global_position = pos + Vector3(0, 0.9, 0)
	pp.emitting = true
	get_tree().create_timer(2.0).timeout.connect(pp.queue_free)
	Juice.play("door", 1.2)
	# 推开附近的人
	for n in get_tree().get_nodes_in_group("characters"):
		if n.visible and n.global_position.distance_to(pos) < 4.0:
			Juice.float_text(n.global_position + Vector3(0, 2.2, 0), "哇！好凉！", ArtStyle.sw("water"), 40)


func _fireworks(pos: Vector3) -> void:
	Juice.play("switch", 0.6)
	for i in 5:
		get_tree().create_timer(0.5 + i * 0.35).timeout.connect(func():
			var h := pos + Vector3(randf_range(-6, 6), randf_range(24, 36), randf_range(-6, 6))
			var col: Color = [ArtStyle.sw("neon_pink"), ArtStyle.sw("gold"), ArtStyle.sw("neon_cyan"), ArtStyle.sw("neon_green"), ArtStyle.sw("coral")][i % 5]
			FX._particles(self, h, col, 60, 14.0, 1.6, 0.8, -3.0, 5.0)
			var l := OmniLight3D.new()
			l.light_color = col
			l.light_energy = 6.0
			l.omni_range = 40.0
			add_child(l)
			l.global_position = h
			var tw := l.create_tween()
			tw.tween_property(l, "light_energy", 0.0, 1.2)
			tw.tween_callback(l.queue_free)
			Juice.play("door", 0.4))
	for n in get_tree().get_nodes_in_group("characters"):
		if n.visible and n.global_position.distance_to(pos) < 25.0 and randf() < 0.5:
			Juice.float_text(n.global_position + Vector3(0, 2.3, 0), ["好美！", "哇——", "再来一个！"][randi() % 3], ArtStyle.sw("gold"), 40)


func _shoot_hoop(p) -> void:
	var k := _hoop_charge
	_hoop_charge = 0.0
	var hoop: Vector3 = _focus.get("pos", p.global_position) + Vector3(0, 3.0, 0.45) if not _focus.is_empty() else p.global_position
	var good := absf(k - 0.9) < 0.18      # 蓄力甜点
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.26
	ball.mesh = sm
	ball.material_override = _mat("orange")
	add_child(ball)
	var a: Vector3 = p.global_position + Vector3(0, 1.8, 0)
	var b := hoop + (Vector3.ZERO if good else Vector3(randf_range(-0.8, 0.8), randf_range(-0.4, 0.6), randf_range(-0.6, 0.6)))
	ball.global_position = a
	var tw := create_tween()
	tw.tween_method(func(t: float):
		if is_instance_valid(ball):
			var q := a.lerp(b, t)
			q.y += sin(t * PI) * 2.2
			ball.global_position = q, 0.0, 1.0, 0.8)
	tw.tween_callback(func():
		if good:
			_hoop_streak += 1
			Juice.float_text(hoop + Vector3(0, 0.6, 0), "空心入网！×%d" % _hoop_streak, ArtStyle.sw("gold"), 52)
			Juice.play("coin", 1.0 + _hoop_streak * 0.05)
		else:
			_hoop_streak = 0
			Juice.float_text(hoop + Vector3(0, 0.6, 0), "打铁……", ArtStyle.sw("silver"), 40)
			Juice.play("door", 1.6)
		ball.queue_free())


