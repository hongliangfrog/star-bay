extends Node3D
## v26 套件建筑：用 Kenney City Kit 模型按占地拼装（沿临街面排 1~N 个单元，每个单元等比缩放到进深，
## 高度在等比基础上允许 ±30% 拉伸），墙色按业态色板重着色，夜间窗户按作息亮灯。
## 接口与 BuildingMesh 一致：data / set_night / apply_status（town_builder 按鸭子类型调用）。

const KitLib := preload("res://scripts/world/kit_lib.gd")
const KitCity := preload("res://scripts/world/kit_city.gd")
const ArtStyle := preload("res://scripts/core/art_style.gd")
const Palette := preload("res://scripts/core/palette.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

const FACE_ROT := {"S": 0.0, "N": PI, "E": PI / 2, "W": -PI / 2}

var data: Dictionary
var mats: Array = []
var _status := "open"
var _closed_tag: Label3D
var _content: Node3D


func setup(b: Dictionary, cands: Array, shop: bool) -> bool:
	data = b
	name = "B_" + str(b["id"])
	position = Vector3(float(b["x"]), 0, float(b["z"]))
	set_meta("from_kit", true)
	var facing := str(b.get("facing", "S"))
	var w := float(b.get("w", 10))
	var d := float(b.get("d", 10))
	var h := maxf(4.0, float(b.get("h", 8)))
	# 本地坐标：正面朝 +Z（S）。E/W 朝向时临街宽度是 d、进深是 w
	var along := w if facing in ["S", "N"] else d
	var depth := d if facing in ["S", "N"] else w
	_content = Node3D.new()
	_content.rotation.y = float(FACE_ROT.get(facing, 0.0))
	add_child(_content)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(b["id"]))
	var kind := str(b.get("kind", ""))
	var cols: Array = Palette.KIND_COLORS.get(kind, [ArtStyle.sw("chrome")])
	var wall: Color = cols[int(b.get("style", 0)) % cols.size()]
	wall = ArtStyle.harmonize(wall, "wall", 0.35)
	var seed := rng.randf() * 10.0
	# 选主模型（按 id 稳定），并算单元尺寸
	var first := _pick(cands, rng)
	if first == "":
		return false
	var a := KitLib.aabb(first)
	if a.size.x < 0.01:
		return false
	var k := (depth * 0.94) / a.size.z
	var unit_w := a.size.x * k
	var n := maxi(1, int(round(along / unit_w)))
	var placed := 0
	var x0 := -along / 2.0
	for i in n:
		var p := first if i == 0 else _pick(cands, rng)
		var ai := KitLib.aabb(p)
		var ki := (depth * 0.94) / ai.size.z
		var kx := clampf((along / n) * 0.97 / ai.size.x, ki * 0.75, ki * 1.3)
		var ky := clampf(h / ai.size.y, ki * 0.7, ki * 1.3)
		var inst := KitLib.make(p, Vector3.ZERO, "fit")
		if inst == null:
			continue
		# make() 以 1:1 实例化并对齐底面中心；这里改成非等比缩放
		var child := inst.get_child(0) as Node3D
		child.scale = Vector3(kx, ky, ki)
		child.position = -Vector3((ai.position.x + ai.size.x / 2) * kx, ai.position.y * ky, (ai.position.z + ai.size.z / 2) * ki)
		# Kenney 模型正面朝 -Z → 转 180° 让正面朝本地 +Z
		inst.rotation.y = PI
		inst.position = Vector3(x0 + (i + 0.5) * along / n, 0.12, 0)
		_content.add_child(inst)
		KitCity.retint(inst, wall, 0.85, true, seed + i * 1.7, shop, mats)
		placed += 1
	if placed == 0:
		return false
	# 地基（台阶感 + 盖住模型与地面的缝）
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w + 1.0, 0.24, d + 1.0)
	base.mesh = bm
	var TexLib = load("res://scripts/core/tex_lib.gd")
	var bmat: Material = TexLib.material("concrete", ArtStyle.sw("silver"), 0.5)
	if bmat == null:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = ArtStyle.sw("silver")
		bmat = sm
	base.material_override = bmat
	base.position.y = 0.12
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(base)
	_signboard(along, depth, h, kind, shop)
	return true


func _pick(cands: Array, rng: RandomNumberGenerator) -> String:
	var ok: Array = []
	for c in cands:
		var p := KitLib.path(str(c[0]), str(c[1]))
		if KitLib.has(p):
			ok.append(p)
	if ok.is_empty():
		return ""
	return str(ok[rng.randi() % ok.size()])


func _signboard(along: float, depth: float, h: float, kind: String, shop: bool) -> void:
	var lbl := Label3D.new()
	lbl.text = str(data.get("name", ""))
	lbl.font = UITheme.font_bold()
	lbl.font_size = 96
	lbl.pixel_size = 0.018 if h > 10 else 0.014
	lbl.outline_size = 18
	lbl.outline_modulate = ArtStyle.sw("night_blue", 0.85)
	lbl.modulate = ArtStyle.sw("white")
	lbl.double_sided = false
	lbl.shaded = false
	lbl.position = Vector3(0, 4.6 if shop else minf(h * 0.55, 7.0), depth / 2.0 + 0.5)
	_content.add_child(lbl)
	var icon: String = str(data.get("_icon", "")) if str(data.get("_icon", "")) != "" else str(Palette.KIND_ICONS.get(kind, ""))
	if icon != "" and shop:
		var box := Label3D.new()
		box.text = icon
		box.font_size = 128
		box.pixel_size = 0.012
		box.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		box.position = Vector3(0, h + 3.0, 0)
		_content.add_child(box)


func set_night(n: float) -> void:
	var hr := State.hour_f()
	for m in mats:
		(m as ShaderMaterial).set_shader_parameter("night", n if _status == "open" else n * 0.15)
		(m as ShaderMaterial).set_shader_parameter("hour", hr)


func set_weather(wet: float, snow: float) -> void:
	for m in mats:
		(m as ShaderMaterial).set_shader_parameter("wet", wet)
		(m as ShaderMaterial).set_shader_parameter("snow", snow)


func apply_status(st: String) -> void:
	_status = st
	if st == "closed":
		if _closed_tag == null:
			_closed_tag = Label3D.new()
			_closed_tag.text = "暂停营业"
			_closed_tag.font = UITheme.font_bold()
			_closed_tag.font_size = 72
			_closed_tag.pixel_size = 0.02
			_closed_tag.modulate = ArtStyle.sw("coral")
			_closed_tag.outline_size = 14
			_closed_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			_closed_tag.position = Vector3(0, float(data.get("h", 8)) + 3.5, 0)
			add_child(_closed_tag)
	elif _closed_tag:
		_closed_tag.queue_free()
		_closed_tag = null
