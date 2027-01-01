extends RefCounted
## 室内细节物件库（v24）：桌面小物 / 墙面 / 地面 / 天花 / 业态招牌物件 / 未来设施家具。
## 约定与 furniture.gd 一致：底面中心 (0,0,0)，正面朝 -Z（由调用方旋转）。桌面物件的 y 从 0 起（由调用方抬到桌面高度）。
## 材质走 Furniture.m() 的共享缓存；小物件一律不投影（省阴影开销）。

const F := preload("res://scripts/interior/furniture.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

## 能生成的类型（furniture.gd 遇到未知类型时查询）
const KINDS := [
	# 桌面
	"cup", "mug", "plate_set", "laptop", "papers", "vase", "tissue", "books_stack", "phone", "remote", "fruit_bowl",
	"rice_cooker", "kettle", "microwave", "cutting_board", "napkin", "chopsticks", "cake_display", "cup_tower", "grinder",
	"tip_jar", "photo_frame", "pen_cup", "keyboard_set", "globe", "scale", "bp_monitor", "hand_sanitizer", "menu_stand", "price_tag",
	# 墙面
	"wall_clock", "ac_unit", "switch", "poster", "notice_board", "exit_sign", "extinguisher", "neon_sign", "tv_wall", "calendar",
	"schedule_board", "xray_box", "kid_drawings", "hose_rack", "helmet_rack", "shampoo_row", "sticky_wall", "towel_rack",
	# 地面
	"trash_bin", "umbrella_stand", "coat_rack", "shoe_cabinet", "laundry_basket", "toy_box", "easel", "yoga_mats", "ball_rack",
	"basket_stack", "mannequin", "shoe_rack", "book_cart", "magazine_rack", "iv_stand", "wheelchair", "file_cabinet", "parcel_pile",
	"pack_table", "oden", "hotdog", "speaker", "camera_rig", "softbox", "server_rack", "holo_table", "robot_arm", "grow_rack",
	"pod_seat", "aquarium", "nightstand", "side_table", "floor_cushion", "bean_bag", "tea_station", "wash_basin", "spotlight",
	"snack_counter", "display_case", "fitting_room", "promo_stand", "water_heater", "robot_bench", "control_desk", "capsule_bed",
	"green_wall", "smart_panel", "reactor_core", "drone_dock", "ticket_gate", "planter_box", "chalk_menu",
	# v29：2056 人机共生 · 六种机器人展品 + 展台
	"bot_companion", "bot_industrial", "bot_medic", "bot_service", "bot_tutor", "bot_rescue", "exhibit_pedestal",
	# 天花
	"ceiling_fan", "vent",
]

## 桌面物件的大致高度（用于堆叠）
static func has_kind(k: String) -> bool:
	return k in KINDS


static func _m(c: Color, r := 0.7, metal := 0.0, e := 0.0) -> Material:
	return F.m(c, r, metal, e)


static func _b(p: Node3D, s: Vector3, pos: Vector3, c: Color, r := 0.7, metal := 0.0, e := 0.0) -> MeshInstance3D:
	return F.box(p, s, pos, _m(c, r, metal, e), false)


static func _c(p: Node3D, rt: float, rb: float, h: float, pos: Vector3, c: Color, r := 0.6, metal := 0.0, e := 0.0, seg := 12) -> MeshInstance3D:
	var mi := F.cyl(p, rt, rb, h, pos, _m(c, r, metal, e), seg)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _s(p: Node3D, r: float, pos: Vector3, c: Color, rough := 0.7, e := 0.0, seg := 8) -> MeshInstance3D:
	var mi := F.sph(p, r, pos, _m(c, rough, 0.0, e), seg)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func sw(k: String, a := 1.0) -> Color:
	return ArtStyle.sw(k, a)


## 生成一件；返回 [节点, 是否实心]
static func make(kind: String, opts: Dictionary, accent: Color, rng: RandomNumberGenerator) -> Array:
	# v29：Blender 高精度机器人（tools/blender/robots_2056.py 产出）存在时优先使用，保留同名 Face 节点与分组语义
	if kind.begins_with("bot_") and Settings.kit_art:
		var gp := "res://assets/models/robots/%s.glb" % kind
		if ResourceLoader.exists(gp):
			var ps = load(gp)
			if ps is PackedScene:
				var root := Node3D.new()
				root.name = kind
				var inst: Node3D = (ps as PackedScene).instantiate()
				# Blender 里正面朝 +Y，导出 glTF（Y-up）后即为 -Z，与 props 约定一致，无需再旋转
				root.add_child(inst)
				var face = inst.find_child("Face", true, false)
				if face is MeshInstance3D:
					var fm := StandardMaterial3D.new()
					fm.albedo_color = sw("neon_cyan")
					fm.emission_enabled = true
					fm.emission = sw("neon_cyan")
					fm.emission_energy_multiplier = 1.6
					(face as MeshInstance3D).material_override = fm
					face.get_parent().remove_child(face)
					root.add_child(face)
					face.name = "Face"
					root.add_to_group("interior_bot_face")
				return [root, true]
	var n := Node3D.new()
	n.name = kind
	var solid := false
	var white := sw("offwhite")
	var dark := sw("graphite")
	var metal := sw("silver")
	var wood := sw("wood")
	match kind:
		# ================================================================ 桌面 ====
		"cup":
			_c(n, 0.045, 0.038, 0.09, Vector3(0, 0.045, 0), Palette_hex(opts, white))
			_c(n, 0.07, 0.07, 0.01, Vector3(0, 0.005, 0), white)
			_c(n, 0.04, 0.04, 0.005, Vector3(0, 0.088, 0), sw("cocoa"))
		"mug":
			var col: Color = [sw("red"), sw("blue"), white, sw("amber"), sw("mint")][rng.randi() % 5]
			_c(n, 0.045, 0.045, 0.1, Vector3(0, 0.05, 0), col)
			_b(n, Vector3(0.015, 0.05, 0.035), Vector3(0.055, 0.05, 0), col)
		"plate_set":
			_c(n, 0.13, 0.1, 0.02, Vector3(0, 0.01, 0), white, 0.3)
			var food: Color = [sw("orange"), sw("amber"), sw("leaf"), sw("coral")][rng.randi() % 4]
			if not opts.get("empty", false):
				_s(n, 0.06, Vector3(0.01, 0.035, 0), food)
			_b(n, Vector3(0.02, 0.01, 0.2), Vector3(0.17, 0.005, 0), metal, 0.3, 0.8)
		"laptop":
			_b(n, Vector3(0.34, 0.015, 0.24), Vector3(0, 0.008, 0), sw("silver"), 0.3, 0.6)
			var lid := _b(n, Vector3(0.34, 0.23, 0.01), Vector3(0, 0.12, 0.12), sw("silver"), 0.3, 0.6)
			lid.rotation.x = -0.25
			var scr := _b(n, Vector3(0.3, 0.19, 0.002), Vector3(0, 0.12, 0.113), sw("blue").lerp(accent, 0.3), 0.3, 0.0, 1.3)
			scr.rotation.x = -0.25
			scr.name = "Screen"
		"papers":
			for i in rng.randi_range(2, 5):
				var pp := _b(n, Vector3(0.21, 0.003, 0.29), Vector3(rng.randf_range(-0.03, 0.03), 0.002 + i * 0.003, rng.randf_range(-0.03, 0.03)), sw("paper"), 0.9)
				pp.rotation.y = rng.randf_range(-0.3, 0.3)
		"vase":
			_c(n, 0.05, 0.07, 0.2, Vector3(0, 0.1, 0), [sw("glass"), sw("lamp_cool", 0.6), white][rng.randi() % 3], 0.2)
			for i in 3:
				var st := _c(n, 0.004, 0.004, 0.18, Vector3((i - 1) * 0.02, 0.28, 0), sw("leaf"))
				st.rotation.z = (i - 1) * 0.25
				_s(n, 0.035, Vector3((i - 1) * 0.05, 0.37, 0), [sw("pink"), sw("yellow"), sw("coral"), sw("lavender")][(i + rng.randi()) % 4])
		"tissue":
			_b(n, Vector3(0.22, 0.08, 0.12), Vector3(0, 0.04, 0), white)
			_b(n, Vector3(0.08, 0.04, 0.03), Vector3(0, 0.09, 0), white, 0.95)
		"books_stack":
			var y := 0.0
			for i in rng.randi_range(2, 4):
				var h := rng.randf_range(0.025, 0.045)
				var bk := _b(n, Vector3(0.2, h, 0.27), Vector3(0, y + h / 2, 0), Color.from_hsv(rng.randf(), 0.5, 0.7))
				bk.rotation.y = rng.randf_range(-0.2, 0.2)
				y += h
		"phone":
			_b(n, Vector3(0.075, 0.01, 0.15), Vector3(0, 0.005, 0), dark, 0.2)
			_b(n, Vector3(0.068, 0.002, 0.14), Vector3(0, 0.011, 0), sw("navy"), 0.2, 0.0, 0.6)
		"remote":
			_b(n, Vector3(0.05, 0.02, 0.18), Vector3(0, 0.01, 0), dark)
		"fruit_bowl":
			_c(n, 0.16, 0.08, 0.07, Vector3(0, 0.035, 0), white, 0.3)
			for i in 6:
				var a := TAU * i / 6.0
				_s(n, 0.045, Vector3(cos(a) * 0.07, 0.08, sin(a) * 0.07), [sw("red"), sw("orange"), sw("yellow"), sw("leaf")][i % 4])
		"rice_cooker":
			_c(n, 0.13, 0.12, 0.2, Vector3(0, 0.1, 0), white, 0.3)
			_c(n, 0.13, 0.13, 0.03, Vector3(0, 0.215, 0), sw("silver"), 0.3, 0.5)
			_b(n, Vector3(0.05, 0.02, 0.01), Vector3(0, 0.12, -0.125), sw("red"), 0.3, 0.0, 1.5)
		"kettle":
			_c(n, 0.07, 0.09, 0.18, Vector3(0, 0.09, 0), metal, 0.2, 0.9)
			_b(n, Vector3(0.02, 0.1, 0.04), Vector3(0.1, 0.12, 0), dark)
			var sp := _c(n, 0.012, 0.02, 0.08, Vector3(-0.1, 0.13, 0), metal, 0.2, 0.9)
			sp.rotation.z = 0.8
			n.set_meta("steam", Vector3(-0.13, 0.18, 0))
		"microwave":
			_b(n, Vector3(0.5, 0.3, 0.38), Vector3(0, 0.15, 0), white, 0.4)
			_b(n, Vector3(0.32, 0.22, 0.01), Vector3(-0.06, 0.15, -0.19), sw("charcoal", 0.8), 0.1)
			_b(n, Vector3(0.08, 0.03, 0.01), Vector3(0.18, 0.24, -0.19), sw("neon_green"), 0.3, 0.0, 1.5)
		"cutting_board":
			_b(n, Vector3(0.38, 0.02, 0.25), Vector3(0, 0.01, 0), sw("clay"))
			_b(n, Vector3(0.2, 0.004, 0.04), Vector3(0.05, 0.022, 0.07), metal, 0.2, 0.9)
			for i in 3:
				_s(n, 0.03, Vector3(-0.1 + i * 0.05, 0.04, -0.05), sw("leaf" if i else "orange"))
		"napkin":
			_b(n, Vector3(0.1, 0.07, 0.06), Vector3(0, 0.035, 0), metal, 0.3, 0.7)
			_b(n, Vector3(0.09, 0.06, 0.04), Vector3(0, 0.09, 0), white, 0.95)
		"chopsticks":
			_c(n, 0.04, 0.035, 0.12, Vector3(0, 0.06, 0), sw("wood_dark"))
			for i in 5:
				var cs := _c(n, 0.004, 0.004, 0.22, Vector3(rng.randf_range(-0.02, 0.02), 0.15, rng.randf_range(-0.02, 0.02)), sw("clay"))
				cs.rotation.z = rng.randf_range(-0.12, 0.12)
		"cake_display":
			_b(n, Vector3(1.0, 0.04, 0.5), Vector3(0, 0.02, 0), sw("wood_dark"))
			_b(n, Vector3(1.0, 0.45, 0.5), Vector3(0, 0.26, 0), sw("glass", 0.25), 0.05)
			for i in 6:
				var x := -0.38 + (i % 3) * 0.38
				var z := -0.1 if i < 3 else 0.12
				_c(n, 0.07, 0.07, 0.08, Vector3(x, 0.08 + (0.2 if i >= 3 else 0.0), z), [sw("pink"), sw("cream"), sw("cocoa"), sw("mint")][i % 4], 0.8)
			_b(n, Vector3(0.96, 0.01, 0.46), Vector3(0, 0.23, 0), sw("glass", 0.4), 0.05)
			_b(n, Vector3(0.9, 0.02, 0.02), Vector3(0, 0.47, -0.24), sw("lamp_soft"), 0.5, 0.0, 2.0)
			solid = true
		"cup_tower":
			for i in 4:
				_c(n, 0.045, 0.04, 0.09, Vector3(0, 0.045 + i * 0.03, 0), [white, sw("pink"), white][i % 3], 0.4)
		"grinder":
			_b(n, Vector3(0.18, 0.28, 0.2), Vector3(0, 0.14, 0), dark, 0.3, 0.4)
			_c(n, 0.06, 0.09, 0.14, Vector3(0, 0.35, 0), sw("glass", 0.5), 0.1)
			_c(n, 0.05, 0.05, 0.06, Vector3(0, 0.31, 0), sw("cocoa"))
		"tip_jar":
			_c(n, 0.06, 0.06, 0.14, Vector3(0, 0.07, 0), sw("glass", 0.45), 0.05)
			for i in 4:
				_c(n, 0.012, 0.012, 0.004, Vector3(rng.randf_range(-0.03, 0.03), 0.01 + i * 0.006, rng.randf_range(-0.03, 0.03)), sw("gold"), 0.3, 0.9)
		"photo_frame":
			var fr := _b(n, Vector3(0.14, 0.18, 0.015), Vector3(0, 0.09, 0), sw("wood_dark"))
			fr.rotation.x = 0.2
			var ph := _b(n, Vector3(0.11, 0.14, 0.002), Vector3(0, 0.09, -0.009), Color.from_hsv(rng.randf(), 0.35, 0.85))
			ph.rotation.x = 0.2
		"pen_cup":
			_c(n, 0.035, 0.035, 0.1, Vector3(0, 0.05, 0), dark)
			for i in 4:
				var pn := _c(n, 0.004, 0.004, 0.14, Vector3((i - 1.5) * 0.012, 0.12, 0), [sw("blue"), sw("red"), dark, sw("amber")][i])
				pn.rotation.z = (i - 1.5) * 0.12
		"keyboard_set":
			_b(n, Vector3(0.42, 0.02, 0.14), Vector3(0, 0.01, 0.1), dark, 0.5)
			_b(n, Vector3(0.06, 0.02, 0.1), Vector3(0.3, 0.01, 0.1), dark, 0.4)
		"globe":
			_c(n, 0.06, 0.08, 0.03, Vector3(0, 0.015, 0), sw("wood_dark"))
			_c(n, 0.008, 0.008, 0.12, Vector3(0, 0.08, 0), sw("gold"), 0.3, 0.8)
			var g := _s(n, 0.1, Vector3(0, 0.22, 0), sw("blue"), 0.5, 0.0, 14)
			g.name = "Globe"
			_s(n, 0.06, Vector3(0.05, 0.25, 0.06), sw("leaf"))
		"scale":
			_b(n, Vector3(0.3, 0.06, 0.3), Vector3(0, 0.03, 0), white, 0.3)
			_b(n, Vector3(0.28, 0.01, 0.28), Vector3(0, 0.065, 0), metal, 0.2, 0.9)
			_b(n, Vector3(0.1, 0.04, 0.01), Vector3(0, 0.03, -0.152), sw("neon_green"), 0.3, 0.0, 1.4)
		"bp_monitor":
			_b(n, Vector3(0.18, 0.1, 0.14), Vector3(0, 0.05, 0), white, 0.3)
			_b(n, Vector3(0.1, 0.05, 0.005), Vector3(0, 0.07, -0.072), sw("navy"), 0.2, 0.0, 1.0)
			_c(n, 0.05, 0.05, 0.12, Vector3(0.15, 0.03, 0), sw("blue"))
		"hand_sanitizer":
			_c(n, 0.03, 0.035, 0.14, Vector3(0, 0.07, 0), sw("lamp_cool", 0.8), 0.1)
			_c(n, 0.01, 0.01, 0.05, Vector3(0, 0.165, 0), white)
		"menu_stand":
			var mb := _b(n, Vector3(0.12, 0.16, 0.005), Vector3(0, 0.08, 0), white, 0.9)
			mb.rotation.x = 0.25
			_b(n, Vector3(0.1, 0.02, 0.005), Vector3(0, 0.12, -0.02), accent)
		"price_tag":
			_b(n, Vector3(0.1, 0.05, 0.005), Vector3(0, 0.025, 0), sw("yellow"), 0.8, 0.0, 0.3)
		# ================================================================ 墙面 ====
		"wall_clock":
			var face := _c(n, 0.18, 0.18, 0.03, Vector3.ZERO, white, 0.4, 0.0, 0.0, 24)
			face.rotation.x = PI / 2
			var rim := _c(n, 0.195, 0.195, 0.025, Vector3(0, 0, 0.005), dark, 0.3, 0.3, 0.0, 24)
			rim.rotation.x = PI / 2
			for i in 12:
				var a := TAU * i / 12.0
				_b(n, Vector3(0.012, 0.03 if i % 3 else 0.045, 0.004), Vector3(sin(a) * 0.15, cos(a) * 0.15, -0.018), dark)
			var hh := Node3D.new()
			hh.name = "HourHand"
			hh.position.z = -0.02
			n.add_child(hh)
			_b(hh, Vector3(0.014, 0.09, 0.004), Vector3(0, 0.045, 0), dark)
			var mh := Node3D.new()
			mh.name = "MinHand"
			mh.position.z = -0.024
			n.add_child(mh)
			_b(mh, Vector3(0.009, 0.13, 0.004), Vector3(0, 0.065, 0), dark)
			n.add_to_group("interior_clock")
		"ac_unit":
			_b(n, Vector3(0.9, 0.28, 0.2), Vector3.ZERO, white, 0.4)
			_b(n, Vector3(0.8, 0.03, 0.02), Vector3(0, -0.1, -0.1), sw("mist"), 0.5)
			_b(n, Vector3(0.04, 0.02, 0.005), Vector3(0.36, 0.08, -0.101), sw("neon_green"), 0.3, 0.0, 1.5)
		"switch":
			_b(n, Vector3(0.08, 0.12, 0.012), Vector3.ZERO, white, 0.4)
			_b(n, Vector3(0.03, 0.05, 0.01), Vector3(0, 0, -0.008), sw("mist"), 0.4)
		"poster":
			var w := float(opts.get("w", 0.6))
			var h := float(opts.get("h", 0.85))
			var bg := Color.from_hsv(rng.randf(), 0.45, 0.85)
			_b(n, Vector3(w, h, 0.005), Vector3.ZERO, bg, 0.9)
			_b(n, Vector3(w * 0.8, h * 0.12, 0.004), Vector3(0, h * 0.3, -0.004), white, 0.9)
			_s(n, w * 0.18, Vector3(0, -h * 0.05, -0.01), bg.lightened(0.35))
			for i in 3:
				_b(n, Vector3(w * rng.randf_range(0.4, 0.75), 0.02, 0.004), Vector3(0, -h * 0.28 - i * 0.04, -0.004), dark, 0.9)
		"notice_board":
			var w := float(opts.get("w", 1.2))
			_b(n, Vector3(w, 0.8, 0.03), Vector3.ZERO, sw("cocoa").lightened(0.2), 0.95)
			_b(n, Vector3(w + 0.06, 0.86, 0.02), Vector3(0, 0, 0.01), sw("wood_dark"))
			for i in rng.randi_range(4, 7):
				var nt := _b(n, Vector3(rng.randf_range(0.16, 0.3), rng.randf_range(0.18, 0.3), 0.004),
					Vector3(rng.randf_range(-w / 2 + 0.2, w / 2 - 0.2), rng.randf_range(-0.25, 0.25), -0.018),
					[sw("paper"), sw("yellow"), sw("pink"), sw("lamp_cool"), white][rng.randi() % 5], 0.95)
				nt.rotation.z = rng.randf_range(-0.12, 0.12)
				_s(n, 0.012, nt.position + Vector3(0, 0.1, -0.006), sw("red"), 0.4)
			n.set_meta("h", 1.6)
		"exit_sign":
			_b(n, Vector3(0.4, 0.15, 0.04), Vector3.ZERO, sw("neon_green"), 0.4, 0.0, 2.2)
			_b(n, Vector3(0.1, 0.1, 0.005), Vector3(-0.1, 0, -0.022), white, 0.4, 0.0, 1.5)
		"extinguisher":
			_c(n, 0.07, 0.07, 0.42, Vector3(0, 0.21, 0), sw("signal_red"), 0.3, 0.2)
			_c(n, 0.03, 0.04, 0.06, Vector3(0, 0.45, 0), dark)
			var ho := _c(n, 0.012, 0.012, 0.25, Vector3(0.06, 0.35, -0.05), dark)
			ho.rotation.z = 0.5
			_b(n, Vector3(0.22, 0.3, 0.005), Vector3(0, 0.8, 0.07), sw("signal_red"), 0.5, 0.0, 0.5)
		"neon_sign":
			var col: Color = [sw("neon_pink"), sw("neon_cyan"), sw("neon_violet"), sw("amber")][rng.randi() % 4]
			var txt := Label3D.new()
			txt.text = str(opts.get("text", ["OPEN", "CHEERS", "星湾", "LIVE"][rng.randi() % 4]))
			txt.font_size = 96
			txt.pixel_size = 0.004
			txt.modulate = col
			txt.outline_size = 20
			txt.outline_modulate = Color(col, 0.35)
			txt.rotation.y = PI
			txt.position.z = -0.02
			n.add_child(txt)
			var l := OmniLight3D.new()
			l.light_color = col
			l.light_energy = 0.7
			l.omni_range = 3.0
			l.position = Vector3(0, 0, -0.4)
			n.add_child(l)
			n.add_to_group("interior_neon")
		"tv_wall":
			_b(n, Vector3(1.3, 0.75, 0.05), Vector3.ZERO, dark, 0.2)
			var s := _b(n, Vector3(1.22, 0.68, 0.005), Vector3(0, 0, -0.028), sw("navy"), 0.2, 0.0, 1.2)
			s.name = "Screen"
			n.add_to_group("interior_screen")
		"calendar":
			_b(n, Vector3(0.3, 0.42, 0.005), Vector3.ZERO, white, 0.9)
			_b(n, Vector3(0.3, 0.1, 0.006), Vector3(0, 0.16, -0.001), sw("red"), 0.8)
			for i in 4:
				for j in 5:
					_b(n, Vector3(0.035, 0.035, 0.002), Vector3(-0.1 + j * 0.05, 0.06 - i * 0.06, -0.004), sw("mist"), 0.9)
		"schedule_board":
			_b(n, Vector3(1.0, 0.7, 0.02), Vector3.ZERO, white, 0.8)
			for i in 5:
				for j in 6:
					_b(n, Vector3(0.13, 0.08, 0.004), Vector3(-0.38 + j * 0.155, 0.24 - i * 0.12, -0.012),
						[sw("pink"), sw("lamp_cool"), sw("yellow"), sw("mint"), white][(i * 3 + j) % 5], 0.9)
		"xray_box":
			_b(n, Vector3(0.7, 0.5, 0.06), Vector3.ZERO, white, 0.4)
			_b(n, Vector3(0.62, 0.42, 0.005), Vector3(0, 0, -0.032), sw("lamp_cool"), 0.2, 0.0, 1.6)
			for i in 5:
				_b(n, Vector3(0.3, 0.015, 0.003), Vector3(0, -0.12 + i * 0.06, -0.036), sw("charcoal", 0.6), 0.5)
		"kid_drawings":
			for i in 6:
				var d := _b(n, Vector3(0.3, 0.22, 0.004), Vector3(-0.8 + i * 0.32, rng.randf_range(-0.05, 0.05), 0), white, 0.95)
				d.rotation.z = rng.randf_range(-0.1, 0.1)
				_s(n, 0.05, d.position + Vector3(rng.randf_range(-0.06, 0.06), 0, -0.005), Color.from_hsv(rng.randf(), 0.7, 0.9), 0.9)
				_b(n, Vector3(0.2, 0.02, 0.003), d.position + Vector3(0, -0.07, -0.004), sw("leaf"), 0.9)
		"hose_rack":
			_b(n, Vector3(0.8, 0.06, 0.2), Vector3(0, 0.4, 0), sw("signal_red"))
			for i in 3:
				var r := _c(n, 0.18, 0.18, 0.12, Vector3(-0.25 + i * 0.25, 0.2, -0.05), sw("mist"), 0.8, 0.0, 0.0, 16)
				r.rotation.x = PI / 2
		"helmet_rack":
			_b(n, Vector3(1.2, 0.04, 0.25), Vector3(0, 0, 0), sw("wood_dark"))
			for i in 4:
				_s(n, 0.13, Vector3(-0.45 + i * 0.3, 0.12, -0.02), sw("amber" if i % 2 else "signal_red"), 0.3, 0.0, 10)
		"shampoo_row":
			_b(n, Vector3(1.0, 0.03, 0.15), Vector3(0, 0, 0), white)
			for i in 7:
				_c(n, 0.03, 0.035, rng.randf_range(0.14, 0.22), Vector3(-0.42 + i * 0.14, 0.1, -0.02), Color.from_hsv(rng.randf(), 0.5, 0.85), 0.3)
		"sticky_wall":
			for i in 18:
				var st := _b(n, Vector3(0.12, 0.12, 0.003), Vector3(-0.8 + (i % 6) * 0.3 + rng.randf_range(-0.03, 0.03), 0.3 - (i / 6) * 0.25, 0),
					[sw("yellow"), sw("pink"), sw("mint"), sw("lamp_cool")][rng.randi() % 4], 0.95)
				st.rotation.z = rng.randf_range(-0.15, 0.15)
		"towel_rack":
			_b(n, Vector3(0.7, 0.03, 0.08), Vector3(0, 0, 0), metal, 0.2, 0.9)
			for i in 3:
				_b(n, Vector3(0.18, 0.4, 0.03), Vector3(-0.22 + i * 0.22, -0.2, -0.02), [white, sw("lamp_cool"), sw("mint")][i], 0.95)
		# ================================================================ 地面 ====
		"trash_bin":
			_c(n, 0.17, 0.14, 0.45, Vector3(0, 0.225, 0), [dark, sw("leaf"), sw("blue")][rng.randi() % 3], 0.5)
			_c(n, 0.18, 0.18, 0.03, Vector3(0, 0.46, 0), dark.darkened(0.2))
		"umbrella_stand":
			_c(n, 0.12, 0.12, 0.45, Vector3(0, 0.225, 0), metal, 0.3, 0.7)
			for i in 3:
				var u := _c(n, 0.015, 0.03, 0.8, Vector3((i - 1) * 0.05, 0.6, 0), [sw("blue"), sw("red"), dark][i])
				u.rotation.z = (i - 1) * 0.12
		"coat_rack":
			_c(n, 0.2, 0.2, 0.03, Vector3(0, 0.015, 0), dark)
			_c(n, 0.02, 0.02, 1.75, Vector3(0, 0.88, 0), sw("wood_dark"))
			for i in 4:
				var a := TAU * i / 4.0
				var hk := _c(n, 0.012, 0.012, 0.16, Vector3(cos(a) * 0.07, 1.65, sin(a) * 0.07), sw("wood_dark"))
				hk.rotation = Vector3(sin(a) * 0.9, 0, -cos(a) * 0.9)
			if rng.randf() < 0.7:
				_b(n, Vector3(0.36, 0.7, 0.14), Vector3(0.12, 1.28, 0), [sw("stone_dark"), sw("cocoa"), sw("navy")][rng.randi() % 3], 0.95)
		"shoe_cabinet":
			_b(n, Vector3(1.0, 0.9, 0.35), Vector3(0, 0.45, 0), sw("clay"), 0.6)
			_b(n, Vector3(0.01, 0.8, 0.01), Vector3(0, 0.45, -0.18), sw("wood_dark"))
			for i in 3:
				_b(n, Vector3(0.12, 0.08, 0.26), Vector3(-0.35 + i * 0.3, 0.94, 0), [dark, white, sw("red")][i], 0.6)
			solid = true
		"laundry_basket":
			_c(n, 0.22, 0.18, 0.5, Vector3(0, 0.25, 0), sw("sand"), 0.95)
			_s(n, 0.15, Vector3(0.03, 0.46, 0), sw("lamp_cool"), 0.95)
		"toy_box":
			_b(n, Vector3(0.8, 0.45, 0.5), Vector3(0, 0.225, 0), sw("amber"), 0.6)
			for i in 5:
				_s(n, rng.randf_range(0.06, 0.1), Vector3(rng.randf_range(-0.3, 0.3), 0.48, rng.randf_range(-0.15, 0.15)),
					[sw("red"), sw("blue"), sw("grass"), sw("pink"), sw("yellow")][i], 0.6)
			solid = true
		"easel":
			for s in [-1, 1]:
				var lg := _c(n, 0.015, 0.015, 1.5, Vector3(s * 0.25, 0.72, 0), sw("wood"))
				lg.rotation.z = s * 0.15
			var bl := _c(n, 0.015, 0.015, 1.4, Vector3(0, 0.68, 0.25), sw("wood"))
			bl.rotation.x = -0.35
			_b(n, Vector3(0.6, 0.45, 0.02), Vector3(0, 1.05, -0.03), white, 0.9)
			_s(n, 0.1, Vector3(-0.1, 1.08, -0.05), Color.from_hsv(rng.randf(), 0.6, 0.9), 0.9)
			_s(n, 0.07, Vector3(0.12, 0.98, -0.05), Color.from_hsv(rng.randf(), 0.6, 0.9), 0.9)
		"yoga_mats":
			for i in 4:
				var y := _b(n, Vector3(0.6, 0.012, 1.7), Vector3(-0.99 + i * 0.66, 0.006, 0), [sw("lavender"), sw("mint"), sw("coral"), sw("lamp_cool")][i], 0.95)
				y.rotation.y = rng.randf_range(-0.03, 0.03)
		"ball_rack":
			_b(n, Vector3(1.2, 0.05, 0.4), Vector3(0, 0.5, 0), metal, 0.3, 0.6)
			_b(n, Vector3(1.2, 0.05, 0.4), Vector3(0, 0.05, 0), metal, 0.3, 0.6)
			for s in [-0.58, 0.58]:
				_b(n, Vector3(0.04, 0.55, 0.4), Vector3(s, 0.27, 0), metal, 0.3, 0.6)
			for i in 3:
				_s(n, 0.2, Vector3(-0.38 + i * 0.38, 0.73, 0), [sw("lavender"), sw("lamp_cool"), sw("pink")][i], 0.5, 0.0, 12)
			solid = true
		"basket_stack":
			for i in 5:
				_b(n, Vector3(0.45, 0.2, 0.32), Vector3(0, 0.1 + i * 0.06, 0), sw("red"), 0.5)
		"mannequin":
			_c(n, 0.18, 0.18, 0.03, Vector3(0, 0.015, 0), dark)
			_c(n, 0.015, 0.015, 0.9, Vector3(0, 0.45, 0), metal, 0.2, 0.9)
			_c(n, 0.17, 0.13, 0.6, Vector3(0, 1.2, 0), [sw("rose"), sw("navy"), sw("mint"), sw("cream")][rng.randi() % 4], 0.9)
			_s(n, 0.1, Vector3(0, 1.62, 0), white, 0.4)
		"shoe_rack":
			for L in 4:
				_b(n, Vector3(1.2, 0.03, 0.35), Vector3(0, 0.2 + L * 0.3, 0), sw("wood_dark"))
				for i in 4:
					_b(n, Vector3(0.12, 0.08, 0.26), Vector3(-0.45 + i * 0.3, 0.26 + L * 0.3, 0), Color.from_hsv(rng.randf(), 0.4, 0.7), 0.6)
			for s in [-0.6, 0.6]:
				_b(n, Vector3(0.03, 1.2, 0.35), Vector3(s, 0.6, 0), sw("wood_dark"))
			solid = true
		"book_cart":
			_b(n, Vector3(0.8, 0.04, 0.4), Vector3(0, 0.35, 0), sw("wood"))
			_b(n, Vector3(0.8, 0.04, 0.4), Vector3(0, 0.75, 0), sw("wood"))
			for L in [0.37, 0.77]:
				for i in 10:
					_b(n, Vector3(0.05, 0.24, 0.2), Vector3(-0.35 + i * 0.075, L + 0.12, 0), Color.from_hsv(rng.randf(), 0.5, 0.7), 0.8)
			for sx in [-0.35, 0.35]:
				for sz in [-0.15, 0.15]:
					_s(n, 0.04, Vector3(sx, 0.04, sz), dark)
		"magazine_rack":
			for L in 3:
				var sh := _b(n, Vector3(0.9, 0.02, 0.25), Vector3(0, 0.35 + L * 0.35, 0), metal, 0.3, 0.7)
				sh.rotation.x = 0.4
				for i in 4:
					var mg := _b(n, Vector3(0.2, 0.28, 0.01), Vector3(-0.32 + i * 0.22, 0.48 + L * 0.35, 0.02), Color.from_hsv(rng.randf(), 0.55, 0.85), 0.8)
					mg.rotation.x = 0.4
			for s in [-0.45, 0.45]:
				_b(n, Vector3(0.03, 1.3, 0.3), Vector3(s, 0.65, 0), metal, 0.3, 0.7)
			solid = true
		"iv_stand":
			_c(n, 0.22, 0.22, 0.03, Vector3(0, 0.03, 0), metal, 0.3, 0.8)
			_c(n, 0.012, 0.012, 1.9, Vector3(0, 0.95, 0), metal, 0.2, 0.9)
			_b(n, Vector3(0.14, 0.2, 0.05), Vector3(0.08, 1.75, 0), sw("lamp_cool", 0.6), 0.1)
		"wheelchair":
			_b(n, Vector3(0.5, 0.06, 0.45), Vector3(0, 0.5, 0), dark, 0.5)
			_b(n, Vector3(0.5, 0.45, 0.05), Vector3(0, 0.75, 0.22), dark, 0.5)
			for s in [-1, 1]:
				var wh := _c(n, 0.28, 0.28, 0.03, Vector3(s * 0.28, 0.3, 0.05), metal, 0.3, 0.8, 0.0, 18)
				wh.rotation.z = PI / 2
		"file_cabinet":
			_b(n, Vector3(0.5, 1.3, 0.6), Vector3(0, 0.65, 0), sw("mist"), 0.4, 0.3)
			for i in 4:
				_b(n, Vector3(0.46, 0.005, 0.01), Vector3(0, 0.3 + i * 0.3, -0.305), dark)
				_b(n, Vector3(0.12, 0.025, 0.02), Vector3(0, 0.45 + i * 0.3 - 0.15, -0.31), metal, 0.2, 0.9)
			solid = true
		"parcel_pile":
			for i in rng.randi_range(6, 10):
				var s := Vector3(rng.randf_range(0.25, 0.5), rng.randf_range(0.18, 0.4), rng.randf_range(0.25, 0.45))
				var bx := _b(n, s, Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.4, 0.4)), sw("sand").lerp(sw("cocoa"), rng.randf() * 0.4), 0.95)
				bx.position.y = s.y / 2 + (0.3 if i > 5 else 0.0)
				bx.rotation.y = rng.randf_range(-0.4, 0.4)
				_b(n, Vector3(s.x * 0.3, 0.004, s.z * 0.4), bx.position + Vector3(0, s.y / 2 + 0.002, 0), white, 0.9)
			solid = true
		"pack_table":
			F.box(n, Vector3(1.6, 0.05, 0.8), Vector3(0, 0.85, 0), _m(sw("wood")))
			for sx in [-0.75, 0.75]:
				for sz in [-0.35, 0.35]:
					_b(n, Vector3(0.05, 0.85, 0.05), Vector3(sx, 0.42, sz), metal, 0.3, 0.7)
			_c(n, 0.08, 0.08, 0.06, Vector3(0.4, 0.9, 0), sw("amber"), 0.4)
			_b(n, Vector3(0.4, 0.2, 0.3), Vector3(-0.3, 0.97, 0), sw("sand"), 0.95)
			solid = true
		"oden":
			_b(n, Vector3(0.7, 0.8, 0.5), Vector3(0, 0.4, 0), metal, 0.3, 0.7)
			_b(n, Vector3(0.64, 0.05, 0.44), Vector3(0, 0.82, 0), sw("cocoa").lightened(0.2), 0.2)
			for i in 8:
				var sk := _c(n, 0.006, 0.006, 0.25, Vector3(-0.25 + (i % 4) * 0.16, 0.9, -0.1 + (i / 4) * 0.2), sw("clay"))
				_s(n, 0.04, sk.position + Vector3(0, 0.02, 0), [sw("amber"), white, sw("cocoa")][i % 3])
			n.set_meta("steam", Vector3(0, 0.95, 0))
			solid = true
		"hotdog":
			_b(n, Vector3(0.5, 0.35, 0.4), Vector3(0, 1.15, 0), sw("glass", 0.3), 0.05)
			for i in 5:
				var hd := _c(n, 0.02, 0.02, 0.35, Vector3(0, 1.05 + (i % 2) * 0.08, -0.12 + i * 0.06), sw("coral"))
				hd.rotation.z = PI / 2
			_b(n, Vector3(0.5, 0.02, 0.4), Vector3(0, 0.98, 0), metal, 0.2, 0.9)
		"speaker":
			_b(n, Vector3(0.45, 0.9, 0.4), Vector3(0, 0.45, 0), dark, 0.5)
			for y in [0.3, 0.65]:
				var cone := _c(n, 0.13 if y < 0.5 else 0.08, 0.13 if y < 0.5 else 0.08, 0.02, Vector3(0, y, -0.2), sw("ink"), 0.8, 0.0, 0.0, 16)
				cone.rotation.x = PI / 2
				cone.name = "Cone"
			n.add_to_group("interior_speaker")
			solid = true
		"camera_rig":
			for i in 3:
				var a := TAU * i / 3.0
				var lg := _c(n, 0.012, 0.012, 1.3, Vector3(cos(a) * 0.2, 0.62, sin(a) * 0.2), dark)
				lg.rotation = Vector3(sin(a) * 0.3, 0, -cos(a) * 0.3)
			_b(n, Vector3(0.25, 0.22, 0.45), Vector3(0, 1.35, 0), dark, 0.3)
			var ln := _c(n, 0.07, 0.07, 0.2, Vector3(0, 1.35, -0.3), sw("ink"), 0.2)
			ln.rotation.x = PI / 2
			_s(n, 0.02, Vector3(0.1, 1.48, 0.2), sw("red"), 0.3, 3.0)
		"softbox":
			_c(n, 0.012, 0.012, 1.8, Vector3(0, 0.9, 0), dark)
			var sb := _b(n, Vector3(0.6, 0.6, 0.05), Vector3(0, 1.85, 0), white, 0.9, 0.0, 1.8)
			sb.rotation.x = 0.3
			var l := SpotLight3D.new()
			l.light_color = sw("lamp_soft")
			l.light_energy = 1.2
			l.spot_range = 6.0
			l.spot_angle = 40.0
			l.position = Vector3(0, 1.85, -0.1)
			l.rotation.x = -0.3
			n.add_child(l)
		"server_rack":
			_b(n, Vector3(0.6, 2.0, 0.8), Vector3(0, 1.0, 0), sw("ink"), 0.3, 0.3)
			for i in 12:
				_b(n, Vector3(0.52, 0.1, 0.005), Vector3(0, 0.25 + i * 0.14, -0.401), dark, 0.4)
				var led := _b(n, Vector3(0.02, 0.02, 0.005), Vector3(0.2, 0.25 + i * 0.14, -0.404), [sw("neon_green"), sw("neon_cyan"), sw("amber")][i % 3], 0.3, 0.0, 3.0)
				led.name = "Led%d" % i
			n.add_to_group("interior_blink")
			solid = true
		"holo_table":
			_c(n, 0.7, 0.8, 0.9, Vector3(0, 0.45, 0), sw("ink"), 0.2, 0.4, 0.0, 24)
			_c(n, 0.65, 0.65, 0.02, Vector3(0, 0.91, 0), sw("neon_cyan"), 0.2, 0.0, 2.0, 24)
			var holo := _s(n, 0.35, Vector3(0, 1.4, 0), sw("neon_cyan", 0.25), 0.1, 2.5, 16)
			holo.name = "Holo"
			n.add_to_group("interior_holo")
			solid = true
		# ---------------------------------------------------------- v29：2056 人机共生机器人展品 ----
		"bot_companion":
			# 家庭陪伴型：圆润躯干 + 柔光屏"脸"（呼吸灯）
			var body := _s(n, 0.28, Vector3(0, 0.55, 0), white, 0.35, 0.0, 14)
			body.scale = Vector3(1, 1.25, 1)
			var head := _s(n, 0.2, Vector3(0, 1.02, 0), white, 0.3, 0.0, 14)
			var face := _s(n, 0.15, Vector3(0, 1.02, 0.13), sw("neon_cyan"), 0.1, 1.6, 12)
			face.scale = Vector3(1, 0.85, 0.3)
			face.name = "Face"
			n.add_to_group("interior_bot_face")
			for s in [-1, 1]:
				var arm := _c(n, 0.05, 0.06, 0.5, Vector3(s * 0.3, 0.55, 0), white, 0.35)
				arm.rotation.z = s * 0.3
			_c(n, 0.22, 0.26, 0.1, Vector3(0, 0.05, 0), sw("mist"), 0.4, 0.2, 0.0, 14)
			solid = true
		"bot_industrial":
			# 产业协作型：双臂 + 履带底盘，工业黄黑
			_b(n, Vector3(0.9, 0.3, 0.6), Vector3(0, 0.15, 0), dark, 0.4, 0.5)
			for s in [-1, 1]:
				_c(n, 0.14, 0.14, 0.32, Vector3(s * 0.4, 0.15, 0), sw("ink"), 0.5, 0.3, 0.0, 10).rotation.z = PI / 2
			_b(n, Vector3(0.7, 0.55, 0.5), Vector3(0, 0.6, 0), sw("amber"), 0.4, 0.3)
			for i in 4:
				_b(n, Vector3(0.02, 0.5, 0.5), Vector3(-0.34 + i * 0.23, 0.6, 0.26), sw("ink"), 0.5)
			for s in [-1, 1]:
				var shoulder := Node3D.new()
				shoulder.position = Vector3(s * 0.38, 0.95, 0)
				n.add_child(shoulder)
				var seg1 := _b(shoulder, Vector3(0.1, 0.5, 0.1), Vector3(0, 0.25, 0), sw("amber"), 0.4, 0.3)
				var elbow := Node3D.new()
				elbow.position = Vector3(0, 0.5, 0)
				shoulder.add_child(elbow)
				elbow.rotation.x = s * 0.5
				_b(elbow, Vector3(0.08, 0.4, 0.08), Vector3(0, 0.2, 0), sw("amber"), 0.4, 0.3)
				_s(elbow, 0.06, Vector3(0, 0.42, 0), dark, 0.3, 0.0, 8)
			solid = true
		"bot_medic":
			# 医疗看护型：无菌白机身 + 精密臂 + 胸前十字灯
			_c(n, 0.22, 0.26, 1.0, Vector3(0, 0.5, 0), white, 0.2, 0.1, 0.0, 14)
			_s(n, 0.18, Vector3(0, 1.15, 0), white, 0.2, 0.0, 14)
			for s in [-1, 1]:
				_s(n, 0.03, Vector3(s * 0.06, 1.18, 0.16), sw("sky"), 0.1, 1.2, 8)
			_b(n, Vector3(0.14, 0.14, 0.02), Vector3(0, 0.72, 0.24), sw("signal_red"), 0.3, 0.0, 1.4)
			_b(n, Vector3(0.04, 0.14, 0.02), Vector3(0, 0.72, 0.245), white, 0.3, 0.0, 1.4)
			var arm := Node3D.new()
			arm.position = Vector3(0.24, 0.85, 0)
			n.add_child(arm)
			_c(arm, 0.045, 0.05, 0.5, Vector3(0, -0.05, 0), white, 0.25).rotation.z = -0.9
			var fore := Node3D.new()
			fore.position = Vector3(0.4, -0.35, 0)
			arm.add_child(fore)
			_c(fore, 0.035, 0.04, 0.4, Vector3(0, -0.2, 0), white, 0.25).rotation.z = 0.6
			solid = true
		"bot_service":
			# 城市服务型（四足）：静态展示步态 + 模块化背包
			var torso := _b(n, Vector3(0.4, 0.2, 0.7), Vector3(0, 0.45, 0), sw("graphite"), 0.4, 0.4)
			for sx in [-1, 1]:
				for sz in [-1, 1]:
					var leg := Node3D.new()
					leg.position = Vector3(sx * 0.2, 0.45, sz * 0.32)
					n.add_child(leg)
					leg.rotation.x = sz * (0.35 if sx == sz else -0.2)
					_c(leg, 0.035, 0.04, 0.24, Vector3(0, -0.12, 0), sw("ink"), 0.4).rotation.x = -0.4 * sz
					var lower := Node3D.new()
					lower.position = Vector3(0, -0.24, 0)
					leg.add_child(lower)
					lower.rotation.x = 0.7 * sz
					_c(lower, 0.03, 0.035, 0.22, Vector3(0, -0.11, 0), sw("ink"), 0.4)
			_b(n, Vector3(0.3, 0.22, 0.3), Vector3(0, 0.62, -0.25), sw("amber"), 0.4, 0.2)
			_s(n, 0.05, Vector3(0.16, 0.5, 0.36), sw("neon_cyan"), 0.3, 2.0, 8)
			solid = true
		"bot_tutor":
			# 教育伴学型：环形悬浮灯圈取代双腿
			var tm := TorusMesh.new()
			tm.inner_radius = 0.16
			tm.outer_radius = 0.22
			tm.ring_segments = 6
			tm.rings = 16
			var ring := MeshInstance3D.new()
			ring.mesh = tm
			ring.material_override = _m(sw("neon_pink"), 0.2, 0.0, 2.2)
			ring.position = Vector3(0, 0.18, 0)
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.add_child(ring)
			var body := _s(n, 0.24, Vector3(0, 0.65, 0), sw("lavender"), 0.25, 0.4, 14)
			body.scale = Vector3(1, 1.15, 1)
			var face := _s(n, 0.14, Vector3(0, 0.68, 0.15), sw("neon_cyan"), 0.1, 1.4, 12)
			face.scale = Vector3(1, 0.8, 0.25)
			face.name = "Face"
			n.add_to_group("interior_bot_face")
			solid = true
		"bot_rescue":
			# 探索应急型（六足）：橙黑救援配色 + 探照灯
			_c(n, 0.16, 0.2, 0.55, Vector3(0, 0.42, 0), sw("orange"), 0.5, 0.4, 0.0, 10).rotation.x = PI / 2
			for i in 3:
				for s in [-1, 1]:
					var leg := Node3D.new()
					leg.position = Vector3(s * 0.16, 0.42, -0.22 + i * 0.22)
					n.add_child(leg)
					leg.rotation = Vector3(0, 0, s * (0.6 + i * 0.1))
					_c(leg, 0.02, 0.025, 0.28, Vector3(0, -0.14, 0), sw("ink"), 0.5)
					var tip := Node3D.new()
					tip.position = Vector3(0, -0.28, 0)
					leg.add_child(tip)
					tip.rotation.z = -s * 0.9
					_c(tip, 0.015, 0.02, 0.22, Vector3(0, -0.11, 0), sw("ink"), 0.5)
			var lamp := _c(n, 0.08, 0.1, 0.1, Vector3(0, 0.5, 0.3), dark, 0.3, 0.4, 0.0, 10)
			lamp.rotation.x = PI / 2
			var l := SpotLight3D.new()
			l.light_color = sw("amber")
			l.light_energy = 1.6
			l.spot_range = 8.0
			l.spot_angle = 28.0
			l.position = Vector3(0, 0.5, 0.36)
			n.add_child(l)
			solid = true
		"exhibit_pedestal":
			# 展台：圆形底座 + 说明牌 + 聚光灯
			var d := float(opts.get("d", 0.9))
			_c(n, d / 2.0, d / 2.0 + 0.06, 0.55, Vector3(0, 0.275, 0), sw("mist"), 0.35, 0.15, 0.0, 24)
			_c(n, d / 2.0 - 0.03, d / 2.0 - 0.03, 0.02, Vector3(0, 0.56, 0), sw("neon_cyan"), 0.2, 0.0, 1.4, 24)
			var lbl := Label3D.new()
			lbl.text = str(opts.get("text", ""))
			lbl.font_size = 40
			lbl.pixel_size = 0.006
			lbl.outline_size = 8
			lbl.modulate = sw("white")
			lbl.position = Vector3(0, 0.68, d / 2.0 + 0.02)
			n.add_child(lbl)
			var sl := SpotLight3D.new()
			sl.light_color = sw("white")
			sl.light_energy = 1.6
			sl.spot_range = 3.0
			sl.spot_angle = 22.0
			sl.position = Vector3(0, 2.4, 0)
			sl.rotation.x = -PI / 2
			n.add_child(sl)
			solid = true
		"robot_arm":
			_c(n, 0.25, 0.3, 0.2, Vector3(0, 0.1, 0), sw("ink"), 0.3, 0.5)
			var j1 := Node3D.new()
			j1.name = "Arm"
			j1.position.y = 0.2
			n.add_child(j1)
			_b(j1, Vector3(0.12, 0.8, 0.12), Vector3(0, 0.4, 0), sw("amber"), 0.4, 0.3)
			var j2 := Node3D.new()
			j2.position.y = 0.8
			j1.add_child(j2)
			j2.rotation.x = -1.0
			_b(j2, Vector3(0.1, 0.6, 0.1), Vector3(0, 0.3, 0), sw("amber"), 0.4, 0.3)
			_s(j2, 0.07, Vector3(0, 0.62, 0), dark)
			n.add_to_group("interior_robot")
			solid = true
		"grow_rack":
			var w := float(opts.get("w", 2.4))
			for L in 4:
				_b(n, Vector3(w, 0.05, 0.6), Vector3(0, 0.2 + L * 0.5, 0), white, 0.5)
				_b(n, Vector3(w - 0.1, 0.02, 0.5), Vector3(0, 0.66 + L * 0.5, 0), sw("neon_pink"), 0.3, 0.0, 2.2)
				for i in int(w / 0.18):
					_s(n, 0.07, Vector3(-w / 2 + 0.12 + i * 0.18, 0.28 + L * 0.5, rng.randf_range(-0.1, 0.1)), sw("leaf").lerp(sw("grass"), rng.randf()), 0.9, 0.0, 6)
			for s in [-1, 1]:
				_b(n, Vector3(0.05, 2.2, 0.6), Vector3(s * w / 2, 1.1, 0), metal, 0.3, 0.7)
			solid = true
		"pod_seat":
			var c: Color = [sw("offwhite"), sw("mint"), sw("lavender")][rng.randi() % 3]
			var sh := _s(n, 0.55, Vector3(0, 0.7, 0), c, 0.3, 0.0, 16)
			sh.scale = Vector3(1, 1.1, 1)
			_b(n, Vector3(0.7, 0.9, 0.5), Vector3(0, 0.7, -0.38), sw("ink", 0.9), 0.2)
			_b(n, Vector3(0.6, 0.12, 0.5), Vector3(0, 0.45, -0.1), sw("steel_blue"), 0.9)
			solid = true
		"aquarium":
			_b(n, Vector3(1.4, 0.8, 0.5), Vector3(0, 0.4, 0), sw("wood_dark"))
			_b(n, Vector3(1.36, 0.7, 0.46), Vector3(0, 1.15, 0), sw("lamp_cool", 0.35), 0.05, 0.0, 0.8)
			for i in 5:
				var fish := _b(n, Vector3(0.1, 0.05, 0.02), Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(0.95, 1.35), rng.randf_range(-0.12, 0.12)), [sw("orange"), sw("yellow"), sw("red")][i % 3], 0.3, 0.0, 0.6)
				fish.name = "Fish%d" % i
			for i in 4:
				_c(n, 0.015, 0.02, rng.randf_range(0.2, 0.4), Vector3(-0.5 + i * 0.3, 0.95, 0.1), sw("leaf"))
			n.add_to_group("interior_aquarium")
			solid = true
		"nightstand":
			_b(n, Vector3(0.45, 0.5, 0.4), Vector3(0, 0.25, 0), sw("clay"), 0.6)
			_b(n, Vector3(0.35, 0.005, 0.01), Vector3(0, 0.35, -0.2), sw("wood_dark"))
			_c(n, 0.06, 0.06, 0.02, Vector3(-0.1, 0.51, 0), dark)
			_c(n, 0.01, 0.01, 0.22, Vector3(-0.1, 0.62, 0), dark)
			_c(n, 0.07, 0.11, 0.14, Vector3(-0.1, 0.78, 0), sw("sand"), 0.8, 0.0, 1.3)
			_b(n, Vector3(0.075, 0.01, 0.15), Vector3(0.12, 0.505, 0.02), dark, 0.2)
			n.add_to_group("interior_nightlamp")
			solid = true
		"side_table":
			_c(n, 0.25, 0.25, 0.03, Vector3(0, 0.55, 0), sw("wood_dark"), 0.5, 0.0, 0.0, 18)
			_c(n, 0.03, 0.03, 0.55, Vector3(0, 0.27, 0), dark)
			_c(n, 0.15, 0.15, 0.02, Vector3(0, 0.01, 0), dark)
		"floor_cushion":
			for i in 3:
				var cu := _c(n, 0.3, 0.3, 0.12, Vector3(-0.7 + i * 0.7, 0.06, rng.randf_range(-0.1, 0.1)), [sw("coral"), sw("mint"), sw("yellow")][i], 0.95, 0.0, 0.0, 14)
				cu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		"bean_bag":
			var bb := _s(n, 0.45, Vector3(0, 0.3, 0), [sw("amber"), sw("steel_blue"), sw("rose")][rng.randi() % 3], 0.95, 0.0, 12)
			bb.scale = Vector3(1.1, 0.7, 1.1)
		"tea_station":
			F.box(n, Vector3(1.2, 0.9, 0.5), Vector3(0, 0.45, 0), _m(sw("clay")))
			_c(n, 0.1, 0.1, 0.35, Vector3(-0.35, 1.08, 0), sw("red"), 0.3)
			_c(n, 0.1, 0.1, 0.35, Vector3(-0.1, 1.08, 0), sw("silver"), 0.3, 0.7)
			for i in 6:
				_c(n, 0.035, 0.03, 0.07, Vector3(0.15 + (i % 3) * 0.1, 0.94, -0.08 + (i / 3) * 0.14), white, 0.3)
			n.set_meta("steam", Vector3(-0.35, 1.3, 0))
			solid = true
		"wash_basin":
			F.box(n, Vector3(0.8, 0.85, 0.6), Vector3(0, 0.42, 0), _m(white, 0.3))
			var bowl := _c(n, 0.3, 0.2, 0.18, Vector3(0, 0.95, 0), sw("ink"), 0.2, 0.0, 0.0, 16)
			bowl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_b(n, Vector3(0.5, 0.25, 0.45), Vector3(0, 0.85, 0.5), sw("ink"), 0.4)
			_c(n, 0.015, 0.015, 0.3, Vector3(0, 1.15, -0.25), metal, 0.2, 0.9)
			solid = true
		"spotlight":
			_c(n, 0.012, 0.012, 1.8, Vector3(0, 0.9, 0), dark)
			var hd := _c(n, 0.14, 0.18, 0.3, Vector3(0, 1.9, 0), dark, 0.3, 0.4)
			hd.rotation.x = -0.6
			var l := SpotLight3D.new()
			l.light_color = sw("lamp_warm")
			l.light_energy = 2.0
			l.spot_range = 14.0
			l.spot_angle = 18.0
			l.position = Vector3(0, 1.9, -0.1)
			l.rotation.x = -0.35
			n.add_child(l)
		"snack_counter":
			F.box(n, Vector3(2.0, 1.0, 0.6), Vector3(0, 0.5, 0), _m(sw("crimson").darkened(0.2)))
			_b(n, Vector3(0.6, 0.6, 0.45), Vector3(-0.5, 1.3, 0), sw("glass", 0.3), 0.05)
			for i in 20:
				_s(n, 0.035, Vector3(-0.5 + rng.randf_range(-0.22, 0.22), 1.05 + rng.randf() * 0.2, rng.randf_range(-0.15, 0.15)), sw("cream"), 0.9, 0.0, 6)
			for i in 4:
				_c(n, 0.05, 0.04, 0.16, Vector3(0.3 + i * 0.14, 1.08, 0), [sw("red"), sw("blue"), sw("amber"), sw("red")][i], 0.3)
			solid = true
		"display_case":
			var w := float(opts.get("w", 1.4))
			F.box(n, Vector3(w, 0.8, 0.55), Vector3(0, 0.4, 0), _m(sw("wood_dark")))
			_b(n, Vector3(w, 0.35, 0.55), Vector3(0, 0.98, 0), sw("glass", 0.25), 0.05)
			for i in int(w / 0.25):
				_b(n, Vector3(0.14, rng.randf_range(0.06, 0.14), 0.12), Vector3(-w / 2 + 0.18 + i * 0.25, 0.86, rng.randf_range(-0.1, 0.1)), Color.from_hsv(rng.randf(), 0.4, 0.85), 0.4, 0.3)
			_b(n, Vector3(w - 0.05, 0.02, 0.02), Vector3(0, 1.14, -0.26), sw("lamp_soft"), 0.5, 0.0, 2.0)
			solid = true
		"fitting_room":
			F.box(n, Vector3(1.3, 2.2, 0.06), Vector3(0, 1.1, 0.6), _m(sw("clay")))
			for s in [-1, 1]:
				F.box(n, Vector3(0.06, 2.2, 1.2), Vector3(s * 0.65, 1.1, 0), _m(sw("clay")))
			_b(n, Vector3(1.3, 0.03, 0.03), Vector3(0, 2.1, -0.6), metal, 0.2, 0.9)
			var cur := _b(n, Vector3(1.0, 1.9, 0.02), Vector3(-0.1, 1.1, -0.6), accent, 0.95)
			cur.name = "Curtain"
			solid = true
		"promo_stand":
			_c(n, 0.2, 0.2, 0.03, Vector3(0, 0.015, 0), dark)
			_c(n, 0.015, 0.015, 1.2, Vector3(0, 0.6, 0), metal, 0.2, 0.9)
			_b(n, Vector3(0.6, 0.85, 0.02), Vector3(0, 1.4, 0), accent.lightened(0.2), 0.6, 0.0, 0.3)
			_b(n, Vector3(0.5, 0.15, 0.005), Vector3(0, 1.62, -0.013), white, 0.8)
			var tx := Label3D.new()
			tx.text = str(opts.get("text", ["特价", "新品", "限时", "热卖"][rng.randi() % 4]))
			tx.font_size = 80
			tx.pixel_size = 0.004
			tx.modulate = sw("red")
			tx.rotation.y = PI
			tx.position = Vector3(0, 1.3, -0.02)
			n.add_child(tx)
		"water_heater":
			_c(n, 0.18, 0.18, 0.7, Vector3(0, 0.35, 0), white, 0.3)
			_c(n, 0.02, 0.02, 0.1, Vector3(0.1, 0.72, 0), metal, 0.2, 0.9)
			n.set_meta("steam", Vector3(0.1, 0.8, 0))
		"robot_bench":
			F.box(n, Vector3(1.8, 0.85, 0.8), Vector3(0, 0.42, 0), _m(sw("mist"), 0.4, 0.3))
			_s(n, 0.18, Vector3(-0.4, 1.05, 0), sw("offwhite"), 0.3, 0.0, 12)
			_s(n, 0.04, Vector3(-0.47, 1.1, -0.15), sw("neon_cyan"), 0.3, 3.0)
			_s(n, 0.04, Vector3(-0.33, 1.1, -0.15), sw("neon_cyan"), 0.3, 3.0)
			_b(n, Vector3(0.3, 0.2, 0.2), Vector3(0.4, 0.95, 0), sw("amber"), 0.4)
			solid = true
		"control_desk":
			var w := float(opts.get("w", 3.0))
			F.box(n, Vector3(w, 0.8, 0.8), Vector3(0, 0.4, 0), _m(sw("ink"), 0.3, 0.3))
			var tp := _b(n, Vector3(w, 0.04, 0.6), Vector3(0, 0.9, 0.05), dark, 0.3)
			tp.rotation.x = -0.3
			for i in int(w / 0.5):
				_b(n, Vector3(0.4, 0.3, 0.02), Vector3(-w / 2 + 0.3 + i * 0.5, 1.2, 0.3), dark, 0.2)
				_b(n, Vector3(0.36, 0.26, 0.005), Vector3(-w / 2 + 0.3 + i * 0.5, 1.2, 0.288), [sw("neon_cyan"), sw("neon_green"), sw("blue")][i % 3], 0.3, 0.0, 1.6)
			solid = true
		"capsule_bed":
			F.box(n, Vector3(1.2, 1.1, 2.2), Vector3(0, 0.55, 0), _m(white, 0.3))
			_b(n, Vector3(0.9, 0.8, 0.02), Vector3(0, 0.6, -1.1), sw("ink", 0.8), 0.1)
			_b(n, Vector3(0.9, 0.04, 0.02), Vector3(0, 1.0, -1.11), sw("neon_cyan"), 0.3, 0.0, 2.0)
			solid = true
		"green_wall":
			var w := float(opts.get("w", 3.0))
			_b(n, Vector3(w, 2.4, 0.08), Vector3(0, 1.2, 0), sw("forest").darkened(0.3), 0.95)
			for i in int(w * 8):
				_s(n, rng.randf_range(0.08, 0.14), Vector3(rng.randf_range(-w / 2, w / 2), rng.randf_range(0.1, 2.3), -0.06), sw("leaf").lerp(sw("grass"), rng.randf()), 0.9, 0.0, 6)
		"smart_panel":
			_b(n, Vector3(0.4, 0.28, 0.02), Vector3.ZERO, sw("ink"), 0.2)
			_b(n, Vector3(0.36, 0.24, 0.005), Vector3(0, 0, -0.012), sw("neon_cyan"), 0.3, 0.0, 1.2)
			n.add_to_group("interior_screen")
		"reactor_core":
			_c(n, 1.2, 1.4, 0.4, Vector3(0, 0.2, 0), sw("ink"), 0.3, 0.5, 0.0, 24)
			var core := _c(n, 0.5, 0.5, 2.6, Vector3(0, 1.7, 0), sw("neon_cyan", 0.5), 0.1, 0.0, 3.0, 24)
			core.name = "Core"
			for i in 3:
				var ring := _c(n, 0.8, 0.8, 0.08, Vector3(0, 0.9 + i * 0.8, 0), sw("amber"), 0.3, 0.6, 0.0, 24)
				ring.name = "Ring%d" % i
			var l := OmniLight3D.new()
			l.light_color = sw("neon_cyan")
			l.light_energy = 2.0
			l.omni_range = 8.0
			l.position.y = 1.7
			n.add_child(l)
			n.add_to_group("interior_reactor")
			solid = true
		"drone_dock":
			F.box(n, Vector3(1.2, 0.9, 1.2), Vector3(0, 0.45, 0), _m(sw("mist"), 0.4, 0.3))
			_c(n, 0.5, 0.5, 0.02, Vector3(0, 0.91, 0), sw("amber"), 0.4, 0.0, 1.0, 20)
			var dr := Node3D.new()
			dr.name = "Drone"
			dr.position.y = 1.05
			n.add_child(dr)
			_b(dr, Vector3(0.25, 0.08, 0.25), Vector3.ZERO, dark, 0.3)
			for i in 4:
				var a := TAU * i / 4.0 + PI / 4
				_c(dr, 0.1, 0.1, 0.01, Vector3(cos(a) * 0.2, 0.05, sin(a) * 0.2), sw("mist", 0.6), 0.3)
			n.add_to_group("interior_drone")
			solid = true
		"ticket_gate":
			for s in [-1, 1]:
				F.box(n, Vector3(0.25, 1.0, 1.2), Vector3(s * 0.55, 0.5, 0), _m(metal, 0.3, 0.7))
			_b(n, Vector3(0.1, 0.06, 0.1), Vector3(-0.55, 1.03, -0.4), sw("neon_green"), 0.3, 0.0, 2.0)
			var fl := _b(n, Vector3(0.8, 0.5, 0.02), Vector3(0, 0.7, 0), sw("glass", 0.4), 0.05)
			fl.name = "Flap"
			solid = true
		"planter_box":
			var w := float(opts.get("w", 1.6))
			F.box(n, Vector3(w, 0.5, 0.5), Vector3(0, 0.25, 0), _m(sw("wood")))
			for i in int(w / 0.2):
				_s(n, rng.randf_range(0.1, 0.18), Vector3(-w / 2 + 0.12 + i * 0.2, 0.62, rng.randf_range(-0.1, 0.1)), sw("leaf").lerp(sw("grass"), rng.randf()), 0.9, 0.0, 6)
			solid = true
		"chalk_menu":
			for s in [-1, 1]:
				var lg := _b(n, Vector3(0.04, 1.1, 0.04), Vector3(s * 0.25, 0.55, 0.1), sw("wood"))
				lg.rotation.x = 0.18
			var bd := _b(n, Vector3(0.55, 0.75, 0.02), Vector3(0, 0.75, 0), sw("charcoal"), 0.9)
			bd.rotation.x = 0.18
			for i in 5:
				var ln := _b(n, Vector3(rng.randf_range(0.2, 0.42), 0.02, 0.004), Vector3(0, 0.95 - i * 0.1, -0.02 - i * 0.018), [white, sw("yellow"), sw("pink")][i % 3], 0.9)
				ln.rotation.x = 0.18
		# ================================================================ 天花 ====
		"ceiling_fan":
			_c(n, 0.02, 0.02, 0.4, Vector3(0, -0.2, 0), dark)
			_c(n, 0.12, 0.12, 0.1, Vector3(0, -0.42, 0), sw("wood_dark"))
			var bl := Node3D.new()
			bl.name = "Blades"
			bl.position.y = -0.45
			n.add_child(bl)
			for i in 4:
				var b := _b(bl, Vector3(0.12, 0.01, 0.62), Vector3(0, 0, 0.38), sw("wood"))
				var piv := Node3D.new()
				piv.rotation.y = TAU * i / 4.0
				bl.add_child(piv)
				b.reparent(piv, false)
			n.add_to_group("interior_fan")
		"vent":
			_b(n, Vector3(0.6, 0.02, 0.6), Vector3.ZERO, white, 0.5)
			for i in 5:
				_b(n, Vector3(0.5, 0.012, 0.03), Vector3(0, -0.012, -0.2 + i * 0.1), sw("mist"), 0.5)
		_:
			_b(n, Vector3(0.3, 0.3, 0.3), Vector3(0, 0.15, 0), accent)
	return [n, solid]


static func Palette_hex(opts: Dictionary, d: Color) -> Color:
	var s := str(opts.get("color", ""))
	return Color(s) if s.begins_with("#") else d


## 占地（用于碰撞 / 寻路）；未列出的按 0.5 立方
static func footprint(kind: String, opts: Dictionary) -> Vector3:
	match kind:
		"shoe_cabinet": return Vector3(1.0, 0.9, 0.35)
		"toy_box": return Vector3(0.8, 0.45, 0.5)
		"ball_rack": return Vector3(1.2, 0.9, 0.4)
		"shoe_rack": return Vector3(1.2, 1.2, 0.35)
		"magazine_rack": return Vector3(0.9, 1.3, 0.3)
		"file_cabinet": return Vector3(0.5, 1.3, 0.6)
		"parcel_pile": return Vector3(1.2, 0.8, 1.0)
		"pack_table": return Vector3(1.6, 0.9, 0.8)
		"oden": return Vector3(0.7, 0.9, 0.5)
		"speaker": return Vector3(0.45, 0.9, 0.4)
		"server_rack": return Vector3(0.6, 2.0, 0.8)
		"holo_table": return Vector3(1.6, 0.9, 1.6)
		"robot_arm": return Vector3(0.6, 1.2, 0.6)
		"bot_companion": return Vector3(0.6, 1.15, 0.6)
		"bot_industrial": return Vector3(1.0, 1.4, 0.8)
		"bot_medic": return Vector3(0.6, 1.3, 0.6)
		"bot_service": return Vector3(0.7, 0.7, 0.9)
		"bot_tutor": return Vector3(0.6, 0.9, 0.6)
		"bot_rescue": return Vector3(0.7, 0.6, 0.9)
		"exhibit_pedestal": return Vector3(float(opts.get("d", 0.9)), 0.6, float(opts.get("d", 0.9)))
		"grow_rack": return Vector3(float(opts.get("w", 2.4)), 2.2, 0.6)
		"pod_seat": return Vector3(1.1, 1.2, 1.1)
		"aquarium": return Vector3(1.4, 1.5, 0.5)
		"nightstand": return Vector3(0.45, 0.5, 0.4)
		"tea_station": return Vector3(1.2, 0.9, 0.5)
		"wash_basin": return Vector3(0.8, 1.0, 1.1)
		"snack_counter": return Vector3(2.0, 1.0, 0.6)
		"display_case": return Vector3(float(opts.get("w", 1.4)), 1.15, 0.55)
		"fitting_room": return Vector3(1.3, 2.2, 1.2)
		"robot_bench": return Vector3(1.8, 0.9, 0.8)
		"control_desk": return Vector3(float(opts.get("w", 3.0)), 1.0, 0.8)
		"capsule_bed": return Vector3(1.2, 1.1, 2.2)
		"reactor_core": return Vector3(2.8, 3.0, 2.8)
		"drone_dock": return Vector3(1.2, 1.0, 1.2)
		"ticket_gate": return Vector3(1.4, 1.0, 1.2)
		"planter_box": return Vector3(float(opts.get("w", 1.6)), 0.6, 0.5)
		"cake_display": return Vector3(1.0, 0.5, 0.5)
	return Vector3(0.5, 0.5, 0.5)
