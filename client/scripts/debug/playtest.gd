extends Node
## 1.2 自动试玩（tools/playtest.sh，客户端参数 --playtest --playtest-out=<目录>）：按新玩家的路线走主线，
## 每个目标尽量用真实操作完成（瞬移到门口、进门、对话、深聊、手机），走不通的才用 debug_track 并在报告里标「debug」。
## 每步：截图 + 贴地检测 + 屏幕上的提示（toast）记录。最后跳到第二天看晨报、回邀约。产出 report.json + NN_*.png。
var main: Node
var out := ""
var steps: Array = []
var toasts: Array = []
var msgs: Dictionary = {}
var _n := 0
var _t0 := 0


func start(m: Node) -> void:
	main = m
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--playtest-out="):
			out = a.substr(15)
	if out == "":
		out = OS.get_user_data_dir().path_join("playtest")
	DirAccess.make_dir_recursive_absolute(out)
	State.toast.connect(func(t, k): toasts.append({"t": _sec(), "kind": k, "text": t}))
	State.server_msg.connect(func(mm): msgs[str(mm.get("type", ""))] = int(msgs.get(str(mm.get("type", "")), 0)) + 1)
	_t0 = Time.get_ticks_msec()
	_run.call_deferred()


func _sec() -> float:
	return (Time.get_ticks_msec() - _t0) / 1000.0


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _tap(k: Key) -> void:
	for on in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = on
		Input.parse_input_event(ev)
		await get_tree().process_frame


func _req(type: String, payload: Dictionary = {}) -> Dictionary:
	var box := {"m": {}, "done": false}
	TownClient.request(type, payload, func(m):
		box["m"] = m
		box["done"] = true)
	var t := 0.0
	while not box["done"] and t < 15.0:
		await _wait(0.1)
		t += 0.1
	return box["m"]


func _shot(tag: String) -> String:
	_n += 1
	await get_tree().process_frame
	await get_tree().process_frame
	var f := "%02d_%s.png" % [_n, tag]
	get_viewport().get_texture().get_image().save_png(out.path_join(f))
	return f


func _life():
	return main.get("life")


func _player() -> Node3D:
	var l = _life()
	return l.player if l else null


## 脚下地面：从头顶往下打 6 m 射线，返回 主人公 y - 地面 y（负数 = 陷进地里；NAN = 下面没有地）
func _floor_gap() -> float:
	var p := _player()
	if p == null:
		return NAN
	var space := p.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 1.5, p.global_position + Vector3.DOWN * 4.5)
	if p is CollisionObject3D:
		q.exclude = [(p as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	return NAN if hit.is_empty() else p.global_position.y - float(hit["position"].y)


func _record(name: String, ok: bool, how: String, note := "", shot := true) -> void:
	var f := await _shot(name) if shot else ""
	var fg := _floor_gap()
	var r := {"step": name, "ok": ok, "how": how, "note": note, "t": snappedf(_sec(), 0.1), "shot": f,
		"floor_gap": snappedf(fg, 0.01) if not is_nan(fg) else null, "fps": Engine.get_frames_per_second(),
		"toasts": toasts.slice(maxi(0, toasts.size() - 4)).map(func(x): return x["text"])}
	steps.append(r)
	print("[PLAYTEST] %s %s (%s) %s gap=%s fps=%d" % [name, "OK" if ok else "FAIL", how, note, str(r["floor_gap"]), int(r["fps"])])


func _story() -> Dictionary:
	var l = _life()
	return l.story_ui.state if l and l.story_ui else {}


func _objective() -> Dictionary:
	var o = _story().get("objective")
	return o if o is Dictionary else {}


## 剧情对白 / 抉择：逐句按空格推进，第一句截图；抉择选第一个
func _drain_scenes() -> void:
	var l = _life()
	var guard := 0
	var cc = main.get_node_or_null("ChapterCard")
	while cc and cc._panel.visible and guard < 10:      # 章节结算卡：截一张，按空格关
		guard += 1
		if guard == 1:
			await _record("chapter_card", true, "ui", cc._txt.get_parsed_text().substr(0, 50))
		await _tap(KEY_SPACE)
		await _wait(0.8)
	guard = 0
	while l.story_ui.busy() and guard < 60:
		guard += 1
		if l.story_ui._choice.visible:
			await _record("choice", true, "ui", str(l.story_ui._choice_box.get_child(1).text) if l.story_ui._choice_box.get_child_count() > 1 else "")
			l.story_ui._choose(0)
		else:
			if guard == 1:
				await _record("scene", true, "ui", l.story_ui._text.get_parsed_text().substr(0, 40))
			await _tap(KEY_SPACE)
		await _wait(0.6)


## 像坐出租车一样过去：每 0.3 秒按 taxi 速度（服务器校验上限 40 m/s）推进一段并上报位置，
## 不能直接瞬移（服务器会下发 player_correct 拉回去）。最后落地等物理稳定。
func _teleport_near(pos: Array, off := 4.0) -> void:
	var p := _player()
	if p == null or pos.size() < 2:
		return
	var goal := Vector2(float(pos[0]), float(pos[1]) + off)
	var cur := Vector2(p.global_position.x, p.global_position.z)
	var guard := 0
	p.set_meta("indoor", true)        # 途中别让 player_controller 按 walk 上报（会被服务器判超速拉回）
	while cur.distance_to(goal) > 1.0 and guard < 400:
		guard += 1
		cur = cur.move_toward(goal, 14.0)
		# 途中只给服务器报位置；客户端不跟着挪（途经河面会被防掉水逻辑拉回岸上）
		TownClient.send({"type": "player_pos", "pos": [snappedf(cur.x, 0.01), snappedf(cur.y, 0.01)], "heading": 0.0, "mode": "taxi", "anim": "sit", "debug_tp": true})
		await _wait(0.3)
	p.set_meta("indoor", false)
	p.global_position = Vector3(goal.x, p.global_position.y + 1.5, goal.y)
	if "velocity" in p:
		p.velocity = Vector3.ZERO
	await _wait(2.5)
	TownClient.send({"type": "player_pos", "pos": [snappedf(p.global_position.x, 0.01), snappedf(p.global_position.z, 0.01)], "heading": 0.0, "mode": "walk", "anim": "idle", "debug_tp": true})
	await _wait(1.0)


func _nearest_resident(prefer := "") -> String:
	if prefer != "" and State.agents.has(prefer):
		return prefer
	var p := _player()
	var best := ""
	var bd := 1e9
	for id in State.agents:
		if id == State.player_id:
			continue
		var a: Dictionary = State.agents[id]
		var pos = a.get("pos")
		if pos is Array and pos.size() >= 2 and p:
			var d := Vector2(float(pos[0]), float(pos[1])).distance_to(Vector2(p.global_position.x, p.global_position.z))
			if d < bd:
				bd = d
				best = id
	return best


func _do_objective(o: Dictionary) -> String:
	var l = _life()
	var trig := str(o.get("trigger", ""))
	var at = o.get("at")
	match trig:
		"goto":
			await _teleport_near(o.get("pos", []))
			return "ui"
		"enter":
			if o.get("pos") is Array:
				await _teleport_near(o["pos"])
			l._enter_building(str(at))
			await _wait(4.0)
			await _record("indoor_%s" % str(at), true, "ui")
			if l.interior.inside:
				l.interior.leave()
				await _wait(2.5)
			return "ui"
		"talk", "talk_to":
			var who := ""
			if o.has("npc"):
				who = str(o["npc"])
			else:
				for nid in State.agents:     # 目标文字里点名的居民优先（「和王建国或刘小满聊几句」）
					if str(o.get("text", "")).contains(State.agent_name(nid)):
						who = nid
						break
			var id := _nearest_resident(who)
			if id == "":
				return "skip"
			var aplace := str(State.agents[id].get("place", ""))
			if aplace != "" and State.buildings.has(aplace) and bool(State.buildings[aplace].get("indoor", true)):
				# 对方在楼里：像玩家一样走到门口进去（以前在门外对着墙说话，服务器回「离得太远了」）
				var bb: Dictionary = State.buildings[aplace]
				var fv: Vector2 = {"N": Vector2(0, -1), "S": Vector2(0, 1), "E": Vector2(1, 0), "W": Vector2(-1, 0)}.get(str(bb.get("facing", "S")), Vector2(0, 1))
				await _teleport_near([float(bb["x"]) + fv.x * float(bb["w"]) / 2.0 + fv.x * 3.0, float(bb["z"]) + fv.y * float(bb["d"]) / 2.0 + fv.y * 3.0], 0.0)
				l._enter_building(aplace)
				await _wait(4.0)
			else:
				for _try in 2:                     # 居民在走动：到了再按最新位置补一小段
					var apos = State.agents[id].get("pos")
					if apos is Array:
						await _teleport_near(apos, 1.5)
			l.dialogue.open(id)
			await _wait(2.5)
			await _record("dialogue_%s" % id, l.dialogue.visible, "ui")
			await _req("talk_choose", {"choice": "friendly", "text": "你好，我是新搬来的。"})
			await _wait(4.0)
			l.dialogue._close()
			await _wait(1.0)
			if l.interior.inside:
				l.interior.leave()
				await _wait(2.5)
			return "ui"
		"deep_talk":
			var id2 := _nearest_resident("su_qing")
			preload("res://scripts/ui/deep_chat.gd").open_for(get_tree(), id2, "phone")
			await _wait(2.0)
			var dc = preload("res://scripts/ui/deep_chat.gd")._inst
			dc._edit.text = "最近怎么样？我想把外公的别墅改成图书室，你觉得镇上的孩子会来吗？"
			dc._send()
			var t := 0.0
			while dc._generating and t < 60.0:
				await _wait(0.5)
				t += 0.5
			await _wait(1.0)
			await _record("deep_chat", not dc._generating, "ui", "等回复 %.0f s" % t)
			dc._close()
			await _wait(1.0)
			return "ui"
		"paper_read":
			await _phone("paper")
			return "ui"
	# 其余（点单 / 翻书架 / 坐车 / 睡觉 / 请愿 / 捐款 / 心结 / 竣工 / 约定）：UI 路径还没自动化，记一次触发
	var ctx := {"bid": str(at)} if at else {}
	await _req("debug_track", {"trigger": trig.split("|")[0] if not trig.contains(":") else trig.get_slice("|", 0), "ctx": ctx})
	return "debug"


func _phone(tab: String) -> void:
	var l = _life()
	if not l.phone.visible:
		l.phone.toggle()
	l.phone._set_tab(tab)
	await _wait(1.8)
	await _record("phone_" + tab, l.phone._body.get_child_count() > 0, "ui", "条目 %d" % l.phone._body.get_child_count())
	l.phone._set_tab("home")
	l.phone.toggle()
	await _wait(0.5)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	while not State.ready_world and Time.get_ticks_msec() - t0 < 40000:
		await _wait(0.5)
	await _wait(2.0)
	await _record("first_run", true, "ui", "首启须知")
	for c in main.find_children("*", "Button", true, false):
		if (c as Button).text.strip_edges() == I18n.t("first_run.ok") and (c as Button).is_visible_in_tree():
			(c as Button).pressed.emit()
	var l = _life()
	if l.player == null:
		if l.creator:
			await _record("creator", true, "ui", "建角界面")
			l.creator.queue_free()
			l.creator = null
		var r := await _req("player_create", {"name": "小林", "gender": "女", "age": 25, "appearance": {}, "background": "graduate"})
		State.player_id = str(r.get("id", "player"))
		await _wait(1.0)
		l.enter()
		await _wait(3.0)
	await _record("spawn", _player() != null, "ui")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--playtest-probe="):
			await _wait(24.0)
			for pt in arg.substr(17).split(";"):
				var xz := pt.split(",")
				await _probe(float(xz[0]), float(xz[1]))
			_finish()
			return
	if "--playtest-flows" in OS.get_cmdline_user_args():
		await _wait(8.0)
		await _flows()
		_finish()
		return
	if "--playtest-ui" in OS.get_cmdline_user_args():
		await _wait(8.0)
		await _ui_tour()
		_finish()
		return
	if "--playtest-walk" in OS.get_cmdline_user_args():
		await _wait(24.0)
		await _walk_doors()
		_finish()
		return
	if "--playtest-audit" in OS.get_cmdline_user_args():
		await _wait(24.0)            # 等装饰系统、城市元素都挂完，AutoSolid 两轮扫完
		var res: Dictionary = preload("res://scripts/debug/clip_audit.gd").run(main)
		var f := FileAccess.open(out.path_join("clip_audit.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(res, "  "))
		f.close()
		print("[PLAYTEST] audit checked=%d walkthrough=%d" % [res["checked"], res["walkthrough"]])
		for r in (res["by_source"] as Array).slice(0, 40):
			print("[AUDIT] %4d  %s" % [r[1], r[0]])
		_finish()
		return
	# 主线：最多 40 个目标，每个最多 90 秒
	var last := ""
	var same := 0
	for i in 40:
		await _drain_scenes()
		var o := _objective()
		var key := "%s|%s" % [_story().get("chapter", ""), o.get("text", "")]
		if _story().get("done", false):
			break
		if o.is_empty() and not l.story_ui.busy():
			var waited := 0.0
			while _objective().is_empty() and not _story().get("done", false) and waited < 45.0:
				l.story_ui.refresh()
				if waited > 6.0:
					TownClient.send({"type": "fast_forward", "minutes": 60})
				await _wait(1.5)
				await _drain_scenes()
				waited += 1.5
			o = _objective()
			if o.is_empty():
				break
			key = "%s|%s" % [_story().get("chapter", ""), o.get("text", "")]
		same = same + 1 if key == last else 0
		last = key
		if same >= 2:
			await _record("stuck", false, "-", str(o.get("text", "")))
			await _req("debug_track", {"trigger": str(o.get("trigger", "")), "ctx": {"bid": str(o.get("at", "")), "npc": str(o.get("npc", ""))}})
			await _wait(1.0)
			continue
		if str(o.get("trigger", "")) == "":     # 等待类步骤：快进
			TownClient.send({"type": "fast_forward", "minutes": 150})
			await _wait(6.0)
			continue
		var how := await _do_objective(o)
		await _wait(2.0)
		await _drain_scenes()
		var moved := "%s|%s" % [_story().get("chapter", ""), str(_objective().get("text", ""))] != key
		await _record("obj_%s" % str(o.get("trigger", "")).replace(":", "_"), moved, how, str(o.get("text", "")).substr(0, 30), how != "debug")
	await _record("story_end", true, "-", "%s · %s" % [_story().get("chapter", ""), _story().get("story", "")])
	# 第二天：晨报 + 邀约
	# 快进到第二天 9 点以后（晨报 6 点出、邀约 7 点发）
	# 快进被事件打断时继续快进，直到真的到了第二天 9 点后
	var day0 := str(State.time.get("date", ""))
	for _k in 12:
		var hnow := float(State.time.get("hour", 12.0))
		if str(State.time.get("date", "")) != day0 and hnow >= 9.0:
			break
		var mins := int(((24.0 - hnow) + 9.0) * 60.0) if str(State.time.get("date", "")) == day0 else int((9.0 - hnow) * 60.0) + 5
		TownClient.send({"type": "fast_forward", "minutes": maxi(mins, 30)})
		await _wait(8.0)
		await _drain_scenes()
	await _phone("paper")
	await _phone("people")
	var pend := await _req("get_view", {"system": "invites", "name": "pending"})
	var invs: Array = (pend.get("data", {}) if pend.get("data") is Dictionary else {}).get("pending", [])
	await _phone("promises")
	if not invs.is_empty():
		var ans := await _req("invite_answer", {"id": str(invs[0]["id"]), "yes": true})
		await _record("invite_accept", bool(ans.get("ok", false)), "ui", str(ans.get("text", ans.get("error", ""))))
	else:
		await _record("invite_accept", false, "-", "没有收到邀约")
	_finish()


func _finish() -> void:
	var fails := steps.filter(func(s): return not s["ok"])
	var f := FileAccess.open(out.path_join("report.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"steps": steps, "toasts": toasts, "msg_types": msgs,
		"fails": fails.size(), "seconds": _sec()}, "  "))
	f.close()
	print("[PLAYTEST] DONE %d steps, %d failed, %.0f s" % [steps.size(), fails.size(), _sec()])
	get_tree().quit(1 if fails.size() > 0 else 0)


## 走路测试：每栋楼从门前 10 m 用物理移动（move_and_slide，5 m/s，带重力）走到门口。
## 2 秒内前进不到 0.3 m 且离门还 > 1.8 m = 被挡住（截图）；y < -2 = 掉出地面。
func _walk_doors() -> void:
	var p := _player() as CharacterBody3D
	if p == null:
		return
	var fac := {"N": Vector2(0, -1), "S": Vector2(0, 1), "E": Vector2(1, 0), "W": Vector2(-1, 0)}
	var ids: Array = State.buildings.keys()
	ids.sort()
	var blocked := 0
	for bid in ids:
		var b: Dictionary = State.buildings[bid]
		if str(b.get("status", "open")) != "open":
			continue
		var f: Vector2 = fac.get(str(b.get("facing", "S")), Vector2(0, 1))
		var door := Vector2(float(b.get("x", 0)) + f.x * float(b.get("w", 0)) / 2.0, float(b.get("z", 0)) + f.y * float(b.get("d", 0)) / 2.0)
		var start := door + f * 10.0
		await _drain_scenes()
		await _teleport_near([start.x, start.y], 0.0)
		await _drain_scenes()
		var hit := ""
		p.set_physics_process(false)
		var t := 0.0
		var last := Vector2(p.global_position.x, p.global_position.z)
		var stall := 0.0
		var result := "ok"
		var send := 0.0
		while t < 8.0:
			await get_tree().physics_frame
			var dt := get_physics_process_delta_time()
			t += dt
			var cur := Vector2(p.global_position.x, p.global_position.z)
			var to := door - cur
			if to.length() < 3.0:            # 门口交互范围内就算到了（门本身有台阶 / 门框）
				break
			var dir := to.normalized()
			p.velocity = Vector3(dir.x * 5.0, p.velocity.y - 20.0 * dt, dir.y * 5.0)
			p.move_and_slide()
			for ci in p.get_slide_collision_count():
				var col := p.get_slide_collision(ci)
				if col.get_normal().y < 0.6:
					var o = col.get_collider()
					hit = _node_desc(o)
			if p.is_on_floor():
				p.velocity.y = 0.0
			send += dt
			if send > 0.2:
				send = 0.0
				TownClient.send({"type": "player_pos", "pos": [snappedf(p.global_position.x, 0.01), snappedf(p.global_position.z, 0.01)], "heading": 0.0, "mode": "walk", "anim": "walk"})
			if p.global_position.y < -2.0:
				result = "fell"
				break
			stall += dt
			if stall > 2.0:
				if cur.distance_to(last) < 0.3:
					if (hit.begins_with("Transit") or hit.begins_with("Traffic")) and t < 14.0:
						stall = 0.0                # 车在路上 / 停站：等车开走（真人会绕过去）
						t -= 2.0
						await _wait(2.0)
						continue
					result = "blocked"
					break
				last = cur
				stall = 0.0
		if t >= 8.0 and result == "ok":
			result = "timeout"
		p.set_physics_process(true)
		if result != "ok":
			blocked += 1
			await _record("walk_%s" % bid, false, result, "%s 离门 %.1f m @(%.0f,%.0f) 撞到 %s" % [str(b.get("name", bid)),
				Vector2(p.global_position.x, p.global_position.z).distance_to(door), p.global_position.x, p.global_position.z, hit])
	await _record("walk_summary", blocked == 0, "-", "%d 栋楼，%d 处走不到门口" % [ids.size(), blocked], false)


func _node_desc(o) -> String:
	if not (o is Node):
		return "?"
	var parts: Array = []
	var n: Node = o
	for _i in 4:
		if n == null or n == main:
			break
		parts.push_front(String(n.name))
		n = n.get_parent()
	return "/".join(parts)


func _probe(x: float, z: float) -> void:
	await _drain_scenes()
	await _teleport_near([x, z], 0.0)
	var p := _player()
	var space := p.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 60, z), Vector3(x, -60, z))
	q.exclude = [(p as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	print("[PROBE] (%.0f,%.0f) 地面射线: %s" % [x, z, ("y=%.2f %s" % [hit["position"].y, _node_desc(hit["collider"])]) if not hit.is_empty() else "没有地面"])
	for i in 8:
		await _wait(0.5)
		print("[PROBE]   t=%.1f pos=(%.1f,%.2f,%.1f) gap=%s" % [i * 0.5, p.global_position.x, p.global_position.y, p.global_position.z, str(_floor_gap())])
	await _record("probe_%d_%d" % [x, z], true, "-", "")


## 界面巡检：打开每个面板 / 页签，截图，并查控件：
##  squashed：有文字但宽或高 < 4 px（自动换行 / 省略号文字被压没了）
##  offscreen：可见控件超出屏幕 > 8 px
##  overlap_text：两个可见的文字控件（不是父子）矩形重叠 > 40%（字叠字）
func _ui_check(tag: String, root: Node) -> void:
	await _wait(1.6)
	var vp := get_viewport().get_visible_rect()
	var squashed: Array = []
	var off: Array = []
	var texts: Array = []
	for c in root.find_children("*", "Control", true, false):
		var ct := c as Control
		if not ct.is_visible_in_tree() or ct.modulate.a < 0.1:
			continue
		var t := ""
		if ct is Label:
			t = (ct as Label).text
		elif ct is Button:
			t = (ct as Button).text
		elif ct is RichTextLabel:
			t = (ct as RichTextLabel).get_parsed_text()
		var r := ct.get_global_rect()
		if t.strip_edges() != "":
			if r.size.x < 4 or r.size.y < 4:
				squashed.append("%s「%s」%dx%d" % [ct.get_class(), t.substr(0, 14), int(r.size.x), int(r.size.y)])
			elif not (ct is Button) and not _in_scroll(ct):
				texts.append([ct, r, t])
		if r.size.x > 4 and r.size.y > 4 and (r.position.x < -8 or r.position.y < -8 or r.end.x > vp.size.x + 8 or r.end.y > vp.size.y + 8):
			var clipped := false
			var pp := ct.get_parent()
			while pp is Control:
				if (pp as Control).clip_contents or pp is ScrollContainer:
					clipped = true
					break
				pp = pp.get_parent()
			if not clipped and t != "":
				off.append("%s「%s」@%d,%d" % [ct.get_class(), t.substr(0, 12), int(r.position.x), int(r.position.y)])
	var overl: Array = []
	for i in texts.size():
		for j in range(i + 1, texts.size()):
			var a: Control = texts[i][0]
			var b: Control = texts[j][0]
			if a.is_ancestor_of(b) or b.is_ancestor_of(a):
				continue
			var ra: Rect2 = texts[i][1]
			var rb: Rect2 = texts[j][1]
			var ix := ra.intersection(rb)
			if ix.get_area() > 0.4 * minf(ra.get_area(), rb.get_area()) and ix.get_area() > 60:
				overl.append("「%s」×「%s」" % [str(texts[i][2]).substr(0, 10), str(texts[j][2]).substr(0, 10)])
	var ok := squashed.is_empty() and off.is_empty() and overl.is_empty()
	var note := ""
	if not squashed.is_empty():
		note += "压扁 %d：%s；" % [squashed.size(), "、".join(squashed.slice(0, 4))]
	if not off.is_empty():
		note += "出屏 %d：%s；" % [off.size(), "、".join(off.slice(0, 3))]
	if not overl.is_empty():
		note += "字叠字 %d：%s" % [overl.size(), "、".join(overl.slice(0, 3))]
	await _record("ui_" + tag, ok, "ui", note)


func _ui_tour() -> void:
	var l = _life()
	await _drain_scenes()
	# 手机每个 App
	if not l.phone.visible:
		l.phone.toggle()
	for a in l.phone.APPS:
		if not Tuning.feature("adventure") and str(a[0]) == "adventure":
			continue
		l.phone._set_tab(str(a[0]))
		await _ui_check("phone_" + str(a[0]), l.phone)
	l.phone._set_tab("home")
	await _ui_check("phone_home", l.phone)
	l.phone.toggle()
	# M 人生经营四页
	var lp = main.get_node_or_null("LifePanelsV82")
	if lp:
		for tb in lp.TABS:
			lp.open(str(tb[0]))
			await _ui_check("life_" + str(tb[0]), lp)
		lp.close()
	# 背包、出行、按键帮助
	l.hotbar.toggle_bag()
	await _ui_check("bag", main)
	l.hotbar.toggle_bag()
	l.travel.toggle(_player().global_position)
	await _ui_check("travel", l.travel)
	l.travel.toggle(_player().global_position)
	var kh = main.find_child("KeysHelp", true, false)
	if kh:
		kh.toggle()
		await _ui_check("keys_help", kh)
		kh.toggle()
	# 暂停菜单各页
	l.pause_menu.open()
	for tb in ["achievements", "settings", "life", "saves", "help", "ai"]:
		l.pause_menu._set_tab(tb)
		await _ui_check("pause_" + tb, l.pause_menu)
	l.pause_menu.close()
	# 对话面板（走到最近的居民跟前）
	var id := _nearest_resident("su_qing")
	var apos = State.agents[id].get("pos")
	if apos is Array:
		await _teleport_near(apos, 1.5)
	l.dialogue.open(id)
	await _ui_check("dialogue", l.dialogue)
	l.dialogue._close()
	await _wait(0.8)
	# 进咖啡馆看室内界面
	var cafe: Dictionary = State.buildings.get("cafe", {})
	if not cafe.is_empty():
		await _teleport_near([float(cafe["x"]), float(cafe["z"]) + float(cafe["d"]) / 2.0], 3.0)
		l._enter_building("cafe")
		await _wait(4.0)
		await _ui_check("indoor_cafe", main)
		if l.interior.inside:
			l.interior.leave()


## 真实操作流程（不走 debug_track）：咖啡馆点单 → 坐公交 2 站并下车后能走动 → 回家睡觉
func _flows() -> void:
	var l = _life()
	await _drain_scenes()
	# 1) 咖啡馆点单：进店 → ServiceUI.start → 菜单选第一样 → 一路「继续」到结束
	var cafe: Dictionary = State.buildings.get("cafe", {})
	await _teleport_near([float(cafe["x"]), float(cafe["z"]) + float(cafe["d"]) / 2.0], 3.0)
	l._enter_building("cafe")
	await _wait(4.0)
	var su = l.service_ui
	var money0 := float(State.agents.get(State.player_id, {}).get("money", 0))
	print("[PLAYTEST] cafe inside=%s cur=%s" % [str(l.interior.inside), str(l.interior.get("current"))])
	var sr := await _req("service_start", {"target": "cafe", "service": "cafe_order"})
	print("[PLAYTEST] service_start -> ok=%s err=%s active=%s ui=%s" % [str(sr.get("ok")), str(sr.get("error", "")), str(sr.get("active")), str(sr.get("ui"))])
	if sr.get("ok", false):
		su._apply(sr)
		su.visible = true
	await _wait(2.0)
	var steps_seen: Array = []
	for i in 12:
		if not su.is_active():
			break
		var ui := str(su.st.get("ui", ""))
		steps_seen.append(ui)
		if i == 0 or ui == "menu":
			await _ui_check("service_" + ui, su)
		if ui == "menu":
			var cat: Array = su.st.get("catalog", [])
			if not cat.is_empty():
				su._pick(str(cat[0]["id"]), 1)
			su._submit_menu()
		elif ui == "pay":
			su._next()
		else:
			su._next()
		await _wait(2.5)
	await _record("flow_cafe_order", not su.is_active(), "ui", "步骤 %s" % ",".join(steps_seen))
	if l.interior.inside:
		l.interior.leave()
		await _wait(3.0)
	# 2) 公交：走到最近的站 → 上车 → 坐 30 秒 → 下车 → 往前走 6 米
	var stops := get_tree().get_nodes_in_group("bus_stops")
	if not stops.is_empty():
		var st: Node3D = stops[0]
		await _teleport_near([st.global_position.x, st.global_position.z], 1.0)
		var meta: Dictionary = st.get_meta("stop")
		var lines: Array = l.transit.lines_at(str(meta.get("id", "")))
		if lines.is_empty():
			await _record("flow_bus", false, "-", "站上没有线路")
		else:
			l.transit.board_bus(str(lines[0]["id"]))
			await _wait(3.0)
			var riding: bool = l.transit.riding()
			await _record("flow_bus_ride", riding, "ui", "线路 %s" % str(lines[0]["id"]))
			await _wait(25.0)
			l.transit.alight()
			await _wait(2.5)
			var p := _player() as CharacterBody3D
			var p0 := p.global_position
			await _record("flow_bus_alight", true, "ui", "下车 @(%.0f,%.0f) gap=%s" % [p0.x, p0.z, str(_floor_gap())])
			var moved := 0.0
			for dir in [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]:
				var a0 := p.global_position
				for _f in 70:
					await get_tree().physics_frame
					p.velocity = Vector3(dir.x * 5.0, p.velocity.y - 0.3, dir.z * 5.0)
					p.move_and_slide()
				moved = maxf(moved, p.global_position.distance_to(a0))
			await _record("flow_bus_walk_after", moved > 3.0, "ui", "下车后最远走了 %.1f m" % moved, false)
	# 2b) 站在公交路线上等车开过来：不能被车「吞进去」，车过去后还能正常走
	var tr = l.transit
	if not tr._buses.is_empty():
		var b0: Dictionary = tr._buses[0]
		var ln0: Dictionary = b0["line"]
		var pr: Array = tr._at(ln0["path"], float(b0.get("s", 0.0)) + 40.0)
		var ahead: Vector3 = pr[0]
		await _teleport_near([ahead.x, ahead.z], 0.0)
		var p2 := _player() as CharacterBody3D
		var inside := 0
		var minx := 1e9
		for _i in 60:
			await _wait(0.25)
			for bb in tr._buses:
				var nn: Node3D = bb["node"]
				if not nn.visible:
					continue
				var rel: Vector3 = p2.global_position - nn.global_position
				var lat := absf(rel.dot(nn.global_basis.x.normalized()))
				var lon := absf(rel.dot(nn.global_basis.z.normalized()))
				minx = minf(minx, nn.global_position.distance_to(p2.global_position))
				if lat < 1.0 and lon < 4.5:
					inside += 1
		await _record("flow_bus_path", inside < 4, "ui", "15 秒内主角在车身里 %d 次（最近 %.1f m）" % [inside, minx])
	# 3) 回家睡觉（床边按 E 的脚本流程）
	var home := ""
	for bid in State.buildings:
		if str(State.buildings[bid].get("owner", "")) == State.player_id:
			home = bid
	if home == "":
		home = "house_vacant"
	var hb: Dictionary = State.buildings.get(home, {})
	if not hb.is_empty():
		await _teleport_near([float(hb["x"]), float(hb["z"]) + float(hb["d"]) / 2.0], 3.0)
		l._enter_building(home)
		await _wait(4.0)
		var t0 := float(State.time.get("t", 0.0))
		var im = l.interior
		print("[PLAYTEST] home=%s inside=%s runner=%s" % [home, str(im.inside), str(im.get("runner"))])
		if im.get("runner") == null and im.has_method("_setup_runner"):
			im._setup_runner()
		if im.get("runner") != null:
			im.runner.run("home_sleep", home)
		await _wait(25.0)            # 躺下 6 秒 + 服务器结算 + 快进动画
		await _record("flow_sleep", float(State.time.get("t", 0.0)) > t0 + 30.0, "ui", "时间 %.0f → %.0f" % [t0, float(State.time.get("t", 0.0))])


func _in_scroll(c: Node) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false
