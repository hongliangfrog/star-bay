extends Node3D
## 主场景：组装环境、镜头、小镇、居民、HUD，并把服务器状态同步到 3D 表现。

const TownBuilder := preload("res://scripts/world/town_builder.gd")
const Character := preload("res://scripts/world/character.gd")
const EnvCtl := preload("res://scripts/world/environment_ctl.gd")
const CameraRig := preload("res://scripts/world/camera_rig.gd")
const HUD := preload("res://scripts/ui/hud.gd")
const Traffic := preload("res://scripts/vehicle/traffic.gd")
const LifeMode := preload("res://scripts/modes/life_mode.gd")
const CityLife := preload("res://scripts/world/city_life.gd")
const FutureLayer := preload("res://scripts/world/future_layer.gd")
const EvolutionUI := preload("res://scripts/ui/evolution_ui.gd")
const Overlay := preload("res://scripts/world/overlay.gd")
const PhotoMode := preload("res://scripts/world/photo_mode.gd")

var overlay: Overlay
var photo: PhotoMode
var rooftops: Node3D
var adventure: Node
var invasion: Node
var city_props: Node3D
var beach: Node3D
var _inv_layer: CanvasLayer
var saga_hub: Node
var _saga_layer: CanvasLayer
var realm: Node3D
var quest_markers: Node3D
var zone_banner: Control
var quest_log: Control
var emote_wheel: Control
var _myth_layer: CanvasLayer

var future: FutureLayer
var evolution_ui: EvolutionUI

var env: EnvCtl
## v37~v55 新系统表（挂载 / 室内隐藏 / E 链）统一在 fx_util.gd
const FXU := preload("res://scripts/world/fx_util.gd")
var rig: CameraRig
var town: TownBuilder
var chars_root: Node3D
var hud: HUD
var traffic: Traffic
var life: LifeMode
var city_life: CityLife
var indoor := false
var chars: Dictionary = {}
var _built_quality := -1
var _last_hotspot_t := 0.0
var _season := 0


func _ready() -> void:
	if "--parse-check" in OS.get_cmdline_user_args():
		add_child(load("res://scripts/debug/parse_check.gd").new())
		return
	if "--char-lineup" in OS.get_cmdline_user_args():
		add_child(load("res://scripts/debug/char_lineup.gd").new())
		return
	if "--shader-check" in OS.get_cmdline_user_args():
		add_child(load("res://scripts/debug/shader_check.gd").new())
		return
	add_child(preload("res://scripts/ui/label_fix.gd").new())   # 1.2：自动换行 / 省略号文字被压没的全局修正
	get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	env = EnvCtl.new()
	add_child(env)
	rig = CameraRig.new()
	add_child(rig)
	town = TownBuilder.new()
	town.name = "Town"
	add_child(town)
	chars_root = Node3D.new()
	chars_root.name = "Characters"
	add_child(chars_root)
	traffic = Traffic.new()
	traffic.name = "Traffic"
	add_child(traffic)
	# v11 特性开关：车流随 vehicles 开关
	traffic.visible = Tuning.feature("vehicles")
	if not Tuning.feature("vehicles"):
		traffic.process_mode = Node.PROCESS_MODE_DISABLED
	city_life = CityLife.new()
	city_life.name = "CityLife"
	city_life.setup(Settings.quality)
	add_child(city_life)
	# v30：氛围小生命（萤火虫 / 蝴蝶 / 秋季落叶）
	var amb_life: Node3D = preload("res://scripts/world/ambient_life.gd").new()
	add_child(amb_life)
	amb_life.setup(Settings.quality)
	# v31：机器人伙伴小湾（X 召唤）
	var buddy: Node3D = preload("res://scripts/world/robot_buddy.gd").new()
	add_child(buddy)
	buddy.setup(self)
	# v32：城市节庆（灯笼夜 / 花节 / 周末集市 / 星湾烟火）
	var fest: Node3D = preload("res://scripts/world/festivals.gd").new()
	add_child(fest)
	fest.setup(self)
	# v33：小游戏合集（气球射击 / 博物馆寻徽章 / 快递跑酷）；室内也要运行（寻徽章），不随室内隐藏
	var mg: Node3D = preload("res://scripts/world/minigames.gd").new()
	add_child(mg)
	mg.setup(self)
	# v36：天气事件（雷暴闪电 / 雨后彩虹 / 晨雾 / 路面涟漪）
	var wfx2: Node3D = preload("res://scripts/world/weather_fx.gd").new()
	add_child(wfx2)
	wfx2.setup(self)
	wfx2.set_process(false)          # 由 main._process 在 env.update 之后调用 tick（要叠加在环境参数之上）
	# v34：打卡点（12 处，E 打卡截图 + 明信片）
	var ck: Node3D = preload("res://scripts/world/check_ins.gd").new()
	add_child(ck)
	ck.setup(self)
	# v37~v55：新系统统一挂载（脚本存在才挂；各脚本 setup(main) 内自行命名节点）
	for sp in FXU.EXTRA_SYSTEMS:
		if ResourceLoader.exists(sp):
			# 容错：单个新系统脚本解析失败时跳过，不中断 _ready（否则 HUD / 世界构建都会丢）
			if Settings.safe_mode and sp in Settings.SAFE_SKIP:
				continue
			var scr = load(sp)
			if not (scr is GDScript) or not (scr as GDScript).can_instantiate():
				push_warning("跳过无法加载的系统：%s" % sp)
				continue
			var sysn: Node = scr.new()       # Node3D 或 CanvasLayer（chapter_card）
			add_child(sysn)
			sysn.setup(self)
	# v29：街头机器人（2056 人机共生日常：巡检四足 / 配送无人机 / 夜间清扫 / 陪伴散步）
	var srb: Node3D = preload("res://scripts/world/street_robots.gd").new()
	srb.name = "StreetRobots"
	add_child(srb)
	srb.setup(Settings.quality)
	# v82（收尾轮 S1.1，HudZones 方案）：HUD 分区挂独立 CanvasLayer，两种模式都可见。
	# 修 D5~D7 阻塞根因：人物模式 set_observer_ui(false) 隐藏 hud，挂 hud 分区的人物模式 UI 会被连带隐藏。
	# layer=2 与 life_layer（下方几行）同值：HudZones 先入树，life_mode 的对话/商店等面板（同为 2 层、后入树）绘在 HUD 之上。
	var hud_zones := CanvasLayer.new()
	hud_zones.name = "HudZones"
	hud_zones.layer = 2
	add_child(hud_zones)
	var hl := preload("res://scripts/ui/hud_layout.gd").new()   # v82：HudLayout 改由此处创建（hud.gd 内保留兜底）
	hl.name = "HudLayout"
	hud_zones.add_child(hl)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HUD.new()
	layer.add_child(hud)
	var life_layer := CanvasLayer.new()
	life_layer.layer = 2
	add_child(life_layer)
	life = LifeMode.new()
	add_child(life)
	# v8：城市进化（未来感表现层 + 纪元徽章 / 规划会议纪要），两种模式都可见
	future = FutureLayer.new()
	future.name = "FutureLayer"
	add_child(future)
	future.visible = Tuning.feature("future_layer")
	var evo_layer := CanvasLayer.new()
	evo_layer.layer = 3
	add_child(evo_layer)
	evolution_ui = EvolutionUI.new()
	evo_layer.add_child(evolution_ui)
	# v9：城市信息视图（V）/ 照片模式（F12）
	overlay = Overlay.new()
	overlay.name = "Overlay"
	add_child(overlay)
	overlay.mode_changed.connect(func(mode, title):
		State.toast.emit(("🗺 信息视图：%s（V 切换 / 关闭）" % title) if mode != "" else "🗺 信息视图已关闭", "info"))
	photo = PhotoMode.new()
	photo.name = "PhotoMode"
	add_child(photo)
	# v13：屋顶 / 攀爬点 / 木板桥 / 跳台 + 冒险挑战运行时
	rooftops = preload("res://scripts/world/rooftops.gd").new()
	rooftops.name = "Rooftops"
	add_child(rooftops)
	adventure = preload("res://scripts/adventure/challenge_runner.gd").new()
	adventure.name = "Adventure"
	add_child(adventure)
	var adv_layer := CanvasLayer.new()
	adv_layer.layer = 4
	add_child(adv_layer)
	adventure.setup(self, adv_layer)
	# v14：山海界（战斗 / 神话主线）+ 任务标记 + 任务日志 + 区域提示 + 表情轮盘
	var myth_layer := CanvasLayer.new()
	myth_layer.layer = 5
	add_child(myth_layer)
	realm = preload("res://scripts/combat/realm.gd").new()
	realm.name = "MythRealm"
	add_child(realm)
	quest_markers = preload("res://scripts/ui/quest_markers.gd").new()
	quest_markers.name = "QuestMarkers"
	add_child(quest_markers)
	quest_markers.setup(self)
	zone_banner = preload("res://scripts/ui/zone_banner.gd").new()
	myth_layer.add_child(zone_banner)
	quest_log = preload("res://scripts/ui/quest_log.gd").new()
	myth_layer.add_child(quest_log)
	emote_wheel = preload("res://scripts/ui/emote_wheel.gd").new()
	myth_layer.add_child(emote_wheel)
	_myth_layer = myth_layer
	# v14.1：首次启动须知（AI 内容 / 数据本地 / 遥测可选）
	var fr_layer := CanvasLayer.new()
	fr_layer.layer = 90
	add_child(fr_layer)
	fr_layer.add_child(preload("res://scripts/ui/first_run.gd").new())
	# v16：任务窗口 / 追踪器 / 拾取 / 角色面板（C）/ 侧边文字 / 世界事件 / 奇遇
	var saga_layer := CanvasLayer.new()
	saga_layer.layer = 6
	add_child(saga_layer)
	saga_hub = preload("res://scripts/ui/saga_hub.gd").new()
	saga_hub.name = "SagaHub"
	add_child(saga_hub)
	_saga_layer = saga_layer
	# v17：星湾保卫战 + 滑板 + 城市道具
	invasion = preload("res://scripts/invasion/invasion_manager.gd").new()
	invasion.name = "Invasion"
	add_child(invasion)
	var inv_layer := CanvasLayer.new()
	inv_layer.layer = 6
	add_child(inv_layer)
	_inv_layer = inv_layer
	city_props = preload("res://scripts/world/city_props.gd").new()
	city_props.name = "CityProps"
	add_child(city_props)
	# v27：星湾海岸（东侧海滨：沙滩 / 海浪 / 游艇 / 海洋生物 / 沙滩排球）
	beach = preload("res://scripts/beach/beach.gd").new()
	add_child(beach)
	beach.setup(self)
	# v19：战后受损建筑（冒烟 / 焦黑 / 重建进度）+ 按键速查（F1）
	var war_dmg := preload("res://scripts/world/war_damage.gd").new()
	war_dmg.name = "WarDamage"
	add_child(war_dmg)
	var keys_help := preload("res://scripts/ui/keys_help.gd").new()
	keys_help.name = "KeysHelp"
	inv_layer.add_child(keys_help)
	# v21：微型虚拟社会观察台（F9）
	var sandbox_panel := preload("res://scripts/ui/sandbox_panel.gd").new()
	sandbox_panel.name = "SandboxPanel"
	inv_layer.add_child(sandbox_panel)
	# v12：话语即行动的 3D 反馈（传话光弧 / 心结解开 / 约定 / 送礼）
	var wfx := preload("res://scripts/world/words_fx.gd").new()
	wfx.name = "WordsFX"
	add_child(wfx)
	wfx.setup(self)
	State.map_changed.connect(_on_map_changed)
	# v11：后期（暗角 + 胶片颗粒）
	var post_layer := CanvasLayer.new()
	post_layer.layer = 1
	add_child(post_layer)
	post_layer.add_child(preload("res://scripts/world/post_fx.gd").new())
	env.setup(Settings.quality)
	env.target = rig
	_apply_quality()

	rig.picked.connect(func(id): State.select(id))
	rig.picked_ground.connect(func(_p): pass)
	hud.locate.connect(_locate)
	hud.jump.connect(_on_jump)
	State.hello.connect(_on_hello)
	State.agent_added.connect(_on_agent_added)
	State.agent_updated.connect(_on_agent_updated)
	State.agent_removed.connect(_on_agent_removed)
	State.building_changed.connect(func(b): town.add_or_update_building(b))
	State.weather_changed.connect(func(w): env.set_weather(w))
	State.selection_changed.connect(_on_selected)
	State.event_added.connect(_on_event)
	Settings.changed.connect(_on_settings)
	life.setup(self, life_layer)   # 在 main 的 hello 处理之后连接，保证角色已生成
	# v14：life 就绪后再接山海界（需要 life.player / story_ui）
	realm.setup(self, _myth_layer)
	invasion.setup(self, _inv_layer)
	emote_wheel.setup(life)
	saga_hub.setup(self, _saga_layer)     # v16：需要 life.dialogue
	# 1.2（计划 §5.1）：连上服务器后告诉玩家当前 AI 来自哪个档位，只提示一次
	State.hello.connect(func(_d):
		get_tree().create_timer(4.0).timeout.connect(func():
			var tier := str(State.llm.get("tier", "C" if not State.llm.get("enabled", false) else "A"))
			var msg: String = {"A": "🧠 AI 居民：云端大模型 %s", "B": "🧠 AI 居民：本机模型 %s（离线可用）",
				"C": "🧠 AI 居民：规则模式（没有找到大模型；装好 Ollama 或配置 server.env 后重启即可）"}.get(tier, "")
			if msg != "":
				State.toast.emit(msg % str(State.llm.get("model", "")) if "%s" in msg else msg, "info")), CONNECT_ONE_SHOT)
	if Tuning.feature("adventure"):
		State.hello.connect(func(_d): TownClient.request("myth_start", {}, func(_m): pass))
	else:
		_park_adventure()
	# 1.2：自动试玩（tools/playtest.sh）
	if "--playtest" in OS.get_cmdline_user_args():
		var pt := preload("res://scripts/debug/playtest.gd").new()
		pt.name = "Playtest"
		add_child(pt)
		pt.start(self)
	# v23：冒烟测试（-- --smoke）
	if "--smoke" in OS.get_cmdline_user_args():
		var smoke := preload("res://scripts/debug/smoke.gd").new()
		smoke.name = "Smoke"
		add_child(smoke)
		smoke.start(self)


## 1.2：冒险线停放（features.adventure=false）。节点保留（引用不为 null），隐藏 + 停更 + 打 parked 标记；
## set_indoor 出门时会重新调用，避免 OUTDOOR_ONLY 的恢复逻辑把它们重新打开。
func _park_adventure() -> void:
	var nodes: Array = [_myth_layer, _inv_layer, _saga_layer]
	for nn in FXU.ADVENTURE_NODES:
		nodes.append(get_node_or_null(nn))
	for n in nodes:
		if n == null:
			continue
		n.set_meta("parked", true)
		if "visible" in n:
			n.visible = false
		n.process_mode = Node.PROCESS_MODE_DISABLED


func _apply_quality() -> void:
	var q := Settings.quality
	var fwd := RenderingServer.get_current_rendering_method() == "forward_plus"
	get_viewport().scaling_3d_scale = [0.67, 0.85, 1.0][q]
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q] if not fwd else Viewport.MSAA_DISABLED
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	# v10：Forward+ 下中 / 高画质用 TAA（时间抗锯齿，边缘更干净，与 SDFGI / SSR 配合更好）
	get_viewport().use_taa = fwd and q >= 1
	get_viewport().mesh_lod_threshold = [4.0, 2.0, 1.0][q]


func _on_settings() -> void:
	_apply_quality()
	for c in chars.values():
		c.set_show_name(Settings.show_names)
	if _built_quality != Settings.quality and State.ready_world:
		# 重建环境与小镇以应用画质
		env.queue_free()
		env = EnvCtl.new()
		add_child(env)
		env.setup(Settings.quality)
		env.target = rig
		env.set_weather(State.weather)
		_build_town()


func _on_hello(_d: Dictionary) -> void:
	_build_town()
	for c in chars.values():
		c.queue_free()
	chars.clear()
	for a in State.agents.values():
		_spawn(a)
	env.set_weather(State.weather)


func _on_map_changed() -> void:
	# 新片区开放：重建道路与场景（建筑节点会随之重建）
	_build_town()


## 观察者 UI（RTS 镜头 + 面板）的显隐
func set_observer_ui(on: bool) -> void:
	hud.visible = on
	rig.set_process(on)
	rig.set_process_unhandled_input(on)


## 进入 / 离开建筑内部：隐藏室外世界（室内空间在 y=-500，独立灯光）
func set_indoor(on: bool) -> void:
	indoor = on
	town.visible = not on
	traffic.visible = not on and Tuning.feature("vehicles")
	traffic.process_mode = Node.PROCESS_MODE_DISABLED if (on or not Tuning.feature("vehicles")) else Node.PROCESS_MODE_INHERIT
	chars_root.visible = not on
	city_life.visible = not on
	city_life.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	# v29：街头机器人 / v27：海滨 同样在室内隐藏并停更
	var extras: Array = [beach]
	for nn in FXU.OUTDOOR_ONLY:
		extras.append(get_node_or_null(nn))
	for extra in extras:
		if extra:
			(extra as Node3D).visible = not on
			extra.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	future.visible = not on and Tuning.feature("future_layer")
	rooftops.visible = not on
	rooftops.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	if not Tuning.feature("adventure"):
		_park_adventure()
	if quest_markers:
		quest_markers.visible = not on
	if env.rain:
		env.rain.visible = not on
	if env.snow:
		env.snow.visible = not on
	# v68：出门时重新应用性能调度的休眠列表
	var pg = get_node_or_null("PerfGovernor")
	if pg and not on:
		pg._apply()


func _build_town() -> void:
	_built_quality = Settings.quality
	town.build(State.map, Settings.quality)
	traffic.build(State.map.get("roads", {}), Settings.quality)
	traffic.sync_parked(State.cars, "")
	city_life.setup(Settings.quality)
	city_life.rebuild()
	var era_info = State.city_info.get("era")
	future.setup(State.map, int(era_info.get("era", 0)) if era_info is Dictionary else 0)
	if evolution_ui:
		evolution_ui.sfx = get_tree().get_first_node_in_group("sfx")
		evolution_ui.refresh()
	town.set_season(int(State.time.get("season", 0)), env.snow_cover, env.wet, float(State.weather.get("wind", 0.2)))


func _spawn(a: Dictionary) -> void:
	var aid := str(a["id"])
	if chars.has(aid):
		return
	var c := Character.new()
	chars_root.add_child(c)
	c.add_to_group("characters")
	c.setup(a, State.appearance.get(aid, {}))
	c.set_show_name(Settings.show_names)
	c.set_selected(aid == State.selected)
	chars[aid] = c


func _on_agent_added(a: Dictionary) -> void:
	_spawn(a)


func _on_agent_updated(a: Dictionary) -> void:
	var c = chars.get(str(a["id"]))
	if c:
		c.apply(a)


func _on_agent_removed(aid: String) -> void:
	var c = chars.get(aid)
	if c:
		c.queue_free()
		chars.erase(aid)


func _on_selected(aid: String) -> void:
	for k in chars:
		chars[k].set_selected(k == aid)
	if aid != "" and chars.has(aid):
		rig.follow_node(chars[aid])
	elif aid == "":
		rig.follow = null


func _locate(aid: String) -> void:
	State.select(aid)
	if chars.has(aid):
		var c: Node3D = chars[aid]
		rig.follow_node(c)
		if not c.visible:
			# 在室内：镜头看向所在建筑
			var place = State.agents.get(aid, {}).get("place")
			if place != null and State.buildings.has(place):
				var b: Dictionary = State.buildings[place]
				rig.follow = null
				rig.focus_on(Vector3(float(b["x"]), 0, float(b["z"])), 60.0)


func _on_event(ev: Dictionary) -> void:
	if not Settings.auto_camera or rig.follow != null:
		return
	var imp := int(ev.get("importance", 3))
	if imp < 6:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_hotspot_t < 20.0:
		return
	var place = ev.get("place")
	var actors: Array = ev.get("actors", [])
	if not actors.is_empty() and chars.has(str(actors[0])) and chars[str(actors[0])].visible:
		rig.tour_to(chars[str(actors[0])].global_position)
		_last_hotspot_t = now
	elif place != null and State.buildings.has(place):
		var b: Dictionary = State.buildings[place]
		rig.tour_to(Vector3(float(b["x"]), 0, float(b["z"])))
		_last_hotspot_t = now


func _process(delta: float) -> void:
	if hud == null:          # --parse-check 模式（_ready 提前返回）
		return
	rig.ui_blocking = hud.is_blocking() or get_viewport().gui_get_focus_owner() is LineEdit
	State.set_meta("night", env.night)
	var h := State.hour_f() if State.ready_world else 10.0
	var season := int(State.time.get("season", 0))
	env.update(delta, h, season)
	var wfx_node = get_node_or_null("WeatherFX")
	if wfx_node and not indoor:
		wfx_node.tick(delta)
	town.set_night(env.night)
	town.set_lamps(clampf((env.night - 0.25) / 0.5, 0.0, 1.0))
	if not indoor and town.landmarks != null and is_instance_valid(town.landmarks):
		town.landmarks.update(delta, h, env.night)
	if season != _season or Engine.get_process_frames() % 30 == 0:
		_season = season
		town.set_season(season, env.snow_cover, env.wet, float(State.weather.get("wind", 0.2)))
		# v30：地面云影（白天、有云时；阴天整体已暗，云影减弱）
		if town.ground_mat:
			var cl := float(State.weather.get("cloud", 0.2))
			var day := 1.0 - env.night
			town.ground_mat.set_shader_parameter("cloud_shadow", clampf(cl * 2.2, 0.0, 1.0) * (1.0 - smoothstep(0.7, 1.0, cl)) * day)
			var wv := float(State.weather.get("wind", 0.2))
			town.ground_mat.set_shader_parameter("cloud_speed", 0.002 + wv * 0.01)
	var cur_cam := get_viewport().get_camera_3d()
	var cam_pos: Vector3 = cur_cam.global_position if cur_cam else rig.cam.global_position
	var gt := State.game_t
	var hide_self := life != null and life.active
	for aid in chars:
		var c = chars[aid]
		# 生活模式下主人公由本地控制器显示；服务器同步的表现体必须一直隐藏，否则会出现两个主人公
		if hide_self and aid == State.player_id:
			c.visible = false
			continue
		c.tick(delta, gt, cam_pos)
	hud.minimap.cam_focus = rig.focus_point()
	hud.minimap.cam_yaw = rig.yaw


func _unhandled_input(ev: InputEvent) -> void:
	if hud == null:
		return
	if hud.visible and hud.mouse_over_ui() and ev is InputEventMouse:
		get_viewport().set_input_as_handled()
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var k := (ev as InputEventKey).keycode
		if get_viewport().gui_get_focus_owner() is LineEdit:
			return
		if photo.active:
			return
		if k == KEY_F12:
			photo.toggle()
			return
		# v74：F7 切换画风（卡通 / 写实）
		if k == KEY_F7:
			preload("res://scripts/world/art_preset.gd").toggle(self)
			return
		if k == KEY_V and Tuning.feature("overlay") and not (life.active and life.interior.inside):
			overlay.cycle()
			return
		if k == KEY_TAB and State.ready_world:
			life.toggle()
			return
		if life.handle_key(k):
			return
		if life.active:
			# v13：生活模式下空格是跳跃（暂停改为 Esc → 暂停菜单）
			return
		match k:
			KEY_ESCAPE:
				if hud.panels.visible:
					hud.panels.close()
				else:
					State.select("")
			KEY_SPACE:
				TownClient.send({"type": "pause"})
			KEY_F:
				if State.selected != "" and chars.has(State.selected):
					rig.follow_node(chars[State.selected])
			KEY_H:
				hud.toggle_hidden()
			KEY_N:
				_cycle_agent()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7:
				var speeds := [0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]
				TownClient.send({"type": "set_speed", "speed": speeds[k - KEY_1]})
			KEY_F11:
				var mode := DisplayServer.window_get_mode()
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if mode == DisplayServer.WINDOW_MODE_FULLSCREEN else DisplayServer.WINDOW_MODE_FULLSCREEN)


func _cycle_agent() -> void:
	var ids := State.agents.keys()
	if ids.is_empty():
		return
	ids.sort()
	var i := ids.find(State.selected)
	_locate(str(ids[(i + 1) % ids.size()]))


func _on_jump(p: Vector3) -> void:
	rig.follow = null
	rig.focus_on(p)


