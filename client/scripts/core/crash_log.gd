extends Node
## 客户端错误 / 稳定性日志（Autoload: CrashLog，v14.1）：
##   - 断线 / 重连、持续低帧（< 25 帧超过 5 秒）、服务器返回错误 → user://logs/client.jsonl（本地，5MB 轮转）
##   - 遥测开启时（Settings.telemetry），每分钟把性能摘要上报给本地服务器（telemetry_event perf），只写本地文件
##   - 不记录任何聊天内容

const PATH := "user://logs/client.jsonl"
const MAX := 5 * 1024 * 1024

var _low_t := 0.0
var _perf_acc := 0.0
var _frames: PackedFloat32Array = PackedFloat32Array()
var _session_t0 := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute("user://logs")
	_session_t0 = Time.get_ticks_msec()
	if TownClient.has_signal("disconnected"):
		TownClient.disconnected.connect(func(): write("disconnect", {}))
	State.toast.connect(func(_t, kind):
		if kind == "error":
			write("server_error", {}))
	State.hello.connect(func(_d):
		write("session_start", {"gpu": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(),
			"quality": Settings.quality, "os": OS.get_name()})
		_telemetry("session_start", {"quality": Settings.quality, "os": OS.get_name()}))


func write(kind: String, data: Dictionary) -> void:
	if FileAccess.file_exists(PATH):
		var f0 := FileAccess.open(PATH, FileAccess.READ)
		if f0 and f0.get_length() > MAX:
			f0.close()
			DirAccess.rename_absolute(PATH, PATH + ".1")
	var f := FileAccess.open(PATH, FileAccess.READ_WRITE if FileAccess.file_exists(PATH) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	var rec := {"t": Time.get_unix_time_from_system(), "kind": kind, "uptime_s": (Time.get_ticks_msec() - _session_t0) / 1000.0}
	rec.merge(data)
	f.store_line(JSON.stringify(rec))
	f.close()


func _telemetry(name: String, data: Dictionary) -> void:
	if bool(Settings.get("telemetry")) and State.ready_world:
		TownClient.send({"type": "telemetry_event", "name": name, "data": data})


func _process(delta: float) -> void:
	var fps := Engine.get_frames_per_second()
	_frames.append(delta)
	if _frames.size() > 3600:
		_frames = _frames.slice(_frames.size() - 3600)
	if fps > 0 and fps < 25 and State.ready_world:
		_low_t += delta
		if _low_t > 5.0:
			_low_t = -60.0     # 记录后冷却 1 分钟
			write("low_fps", {"fps": fps, "objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)})
	elif _low_t > 0.0:
		_low_t = 0.0
	elif _low_t < 0.0:
		_low_t = minf(0.0, _low_t + delta)
	_perf_acc += delta
	if _perf_acc >= 60.0:
		_perf_acc = 0.0
		var arr := Array(_frames)
		arr.sort()
		var n := arr.size()
		if n > 10:
			var avg := 0.0
			for x in arr:
				avg += x
			avg /= n
			var worst := 0.0
			var k := maxi(1, n / 100)
			for i in k:
				worst += arr[n - 1 - i]
			worst /= k
			_telemetry("perf", {"avg_fps": 1.0 / maxf(avg, 0.0001), "low1_fps": 1.0 / maxf(worst, 0.0001),
				"mem_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0})
		_frames = PackedFloat32Array()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		write("session_end", {})
		_telemetry("session_end", {"minutes": (Time.get_ticks_msec() - _session_t0) / 60000.0})


