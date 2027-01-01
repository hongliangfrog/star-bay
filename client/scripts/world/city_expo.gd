extends "res://scripts/world/landmark_base.gd"
## v29 星湾城市展览馆（2056 人机共生主题）：流线型玻璃主体 + 发光环带 + 屋顶全息"星湾 2056"投影 +
## 门前广场巡游的服务机器人（四足 / 悬浮 / 配送无人机）——让"共生"在室外就能看到。

const PL := preload("res://scripts/interior/props_lib.gd")

var _bots: Array = []     # {node, kind, c, r, ang, speed}
var _holo: MeshInstance3D


func _build() -> void:
	h = 20.0
	var shell := mat(Color(0.88, 0.92, 0.95), 0.25, 0.4)
	plaza(16.0, Color(0.82, 0.86, 0.9))
	# 主体：椭圆柱（压扁的圆柱）+ 玻璃带
	var body := cyl(w / 2, w / 2 + 1.0, h, Vector3(0, h / 2, 0), shell, 40)
	body.scale = Vector3(1, 1, d / w)
	solid(Vector3(w, h, d), Vector3(0, h / 2, 0))
	for i in 4:
		var band := cyl(w / 2 + 0.3, w / 2 + 0.3, 0.9, Vector3(0, 3.5 + i * 4.5, 0), glass(Color(0.5, 0.8, 0.95), 0.6), 40)
		band.scale = Vector3(1, 1, d / w)
	# 发光环带（顶部，呼吸）
	var ring_m := glow(ArtStyle.sw("neon_cyan"))
	var tm := TorusMesh.new()
	tm.inner_radius = w / 2 + 0.2
	tm.outer_radius = w / 2 + 0.8
	tm.rings = 48
	tm.ring_segments = 6
	var ring := MeshInstance3D.new()
	ring.mesh = tm
	ring.material_override = ring_m
	ring.position.y = h + 0.3
	ring.scale = Vector3(1, 1, d / w)
	add_child(ring)
	pulse(ring_m, 2.4)
	# 屋顶全息投影："星湾 2056"
	_holo = sph(4.0, Vector3(0, h + 6.0, 0), mat(ArtStyle.sw("neon_cyan", 0.22), 0.1, 0.0, 2.0), Vector3(1, 0.7, 1))
	_holo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(_holo.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spin(_holo, 0.4)
	var hl := Label3D.new()
	hl.text = "星湾 2056"
	hl.font = UITheme.font_bold()
	hl.font_size = 140
	hl.pixel_size = 0.02
	hl.outline_size = 12
	hl.modulate = ArtStyle.sw("neon_cyan")
	hl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	hl.position = Vector3(0, h + 6.0, 0)
	add_child(hl)
	# 入口：发光门廊
	var door := box(Vector3(7.0, 6.0, 0.2), Vector3(0, 3.0, d / 2 + 0.6), glow(ArtStyle.sw("lamp_cool")), false)
	door.name = "Door"
	box(Vector3(9.0, 0.4, 4.0), Vector3(0, 6.2, d / 2 + 2.0), shell)
	big_sign("星湾城市展览馆", 7.6, "", 96)
	var sub := Label3D.new()
	sub.text = "机器分担重复，人类专注意义"
	sub.font_size = 60
	sub.pixel_size = 0.012
	sub.outline_size = 8
	sub.modulate = ArtStyle.sw("neon_cyan")
	sub.position = Vector3(0, 6.6, d / 2 + 4.05)
	add_child(sub)
	# 广场：巡游机器人（复用室内展品模型）
	var rng := RandomNumberGenerator.new()
	rng.seed = 2056
	var kinds := ["bot_service", "bot_tutor", "bot_companion", "bot_service", "bot_rescue"]
	for i in kinds.size():
		var r: Array = PL.make(kinds[i], {}, ArtStyle.sw("neon_cyan"), rng)
		var bn: Node3D = r[0]
		add_child(bn)
		_bots.append({"node": bn, "kind": kinds[i], "c": Vector3(0, 0, d / 2 + 9.0), "r": 4.0 + i * 1.6, "ang": i * 1.3, "speed": 0.25 + i * 0.05})
	# 配送无人机（在广场上空绕圈）
	for i in 2:
		var dr := Node3D.new()
		add_child(dr)
		box(Vector3(0.6, 0.15, 0.6), Vector3.ZERO, mat(ArtStyle.sw("graphite"), 0.3, 0.5), false, dr)
		for sx in [-1, 1]:
			for sz in [-1, 1]:
				cyl(0.22, 0.22, 0.02, Vector3(sx * 0.4, 0.1, sz * 0.4), mat(ArtStyle.sw("silver", 0.6), 0.3), 10, dr)
		box(Vector3(0.35, 0.3, 0.35), Vector3(0, -0.28, 0), mat(ArtStyle.sw("amber"), 0.5), false, dr)
		_bots.append({"node": dr, "kind": "drone", "c": Vector3(0, 9.0 + i * 3.0, d / 2 + 6.0), "r": 12.0 + i * 4.0, "ang": i * PI, "speed": 0.35})


func _process(delta: float) -> void:
	super._process(delta)
	var t := Time.get_ticks_msec() / 1000.0
	for b in _bots:
		var n: Node3D = b["node"]
		if not is_instance_valid(n):
			continue
		b["ang"] = float(b["ang"]) + float(b["speed"]) * delta
		var a: float = b["ang"]
		var c: Vector3 = b["c"]
		var p := c + Vector3(cos(a) * float(b["r"]), 0, sin(a) * float(b["r"]) * 0.6)
		match str(b["kind"]):
			"bot_tutor":
				p.y = 0.3 + sin(t * 2.0 + a) * 0.15            # 悬浮
			"drone":
				p.y = c.y + sin(t * 1.3 + a) * 0.6
			_:
				p.y = 0.12
		var prev := n.position
		n.position = p
		var v := p - prev
		if Vector2(v.x, v.z).length() > 0.0001:
			n.rotation.y = atan2(v.x, v.z) + PI      # 展品模型正面朝 -Z
