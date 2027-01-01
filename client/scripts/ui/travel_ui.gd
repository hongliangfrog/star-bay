extends PanelContainer
## 出行面板（v4，J 键）：站台附近可乘公交（显示到站倒计时）、叫出租车（选目的地）、共享单车、购买自行车 / 电动车。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")

signal bus_requested(line_id: String)
signal taxi_requested(dest_id: String)
signal bike_requested(kind: String)

var transit: Node
var _box: VBoxContainer
var _search: LineEdit


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("black", 0.95), 20, Palette.BORDER_HI, 18))
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -280
	offset_right = 280
	offset_top = -290
	offset_bottom = 290
	var v := W.vbox(10)
	var h := W.hbox(8)
	h.add_child(UITheme.label("🧭 出行", "HeadLabel", 20))
	h.add_child(W.spacer())
	h.add_child(W.button("✕", func(): visible = false, "IconButton", "关闭（J）"))
	v.add_child(h)
	_box = W.vbox(8)
	var sc := W.scroll(_box)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	add_child(v)
	visible = false


func toggle(player_pos: Vector3) -> void:
	visible = not visible
	if visible:
		FX.pop_in(self, 0.2)
		_render(player_pos)


func _render(pp: Vector3) -> void:
	W.clear(_box)
	# ---- 公交 ----
	_box.add_child(UITheme.label("🚌 公交", "TitleLabel", 16))
	var stop: Dictionary = transit.nearest_stop(pp) if transit else {}
	if stop.is_empty():
		_box.add_child(UITheme.label("附近没有公交站。走到站牌旁再打开出行面板。", "DimLabel"))
	else:
		_box.add_child(UITheme.label("📍 %s" % str(stop.get("name", "")), "", 14, Palette.ACCENT))
		for ln in transit.lines_at(str(stop["id"])):
			var row := W.hbox(8)
			row.add_child(UITheme.chip(str(ln["id"]) + " 路", Color.html(str(ln.get("color", "#e0574f")))))
			var nm := UITheme.label(str(ln.get("name", "")), "", 14)
			nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(nm)
			var eta := UITheme.label("…", "MutedLabel")
			row.add_child(eta)
			TownClient.request("get_view", {"system": "transit", "name": "next_bus", "args": {"line": ln["id"], "stop": stop["id"]}}, func(m):
				if m.get("data") is Dictionary and m["data"].get("minutes") != null:
					eta.text = "约 %d 分钟" % int(ceil(float(m["data"]["minutes"]))))
			row.add_child(W.button("上车 💳%d" % int(float(transit.sched.get("fare", 2))), _bus.bind(str(ln["id"])), "AccentButton"))
			_box.add_child(row)
	_box.add_child(W.divider())
	# ---- 地铁（v7） ----
	_box.add_child(UITheme.label("🚇 地铁", "TitleLabel", 16))
	var ms: Dictionary = rail.nearest_station(pp) if rail else {}
	if ms.is_empty():
		_box.add_child(UITheme.label("附近没有地铁站（紫色站牌）。1 号线贯穿北苑—商业街—CBD，2 号线通往中央公园—南岸—动物园。", "DimLabel"))
	else:
		_box.add_child(UITheme.label("📍 %s · 选择目的站（%d 元）" % [str(ms.get("name", "")), int(float(rail.metro.get("fare", 3)))], "", 14, Palette.ACCENT))
		for ln in rail.metro.get("lines", []):
			var ids: Array = (ln.get("stations", []) as Array).map(func(s): return str(s["id"]))
			if not (str(ms["id"]) in ids):
				continue
			var row := HFlowContainer.new()
			row.add_theme_constant_override("h_separation", 6)
			row.add_theme_constant_override("v_separation", 6)
			row.add_child(UITheme.chip(str(ln.get("name", "")), Color.html(str(ln.get("color", "#e03c3c")))))
			for s in ln.get("stations", []):
				if str(s["id"]) == str(ms["id"]):
					continue
				row.add_child(W.button(str(s.get("name", "")), _metro.bind(str(ms["id"]), str(s["id"])), "TabButton"))
			_box.add_child(row)
	# ---- 火车（v7） ----
	var trips: Array = rail.rail.get("trips", []) if rail else []
	if not trips.is_empty():
		_box.add_child(UITheme.label("🚆 火车一日游（需在星湾火车站）", "TitleLabel", 16))
		for t in trips:
			var r2 := W.hbox(8)
			var nm2 := UITheme.label("%s · 约 %d 小时" % [str(t.get("name", "")), int(t.get("hours", 8))], "", 14)
			nm2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r2.add_child(nm2)
			r2.add_child(W.button("💰%d 买票出发" % int(float(t.get("price", 0))), _train.bind(str(t["id"])), "AccentButton"))
			_box.add_child(r2)
	_box.add_child(W.divider())
	# ---- 出租车 ----
	_box.add_child(UITheme.label("🚕 打车（选择目的地）", "TitleLabel", 16))
	_search = LineEdit.new()
	_search.placeholder_text = "搜索地点……"
	_search.text_changed.connect(func(_t): _render_dest(pp))
	_box.add_child(_search)
	var dest := W.vbox(4)
	dest.name = "Dest"
	_box.add_child(dest)
	_render_dest(pp)
	_box.add_child(W.divider())
	# ---- 两轮 ----
	_box.add_child(UITheme.label("🚲 骑行", "TitleLabel", 16))
	var personal: Dictionary = transit.sched.get("personal", {}) if transit else {}
	var owned: Dictionary = transit.sched.get("owned", {}) if transit else {}
	var bs: Dictionary = transit.sched.get("bike_share", {}) if transit else {}
	var r := W.hbox(8)
	r.add_child(W.button("共享单车（开锁 %.1f）" % float(bs.get("unlock", 1.5)), _bike.bind("share"), "ListButton"))
	for k in ["bike", "ebike"]:
		var sp: Dictionary = personal.get(k, {})
		if owned.has(k):
			r.add_child(W.button("骑我的%s（B）" % str(sp.get("name", k)), _bike.bind(k), "AccentButton"))
		else:
			r.add_child(W.button("买%s 💰%d" % [str(sp.get("name", k)), int(float(sp.get("price", 0)))], _buy.bind(k), "ListButton"))
	_box.add_child(r)


func _render_dest(pp: Vector3) -> void:
	var dest := _box.get_node_or_null("Dest")
	if dest == null:
		return
	W.clear(dest)
	var q := _search.text.strip_edges() if _search else ""
	var arr := []
	for b in State.buildings.values():
		if str(b.get("status", "open")) != "open":
			continue
		if q != "" and not (q in str(b.get("name", ""))):
			continue
		var d := Vector2(float(b["x"]) - pp.x, float(b["z"]) - pp.z).length()
		if d < 40:
			continue
		arr.append([d, b])
	arr.sort_custom(func(a, b): return a[0] < b[0])
	var n := 0
	for it in arr:
		var b: Dictionary = it[1]
		var ic := str((State.ftype(str(b.get("kind", ""))).get("appearance", {}) as Dictionary).get("icon", "📍"))
		var btn := W.button("%s  %s   · %d m" % [ic, str(b.get("name", "")), int(it[0])], _taxi.bind(str(b["id"])), "ListButton")
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		dest.add_child(btn)
		n += 1
		if n >= 8:
			break
	# v29.1：城市地标 / 海滨兴趣点（出租车送到最近的服务器建筑门口后，客户端把下车点移到地标入口）
	var Pois = load("res://scripts/world/map_pois.gd")
	var parr := []
	for dst in Pois.destinations():
		if q != "" and not (q in str(dst["name"])):
			continue
		var dp: Vector3 = dst["pos"]
		var dd := Vector2(dp.x - pp.x, dp.z - pp.z).length()
		if dd < 40:
			continue
		parr.append([dd, dst])
	parr.sort_custom(func(a, b): return a[0] < b[0])
	for it2 in parr.slice(0, 6):
		var dst2: Dictionary = it2[1]
		var btn2 := W.button("%s  %s   · %d m" % [str(dst2["icon"]), str(dst2["name"]), int(it2[0])], _taxi_poi.bind(str(dst2["id"])), "ListButton")
		btn2.alignment = HORIZONTAL_ALIGNMENT_LEFT
		dest.add_child(btn2)


signal taxi_poi_requested(poi_id: String)


func _taxi_poi(poi_id: String) -> void:
	visible = false
	taxi_poi_requested.emit(poi_id)


signal metro_requested(frm: String, to: String)
signal train_requested(trip: String)
var rail: Node


func _metro(frm: String, to: String) -> void:
	visible = false
	metro_requested.emit(frm, to)


func _train(trip: String) -> void:
	visible = false
	train_requested.emit(trip)


func _bus(line_id: String) -> void:
	visible = false
	bus_requested.emit(line_id)


func _taxi(dest_id: String) -> void:
	visible = false
	taxi_requested.emit(dest_id)


func _bike(kind: String) -> void:
	visible = false
	bike_requested.emit(kind)


func _buy(kind: String) -> void:
	TownClient.request("bike_buy", {"kind": kind}, func(m):
		State.toast.emit(str(m.get("text", m.get("error", ""))), "ok" if m.get("ok", false) else "error")
		if m.get("ok", false) and transit:
			transit.refresh()
			visible = false)
