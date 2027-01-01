extends Node
## v83 性能（升级报告 04 G2）：按尺寸给小物件设可见距离（visibility_range），远处的小东西不再提交 draw call。
##
## 实测（GTX 1060，1600x900，中画质）：每帧 4200+ draw call、渲染线程 CPU 约 20 ms——大头是成千上万个
## 路灯、长椅、摊位、节日装饰、名牌这类 1~3 米的小物件，站在 100 米外根本看不清，却每帧都在提交。
## 规则（只看物件自身包围盒的最大边长 s，不改模型、不改玩法）：
##   s < 1.2 m → 55 m；s < 3.5 m → 110 m；s < 9 m → 190 m；更大的（楼、山、地面、合批块）不管。
## 距离随画质缩放（低 0.7 / 中 1.0 / 高 1.4），带 10% 渐隐余量，避免物件「啪」地出现。
## 已经自己设过可见距离的（kit_lib 合批、城市元素分块）不覆盖。
## 新加进场景的节点（居民、节日装饰、进出室内）经 node_added 收集，下一帧统一处理。

const TIERS := [[1.2, 55.0], [3.5, 110.0], [9.0, 190.0]]
const SCALE := [0.7, 1.0, 1.4]

var main: Node
var applied := 0
var _pending: Array = []
var _scale := 1.0
var _swept := false
var _sweep_t := 3.0


func setup(m: Node) -> void:
	main = m
	name = "DistanceCull"
	_scale = SCALE[clampi(Settings.quality, 0, 2)]
	get_tree().node_added.connect(_on_added)


func _on_added(n: Node) -> void:
	if n is GeometryInstance3D or n is OmniLight3D or n is SpotLight3D:
		_pending.append(n)


func _process(delta: float) -> void:
	# 世界就绪 3 秒后把已有的全部几何体扫一遍（本系统挂载前建好的那些 node_added 收不到）
	if not _swept and State.ready_world:
		_sweep_t -= delta
		if _sweep_t <= 0.0:
			_swept = true
			for n in main.find_children("*", "GeometryInstance3D", true, false):
				apply_one(n as GeometryInstance3D)
			for n in main.find_children("*", "Light3D", true, false):
				apply_light(n as Light3D)
			print("[DistanceCull] 设置可见距离 %d 个（画质系数 %.1f）" % [applied, _scale])
	if _pending.is_empty():
		return
	var batch := _pending
	_pending = []
	for n in batch:
		if is_instance_valid(n):
			if n is GeometryInstance3D:
				apply_one(n as GeometryInstance3D)
			else:
				apply_light(n as Light3D)


## 对一个几何体设可见距离；返回设置的距离（0 = 不管）。纯规则，tests 用 limit_for 验证。
func apply_one(g: GeometryInstance3D) -> float:
	if g.visibility_range_end > 0.0 or not g.is_inside_tree():
		return 0.0
	var aabb := g.get_aabb()
	var s := maxf(aabb.size.x * absf(g.global_basis.get_scale().x), maxf(aabb.size.y * absf(g.global_basis.get_scale().y), aabb.size.z * absf(g.global_basis.get_scale().z)))
	var d := limit_for(s) * _scale
	if d <= 0.0:
		return 0.0
	g.visibility_range_end = d
	g.visibility_range_end_margin = d * 0.1
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	applied += 1
	return d


## 1.2（P3）：点光源 / 聚光灯按距离淡出。P0 拆分显示关掉约 40 个点光源省 45 ms/帧；
## 远处的路灯、窗灯、节日灯笼看不出光照，只保留自发光材质的亮点。已自己设过淡出的不覆盖；方向光不管。
const LIGHT_FADE := 45.0
var lights_faded := 0
func apply_light(l: Light3D) -> void:
	if l == null or l is DirectionalLight3D or l.distance_fade_enabled or not l.is_inside_tree():
		return
	l.distance_fade_enabled = true
	l.distance_fade_begin = LIGHT_FADE * _scale
	l.distance_fade_length = 10.0
	l.distance_fade_shadow = 25.0 * _scale
	lights_faded += 1


static func limit_for(size_m: float) -> float:
	if size_m <= 0.0 or is_nan(size_m):
		return 0.0
	for t in TIERS:
		if size_m < float(t[0]):
			return float(t[1])
	return 0.0
