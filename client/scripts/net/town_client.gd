extends Node
## 与模拟服务器的 WebSocket 连接（Autoload: TownClient）。自动重连，JSON 消息分发，请求-响应回调。

signal connected
signal disconnected
signal message_received(msg: Dictionary)

const RETRY_SEC := 2.0
const Perf = preload("res://scripts/core/perf.gd")   # v-perf（G2）：每条消息都 load() 一次有资源缓存查找开销

var is_open: bool = false
var _ws: WebSocketPeer
var _retry: float = 0.0
var _req_id: int = 0
var _callbacks: Dictionary = {}
var _attempts: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _new_socket() -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 32 * 1024 * 1024
	_ws.outbound_buffer_size = 1024 * 1024
	_ws.max_queued_packets = 8192
	var err := _ws.connect_to_url(Settings.server_url)
	_attempts += 1
	if err != OK:
		_ws = null
	_retry = RETRY_SEC


func reconnect() -> void:
	if _ws != null:
		_ws.close()
	_ws = null
	if is_open:
		is_open = false
		disconnected.emit()
	_retry = 0.0


func attempts() -> int:
	return _attempts


func _process(delta: float) -> void:
	if _ws == null:
		_retry -= delta
		if _retry <= 0.0:
			_new_socket()
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not is_open:
			is_open = true
			_attempts = 0
			connected.emit()
		# v25：按时间片处理（每帧最多 4 ms），积压时分摊到后续帧，避免一次性解析几百条消息造成 100+ ms 卡顿。
		# 积压超过 600 条时放宽到 12 ms 追赶，保证不会越积越多。
		var t0 := Time.get_ticks_usec()
		var slice := 12000 if _ws.get_available_packet_count() > 600 else 4000
		var n := 0
		while _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet()
			var data = JSON.parse_string(pkt.get_string_from_utf8())
			if data is Dictionary:
				_dispatch(data)
			n += 1
			if n >= 2 and Time.get_ticks_usec() - t0 > slice:
				break
	elif st == WebSocketPeer.STATE_CLOSED:
		if is_open:
			is_open = false
			_callbacks.clear()
			disconnected.emit()
		_ws = null
		_retry = RETRY_SEC


func _dispatch(msg: Dictionary) -> void:
	var P = Perf
	if P.enabled:
		var z := "msg." + str(msg.get("type", "?"))
		P.begin(z)
		_dispatch2(msg)
		P.end(z)
		return
	_dispatch2(msg)


func _dispatch2(msg: Dictionary) -> void:
	if msg.has("req") and msg["req"] != null:
		var rid := int(msg["req"])
		if _callbacks.has(rid):
			var cb: Callable = _callbacks[rid]
			_callbacks.erase(rid)
			var tag := str(_req_tag.get(rid, "?"))
			_req_tag.erase(rid)
			if OS.has_environment("CB_TRACE"):
				print("[CB] ", tag)
			if cb.is_valid():
				var P = Perf
				if P.enabled:
					P.begin("cb." + tag)
				cb.call(msg)
				if P.enabled:
					P.end("cb." + tag)
	message_received.emit(msg)


func send(msg: Dictionary) -> void:
	if not is_open or _ws == null:
		return
	_ws.send_text(JSON.stringify(msg))


## 发送带 req 的请求，响应到达时调用 cb(msg)
func request(type: String, payload: Dictionary = {}, cb: Callable = Callable()) -> void:
	if not is_open:
		return
	_req_id += 1
	var msg := payload.duplicate()
	msg["type"] = type
	msg["req"] = _req_id
	if cb.is_valid():
		_callbacks[_req_id] = cb
		_req_tag[_req_id] = type + (":" + str(payload.get("system", "")) + "/" + str(payload.get("name", "")) if type == "get_view" else "")
	send(msg)


var _req_tag: Dictionary = {}


## 需要口令的指令
func send_auth(type: String, payload: Dictionary = {}, cb: Callable = Callable()) -> void:
	var p := payload.duplicate()
	if Settings.token != "":
		p["token"] = Settings.token
	request(type, p, cb)


