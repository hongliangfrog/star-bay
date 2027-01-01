extends Control
## 暂停菜单（v5，生活模式 Esc）：继续 / 成就墙 / 设置 / 操作说明 / AI 状态 / 返回观察模式 / 退出游戏。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const FX := preload("res://scripts/ui/fx.gd")
const EvolutionUIScript := preload("res://scripts/ui/evolution_ui.gd")
const CollectionUI := preload("res://scripts/ui/collection_ui.gd")
const SavePanel := preload("res://scripts/ui/save_panel.gd")

signal observer_requested

var sfx: Node
var _panel: PanelContainer
var _content: VBoxContainer
var _tab := "achievements"
var _tabs: HBoxContainer

## 1.2 社交版：只介绍这一版有的功能（试玩截图：还在讲 V 城市视图、F 上下汽车）
const HELP_SOCIAL := [
	["移动", "WASD / 方向键；Shift 奔跑；Space 跳；按住鼠标右键转视角；滚轮缩放"],
	["互动", "E：对话 / 进入建筑 / 坐下 / 使用家具 / 点单"],
	["对话", "直接打字或按 1~9 选择；对话面板里「💬 深聊」和对方长聊，TA 会记住你说的话"],
	["手机", "P：晨报（每天 6 点）/ 关系（TA 记得什么、心结、秘密）/ 约定（答应过的事和邀约）/ 消息 / 地图"],
	["生活", "M：钱包 / 零工 / 我的家 / 我的店；I 背包"],
	["出行", "J 出行面板（公交 / 地铁 / 出租车 / 火车）；B 上下自行车"],
	["剧情", "右上追踪器显示当前目标；天空中的金色光柱指向目的地或要找的人；对白中点击 / 空格继续"],
	["城市", "暂停菜单 →「城市建设」：签请愿、捐款"],
	["时间", "T 快进 1 小时；回家在床边按 E 睡觉"],
	["拍照", "F12 照片模式，回车保存并发到星湾圈"],
]
const HELP := [
	["移动", "WASD / 方向键；Shift 奔跑；按住鼠标右键转视角；滚轮缩放"],
	["互动", "E：对话 / 进入建筑 / 使用家具 / 开始服务流程"],
	["对话", "直接打字（由大模型驱动）或按 1~9 选择选项；Esc 结束"],
	["快捷栏", "1~6 选择物品；G 使用；I 打开背包"],
	["出行", "J 出行面板（地铁 / 火车 / 公交 / 打车 / 共享单车）；B 上下自行车；F 上下汽车；H 鸣笛；R 按铃"],
	["剧情", "右侧追踪器显示当前剧情目标，天空中的金色光柱指向目的地；对白中点击 / 空格继续"],
	["城市", "Esc →「城市建设」：查看市民请愿、签名、捐款，看 AI 居民与市民如何建设城市"],
	["手机", "P 打开手机：消息、地图、日程、家庭"],
	["时间", "T 快进 1 小时"],
	["界面", "O 收起成长追踪器；Tab 切换观察模式；Esc 暂停菜单"],
	["视图", "V 城市信息视图（幸福度 / 地价 / 服务覆盖 / 建设 / 人口密度）"],
	["拍照", "F12 照片模式：自由相机、景深、滤镜，回车保存截图"],
]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = ArtStyle.sw("black", 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_panel = W.modal_panel(22, 24)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -430
	_panel.offset_right = 430
	_panel.offset_top = -300
	_panel.offset_bottom = 300
	var root := W.hbox(18)
	# 左：主按钮
	var left := W.vbox(8)
	left.custom_minimum_size = Vector2(200, 0)
	left.add_child(UITheme.label("⏸ 暂停", "HeadLabel", 24))
	left.add_child(W.divider())
	for it in [["▶  继续游戏", close], ["🏅  成就墙", _set_tab.bind("achievements")], ["⚙  设置", _set_tab.bind("settings")],
			["🌈  我的生活", _set_tab.bind("life")], ] + ([["🌆  城市进化", _set_tab.bind("evolve")]] if Tuning.feature("adventure") else []) + [["🏗  城市建设", _set_tab.bind("city")], ["💾  存档", _set_tab.bind("saves")], ["⌨  操作说明", _set_tab.bind("help")], ["🤖  AI 状态", _set_tab.bind("ai")],
			["👁  观察模式", _observer], ["⏻  退出游戏", _quit]]:
		var b := W.button(it[0], it[1], "ListButton")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 42)
		left.add_child(b)
	root.add_child(left)
	root.add_child(VSeparator.new())
	_content = W.vbox(10)
	var sc := W.scroll(_content)
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(sc)
	_panel.add_child(root)
	add_child(_panel)
	visible = false


func open() -> void:
	visible = true
	FX.pop_in(_panel, 0.22)
	TownClient.send({"type": "pause", "paused": true})
	_set_tab(_tab)


func close() -> void:
	visible = false
	TownClient.send({"type": "pause", "paused": false})


func _observer() -> void:
	close()
	observer_requested.emit()


func _quit() -> void:
	get_tree().quit()


func _unhandled_key_input(ev: InputEvent) -> void:
	if visible and ev is InputEventKey and ev.pressed and not ev.echo and (ev as InputEventKey).keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _set_tab(t: String) -> void:
	_tab = t
	if sfx:
		sfx.play("click")
	W.clear(_content)
	match t:
		"achievements":
			_content.add_child(UITheme.label("加载中……", "DimLabel"))
			TownClient.request("get_view", {"system": "progress", "name": "achievements"}, func(m):
				if _tab == "achievements" and m.get("data") is Dictionary:
					_render_achievements(m["data"]))
		"settings":
			_render_settings()
		"saves":
			SavePanel.render(_content, _set_tab.bind("saves"))
		"help":
			_content.add_child(UITheme.label("⌨ 操作说明", "HeadLabel", 20))
			for h in (HELP if Tuning.feature("adventure") else HELP_SOCIAL):
				var r := W.hbox(12)
				var k := UITheme.label(h[0], "TitleLabel", 14, Palette.ACCENT)
				k.custom_minimum_size = Vector2(70, 0)
				r.add_child(k)
				var d := UITheme.label(h[1], "", 14)
				d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				r.add_child(d)
				_content.add_child(r)
		"life":
			_content.add_child(UITheme.label("加载中……", "DimLabel"))
			TownClient.request("get_view", {"system": "life", "name": "profile"}, func(m):
				if _tab == "life" and m.get("data") is Dictionary:
					CollectionUI.render(_content, m["data"]))
		"evolve":
			_content.add_child(UITheme.label("加载中……", "DimLabel"))
			TownClient.request("get_view", {"system": "evolution", "name": "overview"}, func(m):
				if _tab == "evolve" and m.get("data") is Dictionary:
					EvolutionUIScript.render_page(_content, m["data"], _suggest))
		"city":
			_content.add_child(UITheme.label("加载中……", "DimLabel"))
			TownClient.request("get_view", {"system": "construction", "name": "overview"}, func(m):
				if _tab == "city" and m.get("data") is Dictionary:
					_render_city(m["data"]))
		"ai":
			_content.add_child(UITheme.label("加载中……", "DimLabel"))
			TownClient.request("get_view", {"system": "progress", "name": "ai"}, func(m):
				if _tab == "ai" and m.get("data") is Dictionary:
					_render_ai(m["data"]))


func _render_achievements(d: Dictionary) -> void:
	W.clear(_content)
	var ach: Dictionary = d.get("achievements", {}) if d.get("achievements") is Dictionary else {}
	var head := W.hbox(10)
	head.add_child(UITheme.label("🏅 成就墙", "HeadLabel", 20))
	head.add_child(W.spacer())
	head.add_child(UITheme.label("Lv.%d %s" % [int(d.get("level", 1)), str(d.get("title", ""))], "TitleLabel", 15, Palette.GOLD))
	_content.add_child(head)
	var list: Array = d.get("achievements", []) if d.get("achievements") is Array else []
	var got := 0
	for a in list:
		if a.get("unlocked", false):
			got += 1
	_content.add_child(UITheme.label("已解锁 %d / %d" % [got, list.size()], "DimLabel"))
	var cats := {}
	for a in list:
		var c := str(a.get("cat", "其他"))
		if not cats.has(c):
			cats[c] = []
		cats[c].append(a)
	for c in cats:
		_content.add_child(UITheme.label(str(c), "CapsLabel"))
		var g := GridContainer.new()
		g.columns = 3
		g.add_theme_constant_override("h_separation", 8)
		g.add_theme_constant_override("v_separation", 8)
		for a in cats[c]:
			g.add_child(_ach_card(a))
		_content.add_child(g)


func _ach_card(a: Dictionary) -> Control:
	var on := bool(a.get("unlocked", false))
	var col := Palette.GOLD if on else Palette.TEXT_MUTED
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(176, 78)
	p.add_theme_stylebox_override("panel", UITheme.accent_box(Color(col, 0.10 if on else 0.04), Color(col, 0.7 if on else 0.25), 12, 10, 8))
	p.tooltip_text = str(a.get("desc", "")) + ("\n解锁于 " + str(a.get("time", "")) if on else "")
	var v := W.vbox(2)
	var h := W.hbox(6)
	var ic := UITheme.label(str(a.get("icon", "🏅")) if on else "🔒", "", 20)
	h.add_child(ic)
	var nm := UITheme.label(str(a.get("name", "")), "", 13, Palette.TEXT if on else Palette.TEXT_MUTED)
	nm.add_theme_font_override("font", UITheme.font(600))
	h.add_child(nm)
	v.add_child(h)
	var ds := UITheme.label(str(a.get("desc", "")), "MutedLabel")
	ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(ds)
	var pr = a.get("progress")
	if pr is Array and pr.size() == 2 and not on:
		v.add_child(UITheme.label("%d / %d" % [int(pr[0]), int(pr[1])], "", 12, Palette.ACCENT))
	p.add_child(v)
	return p


func _render_settings() -> void:
	_content.add_child(UITheme.label("⚙ 设置", "HeadLabel", 20))
	# 画质
	var q := W.hbox(8)
	q.add_child(UITheme.label("画质", "TitleLabel", 14))
	q.add_child(W.spacer())
	for i in 3:
		q.add_child(W.button(Settings.QUALITY_NAMES[i], _set_setting.bind("quality", i), "AccentButton" if Settings.quality == i else "TabButton"))
	_content.add_child(q)
	# 音量
	var vol := W.hbox(8)
	vol.add_child(UITheme.label("主音量", "TitleLabel", 14))
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = Settings.master_volume
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(v): Settings.set_value("master_volume", v))
	vol.add_child(s)
	_content.add_child(vol)
	for it in [["show_names", "显示居民名字"], ["show_fps", "显示帧率"], ["glass_blur", "界面毛玻璃效果"], ["auto_camera", "观察模式自动追踪热点"]]:
		var c := CheckButton.new()
		c.text = it[1]
		c.button_pressed = bool(Settings.get(it[0]))
		c.toggled.connect(func(on): Settings.set_value(it[0], on))
		_content.add_child(c)
	# v11：沉浸模式（默认只显示时间 / 情绪 / 交互提示；按 H 或 Alt 临时查看全部）
	var hc := CheckButton.new()
	hc.text = "沉浸模式（界面只保留时间、心情和提示；H / Alt 查看全部）"
	hc.button_pressed = not Tuning.feature("hud_full")
	hc.toggled.connect(func(on): Tuning.features["hud_full"] = not on)
	_content.add_child(hc)
	var mc := CheckButton.new()
	mc.text = "背景音乐"
	mc.button_pressed = Music.enabled
	mc.toggled.connect(func(on):
		Music.enabled = on
		Music.duck(false)
		if not on:
			for p in Music.get_children():
				(p as AudioStreamPlayer).stop()
			Music.cue = "")
	_content.add_child(mc)
	# v14.1：语言
	var lh := W.hbox(8)
	lh.add_child(UITheme.label(I18n.t("settings.language"), "TitleLabel", 14))
	lh.add_child(W.spacer())
	for l in I18n.languages():
		lh.add_child(W.button(str(l[1]), _set_setting.bind("language", str(l[0])), "AccentButton" if Settings.language == str(l[0]) else "TabButton"))
	_content.add_child(lh)
	# v14.1：无障碍
	_content.add_child(UITheme.label("♿ " + I18n.t("settings.access"), "TitleLabel", 15))
	var sh := W.hbox(8)
	sh.add_child(UITheme.label(I18n.t("settings.shake"), "", 13))
	var ss := HSlider.new()
	ss.min_value = 0.0
	ss.max_value = 1.0
	ss.step = 0.1
	ss.value = Settings.shake_scale
	ss.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ss.value_changed.connect(func(v): Settings.set_value("shake_scale", v))
	sh.add_child(ss)
	_content.add_child(sh)
	for it in [["flashes", I18n.t("settings.flashes")], ["slowmo", I18n.t("settings.slowmo")]]:
		var c2 := CheckButton.new()
		c2.text = it[1]
		c2.button_pressed = bool(Settings.get(it[0]))
		c2.toggled.connect(func(on): Settings.set_value(it[0], on))
		_content.add_child(c2)
	var sub := W.hbox(8)
	sub.add_child(UITheme.label(I18n.t("settings.subtitle"), "", 13))
	sub.add_child(W.spacer())
	for k in [1.0, 1.25, 1.5]:
		sub.add_child(W.button("%d%%" % int(k * 100), _set_setting.bind("subtitle_scale", k), "AccentButton" if absf(Settings.subtitle_scale - k) < 0.01 else "TabButton"))
	_content.add_child(sub)
	# v14.1：遥测（默认关闭，只写本地）
	var tc := CheckButton.new()
	tc.text = I18n.t("settings.telemetry")
	tc.button_pressed = Settings.telemetry
	tc.toggled.connect(func(on): Settings.set_value("telemetry", on))
	_content.add_child(tc)
	# v79（1.0）：安全模式（弱机 / 易卡死）：低画质 + 关闭纯装饰系统，重启生效
	var smc := CheckButton.new()
	smc.text = "安全模式（低画质、关闭装饰效果，适合容易卡顿的电脑；重启生效）"
	smc.button_pressed = Settings.safe_mode
	smc.toggled.connect(func(on): Settings.set_value("safe_mode", on))
	_content.add_child(smc)
	_content.add_child(UITheme.label("服务器：%s" % Settings.server_url, "MutedLabel"))
	_content.add_child(UITheme.label("星湾 · 版本 %s" % Settings.VERSION, "MutedLabel"))


func _set_setting(key: String, v) -> void:
	Settings.set_value(key, v)
	_set_tab("settings")


## v7：城市建设——市民概况、请愿（签名 / 捐款）、在建工程进度、建设时间线
func _render_city(d: Dictionary) -> void:
	W.clear(_content)
	_content.add_child(UITheme.label("🏗 城市建设", "HeadLabel", 20))
	var cs: Dictionary = d.get("citizens", {})
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 24)
	for r in [["总人口", str(int(cs.get("total", 0)))], ["市民", str(int(cs.get("count", 0)))],
			["市民失业率", "%.1f%%" % (float(cs.get("unemployment", 0)) * 100)], ["无房市民", str(int(cs.get("homeless", 0)))],
			["市民幸福度", str(cs.get("happiness", 0))], ["空闲地块", str(int(d.get("free_plots", 0)))]]:
		g.add_child(W.stat_row(r[0], r[1]))
	_content.add_child(g)
	_content.add_child(W.divider())
	_content.add_child(UITheme.label("📜 市民请愿", "TitleLabel", 16))
	var pets: Array = d.get("petitions", [])
	if pets.is_empty():
		_content.add_child(UITheme.label("暂时没有请愿。城市出现公共需求缺口时，市民会自发发起。", "DimLabel"))
	for p in pets:
		var st := str(p.get("status", ""))
		var stn: String = {"collecting": "征集签名中", "voting": "议会表决中", "funding": "筹资中", "building": "施工中", "rejected": "未通过", "expired": "已过期"}.get(st, st)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.accent_box(Color(Palette.ACCENT, 0.06), Color(Palette.ACCENT, 0.4), 12, 12, 10))
		var v := W.vbox(4)
		var h := W.hbox(8)
		var t := UITheme.label(str(p.get("title", "")), "TitleLabel", 15)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(t)
		h.add_child(UITheme.chip(stn, Palette.GOLD if st in ["collecting", "funding"] else Palette.TEXT_MUTED))
		v.add_child(h)
		v.add_child(UITheme.label("发起人：市民%s · 「%s」" % [str(p.get("starter", "")), str(p.get("reason", ""))], "DimLabel"))
		var need := maxf(1.0, float(p.get("need_sig", 1)))
		v.add_child(W.need_bar("签名", float(p.get("signatures", 0)) / need * 100.0, Palette.ACCENT))
		if st in ["funding", "voting", "collecting"]:
			var cost := maxf(1.0, float(p.get("cost", 1)))
			v.add_child(W.need_bar("资金", float(p.get("raised", 0)) / cost * 100.0, Palette.GOLD))
		var bh := W.hbox(8)
		bh.add_child(W.spacer())
		if st == "collecting" and not p.get("player_signed", false):
			bh.add_child(W.button("✍ 签名", _petition.bind("petition_sign", str(p["id"]), 0), "AccentButton"))
		if st in ["collecting", "voting", "funding"]:
			for amt in [100, 500, 2000]:
				bh.add_child(W.button("捐 %d" % amt, _petition.bind("petition_donate", str(p["id"]), amt), "TabButton"))
		v.add_child(bh)
		card.add_child(v)
		_content.add_child(card)
	_content.add_child(W.divider())
	_content.add_child(UITheme.label("🚧 在建与已完成的工程", "TitleLabel", 16))
	for s in d.get("sites", []):
		var prog := float(s.get("progress", 1.0))
		var row := W.vbox(2)
		row.add_child(UITheme.label("%s  %s  · %s" % ["✅" if s.get("status") == "done" else "🏗", str(s.get("name", "")), str(s.get("owner_name", ""))], "", 14))
		if s.get("status") != "done":
			row.add_child(W.need_bar("进度", prog * 100.0, Palette.GOOD))
		if str(s.get("why", "")) != "":
			row.add_child(UITheme.label("  原因：" + str(s["why"]), "MutedLabel"))
		_content.add_child(row)
	_content.add_child(W.divider())
	_content.add_child(UITheme.label("🕰 建设时间线", "TitleLabel", 16))
	for e in (d.get("log", []) as Array).slice(0, 12):
		var l := UITheme.label("第 %d 天  %s" % [int(e.get("day", 0)), str(e.get("text", ""))], "", 13)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_content.add_child(l)


func _suggest(text: String) -> void:
	TownClient.request("evolve_suggest", {"text": text}, func(m):
		State.toast.emit(str(m.get("text", m.get("error", ""))), "ok" if m.get("ok", false) else "error")
		_set_tab("evolve"))


func _petition(cmd: String, pid: String, amount: int) -> void:
	TownClient.request(cmd, {"id": pid, "amount": amount}, func(m):
		State.toast.emit(str(m.get("text", m.get("error", ""))), "ok" if m.get("ok", false) else "error")
		if m.get("ok", false) and sfx:
			sfx.play("coin")
		_set_tab("city"))


func _render_ai(d: Dictionary) -> void:
	W.clear(_content)
	_content.add_child(UITheme.label("🤖 AI 运行状态", "HeadLabel", 20))
	var on := bool(d.get("enabled", false))
	_content.add_child(UITheme.chip("大模型已接入（%s）" % str(d.get("provider", "")) if on else "Mock 模式（未接入大模型）", Palette.GOOD if on else Palette.WARN))
	var rows := [
		["模型", "%s / %s" % [str(d.get("model_small", "")), str(d.get("model_large", ""))]],
		["调用次数", str(int(d.get("calls", 0)))],
		["对话流式调用", str(int(d.get("stream_calls", 0)))],
		["成功率", "%.1f%%" % (float(d.get("success_rate", 1.0)) * 100.0)],
		["平均延迟", "%d ms" % int(d.get("latency_ms", 0))],
		["首字延迟", "%d ms" % int(d.get("first_token_ms", 0))],
		["降级（兜底回复）", str(int(d.get("fallbacks", 0)))],
		["失败", str(int(d.get("failures", 0)))],
		["拦截注入输入", str(int(d.get("blocked_input", 0)))],
		["过滤出戏输出", str(int(d.get("filtered_output", 0)))],
	]
	for r in rows:
		_content.add_child(W.stat_row(r[0], r[1]))
	var used := float(d.get("tokens_today", 0))
	var budget := maxf(1.0, float(d.get("budget", 1)))
	_content.add_child(UITheme.label("今日 Token：%d / %d" % [int(used), int(budget)], "TitleLabel", 14))
	var bar := W.need_bar("用量", used / budget * 100.0, Palette.ACCENT)
	_content.add_child(bar)
