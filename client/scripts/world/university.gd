extends "res://scripts/world/landmark_base.gd"
## v29 星湾大学：U 形红砖教学楼（主楼 4 层 + 两翼）+ 钟塔 + 前庭草坪 + 喷泉 + 校门 + 玻璃幕墙的 AI 实验楼 +
## 草坪上的读书学生、骑车的人会由 city_life 自然经过；校训石碑。


func _build() -> void:
	h = 22.0
	var brick := mat(Color(0.66, 0.36, 0.28), 0.9)
	var stone := mat(Color(0.9, 0.87, 0.8), 0.85)
	var roof := mat(ArtStyle.sw("slate"), 0.6)
	# 前庭草坪 + 中央步道
	box(Vector3(w + 10.0, 0.1, d + 20.0), Vector3(0, 0.05, 8.0), mat(ArtStyle.sw("leaf"), 0.95), false)
	box(Vector3(5.0, 0.12, d + 18.0), Vector3(0, 0.08, 8.0), mat(Color(0.85, 0.82, 0.76), 0.9), false)
	# 主楼（后部，横向）
	var main_d := d * 0.35
	var main_z := -d / 2 + main_d / 2
	box(Vector3(w, h, main_d), Vector3(0, h / 2, main_z), brick)
	solid(Vector3(w, h, main_d), Vector3(0, h / 2, main_z))
	box(Vector3(w + 0.8, 0.8, main_d + 0.8), Vector3(0, h + 0.4, main_z), stone)
	for fl in 4:
		window_row(3.0 + fl * 5.0, 14, w - 4.0, main_z + main_d / 2 + 0.05, 1.4, 2.2)
		box(Vector3(w, 0.3, 0.2), Vector3(0, 5.5 + fl * 5.0, main_z + main_d / 2 + 0.1), stone, false)
	# 两翼（左：教学翼红砖；右：AI 实验楼玻璃幕墙）
	var wing_w := w * 0.22
	var wing_d := d * 0.65
	var wing_z := main_z + main_d / 2 + wing_d / 2
	var wh := h * 0.7
	box(Vector3(wing_w, wh, wing_d), Vector3(-w / 2 + wing_w / 2, wh / 2, wing_z), brick)
	solid(Vector3(wing_w, wh, wing_d), Vector3(-w / 2 + wing_w / 2, wh / 2, wing_z))
	for fl in 3:
		for i in 5:
			box(Vector3(0.08, 2.0, 1.4), Vector3(-w / 2 + wing_w + 0.05, 3.0 + fl * 5.0, wing_z - wing_d / 2 + 2.0 + i * (wing_d - 4.0) / 4.0), glow(ArtStyle.sw("lamp_warm")), false)
	var lab_x := w / 2 - wing_w / 2
	box(Vector3(wing_w, wh, wing_d), Vector3(lab_x, wh / 2, wing_z), glass(Color(0.45, 0.7, 0.85), 0.75))
	solid(Vector3(wing_w, wh, wing_d), Vector3(lab_x, wh / 2, wing_z))
	for fl in 4:
		box(Vector3(wing_w + 0.1, 0.25, wing_d + 0.1), Vector3(lab_x, fl * (wh / 3.0), wing_z), mat(ArtStyle.sw("silver"), 0.3, 0.6), false)
	var lab_band := glow(ArtStyle.sw("neon_cyan"))
	box(Vector3(wing_w + 0.2, 0.3, wing_d + 0.2), Vector3(lab_x, wh + 0.2, wing_z), lab_band, false)
	pulse(lab_band, 2.0)
	var lab_l := Label3D.new()
	lab_l.text = "AI 实验楼 · 人机协作研究院"
	lab_l.font_size = 64
	lab_l.pixel_size = 0.012
	lab_l.outline_size = 10
	lab_l.modulate = ArtStyle.sw("neon_cyan")
	lab_l.rotation.y = -PI / 2
	lab_l.position = Vector3(lab_x - wing_w / 2 - 0.1, wh - 2.0, wing_z)
	add_child(lab_l)
	# 钟塔（主楼中央）
	var tower_h := 14.0
	box(Vector3(5.0, tower_h, 5.0), Vector3(0, h + tower_h / 2, main_z), brick)
	cyl(0.1, 4.0, 5.0, Vector3(0, h + tower_h + 2.5, main_z), roof, 4).rotation.y = PI / 4
	var clock := cyl(1.6, 1.6, 0.2, Vector3(0, h + tower_h - 3.0, main_z + 2.55), glow(ArtStyle.sw("offwhite")), 24)
	clock.rotation.x = PI / 2
	var hand := box(Vector3(0.12, 1.3, 0.05), Vector3(0, 0.5, 0), mat(ArtStyle.sw("ink")), false)
	var pivot := Node3D.new()
	pivot.position = Vector3(0, h + tower_h - 3.0, main_z + 2.7)
	add_child(pivot)
	hand.get_parent().remove_child(hand)
	pivot.add_child(hand)
	set_meta("clock_hand", pivot)
	# 前庭喷泉
	var fz := d / 2 + 2.0
	cyl(4.0, 4.2, 0.7, Vector3(0, 0.35, fz), stone, 28)
	var water := cyl(3.7, 3.7, 0.1, Vector3(0, 0.66, fz), glass(Color(0.4, 0.7, 0.85), 0.8), 28)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cyl(0.4, 0.6, 2.2, Vector3(0, 1.4, fz), stone, 12)
	var jet := CPUParticles3D.new()
	jet.amount = 80
	jet.lifetime = 1.4
	jet.direction = Vector3(0, 1, 0)
	jet.spread = 14.0
	jet.initial_velocity_min = 4.0
	jet.initial_velocity_max = 5.5
	jet.gravity = Vector3(0, -9.8, 0)
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	var qm := mat(Color(0.9, 0.96, 1.0), 0.2)
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = qm
	jet.mesh = q
	jet.position = Vector3(0, 2.6, fz)
	add_child(jet)
	solid(Vector3(8.0, 1.0, 8.0), Vector3(0, 0.5, fz))
	# 校门（前方）
	var gz := d / 2 + 14.0
	for sx in [-1, 1]:
		box(Vector3(1.2, 5.0, 1.2), Vector3(sx * 5.0, 2.5, gz), stone)
		solid(Vector3(1.2, 5.0, 1.2), Vector3(sx * 5.0, 2.5, gz))
	box(Vector3(11.5, 1.2, 1.4), Vector3(0, 5.4, gz), brick)
	var gl := Label3D.new()
	gl.text = "星 湾 大 学  STARBAY UNIVERSITY"
	gl.font = UITheme.font_bold()
	gl.font_size = 80
	gl.pixel_size = 0.012
	gl.outline_size = 10
	gl.position = Vector3(0, 5.4, gz + 0.72)
	add_child(gl)
	# 校训石碑
	box(Vector3(3.6, 1.6, 0.6), Vector3(-9.0, 0.8, d / 2 + 8.0), mat(ArtStyle.sw("stone_dark"), 0.9))
	var motto := Label3D.new()
	motto.text = "求真 · 共生 · 致远"
	motto.font_size = 72
	motto.pixel_size = 0.01
	motto.modulate = ArtStyle.sw("gold")
	motto.position = Vector3(-9.0, 0.9, d / 2 + 8.32)
	add_child(motto)
	# 草坪长椅
	for sx in [-1, 1]:
		for k in 2:
			var bx: float = sx * (6.0 + k * 5.0)
			box(Vector3(2.0, 0.1, 0.6), Vector3(bx, 0.48, d / 2 + 6.0), mat(ArtStyle.sw("wood_light")))
			box(Vector3(2.0, 0.5, 0.08), Vector3(bx, 0.75, d / 2 + 5.72), mat(ArtStyle.sw("wood_light")))
	big_sign("星 湾 大 学", h - 2.0, "🎓")


func _process(delta: float) -> void:
	super._process(delta)
	var p = get_meta("clock_hand", null)
	if p:
		(p as Node3D).rotation.z = -State.hour_f() / 12.0 * TAU
