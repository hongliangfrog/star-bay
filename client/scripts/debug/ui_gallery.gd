extends Control
## v82 D10（设计 §6.4，TODOLIST D10）：UI 溢出 / 重叠自检场景。
## 把主要面板类型（KPI / 卡片 / 属性行 / 需求条 / 章节标题 / 按钮 / 长文本 / Toast 气泡）各摆一份，
## 填入「超长假数据」——40 字姓名、9 位数金额、超长备注——用于实机在 4 种分辨率下检查是否溢出或重叠。
## 只用共享控件（widgets / ui_theme / palette / fx 的纯 UI 构造），不发起任何服务器请求，可脱机独立运行。
##
## 用法（用户执行，本项不运行）：在编辑器打开 `scenes/debug/ui_gallery.tscn` → 「运行此场景」，
##   再拖动窗口 / 切换分辨率到 1280×720、1600×900、1920×1080、2560×1440 逐档查看。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const W := preload("res://scripts/ui/widgets.gd")
const Toast := preload("res://scripts/ui/toast.gd")

# 超长假数据（§6.4：40 字名字、9 位数金额）
const LONG_NAME := "欧阳锦瑟华年王谢堂前燕飞入寻常百姓家甲乙丙丁戊己庚辛壬癸"   # 约 40 字
const HUGE_MONEY := 987654321.0
const LONG_MEMO := "这是一条用来测试省略号与自动换行是否生效的超长备注文字，应当被裁剪为省略号而不是把相邻控件挤出可视区或换行错位重叠"


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 深色底，方便看卡片描边与溢出
	var bg := ColorRect.new()
	bg.color = ArtStyle.sw("deep_navy", 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var sc := W.scroll(VBoxContainer.new(), false)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(sc)
	var col := sc.get_child(0) as VBoxContainer
	col.add_theme_constant_override("separation", 12)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 16)
	pad.add_theme_constant_override("margin_right", 16)
	pad.add_theme_constant_override("margin_top", 16)
	pad.add_theme_constant_override("margin_bottom", 16)
	col.add_child(pad)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_child(root)

	_build_title(root)
	_build_kpi_row(root)
	_build_long_name_card(root)
	_build_stat_rows(root)
	_build_need_bars(root)
	_build_buttons(root)
	_build_rich_wrap(root)
	_build_toasts(root)


# ------------------------------------------------------------------ 标题 ----
func _build_title(root: VBoxContainer) -> void:
	root.add_child(_cap("① 标题与章节（FS.lg 金色 + 长文本）"))
	var h := W.hbox(8)
	h.add_child(UITheme.label("🏙 星湾镇 · 人生经营 UI 溢出自检", "HeadLabel", int(UITheme.FS["lg"]), Palette.GOLD))
	h.add_child(W.spacer())
	h.add_child(UITheme.label(LONG_NAME, "DimLabel"))
	root.add_child(h)
	root.add_child(W.section("钱包总览", Palette.ACCENT, "9 位数金额测试"))


# ------------------------------------------------------------------ KPI ----
func _build_kpi_row(root: VBoxContainer) -> void:
	root.add_child(_cap("② KPI 卡片：余额 / 存款 / 贷款（金额 9 位）"))
	var row := W.hbox(10)
	row.add_child(W.kpi("余额", W.fmt_money(HUGE_MONEY), Palette.GOLD, "今日 +%s" % W.fmt_money(HUGE_MONEY), "💰"))
	row.add_child(W.kpi("存款", W.fmt_money(HUGE_MONEY * 0.6), Palette.ACCENT, "定期", "🏦"))
	row.add_child(W.kpi("贷款", W.fmt_money(HUGE_MONEY * 0.3), Palette.BAD, "剩余 30 期", "📉"))
	root.add_child(row)


# ------------------------------------------------------------------ 长名卡 ----
func _build_long_name_card(root: VBoxContainer) -> void:
	root.add_child(_cap("③ 居民卡：40 字姓名 + 长备注（应省略号，不挤出布局）"))
	var c := W.card(12, Palette.ACCENT)
	var v := W.vbox(6)
	var head := W.hbox(10)
	var av := W.avatar(LONG_NAME.left(2), Palette.ACCENT, 44)
	head.add_child(av)
	var nb := W.vbox(0)
	nb.add_child(UITheme.label(LONG_NAME, "TitleLabel", 16, Palette.TEXT))
	nb.add_child(UITheme.label("职业：星海首席工程师兼市政顾问委员会常务委员", "MutedLabel"))
	nb.add_child(W.spacer())
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(nb)
	v.add_child(head)
	var memo := UITheme.label(LONG_MEMO, "DimLabel", 13)
	memo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(memo)
	c.add_child(v)
	root.add_child(c)


# ------------------------------------------------------------------ 属性行 ----
func _build_stat_rows(root: VBoxContainer) -> void:
	root.add_child(_cap("④ 属性行 stat_row：左标签省略号、右数值不换行"))
	var box := W.card(10)
	var v := W.vbox(4)
	v.add_child(W.stat_row("人际关系网络活跃度与社区影响力评估指标", "98.7%", Palette.GOOD))
	v.add_child(W.stat_row("今日营业流水（含线上线下全部渠道订单合计）", W.fmt_money(HUGE_MONEY), Palette.GOLD))
	v.add_child(W.stat_row(LONG_NAME, "1234", Palette.TEXT))
	box.add_child(v)
	root.add_child(box)


# ------------------------------------------------------------------ 需求条 ----
func _build_need_bars(root: VBoxContainer) -> void:
	root.add_child(_cap("⑤ 需求条 need_bar：标签 + 进度条 + 数值（长标签挤压进度条而非溢出）"))
	var box := W.card(10)
	var v := W.vbox(6)
	v.add_child(W.need_bar("精力", 72.0))
	v.add_child(W.need_bar("心情愉悦程度与社会归属感综合指标", 55.0))
	box.add_child(v)
	root.add_child(box)


# ------------------------------------------------------------------ 按钮 ----
func _build_buttons(root: VBoxContainer) -> void:
	root.add_child(_cap("⑥ 按钮：长文字应省略号（D2 已在 widgets.button 统一 tooltip 回退）"))
	var row := W.hbox(10)
	var b1 := W.button("立即提交这份包含大量条款与附加说明的开店投资申请")
	b1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b1)
	var b2 := W.button("确定", func(): pass, "PrimaryButton")
	row.add_child(b2)
	root.add_child(row)


# ------------------------------------------------------------------ 富文本 ----
func _build_rich_wrap(root: VBoxContainer) -> void:
	root.add_child(_cap("⑦ 富文本 RichTextLabel：fit_content + 自动换行，应撑高不溢出"))
	var box := W.card(10)
	var r := W.rich("", true, 13)
	r.text = "[b]每日目标[/b]\n" + LONG_MEMO + "\n" + LONG_NAME
	box.add_child(r)
	root.add_child(box)


# ------------------------------------------------------------------ Toast ----
func _build_toasts(root: VBoxContainer) -> void:
	root.add_child(_cap("⑧ Toast 气泡：长文本 + 各类型着色（右侧 320 宽区）"))
	var holder := W.card(6)
	var stack := Toast.new()
	stack.custom_minimum_size = Vector2(0, 160)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_child(stack)
	stack.push("获得工资 %s，已入账" % W.fmt_money(HUGE_MONEY), "money")
	stack.push(LONG_NAME, "quest")
	stack.push(LONG_MEMO, "info")
	stack.push("操作失败：" + LONG_MEMO.substr(0, 30), "error")
	root.add_child(holder)


# ------------------------------------------------------------------ 小节题注 ----
func _cap(text: String) -> Control:
	return UITheme.label(text, "CapsLabel", 12, Palette.TEXT_MUTED)
