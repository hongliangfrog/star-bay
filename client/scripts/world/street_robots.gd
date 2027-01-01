extends Node3D
## v29 街头机器人（2056 人机共生日常）：纯客户端表现，让城市里"看得见机器人"。
##   🐕 四足服务机器人（bot_service）沿人行道巡检，灯带：蓝 = 巡逻 / 绿 = 完成任务 / 黄 = 请让路（玩家挡路时）
##   🛸 配送无人机：在楼顶高度沿道路飞行，挂着包裹
##   🧹 清扫机器人：夜里 22~6 点在主干道慢慢扫地（带刷子旋转）
##   👵 陪伴机器人：白天陪着老人在人行道散步（跟在一位路人身后）
## 数量随画质；只更新镜头 160 米内的个体（远处冻结）。

const PL := preload("res://scripts/interior/props_lib.gd")
const Character := preload("res://scripts/world/character.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

var _bots: Array = []          # {node, kind, path: [Vector3], seg, t, speed, light, idle}
var _rng := RandomNumberGenerator.new()
var _built := false


func setup(quality: int) -> void:
	_rng.seed = 2056
	set_meta("n", [4, 8, 12][clampi(quality, 0, 2)])


func _lanes() -> Array:
	var roads: Dictionary = State.map.get("roads", {})
	var out: Array = []
	for rv in roads.get("vertical", []):
		var x := float(rv["x"]) + (float(rv["width"]) / 2 + 1.4)
		out.append([Vector3(x, 0.2, float(rv["span"][0])), Vector3(x, 0.2, float(rv["span"][1]))])
	for rh in roads.get("horizontal", []):
		var z := float(rh["z"]) + (float(rh["width"]) / 2 + 1.4)
		out.append([Vector3(float(rh["span"][0]), 0.2, z), Vector3(float(rh["span"][1]), 0.2, z)])
	return out


func _build() -> void:
	_built = true
	var lanes := _lanes()
	if lanes.is_empty():
		return
	var n: int = get_meta("n", 8)
	for i in n:
		var kind: String = ["service", "service", "drone", "sweeper", "companion"][i % 5]
		var lane: Array = lanes[_rng.randi() % lanes.size()]
		var a: Vector3 = lane[0]
		var b: Vector3 = lane[1]
		var node: Node3D
		var light: StandardMaterial3D = null
		match kind:
			"service":
				node = PL.make("bot_service", {}, ArtStyle.sw("neon_cyan"), _rng)[0]
				light = StandardMaterial3D.new()
				light.emission_enabled = true
				var band := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.42, 0.04, 0.5)
				band.mesh = bm
				band.material_override = light
				band.position = Vector3(0, 0.57, 0.05)
				node.add_child(band)
			"sweeper":
				node = Node3D.new()
				var body := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.45
				cm.bottom_radius = 0.5
				cm.height = 0.5
				body.mesh = cm
				var mm := StandardMaterial3D.new()
				mm.albedo_color = ArtStyle.sw("mint")
				body.material_override = mm
				body.position.y = 0.3
				node.add_child(body)
				for s in [-1, 1]:
					var br := MeshInstance3D.new()
					var bc := CylinderMesh.new()
					bc.top_radius = 0.22
					bc.bottom_radius = 0.22
					bc.height = 0.05
					br.mesh = bc
					var brm := StandardMaterial3D.new()
					brm.albedo_color = ArtStyle.sw("amber")
					br.material_override = brm
					br.position = Vector3(s * 0.35, 0.05, -0.4)
					br.name = "Brush"
					node.add_child(br)
				light = StandardMaterial3D.new()
				light.albedo_color = ArtStyle.sw("amber")
				light.emission_enabled = true
				light.emission = ArtStyle.sw("amber")
				var beacon := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = 0.08
				sm.height = 0.16
				beacon.mesh = sm
				beacon.material_override = light
				beacon.position.y = 0.62
				node.add_child(beacon)
			"drone":
				node = Node3D.new()
				var dmat := StandardMaterial3D.new()
				dmat.albedo_color = ArtStyle.sw("graphite")
				var core := MeshInstance3D.new()
				var cb := BoxMesh.new()
				cb.size = Vector3(0.6, 0.15, 0.6)
				core.mesh = cb
				core.material_override = dmat
				node.add_child(core)
				for sx in [-1, 1]:
					for sz in [-1, 1]:
						var rot := MeshInstance3D.new()
						var rc := CylinderMesh.new()
						rc.top_radius = 0.22
						rc.bottom_radius = 0.22
						rc.height = 0.02
						rot.mesh = rc
						var rm := StandardMaterial3D.new()
						rm.albedo_color = Color(0.8, 0.85, 0.9, 0.5)
						rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						rot.material_override = rm
						rot.position = Vector3(sx * 0.4, 0.1, sz * 0.4)
						node.add_child(rot)
				var box := MeshInstance3D.new()
				var pb := BoxMesh.new()
				pb.size = Vector3(0.35, 0.3, 0.35)
				box.mesh = pb
				var pm := StandardMaterial3D.new()
				pm.albedo_color = ArtStyle.sw("sand")
				box.material_override = pm
				box.position.y = -0.3
				node.add_child(box)
			"companion":
				node = Node3D.new()
				var bot: Node3D = PL.make("bot_companion", {}, ArtStyle.sw("neon_cyan"), _rng)[0]
				bot.scale = Vector3.ONE * 0.85
				bot.position = Vector3(0.9, 0, -0.6)
				node.add_child(bot)
				var elder := Character.new()
				node.add_child(elder)
				elder.setup({"id": "elder_%d" % i, "name": "", "pos": [0, 0], "anim": "stroll", "visible": true, "alive": true},
					{"hair": "#cfcfcf", "top": ["#8a6a4a", "#5a6e8a", "#7a5a6a"][i % 3], "bottom": "#3a3a3a", "height": 0.92})
				elder.set_show_name(false)
				elder.set_local_anim("stroll")
				node.set_meta("elder", elder)
		add_child(node)
		var t0 := _rng.randf()
		node.position = a.lerp(b, t0) + (Vector3(0, 14.0 + _rng.randf() * 6.0, 0) if kind == "drone" else Vector3.ZERO)
		_bots.append({"node": node, "kind": kind, "a": a, "b": b, "t": t0, "dir": 1.0 if _rng.randf() < 0.5 else -1.0,
			"speed": {"service": 1.1, "drone": 7.0, "sweeper": 0.6, "companion": 0.9}[kind], "light": light, "idle": 0.0})


func _process(delta: float) -> void:
	if not State.ready_world:
		return
	if not _built:
		_build()
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	var h := State.hour_f()
	var night := h >= 22.0 or h < 6.0
	var pl: Node3D = null
	var main := get_parent()
	if main and main.get("life") and main.life.active:
		pl = main.life.player
	var t := Time.get_ticks_msec() / 1000.0
	for b in _bots:
		var n: Node3D = b["node"]
		var kind: String = b["kind"]
		# 时段显隐：清扫只在夜里，陪伴散步只在 7~19 点
		var show := true
		if kind == "sweeper":
			show = night
		elif kind == "companion":
			show = h >= 7.0 and h < 19.0 and str(State.weather.get("kind", "")) not in ["rain", "storm"]
		n.visible = show
		if not show or n.global_position.distance_to(cp) > 160.0:
			continue
		var a: Vector3 = b["a"]
		var bb: Vector3 = b["b"]
		var len_ := maxf(1.0, a.distance_to(bb))
		var sp: float = b["speed"]
		var state := "patrol"
		# 玩家挡路：服务机器人停下，灯变黄
		if pl and kind in ["service", "sweeper", "companion"] and pl.global_position.distance_to(n.global_position) < 1.8:
			sp = 0.0
			state = "yield"
		b["idle"] = maxf(0.0, float(b["idle"]) - delta)
		if kind == "service" and float(b["idle"]) > 0.0:
			sp = 0.0
			state = "done"
		elif kind == "service" and _rng.randf() < delta * 0.03:
			b["idle"] = 3.0          # 停下检查一个井盖 / 电箱
		var tt: float = float(b["t"]) + float(b["dir"]) * sp * delta / len_
		if tt > 1.0 or tt < 0.0:
			b["dir"] = -float(b["dir"])
			tt = clampf(tt, 0.0, 1.0)
		b["t"] = tt
		var p := a.lerp(bb, tt)
		var fwd := (bb - a).normalized() * float(b["dir"])
		match kind:
			"drone":
				p.y = n.position.y + sin(t * 1.5 + len_) * 0.02
				p += Vector3(fwd.z, 0, -fwd.x) * 3.0
			"companion":
				var el = n.get_meta("elder", null)
				if el:
					(el as Node3D).set_local_anim("stroll" if sp > 0.0 else "idle")
		n.position = Vector3(p.x, p.y if kind == "drone" else 0.2, p.z)
		n.rotation.y = atan2(fwd.x, fwd.z) + (PI if kind in ["service"] else 0.0)
		var lm = b["light"]
		if lm:
			var c: Color = {"patrol": ArtStyle.sw("neon_cyan"), "done": ArtStyle.sw("neon_green"), "yield": ArtStyle.sw("amber")}[state]
			if kind == "sweeper":
				c = ArtStyle.sw("amber")
			(lm as StandardMaterial3D).albedo_color = c
			(lm as StandardMaterial3D).emission = c
			(lm as StandardMaterial3D).emission_energy_multiplier = 1.5 + (sin(t * 6.0) * 1.2 if kind == "sweeper" else 0.0)
		if kind == "sweeper":
			for c2 in n.get_children():
				if c2.name.begins_with("Brush"):
					(c2 as Node3D).rotate_y(delta * 12.0)
