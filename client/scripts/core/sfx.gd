extends Node
## 程序化音效（v5）：零素材，运行时合成 PCM。
##   play(name)：click / hover / coin / notify / success / achievement / level / error / bell / door / type
##   环境：城市底噪（风 + 远处车流）、雨声（随天气）、室内环境音（按场所类型切换音色）
## 挂在 main 下；音量走 Settings.master_volume 与 SFX / Ambience 总线。

const RATE := 22050

var _cache: Dictionary = {}
var _players: Array = []
var _amb: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _amb_gen: AudioStreamGeneratorPlayback
var _rain_gen: AudioStreamGeneratorPlayback
var _amb_kind := "city"
var _rain_level := 0.0
var _rain_target := 0.0
var _indoor := false
var _rng := RandomNumberGenerator.new()
var _brown := 0.0
var _brown2 := 0.0
var _phase := 0.0


func _ready() -> void:
	add_to_group("sfx")
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		add_child(p)
		_players.append(p)
	# v25：环境音 / 雨声改为"预烘焙循环"：启动时各合成一段 4 秒的无缝循环 WAV，之后只调音量 / 交叉淡入。
	# 原先每帧在 GDScript 里逐采样合成（每秒 44100 次随机数 + 分支），在忙碌的机器上会占掉几毫秒且随帧率抖动。
	# 听感一致：同样的棕噪声 / 人声起伏 / 器械嗡鸣 / 雨滴，只是预先算好。
	_amb = _make_loop_player("Ambience")
	_amb_b = _make_loop_player("Ambience")
	_rain = _make_loop_player("Ambience")
	_rain.stream = _bake_rain()
	_rain.volume_db = -80.0
	_rain.play()
	_switch_amb(_amb_kind)


var _amb_b: AudioStreamPlayer             # 交叉淡入用的第二个播放器
var _amb_active: AudioStreamPlayer
var _amb_loops: Dictionary = {}           # 音色 → AudioStreamWAV
var _amb_fade := 1.0
var _amb_cur_tone := ""


func _make_loop_player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus if AudioServer.get_bus_index(bus) >= 0 else "Master"
	p.volume_db = -80.0
	add_child(p)
	return p


static func _tone_of(kind: String) -> String:
	if kind in ["cafe", "restaurant", "bar", "shop", "school"]:
		return "murmur"
	if kind in ["library", "quiet"]:
		return "quiet"
	if kind == "gym":
		return "gym"
	return "city"


## 预烘焙一段无缝循环（首尾 0.25 秒交叉混合，避免循环点的"咔哒"声）
func _bake_amb(tone: String) -> AudioStreamWAV:
	if _amb_loops.has(tone):
		return _amb_loops[tone]
	var secs := 4.0
	var n := int(secs * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(tone)
	var b1 := 0.0
	var b2 := 0.0
	var ph := 0.0
	var level := 0.05 if tone == "quiet" else (0.16 if tone == "murmur" else 0.12)
	for i in n:
		b1 = clampf(b1 + rng.randf_range(-1, 1) * 0.02, -1.0, 1.0) * 0.998
		b2 = clampf(b2 + rng.randf_range(-1, 1) * 0.08, -1.0, 1.0) * 0.99
		ph += 1.0 / RATE
		var v := b1 * 0.8
		if tone == "murmur":
			v = b2 * (0.5 + 0.5 * sin(ph * 2.3) * sin(ph * 0.7)) * 0.9 + b1 * 0.3
		elif tone == "gym":
			v += sin(TAU * 55.0 * ph) * 0.15 + (0.3 if fmod(ph, 0.5) < 0.05 else 0.0)
		buf[i] = v * level
	var wav := _loop_wav(buf, int(0.25 * RATE))
	_amb_loops[tone] = wav
	return wav


func _bake_rain() -> AudioStreamWAV:
	var n := int(3.0 * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in n:
		var v := rng.randf_range(-1, 1) * 0.22
		if rng.randf() < 0.0015:
			v += rng.randf_range(-1, 1) * 0.66
		buf[i] = v
	return _loop_wav(buf, int(0.2 * RATE))


static func _loop_wav(buf: PackedFloat32Array, xf: int) -> AudioStreamWAV:
	var n := buf.size()
	# 首尾交叉混合：末尾 xf 个采样淡出、开头同长度淡入叠加 → 循环点连续
	for i in xf:
		var k := float(i) / xf
		buf[i] = buf[i] * k + buf[n - xf + i] * (1.0 - k)
	var m := n - xf
	var data := PackedByteArray()
	data.resize(m * 2)
	for i in m:
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = m
	return wav


func _switch_amb(kind: String) -> void:
	var tone := _tone_of(kind)
	if tone == _amb_cur_tone:
		return
	_amb_cur_tone = tone
	var nxt: AudioStreamPlayer = _amb_b if _amb_active == _amb else _amb
	nxt.stream = _bake_amb(tone)
	nxt.volume_db = -80.0
	nxt.play()
	_amb_active = nxt
	_amb_fade = 0.0


func _make_gen(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var g := AudioStreamGenerator.new()
	g.mix_rate = RATE
	g.buffer_length = 0.25
	p.stream = g
	p.bus = bus if AudioServer.get_bus_index(bus) >= 0 else "Master"
	p.volume_db = -14.0
	add_child(p)
	p.play()
	return p


# ================================================================ 采样优先（v11） ====
## 采样目录：res://assets/audio/sfx/<name>.ogg（或 .wav）；多个变体 <name>_1.ogg <name>_2.ogg … 随机挑选
const SAMPLE_DIR := "res://assets/audio/sfx/"
var _samples: Dictionary = {}     # name → Array[AudioStream]（空数组 = 无采样，走合成）


func _sample(name: String) -> AudioStream:
	if not _samples.has(name):
		var arr: Array = []
		for ext in ["ogg", "wav"]:
			var p: String = SAMPLE_DIR + name + "." + ext
			if ResourceLoader.exists(p):
				arr.append(load(p))
			for i in range(1, 9):
				var pv: String = SAMPLE_DIR + "%s_%d.%s" % [name, i, ext]
				if ResourceLoader.exists(pv):
					arr.append(load(pv))
		_samples[name] = arr
	var a: Array = _samples[name]
	return null if a.is_empty() else a[_rng.randi() % a.size()]


## 脚步声：surface = stone / wood / grass；采样缺失时合成短促的噪声脉冲（按材质调色）
func footstep(surface: String) -> void:
	var s := _sample("step_" + surface)
	var pitch := _rng.randf_range(0.9, 1.1)
	if s != null:
		_play_stream(s, pitch, -12.0)
		return
	var key := "step_synth_" + surface
	if not _cache.has(key):
		var f: float = {"stone": 900.0, "wood": 320.0, "grass": 1600.0}.get(surface, 700.0)
		var vol: float = {"stone": 0.22, "wood": 0.3, "grass": 0.12}.get(surface, 0.2)
		_cache[key] = _synth_notes_noise(f, 0.06, vol)
	_play_stream(_cache[key], pitch, -14.0)


func _synth_notes_noise(f: float, dur: float, vol: float) -> AudioStreamWAV:
	var count := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var lp := 0.0
	var a := clampf(f / RATE * 6.0, 0.02, 0.9)
	for i in count:
		var env := pow(1.0 - float(i) / count, 3.0)
		lp += (_rng.randf_range(-1, 1) - lp) * a
		data.encode_s16(i * 2, int(clampf(lp * env * vol * 3.0, -1, 1) * 32000))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav


func _play_stream(s: AudioStream, pitch: float, vol_db: float) -> void:
	for p in _players:
		if not (p as AudioStreamPlayer).playing:
			p.stream = s
			p.pitch_scale = pitch
			p.volume_db = vol_db
			p.play()
			return


# ================================================================ 一次性音效 ====
func play(name: String, pitch := 1.0) -> void:
	var smp := _sample(name)
	if smp != null:
		_play_stream(smp, pitch * _rng.randf_range(0.97, 1.03), -6.0)
		return
	if not _cache.has(name):
		_cache[name] = _synth(name)
	var s: AudioStreamWAV = _cache[name]
	for p in _players:
		if not (p as AudioStreamPlayer).playing:
			p.stream = s
			p.pitch_scale = pitch
			p.volume_db = -6.0
			p.play()
			return
	_players[0].stream = s
	_players[0].play()


func _synth(name: String) -> AudioStreamWAV:
	var notes: Array = []      # [频率, 起始秒, 时长, 音量, 波形]
	match name:
		"click":
			notes = [[880.0, 0.0, 0.05, 0.35, "sine"]]
		"hover":
			notes = [[1320.0, 0.0, 0.03, 0.15, "sine"]]
		"coin":
			notes = [[988.0, 0.0, 0.08, 0.4, "square"], [1319.0, 0.07, 0.22, 0.4, "square"]]
		"notify":
			notes = [[784.0, 0.0, 0.12, 0.35, "sine"], [1175.0, 0.1, 0.2, 0.3, "sine"]]
		"success":
			notes = [[523.0, 0.0, 0.1, 0.35, "tri"], [659.0, 0.09, 0.1, 0.35, "tri"], [784.0, 0.18, 0.25, 0.35, "tri"]]
		"achievement":
			notes = [[523.0, 0.0, 0.14, 0.35, "tri"], [659.0, 0.12, 0.14, 0.35, "tri"], [784.0, 0.24, 0.14, 0.35, "tri"],
				[1047.0, 0.36, 0.5, 0.4, "tri"], [1319.0, 0.36, 0.5, 0.2, "sine"]]
		"level":
			notes = [[392.0, 0.0, 0.12, 0.35, "square"], [523.0, 0.1, 0.12, 0.35, "square"], [659.0, 0.2, 0.12, 0.35, "square"],
				[784.0, 0.3, 0.12, 0.35, "square"], [1047.0, 0.42, 0.45, 0.35, "tri"]]
		"error":
			notes = [[220.0, 0.0, 0.12, 0.35, "square"], [185.0, 0.1, 0.18, 0.35, "square"]]
		"bell":
			notes = [[1568.0, 0.0, 0.5, 0.35, "bell"], [1568.0, 0.18, 0.6, 0.3, "bell"]]
		"door":
			notes = [[140.0, 0.0, 0.18, 0.4, "noise"], [90.0, 0.05, 0.2, 0.3, "sine"]]
		"type":
			notes = [[1800.0, 0.0, 0.015, 0.12, "noise"]]
		"chime":
			notes = [[1319.0, 0.0, 0.5, 0.28, "bell"], [1047.0, 0.22, 0.7, 0.28, "bell"]]
		"win":
			notes = [[659.0, 0.0, 0.1, 0.3, "tri"], [784.0, 0.1, 0.1, 0.3, "tri"], [1047.0, 0.2, 0.3, 0.35, "tri"]]
		"lose":
			notes = [[392.0, 0.0, 0.18, 0.3, "tri"], [330.0, 0.16, 0.3, 0.3, "tri"]]
		"switch":
			notes = [[2200.0, 0.0, 0.02, 0.25, "noise"]]
		"horn":
			notes = [[415.0, 0.0, 0.45, 0.35, "square"], [523.0, 0.0, 0.45, 0.25, "square"]]
		"chapter":
			notes = [[392.0, 0.0, 0.3, 0.3, "bell"], [494.0, 0.2, 0.3, 0.3, "bell"], [587.0, 0.4, 0.6, 0.32, "bell"], [784.0, 0.6, 0.9, 0.28, "bell"]]
		"train":
			notes = [[660.0, 0.0, 0.25, 0.3, "sine"], [550.0, 0.25, 0.4, 0.3, "sine"]]
		_:
			notes = [[660.0, 0.0, 0.08, 0.3, "sine"]]
	var total := 0.0
	for n in notes:
		total = maxf(total, float(n[1]) + float(n[2]))
	var count := int((total + 0.05) * RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	for n in notes:
		var f: float = n[0]
		var t0 := int(float(n[1]) * RATE)
		var dur := int(float(n[2]) * RATE)
		var vol: float = n[3]
		var wave: String = n[4]
		for i in dur:
			var t := float(i) / RATE
			var env := minf(1.0, i / (RATE * 0.004)) * pow(1.0 - float(i) / dur, 1.6 if wave != "bell" else 3.0)
			var ph := TAU * f * t
			var v := 0.0
			match wave:
				"sine":
					v = sin(ph)
				"square":
					v = 0.6 if sin(ph) > 0.0 else -0.6
				"tri":
					v = 2.0 / PI * asin(sin(ph))
				"bell":
					v = sin(ph) * 0.7 + sin(ph * 2.76) * 0.2 + sin(ph * 5.4) * 0.1
				"noise":
					v = _rng.randf_range(-1, 1) * 0.7 + sin(ph) * 0.3
			var j := t0 + i
			if j < count:
				buf[j] += v * env * vol
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav


## 钢琴旋律：semis 为相对 C4 的半音序列
func play_melody(semis: Array, step := 0.28) -> void:
	var notes := []
	var t := 0.0
	for s in semis:
		notes.append([261.63 * pow(2.0, float(s) / 12.0), t, step * 2.2, 0.32, "bell"])
		t += step
	var key := "mel_" + str(hash(semis))
	_cache[key] = _synth_notes(notes)
	play(key)


func _synth_notes(notes: Array) -> AudioStreamWAV:
	var total := 0.0
	for n in notes:
		total = maxf(total, float(n[1]) + float(n[2]))
	var count := int((total + 0.05) * RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	for n in notes:
		var f: float = n[0]
		var t0 := int(float(n[1]) * RATE)
		var dur := int(float(n[2]) * RATE)
		for i in dur:
			var tt := float(i) / RATE
			var env := minf(1.0, i / (RATE * 0.004)) * pow(1.0 - float(i) / dur, 3.0)
			var ph := TAU * f * tt
			var j := t0 + i
			if j < count:
				buf[j] += (sin(ph) * 0.7 + sin(ph * 2.0) * 0.2 + sin(ph * 3.0) * 0.1) * env * float(n[3])
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav


# ================================================================ 环境音 ====
## kind：city / cafe / restaurant / bar / library / gym / school / shop / quiet
func set_ambience(kind: String, indoor: bool) -> void:
	_amb_kind = kind
	_indoor = indoor
	_switch_amb(kind)


func set_rain(level: float) -> void:
	_rain_target = clampf(level, 0.0, 1.0)


## 每帧只做音量插值（原先逐采样合成）
func _process(delta: float) -> void:
	_rain_level = move_toward(_rain_level, _rain_target * (0.25 if _indoor else 1.0), delta * 0.5)
	var mv := maxf(Settings.master_volume, 0.0001)
	_amb_fade = minf(1.0, _amb_fade + delta * 1.5)
	var base_db := -14.0 + linear_to_db(mv)
	if _amb_active:
		_amb_active.volume_db = base_db + linear_to_db(maxf(_amb_fade, 0.0001))
		var other: AudioStreamPlayer = _amb_b if _amb_active == _amb else _amb
		if other.playing:
			other.volume_db = base_db + linear_to_db(maxf(1.0 - _amb_fade, 0.0001))
			if _amb_fade >= 1.0:
				other.stop()
	_rain.volume_db = (-14.0 + linear_to_db(maxf(_rain_level * mv, 0.0001))) if _rain_level > 0.002 else -80.0


