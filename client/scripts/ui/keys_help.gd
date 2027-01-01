extends Control
## 按键速查（v19，F1 开 / 关）：半透明分栏卡片，覆盖生活 / 跑酷 / 载具 / 保卫战 / 战斗 / 系统。
## 不暂停游戏，不拦截除 F1 / Esc 之外的按键。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")

## 1.2 社交版（features.adventure=false）只列有效的键（计划 §4.3）；冒险线打开时用下面完整的 SECTIONS
const SOCIAL_SECTIONS := [
	["🚶 生活", [["WASD", "移动"], ["Shift", "奔跑"], ["Space", "跳"], ["右键拖动", "转视角"], ["E", "对话 / 互动 / 进门 / 坐下"], ["J", "出行（公交 / 地铁 / 出租）"], ["B", "上下自行车"], ["T", "快进 1 小时"], ["I", "背包"]]],
	["💬 居民与手机", [["E → 💬 深聊", "和居民长聊（TA 会记住）"], ["P", "手机：晨报 / 关系 / 约定 / 消息"], ["手机 → 晨报", "每天 6 点，镇上昨天的事（有你）"], ["手机 → 关系", "TA 记得的事、心结、深聊"], ["手机 → 约定", "答应的事，到点要去"], ["M", "人生经营：钱包 / 零工 / 家 / 我的店"]]],
	["⚙ 系统", [["Esc", "返回 / 暂停菜单（存档 / 设置）"], ["F1", "本面板"], ["F12", "照片模式（发星湾圈）"], ["Z", "探索手册"], ["H / Alt", "临时显示完整界面"], ["F9", "虚拟社会观察台"]]],
]
const SECTIONS := [
	["🚶 生活", [["WASD", "移动"], ["Shift", "奔跑"], ["右键拖动", "转视角"], ["E", "对话 / 互动 / 进门"], ["I", "背包"], ["P", "手机"], ["J", "出行"], ["T", "快进 1 小时"]]],
	["🧗 跑酷", [["Space", "跳 / 二段跳 / 蹬墙跳"], ["Space（贴墙）", "攀爬"], ["Ctrl / C", "滑铲（奔跑中）"], ["高处落地", "自动翻滚"], ["K", "滑板 上 / 下"], ["Q（滑板）", "贴边磨杆"]]],
	["🚗 载具", [["F", "上下汽车"], ["B", "上下自行车"], ["H", "鸣笛"], ["E（保卫战）", "上下坦克 / 机甲 / 战机 / 炮台"]]],
	["🛸 保卫战", [["F8", "开始下一潮"], ["左键", "射击"], ["右键", "越肩瞄准"], ["1 / 2 / 3", "切换武器"], ["R", "换弹"], ["Q", "技能 / 载具副武器"], ["U", "星核进阶"], ["Esc", "撤退"]]],
	["⚔ 战斗", [["左键", "轻击（连段）"], ["右键", "重击（按住蓄力）"], ["Space", "闪避（完美闪避触发反击）"], ["Q", "敌人破防：处决 / 否则定身术"], ["R", "法术"], ["F", "喝药"], ["Tab / 中键", "锁定"]]],
	["⚙ 系统", [["Esc", "暂停菜单（存档 / 设置）"], ["F1", "本面板"], ["F9", "虚拟社会观察台（交易所 / 实验 / 投票）"], ["F12", "照片模式"], ["V", "城市信息视图"], ["O", "收起追踪器"], ["H / Alt", "临时显示完整界面"], ["F7", "画风 卡通 / 写实"], ["F10", "性能面板"]]],
	["🧭 探索", [["Z", "探索手册（地标 / 图鉴 / 印章）"], ["X", "召唤机器人伙伴小湾"], ["E", "撸猫 / 喂鸭 / 纸船 / 宝箱 / 委托板 / 夜宵"], ["E（钢琴前）", "坐下，1~8 弹奏"], ["E（望远镜）", "观星，WASD 转动"], ["E（旗帜）", "屋顶跑酷线路计时赛"], ["E（摩天轮入口）", "乘坐摩天轮 / 木马"]]],
]

var _panel: PanelContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UITheme.accent_box(Color(ArtStyle.sw("black"), 0.72), Color(Palette.ACCENT, 0.5), 16, 20, 16))
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -520
	_panel.offset_right = 520
	_panel.offset_top = -260
	_panel.offset_bottom = 260
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := W.vbox(10)
	var head := W.hbox(8)
	head.add_child(UITheme.label("⌨ 按键速查", "HeadLabel", 22))
	head.add_child(W.spacer())
	head.add_child(UITheme.label("F1 / Esc 关闭", "MutedLabel"))
	v.add_child(head)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 26)
	g.add_theme_constant_override("v_separation", 14)
	for sec in (SECTIONS if Tuning.feature("adventure") else SOCIAL_SECTIONS):
		var col := W.vbox(3)
		col.custom_minimum_size = Vector2(310, 0)
		col.add_child(UITheme.label(str(sec[0]), "TitleLabel", 16, Palette.GOLD))
		for kv in sec[1]:
			var r := W.hbox(8)
			var k := UITheme.label(str(kv[0]), "", 13, Palette.ACCENT)
			k.custom_minimum_size = Vector2(118, 0)
			r.add_child(k)
			r.add_child(UITheme.label(str(kv[1]), "", 13))
			col.add_child(r)
		g.add_child(col)
	v.add_child(g)
	_panel.add_child(v)
	add_child(_panel)
	visible = false


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F1:
		toggle()
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_ESCAPE and visible:
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	visible = not visible
	if visible:
		_panel.modulate.a = 0.0
		_panel.scale = Vector2(0.96, 0.96)
		_panel.pivot_offset = _panel.size / 2.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(_panel, "modulate:a", 1.0, 0.15)
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
