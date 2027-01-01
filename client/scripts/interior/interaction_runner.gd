extends Node
## v82：室内多步骤交互解释器（§4.3）。挂在室内根节点（interior_manager._root）下。
## 由 interior_manager 在生成热点时创建并 `setup(self)` 绑定；E 触发 `run(script_id, bid)`。
## 用 await 串行执行脚本 steps；每步之前检查 `cancelled`；Esc 调 `cancel()`（已执行的 server 步不回滚）。
## 8 种 step：walk / anim / choose / wait / hold / sit / lie / server / npc。

const W := preload("res://scripts/ui/widgets.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")   # v82（C11）：语义色
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Scripts := preload("res://scripts/interior/interaction_scripts.gd")

var im = null                 # interior_manager（setup 注入；不标注类型以便动态取 _root/_life/life 等成员）
var _steps: Array = []        # 当前脚本的步骤表
var _ctx: Dictionary = {}     # 运行上下文：choice / server / label
var _running := false
var _cancelled := false
var _bid := ""
const WALK_SPD := 2.2         # 主人公在室内的自动步行速度（米/秒）


func setup(mgr) -> void:
	# v82：绑定 interior_manager；重复绑定无害（每次进入同一建筑管理器实例不变）
	im = mgr


func busy() -> bool:
	return _running


func cancel() -> void:
	# v82：Esc 取消；各 await 循环检测 _cancelled 后尽快退出，_finish 负责收尾
	_cancelled = true


func run(script_id: String, bid: String) -> void:
	if _running:
		return
	if script_id == "" or bid == "":
		return
	var reg: Dictionary = Scripts.SCRIPTS
	if not reg.has(script_id):
		return
	var sc: Dictionary = reg[script_id]
	var raw = sc.get("steps", [])
	if not (raw is Array) or (raw as Array).is_empty():
		return
	_steps = raw
	_bid = bid
	_ctx = {"choice": "", "server": str(sc.get("server", "")), "label": str(sc.get("label", ""))}
	_running = true
	_cancelled = false
	for st in _steps:
		if _cancelled:
			break
		if not (st is Dictionary):
			continue
		await _exec(st)
	_finish()


func _exec(st: Dictionary) -> void:
	var do_k := str(st.get("do", ""))
	match do_k:
		"walk":
			await _do_walk(str(st.get("spot", "")))
		"anim":
			await _do_anim(str(st.get("anim", "")), float(st.get("t", 1.0)), str(st.get("say", "")))
		"choose":
			var opts = st.get("options", [])
			await _do_choose(str(st.get("title", "")), opts if opts is Array else [])
		"wait":
			await _do_wait(float(st.get("t", 2.0)), str(st.get("text", "")), bool(st.get("progress", false)))
		"hold":
			_do_hold(str(st.get("item", "")))
		"sit":
			await _do_sit(float(st.get("t", 6.0)), str(st.get("anim", "sit")), false, bool(st.get("progress", false)))
		"lie":
			await _do_sit(float(st.get("t", 6.0)), str(st.get("anim", "sleep")), true, bool(st.get("progress", false)))
		"server":
			await _do_server()
		"npc":
			await _do_npc(str(st.get("role", "staff")), str(st.get("anim", "talk")), str(st.get("say", "")))
		_:
			pass


# ---------------------------------------------------------------- 引用 ====
func _pl():
	# 主人公 CharacterBody3D（im.life.player）；任一环节缺失返回 null
	if im != null and im.life != null:
		return im.life.player
	return null


func _room():
	return im._root if im != null else null


func _ife():
	# InteriorLife（持有 spots / take / release）
	return im._life if im != null else null


# ---------------------------------------------------------------- walk ====
func _do_walk(spot: String) -> void:
	var pl = _pl()
	var root = _room()
	var life = _ife()
	if pl == null or root == null or life == null or spot == "":
		return
	var localp: Vector3 = root.to_local(pl.global_position)
	var s: Dictionary = life.take(spot, pl, localp)   # 取最近空闲点位
	if s.is_empty():
		return                                         # 没有点位就跳过
	var target: Vector3 = root.to_global(s["pos"])
	await _move_to(pl, target, float(s.get("face", INF)))


## 自动走到目标世界坐标：禁用 WASD、驱动位移与朝向，到达后恢复
func _move_to(pl, target: Vector3, face := INF) -> void:
	pl.set_meta("no_input", true)
	pl.set_meta("anim_lock", "walk")
	var av = pl.avatar
	if av != null:
		av.set_local_anim("walk")
	while not _cancelled:
		# v82（C3）：await 后续跑前校验主人公存活，被释放则清理并返回
		if not is_instance_valid(pl):
			return
		var dt := get_process_delta_time()
		var d: Vector3 = target - pl.global_position
		d.y = 0.0
		if d.length() < 0.15:
			break
		var step := minf(WALK_SPD * dt, d.length())
		pl.global_position += d.normalized() * step
		pl.velocity = Vector3.ZERO
		if av != null:
			av.rotation.y = lerp_angle(av.rotation.y, atan2(d.x, d.z), clampf(dt * 10.0, 0.0, 1.0))
		await get_tree().process_frame
	if _cancelled or not is_instance_valid(pl):
		return   # v82（C3）：取消 / 主人公被释放时不再设置残留状态（收尾由 _finish/_exit_tree 负责）
	if av != null and face != INF:
		av.rotation.y = float(face)
	pl.set_meta("anim_lock", "")
	pl.set_meta("no_input", false)


# ---------------------------------------------------------------- anim ====
func _do_anim(anim: String, t: float, say: String) -> void:
	var pl = _pl()
	if pl == null:
		return
	var av = pl.avatar
	if say != "" and av != null and av.has_method("_set_bubble"):
		av._set_bubble(say, State.game_t + maxf(t, 3.0), "say")
	if anim != "":
		pl.set_meta("anim_lock", anim)
		if av != null:
			av.set_local_anim(anim)
	await _wait(t)
	if _cancelled or not is_instance_valid(pl):
		return   # v82（C3）：anim 步 await 后守卫
	pl.set_meta("anim_lock", "")


# ---------------------------------------------------------------- choose ====
func _do_choose(title: String, options: Array) -> void:
	if options.is_empty():
		return
	var layer := CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = ArtStyle.sw("black", 0.5)   # v82（C11）：原硬编码 Color(0,0,0,0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(cc)
	var panel := W.modal_panel()
	cc.add_child(panel)
	var vb := W.vbox(8)
	panel.add_child(vb)
	if title != "":
		vb.add_child(UITheme.label(title, "HeadLabel", 20))
	var flag := {"done": false}
	for opt in options:
		var text := str(opt)
		var b := W.button(text, func():
			if not bool(flag["done"]):
				_ctx["choice"] = text
				flag["done"] = true)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_child(b)
	while not bool(flag["done"]) and not _cancelled:
		await get_tree().process_frame
	if is_instance_valid(layer):
		layer.queue_free()


# ---------------------------------------------------------------- wait ====
func _do_wait(t: float, text: String, progress: bool) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 110
	add_child(layer)
	var box := W.vbox(6)
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.offset_left = -190.0
	box.offset_right = 190.0
	box.offset_top = -150.0
	box.offset_bottom = -72.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(box)
	if text != "":
		box.add_child(UITheme.label(text, "MutedLabel", 14))
	var bar: ProgressBar = null
	if progress:
		bar = ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(360, 14)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(bar)
	var start := Time.get_ticks_msec() / 1000.0
	while not _cancelled:
		var e := Time.get_ticks_msec() / 1000.0 - start
		if progress and bar != null:
			bar.value = clampf(e / maxf(t, 0.01) * 100.0, 0.0, 100.0)
		if e >= t:
			break
		await get_tree().process_frame
	if is_instance_valid(layer):
		layer.queue_free()


# ---------------------------------------------------------------- hold ====
func _do_hold(item: String) -> void:
	var pl = _pl()
	if pl == null:
		return
	var av = pl.avatar
	if av != null and av.has_method("hold"):
		av.hold(item)      # 空字符串 = 放下


# ---------------------------------------------------------------- sit/lie ====
func _do_sit(t: float, anim: String, lie: bool, _progress: bool) -> void:
	var pl = _pl()
	var root = _room()
	var life = _ife()
	if pl == null:
		return
	var tag := "bed" if lie else "seat"
	var s: Dictionary = {}
	if root != null and life != null:
		var localp: Vector3 = root.to_local(pl.global_position)
		s = life.take(tag, pl, localp)
	if s.is_empty():
		await _wait(t)     # 找不到座位 / 床：原地等待（保守，不空坐）
		return
	var target: Vector3 = root.to_global(s["pos"])
	await _move_to(pl, target, float(s.get("face", INF)))
	var node: Node3D = s.get("node")
	if _cancelled or not is_instance_valid(pl):
		return   # v82（C3）：走位 await 后主人公已释放/取消，收尾交给 _finish/_exit_tree
	var fk := str(node.get_meta("fk", "")) if node != null and is_instance_valid(node) else ""
	if im != null and im.has_method("_sit") and node != null:
		im._sit(node, anim, fk)     # 复用 §4.2 的坐下（含 set_seat 高度）
	else:
		pl.set_meta("seated", true)
		pl.set_meta("anim_lock", anim)
		if pl.avatar != null:
			pl.avatar.set_local_anim(anim)
	await _wait(t)
	if not is_instance_valid(pl):
		return   # v82（C3）：坐/躺 await 后主人公被释放，不残留 set_meta 调用
	# 站起
	pl.set_meta("seated", false)
	pl.set_meta("anim_lock", "")
	if pl.avatar != null:
		pl.avatar.set_seat(0.0)
		pl.avatar.set_local_anim("idle")
	if life != null:
		life.release(pl)


# ---------------------------------------------------------------- server ====
func _do_server() -> void:
	var sid := str(_ctx.get("server", ""))
	if sid == "":
		return               # 纯表现脚本：不发服务器请求
	var st := {"done": false}
	TownClient.request("interact", {"target": _bid, "interaction": sid}, func(m):
		st["done"] = true
		if m.get("ok", false):
			State.toast.emit(str(m.get("text", "完成")), "ok")
		else:
			State.toast.emit(str(m.get("error", "做不到")), "error"))
	var guard := 0
	while not bool(st["done"]) and not _cancelled and guard < 600:
		guard += 1
		await get_tree().process_frame   # 最多等约 10 秒，防止服务器无响应卡死


# ---------------------------------------------------------------- npc ====
func _do_npc(role: String, anim: String, say: String) -> void:
	var pl = _pl()
	var target = _nearest_npc(role)
	if target == null or pl == null:
		return
	var d: Vector3 = pl.global_position - target.global_position
	target.rotation.y = atan2(d.x, d.z)   # 转向主人公
	if target.has_method("set_local_anim"):
		target.set_local_anim(anim if anim != "" else "talk")
	if say != "" and target.has_method("_set_bubble"):
		target._set_bubble(say, State.game_t + 6.0, "say")


func _nearest_npc(role: String):
	if im == null:
		return null
	var pl = _pl()
	if pl == null:
		return null
	var arr: Array = im._npcs if im.get("_npcs") != null else []
	var best = null
	var bd := 1e9
	for c in arr:
		if not is_instance_valid(c):
			continue
		if role != "" and str(c.get_meta("npc_role", "")) != role:
			continue
		var dd: float = c.global_position.distance_to(pl.global_position)
		if dd < bd:
			bd = dd
			best = c
	return best


# ---------------------------------------------------------------- 公共 ====
## 等待 t 秒（分帧，可被 cancel 提前打断）
func _wait(t: float) -> void:
	var start := Time.get_ticks_msec() / 1000.0
	while not _cancelled:
		if Time.get_ticks_msec() / 1000.0 - start >= t:
			break
		await get_tree().process_frame


func _finish() -> void:
	# v82：无论正常结束还是取消，统一收尾——恢复输入、动作、座位占用
	_running = false
	_restore_player_v82()
	var pl = _pl()
	if pl != null:
		var life = _ife()
		if life != null:
			life.release(pl)
	_steps = []
	_ctx = {}


## v82（C3）：恢复主人公交互残留状态的公共段（_finish 与 _exit_tree 共用；不改已有函数签名，新函数置末尾）
func _restore_player_v82() -> void:
	var pl = _pl()
	if pl == null or not is_instance_valid(pl):
		return
	pl.set_meta("no_input", false)
	pl.set_meta("anim_lock", "")
	pl.set_meta("seated", false)
	var av = pl.avatar
	if av != null and is_instance_valid(av):
		av.set_seat(0.0)
		if av.has_method("hold"):
			av.hold("")


## v82（C3）：runner 离开场景树（退出室内/切场景）时协程续跑可能被丢弃，
##   在 _exit_tree 兑底：清主人公 no_input meta、放下手持物、set_seat(0.0)。
func _exit_tree() -> void:
	if _running:
		_cancelled = true
		_restore_player_v82()
