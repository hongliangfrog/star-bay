extends Node
## v16 UI 装配与消息路由：任务窗口 / 追踪器 / 拾取窗口 / 角色面板（C）/ 侧边文字 / 世界事件横幅 / 奇遇
##   - 和居民对话时（dialogue 打开），同时询问 saga_talk：有可接支线 → 弹出任务窗口；有 talk 步骤 → 播放对白；是声望商人 → 打开商店
##   - myth_event loot → 拾取窗口；saga_event side_done → 完成窗口（盖章）；bond → 师徒对话
##   - C 键：角色面板

const QuestDialog := preload("res://scripts/ui/quest_dialog.gd")
const Tracker := preload("res://scripts/ui/objective_tracker.gd")
const Loot := preload("res://scripts/ui/loot_window.gd")
const CharPanel := preload("res://scripts/ui/character_panel.gd")
const CombatText := preload("res://scripts/ui/combat_text.gd")
const WorldBanner := preload("res://scripts/ui/world_event_banner.gd")
const Encounter := preload("res://scripts/ui/encounter_ui.gd")
const HudLayout := preload("res://scripts/ui/hud_layout.gd")   # v82（D6b）：HUD 分区（HudZones 独立层）

var main: Node
var quest: QuestDialog
var tracker: Tracker
var loot: Loot
var char_panel: CharPanel
var ctext: CombatText
var banner: WorldBanner
var encounter: Encounter
var _myth_state: Dictionary = {}


func setup(m: Node, layer: CanvasLayer) -> void:
	main = m
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	tracker = Tracker.new()
	# v82（D6b，HudZones 方案落地）：tracker 本体（根 VBox）迁入「TR 右上」区，排在 quest_tracker._card（D6a，索引 1）之后；
	#   主人 = saga_hub 的 root Control（现状无人改其 visible，显隐由内容驱动，follow 后行为一致）。
	#   ⚠ 层级由 saga_layer(6) 变为 HudZones(2)：可能被神话/任务面板盖住，留用户实机确认（见 TODOLIST D6 行）。
	var _trz := HudLayout.zone("TR")
	if _trz != null:
		tracker.custom_minimum_size = Vector2(284, 0)   # v82：保持原宽 ≈302（旧 offset -320~-18），适配 TR 区宽 300
		tracker.size_flags_horizontal = Control.SIZE_SHRINK_END
		_trz.add_child(tracker)
		_trz.move_child(tracker, 2)                     # v82：minimap(0) → 任务卡(1) → 本追踪器(2)
		HudLayout.follow(tracker, root)
	else:
		# 回退：分区未就绪时按原方式挂 root，并恢复旧 anchor（原值见 objective_tracker.gd 注释）
		tracker.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		tracker.offset_left = -320
		tracker.offset_right = -18
		tracker.offset_top = 240
		root.add_child(tracker)
	ctext = CombatText.new()
	root.add_child(ctext)
	banner = WorldBanner.new()
	root.add_child(banner)
	loot = Loot.new()
	root.add_child(loot)
	quest = QuestDialog.new()
	root.add_child(quest)
	char_panel = CharPanel.new()
	root.add_child(char_panel)
	encounter = Encounter.new()
	root.add_child(encounter)
	State.server_msg.connect(_on_msg)
	var life = m.get("life")
	if life and life.get("dialogue") and life.dialogue.has_method("open"):
		# 对话打开时顺带询问支线 / 商人
		life.dialogue.visibility_changed.connect(func():
			if life.dialogue.visible and str(life.dialogue.npc_id) != "":
				_ask(str(life.dialogue.npc_id)))


func _ask(npc: String) -> void:
	if has_meta("parked"):   # 1.2：冒险线停放（服务器无 saga 系统），对话时不再询问支线
		return
	TownClient.request("saga_talk", {"npc": npc}, func(m):
		if not m.get("ok", false):
			return
		match str(m.get("action", "")):
			"offer":
				quest.show_offer(m.get("quest", {}))
			"step":
				var q: Dictionary = m.get("quest", {})
				if str(q.get("status", "")) != "done":
					quest.show_lines(str(q.get("title", "")), m.get("lines", []), func():
						quest.close()
						State.toast.emit("📜 任务更新：%s" % str(q.get("title", "")), "ok"))
		if m.has("vendor") and str(m.get("action", "")) == "":
			TownClient.request("saga_vendor", {"vendor": m["vendor"]}, func(v):
				if v.get("ok", false):
					quest.show_vendor(v)))


func _on_msg(m: Dictionary) -> void:
	match str(m.get("type", "")):
		"myth_state":
			_myth_state = m
			loot.state = m
		"myth_event":
			if str(m.get("kind", "")) == "loot" and m.get("item") is Dictionary:
				TownClient.request("myth_state", {}, func(s):
					if s.get("ok", false):
						loot.state = s
					loot.push(m["item"]))
		"saga_event":
			match str(m.get("kind", "")):
				"side_done":
					quest.show_done("✦ " + str(m.get("title", "")), m.get("lines", []), m.get("rewards", []))
				"bond":
					quest.show_lines("师门 · %s（%d/%d）" % [str(m.get("sect", "")), int(m.get("index", 1)), int(m.get("total", 1))],
						[{"who": str(m.get("who", "")), "role": "npc", "text": str(m.get("text", ""))}], func(): quest.close())
				"epilogue":
					if not m.get("update", false):
						ctext.add("📖 %s 的后日谈已写入山海录" % str(m.get("name", "")), Color("#e0c88a"))
				"buy":
					ctext.add("兑换：%s" % str((m.get("item", {}) as Dictionary).get("name", "")), Color("#ffd166"))


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	var life = main.get("life") if main else null
	if life == null or not life.active:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if k.keycode == KEY_C and not (life.car and life.car.driver):
		char_panel.toggle()
		get_viewport().set_input_as_handled()
