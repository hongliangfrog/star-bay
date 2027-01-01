extends PanelContainer
## 顶部条：小镇名 / 日期时间 / 天气 / 速度控制 / 关键指标 / 面板入口。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")

signal open_panel(name: String)

const SPEEDS := [0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]

var _clock: Label
var _date: Label
var _weather: Label
var _speed_btns: Array[Button] = []
var _pause_btn: Button
var _pop: Label
var _happy: Label
var _money: Label
var _mayor: Label
var _conn: Label
var _llm: Label


func _ready() -> void:
	UITheme.make_glass(self, 18, 12)
	var h := W.hbox(14)
	add_child(h)
	# 标志
	var brand := W.hbox(8)
	var dot := W.avatar("湾", Palette.ACCENT, 34)
	brand.add_child(dot)
	var bv := W.vbox(0)
	var t1 := UITheme.label("星湾镇", "TitleLabel")
	bv.add_child(t1)
	_conn = UITheme.label("连接中…", "DimLabel")
	bv.add_child(_conn)
	brand.add_child(bv)
	h.add_child(brand)
	h.add_child(_vsep())
	# 时间
	var tv := W.vbox(0)
	_clock = UITheme.label("--:--", "BigLabel")
	_clock.add_theme_font_size_override("font_size", 26)
	tv.add_child(_clock)
	_date = UITheme.label("", "DimLabel")
	tv.add_child(_date)
	h.add_child(tv)
	_weather = UITheme.label("☀ 18℃", "", 18)
	_weather.tooltip_text = "天气"
	_weather.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_child(_weather)
	h.add_child(_vsep())
	# 速度
	var sp := W.hbox(2)
	_pause_btn = W.button("⏸", func(): TownClient.send({"type": "pause"}), "TabButton", "暂停 / 继续（空格）")
	_pause_btn.custom_minimum_size = Vector2(38, 34)
	sp.add_child(_pause_btn)
	for s in SPEEDS:
		var b := W.button("×%s" % _fmt_speed(s), _set_speed.bind(s), "TabButton", "速度：1 真实秒 = %s 游戏分钟" % _fmt_speed(s))
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(44, 34)
		_speed_btns.append(b)
		sp.add_child(b)
	h.add_child(sp)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	# 指标
	_pop = _metric(h, "👥", "人口")
	_happy = _metric(h, "😊", "平均幸福度")
	_money = _metric(h, "🏛", "镇财政")
	_mayor = _metric(h, "🎖", "镇长")
	_llm = _metric(h, "🧠", "智能引擎")
	h.add_child(_vsep())
	# 面板入口
	var panels := [["🏙", "city", "城市发展"], ["📊", "stats", "经济看板"], ["🕸", "graph", "关系网络"], ["📰", "chronicle", "小镇日报"],
		["📱", "feed", "镇圈"], ["🗳", "gov", "政策与选举"], ["⚡", "god", "上帝模式"], ["⚙", "settings", "设置"]]
	for p in panels:
		var b := W.button(p[0], func(): open_panel.emit(p[1]), "TabButton", p[2])
		b.custom_minimum_size = Vector2(38, 34)
		b.add_theme_font_size_override("font_size", 17)
		h.add_child(b)
	State.time_changed.connect(_on_time)
	State.weather_changed.connect(_on_weather)
	State.stats_added.connect(func(_s): _refresh_stats())
	State.hello.connect(func(_d): _refresh_stats())
	TownClient.connected.connect(_set_conn.bind("● 已连接", Palette.GOOD))
	TownClient.disconnected.connect(_set_conn.bind("● 已断开，重连中…", Palette.BAD))


func _fmt_speed(s: float) -> String:
	return str(int(s)) if s >= 1.0 else str(s)


func _vsep() -> Control:
	var c := ColorRect.new()
	c.color = ArtStyle.sw("white", 0.08)
	c.custom_minimum_size = Vector2(1, 34)
	return c


func _metric(parent: Control, icon: String, tip: String) -> Label:
	var b := W.hbox(4)
	b.tooltip_text = tip
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	var i := UITheme.label(icon, "", 15)
	b.add_child(i)
	var l := UITheme.label("-", "", 14)
	l.add_theme_font_override("font", UITheme.font_bold())
	b.add_child(l)
	parent.add_child(b)
	return l


func _set_speed(s: float) -> void:
	TownClient.send({"type": "set_speed", "speed": s})


func _process(_d: float) -> void:
	if not State.ready_world:
		return
	var t := State.game_t
	var m := int(fmod(t, 1440.0))
	_clock.text = "%02d:%02d" % [m / 60, m % 60]


func _on_time(t: Dictionary) -> void:
	_date.text = str(t.get("date", ""))
	var paused := bool(t.get("paused", false))
	_pause_btn.text = "▶" if paused else "⏸"
	var spd := float(t.get("speed", 1.0))
	for i in _speed_btns.size():
		_speed_btns[i].set_pressed_no_signal(not paused and absf(SPEEDS[i] - spd) < 0.01)


func _on_weather(w: Dictionary) -> void:
	var k := str(w.get("kind", "sunny"))
	_weather.text = "%s %s %d℃" % [Palette.WEATHER_ICON.get(k, "☀"), Palette.WEATHER_NAME.get(k, ""), int(float(w.get("temp", 18)))]


func _refresh_stats() -> void:
	var st_pop := int(State.stats.get("population", 0)) if State.stats is Dictionary else 0
	_pop.text = str(maxi(st_pop, State.agents.size()))
	var st := State.stats
	var hp := 0.0
	for a in State.agents.values():
		hp += float(a.get("happiness", 60))
	if State.agents.size() > 0:
		_happy.text = "%d" % int(hp / State.agents.size())
	_money.text = W.fmt_money(float(st.get("treasury", State.gov.get("treasury", 0))))
	_mayor.text = str(State.gov.get("mayor_name", "-"))
	var llm_on := bool(State.llm.get("enabled", false))
	_llm.text = "✦ 灵动" if llm_on else "✧ 简约"
	_llm.tooltip_text = "居民对话由大模型生成" if llm_on else "居民对话使用内置文本（未接入大模型）"
	_llm.add_theme_color_override("font_color", Palette.GOOD if llm_on else Palette.ACCENT_2)


func refresh_live() -> void:
	_refresh_stats()


func _set_conn(text: String, color: Color) -> void:
	_conn.text = text
	_conn.add_theme_color_override("font_color", color)


