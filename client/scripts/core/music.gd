extends Node
## 音乐系统（Autoload: Music，v11）：
##  - 按 时段 / 场所 / 天气 / 事件 选择曲目，两路播放器交叉淡化（tuning.audio.crossfade 秒）
##  - 对话时自动压低（ducking，tuning.audio.duck_db）
##  - 曲目：res://assets/audio/music/<cue>.ogg；缺失时回落到程序化生成的氛围 pad（柔和和弦循环），保证任何时候都有音乐
## cue：day / night / indoor / rain / heart / intro / title

const DIR := "res://assets/audio/music/"
const RATE := 22050

# 程序化 pad 的和弦（相对 A3=220Hz 的半音），每个 cue 一组和弦进行
const PADS := {
	"day": [[0, 4, 7, 11], [5, 9, 12, 16], [2, 5, 9, 12], [7, 11, 14, 17]],       # Amaj7 → Dmaj7 → Bm7 → E
	"night": [[0, 3, 7, 10], [5, 8, 12, 15], [-2, 2, 5, 9], [3, 7, 10, 14]],     # 小调七和弦
	"indoor": [[0, 4, 7, 14], [-3, 0, 4, 11], [2, 5, 9, 16], [-5, -1, 2, 9]],
	"rain": [[0, 3, 7, 14], [-4, 0, 3, 10], [-2, 2, 5, 12], [-5, -2, 2, 9]],
	"heart": [[0, 4, 7, 12], [4, 7, 11, 16], [5, 9, 12, 17], [7, 11, 14, 19]],
	"intro": [[0, 7, 12, 16], [5, 9, 12, 17], [-3, 4, 9, 12], [2, 5, 9, 14]],
	"title": [[0, 4, 7, 11], [5, 9, 12, 16]],
	# v14：Boss（小调 + 半音下行，紧张）
	"boss": [[0, 3, 7, 12], [-1, 3, 6, 11], [-2, 2, 5, 10], [-4, 0, 3, 8]],
}

var cue := ""
var forced := ""             # 事件强制的 cue（心动事件 / 开场），清空后回到环境 cue
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _active: AudioStreamPlayer
var _duck := 0.0
var _duck_target := 0.0
var _cache: Dictionary = {}
var _eval_t := 0.0
var enabled := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_a = _mk()
	_b = _mk()
	_active = _a
	for arg in OS.get_cmdline_user_args():
		if arg == "--no-music":
			enabled = false


func _mk() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	p.volume_db = -80.0
	add_child(p)
	return p


func _stream(c: String) -> AudioStream:
	if _cache.has(c):
		return _cache[c]
	var s: AudioStream = null
	for ext in ["ogg", "mp3", "wav"]:
		var p: String = DIR + c + "." + ext
		if ResourceLoader.exists(p):
			s = load(p)
			break
	if s == null:
		# v25：程序化 pad 合成要几十万次采样运算，放到后台线程；合成完成前先不切换（保持当前曲目），完成后自动淡入
		_bake_async(c)
		return null
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = true
	_cache[c] = s
	return s


## 切换到某个 cue（交叉淡化）
func play_cue(c: String) -> void:
	if c == cue or not enabled:
		return
	var st := _stream(c)
	if st == null:
		_pending = c           # 后台合成中：完成后再切
		return
	cue = c
	var nxt := _b if _active == _a else _a
	nxt.stream = st
	nxt.volume_db = -60.0
	nxt.play()
	var xf := Tuning.f("audio", "crossfade", 2.0)
	var old := _active
	_active = nxt
	var tw := create_tween().set_parallel(true)
	tw.tween_property(nxt, "volume_db", _target_db(), xf).set_trans(Tween.TRANS_SINE)
	tw.tween_property(old, "volume_db", -60.0, xf).set_trans(Tween.TRANS_SINE)
	_fading = true
	tw.chain().tween_callback(func():
		old.stop()
		_fading = false)


func force(c: String) -> void:
	forced = c
	play_cue(c)


func release() -> void:
	forced = ""
	_eval_t = 0.0


## 对话时压低
func duck(on: bool) -> void:
	_duck_target = 1.0 if on else 0.0


func _target_db() -> float:
	var vol := Tuning.f("audio", "music", 0.55) * Settings.master_volume
	return linear_to_db(maxf(vol, 0.0001)) + _duck * Tuning.f("audio", "duck_db", -6.0)


func _process(delta: float) -> void:
	if not enabled:
		return
	_collect()
	_duck = move_toward(_duck, _duck_target, delta * 2.0)
	if _active and _active.playing and not _is_tweening():
		_active.volume_db = _target_db()
	_eval_t -= delta
	if _eval_t <= 0.0:
		_eval_t = 1.5
		if forced == "":
			play_cue(_ambient_cue())


var _fading := false
var _pending := ""
var _baking: Dictionary = {}     # cue → Thread
var _mutex := Mutex.new()
var _baked: Dictionary = {}      # cue → PackedByteArray（线程产出）


func _bake_async(c: String) -> void:
	if _baking.has(c):
		return
	var th := Thread.new()
	_baking[c] = th
	th.start(_bake_worker.bind(c))


func _bake_worker(c: String) -> void:
	var data := _pad_data(c)
	_mutex.lock()
	_baked[c] = data
	_mutex.unlock()


## 主线程：收取后台合成结果，包成 AudioStreamWAV
func _collect() -> void:
	if _baking.is_empty():
		return
	_mutex.lock()
	var done := _baked.duplicate()
	_baked.clear()
	_mutex.unlock()
	for c in done:
		var th: Thread = _baking.get(c)
		if th:
			th.wait_to_finish()
		_baking.erase(c)
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = RATE
		wav.data = done[c]
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = (done[c] as PackedByteArray).size() / 2
		_cache[c] = wav
		if _pending == c:
			_pending = ""
			play_cue(c)


func _exit_tree() -> void:
	for c in _baking:
		(_baking[c] as Thread).wait_to_finish()
	_baking.clear()


func _is_tweening() -> bool:
	return _fading


func _ambient_cue() -> String:
	if not State.ready_world:
		return "title"
	var life = get_tree().get_first_node_in_group("life_mode")
	if life and life.get("interior") and life.interior.inside:
		return "indoor"
	var wk := str(State.weather.get("kind", ""))
	if wk in ["rain", "storm"]:
		return "rain"
	var h := State.hour_f()
	if h >= 19.5 or h < 5.5:
		return "night"
	return "day"


# ================================================================ 程序化 pad ====
## 柔和的氛围 pad：每个和弦 4 秒，4 个和弦一循环；正弦 + 轻微失谐 + 慢速包络 + 简单的琶音点缀
## 纯数据合成（线程安全：不访问场景树 / 不新建资源），返回 16 位 PCM
func _pad_data(c: String) -> PackedByteArray:
	var chords: Array = PADS.get(c, PADS["day"])
	var chord_len := 4.0 if c != "heart" else 3.0
	var total := chord_len * chords.size()
	var n := int(total * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(c)
	var base := 220.0 if c not in ["night", "rain"] else 196.0
	for ci in chords.size():
		var t0 := int(ci * chord_len * RATE)
		var clen := int(chord_len * RATE)
		for semi in chords[ci]:
			var f := base * pow(2.0, float(semi) / 12.0) * 0.5
			for det in [-0.003, 0.003]:
				var ff: float = f * (1.0 + det)
				for i in clen + int(0.8 * RATE):
					var j := (t0 + i) % n        # 尾音绕回开头，循环无缝
					var tt := float(i) / RATE
					var env := minf(1.0, tt / 1.2) * clampf((chord_len + 0.8 - tt) / 1.6, 0.0, 1.0)
					buf[j] += sin(TAU * ff * tt) * env * 0.035
		# 琶音点缀（钢琴感的铃音），每和弦 3~4 个
		var notes: Array = chords[ci]
		for k in 4:
			if rng.randf() < 0.25:
				continue
			var semi2: int = notes[rng.randi() % notes.size()] + 12
			var f2 := base * pow(2.0, float(semi2) / 12.0)
			var st := t0 + int((0.4 + k * 0.9 + rng.randf() * 0.2) * RATE)
			for i in int(1.6 * RATE):
				var j := (st + i) % n
				var tt := float(i) / RATE
				var env := minf(1.0, tt / 0.005) * exp(-tt * 2.6)
				buf[j] += (sin(TAU * f2 * tt) * 0.8 + sin(TAU * f2 * 2.0 * tt) * 0.15) * env * 0.05
	# 轻度低通 + 归一化
	var lp := 0.0
	var peak := 0.001
	for i in n:
		lp += (buf[i] - lp) * 0.35
		buf[i] = lp
		peak = maxf(peak, absf(lp))
	var data := PackedByteArray()
	data.resize(n * 2)
	var g := 0.6 / peak
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1, 1) * 32000))
	return data


