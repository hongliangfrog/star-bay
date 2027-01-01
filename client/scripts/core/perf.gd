extends RefCounted
## 轻量性能分区计时（v25）：Perf.begin("区") / Perf.end("区")，按区累计每帧耗时（微秒）。
## 只有开启时才计时（Perf.enabled，由 --smoke-profile / F3 面板打开），关闭时开销 ≈ 一次布尔判断。
## Perf.report() 返回按平均耗时排序的 [[区, 平均 ms, 峰值 ms, 次数/帧], ...]

static var enabled := false
static var _t0: Dictionary = {}
static var _acc: Dictionary = {}     # 区 → 总微秒
static var _peak: Dictionary = {}    # 区 → 单次最大微秒
static var _calls: Dictionary = {}
static var _frames := 0


static func begin(zone: String) -> void:
	if enabled:
		_t0[zone] = Time.get_ticks_usec()


static func end(zone: String) -> void:
	if not enabled or not _t0.has(zone):
		return
	var dt: int = Time.get_ticks_usec() - int(_t0[zone])
	_acc[zone] = int(_acc.get(zone, 0)) + dt
	_peak[zone] = maxi(int(_peak.get(zone, 0)), dt)
	_calls[zone] = int(_calls.get(zone, 0)) + 1


static func frame() -> void:
	if enabled:
		_frames += 1


static func reset() -> void:
	_acc.clear()
	_peak.clear()
	_calls.clear()
	_frames = 0


static func report() -> Array:
	var out := []
	var f := maxi(1, _frames)
	for z in _acc:
		out.append([z, float(_acc[z]) / f / 1000.0, float(_peak[z]) / 1000.0, float(_calls[z]) / f])
	out.sort_custom(func(a, b): return a[1] > b[1])
	return out
