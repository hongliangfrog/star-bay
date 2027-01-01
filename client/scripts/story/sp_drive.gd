extends "res://scripts/story/set_piece.gd"
## v55 飙车 / 追车关卡：复用挑战飞车 RushCar（漂移 / 氮气 / 飞跃慢动作 / 特技评分）。
## mode = "rings"：按顺序穿过空中光环（竞速）；mode = "chase"：追逃跑的目标车，贴近并撞击 hits 次（每次撞击扣目标耐久）。
## 参数：mode  rings: [[x,z,y],...]  path: [[x,z],...]（chase 目标路线）  hits（默认 3）  time  s/a/b

const RushCar := preload("res://scripts/adventure/rush_car.gd")

var _car: Node3D
var _mode := "rings"
var _rings: Array = []
var _ri := 0
var _stunts := 0
var _target: Node3D
var _tpath: Array = []
var _ti := 0
var _hits_left := 3
var _hit_cd := 0.0


var _yacht := false


## 当前载具位置：游艇模式用海滨游艇（玩家自己上船驾驶），否则是飞车
func _veh_pos() -> Vector3:
	if _yacht:
		var bch = main.get("beach")
		var bp: Vector3 = bch.boat_position() if bch else Vector3.INF
		return bp if bp != Vector3.INF else Vector3(1e6, 0, 1e6)
	return _car.global_position


func _build() -> void:
	_mode = str(p.get("mode", "rings"))
	_yacht = str(p.get("vehicle", "car")) == "yacht"
	var pl := player()
	if _yacht:
		_build_rings_only()
		say("去码头登上「星湾号」（E 上船），然后驾船穿过浮标！", 5.0)
		return
	_car = RushCar.new()
	main.add_child(_car)
	var start: Vector3 = (pl.global_position if pl else at()) + Vector3(0, 0.5, 0)
	var first := vec((p.get("rings", []) as Array)[0]) if _mode == "rings" and not (p.get("rings", []) as Array).is_empty() else start + Vector3(0, 0, 10)
	_car.setup(start, atan2(first.x - start.x, first.z - start.z))
	_car.stunt.connect(func(nm: String, sc: int):
		_stunts += sc
		Juice.float_text(_car.global_position + Vector3(0, 3.0, 0), "%s  +%d" % [nm, sc], ArtStyle.sw("gold"), 48))
	if pl:
		pl.active = false
		pl.visible = false
	if _mode == "rings":
		for v in p.get("rings", []):
			var pos := vec(v)
			if (v as Array).size() < 3:
				pos.y = 2.5
			var n := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 3.4
			tm.outer_radius = 4.0
			tm.rings = 32
			tm.ring_segments = 8
			n.mesh = tm
			n.material_override = FX.mat(Color(1.0, 0.55, 0.2), 0.3, 3.0)
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(n)
			n.global_position = pos
			n.rotation.x = PI / 2
			_rings.append({"node": n, "pos": pos})
		for i in _rings.size() - 1:
			var d: Vector3 = (_rings[i + 1]["pos"] as Vector3) - (_rings[i]["pos"] as Vector3)
			(_rings[i]["node"] as Node3D).rotation.y = atan2(d.x, d.z)
	else:
		_hits_left = int(p.get("hits", 3))
		for v in p.get("path", []):
			_tpath.append(vec(v))
		_target = Node3D.new()
		add_child(_target)
		_target.global_position = start + Vector3(0, 0, 16)
		FX.box(_target, Vector3(2.0, 1.0, 4.2), Vector3(0, 0.7, 0), FX.mat(Color(0.1, 0.1, 0.12), 0.2, 0.0, 0.8))
		FX.box(_target, Vector3(1.8, 0.7, 2.0), Vector3(0, 1.45, -0.2), FX.mat(Color(0.2, 0.25, 0.35), 0.1, 0.0, 0.9))
		for sx in [-0.7, 0.7]:
			FX.box(_target, Vector3(0.3, 0.15, 0.05), Vector3(sx, 0.8, -2.12), FX.mat(Color(1, 0.1, 0.1), 0.3, 5.0), false)
		var lb := FX.label(_target, "🎯", Vector3(0, 3.0, 0), 80, Color(1.4, 0.5, 0.4), false)
		lb.no_depth_test = true
	say("W/S 油门刹车 · A/D 转向 · 空格漂移 · Shift 氮气", 4.0)


func _build_rings_only() -> void:
	for v in p.get("rings", []):
		var pos := vec(v)
		var n := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 5.4
		tm.outer_radius = 6.0
		tm.rings = 32
		tm.ring_segments = 8
		n.mesh = tm
		n.material_override = FX.mat(Color(1.0, 0.85, 0.2), 0.3, 3.5)
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)
		n.global_position = pos
		n.rotation.x = PI / 2
		# 浮标
		FX.cyl(n, 0.4, 0.6, 1.6, Vector3(6.2, 0, 0), FX.mat(Color(1, 0.3, 0.2), 0.5, 1.5), 10).rotation.x = -PI / 2
		_rings.append({"node": n, "pos": pos})


func _extra_status() -> String:
	if _mode == "rings" or _yacht:
		return "🏁 光环 %d / %d   特技 %d" % [_ri, _rings.size(), _stunts]
	var d := _car.global_position.distance_to(_target.global_position) if _target else 0.0
	return "🎯 撞击剩余 %d   距离 %.0fm   特技 %d" % [_hits_left, d, _stunts]


func _tick(delta: float) -> void:
	if not _yacht and (_car == null or not is_instance_valid(_car)):
		return
	var cp := _veh_pos()
	if _mode == "rings" or _yacht:
		if _ri < _rings.size():
			for i in _rings.size():
				(_rings[i]["node"] as Node3D).visible = i >= _ri and i <= _ri + 2
			var rp: Vector3 = _rings[_ri]["pos"]
			if Vector2(cp.x - rp.x, cp.z - rp.z).length() < (6.5 if _yacht else 4.5):
				_ri += 1
				FX.sfx(self, "coin", 1.0 + _ri * 0.05)
				if _ri >= _rings.size():
					var left := maxf(0.0, time_limit - t) if time_limit > 0.0 else 0.0
					slowmo(0.6, 0.3)
					win(int(left * 25.0) + _stunts)
	else:
		_hit_cd = maxf(0.0, _hit_cd - delta)
		# 目标车：沿路线逃跑，橡皮筋速度
		if _tpath.size() > 0:
			var goal: Vector3 = _tpath[_ti % _tpath.size()]
			var to := goal - _target.global_position
			to.y = 0
			if to.length() < 3.0:
				_ti += 1
			var d := cp.distance_to(_target.global_position)
			var sp := clampf(remap(d, 5.0, 60.0, 22.0, 9.0), 9.0, 22.0)
			_target.global_position += to.normalized() * sp * delta
			_target.rotation.y = lerp_angle(_target.rotation.y, atan2(to.x, to.z), clampf(delta * 3.0, 0.0, 1.0))
		if cp.distance_to(_target.global_position) < 3.6 and _hit_cd <= 0.0 and absf(float(_car.speed)) > 8.0:
			_hit_cd = 1.2
			_hits_left -= 1
			shake(0.5, 0.35)
			slowmo(0.3, 0.3)
			Juice.sparkle(_target.global_position + Vector3(0, 1, 0), Color(1, 0.6, 0.2))
			big("撞击！剩 %d" % _hits_left if _hits_left > 0 else "逼停！", Color(1.0, 0.7, 0.3), 0.6)
			if _hits_left <= 0:
				var left := maxf(0.0, time_limit - t) if time_limit > 0.0 else 0.0
				win(int(left * 20.0) + _stunts + 300)
		if cp.distance_to(_target.global_position) > 120.0:
			fail("目标逃远了……")


func cleanup() -> void:
	if _yacht:
		super.cleanup()
		return
	var pl := player()
	if _car and is_instance_valid(_car):
		if pl:
			pl.global_position = _car.global_position + Vector3(2.5, 0.5, 0)
		_car.queue_free()
	if pl:
		pl.visible = true
		pl.active = true
		pl.make_current()
	super.cleanup()
