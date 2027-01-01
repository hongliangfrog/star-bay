extends Node
## 客户端世界镜像（Autoload: State）。只保存服务器推来的数据，并把消息转成语义化信号。

signal hello(data: Dictionary)
signal time_changed(time: Dictionary)
signal weather_changed(weather: Dictionary)
signal agent_updated(agent: Dictionary)
signal agent_added(agent: Dictionary)
signal agent_removed(id: String)
signal building_changed(b: Dictionary)
signal event_added(ev: Dictionary)
signal dialogue_line(line: Dictionary)
signal dialogue_started(info: Dictionary)
signal dialogue_ended(id: String)
signal post_added(post: Dictionary)
signal post_updated(post: Dictionary)
signal news_added(item: Dictionary)
signal chronicle_added(item: Dictionary)
signal stats_added(st: Dictionary)
signal selection_changed(id: String)
signal toast(text: String, kind: String)

const MAX_EVENTS := 300
const MAX_LINES := 300

var ready_world: bool = false
var map: Dictionary = {}
var agents: Dictionary = {}        # id -> 公共状态
var appearance: Dictionary = {}    # id -> 外观
var buildings: Dictionary = {}     # id -> 建筑
var time: Dictionary = {"t": 0.0, "clock": "--:--", "date": "", "speed": 1.0, "paused": false, "hour": 12.0, "season": 0}
var weather: Dictionary = {"kind": "sunny", "temp": 18.0, "wind": 0.2, "cloud": 0.2}
var events: Array = []
var lines: Array = []
var posts: Array = []
var news: Array = []
var chronicle: Dictionary = {}
var stats: Dictionary = {}
var gov: Dictionary = {}
var llm: Dictionary = {}
var catalog: Array = []
var auth_required: bool = false
var director: bool = true
var selected: String = ""
var convos: Dictionary = {}        # 进行中的对话 id -> info
var facility_types: Dictionary = {}
var cars: Dictionary = {}          # car_id -> car
var vehicle_models: Dictionary = {}
var city_info: Dictionary = {}       # v8：城市等级 / 纪元
var player_id: String = ""
var systems: Array = []

signal cars_changed
signal map_changed
signal server_msg(msg: Dictionary)   # 生活模式需要的原始消息（fast_forward / phone_message / notification ...）

# 本地估算的游戏时间（在 tick 之间平滑推进）
var game_t: float = 0.0
var _last_server_t: float = 0.0


func _ready() -> void:
	TownClient.message_received.connect(_on_msg)
	TownClient.disconnected.connect(func(): ready_world = false)


func _process(delta: float) -> void:
	if not ready_world:
		return
	if not bool(time.get("paused", false)):
		game_t += delta * float(time.get("speed", 1.0))
		# 不要跑得比服务器快太多
		game_t = minf(game_t, _last_server_t + 3.0 * maxf(1.0, float(time.get("speed", 1.0))))


func _on_msg(msg: Dictionary) -> void:
	match str(msg.get("type", "")):
		"hello":
			_on_hello(msg)
		"tick":
			_on_tick(msg)
		"batch":
			for m in msg.get("messages", []):
				if m is Dictionary:
					_on_msg(m)
		"event":
			_push_event(msg["event"])
		"dialogue_line":
			lines.append(msg)
			if lines.size() > MAX_LINES:
				lines = lines.slice(lines.size() - MAX_LINES)
			dialogue_line.emit(msg)
		"dialogue_start":
			convos[str(msg["id"])] = msg
			dialogue_started.emit(msg)
		"dialogue_end":
			convos.erase(str(msg["id"]))
			dialogue_ended.emit(str(msg["id"]))
		"post":
			posts.push_front(msg["post"])
			if posts.size() > 120:
				posts.resize(120)
			post_added.emit(msg["post"])
		"post_update":
			var p: Dictionary = msg["post"]
			for i in posts.size():
				if posts[i]["id"] == p["id"]:
					posts[i] = p
					break
			post_updated.emit(p)
		"news", "news_update":
			var n: Dictionary = msg["news"]
			var found := false
			for i in news.size():
				if news[i]["id"] == n["id"]:
					news[i] = n
					found = true
			if not found:
				news.push_front(n)
			news_added.emit(n)
		"chronicle", "chronicle_update":
			chronicle = msg["item"]
			chronicle_added.emit(chronicle)
		"stats":
			stats = msg["stats"]
			stats_added.emit(stats)
		"building":
			var b: Dictionary = msg["building"]
			buildings[b["id"]] = b
			building_changed.emit(b)
		"agent_added":
			var a: Dictionary = msg["agent"]
			agents[a["id"]] = a
			appearance[a["id"]] = msg.get("appearance", {})
			agent_added.emit(a)
		"agent_removed":
			var aid := str(msg["id"])
			agents.erase(aid)
			agent_removed.emit(aid)
			if selected == aid:
				select("")
		"weather":
			weather = msg["weather"]
			weather_changed.emit(weather)
		"time":
			_set_time(msg["time"])
		"error":
			toast.emit(str(msg.get("error", "出错了")), "error")
		"vehicle":
			var car: Dictionary = msg["car"]
			cars[str(car["id"])] = car
			cars_changed.emit()
		"map_update":
			map = msg["map"]
			facility_types = map.get("facility_types", facility_types)
			for b in map.get("buildings", []):
				buildings[b["id"]] = b
			map_changed.emit()
		"fast_forward", "phone_message", "notification", "quest_update", "quest_daily", "day_summary", "npc_approach", "player_correct", \
		"talk_stream", "talk_result", "service_state", "progress_event", "progress_state", "story_event", "story_state", "story_ai", "evolution_event", \
		"life_event", "words_result", "words_favor", "words_moved", "words_solved", "words_relay", "words_promise", \
		"words_quests", "words_gift", "adv_offer", "adv_line", "myth_event", "myth_state", "emote_reply", "nearby_say", \
		"party_update", "party_say", "saga_event", "inv_rally", "inv_call", "sb_news", \
		"morning_paper", "invite", "secret_unlocked":   # 1.2：晨报 / 邀约 / 秘密（以前没转发，手机收不到提示，试玩发现）
			server_msg.emit(msg)
		_:
			pass  # v2 协议：不认识的消息直接忽略


func _on_hello(msg: Dictionary) -> void:
	map = msg.get("map", {})
	buildings.clear()
	for b in map.get("buildings", []):
		buildings[b["id"]] = b
	agents.clear()
	appearance.clear()
	for a in msg.get("agents", []):
		agents[a["id"]] = a
		appearance[a["id"]] = a.get("appearance", {})
	events = msg.get("events", [])
	events.reverse()
	posts = msg.get("posts", [])
	news = msg.get("news", [])
	var ch = msg.get("chronicle")
	chronicle = ch if ch is Dictionary else {}
	var st = msg.get("stats")
	stats = st if st is Dictionary else {}
	gov = msg.get("gov", {})
	llm = msg.get("llm", {})
	catalog = msg.get("catalog", [])
	auth_required = bool(msg.get("auth_required", false))
	director = bool(msg.get("director", true))
	facility_types = map.get("facility_types", {})
	vehicle_models = msg.get("vehicles", {})
	city_info = msg.get("city", {}) if msg.get("city") is Dictionary else {}
	systems = msg.get("systems", [])
	var pid = msg.get("player")
	player_id = str(pid) if pid != null else ""
	cars.clear()
	for c in msg.get("cars", []):
		cars[str(c["id"])] = c
	weather = msg.get("weather", weather)
	lines.clear()
	convos.clear()
	_set_time(msg.get("time", time))
	game_t = float(time.get("t", 0.0))
	ready_world = true
	hello.emit(msg)
	weather_changed.emit(weather)


func _on_tick(msg: Dictionary) -> void:
	_set_time(msg.get("time", time))
	if msg.has("weather"):
		var w: Dictionary = msg["weather"]
		if str(w.get("kind")) != str(weather.get("kind")):
			weather = w
			weather_changed.emit(weather)
		else:
			weather = w
	for a in msg.get("agents", []):
		var aid := str(a["id"])
		var is_new := not agents.has(aid)
		agents[aid] = a
		if is_new:
			agent_added.emit(a)
		else:
			agent_updated.emit(a)


func _set_time(t: Dictionary) -> void:
	var prev_speed := float(time.get("speed", 1.0))
	var prev_paused := bool(time.get("paused", false))
	time = t
	_last_server_t = float(t.get("t", 0.0))
	# 与服务器时间对齐（允许平滑误差）
	if absf(game_t - _last_server_t) > 2.0 * maxf(1.0, float(t.get("speed", 1.0))):
		game_t = _last_server_t
	else:
		game_t = lerpf(game_t, _last_server_t, 0.25)
	if prev_speed != float(t.get("speed", 1.0)) or prev_paused != bool(t.get("paused", false)):
		pass
	time_changed.emit(t)


func _push_event(ev: Dictionary) -> void:
	events.push_front(ev)
	if events.size() > MAX_EVENTS:
		events.resize(MAX_EVENTS)
	event_added.emit(ev)


func select(id: String) -> void:
	if selected == id:
		return
	selected = id
	TownClient.send({"type": "select_agent", "id": id})
	selection_changed.emit(id)


func agent_name(id: String) -> String:
	if agents.has(id):
		return str(agents[id].get("name", id))
	return id


## 当前游戏小时（0~24，平滑）
func hour_f() -> float:
	if has_meta("debug_hour"):    # v11：截图巡检固定时刻
		return float(get_meta("debug_hour"))
	return fmod(game_t, 1440.0) / 60.0


func car_of(aid: String) -> Dictionary:
	for c in cars.values():
		if str(c.get("owner", "")) == aid:
			return c
	return {}


func ftype(kind: String) -> Dictionary:
	return facility_types.get(kind, {})


