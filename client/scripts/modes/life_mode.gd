extends Node
## 生活模式：主人公控制器、驾驶、交互、对话、手机、生活 HUD。与观察者模式（RTS 镜头 + 面板）互相切换。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const PlayerController := preload("res://scripts/player/player_controller.gd")
const VehicleController := preload("res://scripts/vehicle/vehicle_controller.gd")
const LifeHUD := preload("res://scripts/ui/life_hud.gd")
const InteractUI := preload("res://scripts/ui/interact_ui.gd")
const DialogueUI := preload("res://scripts/ui/dialogue_ui.gd")
const PhoneUI := preload("res://scripts/ui/phone_ui.gd")
const CreateUI := preload("res://scripts/ui/create_ui.gd")
const InteriorManager := preload("res://scripts/interior/interior_manager.gd")
const ServiceUI := preload("res://scripts/ui/service_ui.gd")
const Hotbar := preload("res://scripts/ui/hotbar.gd")
const TravelUI := preload("res://scripts/ui/travel_ui.gd")
const Transit := preload("res://scripts/vehicle/transit.gd")
const BikeController := preload("res://scripts/vehicle/bike_controller.gd")
const HandItem := preload("res://scripts/player/hand_item.gd")
const DeepChat := preload("res://scripts/ui/deep_chat.gd")   # v82（C13）：深聊打开时全局按键守卫
const SFX := preload("res://scripts/core/sfx.gd")
const QuestTracker := preload("res://scripts/ui/quest_tracker.gd")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")
const Rail := preload("res://scripts/vehicle/rail.gd")
const StoryUI := preload("res://scripts/ui/story_ui.gd")

var rail: Rail
var story_ui: StoryUI
var _story_marker: MeshInstance3D

var sfx: SFX
var tracker: QuestTracker
var pause_menu: PauseMenu
var npc_chat: NpcChat
const NpcChat := preload("res://scripts/ui/npc_chat.gd")
const MoodletBar := preload("res://scripts/ui/moodlet_bar.gd")
var moodlets: MoodletBar
const HudMode := preload("res://scripts/ui/hud_mode.gd")
const Intro := preload("res://scripts/modes/intro.gd")
var hud_mode: HudMode
var intro: Intro

signal mode_changed(life: bool)

var main: Node3D             # main.gd
var ui_layer: CanvasLayer
var player: CharacterBody3D
var car: CharacterBody3D
var hud: Control
var interact: Control
var dialogue: PanelContainer
var phone: PanelContainer
var creator: Control
var active := false
var _nav_target := Vector3.INF
var _nav_marker: MeshInstance3D
var interior: InteriorManager
var _in_kind := ""
var _in_id := ""
var service_ui: ServiceUI
var hotbar: Hotbar
var travel: TravelUI
var transit: Transit
var bike: CharacterBody3D
var _hold := ""
var _taxi_chat: PanelContainer
var _taxi_line: RichTextLabel


func setup(m: Node3D, layer: CanvasLayer) -> void:
	main = m
	ui_layer = layer
	hud = LifeHUD.new()
	layer.add_child(hud)
	interact = InteractUI.new()
	layer.add_child(interact)
	interact.talk_requested.connect(_talk)
	interact.panel_requested.connect(_on_panel_requested)
	dialogue = DialogueUI.new()
	layer.add_child(dialogue)
	interact.enter_requested.connect(_enter_building)
	interior = InteriorManager.new()
	interior.name = "Interiors"
	m.add_child(interior)
	interior.setup(self, layer)
	interior.focus_changed.connect(_on_interior_focus)
	interior.entered.connect(func(_b): interact.indoor = true)
	interior.exited.connect(func(_b): interact.indoor = false)
	# v4：服务流程 / 快捷栏背包 / 出行
	service_ui = ServiceUI.new()
	layer.add_child(service_ui)
	service_ui.anim_requested.connect(_on_service_anim)
	interact.service_requested.connect(start_service)
	interact.passerby_requested.connect(talk_to_passerby)
	hotbar = Hotbar.new()
	layer.add_child(hotbar)
	hotbar.hold_changed.connect(_set_hold)
	hotbar.used.connect(_on_item_used)
	hotbar.visible = false
	transit = Transit.new()
	transit.name = "Transit"
	m.add_child(transit)
	travel = TravelUI.new()
	layer.add_child(travel)
	travel.transit = transit
	travel.bus_requested.connect(func(l): transit.board_bus(l))
	travel.taxi_requested.connect(func(d): transit.call_taxi(d))
	travel.taxi_poi_requested.connect(func(d): transit.call_taxi_poi(d))
	travel.bike_requested.connect(_ride_bike)
	# v7：地铁 / 火车 / 剧情
	rail = Rail.new()
	rail.name = "Rail"
	m.add_child(rail)
	travel.rail = rail
	travel.metro_requested.connect(func(f, t): rail.ride(f, t))
	travel.train_requested.connect(_train_trip)
	story_ui = StoryUI.new()
	layer.add_child(story_ui)
	story_ui.objective_changed.connect(_on_story_objective)
	transit.ride_ended.connect(func(_p): _close_taxi_chat())
	_build_taxi_chat(layer)
	# v5：音效 / 成长追踪 / 暂停菜单
	sfx = SFX.new()
	sfx.name = "SFX"
	m.add_child(sfx)
	tracker = QuestTracker.new()
	tracker.sfx = sfx
	layer.add_child(tracker)
	tracker.visible = false
	pause_menu = PauseMenu.new()
	pause_menu.sfx = sfx
	pause_menu.observer_requested.connect(exit_to_observer)
	interior.entered.connect(_on_entered_building)
	interior.exited.connect(func(_b): sfx.set_ambience("city", false); sfx.play("door"))
	State.toast.connect(_toast_sound)
	explore_log = load("res://scripts/ui/explore_log.gd").new()
	add_child(explore_log)
	npc_chat = NpcChat.new()
	layer.add_child(npc_chat)
	moodlets = MoodletBar.new()
	moodlets.sfx = sfx
	layer.add_child(moodlets)
	moodlets.visible = false
	npc_chat.closed.connect(func():
		var n = npc_chat.npc_node
		if n and is_instance_valid(n):
			n.set_local_anim(str(n.get_meta("anim0", "idle"))))
	phone = PhoneUI.new()
	layer.add_child(phone)
	layer.add_child(pause_menu)       # 最后加入，保证在最上层
	phone.navigate.connect(_navigate)
	phone.open_panel.connect(_open_observer_panel)
	hud.visible = false
	interact.visible = false
	State.dialogue_line.connect(dialogue.on_line)
	State.server_msg.connect(_on_msg)
	if dialogue.has_signal("closed"):
		dialogue.closed.connect(_end_dialog_framing)
	npc_chat.closed.connect(func(): Music.duck(false))
	add_to_group("life_mode")
	# v11：沉浸 HUD（默认只显示 时间 / 天气、情绪、交互提示）+ 手写开场
	hud_mode = HudMode.new()
	hud_mode.setup(self)
	add_child(hud_mode)
	intro = Intro.new()
	intro.setup(self, layer)
	add_child(intro)
	State.cars_changed.connect(_sync_cars)
	State.hello.connect(_on_hello)


func _on_hello(_d: Dictionary) -> void:
	# 重新连接 / 读档：若已有主人公则直接进入生活模式，否则提示创建
	if player:
		player.queue_free()
		player = null
	if car:
		car.queue_free()
		car = null
	if bike:
		bike.queue_free()
		bike = null
	transit.setup(self)
	if State.player_id != "" and State.agents.has(State.player_id):
		enter()
	elif creator == null:
		_show_creator()


func _show_creator() -> void:
	creator = CreateUI.new()
	ui_layer.add_child(creator)
	creator.created.connect(_on_created)
	creator.cancelled.connect(_on_create_cancelled)


func _on_created() -> void:
	creator.queue_free()
	creator = null
	# 等主人公的 agent_added 到达后进入
	await get_tree().create_timer(0.6).timeout
	enter()


func _on_create_cancelled() -> void:
	creator.queue_free()
	creator = null
	exit_to_observer()


func _on_panel_requested(n: String) -> void:
	if n in ["metro", "train"]:
		travel.toggle(player.global_position)
		return
	# v82：零工 / 我的家面板（人生经营 C4/C5）——打开 life_panels_v82 对应页签
	if n in ["gig", "home"]:
		var lp = main.get_node_or_null("LifePanelsV82")
		if lp and lp.has_method("open_tab"):
			lp.open_tab(n)
		return
	phone.visible = true
	if n == "household":
		phone._set_tab("family")


func _open_observer_panel(n: String) -> void:
	main.hud.panels.open(n)


func enter() -> void:
	if State.player_id == "" or not State.agents.has(State.player_id):
		_show_creator()
		return
	active = true
	var a: Dictionary = State.agents[State.player_id]
	if player == null:
		player = PlayerController.new()
		main.add_child(player)
		player.setup(State.appearance.get(State.player_id, {}), a)
		player.focus_changed.connect(interact.set_focus)
	# 主人公的 AI 表现体隐藏（由控制器替代）
	var ch = main.chars.get(State.player_id)
	if ch:
		ch.visible = false
		ch.set_process(false)
		ch.remove_from_group("characters")
	player.active = true
	player.make_current()
	hud.visible = true
	interact.visible = true
	hotbar.visible = true
	hotbar.refresh()
	tracker.visible = true
	tracker.refresh()
	story_ui.refresh()
	moodlets.visible = true
	TownClient.request("get_view", {"system": "transit", "name": "schedule"}, func(m):
		if m.get("data") is Dictionary:
			rail.build(m["data"], self))
	main.set_observer_ui(false)
	TownClient.send({"type": "control", "active": true})
	TownClient.send({"type": "set_speed", "speed": 1.0})
	mode_changed.emit(true)
	_sync_cars()


func exit_to_observer() -> void:
	if interior.inside:
		await interior.leave()
	active = false
	if player:
		player.active = false
	if car and car.driver:
		_toggle_car()
	if bike and bike.rider:
		bike.leave()
	if transit.riding():
		transit.alight()
	if service_ui.is_active():
		service_ui._cancel()
	hud.visible = false
	interact.visible = false
	dialogue.visible = false
	phone.visible = false
	hotbar.visible = false
	travel.visible = false
	tracker.visible = false
	pause_menu.visible = false
	moodlets.visible = false
	main.rig.cam.current = true
	main.set_observer_ui(true)
	if player:
		main.rig.focus_on(player.global_position, 50.0)
	mode_changed.emit(false)


func toggle() -> void:
	if active:
		exit_to_observer()
	else:
		enter()


func blocking() -> bool:
	return dialogue.visible or phone.visible or interact.is_open() or creator != null or service_ui.is_active() \
		or travel.visible or hotbar.bag_open() or npc_chat.visible


func handle_key(k: int) -> bool:
	if not active:
		return false
	# 服务流程进行中：只处理 Esc（界面自己处理空格等）
	if pause_menu.visible or story_ui.busy():
		return true
	# v82：室内多步骤交互播放中：吞掉除 Esc 外的按键，Esc 取消（§4.3；参照 rail.riding 写法）
	# runner 由 interior_manager 创建（E4）；此处动态取，未创建时为 null，不影响其它模式
	var _ir = interior.get("runner") if interior != null else null
	if _ir != null and _ir.has_method("busy") and _ir.busy():
		if k == KEY_ESCAPE and _ir.has_method("cancel"):
			_ir.cancel()
		return true
	# v82（C13）：深聊窗口打开时吞掉所有按键（M/E 等不触发其它功能）；
	#   Esc 优先级：交互取消（上方 runner）→ 深聊关闭（本段）→ 其它（下方各分支）
	if DeepChat.is_open():
		if k == KEY_ESCAPE:
			DeepChat.request_close()
		return true
	# v17：星湾保卫战进行中：E（载具 / 宝箱）、Esc（撤退）、R / 1~3（武器）交给保卫战
	var inv = main.get("invasion")
	if inv and inv.active and k in [KEY_E, KEY_ESCAPE, KEY_R, KEY_1, KEY_2, KEY_3, KEY_F, KEY_Q]:
		var veh = inv._vehicle
		if veh and is_instance_valid(veh):
			if k == KEY_E:
				veh.leave()
			elif k == KEY_Q and veh._cd_skill <= 0.0:
				veh._skill()
			elif k == KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
			return true
		if k == KEY_E:
			if not inv._try_enter_vehicle():
				inv._try_open_chest()
		elif k == KEY_ESCAPE and inv._vehicle == null:
			inv._finish(false)
		elif inv.gun and inv._vehicle == null and k in [KEY_R, KEY_1, KEY_2, KEY_3]:
			inv.gun.key(k)
		return true
	# v14：山海界里，Q / R / F / Tab / 空格由战斗控制器处理；数字键、骑车、开车、快进禁用
	var mr0 = main.get("realm")
	if mr0 and mr0.active and k in [KEY_Q, KEY_R, KEY_F, KEY_TAB, KEY_SPACE, KEY_B, KEY_T, KEY_J, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6]:
		return true
	# v13：冒险挑战进行中 / 委托弹窗：E / Esc / Y / N 交给挑战运行时
	var adv = main.get("adventure")
	if adv and (adv.active or adv.hud.offer_visible()) and k in [KEY_E, KEY_ESCAPE, KEY_Y, KEY_N]:
		if adv.active and k == KEY_ESCAPE:
			adv._end(false)
		elif adv.active and k == KEY_E and str(adv.spec.get("type", "")) == "treasure":
			adv._try_dig()
		elif not adv.active and k == KEY_Y:
			adv._accept(adv.hud.offer_id())
		elif not adv.active and k == KEY_N:
			adv.hud.hide_offer()
		elif not adv.active and k in [KEY_E, KEY_ESCAPE]:
			return false if k == KEY_E else _hide_offer_and_true(adv)
		return true
	if rail.riding():
		return true
	if npc_chat.visible:
		return k != KEY_TAB
	if service_ui.is_active():
		return k != KEY_TAB
	if transit.riding():
		if k == KEY_E:
			transit.alight()
		elif k == KEY_ESCAPE:
			_close_taxi_chat()
		return true
	# v28：开游艇 / 浮潜 / 冲浪 / 钓鱼中：只放行 E / F / G / B / H / Esc，其余按键吞掉（避免中途骑车、开地图等）
	var bc0 = main.get("beach")
	if bc0 and (bc0.driving_yacht() or bc0.is_busy()):
		if k in [KEY_E, KEY_F, KEY_G, KEY_B]:
			if k == KEY_E:
				bc0.interact()
			else:
				bc0.on_key(k)
			return true
		return k != KEY_ESCAPE
	# v45：剧情关卡进行中：按键优先交给关卡（Esc 放弃）
	var sd = main.get_node_or_null("StoryDirector")
	if sd and sd.active() and not dialogue.visible:
		if sd.key(k):
			return true
	elif sd and k == KEY_E and not dialogue.visible and sd.try_interact():
		return true
	# v42：乘坐摩天轮 / 木马中：只放行 E（下来）
	# v81：CBD 观景台同理
	for rn in ["FunPark", "CBD"]:
		var fp = main.get_node_or_null(rn)
		if fp and fp.riding():
			if k == KEY_E:
				fp.try_interact()
			return true
	# v64：望远镜观星中：E 退出，其余键吞掉（WASD 由 Stargazing 轮询）
	var sg = main.get_node_or_null("Stargazing")
	if sg and sg.using():
		if k == KEY_E:
			sg.try_interact()
		return true
	# v67：街头钢琴坐下中：数字键弹奏、E 起身，其余吞掉
	var pn = main.get_node_or_null("Pianos")
	if pn and pn.using():
		pn.key(k)
		return true
	# v72：跑酷线路进行中：Esc 放弃（其余按键照常：跑酷需要移动 / 跳）
	var cr = main.get_node_or_null("CityRoutes")
	if cr and cr.running() and cr.key(k):
		return true
	if k >= KEY_1 and k <= KEY_6 and not dialogue.visible:
		hotbar.select(k - KEY_1)
		return true
	# v29.2：Z 探索手册（地标 / 展品 / 海滨图鉴 / 印章 / 打卡）；O 仍是任务追踪
	if k == KEY_Z and explore_log:
		explore_log.toggle()
		return true
	# v31：X 召唤 / 收起机器人伙伴
	if k == KEY_X and not interior.inside:
		var bud = main.get_node_or_null("RobotBuddy")
		if bud and not bud.has_meta("parked"):   # 1.2：冒险线停放时小湾不出场
			bud.toggle()
			return true
	# v34：打卡点 / v33：小游戏 / v31：小湾闲聊（E 依次尝试）
	if k == KEY_E and not interior.inside and not dialogue.visible:
		for nn in preload("res://scripts/world/fx_util.gd").E_CHAIN:
			var nd = main.get_node_or_null(nn)
			if nd and not nd.has_meta("parked") and nd.has_method("try_interact") and nd.try_interact():
				return true
	# v28：海滨范围内 F 钓鱼 / G 浮潜 / B 图鉴 优先（出了海滨仍是原有功能）
	if k in [KEY_F, KEY_G, KEY_B] and not interior.inside:
		var bch = main.get("beach")
		if bch and bch.on_key(k):
			return true
	match k:
		KEY_G:
			hotbar.use_selected()
			return true
		KEY_I:
			hotbar.toggle_bag()
			return true
		KEY_TAB:
			return false
		KEY_J:
			if interior.inside:
				State.toast.emit("先出门再选择出行方式", "info")
				return true
			travel.toggle(player.global_position)
			return true
		KEY_K:
			# v17：滑板（1.2：属冒险线 D，停放时不响应）
			if not Tuning.feature("adventure"):
				return false
			if player and player.skateboard and not interior.inside and not player.driving:
				player.skateboard.toggle()
			return true
		KEY_B:
			if not (Tuning.feature("vehicles") or Tuning.feature("bike")):   # 1.2：bike 开关单独放出自行车
				return true
			if bike and bike.rider:
				_leave_bike()
			elif not interior.inside and not (car and car.driver):
				_ride_bike("")
			return true
		KEY_R:
			if bike and bike.rider:
				bike.ring()
				sfx.play("bell")
				return true
		KEY_E:
			if bike and bike.rider:
				_leave_bike()
				return true
			# v27：海滨（游艇上下船 / 排球 / 躺椅 / 冰淇淋 / 沙堡 / 捡海星）
			var bc = main.get("beach")
			if bc and not interior.inside and not dialogue.visible and bc.interact():
				return true
			if dialogue.visible or (car and car.driver) or interior.busy:
				return true
			# v14：山海界（土地庙休息）/ 夜里广场的裂隙（入界）
			var mr = main.get("realm")
			if mr and mr.active:
				mr.interact()
				return true
			if mr and player and mr.rift_near(player.global_position):
				mr.enter()
				return true
			# v17：城市道具（没有居民 / 建筑焦点时）
			var cp = main.get("city_props")
			if cp and not interact.is_open() and interact.kind == "" and not interior.inside and cp.interact():
				return true
			if interact.is_open():
				interact.close_menu()
			elif interior.inside:
				if _in_kind != "":
					interior.activate(_in_kind, _in_id)
			else:
				interact.activate()
			return true
		KEY_F:
			if not Tuning.feature("vehicles"):
				return true
			if interior.inside:
				State.toast.emit("先出门再开车", "info")
				return true
			_toggle_car()
			return true
		KEY_P:
			phone.toggle()
			hud.set_unread(0)
			if phone.visible:
				TownClient.send({"type": "progress_ping", "what": "phone"})
			return true
		KEY_O:
			tracker._toggle()
			return true
		KEY_L:
			var ql = main.get("quest_log")
			if ql:
				ql.toggle()
			return true
		KEY_T:
			TownClient.send({"type": "fast_forward", "minutes": 60})
			return true
		KEY_ESCAPE:
			if dialogue.visible:
				dialogue._close()
			elif travel.visible:
				travel.visible = false
			elif hotbar.bag_open():
				hotbar.toggle_bag()
			elif phone.visible:
				phone.visible = false
			elif interact.is_open():
				interact.close_menu()
			else:
				pause_menu.open()
			return true
	return false


func _hide_offer_and_true(adv) -> bool:
	adv.hud.hide_offer()
	return true


func _enter_building(bid: String) -> void:
	if car and car.driver:
		State.toast.emit("先下车再进去", "info")
		return
	interact.close_menu()
	interior.enter(bid)


func _on_interior_focus(kind: String, id: String, label: String) -> void:
	_in_kind = kind
	_in_id = id
	interact.set_focus(kind, id, label)


func _talk(npc_id: String) -> void:
	interact.close_menu()
	dialogue.open(npc_id)
	sfx.play("click")
	# v11：对话构图（过肩 + 浅景深）+ 互相看向 + 音乐压低
	var npc = main.chars.get(npc_id)
	if player and npc and is_instance_valid(npc):
		player.dialog_target = npc
		player.avatar.look_at_node = npc
		npc.look_at_node = player
		Juice.interact(npc.global_position)
	Music.duck(true)


func _end_dialog_framing() -> void:
	if player:
		var t = player.dialog_target
		if t and is_instance_valid(t):
			t.look_at_node = null
		player.dialog_target = null
		player.avatar.look_at_node = null
	Music.duck(false)


# ------------------------------------------------------------ v7：火车 / 剧情 / 市民 ----
func _train_trip(trip: String) -> void:
	TownClient.request("train_trip", {"trip": trip}, func(m):
		if not m.get("ok", false):
			State.toast.emit(str(m.get("error", "")), "error")
			return
		sfx.play("train")
		# 过场：黑屏 + 旅行文字（本地对白，不推进主线）
		story_ui._local = true
		story_ui._play_scene([{"who": "🚆 " + str(m["trip"].get("name", "")), "role": "narrator", "text": "列车缓缓驶出星湾站……"},
			{"who": "", "role": "narrator", "text": str(m.get("text", ""))},
			{"who": "", "role": "narrator", "text": "傍晚，列车载着你回到了星湾。"}]))


func _on_story_objective(obj: Dictionary) -> void:
	tracker.set_story(story_ui.state)
	# 目标地点：天空中的金色光柱
	if _story_marker == null:
		_story_marker = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.2
		cm.bottom_radius = 1.2
		cm.height = 80.0
		_story_marker.mesh = cm
		var mt := StandardMaterial3D.new()
		mt.albedo_color = ArtStyle.sw("amber", 0.28)
		mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mt.emission_enabled = true
		mt.emission = ArtStyle.sw("amber")
		_story_marker.material_override = mt
		main.add_child(_story_marker)
	_story_npc = str(obj.get("npc", ""))      # 1.2：目标是人时光柱跟着人走（_process 里更新）
	var pos = obj.get("pos")
	_story_marker.visible = pos is Array and (pos as Array).size() == 2
	if _story_marker.visible:
		_story_marker.global_position = Vector3(float(pos[0]), 40.0, float(pos[1]))


## 和街上的路人（城市生活层）说话：升格为 AI 居民后开始对话
func talk_to_passerby(node: Node3D) -> void:
	var look = node.get("look")
	TownClient.request("citizen_promote", {"pos": [node.global_position.x, node.global_position.z], "look": look if look is Dictionary else {}}, func(m):
		if not m.get("ok", false):
			return
		node.visible = false
		var aid := str(m["id"])
		await get_tree().create_timer(0.4).timeout
		_talk(aid))


# ------------------------------------------------------------ 声音（v5） ----
const _AMB := {"cafe": "cafe", "milk_tea": "cafe", "restaurant": "restaurant", "bar": "bar", "library": "library",
	"gym": "gym", "school": "school", "supermarket": "shop", "convenience": "shop", "market": "shop", "boutique": "shop",
	"clinic": "quiet", "hospital": "quiet", "bank": "quiet", "house": "quiet", "apartment": "quiet"}


var explore_log: CanvasLayer
const _STATIC_AMB := {"castle": "quiet", "museum": "quiet", "university": "library", "gallery": "quiet", "expo": "quiet"}


func _on_entered_building(bid: String) -> void:
	# v29：静态地标（城堡 / 博物馆 / 大学 / 美术馆 / 城市展览馆）不在服务器建筑列表里，不上报 enter_building
	if InteriorManager.is_static(bid):
		var skind := str(InteriorManager.STATIC_BUILDINGS.get(bid, {}).get("kind", ""))
		sfx.set_ambience(str(_STATIC_AMB.get(skind, "quiet")), true)
		sfx.play("door")
		return
	var kind := str(State.buildings.get(bid, {}).get("kind", ""))
	sfx.set_ambience(str(_AMB.get(kind, "shop")), true)
	sfx.play("door")
	TownClient.send({"type": "enter_building", "target": bid})


func _toast_sound(_text: String, kind: String) -> void:
	if not active or sfx == null:
		return
	match kind:
		"error":
			sfx.play("error")
		"ok":
			sfx.play("notify")


# ------------------------------------------------------------ 服务流程（v4） ----
func start_service(bid: String, sid: String) -> void:
	interact.close_menu()
	if not interior.inside and interior.can_enter(State.buildings.get(bid, {})):
		# 先走进去，再开始服务
		await interior.enter(bid)
	service_ui.start(bid, sid)


func _on_service_anim(anim: String) -> void:
	if player and player.avatar:
		player.avatar.set_local_anim(anim)
		player.set_meta("anim_lock", anim if anim != "idle" else "")


# ------------------------------------------------------------ 物品（v4） ----
func _set_hold(hold: String) -> void:
	_hold = hold
	if player == null or player.avatar == null:
		return
	var arm = player.avatar.get("_arm_r")
	if not (arm is Node3D):
		return
	var old = arm.get_node_or_null("HandItem")
	if old:
		old.queue_free()
	if hold != "":
		var h := HandItem.build(hold)
		h.position = Vector3(0, -0.62, 0.05)
		arm.add_child(h)


func _on_item_used(_item: String, anim: String) -> void:
	if anim != "" and player and player.avatar:
		player.avatar.set_local_anim(anim)
		player.set_meta("anim_lock", anim)
		get_tree().create_timer(3.0).timeout.connect(func():
			if player:
				player.set_meta("anim_lock", ""))


# ------------------------------------------------------------ 骑行（v4） ----
func _ride_bike(kind: String) -> void:
	if interior.inside or (car and car.driver) or (bike and bike.rider):
		return
	var sched: Dictionary = transit.sched
	var owned: Dictionary = sched.get("owned", {})
	if kind == "":
		kind = "ebike" if owned.has("ebike") else ("bike" if owned.has("bike") else "share")
	var spec: Dictionary = sched.get("personal", {}).get("bike" if kind == "share" else kind, {})
	if kind == "share":
		TownClient.request("bike_rent", {}, func(m):
			if not m.get("ok", false):
				State.toast.emit(str(m.get("error", "")), "error")
				return
			State.toast.emit(str(m.get("text", "")), "ok")
			_mount(kind, spec))
	else:
		if not owned.has(kind):
			State.toast.emit("你还没有%s，按 J 打开出行面板购买，或者骑共享单车" % str(spec.get("name", "自行车")), "error")
			return
		_mount(kind, spec)


func _mount(kind: String, spec: Dictionary) -> void:
	if bike:
		bike.queue_free()
	bike = BikeController.new()
	main.add_child(bike)
	bike.setup(kind, spec, player.global_position, player.avatar.rotation.y)
	bike.exited.connect(_on_bike_exit)
	player.driving = true
	player.collision_layer = 0
	bike.enter(player)
	if kind != "share":
		TownClient.send({"type": "bike_ride", "kind": kind})
	State.toast.emit("🚲 WASD 骑行 · Shift 加速 · R 按铃 · B / E 下车", "info")


func _leave_bike() -> void:
	if bike and bike.rider:
		if bike.speed > 2.0:
			State.toast.emit("先减速（S）", "error")
			return
		bike.leave()


func _on_bike_exit(pos: Vector3, heading: float) -> void:
	player.driving = false
	player.collision_layer = 4
	player.place_safely(Vector3(pos.x, 0.5, pos.z))       # v80：下车落地探测 + 保护
	player.avatar.visible = true
	player.make_current()
	var kind: String = bike.kind
	if kind == "share":
		TownClient.request("bike_return", {}, func(m):
			State.toast.emit(str(m.get("text", "")), "ok"))
		bike.queue_free()
		bike = null
	else:
		TownClient.send({"type": "bike_park", "kind": kind, "pos": [bike.global_position.x, bike.global_position.z]})
		bike.rotation.y = heading


# ------------------------------------------------------------ 出租车聊天（v4） ----
func _build_taxi_chat(layer: CanvasLayer) -> void:
	const UITheme := preload("res://scripts/ui/ui_theme.gd")
	const W := preload("res://scripts/ui/widgets.gd")
	const Palette := preload("res://scripts/core/palette.gd")
	_taxi_chat = PanelContainer.new()
	_taxi_chat.add_theme_stylebox_override("panel", UITheme.panel_box(ArtStyle.sw("black", 0.9), 18, Palette.BORDER_HI, 14))
	_taxi_chat.anchor_left = 0.5
	_taxi_chat.anchor_right = 0.5
	_taxi_chat.anchor_top = 1.0
	_taxi_chat.anchor_bottom = 1.0
	_taxi_chat.offset_left = -330
	_taxi_chat.offset_right = 330
	_taxi_chat.offset_top = -170
	_taxi_chat.offset_bottom = -110
	var v := W.vbox(6)
	_taxi_line = W.rich("", true, 15)
	_taxi_line.custom_minimum_size = Vector2(0, 40)
	v.add_child(_taxi_line)
	var input := LineEdit.new()
	input.placeholder_text = "和司机聊聊……（回车发送，E 下车）"
	input.text_submitted.connect(func(t):
		if t.strip_edges() != "":
			TownClient.request("taxi_talk", {"text": t.strip_edges()}, func(_m): pass)
			_taxi_line.text = "[color=#8fa3b8]司机在想怎么接话 …[/color]"
		input.text = ""
		input.release_focus())
	v.add_child(input)
	_taxi_chat.add_child(v)
	_taxi_chat.visible = false
	layer.add_child(_taxi_chat)
	State.server_msg.connect(func(m):
		if str(m.get("type", "")) == "talk_stream" and str(m.get("channel", "")) == "taxi" and _taxi_chat.visible:
			_taxi_line.text = "[color=#ffd18a][b]%s[/b][/color]  %s" % [str(m.get("name", "")), str(m.get("text", ""))])


func open_taxi_chat(driver_name: String) -> void:
	_taxi_chat.visible = true
	_taxi_line.text = "[color=#ffd18a][b]%s[/b][/color]  您好，去哪儿？哦对，已经看到目的地了，坐稳咯～" % driver_name


func _close_taxi_chat() -> void:
	if _taxi_chat:
		_taxi_chat.visible = false


# ------------------------------------------------------------ 车辆 ----
func _my_car() -> Dictionary:
	return State.car_of(State.player_id)


func _sync_cars() -> void:
	var skip := ""
	var mine := _my_car()
	if not mine.is_empty() and car != null:
		skip = str(mine["id"])
	main.traffic.sync_parked(State.cars, skip)
	if active and not mine.is_empty() and car == null:
		car = VehicleController.new()
		main.add_child(car)
		car.setup(mine, State.vehicle_models.get(str(mine.get("model")), {}))
		car.traffic = main.traffic
		car.exited.connect(_on_car_exit)
		main.traffic.sync_parked(State.cars, str(mine["id"]))


func _toggle_car() -> void:
	if car == null:
		State.toast.emit("你还没有车。可以去汽车销售店买一辆。", "error")
		return
	if car.driver != null:
		if absf(car.speed) > 2.0:
			State.toast.emit("先把车停稳（空格刹车）", "error")
			return
		car.leave()
		return
	if player.global_position.distance_to(car.global_position) > 5.0:
		State.toast.emit("离车太远了（车停在 %s）" % _car_place(), "error")
		return
	player.driving = true
	player.avatar.visible = false
	player.collision_layer = 0
	car.enter(player)


func _car_place() -> String:
	var c := _my_car()
	var at = c.get("parked_at")
	if at != null and State.buildings.has(at):
		return str(State.buildings[at].get("name", ""))
	return "路边"


func _on_car_exit(pos: Vector3, heading: float) -> void:
	player.driving = false
	player.collision_layer = 4
	player.place_safely(Vector3(pos.x, 0.5, pos.z))       # v80：下车落地探测 + 保护
	player.avatar.visible = true
	player.make_current()
	# 停车结算：服务器判断在停车场 / 家 / 路边
	TownClient.request("vehicle_park", {"pos": [car.global_position.x, car.global_position.z], "heading": heading}, _on_parked)


func _on_parked(m: Dictionary) -> void:
	if m.get("ok", false):
		var fee := float(m.get("fee", 0))
		var fine := float(m.get("fine", 0))
		if fine > 0:
			State.toast.emit("🚨 违章停车，罚款 %d 镇币" % int(fine), "error")
		elif fee > 0:
			State.toast.emit("🅿 停车费 %d 镇币" % int(fee), "ok")
	else:
		State.toast.emit(str(m.get("error", "")), "error")


# ------------------------------------------------------------ 导航 ----
func _navigate(p: Vector3) -> void:
	_nav_target = p
	if _nav_marker == null:
		_nav_marker = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.5
		cm.bottom_radius = 1.5
		cm.height = 60.0
		_nav_marker.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = ArtStyle.sw("cyan", 0.25)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.emission_enabled = true
		m.emission = ArtStyle.sw("cyan")
		_nav_marker.material_override = m
		main.add_child(_nav_marker)
	_nav_marker.global_position = p + Vector3(0, 30, 0)
	_nav_marker.visible = true
	State.toast.emit("已标记目的地（天空中的光柱）", "ok")


var _story_npc := ""


func _process(_delta: float) -> void:
	if _story_npc != "" and _story_marker and _story_marker.visible and State.agents.has(_story_npc):
		var ap = State.agents[_story_npc].get("pos")
		if ap is Array and ap.size() >= 2:
			_story_marker.global_position = Vector3(float(ap[0]), 40.0, float(ap[1]))
	if not active or player == null:
		return
	if car and car.driver:
		hud.set_speed(car.kmh(), true)
	elif bike and bike.rider:
		hud.set_speed(bike.kmh(), true)
	else:
		hud.set_speed(0, false)
	var ref: Vector3 = car.global_position if (car and car.driver) else player.global_position
	if _nav_marker and _nav_marker.visible and Vector2(ref.x, ref.z).distance_to(Vector2(_nav_target.x, _nav_target.z)) < 12:
		_nav_marker.visible = false
		State.toast.emit("已到达目的地", "ok")
	hud.set_unread(phone.unread())
	# 对话 / 服务界面打开时隐藏底部快捷栏和交互提示，避免与对话框重叠
	var modal: bool = dialogue.visible or service_ui.is_active() or _taxi_chat.visible or pause_menu.visible or npc_chat.visible \
		or story_ui.busy()
	# v11：沉浸 HUD 接管快捷栏 / 任务 / 小地图的显隐
	hud_mode.update(_delta, modal)
	interact.visible = not (dialogue.visible or npc_chat.visible)
	if Music.forced == "heart" and not story_ui.busy():
		Music.release()
	# 雨声跟随天气
	var wk := str(State.weather.get("kind", ""))
	sfx.set_rain(1.0 if wk == "storm" else (0.7 if wk == "rain" else 0.0))
	# 主人公自身的气泡 / 状态
	var a: Dictionary = State.agents.get(State.player_id, {})
	if not a.is_empty() and Engine.get_process_frames() % 20 == 0:
		player.apply_state(a)
	main.env.target = car if (car and car.driver) else (bike if (bike and bike.rider) else player)
	# 雨天没撑伞：提示一次
	if Engine.get_process_frames() % 600 == 0 and str(State.weather.get("kind", "")) in ["rain", "storm"] and _hold != "umbrella" and not interior.inside:
		State.toast.emit("☔ 下雨了，快捷栏选中雨伞可以撑伞（便利店有卖）", "info")


func _on_msg(m: Dictionary) -> void:
	var t := str(m.get("type"))
	if t == "player_correct" and player:
		player.correct(m.get("pos", [0, 0]))
		return
	if not active:
		return
	# v11：关键时刻的反馈三件套
	match t:
		"life_event":
			match str(m.get("kind", "")):
				"skill":
					Juice.level_up("%s Lv.%d" % [str(m.get("name", "")), int(m.get("level", 0))])
				"moodlet":
					var p := player.global_position + Vector3(0, 2.2, 0) if player else Vector3.ZERO
					Juice.float_text(p, "%s %s" % [str(m.get("icon", "")), str(m.get("name", ""))], ArtStyle.sw("fog_blue"), 44)
				"letter":
					Juice.play("notify")
				"collect":
					Juice.sparkle(player.global_position + Vector3(0, 1.6, 0) if player else Vector3.ZERO)
		"story_event":
			var kind := str(m.get("kind", ""))
			if kind == "scene" and str(m.get("title", "")).begins_with("💗"):
				Juice.heart_moment()
				Music.force("heart")
			elif kind == "objective_done":
				Juice.play("success")
				Juice.sparkle(player.global_position + Vector3(0, 1.8, 0) if player else Vector3.ZERO)
			elif kind == "chapter":
				Juice.shake(0.06, 0.4)
		"progress_event":
			if str(m.get("kind", "")) in ["level", "level_up"]:
				Juice.level_up("升级 Lv.%d" % int(m.get("level", 0)))
			elif str(m.get("kind", "")) == "achievement":
				Juice.play("achievement")
				Juice.hit_stop(0.05)


