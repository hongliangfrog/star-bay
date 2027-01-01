extends Node
## v71 处决：敌人破防（state == "broken"）时头顶亮起"Q 处决"；3m 内按 Q：
##   小怪 / 精英 → 必杀（剩余血量全部扣除）；Boss → 扣最大血量 15%
##   演出：玩家瞬移到敌人正面 1.2m + hit_stop + 终结特写（小怪用简版：慢动作 + 大字）
## 由 combat_controller 在 Q 键时调用 Execution.try(controller)。每个敌人一次破防只能处决一次。

const FX := preload("res://scripts/world/fx_util.gd")


static func candidate(tree: SceneTree, from: Vector3) -> Node3D:
	var best: Node3D = null
	var bd := 3.0
	for e in tree.get_nodes_in_group("enemies"):
		if not (e is Node3D) or not ("state" in e) or str(e.state) != "broken" or not e.alive:
			continue
		if (e as Node).get_meta("executed", false):
			continue
		var d := (e as Node3D).global_position.distance_to(from)
		if d < bd:
			bd = d
			best = e
	return best


static func try(ctl: Node) -> bool:
	var pl: Node3D = ctl.player
	var e := candidate(pl.get_tree(), pl.global_position)
	if e == null:
		return false
	e.set_meta("executed", true)
	var boss := str(e.spec.get("kind", "")) == "boss"
	var to := pl.global_position - e.global_position
	to.y = 0
	to = to.normalized() if to.length() > 0.01 else Vector3.BACK
	pl.global_position = e.global_position + to * 1.2
	if pl.get("avatar"):
		pl.avatar.rotation.y = atan2(-to.x, -to.z)
	# take_hit 对 broken 状态有 ×1.5 → 预先除掉，保证数值准确
	var dmg: float = (float(e.hp_max) * 0.15 if boss else float(e.hp) + 1.0) / 1.5
	e.take_hit(dmg, 0.0, pl.global_position, true)
	dmg *= 1.5
	var cm = pl.get_tree().get_first_node_in_group("combo_meter")
	if cm:
		cm.hit(e.global_position, dmg, true, true)
		cm.bump(not e.alive)
	if boss or (not e.alive and str(e.spec.get("kind", "")) == "elite"):
		preload("res://scripts/combat/finisher_cam.gd").run(pl.get_tree(), e.global_position, pl.global_position, "处决")
	else:
		Juice.hit_stop(0.12)
		Juice.slowmo(0.4, 0.35)
		Juice.shake(0.35, 0.3)
		Juice.float_text(e.global_position + Vector3(0, 2.6, 0), "处决！", Color(1.0, 0.4, 0.3), 110)
		Juice.play("door", 0.5)
	return true


## 每帧刷新头顶提示（由 combat_controller.step 调用）
static func hint(ctl: Node) -> void:
	var pl: Node3D = ctl.player
	var e := candidate(pl.get_tree(), pl.global_position)
	var lbl: Label3D = ctl.get_meta("exec_lbl") if ctl.has_meta("exec_lbl") else null
	if lbl == null:
		lbl = Label3D.new()
		lbl.text = "Q 处决"
		lbl.font_size = 64
		lbl.pixel_size = 0.008
		lbl.outline_size = 14
		lbl.modulate = Color(1.4, 0.5, 0.35)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		pl.get_tree().current_scene.add_child(lbl)
		ctl.set_meta("exec_lbl", lbl)
	lbl.visible = e != null
	if e:
		var t := Time.get_ticks_msec() / 1000.0
		lbl.global_position = e.global_position + Vector3(0, 3.0 + sin(t * 8.0) * 0.08, 0)
		lbl.scale = Vector3.ONE * (1.0 + 0.1 * sin(t * 12.0))
