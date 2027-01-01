extends Control
## v82 HUD 分区骨架（设计 §6.2，TODOLIST D3）：一个全屏 Control（PRESET_FULL_RECT、mouse_filter=IGNORE），
##   内含 6 个锚定区域容器（外边距取 UITheme.SAFE）。由 hud.gd 创建，对外提供 `static func zone(name)`。
##   把 toast / hotbar / tracker / life_hud 状态 / minimap 迁入对应区域在 D4~D8 逐个进行（本文件只建骨架）。
##   各区域的宽度按 §6.2（TR=300、R=320）；其余区域给出合理的边带尺寸（未实机核验，随迁移项微调）。

const UITheme := preload("res://scripts/ui/ui_theme.gd")

static var _inst: Control = null    # v82：单例引用（hud.gd 创建后置入）

var _zones: Dictionary = {}


func _ready() -> void:
	_inst = self
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()


## 取某个区域的容器；未创建（返回 null）时调用方应自行回退旧挂载方式。
static func zone(name: String) -> Container:
	if _inst == null or not is_instance_valid(_inst):
		return null
	var c = _inst._zones.get(name, null)
	return c as Container


## v82（S1.2）：迁移到独立层的元素，显隐跟随其原主人；主人被释放时元素一起释放。
## 主人自身 visible 变化（如 main.set_observer_ui 改 hud.visible）会触发 visibility_changed，本方法有救。
## 若外部改的是 CanvasLayer.visible（而非本 CanvasItem 自己的），visibility_changed 可能不触发，
##   调用方应 follow 那个 CanvasLayer 下的根 Control（见各迁移行 ⚠）。
static func follow(el: CanvasItem, owner: CanvasItem) -> void:
	if el == null or owner == null:
		return
	var sync := func() -> void:
		if is_instance_valid(el) and is_instance_valid(owner):
			el.visible = owner.is_visible_in_tree()
	owner.visibility_changed.connect(sync)
	owner.tree_exiting.connect(func() -> void:
		if is_instance_valid(el):
			el.queue_free())
	sync.call()


# ================================================================ 构建 ====
func _build() -> void:
	var s := UITheme.SAFE
	var sp := int(UITheme.SP["sm"])
	# TL 左上（主人公状态：钱 / 需求条 / 心情）
	_zones["TL"] = _vbox_anchor(Vector2(0, 0), Vector2(0, 0),
		Vector2(s, s), Vector2(300, 360), sp)
	# TR 右上（小地图 / 任务追踪），宽 300
	# v82 实机修：顶栏（margin12 + 按钮34 + 内衬）底缘约 66，区顶从 SAFE(18) 下移到 72，
	#   否则 layer=2 的小地图磨砂面板会盖住顶栏右端的菜单按钮（看起来"按钮变透明"）；区底同步 +50 保持容量
	_zones["TR"] = _vbox_anchor(Vector2(1, 0), Vector2(1, 0),
		Vector2(-300 - s, 72), Vector2(-s, 470), sp)
	# R 右中（toast 通知，最多 4 条），宽 320
	_zones["R"] = _vbox_anchor(Vector2(1, 0.5), Vector2(1, 0.5),
		Vector2(-320 - s, -160), Vector2(-s, 160), sp)
	# BC 底部中央（交互提示 / 快捷栏）
	_zones["BC"] = _vbox_anchor(Vector2(0.5, 1), Vector2(0.5, 1),
		Vector2(-360, -140), Vector2(360, -s), sp)
	# BL 左下（聊天 / 附近频道）
	_zones["BL"] = _vbox_anchor(Vector2(0, 1), Vector2(0, 1),
		Vector2(s, -220), Vector2(420, -s), sp)
	# C 中央（模态面板：对话 / 商店 / K 面板）
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	_zones["C"] = c


## 以「锚点 + 偏移」建一个 VBox 区域容器。anchor_tl/br 为归一化锚点；off_tl/br 为相对偏移（像素）。
func _vbox_anchor(anchor_tl: Vector2, anchor_br: Vector2, off_tl: Vector2, off_br: Vector2, sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.anchor_left = anchor_tl.x
	v.anchor_top = anchor_tl.y
	v.anchor_right = anchor_br.x
	v.anchor_bottom = anchor_br.y
	v.offset_left = off_tl.x
	v.offset_top = off_tl.y
	v.offset_right = off_br.x
	v.offset_bottom = off_br.y
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	return v
