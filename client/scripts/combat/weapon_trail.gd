extends MeshInstance3D
## 棍身拖尾（v16，对标《黑神话》的棍影）：记录棍尖 / 棍根两点的最近 N 帧，生成一条渐隐的彩带（ImmediateMesh）。
##   attach(avatar)：自动找右臂（_arm_r）作为挂点；棍长 1.5 米
##   active = true 时记录（轻击 / 重击判定期间），false 时拖尾自然收拢
##   heavy_ring(pos, focus)：重击消耗棍势时地面金色冲击环（棍势越多越大）

const ArtStyle := preload("res://scripts/core/art_style.gd")
const N := 14

var active := false
var color := Color(1.0, 0.9, 0.6, 0.85)
var _anchor: Node3D
var _pts: Array = []          # [[tip, base, age]]
var _im: ImmediateMesh
var _mat: StandardMaterial3D


func attach(avatar: Node3D) -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_im = ImmediateMesh.new()
	mesh = _im
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.vertex_color_use_as_albedo = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material_override = _mat
	var arm = avatar.get("_arm_r")
	_anchor = arm if arm is Node3D else avatar


func _process(delta: float) -> void:
	if _anchor == null or not is_instance_valid(_anchor):
		return
	var rd := delta / maxf(Engine.time_scale, 0.05)
	for p in _pts:
		p[2] += rd
	if active:
		var t := _anchor.global_transform
		var base := t * Vector3(0, -0.6, 0.05)
		var tip := t * Vector3(0, -0.6, 1.55)
		_pts.push_front([tip, base, 0.0])
	while _pts.size() > N or (not _pts.is_empty() and float(_pts.back()[2]) > 0.18):
		_pts.pop_back()
	_im.clear_surfaces()
	if _pts.size() < 2:
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _mat)
	for i in _pts.size():
		var k := 1.0 - float(i) / float(_pts.size() - 1)
		var fade := k * clampf(1.0 - float(_pts[i][2]) / 0.18, 0.0, 1.0)
		var c := Color(color.r, color.g, color.b, color.a * fade)
		_im.surface_set_color(c)
		_im.surface_add_vertex(_pts[i][0])
		_im.surface_set_color(Color(c.r, c.g, c.b, c.a * 0.15))
		_im.surface_add_vertex(_pts[i][1])
	_im.surface_end()


## 重击冲击环：棍势层数越多越大越亮
static func heavy_ring(host: Node, pos: Vector3, focus: int) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.6
	tm.outer_radius = 0.75
	tm.rings = 40
	tm.ring_segments = 4
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	var col := ArtStyle.sw("gold") if focus >= 2 else ArtStyle.sw("lamp_warm")
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 2.5 + focus
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.08, 0)
	var s := 2.5 + focus * 1.6
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(s, 1, s), 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.4)
	tw.chain().tween_callback(mi.queue_free)


