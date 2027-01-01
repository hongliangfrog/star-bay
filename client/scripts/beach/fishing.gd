extends Node3D
## v28 钓鱼：码头尽头（E）或游艇上（F）抛竿。
##   流程：cast（浮漂飞出）→ wait（随机 4~14 秒，偶尔假咬）→ bite（浮漂下沉 + ❗，1.2 秒内按 E 起竿，否则跑鱼）
##        → reel（张力小游戏：按住 E 收线，张力上升；松开张力下降；鱼会周期性挣扎猛拉。张力 > 1 断线，进度到 1 钓上）
##   鱼种按地点（码头 / 近海 / 远海）+ 时段 + 稀有度抽取；钓上后头顶展示 + 图鉴登记。不涉及金钱（经济守恒）。

const ArtStyle := preload("res://scripts/core/art_style.gd")

# id, 名字, 稀有度(1~5), 地点(dock/near/far/any), 时段(day/night/any), 重量区间(kg)
const FISH := [
	["sardine", "沙丁鱼", 1, "any", "any", [0.1, 0.3]],
	["mackerel", "鲭鱼", 1, "dock", "any", [0.3, 1.2]],
	["seabass", "海鲈鱼", 2, "dock", "any", [1.0, 4.0]],
	["flounder", "比目鱼", 2, "near", "day", [0.5, 2.5]],
	["squid", "鱿鱼", 2, "any", "night", [0.3, 1.5]],
	["snapper", "红鲷鱼", 3, "near", "any", [1.5, 6.0]],
	["pufferfish", "河豚", 3, "near", "any", [0.4, 1.8]],
	["octopus", "章鱼", 3, "dock", "night", [1.0, 5.0]],
	["mahimahi", "鬼头刀", 4, "far", "day", [5.0, 15.0]],
	["tuna", "金枪鱼", 4, "far", "any", [20.0, 80.0]],
	["swordfish", "旗鱼", 5, "far", "day", [40.0, 120.0]],
	["star_bream", "星湾金鲷（传说）", 5, "any", "night", [3.0, 9.0]],
]
const RARE_COL := {1: "silver", 2: "mint", 3: "sky", 4: "purple", 5: "gold"}

var beach: Node3D
var active := false
var state := ""                  # cast / wait / bite / reel
var _t := 0.0
var _bobber: Node3D
var _line: MeshInstance3D
var _rod_tip := Vector3.ZERO
var _spot := Vector3.ZERO
var _fish: Array = []
var _tension := 0.0
var _progress := 0.0
var _struggle := 0.0
var _ui: Label3D
var _bar: Label3D
var rng := RandomNumberGenerator.new()
var catches := 0


func setup(b: Node3D, _q: int) -> void:
	beach = b
	rng.randomize()
	_bobber = Node3D.new()
	add_child(_bobber)
	var red := StandardMaterial3D.new()
	red.albedo_color = ArtStyle.sw("signal_red")
	var wh := StandardMaterial3D.new()
	wh.albedo_color = ArtStyle.sw("white")
	for i in 2:
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.09
		sm.height = 0.18
		sm.is_hemisphere = true
		s.mesh = sm
		s.material_override = red if i == 0 else wh
		s.rotation.x = 0.0 if i == 0 else PI
		_bobber.add_child(s)
	_bobber.visible = false
	_line = MeshInstance3D.new()
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(1, 1, 1, 0.7)
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line.material_override = lm
	_line.mesh = ImmediateMesh.new()
	_line.top_level = true
	add_child(_line)
	_ui = Label3D.new()
	_ui.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_ui.no_depth_test = true
	_ui.font_size = 48
	_ui.pixel_size = 0.008
	_ui.outline_size = 12
	_ui.visible = false
	add_child(_ui)
	_bar = Label3D.new()
	_bar.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bar.no_depth_test = true
	_bar.font_size = 40
	_bar.pixel_size = 0.007
	_bar.outline_size = 10
	_bar.visible = false
	add_child(_bar)


func _where() -> String:
	if beach.driving_yacht():
		var x: float = beach.yacht.global_position.x - float(beach.shore_x)
		return "far" if x > 180.0 else "near"
	return "dock"


func _origin() -> Vector3:
	if beach.driving_yacht():
		return (beach.yacht as Node3D).global_position + Vector3(0, 2.2, 0)
	var p: Vector3 = beach.player_position()
	return p + Vector3(0, 1.8, 0) if p != Vector3.INF else Vector3.INF


## F / 钓鱼点 E：开始 / 收起
func toggle() -> bool:
	if active:
		_stop("收起了鱼竿")
		return true
	var o := _origin()
	if o == Vector3.INF:
		return false
	# 码头：必须在码头尽头附近；游艇：船速要慢
	if not beach.driving_yacht():
		if o.distance_to(beach.dock_end + Vector3(0, 1.8, 0)) > 6.0:
			State.toast.emit("🎣 去码头尽头或者开船出海才能钓鱼", "info")
			return true
	elif absf(float(beach.yacht.speed)) > 2.0:
		State.toast.emit("🎣 先把船停稳再抛竿（松开油门）", "info")
		return true
	active = true
	state = "cast"
	_t = 0.0
	_rod_tip = o
	var fwd := Vector3(1, 0, 0)
	if beach.driving_yacht():
		var h: float = beach.yacht.heading
		fwd = Vector3(sin(h + PI / 2), 0, cos(h + PI / 2))    # 从右舷抛
	_spot = o + fwd * rng.randf_range(8.0, 13.0)
	_spot.y = 0.0
	_bobber.visible = true
	beach.sfx_at("switch", o, 0.7)
	_say("🎣 抛竿……", "sky")
	return true


func _stop(msg := "") -> void:
	active = false
	state = ""
	_bobber.visible = false
	(_line.mesh as ImmediateMesh).clear_surfaces()
	_ui.visible = false
	_bar.visible = false
	if msg != "":
		State.toast.emit(msg, "info")


## E：起竿 / 收线由 _process 读按键状态；这里只处理"跑鱼后 E 重新抛"
func interact() -> bool:
	if not active:
		return false
	if state == "bite":
		_start_reel()
		return true
	if state in ["wait", "cast"]:
		# 过早起竿：空竿
		_say("💨 空竿……鱼还没咬呢", "silver")
		state = "cast"
		_t = 0.0
		return true
	return state == "reel"     # 收线阶段 E 由按住检测处理


func _pick_fish() -> Array:
	var where := _where()
	var night: bool = State.hour_f() >= 19.0 or State.hour_f() < 5.0
	var pool: Array = []
	var weights: Array = []
	for f in FISH:
		var loc := str(f[3])
		var tm := str(f[4])
		if loc != "any" and loc != where:
			continue
		if (tm == "day" and night) or (tm == "night" and not night):
			continue
		pool.append(f)
		weights.append([0.0, 40.0, 22.0, 10.0, 3.5, 0.8][int(f[2])] * (1.6 if where == "far" and int(f[2]) >= 4 else 1.0))
	var total := 0.0
	for w in weights:
		total += float(w)
	var r := rng.randf() * total
	for i in pool.size():
		r -= float(weights[i])
		if r <= 0.0:
			return pool[i]
	return FISH[0]


func _start_reel() -> void:
	state = "reel"
	_fish = _pick_fish()
	_tension = 0.3
	_progress = 0.0
	_struggle = 0.0
	_bar.visible = true
	_say("❗ 上钩了！按住 E 收线，别让线绷断", "gold")
	beach.sfx_at("hit", _spot, 0.6)


func _say(t: String, col: String) -> void:
	_ui.text = t
	_ui.modulate = ArtStyle.sw(col)
	_ui.visible = true
	_ui.global_position = _rod_tip + Vector3(0, 1.0, 0)


func tick(delta: float, _night: float) -> void:
	if not active:
		return
	var o := _origin()
	if o == Vector3.INF:
		_stop()
		return
	_rod_tip = o
	# 游艇开动 → 自动收竿
	if beach.driving_yacht() and absf(float(beach.yacht.speed)) > 3.0:
		_stop("船动了，鱼竿收起来了")
		return
	_t += delta
	var wave: float = beach.wave_height(_spot.x, _spot.z)
	var bob := _spot + Vector3(0, wave + 0.05, 0)
	match state:
		"cast":
			# 抛物线飞出
			var k := clampf(_t / 0.7, 0, 1)
			bob = _rod_tip.lerp(_spot, k) + Vector3(0, sin(k * PI) * 3.0, 0)
			if k >= 1.0:
				state = "wait"
				_t = 0.0
				beach.splash(_spot, 0.3)
				_ui.visible = false
				set_meta("wait_for", rng.randf_range(4.0, 14.0))
		"wait":
			bob.y += sin(_t * 2.0) * 0.03
			# 假咬：轻点两下
			if fmod(_t, 5.0) < 0.2 and rng.randf() < 0.3:
				bob.y -= 0.08
			if _t >= float(get_meta("wait_for", 8.0)):
				state = "bite"
				_t = 0.0
				beach.splash(_spot, 0.25)
				_say("❗ 咬钩了！按 E", "gold")
		"bite":
			bob.y -= 0.25 + sin(_t * 20.0) * 0.05
			if _t > 1.2:
				_say("🐟 鱼跑了……（再按 F / E 重新抛竿）", "silver")
				state = "cast"
				_t = -2.0          # 2 秒后自动重新抛
				_spot = _rod_tip + (_spot - _rod_tip).normalized() * rng.randf_range(8, 13)
				_spot.y = 0
		"reel":
			_tick_reel(delta)
			var pull := sin(_t * 9.0) * 0.4 * _struggle
			bob = _spot.lerp(Vector3(_rod_tip.x, 0, _rod_tip.z), _progress * 0.85) + Vector3(pull, wave - 0.1, pull * 0.5)
	if state == "cast" and _t < 0.0:
		bob = _rod_tip
	_bobber.global_position = bob
	_draw_line(_rod_tip, bob)


func _tick_reel(delta: float) -> void:
	var rare := int(_fish[2])
	var holding := Input.is_key_pressed(KEY_E)
	# 挣扎：稀有鱼更频繁、更猛
	_struggle = maxf(0.0, _struggle - delta * 1.5)
	if rng.randf() < delta * (0.4 + rare * 0.25):
		_struggle = 1.0
		beach.splash(_bobber.global_position, 0.4)
	var pull_k := 0.25 + rare * 0.12
	if holding:
		_tension += (0.35 + _struggle * pull_k * 2.2) * delta
		_progress += (0.16 / (1.0 + rare * 0.35)) * delta * (0.3 if _struggle > 0.5 else 1.0)
	else:
		_tension -= 0.5 * delta
		_progress = maxf(0.0, _progress - 0.03 * delta)
	_tension = clampf(_tension, 0.0, 1.2)
	var n := int(_tension * 10.0)
	var bar := "张力 " + "█".repeat(clampi(n, 0, 10)) + "░".repeat(clampi(10 - n, 0, 10))
	var pn := int(_progress * 10.0)
	_bar.text = "%s\n进度 %s%s" % [bar, "▰".repeat(clampi(pn, 0, 10)), "▱".repeat(clampi(10 - pn, 0, 10))]
	_bar.modulate = ArtStyle.sw("coral") if _tension > 0.8 else ArtStyle.sw("white")
	_bar.global_position = _rod_tip + Vector3(0, 0.55, 0)
	if _tension >= 1.0:
		_say("💥 线断了！%s 跑掉了" % ("大家伙" if rare >= 4 else "鱼"), "coral")
		beach.sfx_at("hit", _rod_tip, 0.4)
		state = "cast"
		_t = -2.5
		_bar.visible = false
		return
	if _progress >= 1.0:
		_land()


func _land() -> void:
	var f: Array = _fish
	var w: Array = f[5]
	var kg := snappedf(rng.randf_range(float(w[0]), float(w[1])), 0.1)
	catches += 1
	var rare := int(f[2])
	var stars := "★".repeat(rare)
	_say("🐟 %s %.1f kg  %s" % [str(f[1]), kg, stars], str(RARE_COL.get(rare, "white")))
	Juice.float_text(_rod_tip + Vector3(0, 1.6, 0), "钓到 %s！" % str(f[1]), ArtStyle.sw(str(RARE_COL.get(rare, "white"))), 44 + rare * 4)
	if rare >= 4:
		Juice.sparkle(_rod_tip, ArtStyle.sw("gold"))
	beach.sfx_at("chime", _rod_tip, 0.8)
	beach.register_log("fish_" + str(f[0]), "🐟 " + str(f[1]), rare >= 4)
	TownClient.send({"type": "progress_ping", "what": "fish_" + str(f[0])})
	var p = beach.call("_player")
	if p and p.get("avatar"):
		p.avatar.set_local_anim("cheer")
	state = "cast"
	_t = -2.5
	_bar.visible = false


func _draw_line(a: Vector3, b: Vector3) -> void:
	var im := _line.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	# 下垂的钓线（张力越大越直）
	var sag := 0.8 * (1.0 - clampf(_tension, 0, 1)) if state == "reel" else 0.9
	for i in 13:
		var k := i / 12.0
		var p := a.lerp(b, k)
		p.y -= sin(k * PI) * sag
		im.surface_add_vertex(p)
	im.surface_end()
