extends PanelContainer
## 拾取窗口（v16，对标魔兽）：获得物品时在屏幕右下方弹出一行（品质色边框 + 符号），悬停显示提示框（与已装备对比），
## 点击"装备"直接换上；5 秒后淡出。史诗 / 传说有专属音色和金光。

const P := preload("res://scripts/ui/parchment.gd")
const Tip := preload("res://scripts/ui/item_tooltip.gd")

var _v: VBoxContainer
var _tip: Tip
var state: Dictionary = {}      # myth_state（装备对比用）


func _ready() -> void:
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -340
	offset_right = -20
	offset_top = -380
	offset_bottom = -150
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_v = VBoxContainer.new()
	_v.alignment = BoxContainer.ALIGNMENT_END
	_v.add_theme_constant_override("separation", 6)
	_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_v)
	_tip = Tip.new()
	get_parent().add_child.call_deferred(_tip)


func _equipped_for(slot: String) -> Dictionary:
	var eq: Dictionary = state.get("equip", {})
	var iid = eq.get(slot)
	for it in state.get("bag", []):
		if it.get("id") == iid:
			return it
	return {}


func push(it: Dictionary) -> void:
	var q := str(it.get("quality", "common"))
	var col := Color.html(str(it.get("color", "#ffffff")))
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", P.dark_box(6, 8, col))
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := P.label("%s %s" % [P.quality_mark(q), str(it.get("name", ""))], 15, col, 900)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var eq := Button.new()
	eq.text = "装备"
	eq.pressed.connect(func():
		TownClient.request("myth_equip", {"item": it["id"]}, func(m):
			if m.get("ok", false):
				Juice.play("switch", 1.2)
				State.toast.emit("已装备「%s」" % str(it.get("name", "")), "ok")
				var rl = get_tree().current_scene.get("realm")
				if rl and rl.get("_combat") and m.get("stats") is Dictionary:
					rl._combat.apply_stats(m["stats"], null, null)))
	h.add_child(eq)
	row.add_child(h)
	row.mouse_entered.connect(func(): _tip.show_for(it, _equipped_for(str(it.get("slot", ""))), get_viewport().get_mouse_position()))
	row.mouse_exited.connect(func(): _tip.hide_tip())
	_v.add_child(row)
	Juice.pop_in(row, 0.8)
	if q in ["epic", "legendary"]:
		Juice.play("achievement", 1.0 if q == "epic" else 0.85)
		row.modulate = Color(1.6, 1.4, 1.0)
		row.create_tween().tween_property(row, "modulate", Color.WHITE, 0.8)
	else:
		Juice.play("coin", 1.2)
	get_tree().create_timer(6.0).timeout.connect(func():
		if is_instance_valid(row):
			var tw := row.create_tween()
			tw.tween_property(row, "modulate:a", 0.0, 0.6)
			tw.tween_callback(row.queue_free))
	while _v.get_child_count() > 5:
		_v.get_child(0).queue_free()
