extends Node3D
## 程序化风格化角色：头 / 发型 / 躯干 / 手臂 / 腿 / 配饰，颜色来自人设。
## 程序动画：走路摆臂、坐、交谈手势、睡觉、健身等；位置按服务器路径自行插值。

const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const AnimState := preload("res://scripts/world/anim_state.gd")
const AssetLibrary := preload("res://scripts/world/asset_library.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")

# v11：动作状态机 / 实测速度 / 表情 / 骨骼模型
var anim_state := AnimState.new()
var _last_pos := Vector3.INF
var _speed := 0.0
var _mouth: MeshInstance3D
var _brows: Array = []
var _eyes: Array = []
var _blink_t := 2.0
var _expr := "neutral"
var _skel_root: Node3D
var _morph_targets: Array = []   # v82：H5 [{mi, idx, name}] 形态键缓存（smile/angry/sad/blink）
var _blink_seq := -1.0            # v82：H5 骨骼眨眼序列计时（-1=未进行）
var look_at_node: Node3D     # 对话时看向的对象
var _ground_acc := 0.0
var _ground_y := 0.2
var _wall_between := false   # v82：中距离插值时前方是否有墙（由 _ground_acc 节奏的射线更新）
var _void_between := false   # v82：中距离插值直线段中点是否悬空（河面 / 坑洞），悬空视同遇墙瞬移

var id: String = ""
var info: Dictionary = {}
var look: Dictionary = {}

var _root: Node3D           # 整体（缩放身高）
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _name_label: Label3D
var _bubble: Label3D
var _emote: Label3D
var _select_ring: MeshInstance3D
var _shadow: MeshInstance3D
var _pick_area: Area3D
var seat_lift := 0.0                 # v82：坐下 / 躺下时的竖直偏移（由 interior_life 调用 set_seat 设置）
const SEAT_ANIMS := ["sit", "eat", "drink", "read", "type", "raise_hand", "sleep"]   # v82：需要座面 / 床面抬升的动画

var _anim := "idle"
var _phase := 0.0
var _target_pos := Vector3.ZERO
var _heading := 0.0
var _visible_target := true
var _fade := 1.0
var _selected := false
var _bubble_until := 0.0
var _thought_label: Label3D           # v82：💭 想法气泡（§8.2）
var _thought_text := ""               # v82：服务器下发的想法文本（public.thought）
var _thought_alpha := 0.0             # v82：淡入淡出进度
var _thought_acc := randf() * 0.5     # v82：距主人公测距节流
var _player_ref: Node3D = null        # v82：缓存主人公角色节点（group player_avatar）
var _path: Array = []
var _path_t0 := 0.0
var _path_speed := 5.0
var _path_len := 0.0
var _last_path_key := ""
var scale_h := 1.0
var driving_ai := false     # AI 开车：人形缩成驾驶员，由 car_shell 显示车身
var car_shell: Node3D


func setup(a: Dictionary, appearance: Dictionary) -> void:
	id = str(a["id"])
	look = appearance
	name = "A_" + id
	add_to_group("characters")        # v74：画风切换时统一重建模型
	scale_h = float(look.get("height", 1.0))
	if str(a.get("stage", "adult")) == "child":
		scale_h = maxf(0.5, float(look.get("height", 0.6)))
	_build()
	apply(a, true)
	add_to_group("pedestrian")        # v82：车辆让行所有行人（居民 / 背景路人 / 主人公都在此组）


## v82：设置坐 / 躺的竖直偏移（0 = 站立 / 离开座位），由 interior_life 按座面高度传入
func set_seat(lift: float) -> void:
	seat_lift = lift


func _m(c: Color, r := 0.8) -> StandardMaterial3D:
	var x := StandardMaterial3D.new()
	x.albedo_color = c
	x.roughness = r
	return x


func _part(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 10
	c.rings = 3
	return c


func _build() -> void:
	var skin := Palette.hexc(look.get("skin"), ArtStyle.sw("skin_light"))
	var hair := Palette.hexc(look.get("hair"), ArtStyle.sw("cocoa"))
	var top := Palette.hexc(look.get("top"), ArtStyle.sw("steel_blue"))
	var bottom := Palette.hexc(look.get("bottom"), ArtStyle.sw("charcoal"))
	var shoes := Palette.hexc(look.get("shoes"), ArtStyle.sw("ink"))
	var build := str(look.get("build", "normal"))
	var girth: float = {"slim": 0.9, "normal": 1.0, "stout": 1.15}.get(build, 1.0)
	var skin_m := _m(skin, 0.6)
	var top_m := _m(top, 0.85)
	var bottom_m := _m(bottom, 0.85)
	var shoe_m := _m(shoes, 0.5)
	var hair_m := _m(hair, 0.7)

	_root = Node3D.new()
	_root.scale = Vector3.ONE * scale_h
	add_child(_root)

	# 软阴影圆片（核显上比实时阴影便宜，也更干净）
	_shadow = MeshInstance3D.new()
	var sq := QuadMesh.new()
	sq.size = Vector2(1.1, 1.1)
	sq.orientation = PlaneMesh.FACE_Y
	_shadow.mesh = sq
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = _blob_texture()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_color = ArtStyle.sw("black", 0.45)
	_shadow.material_override = sm
	_shadow.position.y = 0.22
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow)

	_hips = Node3D.new()
	_hips.position = Vector3(0, 0.9, 0)
	_root.add_child(_hips)
	# 腿（枢轴在髋部）
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.position = Vector3(0.12 * side * girth, 0, 0)
		_hips.add_child(leg)
		_part(leg, _capsule(0.09 * girth, 0.8), bottom_m, Vector3(0, -0.4, 0))
		var shoe := BoxMesh.new()
		shoe.size = Vector3(0.16, 0.1, 0.28)
		_part(leg, shoe, shoe_m, Vector3(0, -0.82, 0.05))
		if side < 0:
			_leg_l = leg
		else:
			_leg_r = leg
	# v11：骨盆（挂在髋部，盖住腿和躯干之间的关节，任何姿态下都不露缝）
	var pelvis := SphereMesh.new()
	pelvis.radius = 0.2 * girth
	pelvis.height = 0.26
	pelvis.radial_segments = 12
	pelvis.rings = 6
	_part(_hips, pelvis, bottom_m, Vector3(0, 0.02, 0))
	# 躯干
	_torso = Node3D.new()
	_hips.add_child(_torso)
	var torso_mesh := _capsule(0.2 * girth, 0.72)
	_part(_torso, torso_mesh, top_m, Vector3(0, 0.34, 0))
	var belt := CylinderMesh.new()
	belt.top_radius = 0.2 * girth
	belt.bottom_radius = 0.2 * girth
	belt.height = 0.12
	_part(_torso, belt, bottom_m, Vector3(0, 0.05, 0))
	# 手臂（枢轴在肩部）
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.position = Vector3(0.26 * side * girth, 0.62, 0)
		_torso.add_child(arm)
		_part(arm, _capsule(0.065, 0.62), top_m, Vector3(0, -0.27, 0))
		var hand := SphereMesh.new()
		hand.radius = 0.07
		hand.height = 0.14
		_part(arm, hand, skin_m, Vector3(0, -0.6, 0), false)
		if side < 0:
			_arm_l = arm
		else:
			_arm_r = arm
	# 头
	_head = Node3D.new()
	_head.position = Vector3(0, 0.86, 0)
	_torso.add_child(_head)
	var neck := CylinderMesh.new()
	neck.top_radius = 0.06
	neck.bottom_radius = 0.07
	neck.height = 0.12
	_part(_head, neck, skin_m, Vector3(0, -0.06, 0), false)
	var hm := SphereMesh.new()
	hm.radius = 0.2
	hm.height = 0.44
	hm.radial_segments = 16
	hm.rings = 8
	_part(_head, hm, skin_m, Vector3(0, 0.16, 0))
	# 眼睛
	var eye := SphereMesh.new()
	eye.radius = 0.028
	eye.height = 0.056
	var eye_m := _m(ArtStyle.sw("deep_navy"), 0.3)
	for side in [-1, 1]:
		_eyes.append(_part(_head, eye, eye_m, Vector3(0.07 * side, 0.18, 0.18), false))
	# v11：表情（嘴 + 眉毛），随情绪切换
	var mouth := CapsuleMesh.new()
	mouth.radius = 0.014
	mouth.height = 0.07
	_mouth = _part(_head, mouth, _m(ArtStyle.sw("brick"), 0.6), Vector3(0, 0.08, 0.195), false)
	_mouth.rotation.z = PI / 2
	var brow := BoxMesh.new()
	brow.size = Vector3(0.06, 0.012, 0.012)
	for side in [-1, 1]:
		_brows.append(_part(_head, brow, hair_m, Vector3(0.07 * side, 0.24, 0.19), false))
	_build_hair(hair_m)
	_build_accessory(str(look.get("accessory", "none")), top, skin)

	# 选中光环
	_select_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.48
	tm.outer_radius = 0.58
	tm.rings = 24
	tm.ring_segments = 4
	_select_ring.mesh = tm
	_select_ring.material_override = _glow_mat(Palette.ACCENT)
	_select_ring.position.y = 0.25
	_select_ring.visible = false
	_select_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_select_ring)

	# 名字、气泡、情绪
	_name_label = Label3D.new()
	_name_label.font = UITheme.font(700)
	_name_label.font_size = 44
	_name_label.pixel_size = 0.0082
	_name_label.outline_size = 14
	_name_label.outline_modulate = ArtStyle.sw("deep_navy", 0.82)
	_name_label.modulate = ArtStyle.sw("white")
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = true
	_name_label.fixed_size = false
	_name_label.position = Vector3(0, 2.25 * scale_h, 0)
	_name_label.render_priority = 2
	add_child(_name_label)

	_emote = Label3D.new()
	_emote.font_size = 64
	_emote.pixel_size = 0.008
	_emote.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_emote.no_depth_test = true
	_emote.position = Vector3(0.0, 2.6 * scale_h, 0)
	_emote.render_priority = 3
	add_child(_emote)

	_bubble = Label3D.new()
	_bubble.font = UITheme.font(500)
	_bubble.font_size = 40
	_bubble.pixel_size = 0.0075
	_bubble.outline_size = 0
	_bubble.modulate = ArtStyle.sw("night_blue")
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.no_depth_test = true
	_bubble.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_bubble.width = 520
	_bubble.position = Vector3(0, 3.35 * scale_h, 0)
	_bubble.render_priority = 5
	_bubble.visible = false
	add_child(_bubble)
	# 气泡背板：用 Label3D 自带的轮廓不够好看，这里用一个 Sprite3D 圆角白底
	var bg := Sprite3D.new()
	bg.texture = _bubble_texture()
	bg.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bg.no_depth_test = true
	bg.render_priority = 4
	bg.pixel_size = 0.0075
	bg.modulate = ArtStyle.sw("white", 0.95)
	bg.name = "BubbleBG"
	_bubble.add_child(bg)

	# v82：💭 想法气泡（§8.2）——小号、位于说话气泡上方，默认隐藏（靠近主人公才显）
	_thought_label = Label3D.new()
	_thought_label.font = UITheme.font(500)
	_thought_label.font_size = 30
	_thought_label.pixel_size = 0.006
	_thought_label.outline_size = 0
	_thought_label.modulate = ArtStyle.sw("lavender")
	_thought_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_thought_label.no_depth_test = true
	_thought_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_thought_label.width = 380
	_thought_label.position = Vector3(0, 3.9 * scale_h, 0)
	_thought_label.render_priority = 5
	_thought_label.visible = false
	add_child(_thought_label)

	# 点选区域
	_pick_area = Area3D.new()
	_pick_area.collision_layer = 32        # v82：鼠标点选区改到第 32 层（原 2，与车辆层冲突）
	_pick_area.collision_mask = 0
	_pick_area.input_ray_pickable = true
	_pick_area.monitoring = false          # 1.2（P3）：只用于鼠标射线点选，不需要检测重叠（mask 本来就是 0）
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 2.0 * scale_h
	cs.shape = cap
	cs.position.y = 1.0 * scale_h
	_pick_area.add_child(cs)
	_pick_area.set_meta("agent_id", id)
	add_child(_pick_area)
	_try_skeletal()


## 资产清单里登记了角色模型：用骨骼模型替换程序化小人（程序化骨架保留为隐藏的兜底）
func _try_skeletal() -> void:
	var role := str(look.get("model", "default"))
	# v82：主人公走 v82_hero（look 无 model 键→原本 role=="default"，用 group 标识覆盖，§9.2 H4）
	if is_in_group("player_avatar"):
		role = "player"
	# v26：外观映射到模型变体（同一人每次一样）：壮实 → 粗布背心 b/g，戴帽 / 长者 → f，连帽 → e，其余按 id 散列
	var seed_key := id
	var build := str(look.get("build", ""))
	var acc := str(look.get("accessory", ""))
	if build == "stout":
		seed_key = "b" if hash(id) % 2 == 0 else "g"
	elif acc in ["cap", "police_cap"] or str(look.get("hair_style", "")) == "bald":
		seed_key = "f"
	elif acc == "backpack":
		seed_key = "e"
	var got := AssetLibrary.character(role, seed_key)
	if got.is_empty():
		return
	_skel_root = got["node"]
	# v26：挂在 _root 下——继承身高缩放、进出建筑的淡入缩放、开车时隐藏。
	# 管线已把脚底放在模型原点；角色根节点在地面上方 0.2（与程序化小人一致），这里抵消掉
	_root.add_child(_skel_root)
	# 面朝 +Z：KayKit 默认朝 +Z，与 atan2(dir.x, dir.z) 一致
	# v26：按人设上色——KayKit 是单张图集贴图，这里用着色器把图集里的"衣服主色"换成人设的上衣色
	# v74：写实模型（real_*.glb）→ 按材质名 real_skin / real_top… 换成写实着色器（SSS + 边缘光 + 人设颜色）
	if bool(got.get("real", false)):
		_real_skeletal()
	else:
		_tint_skeletal()
	if bool(got.get("tint", false)):
		AssetLibrary.tint_character(_skel_root, look)
	for mi in _skel_root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_hips.visible = false
	_skel = _skel_root.find_children("*", "Skeleton3D", true, false).front() if not _skel_root.find_children("*", "Skeleton3D", true, false).is_empty() else null
	# 1.2（P3 S3）：KayKit 模型自带的 PhysicalBoneSimulator3D 游戏里从不用（没有布娃娃），
	# 但作为 SkeletonModifier3D 会让每具骨架每帧多跑一遍修改器；124 个居民就是 124 份。删掉。
	for sim3d in _skel_root.find_children("*", "PhysicalBoneSimulator3D", true, false):
		sim3d.get_parent().remove_child(sim3d)
		sim3d.queue_free()
	var aps := _skel_root.find_children("*", "AnimationPlayer", true, false)
	if not aps.is_empty():
		anim_state.attach_skeletal(aps[0], got.get("anims", {}))
	# 已在手上的物品转挂到骨骼手槽
	if held_kind != "":
		var k := held_kind
		held_kind = ""
		hold(k)
	_collect_morphs()   # v82：H5 收集骨骼网格上的 smile/angry/sad/blink 形态键（找不到则为空，后续自动跳过）


var _skel: Skeleton3D
var _hand_slot: BoneAttachment3D
static var _tint_cache: Dictionary = {}


func _tint_skeletal() -> void:
	var top := Palette.hexc(look.get("top"), ArtStyle.sw("steel_blue"))
	var hair := Palette.hexc(look.get("hair"), ArtStyle.sw("cocoa"))
	for c in _skel_root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if not (src is BaseMaterial3D) or (src as BaseMaterial3D).albedo_texture == null:
				continue
			var key := "%s|%s|%s" % [str((src as BaseMaterial3D).albedo_texture.get_rid()), top.to_html(), hair.to_html()]
			var m: ShaderMaterial = _tint_cache.get(key)
			if m == null:
				m = ShaderMaterial.new()
				m.shader = preload("res://shaders/char_tint.gdshader")
				m.set_shader_parameter("albedo_tex", (src as BaseMaterial3D).albedo_texture)
				m.set_shader_parameter("top_color", top)
				m.set_shader_parameter("hair_color", hair)
				_tint_cache[key] = m
			mi.set_surface_override_material(i, m)


## v74：写实材质。人设颜色写实化：降饱和、压亮度（真实布料很少是高饱和纯色）
const _REAL_PART := {"real_skin": 0, "real_top": 1, "real_bottom": 2, "real_coat": 3, "real_shoes": 4, "real_hair": 5, "real_eye": 6}
static var _real_cache: Dictionary = {}


func _real_skeletal() -> void:
	var skin := Palette.hexc(look.get("skin"), ArtStyle.sw("skin_light"))
	var top := Palette.hexc(look.get("top"), ArtStyle.sw("steel_blue"))
	var hair := Palette.hexc(look.get("hair"), ArtStyle.sw("cocoa"))
	var bottom := Palette.hexc(look.get("bottom"), top.darkened(0.55))
	# v75：不再大幅压暗（之前 ×0.7 + 加深 → 深色衣服直接变黑）；只轻度降饱和、设亮度下限
	var cols := {0: skin, 1: _realize(top), 2: _realize(bottom), 3: _realize(top.darkened(0.15)), 4: Color(0.22, 0.2, 0.19), 5: _realize(hair), 6: Color(0.1, 0.08, 0.07)}
	var rough := {0: 0.6, 1: 0.86, 2: 0.88, 3: 0.75, 4: 0.45, 5: 0.5, 6: 0.08}
	var fwd := RenderingServer.get_current_rendering_method() == "forward_plus" and Settings.quality >= 2
	for c in _skel_root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var nm := String(src.resource_name).get_slice(".", 0) if src else ""
			if not _REAL_PART.has(nm):
				continue
			var part: int = _REAL_PART[nm]
			var col: Color = cols[part]
			var key := "%d|%s|%s" % [part, col.to_html(), fwd]
			var m: ShaderMaterial = _real_cache.get(key)
			if m == null:
				m = ShaderMaterial.new()
				m.shader = preload("res://shaders/char_real.gdshader")
				m.set_shader_parameter("part", part)
				m.set_shader_parameter("base_color", col)
				m.set_shader_parameter("roughness_base", rough[part])
				m.set_shader_parameter("detail_scale", 140.0 if part == 0 else 70.0)
				m.set_shader_parameter("rim_strength", 0.22 if part == 0 else 0.15)
				m.set_shader_parameter("stylized", 1)
				m.set_shader_parameter("sss_strength", 0.15 if (part == 0 and fwd) else 0.0)
				_real_cache[key] = m
			mi.set_surface_override_material(i, m)


static func _realize(c: Color) -> Color:
	# 轻度降饱和（成熟感），亮度保底 0.28（深色衣服在暗部也看得出布料）
	return Color.from_hsv(c.h, c.s * 0.75, clampf(c.v * 0.95, 0.28, 0.92))


## v74：画风切换后重建骨骼模型（程序化兜底骨架保留）
func rebuild_model() -> void:
	if _skel_root and is_instance_valid(_skel_root):
		_skel_root.queue_free()
	_skel_root = null
	_skel = null
	_hand_slot = null
	anim_state.anim_player = null
	_hips.visible = true
	var k := held_kind
	if k != "":
		hold("")
	_try_skeletal()
	if k != "":
		hold(k)


## v26：骨骼模型的右手挂点（handslot.r），没有则返回 null
func _hand_anchor() -> Node3D:
	if _skel == null:
		return null
	if _hand_slot and is_instance_valid(_hand_slot):
		return _hand_slot
	var bi := _skel.find_bone("handslot.r")
	if bi < 0:
		bi = _skel.find_bone("hand.r")
	if bi < 0:
		return null
	_hand_slot = BoneAttachment3D.new()
	_hand_slot.bone_name = _skel.get_bone_name(bi)
	_skel.add_child(_hand_slot)
	return _hand_slot


## 表情：happy / neutral / sad / surprised / angry
func set_expression(e: String) -> void:
	if e == _expr or _mouth == null:
		return
	_expr = e
	match e:
		"happy":
			_mouth.scale = Vector3(1, 1.3, 1)
			_mouth.position.y = 0.085
			for i in _brows.size():
				_brows[i].rotation.z = 0.0
				_brows[i].position.y = 0.25
		"sad":
			_mouth.scale = Vector3(1, 0.8, 1)
			_mouth.position.y = 0.07
			for i in _brows.size():
				_brows[i].rotation.z = 0.35 * (-1 if i == 0 else 1)
				_brows[i].position.y = 0.235
		"surprised":
			_mouth.scale = Vector3(2.2, 0.6, 2.2)
			_mouth.position.y = 0.075
			for b in _brows:
				b.rotation.z = 0.0
				b.position.y = 0.265
		"angry":
			_mouth.scale = Vector3(1, 0.9, 1)
			_mouth.position.y = 0.075
			for i in _brows.size():
				_brows[i].rotation.z = -0.4 * (-1 if i == 0 else 1)
				_brows[i].position.y = 0.23
		_:
			_mouth.scale = Vector3.ONE
			_mouth.position.y = 0.08
			for b in _brows:
				b.rotation.z = 0.0
				b.position.y = 0.24
	_apply_expression_morphs(e)   # v82：H5 同步骨骼表情形态键（无形态键则跳过）


## v82：H5 收集骨骼网格上的形态键（glTF morph target，Godot 4.3+ Mesh.find_morph_by_name）
func _collect_morphs() -> void:
	_morph_targets.clear()
	if _skel_root == null:
		return
	for c in _skel_root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		# v82：morph 查询 API 在 Mesh/ArrayMesh 静态分析下不稳，改 has_method+call 动态查（无形态键则跳过，与 H5 兼容策略一致）
		var am := mi.mesh as ArrayMesh
		if am == null or not am.has_method("find_morph_by_name"):
			continue
		for nm in ["blink", "smile", "angry", "sad"]:
			var idx: int = int(am.call("find_morph_by_name", nm))
			if idx >= 0:
				_morph_targets.append({"mi": mi, "idx": idx, "name": nm})


## v82：H5 设某形态键权重（所有同名一起设）；无则什么也不做
func _set_morph(nm: String, w: float) -> void:
	for t in _morph_targets:
		if str(t["name"]) == nm:
			(t["mi"] as MeshInstance3D).set_morph(int(t["idx"]), w)


## v82：H5 按表情设 smile/angry/sad（找不到形态键就跳过；程序化嘴逻辑保留）
func _apply_expression_morphs(e: String) -> void:
	if _morph_targets.is_empty():
		return
	_set_morph("smile", 1.0 if e == "happy" else 0.0)
	_set_morph("sad", 1.0 if e == "sad" else 0.0)
	_set_morph("angry", 1.0 if e == "angry" else 0.0)


static func expression_for(emotion: String, valence: float) -> String:
	if emotion in ["惊讶", "震惊"]:
		return "surprised"
	if emotion in ["生气", "愤怒", "烦躁"]:
		return "angry"
	if valence > 0.3 or emotion in ["开心", "幸福", "兴奋", "满足"]:
		return "happy"
	if valence < -0.3 or emotion in ["难过", "焦虑", "失落", "疲惫"]:
		return "sad"
	return "neutral"


func _build_hair(hair_m: Material) -> void:
	var style := str(look.get("hair_style", "short"))
	var cap := SphereMesh.new()
	cap.radius = 0.215
	cap.height = 0.3
	cap.is_hemisphere = true
	match style:
		"bald":
			pass
		"long":
			_part(_head, cap, hair_m, Vector3(0, 0.2, -0.01))
			var back := BoxMesh.new()
			back.size = Vector3(0.38, 0.46, 0.14)
			_part(_head, back, hair_m, Vector3(0, 0.04, -0.14))
		"ponytail":
			_part(_head, cap, hair_m, Vector3(0, 0.2, -0.01))
			var tail := _capsule(0.07, 0.36)
			var t := _part(_head, tail, hair_m, Vector3(0, 0.12, -0.26))
			t.rotation.x = 0.5
		"bun":
			_part(_head, cap, hair_m, Vector3(0, 0.2, -0.01))
			var bun := SphereMesh.new()
			bun.radius = 0.1
			bun.height = 0.2
			_part(_head, bun, hair_m, Vector3(0, 0.36, -0.12))
		"cap":
			_part(_head, cap, hair_m, Vector3(0, 0.19, 0))
		_:
			_part(_head, cap, hair_m, Vector3(0, 0.21, -0.01))


func _build_accessory(acc: String, top: Color, skin: Color) -> void:
	match acc:
		"glasses":
			var g := BoxMesh.new()
			g.size = Vector3(0.26, 0.05, 0.02)
			_part(_head, g, _m(ArtStyle.sw("ink"), 0.3), Vector3(0, 0.19, 0.2), false)
		"cap", "police_cap":
			var c := CylinderMesh.new()
			c.top_radius = 0.2
			c.bottom_radius = 0.22
			c.height = 0.12
			var col := ArtStyle.sw("night_blue") if acc == "police_cap" else top.lightened(0.2)
			_part(_head, c, _m(col), Vector3(0, 0.36, 0))
			var brim := BoxMesh.new()
			brim.size = Vector3(0.3, 0.03, 0.18)
			_part(_head, brim, _m(col.darkened(0.2)), Vector3(0, 0.31, 0.2), false)
		"tie":
			var t := BoxMesh.new()
			t.size = Vector3(0.07, 0.38, 0.02)
			_part(_torso, t, _m(ArtStyle.sw("red")), Vector3(0, 0.45, 0.2), false)
		"apron":
			var a := BoxMesh.new()
			a.size = Vector3(0.36, 0.56, 0.03)
			_part(_torso, a, _m(ArtStyle.sw("offwhite")), Vector3(0, 0.25, 0.19), false)
		"backpack":
			var b := BoxMesh.new()
			b.size = Vector3(0.34, 0.42, 0.18)
			_part(_torso, b, _m(top.darkened(0.35)), Vector3(0, 0.42, -0.25))
		"camera":
			var c := BoxMesh.new()
			c.size = Vector3(0.16, 0.1, 0.08)
			_part(_torso, c, _m(ArtStyle.sw("ink"), 0.3), Vector3(0.05, 0.4, 0.22), false)


func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 2.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


static var _blob_tex: Texture2D
static var _bubble_tex: Texture2D


static func _blob_texture() -> Texture2D:
	if _blob_tex:
		return _blob_tex
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var d := Vector2(x - s / 2.0, y - s / 2.0).length() / (s / 2.0)
			img.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - d, 0, 1), 1.5)))
	_blob_tex = ImageTexture.create_from_image(img)
	return _blob_tex


static func _bubble_texture() -> Texture2D:
	if _bubble_tex:
		return _bubble_tex
	# 圆角气泡 + 柔和投影 + 细描边 + 顶部高光 + 圆润尾巴
	var w := 560
	var h := 120
	var pad := 10
	var tail := 26
	var r := 46.0
	var img := Image.create(w + pad * 2, h + tail + pad * 2, false, Image.FORMAT_RGBA8)
	img.fill(ArtStyle.sw("black", 0))
	var ox := pad
	var oy := pad
	for y in img.get_height():
		for x in img.get_width():
			var lx := x - ox
			var ly := y - oy
			# 主体距离场
			var cx := clampf(lx, r, w - r)
			var cy := clampf(ly, r, h - r)
			var d := Vector2(lx - cx, ly - cy).length() - r
			# 尾巴（三角）
			var tx := absf(lx - w / 2.0)
			var ty := ly - h
			var in_tail := ty >= -2 and ty < tail and tx < (tail - ty) * 0.75
			var body_a := clampf(0.5 - d, 0, 1)
			if in_tail:
				body_a = maxf(body_a, 1.0)
			# 阴影（向下偏移）
			var sy := ly - 5
			var scy := clampf(sy, r, h - r)
			var sd := Vector2(lx - cx, sy - scy).length() - r
			var shadow_a := clampf(1.0 - (sd + 2) / 9.0, 0, 1) * 0.28
			if body_a <= 0.0:
				if shadow_a > 0:
					img.set_pixel(x, y, Color(0.05, 0.08, 0.12, shadow_a))
				continue
			var col := ArtStyle.sw("white")
			# 描边（内侧 3px 略带冷色）
			if d > -3.0 and not in_tail:
				col = ArtStyle.sw("fog_blue")
			# 顶部高光 / 底部轻微渐暗
			var gy := clampf(ly / float(h), 0, 1)
			col = col.lerp(ArtStyle.sw("white"), gy * 0.6)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, body_a))
	_bubble_tex = ImageTexture.create_from_image(img)
	return _bubble_tex


# ------------------------------------------------------------ 状态 ----
func apply(a: Dictionary, snap := false) -> void:
	info = a
	_name_label.text = str(a.get("name", ""))
	var p: Array = a.get("pos", [0, 0])
	_target_pos = Vector3(float(p[0]), 0.2, float(p[1]))
	_heading = float(a.get("heading", 0.0))
	if not local_control:
		_anim = str(a.get("anim", "idle"))
	# 开车中的 AI：隐藏人形（车辆由 vehicles 层显示）
	if str(a.get("mode", "walk")) == "drive" and not local_control:
		_anim = "sit"
	_visible_target = bool(a.get("visible", true)) and bool(a.get("alive", true))
	var path = a.get("path")
	if local_control:
		path = null
	if path is Array and path.size() >= 2:
		var key := "%s|%s" % [str(a.get("path_t0")), str(path.size())]
		if key != _last_path_key:
			_last_path_key = key
			_path = path
			_path_t0 = float(a.get("path_t0", 0.0))
			_path_speed = float(a.get("speed", 5.0))
			_path_len = 0.0
			for i in range(path.size() - 1):
				_path_len += Vector2(float(path[i][0]), float(path[i][1])).distance_to(Vector2(float(path[i + 1][0]), float(path[i + 1][1])))
		_anim = "walk"
		_visible_target = true
		driving_ai = str(a.get("mode", "walk")) == "drive"
	else:
		_path = []
		_last_path_key = ""
		driving_ai = false
	# 情绪图标
	var emo := str(a.get("emotion", ""))
	set_expression(expression_for(emo, float(a.get("valence", 0))))
	_emote.text = Palette.emotion_icon(emo) if absf(float(a.get("valence", 0))) > 0.35 or emo in ["生气", "愤怒", "兴奋", "幸福", "难过"] else ""
	# 1.2：主角自己头顶不显示心情表情（试玩截图：镜头在身后时像一个大笑脸飘在路中间；左下心情条已经显示）
	if is_in_group("player_avatar") or str(a.get("id", "")) == State.player_id:
		_emote.text = ""
	# 气泡
	var b = a.get("bubble")
	if b is Dictionary and str(b.get("text", "")) != "":
		var txt := str(b["text"])
		var kind := str(b.get("kind", "say"))
		if kind == "think":
			txt = "💭 " + txt
		elif kind == "sleep":
			txt = "💤"
		_set_bubble(txt, float(b.get("until", 0.0)), kind)
	else:
		_bubble.visible = false
	# v82：记录想法文本（💭 显隐由 tick 按距主人公距离决定，§8.2）
	_thought_text = str(a.get("thought", ""))
	if snap:
		position = _target_pos
		rotation.y = _heading
		_fade = 1.0 if _visible_target else 0.0
		visible = _fade > 0.01


func _set_bubble(text: String, until: float, kind: String) -> void:
	# v79：头顶气泡只放短句（完整内容在对话面板里）：去换行 / 多余空白，按句号截在 40 字内
	text = text.replace("\n", " ").strip_edges()
	while text.contains("  "):
		text = text.replace("  ", " ")
	if text.length() > 40:
		var cut := -1
		for p in ["。", "！", "？", "!", "?", "…"]:
			cut = maxi(cut, text.rfind(p, 40))
		text = text.substr(0, cut + 1) if cut >= 12 else text.substr(0, 38) + "…"
	_bubble.text = text
	_bubble_until = until
	_bubble.visible = true
	_bubble.modulate = ArtStyle.sw("night_blue") if kind == "say" else ArtStyle.sw("roof_slate")
	var bg: Sprite3D = _bubble.get_node("BubbleBG")
	# 按文本长度调节背板大小
	var chars := minf(text.length(), 13.0)
	var lines := ceilf(text.length() / 13.0)
	bg.scale = Vector3(maxf(0.35, chars / 13.0) * 1.05, maxf(0.8, lines * 0.62), 1)
	bg.position = Vector3(0, -0.08 * (lines - 1) * 0, -0.001)
	bg.modulate = ArtStyle.sw("white", 0.96) if kind == "say" else ArtStyle.sw("mist", 0.85)


func set_selected(on: bool) -> void:
	_selected = on
	_select_ring.visible = on


func set_show_name(on: bool) -> void:
	_name_label.visible = on


## 1.2：室内镜头离人只有 2~4 米，户外尺寸的名字（44 号字、0.0082 m/px）会糊满半个屏幕（试玩截图：咖啡馆里
## 「吴迪」「周雨」两个大字压在画面上）。室内改成固定屏幕大小的小字。
func use_indoor_label() -> void:
	_name_label.fixed_size = true
	_name_label.pixel_size = 0.0012
	_name_label.font_size = 30
	_name_label.outline_size = 8
	_emote.fixed_size = true
	_emote.pixel_size = 0.0012
	_emote.font_size = 40
	# 对话气泡（字 + 背板）整体缩小、放低（试玩截图：咖啡馆里一句「哈哈哈，真的假……」横跨半个屏幕）
	set_meta("indoor_lbl", true)
	_bubble.scale = Vector3.ONE * 0.38
	_bubble.position.y = 2.35 * scale_h



func head_position() -> Vector3:
	return global_position + Vector3(0, 1.8 * scale_h, 0)


# ------------------------------------------------------------ 每帧 ----
## 本地控制（主人公）时：不插值位置，只播动画
var local_control := false


## v24：手持物（室内生活：托盘 / 杯子 / 购物篮 / 书 / 文件夹 / 抹布 / 包裹）。传空字符串放下。
var _held: Node3D
var held_kind := ""


func hold(kind: String) -> void:
	if kind == held_kind:
		return
	held_kind = kind
	if _held and is_instance_valid(_held):
		_held.queue_free()
	_held = null
	var anchor := _hand_anchor()
	if kind == "" or (_arm_r == null and anchor == null):
		return
	var n := Node3D.new()
	n.name = "Held"
	var col: Color = {"tray": ArtStyle.sw("cocoa"), "cup": ArtStyle.sw("offwhite"), "basket": ArtStyle.sw("red"), "book": ArtStyle.sw("blue"),
		"folder": ArtStyle.sw("amber"), "rag": ArtStyle.sw("lamp_cool"), "parcel": ArtStyle.sw("sand"), "phone": ArtStyle.sw("graphite"),
		"bag": ArtStyle.sw("paper"), "plate": ArtStyle.sw("offwhite"), "chart": ArtStyle.sw("white"), "toy": ArtStyle.sw("yellow")}.get(kind, ArtStyle.sw("gray"))
	var size: Vector3 = {"tray": Vector3(0.45, 0.03, 0.32), "cup": Vector3(0.08, 0.11, 0.08), "basket": Vector3(0.36, 0.2, 0.26), "book": Vector3(0.16, 0.22, 0.04),
		"folder": Vector3(0.24, 0.3, 0.02), "rag": Vector3(0.18, 0.02, 0.14), "parcel": Vector3(0.36, 0.26, 0.3), "phone": Vector3(0.07, 0.14, 0.01),
		"bag": Vector3(0.28, 0.32, 0.12), "plate": Vector3(0.24, 0.02, 0.24), "chart": Vector3(0.22, 0.3, 0.01), "toy": Vector3(0.14, 0.14, 0.14)}.get(kind, Vector3(0.1, 0.1, 0.1))
	var b := BoxMesh.new()
	b.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = _m(col)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	if kind == "tray":
		# 托盘上放一杯一碟
		for i in 2:
			var c := CylinderMesh.new()
			c.top_radius = 0.06 if i == 0 else 0.1
			c.bottom_radius = 0.05 if i == 0 else 0.08
			c.height = 0.1 if i == 0 else 0.03
			var ci := MeshInstance3D.new()
			ci.mesh = c
			ci.material_override = _m(ArtStyle.sw("offwhite") if i == 0 else ArtStyle.sw("orange"))
			ci.position = Vector3(0.1 if i == 0 else -0.1, 0.06, 0)
			n.add_child(ci)
	# 端着的（托盘 / 盘子 / 篮子 / 包裹）在胸前；拿着的在手里
	if anchor != null:
		# 骨骼手槽：模型整体缩放约 0.78，这里反向补偿让物品保持真实尺寸
		var sk := _skel.global_basis.get_scale().x if _skel.is_inside_tree() else 0.78 * scale_h
		var inv := scale_h / maxf(0.05, sk)
		n.scale = Vector3.ONE * inv
		n.position = Vector3(0, 0.05, 0.25) if kind in ["tray", "plate", "parcel"] else Vector3.ZERO
		anchor.add_child(n)
	else:
		if kind in ["tray", "plate", "parcel"]:
			n.position = Vector3(0, -0.52, 0.28)
		else:
			n.position = Vector3(0, -0.62, 0.06)
		_arm_r.add_child(n)
	_held = n


func set_local_anim(anim: String) -> void:
	local_control = true
	_anim = anim
	_visible_target = true


var _lod_t := randf() * 0.25        # 错开测距帧
var _lod_far := false
var _skip_n := randi() % 4          # v-perf（G2）：远处的人降频更新，错开到不同帧
var _skip_acc := 0.0


## v-perf（G2）：每帧 GDScript 动画 / 插值按镜头距离降频：<40m 每帧，40~80m 隔帧，>80m 每 4 帧。
## delta 累积起来一次补上（走路相位、插值、淡入不丢时间）。被选中的人、主人公不降频。
## 返回 <0 表示这一帧跳过，否则返回累积的 delta。
func _throttle(delta: float, cd: float) -> float:
	var every := 1 if (cd < 40.0 or _selected or is_in_group("player_avatar")) else (2 if cd < 80.0 else 4)
	_skip_acc += delta
	_skip_n += 1
	if _skip_n < every:
		return -1.0
	_skip_n = 0
	var d := _skip_acc
	_skip_acc = 0.0
	return d


func _process(delta: float) -> void:
	if local_control:
		_fade = 1.0
		# v77：本地控制的角色（背景人群 / 艺人 / 摊主 / 主人公）原先每帧满速动画，没有距离 LOD。
		# 每 0.25 秒测一次镜头距离：>120m 隐藏，否则交给 anim_state.lod_tick 降频（25/60/140m 三档）
		_lod_t -= delta
		if _lod_t <= 0.0 and is_inside_tree():
			_lod_t = 0.25
			var cam := get_viewport().get_camera_3d()
			var cd := cam.global_position.distance_to(global_position) if cam else 0.0
			_lod_far = cd > 120.0 and not is_in_group("player_avatar")
			_root.visible = not _lod_far
			_emote.visible = cd < 110.0
			set_meta("cam_d", cd)
		if _lod_far:
			return
		var dt := _throttle(delta, float(get_meta("cam_d", 0.0)))
		if dt < 0.0:
			return
		anim_state.lod_tick(dt, float(get_meta("cam_d", 0.0)))
		_animate(dt, State.game_t)
		var show_bubble := State.game_t <= _bubble_until + 1.0
		_bubble.visible = _bubble.text != "" and show_bubble


func tick(delta: float, game_t: float, cam_pos: Vector3) -> void:
	if local_control:
		return
	var dt := _throttle(delta, cam_pos.distance_to(global_position))
	if dt < 0.0:
		return
	delta = dt
	# 路径插值
	if not _path.is_empty():
		var s := (game_t - _path_t0) * _path_speed
		var pr := _point_on_path(s)
		_target_pos = Vector3(pr.x, 0.2, pr.y)
		_heading = pr.z
		if s >= _path_len:
			_anim = "idle"
	var to := _target_pos - position
	var dist := to.length()
	if dist > 30.0:
		position = _target_pos
	elif dist > 5.0 and (_wall_between or _void_between):
		position = _target_pos      # v82：中距离（5~30m）遇墙 → 瞬移，避免看见人从墙里走出来
	else:
		position = position.lerp(_target_pos, clampf(delta * 10.0, 0.0, 1.0))
	# v14.2：贴地——服务器只给水平坐标，这里向下探测真实地面高度（河堤 / 台阶 / 山丘），避免陷进地面
	_ground_acc -= delta
	if _ground_acc <= 0.0 and is_inside_tree():
		_ground_acc = 0.25
		# 从腰部高度向下探测：不会打到屋顶 / 雨棚（只接受比当前脚下高不超过 1.2 米的地面）
		var from := Vector3(global_position.x, maxf(global_position.y, 0.2) + 1.2, global_position.z)
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -14.0, 0), 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			_ground_y = float((hit["position"] as Vector3).y)
		# v82 实机修：探测不到地面（直线插值掠过河面 / 坑洞）时保持上一地面高度，
		#   不再回退 0.2——旧写法会让小人一路沉进河里
		# v82：中距离（5~30m）水平射线（mask 1，高 1 米）探测前方有无墙；有墙标记给上方插值做瞬移
		var dw := _target_pos - position
		var hd := Vector2(dw.x, dw.z).length()
		if hd > 5.0 and hd <= 30.0:
			var wq := PhysicsRayQueryParameters3D.create(Vector3(position.x, 1.0, position.z), Vector3(_target_pos.x, 1.0, _target_pos.z), 1)
			_wall_between = not get_world_3d().direct_space_state.intersect_ray(wq).is_empty()
			# v82 实机修：直线段中点向下探地，中点无地（过河 / 过坑）视同遇墙 → 瞬移，不让小人走过去沉下去
			var mid := (position + _target_pos) * 0.5
			mid.y = 1.5
			var mq := PhysicsRayQueryParameters3D.create(mid, Vector3(mid.x, -6.0, mid.z), 1)
			_void_between = get_world_3d().direct_space_state.intersect_ray(mq).is_empty()
		else:
			_wall_between = false
			_void_between = false
	position.y = lerpf(position.y, maxf(_ground_y, 0.2), clampf(delta * 12.0, 0.0, 1.0))
	rotation.y = lerp_angle(rotation.y, _heading, clampf(delta * 8.0, 0.0, 1.0))
	# 淡入淡出（进出建筑）
	_fade = move_toward(_fade, 1.0 if _visible_target else 0.0, delta * 2.5)
	visible = _fade > 0.01
	if not visible:
		return
	# AI 开车：显示一个车壳
	if driving_ai and car_shell == null:
		var car := State.car_of(id)
		if not car.is_empty():
			car_shell = preload("res://scripts/vehicle/car_mesh.gd").build(car, State.vehicle_models.get(str(car.get("model")), {}))
			add_child(car_shell)
	if car_shell != null:
		car_shell.visible = driving_ai
		_root.visible = not driving_ai
	else:
		_root.visible = true
	_root.scale = Vector3.ONE * scale_h * (0.6 + 0.4 * _fade)
	# 距离裁剪文字
	var cd := cam_pos.distance_to(global_position)
	_name_label.modulate.a = clampf(1.6 - cd / 120.0, 0.0, 1.0) * _fade
	var show_bubble := cd < 140.0 and game_t <= _bubble_until + 1.0
	_bubble.visible = _bubble.text != "" and show_bubble
	# 1.2：镜头离得近时气泡 / 想法按距离缩小（试玩截图：和苏晴对话时一句「你好？我是苏晴……」占满半个屏幕）
	if not has_meta("indoor_lbl"):
		var k := clampf(cd / 16.0, 0.32, 1.0)
		_bubble.scale = Vector3.ONE * k
		_thought_label.scale = Vector3.ONE * k
	_emote.visible = cd < 110.0
	# v82：💭 想法——主人公靠近（<8m）且 thought 非空才淡入（2 秒），离开淡出（§8.2）
	_thought_acc -= delta
	if _thought_acc <= 0.0 and is_inside_tree():
		_thought_acc = 0.5
		if _player_ref == null or not is_instance_valid(_player_ref):
			_player_ref = get_tree().get_first_node_in_group("player_avatar")
	var near_player := false
	if _player_ref != null and is_instance_valid(_player_ref):
		var pp := _player_ref.global_position
		near_player = Vector2(global_position.x - pp.x, global_position.z - pp.z).length() < 8.0
	_thought_alpha = move_toward(_thought_alpha, 1.0 if (near_player and _thought_text != "" and cd < 60.0) else 0.0, delta * 0.5)
	_thought_label.visible = _thought_alpha > 0.02
	if _thought_label.visible:
		var tb := ArtStyle.sw("lavender")
		_thought_label.modulate = Color(tb, _thought_alpha * _fade)
		_thought_label.text = "💭 " + _thought_text
	anim_state.lod_tick(delta, cd)
	_animate(delta, game_t)


func _point_on_path(s: float) -> Vector3:
	var p := _path
	for i in range(p.size() - 1):
		var a := Vector2(float(p[i][0]), float(p[i][1]))
		var b := Vector2(float(p[i + 1][0]), float(p[i + 1][1]))
		var seg := a.distance_to(b)
		if s <= seg or i == p.size() - 2:
			var k := 0.0 if seg < 0.0001 else clampf(s / seg, 0.0, 1.0)
			var q := a.lerp(b, k)
			return Vector3(q.x, q.y, atan2(b.x - a.x, b.y - a.y))
		s -= seg
	var last: Array = p[p.size() - 1]
	return Vector3(float(last[0]), float(last[1]), _heading)


func _animate(delta: float, game_t: float) -> void:
	# v11：实测水平速度，驱动步态
	var gp := global_position
	if _last_pos != Vector3.INF and delta > 0.0:
		var v := Vector2(gp.x - _last_pos.x, gp.z - _last_pos.z).length() / delta
		_speed = lerpf(_speed, minf(v, 20.0), clampf(delta * 8.0, 0, 1))
	_last_pos = gp
	var anim := _anim
	anim_state.set_anim(anim)
	var moving := anim in ["walk", "stroll", "jog", "film", "carry_tray"]
	var gait_speed := _speed if _speed > 0.4 else (3.6 if anim in ["walk", "stroll"] else (6.8 if anim == "jog" else 0.0))
	var speed := anim_state.gait_rate(gait_speed) if moving else 1.0
	var amp_k := anim_state.gait_amp(gait_speed) if moving else 1.0
	# 眨眼
	_blink_t -= delta
	if _blink_t <= 0.0:
		_blink_t = randf_range(2.2, 5.0)
		_blink_seq = 0.0
		for e in _eyes:
			e.scale.y = 0.15
	elif _blink_t < 4.9 and not _eyes.is_empty() and _eyes[0].scale.y < 1.0:
		for e in _eyes:
			e.scale.y = minf(1.0, e.scale.y + delta * 12.0)
	# v82：H5 骨骼形态键眨眼（0→1→0 约 0.12 秒）；无形态键自动跳过
	if _blink_seq >= 0.0:
		_blink_seq += delta
		var bw: float = (1.0 - absf(_blink_seq - 0.06) / 0.06) if _blink_seq <= 0.12 else 0.0
		if _blink_seq > 0.12:
			_blink_seq = -1.0
			bw = 0.0
		if not _morph_targets.is_empty():
			_set_morph("blink", clampf(bw, 0.0, 1.0))
	if anim_state.has_skeletal():
		anim_state.set_skeletal_speed(gait_speed)
		return
	_phase += delta * (7.0 if anim in ["walk", "stroll"] else 11.0 if anim == "jog" else 2.0) * speed
	var sw := sin(_phase)
	var arm_l := 0.0
	var arm_r := 0.0
	var leg_l := 0.0
	var leg_r := 0.0
	var hip_y := 0.9
	var torso_x := 0.0
	var root_rot_x := 0.0
	var head_y := 0.0
	match anim:
		"walk", "stroll", "film":
			var amp := 0.55 if anim == "walk" else 0.35
			arm_l = sw * amp
			arm_r = -sw * amp
			leg_l = -sw * amp * 1.1
			leg_r = sw * amp * 1.1
			hip_y = 0.9 + absf(cos(_phase)) * 0.04
			if anim == "film":
				arm_r = -1.3
		"jog":
			arm_l = sw * 0.9 - 0.4
			arm_r = -sw * 0.9 - 0.4
			leg_l = -sw * 0.9
			leg_r = sw * 0.9
			hip_y = 0.92 + absf(cos(_phase)) * 0.08
			torso_x = 0.15
		"sit", "eat", "drink", "read":
			leg_l = -1.45
			leg_r = -1.45
			hip_y = 0.5
			arm_l = -0.5
			arm_r = -0.5 + (sin(_phase * 1.3) * 0.3 if anim in ["eat", "drink"] else 0.0)
			if anim == "read":
				arm_l = -0.9
				arm_r = -0.9
				head_y = 0.0
		"talk":
			arm_r = -0.4 + sin(_phase * 2.2) * 0.35
			arm_l = -0.15 + sin(_phase * 1.7 + 1.0) * 0.12
			head_y = sin(_phase * 1.1) * 0.12
		"work", "cook":
			arm_l = -0.8 + sin(_phase * 3.0) * 0.15
			arm_r = -0.8 + cos(_phase * 3.0) * 0.15
		"workout":
			arm_l = -2.6 + sin(_phase * 3.0) * 0.6
			arm_r = -2.6 + sin(_phase * 3.0) * 0.6
			hip_y = 0.9 + sin(_phase * 3.0) * 0.05
		"cheer":
			arm_l = -2.8 + sin(_phase * 4.0) * 0.3
			arm_r = -2.8 + cos(_phase * 4.0) * 0.3
			hip_y = 0.9 + absf(sin(_phase * 4.0)) * 0.08
		"sleep":
			root_rot_x = -1.45
			hip_y = 0.35
		"ride":
			# 骑车：半坐姿，双手扶把，腿交替蹬
			leg_l = -1.0 + sin(_phase * 1.4) * 0.45
			leg_r = -1.0 - sin(_phase * 1.4) * 0.45
			hip_y = 0.95
			arm_l = -1.1
			arm_r = -1.1
			torso_x = 0.25
		"fish":
			leg_l = -1.45
			leg_r = -1.45
			hip_y = 0.5
			arm_l = -1.0
			arm_r = -1.0 + sin(_phase * 0.6) * 0.08
		"photo":
			arm_l = -1.45
			arm_r = -1.45
			head_y = 0.0
		"hold":
			arm_r = -1.25
			arm_l = sin(_phase) * 0.3
			leg_l = -sin(_phase) * 0.3 if info.get("path") != null else 0.0
		"think":
			# v12：大模型思考中——一手托下巴，头微歪，轻轻点头
			arm_r = -2.2
			arm_l = -0.35
			head_y = 0.18 + sin(_phase * 0.9) * 0.05
			torso_x = -0.04
		"queue":
			arm_l = 0.1
			arm_r = -0.35
			head_y = sin(_phase * 0.4) * 0.3
		"lecture":
			arm_r = -1.5 + sin(_phase * 1.5) * 0.3
			arm_l = -0.3
			head_y = sin(_phase * 0.7) * 0.25
		"raise_hand":
			leg_l = -1.45
			leg_r = -1.45
			hip_y = 0.5
			arm_r = -3.0
			arm_l = -0.5
		"lift":
			arm_l = -1.6 + sin(_phase * 2.4) * 1.1
			arm_r = -1.6 + sin(_phase * 2.4) * 1.1
			hip_y = 0.88 + sin(_phase * 2.4) * 0.03
		"carry_tray":
			arm_l = -1.4
			arm_r = -1.4
			leg_l = -sin(_phase) * 0.4
			leg_r = sin(_phase) * 0.4
		"type":
			leg_l = -1.45
			leg_r = -1.45
			hip_y = 0.5
			arm_l = -1.2 + sin(_phase * 9.0) * 0.06
			arm_r = -1.2 + cos(_phase * 9.0) * 0.06
		_:
			arm_l = sin(_phase) * 0.04
			arm_r = -sin(_phase) * 0.04
			hip_y = 0.9 + sin(_phase * 0.8) * 0.008
	# 交谈时覆盖为说话手势（仍可行走）
	if info.get("convo") != null and anim not in ["walk", "sleep"]:
		arm_r = -0.4 + sin(_phase * 2.2) * 0.35
		head_y = sin(_phase * 1.1) * 0.12
	# v11：摆幅随速度变化；动作切换走状态机混合；次级动作（呼吸 / 惯性）叠加
	if moving:
		arm_l *= amp_k
		arm_r *= amp_k
		leg_l *= amp_k
		leg_r *= amp_k
	var pose := anim_state.update(delta, {"arm_l": arm_l, "arm_r": arm_r, "leg_l": leg_l, "leg_r": leg_r, "hip_y": hip_y,
		"torso_x": torso_x, "head_y": head_y, "root_rot_x": root_rot_x}, _speed, moving)
	if look_at_node != null and is_instance_valid(look_at_node):
		anim_state.look_target = look_at_node.global_position
	else:
		anim_state.look_target = Vector3.INF
	var look := anim_state.look_yaw(delta, gp, global_rotation.y + (_root.rotation.y if _root else 0.0))
	var k := clampf(delta * 18.0, 0.0, 1.0)
	_arm_l.rotation.x = lerpf(_arm_l.rotation.x, pose["arm_l"], k)
	_arm_r.rotation.x = lerpf(_arm_r.rotation.x, pose["arm_r"], k)
	_leg_l.rotation.x = lerpf(_leg_l.rotation.x, pose["leg_l"], k)
	_leg_r.rotation.x = lerpf(_leg_r.rotation.x, pose["leg_r"], k)
	_hips.position.y = lerpf(_hips.position.y, pose["hip_y"], k)
	_torso.rotation.x = lerpf(_torso.rotation.x, pose["torso_x"], k)
	_head.rotation.y = lerpf(_head.rotation.y, float(pose["head_y"]) + look, k)
	# v82：骨骼模型（KayKit）的 Lie_Idle 动画本身已躺下，再做整体 root 旋转会叠加成"倒立"；骨骼模型不过程序化 root_rot_x
	_root.rotation.x = lerpf(_root.rotation.x, 0.0 if _skel_root != null else pose["root_rot_x"], k)
	_root.position.y = lerpf(_root.position.y, seat_lift if anim in SEAT_ANIMS else 0.0, k)   # v82：按座面 / 床面高度抬升角色根节点（坐下 / 躺下贴合）
	if _selected:
		_select_ring.rotation.y += delta * 1.5
		var pulse := 1.0 + sin(game_t * 0.8 + _phase) * 0.05
		_select_ring.scale = Vector3(pulse, 1, pulse)


