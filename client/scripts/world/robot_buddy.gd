extends Node3D
## v31 机器人伙伴"小湾"：跟着玩家的伴学型悬浮机器人（2056 人机共生）。
##   X 召唤 / 收起 · 靠近 E 闲聊 · 情境台词（区域 / 天气 / 时段 / 地标 / 街头机器人）· 夜灯 · 表情屏 · 默契度等级（本地存档）
## 纯客户端表现，不上报服务器，不影响经济。

const PL := preload("res://scripts/interior/props_lib.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")
const SAVE := "user://buddy.json"

const FACES := {"happy": ["^_^", "neon_cyan"], "curious": ["o_o", "sky"], "sleepy": ["-_-", "lavender"], "surprised": ["O_O", "amber"],
	"love": ["♥‿♥", "pink"], "cool": ["▀_▀", "neon_green"]}
const LEVELS := [0.0, 300.0, 900.0, 2400.0, 6000.0]       # 累计召唤秒数 → 等级 1~5
const RING_COLORS := ["neon_pink", "neon_cyan", "neon_green", "gold", "lavender"]
const FACTS := [
	"星湾大桥全长 1.2 公里，合龙那天全镇放了三小时烟花。", "灯塔的光每 9 秒转一圈，老渔民靠它数时间。",
	"城堡是 1920 年代的仿古建筑，但地下室的石头是真的古董。", "珊瑚礁浮标区里住着一只脾气很差的章鱼。",
	"钟楼的钟慢了 3 分钟，镇长说'慢一点挺好'。", "海滨的冰淇淋车夏天每天卖出四百支海盐味。",
	"2044 年星湾迎来第一台家庭陪伴机器人，它现在在博物馆里退休。", "萤火虫只在干净的夜里出现，星湾的夜很干净。",
	"大学喷泉池底的硬币每年捐给海洋保护协会。", "美术馆那件《共生》雕塑，两只手之间正好一厘米。",
	"月亮每 29.5 天圆一次——今天的月相可以在夜空里看到。", "流星大约每 9 秒一颗……好吧，这是游戏里的规矩。",
	"四足巡检机器人亮黄灯的时候，是在请你让一让。", "城市展览馆的沙盘可以看到 1998 年的渔港。",
	"钓鱼时张力条变红就松手，否则线会断。", "据说篝火晚会上弹吉他的那位，年轻时是乐队主唱。",
	"座头鲸跃出海面的时候，整片海都会安静一秒。", "摩天轮最高点能同时看到城堡和灯塔。",
	"下雨后路面的水洼会倒映路灯，拍照很好看。", "我是伴学型机器人，我的工作是陪你——以及偶尔说冷笑话。",
]
const LINES := {
	"summon": ["我来啦！", "小湾上线～", "今天去哪儿玩？", "嘀——伙伴模式启动。"],
	"dismiss": ["我先回去充电啦。", "需要我的时候按 X～", "拜拜！"],
	"area_landmarks": ["这里是城市地标区！五座建筑都可以进去参观。", "城堡、博物馆、展览馆、大学、美术馆——一天逛不完哦。"],
	"area_beach": ["是海！闻到咸咸的海风了吗？", "码头那边可以开游艇、钓鱼。", "沙滩上有闪光的地方，可能埋着宝贝。"],
	"area_plaza": ["广场上总是很热闹。", "晚上这里有人跳广场舞。"],
	"area_park": ["公园空气真好。", "夏天晚上这里会有萤火虫。"],
	"rain": ["下雨了……我的外壳是防水的，你呢？", "快找个屋檐躲躲！", "雨天的路灯倒影最好看。"],
	"clear": ["放晴啦！", "太阳出来了，心情也亮了。"],
	"snow": ["下雪了！我第一次见雪……好吧，是第 37 次。", "小心路滑。"],
	"sunset": ["日落了，要不要去海边看？", "天边好红……"],
	"sunrise": ["早上好！新的一天。", "日出了，灯塔快熄灯了。"],
	"late": ["已经很晚了，要不要回家睡觉？", "深夜的星湾很安静。", "我的电量还行，你的精力呢？"],
	"robot": ["看，那是我的同事！", "四足巡检单元，工作很认真。", "那是配送无人机，今天也很忙。"],
	"levelup": ["默契度提升了！我好像更懂你了。", "我们越来越默契啦！"],
	"idle": ["……在发呆吗？", "要不要去点什么地方？", "我在想，海的另一边是什么。"],
}

var main: Node
var active := false
var bot: Node3D
var _face_lbl: Label3D
var _face_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _say: Label3D
var _say_t := 0.0
var _spot: SpotLight3D
var _vel := Vector3.ZERO
var _orbit := 0.0
var _idle_t := 0.0
var _face := "happy"
var _face_t := 0.0
var _talk_cd := 0.0
var _last_area := ""
var _last_weather := ""
var _last_hour := -1
var _seen_robot := false
var _data := {"secs": 0.0, "level": 1}
var _save_acc := 0.0
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "RobotBuddy"
	_rng.randomize()
	_load()
	visible = false
	set_process(true)


func _player() -> Node3D:
	var life = main.get("life") if main else null
	return life.player if life and life.active else null


func _build() -> void:
	var r: Array = PL.make("bot_tutor", {}, ArtStyle.sw("neon_cyan"), _rng)
	bot = r[0]
	bot.scale = Vector3.ONE * 0.8
	add_child(bot)
	# 面屏：用 Label3D 画颜文字（覆盖在原来的发光面上）
	var face = bot.find_child("Face", true, false)
	if face is MeshInstance3D:
		_face_mat = StandardMaterial3D.new()
		_face_mat.emission_enabled = true
		(face as MeshInstance3D).material_override = _face_mat
	_face_lbl = Label3D.new()
	_face_lbl.font_size = 64
	_face_lbl.pixel_size = 0.004
	_face_lbl.outline_size = 0
	_face_lbl.modulate = Color(0.05, 0.08, 0.12)
	# props 约定正面朝 -Z：面屏在 -Z 一侧，文字转 180° 朝向 -Z
	_face_lbl.position = Vector3(0, 0.68, -0.2)
	_face_lbl.rotation.y = PI
	bot.add_child(_face_lbl)
	# 悬浮环重新上色（等级色）
	for c in bot.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is TorusMesh:
			_ring_mat = StandardMaterial3D.new()
			_ring_mat.emission_enabled = true
			_ring_mat.emission_energy_multiplier = 2.5
			(c as MeshInstance3D).material_override = _ring_mat
	_say = Label3D.new()
	_say.font_size = 40
	_say.pixel_size = 0.006
	_say.outline_size = 10
	_say.width = 700.0
	_say.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_say.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_say.no_depth_test = true
	_say.modulate = ArtStyle.sw("neon_cyan")
	_say.position = Vector3(0, 1.4, 0)
	_say.visible = false
	add_child(_say)
	var tag := Label3D.new()
	tag.name = "Tag"
	tag.font_size = 30
	tag.pixel_size = 0.005
	tag.outline_size = 6
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, 1.05, 0)
	add_child(tag)
	_spot = SpotLight3D.new()
	_spot.light_color = Color(0.85, 0.95, 1.0)
	_spot.light_energy = 0.0
	_spot.spot_range = 14.0
	_spot.spot_angle = 32.0
	_spot.shadow_enabled = false
	_spot.position = Vector3(0, 0.9, 0)
	add_child(_spot)
	_apply_level()


func toggle() -> void:
	var p := _player()
	if p == null:
		return
	active = not active
	if active:
		if bot == null:
			_build()
		global_position = p.global_position + Vector3(0.8, 0.2, 0.8)
		_vel = Vector3.ZERO
		visible = true
		scale = Vector3.ONE * 0.1
		create_tween().tween_property(self, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		Juice.sparkle(p.global_position + Vector3(0.8, 1.2, 0.8), ArtStyle.sw("neon_cyan"))
		_set_face("happy", 3.0)
		_speak("summon")
	else:
		_speak("dismiss")
		Juice.sparkle(global_position + Vector3(0, 0.8, 0), ArtStyle.sw("neon_cyan"))
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector3.ONE * 0.05, 0.3)
		tw.tween_callback(func(): visible = false)
		_save()


## E：靠近时闲聊 / 冷知识；返回是否处理
func try_interact() -> bool:
	var p := _player()
	if not active or p == null or p.global_position.distance_to(global_position) > 2.5:
		return false
	var t: String = FACTS[_rng.randi() % FACTS.size()] if _rng.randf() < 0.7 else _pick("idle")
	_say_text(t, 6.0)
	_set_face(["happy", "curious", "cool", "love"][_rng.randi() % 4], 4.0)
	if p.get("avatar"):
		p.avatar.set_local_anim("talk")
	return true


func _pick(key: String) -> String:
	var arr: Array = LINES.get(key, ["……"])
	return str(arr[_rng.randi() % arr.size()])


func _speak(key: String, force := false) -> void:
	if not force and _talk_cd > 0.0:
		return
	_talk_cd = 12.0
	_say_text(_pick(key), 4.5)


func _say_text(t: String, dur: float) -> void:
	if _say == null:
		return
	_say.text = t
	_say.visible = true
	_say_t = dur


func _set_face(f: String, dur := 3.0) -> void:
	_face = f
	_face_t = dur
	if _face_lbl == null:
		return
	var e: Array = FACES.get(f, FACES["happy"])
	_face_lbl.text = str(e[0])
	if _face_mat:
		var c := ArtStyle.sw(str(e[1]))
		_face_mat.albedo_color = c
		_face_mat.emission = c
		_face_mat.emission_energy_multiplier = 1.8


func _apply_level() -> void:
	var lv := int(_data.get("level", 1))
	if _ring_mat:
		var c := ArtStyle.sw(str(RING_COLORS[clampi(lv - 1, 0, 4)]))
		_ring_mat.albedo_color = c
		_ring_mat.emission = c
	var tag = get_node_or_null("Tag")
	if tag:
		(tag as Label3D).text = "🤖 小湾  默契 Lv.%d" % lv


# ------------------------------------------------------------ 情境 ----
func _area_of(p: Vector3) -> String:
	if p.x > 232.0:
		return "beach"
	if p.x > 167.0:
		return "landmarks"
	for b in State.buildings.values():
		var k := str(b.get("kind", ""))
		if k in ["plaza", "park"] and absf(p.x - float(b["x"])) < float(b["w"]) / 2 and absf(p.z - float(b["z"])) < float(b["d"]) / 2:
			return k
	return "street"


func _check_context(p: Vector3) -> void:
	var area := _area_of(p)
	if area != _last_area:
		if _last_area != "" and LINES.has("area_" + area):
			_speak("area_" + area, true)
			_set_face("curious", 3.0)
		_last_area = area
	var w := str(State.weather.get("kind", "sunny"))
	if w != _last_weather:
		if _last_weather != "":
			if w in ["rain", "storm"]:
				_speak("rain", true)
				_set_face("surprised", 3.0)
			elif w == "snow":
				_speak("snow", true)
				_set_face("love", 3.0)
			elif _last_weather in ["rain", "storm", "snow"]:
				_speak("clear", true)
				_set_face("happy", 3.0)
		_last_weather = w
	var h := int(State.hour_f())
	if h != _last_hour:
		if _last_hour != -1:
			if h == 18:
				_speak("sunset", true)
			elif h == 6:
				_speak("sunrise", true)
			elif h == 1:
				_speak("late", true)
				_set_face("sleepy", 6.0)
		_last_hour = h
	# 第一次看到街头机器人
	if not _seen_robot:
		var sr = main.get_node_or_null("StreetRobots")
		if sr:
			for c in sr.get_children():
				if c is Node3D and (c as Node3D).visible and (c as Node3D).global_position.distance_to(p) < 10.0:
					_seen_robot = true
					_speak("robot", true)
					_set_face("love", 3.0)
					break


# ------------------------------------------------------------ 每帧 ----
func _process(delta: float) -> void:
	if not active or bot == null:
		return
	var p := _player()
	if p == null or not p.is_inside_tree() or bool(main.get("indoor")):
		visible = false
		return
	visible = true
	_talk_cd = maxf(0.0, _talk_cd - delta)
	var t := Time.get_ticks_msec() / 1000.0
	# 跟随：目标点在玩家右后方；玩家静止时绕身慢转
	var pv: Vector3 = p.velocity if "velocity" in p else Vector3.ZERO
	var moving := Vector2(pv.x, pv.z).length() > 0.5
	var yaw: float = float(p.avatar.rotation.y) if p.get("avatar") else 0.0
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var right := Vector3(fwd.z, 0, -fwd.x)
	var tgt: Vector3
	if moving:
		_idle_t = 0.0
		tgt = p.global_position - fwd * 1.2 + right * 0.9 + Vector3(0, 1.3, 0)
	else:
		_idle_t += delta
		_orbit += delta * 0.4
		tgt = p.global_position + Vector3(cos(_orbit) * 1.4, 1.3, sin(_orbit) * 1.4)
		if _idle_t > 25.0:
			_idle_t = 0.0
			_speak("idle")
			_set_face("sleepy", 3.0)
	tgt.y += sin(t * 2.0) * 0.08
	# 临界阻尼弹簧（隐式积分）
	var w := 6.0
	var f := 1.0 + 2.0 * delta * w
	var oo := w * w
	var det := 1.0 / (f + delta * delta * oo)
	var x := global_position
	global_position = (x * f + _vel * delta + tgt * delta * delta * oo) * det
	_vel = (_vel + (tgt - x) * delta * oo) * det
	if global_position.distance_to(p.global_position) > 30.0:
		global_position = tgt
		_vel = Vector3.ZERO
	# 朝向：移动时看前进方向，静止时看玩家
	var look := (fwd if moving else (p.global_position - global_position))
	look.y = 0
	if look.length() > 0.01:
		# 模型正面朝 -Z → 让 -Z 对准 look
		rotation.y = lerp_angle(rotation.y, atan2(-look.x, -look.z), clampf(delta * 5.0, 0, 1))
	bot.rotation.z = clampf(-_vel.dot(right) * 0.05, -0.3, 0.3)
	# 表情 / 台词计时
	if _face_t > 0.0:
		_face_t -= delta
		if _face_t <= 0.0:
			_set_face("sleepy" if int(State.hour_f()) in [0, 1, 2, 3, 4] else "happy", 0.0)
	if _say_t > 0.0:
		_say_t -= delta
		if _say_t <= 0.0:
			_say.visible = false
	# 夜灯
	var env = main.get("env")
	var night := float(env.night) if env else 0.0
	_spot.light_energy = lerpf(_spot.light_energy, 2.2 if night > 0.5 else 0.0, clampf(delta * 2.0, 0, 1))
	_spot.visible = _spot.light_energy > 0.05
	_spot.look_at(p.global_position + fwd * 3.0, Vector3.UP)
	# 情境（每 0.5 秒检查一次）
	if Engine.get_process_frames() % 30 == 0:
		_check_context(p.global_position)
	# 默契度
	_data["secs"] = float(_data.get("secs", 0.0)) + delta
	var lv := 1
	for i in LEVELS.size():
		if float(_data["secs"]) >= float(LEVELS[i]):
			lv = i + 1
	if lv != int(_data.get("level", 1)):
		_data["level"] = lv
		_apply_level()
		_speak("levelup", true)
		_set_face("love", 4.0)
		Juice.sparkle(global_position + Vector3(0, 0.6, 0), ArtStyle.sw("gold"))
		State.toast.emit("🤖 小湾默契度提升到 Lv.%d" % lv, "ok")
		_save()
	_save_acc += delta
	if _save_acc > 30.0:
		_save_acc = 0.0
		_save()


func _save() -> void:
	var fa := FileAccess.open(SAVE, FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(_data))


func _load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var j = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if j is Dictionary:
		_data = j
