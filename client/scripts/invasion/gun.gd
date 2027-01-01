extends Node3D
## 手持武器（v17）：脉冲步枪 / 等离子霰弹 / 定海雷棍。挂在玩家身上，由 invasion_manager 启用。
##   左键射击（按住连发）· 右键瞄准（镜头拉近 + 散布减小）· R 换弹 · 1/2/3 切换
## 打击感：枪口焰 + 曳光 + 命中火花 + 后坐（镜头上抬）+ 命中顿帧；弱点命中橙色数字

const FX := preload("res://scripts/invasion/fx.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

signal fired(weapon: String)
signal ammo_changed(cur: int, mag: int, reloading: bool)

var player
var weapons: Dictionary = {}       # 服务器 arsenal.weapons（已含升级）
var owned: Array = ["rifle"]
var cur := "rifle"
var ammo: Dictionary = {}
var enabled := false
var aiming := false
var _cd := 0.0
var _reload_t := 0.0
var _held := false
var _mesh: MeshInstance3D


func setup(p) -> void:
	player = p
	_mesh = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.08, 0.1, 0.7)
	_mesh.mesh = bm
	_mesh.material_override = FX.glow(ArtStyle.sw("lamp_cool"), 1.2)
	add_child(_mesh)
	_mesh.visible = false


func set_arsenal(ws: Dictionary, own: Array) -> void:
	weapons = ws
	owned = own.duplicate()
	for k in owned:
		if not ammo.has(k):
			ammo[k] = int(weapons.get(k, {}).get("mag", 30))
	if cur not in owned and not owned.is_empty():
		cur = owned[0]
	_emit()


func give(k: String) -> void:
	if k not in owned:
		owned.append(k)
	ammo[k] = int(weapons.get(k, {}).get("mag", 30))
	cur = k
	_emit()


func refill() -> void:
	for k in owned:
		ammo[k] = int(weapons.get(k, {}).get("mag", 30))
	_emit()


func enable(on: bool) -> void:
	enabled = on
	_mesh.visible = on
	aiming = false
	_held = false
	if player and not on and player.has_meta("shoulder"):
		player.remove_meta("shoulder")


func _emit() -> void:
	var w: Dictionary = weapons.get(cur, {})
	ammo_changed.emit(int(ammo.get(cur, 0)), int(w.get("mag", 0)), _reload_t > 0.0)


func _unhandled_input(ev: InputEvent) -> void:
	if not enabled:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_held = mb.pressed
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			aiming = mb.pressed



## 键盘（由 life_mode.handle_key 分发）：R 换弹 / 1~3 切换武器
func key(k: int) -> void:
	if not enabled:
		return
	if k == KEY_R:
		_reload()
	elif k in [KEY_1, KEY_2, KEY_3]:
		var i := k - KEY_1
		if i < owned.size():
			cur = owned[i]
			_reload_t = 0.0
			_emit()
			Juice.play("switch")


func _reload() -> void:
	var w: Dictionary = weapons.get(cur, {})
	if str(w.get("kind", "")) == "melee" or _reload_t > 0.0 or int(ammo.get(cur, 0)) >= int(w.get("mag", 0)):
		return
	_reload_t = float(w.get("reload", 1.5))
	Juice.play("switch", 0.7)
	_emit()


func _process(delta: float) -> void:
	if not enabled or player == null:
		return
	# 武器挂在右手前方
	var yaw: float = player.avatar.rotation.y
	global_position = player.global_position + Vector3(0, 1.25, 0) + Vector3(sin(yaw), 0, cos(yaw)) * 0.45 + Vector3(cos(yaw), 0, -sin(yaw)) * -0.25
	rotation.y = yaw
	_cd -= delta
	if _reload_t > 0.0:
		_reload_t -= delta
		if _reload_t <= 0.0:
			ammo[cur] = int(weapons.get(cur, {}).get("mag", 30))
			_emit()
		return
	if _held and _cd <= 0.0:
		_fire()
	# v18 越肩射击：镜头偏到右肩、拉近；射击 / 瞄准时角色面向准星方向（镜头 yaw）
	var cam: Camera3D = player.cam
	if cam:
		cam.fov = lerpf(cam.fov, 42.0 if aiming else Tuning.f("camera", "fov", 60.0), clampf(delta * 10.0, 0, 1))
		player.set_meta("shoulder", 1.0 if aiming else 0.6)
	if _held or aiming:
		var face: float = player.yaw + PI
		player.avatar.rotation.y = lerp_angle(player.avatar.rotation.y, face, clampf(delta * 18.0, 0, 1))


func _exit_tree() -> void:
	if player:
		player.remove_meta("shoulder")


func _aim_dir() -> Dictionary:
	# 从镜头中心打一条射线，决定瞄准点；再从枪口指向该点
	var cam: Camera3D = player.cam
	var vp := get_viewport().get_visible_rect().size / 2.0
	var from := cam.project_ray_origin(vp)
	var dir := cam.project_ray_normal(vp)
	return {"from": from, "dir": dir}


func _fire() -> void:
	var w: Dictionary = weapons.get(cur, {})
	if w.is_empty():
		return
	var kind := str(w.get("kind", "hitscan"))
	_cd = 1.0 / maxf(0.1, float(w.get("rate", 5)))
	if kind == "melee":
		_melee(w)
		return
	if int(ammo.get(cur, 0)) <= 0:
		_reload()
		return
	ammo[cur] = int(ammo[cur]) - 1
	_emit()
	var col := ArtStyle.sw(str(w.get("color", "lamp_cool")))
	var muzzle := global_position + Vector3(sin(rotation.y), 0, cos(rotation.y)) * 0.4
	FX.muzzle(get_parent(), muzzle, col)
	var ad := _aim_dir()
	var pellets := int(w.get("pellets", 1))
	var spread := deg_to_rad(float(w.get("spread", 1.5)) * (0.4 if aiming else 1.0))
	var hit_any := false
	for i in pellets:
		var d: Vector3 = (ad["dir"] as Vector3).rotated(Vector3.UP, randf_range(-spread, spread)).rotated(Vector3.RIGHT.rotated(Vector3.UP, rotation.y), randf_range(-spread, spread) * 0.6)
		var pierce := 2 if bool(w.get("pierce", false)) else 1
		var exclude := []
		var start: Vector3 = ad["from"]
		for pi in pierce:
			var r := FX.ray(player, start, d, float(w.get("range", 60)), "player", exclude)
			FX.tracer(get_parent(), muzzle, r["point"], col, 0.04 if pellets == 1 else 0.03)
			var n = r["node"]
			if n and n.has_method("take_hit"):
				var dmg := float(w.get("dmg", 10))
				n.take_hit(dmg, dmg * 0.5, player.global_position, pellets > 1)
				FX.spark(get_parent(), r["point"], col)
				hit_any = true
				if float(w.get("knock", 0)) > 0.0 and n is CharacterBody3D:
					(n as CharacterBody3D).velocity += d * float(w["knock"])
				if randf() < float(w.get("chain", 0.0)):
					_chain(n, dmg * 0.6)
				exclude.append(n)
				start = r["point"]
			else:
				break
	# 后坐：镜头上抬 + 轻震
	player.pitch = clampf(player.pitch + (0.012 if pellets == 1 else 0.05), -1.2, 0.35)
	Juice.shake(0.03 if pellets == 1 else 0.12, 0.08)
	Juice.play("switch", 1.8 if pellets == 1 else 0.9)
	if hit_any and pellets > 1:
		Juice.hit_stop(0.03)
	fired.emit(cur)


func _melee(w: Dictionary) -> void:
	const Hitbox := preload("res://scripts/combat/hitbox.gd")
	var yaw: float = player.avatar.rotation.y
	var list := Hitbox.sector(get_tree(), player.global_position, yaw, float(w.get("range", 3.0)), float(w.get("arc", 120)), "player")
	var col := ArtStyle.sw(str(w.get("color", "lamp_cool")))
	FX.spark(get_parent(), player.global_position + Vector3(sin(yaw), 1, cos(yaw)) * 1.8, col)
	for n in list:
		if n.has_method("take_hit"):
			n.take_hit(float(w.get("dmg", 30)), 20.0, player.global_position, true)
			_chain(n, float(w.get("dmg", 30)) * 0.5, int(w.get("chain", 3)))
	if not list.is_empty():
		Juice.hit_stop(0.06)
		Juice.shake(0.12, 0.2)
	player.avatar.set_local_anim("work")
	Juice.play("door", 1.4)


## 连锁闪电：跳到附近的敌人
func _chain(from_n: Node3D, dmg: float, jumps := 2) -> void:
	var cur_n := from_n
	var hit := [from_n]
	for j in jumps:
		var best: Node3D = null
		var bd := 8.0
		for n in get_tree().get_nodes_in_group("monsters"):
			if n in hit or not is_instance_valid(n) or not bool(n.get("alive")):
				continue
			var d: float = n.global_position.distance_to(cur_n.global_position)
			if d < bd:
				bd = d
				best = n
		if best == null:
			return
		FX.tracer(get_parent(), cur_n.global_position + Vector3(0, 1, 0), best.global_position + Vector3(0, 1, 0), ArtStyle.sw("lamp_cool"), 0.08)
		best.take_hit(dmg, 5.0, cur_n.global_position, false)
		hit.append(best)
		cur_n = best


