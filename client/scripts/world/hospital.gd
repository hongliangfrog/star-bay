extends Node3D
## v81 星湾医院：大型综合医院外景（门诊主楼 + 住院部 + 连廊 + 楼顶直升机停机坪 + 急诊雨棚 + 门前广场 / 花坛 / 长椅 / 无障碍坡道）。
## 动态：救护车每 60 秒从东侧驶入急诊雨棚停靠、抬下担架再驶离；医疗直升机定时起降；夜间招牌 / 停机坪灯环发光闪烁。
## 交互（E）：自助体检 / 献血（每日一次）/ 药房取药 / CPR 节拍小游戏（15 秒）/ 救护车停靠时帮忙抬担架。只发 progress_ping。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FX := preload("res://scripts/world/fx_util.gd")
const SAVE := "user://hospital.json"

const CENTER := Vector3(-222, 0, 70)
const LOD_R := 220.0
# 以下均为相对 CENTER 的局部坐标（门朝东 +x，面向城市）
const KIOSK_L := Vector3(2.5, 0, -3.5)        # 门前自助挂号 / 体检机
const PHARM_L := Vector3(-4.6, 0, 14.0)       # 药房窗口（主楼东立面南段）
const BLOOD_C := Vector3(20, 0, 24)           # 献血车中心
const BLOOD_L := Vector3(18, 0, 21.2)         # 献血车门口（遮阳棚下）
const CPR_L := Vector3(14, 0, 6)              # 急救培训假人
const PAD_L := Vector3(-19, 24.4, -7)         # 楼顶停机坪中心（屋面高度）
const AMB_Z := -16.0                          # 救护车车道 z
const AMB_STOP_X := 1.5                       # 雨棚下停靠点 x
const AMB_HELP_L := Vector3(6.6, 0, -16)      # 帮忙抬担架交互点（车尾后方）
const AMB_PERIOD := 60.0
const HELI_PERIOD := 120.0
const BEAT := 0.55                            # CPR 拍点间隔（约 110 次 / 分）
const WINDOW := 0.15                          # 命中判定 ±0.15 秒
const CPR_LEN := 15.0

const ADVICE := [
	"多喝温水，少熬夜。", "每天快走 30 分钟，心情也会变好。", "少油少盐，多吃蔬菜水果。",
	"久坐一小时，起来伸个懒腰。", "保持微笑，是最好的良药。", "按时吃早餐，别让胃空着。",
	"睡前少刷手机，早点休息。", "跑酷前记得热身，护好膝盖。",
]
const MEDS := [
	"💊 取到维生素 C 泡腾片，药师叮嘱按时服用", "💊 取到润喉糖和口罩，记得多喝温水",
	"💊 取到创可贴和碘伏，跑酷别太拼哦", "💊 取到眼药水，看屏幕久了让眼睛歇一歇",
	"💊 取到益生菌和健胃消食片，吃饭细嚼慢咽",
]

var main: Node
var _root: Node3D
var _label: Label3D
var _built := false
var _save: Dictionary = {}
var _rng := RandomNumberGenerator.new()      # 体检 / 取药随机
var _brng := RandomNumberGenerator.new()     # 建模随机（固定种子）
var _glows: Array = []                       # [材质, 白天能量, 夜间能量]
var _last_night := -1.0
var _lights: Array = []
var _pad_lights: Array = []
var _halo: StandardMaterial3D
var _glass: StandardMaterial3D
var _glass2: StandardMaterial3D
var _lamp_mat: StandardMaterial3D
var _people: Array = []
var _sock: Node3D
var _blood_heart: Label3D
# 救护车
var _amb: Node3D
var _amb_door: Node3D
var _amb_red: Array = []
var _amb_blue: Array = []
var _stretcher: Node3D
var _amb_phase := ""
var _amb_ps := 0.0
var _amb_cycle := -1
var _siren_cycle := -1
var _helped_cycle := -1
# 直升机
var _heli: Node3D
var _rotor: Node3D
var _tail_rotor: Node3D
var _heli_nav: StandardMaterial3D
var _heli_state := ""
# CPR 小游戏
var _cpr := false
var _cpr_t := 0.0
var _cpr_total := 27
var _cpr_hits := 0
var _cpr_wrong := 0
var _cpr_hit: Dictionary = {}
var _cpr_presses: Array = []
var _cpr_last_k := 0
var _cpr_flash := 0.0
var _chest_t := 0.0
var _cpr_label: Label3D
var _cpr_heart: MeshInstance3D
var _chest: MeshInstance3D


func setup(m: Node) -> void:
	main = m
	name = "Hospital"
	_rng.randomize()
	_brng.seed = 8101
	_save = FX.read_json(SAVE)
	_label = FX.label(self, "", Vector3.ZERO, 34, ArtStyle.sw("gold"), false)
	_label.no_depth_test = true
	_label.pixel_size = 0.007
	_label.visible = false


func _g(l: Vector3) -> Vector3:
	return CENTER + l


func _c(n: String) -> Color:
	return ArtStyle.sw(n)


# ================================================================ 工具 ====
## 带夜间发光的材质（emission 能量在 _process 里按 night 插值）
func _gmat(c: Color, day_e: float, night_e: float, emit_c := Color(0, 0, 0, 0)) -> StandardMaterial3D:
	var m := FX.mat(c, 0.4)
	m.emission_enabled = true
	m.emission = c if emit_c.a == 0.0 else emit_c
	m.emission_energy_multiplier = day_e
	_glows.append([m, day_e, night_e])
	return m


func _solid(parent: Node, pos: Vector3, size: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	parent.add_child(sb)
	sb.position = pos


func _slab(size: Vector3, pos: Vector3, m: Material) -> void:
	FX.box(_root, size, pos, m)
	_solid(_root, pos, size)


## 朝东（+x）的平面招牌文字
func _sign(text: String, pos: Vector3, size: int, col: Color, px := 0.01) -> Label3D:
	var l := FX.label(_root, text, pos, size, col)
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.rotation.y = PI / 2
	l.pixel_size = px
	return l


## 楼体四面的竖向窗格（MultiMesh）
func _mullions(x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, step: float, m: Material) -> void:
	var pts: Array = []
	var nz := int((z1 - z0) / step)
	for i in range(1, nz + 1):
		var z := z0 + i * step
		if z >= z1 - 0.3:
			break
		pts.append(Vector3(x0 - 0.15, 0, z))
		pts.append(Vector3(x1 + 0.15, 0, z))
	var nx := int((x1 - x0) / step)
	for i in range(1, nx + 1):
		var x := x0 + i * step
		if x >= x1 - 0.3:
			break
		pts.append(Vector3(x, 0, z0 - 0.15))
		pts.append(Vector3(x, 0, z1 + 0.15))
	var bm := BoxMesh.new()
	bm.size = Vector3(0.16, y1 - y0, 0.16)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bm
	mm.instance_count = pts.size()
	for i in pts.size():
		var v: Vector3 = pts[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(v.x, (y0 + y1) * 0.5, v.z)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = m
	_root.add_child(mmi)


func _person(parent: Node, pos: Vector3, coat: Color, rot := 0.0, cap := Color(0, 0, 0, 0), sway := true) -> Node3D:
	var n := Node3D.new()
	parent.add_child(n)
	n.position = pos
	n.rotation.y = rot
	FX.box(n, Vector3(0.34, 0.8, 0.22), Vector3(0, 0.4, 0), FX.mat(_c("navy"), 0.7))
	FX.box(n, Vector3(0.5, 0.72, 0.3), Vector3(0, 1.16, 0), FX.mat(coat, 0.6))
	FX.sphere(n, 0.18, Vector3(0, 1.72, 0), FX.mat(_c("sand"), 0.7), 10)
	if cap.a > 0.0:
		FX.box(n, Vector3(0.3, 0.1, 0.3), Vector3(0, 1.9, 0), FX.mat(cap, 0.6))
	if sway:
		n.set_meta("ry", rot)
		_people.append(n)
	return n


func _bench(pos: Vector3, rot: float) -> void:
	var n := Node3D.new()
	_root.add_child(n)
	n.position = pos
	n.rotation.y = rot
	var wd := FX.mat(_c("wood"), 0.8)
	var mt := FX.mat(_c("charcoal"), 0.4, 0.0, 0.5)
	FX.box(n, Vector3(1.8, 0.08, 0.5), Vector3(0, 0.5, 0), wd)
	FX.box(n, Vector3(1.8, 0.4, 0.06), Vector3(0, 0.8, -0.24), wd)
	for x in [-0.75, 0.75]:
		FX.box(n, Vector3(0.06, 0.5, 0.5), Vector3(x, 0.25, 0), mt)


func _tree(pos: Vector3) -> void:
	FX.cyl(_root, 0.18, 0.25, 2.4, pos + Vector3(0, 1.2, 0), FX.mat(_c("wood_dark"), 0.9), 8)
	FX.sphere(_root, 1.5, pos + Vector3(0, 3.3, 0), FX.mat(_c("leaf"), 0.85), 10)
	FX.sphere(_root, 1.0, pos + Vector3(0.5, 4.3, 0.3), FX.mat(_c("grass"), 0.85), 10)
	_solid(_root, pos + Vector3(0, 1.2, 0), Vector3(0.5, 2.4, 0.5))


func _lamp(pos: Vector3) -> void:
	FX.cyl(_root, 0.07, 0.1, 4.2, pos + Vector3(0, 2.1, 0), FX.mat(_c("charcoal"), 0.4, 0.0, 0.5), 8)
	FX.sphere(_root, 0.28, pos + Vector3(0, 4.35, 0), _lamp_mat, 10).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 花坛：石材围边（带碰撞）+ 土 + 花丛
func _bed(pos: Vector3, sz: Vector2) -> void:
	FX.box(_root, Vector3(sz.x, 0.5, sz.y), pos + Vector3(0, 0.25, 0), FX.mat(_c("offwhite"), 0.85))
	_solid(_root, pos + Vector3(0, 0.25, 0), Vector3(sz.x, 0.5, sz.y))
	FX.box(_root, Vector3(sz.x - 0.3, 0.06, sz.y - 0.3), pos + Vector3(0, 0.52, 0), FX.mat(_c("wood_dark"), 0.95), false)
	var cols := ["rose", "yellow", "lavender", "coral", "white", "pink"]
	var leaf := FX.mat(_c("leaf"), 0.85)
	var n := clampi(int(sz.x * sz.y / 2.0), 4, 8)
	for i in n:
		var fp := pos + Vector3(_brng.randf_range(-sz.x / 2 + 0.4, sz.x / 2 - 0.4), 0.72, _brng.randf_range(-sz.y / 2 + 0.4, sz.y / 2 - 0.4))
		FX.sphere(_root, 0.32, fp, leaf, 8)
		FX.sphere(_root, 0.2, fp + Vector3(0, 0.25, 0), FX.mat(_c(cols[i % cols.size()]), 0.7), 8)
