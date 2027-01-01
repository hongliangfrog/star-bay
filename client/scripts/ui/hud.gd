extends Control
## HUD 根：布局各区域、提示气泡（toast）、FPS、连接遮罩、快捷键。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const TopBar := preload("res://scripts/ui/top_bar.gd")
const AgentList := preload("res://scripts/ui/agent_list.gd")
const AgentDetail := preload("res://scripts/ui/agent_detail.gd")
const FeedPanel := preload("res://scripts/ui/feed_panel.gd")
const Panels := preload("res://scripts/ui/panels.gd")
const Minimap := preload("res://scripts/ui/minimap.gd")
const Toast := preload("res://scripts/ui/toast.gd")
const FX := preload("res://scripts/ui/fx.gd")
const HudLayout := preload("res://scripts/ui/hud_layout.gd")   # v82：HUD 分区骨架（§6.2）
const BACKDROP := preload("res://shaders/ui_backdrop.gdshader")

signal locate(agent_id: String)
signal jump(pos: Vector3)

var top_bar: TopBar
var agent_list: AgentList
var detail: AgentDetail
var feed: FeedPanel
var panels: Panels
var minimap: Minimap
var _toasts: Toast
var _fps: Label
var _spinner: Label
var _t := 0.0
var _overlay: Control
var _overlay_label: Label
var _news_ticker: PanelContainer
var _ticker_label: Label
var _ticker_queue: Array = []
var _ticker_time := 0.0
var _hidden := false
var hud_layout: Control   # v82：分区骨架（zone() 供 D4~D8 迁移时取容器）


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# v82（S1.3，HudZones 方案）：HudLayout 改由 main 在独立层 HudZones（layer=2，两模式都可见）下创建，本节点不再自建；
	# 兜底：取不到分区（main 未创建时）仍按原方式挂在本 hud 下。
	if HudLayout.zone("TL") == null:
		hud_layout = HudLayout.new()
		hud_layout.name = "HudLayout"
		add_child(hud_layout)
	var margin := 12
	# 顶部
	top_bar = TopBar.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_left = margin
	top_bar.offset_right = -margin
	top_bar.offset_top = margin
	top_bar.open_panel.connect(func(n): panels.open(n))
	add_child(top_bar)
	# 左侧
	agent_list = AgentList.new()
	agent_list.anchor_top = 0
	agent_list.anchor_bottom = 1
	agent_list.offset_left = margin
	agent_list.offset_top = 86
	agent_list.offset_right = margin + 260
	agent_list.offset_bottom = -margin - 214
	add_child(agent_list)
	# 右侧
	detail = AgentDetail.new()
	detail.anchor_left = 1
	detail.anchor_right = 1
	detail.anchor_bottom = 1
	detail.offset_left = -margin - 380
	detail.offset_right = -margin
	detail.offset_top = 86
	detail.offset_bottom = -margin - 214
	add_child(detail)
	# 底部
	feed = FeedPanel.new()
	feed.anchor_top = 1
	feed.anchor_bottom = 1
	feed.anchor_right = 1
	feed.offset_left = margin
	feed.offset_right = -margin - 222
	feed.offset_top = -margin - 200
	feed.offset_bottom = -margin
	feed.locate.connect(func(id): locate.emit(id))
	add_child(feed)
	# 小地图 → v82（§6.2）迁移到 HUD「TR 右上」区顶部
	var mm_panel := W.glass_panel(6, 16)
	# 原 hud 右下角的 anchor/offset（已删，§6.2 允许删除，margin=12）：
	#   anchor_left=anchor_right=anchor_top=anchor_bottom=1; offset_left=-margin-212; offset_right=-margin; offset_top=-margin-212; offset_bottom=-margin
	minimap = Minimap.new()
	minimap.jump.connect(func(p): jump.emit(p))
	mm_panel.add_child(minimap)
	var _mz := HudLayout.zone("TR")
	if _mz != null:
		mm_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
		_mz.add_child(mm_panel)
		HudLayout.follow(mm_panel, self)   # v82（S1.3）：minimap 在独立层，显隐跟随 hud（set_observer_ui 改 hud.visible 触发 visibility_changed）
	else:
		# 回退：分区未就绪时按旧方式挂 hud 右下
		mm_panel.anchor_left = 1
		mm_panel.anchor_right = 1
		mm_panel.anchor_top = 1
		mm_panel.anchor_bottom = 1
		mm_panel.offset_left = -margin - 212
		mm_panel.offset_right = -margin
		mm_panel.offset_top = -margin - 212
		mm_panel.offset_bottom = -margin
		add_child(mm_panel)
	# 重大新闻横幅（金色描边 + 标签 + 标题）
	_news_ticker = PanelContainer.new()
	var nsb := UITheme.outline_box(ArtStyle.sw("black", 0.92), Color(Palette.GOLD, 0.7), 14, 18, 10)
	nsb.shadow_color = Color(Palette.GOLD, 0.25)
	nsb.shadow_size = 18
	_news_ticker.add_theme_stylebox_override("panel", nsb)
	_news_ticker.anchor_left = 0.5
	_news_ticker.anchor_right = 0.5
	_news_ticker.offset_top = 96
	_news_ticker.offset_left = -320
	_news_ticker.offset_right = 320
	_news_ticker.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var nh := W.hbox(12)
	var tag := PanelContainer.new()
	tag.add_theme_stylebox_override("panel", UITheme.flat_box(Palette.GOLD, 6, 8, 2))
	var tl := UITheme.label("快讯", "", 12, Palette.TEXT_DARK)
	tl.add_theme_font_override("font", UITheme.font(900))
	tag.add_child(tl)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nh.add_child(tag)
	_ticker_label = UITheme.label("", "", 15, Palette.GOLD.lightened(0.3))
	_ticker_label.add_theme_font_override("font", UITheme.font(700))
	_ticker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ticker_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nh.add_child(_ticker_label)
	_news_ticker.add_child(nh)
	_news_ticker.visible = false
	_news_ticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_news_ticker)
	# 通知堆栈 → v82 迁移到 HUD「R 右中」区（§6.2）。
	# 原 hud 右上角的 anchor/offset（已删）：anchor_left=anchor_right=1; offset_left=-360; offset_right=-20; offset_top=96; offset_bottom=420
	_toasts = Toast.new()
	var _tz := HudLayout.zone("R")
	if _tz != null:
		_toasts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_toasts.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_tz.add_child(_toasts)
		HudLayout.follow(_toasts, self)   # v82（S1.3）：toast 在独立层，显隐跟随 hud
	else:
		# 回退：分区未就绪时按旧方式挂 hud 右上（保证不丢）
		_toasts.anchor_left = 1
		_toasts.anchor_right = 1
		_toasts.offset_left = -360
		_toasts.offset_right = -20
		_toasts.offset_top = 96
		_toasts.offset_bottom = 420
		add_child(_toasts)
	# FPS
	_fps = UITheme.label("", "DimLabel")
	_fps.position = Vector2(margin + 270, 90)
	_fps.visible = Settings.show_fps
	add_child(_fps)
	# 面板
	panels = Panels.new()
	panels.locate.connect(func(id): locate.emit(id))
	add_child(panels)
	# 启动 / 连接画面：氛围背景 + 大标题 + 加载指示
	_overlay = ColorRect.new()
	var om := ShaderMaterial.new()
	om.shader = BACKDROP
	_overlay.material = om
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ov := W.vbox(14)
	ov.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	ov.grow_horizontal = Control.GROW_DIRECTION_BOTH
	ov.grow_vertical = Control.GROW_DIRECTION_BOTH
	ov.alignment = BoxContainer.ALIGNMENT_CENTER
	var cap := UITheme.label("S T A R B A Y", "CapsLabel", 14, Palette.ACCENT)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(cap)
	var logo := UITheme.label("星湾镇", "DisplayLabel", 84)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	logo.add_theme_color_override("font_shadow_color", Color(Palette.ACCENT, 0.45))
	logo.add_theme_constant_override("shadow_offset_y", 0)
	logo.add_theme_constant_override("shadow_outline_size", 22)
	ov.add_child(logo)
	var sub := UITheme.label("一座会自己生长的 AI 小镇", "", 18, Palette.TEXT_DIM)
	sub.add_theme_font_override("font", UITheme.font(300))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	ov.add_child(gap)
	var lh := W.hbox(10)
	lh.alignment = BoxContainer.ALIGNMENT_CENTER
	_spinner = UITheme.label("◐", "", 18, Palette.ACCENT)
	lh.add_child(_spinner)
	_overlay_label = UITheme.label("正在连接模拟服务器…", "", 14, Palette.TEXT_MUTED)
	lh.add_child(_overlay_label)
	ov.add_child(lh)
	var hint := W.rich("[center][color=#6b7688]如果长时间没有反应，请先启动服务器：[/color]\n[color=#9fb3c8]cd server && uv run python -m town[/color][/center]", true, 13)
	hint.custom_minimum_size = Vector2(520, 0)
	ov.add_child(hint)
	var ob := W.button("⚙  设置", func(): panels.open("settings"), "TabButton")
	ob.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ov.add_child(ob)
	_overlay.add_child(ov)
	add_child(_overlay)
	move_child(panels, get_child_count() - 1)

	State.toast.connect(toast)
	State.news_added.connect(func(n): _ticker("📰 " + str(n.get("title", ""))))
	State.event_added.connect(_on_event)
	State.hello.connect(_on_hello_ui)
	TownClient.disconnected.connect(func(): _overlay.visible = true)
	Settings.changed.connect(func(): _fps.visible = Settings.show_fps)


func _on_event(ev: Dictionary) -> void:
	var imp := int(ev.get("importance", 3))
	if imp >= 7:
		_ticker(str(ev.get("text", "")))


func _ticker(text: String) -> void:
	_ticker_queue.append(text)


var _toast_seen: Dictionary = {}
## 1.2：同一句提示 45 秒内只显示一次（试玩：快进 / 睡觉时「饿肚子」「困倦」每秒刷一条，20 多条连着弹）
func toast(text: String, kind: String = "ok") -> void:
	var now := Time.get_ticks_msec()
	if now - int(_toast_seen.get(text, -100000)) < 45000:
		return
	_toast_seen[text] = now
	if _toast_seen.size() > 200:
		_toast_seen.clear()
	_toasts.push(text, kind)


func _on_hello_ui(_d: Dictionary) -> void:
	if not _overlay.visible:
		return
	var tw := create_tween()
	tw.tween_property(_overlay, "modulate:a", 0.0, 0.6).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(func(): _overlay.visible = false; _overlay.modulate.a = 1.0)
	for n in [top_bar, agent_list, feed]:
		FX.slide_in(n, Vector2(0, -14) if n == top_bar else Vector2(0, 14), 0.4, 0.2)


func _process(delta: float) -> void:
	if _fps.visible:
		_fps.text = "FPS %d · %d 居民" % [Engine.get_frames_per_second(), State.agents.size()]
	if _overlay.visible:
		_t += delta
		_spinner.text = ["◐", "◓", "◑", "◒"][int(_t * 6) % 4]
		_overlay_label.text = "正在连接 %s …（第 %d 次尝试）" % [Settings.server_url, TownClient.attempts()]
	# 新闻滚动
	_ticker_time -= delta
	if _ticker_time <= 0.0:
		if _ticker_queue.is_empty():
			if _news_ticker.visible:
				var tw := create_tween()
				tw.tween_property(_news_ticker, "modulate:a", 0.0, 0.3)
				tw.tween_callback(func(): _news_ticker.visible = false)
			_ticker_time = 0.5
		else:
			_ticker_label.text = str(_ticker_queue.pop_front())
			_news_ticker.visible = true
			FX.slide_in(_news_ticker, Vector2(0, -16), 0.35)
			_ticker_time = 5.0


func is_blocking() -> bool:
	return panels.visible or _overlay.visible


func toggle_hidden() -> void:
	_hidden = not _hidden
	for n in [top_bar, agent_list, feed, minimap.get_parent(), _news_ticker]:
		n.visible = not _hidden
	detail.visible = not _hidden and State.selected != ""


## 鼠标是否在 UI 面板上（用于屏蔽 3D 输入）
func mouse_over_ui() -> bool:
	var p := get_viewport().get_mouse_position()
	for n in [top_bar, agent_list, detail, feed, minimap.get_parent()]:
		if n.visible and n.get_global_rect().has_point(p):
			return true
	return panels.visible


