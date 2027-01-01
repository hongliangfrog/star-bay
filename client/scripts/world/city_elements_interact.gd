extends RefCounted
## v82（I7，§9.3 L681）：城市元素交互分发——kite / sit / atm / food 四种。
## 从 city_elements.gd 拆出以保持宿主文件在 800 行内（"超出就拆分"，参照 C6 事业页拆分先例）。
## host（CityElements）提供 _built / _interactables；CityElements.try_interact() 转发到本组件。

const FX := preload("res://scripts/world/fx_util.gd")
const SeatHeights := preload("res://scripts/interior/seat_heights.gd")

# v82：户外坐具 → seat_heights 的 fk 键（bench 0.46 / chair 0.48，纯数据）
const SIT_FK := {"park_gazebo": "bench", "food_table": "chair", "solar_bench": "bench"}

var host                                # city_elements.gd 实例（动态成员访问：_built/_interactables）
var main: Node
var _sit_lock := false                  # v82：主人公正坐在街边设施上


func setup(h, m: Node) -> void:
	host = h
	main = m


func sync_lock() -> void:
	# v82：player_controller 内置"走动即起身"会清 anim_lock meta，这里同步解除坐姿标志
	if _sit_lock:
		var p := FX.player(main)
		if p == null or str(p.get_meta("anim_lock", "")) != "sit":
			_sit_lock = false


func try_interact() -> bool:
	# v82：§9.3 L681 最近可交互元素（2.5 米内），按 interact 分发 kite / sit / atm / food
	var p := FX.player(main)
	if p == null or host == null or not host._built:
		return false
	if _sit_lock:
		_stand_up()                        # v82：坐着 → E 起身
		return true
	var life = main.get("life")
	if life and life.interior and life.interior.inside:
		return false                       # v82：室内时不抢室内交互（fun_park 同款）
	var it := FX.nearest(host._interactables, p.global_position, 2.5)
	if it.is_empty():
		return false
	match str(it["interact"]):
		"kite":
			return _do_kite(p)
		"sit":
			return _do_sit(p, it)
		"atm":
			return _do_atm(p)
		"food":
			return _do_food(it)
	return false


func _do_kite(p: Node3D) -> bool:
	# v82：调 Kites 系统入口（其自有摊 2.4 米判定 / 收线）；否则就近起飞
	var k = main.get_node_or_null("Kites")
	if k == null:
		State.toast.emit("🪁 附近的风筝摊没开张（Kites 系统缺失）", "info")
		return true
	if k.has_method("try_interact") and k.try_interact():
		return true                        # v82：站在原摊 / 正在放 → 走它自己的逻辑
	if k.has_method("fly_from"):
		return k.fly_from(p.global_position)
	return false


func _do_sit(p: Node3D, it: Dictionary) -> bool:
	# v82（§4.2）：坐街边家具——复用 player 内置 anim_lock/seated 机制（走动自动起身）+ set_seat 座面高度
	var node: Node3D = it["node"]
	var pb := p as CharacterBody3D
	if node == null or pb == null or p.get("avatar") == null:
		return false
	var fk := str(SIT_FK.get(str(it["id"]), "chair"))
	var s := node.global_position + node.global_basis * Vector3(0, 0, -0.45)   # v82：坐在家具坐面前侧
	pb.velocity = Vector3.ZERO
	pb.global_position = Vector3(s.x, pb.global_position.y, s.z)
	pb.set_meta("anim_lock", "sit")
	pb.set_meta("seated", true)            # v82：WASD 有输入即自动解除（player_controller L430~435 内置）
	var av = p.get("avatar")               # v82：动态取（FX.player 静态类型是 Node3D）
	av.rotation.y = node.rotation.y
	av.set_local_anim("sit")
	av.set_seat(SeatHeights.sit_lift(fk))
	_sit_lock = true
	State.toast.emit("💺 你在%s旁边坐了下来（走动或按 E 起身）" % str(it["name"]), "info")
	return true


func _stand_up() -> void:
	# v82：起身（与 player_controller "走动即解除"同一套状态清理，§4.2-4）
	_sit_lock = false
	var p := FX.player(main)
	if p != null:
		p.set_meta("anim_lock", "")
		p.set_meta("seated", false)
		var av = p.get("avatar")
		if av != null:
			av.set_seat(0.0)
			av.set_local_anim("idle")
	State.toast.emit("🚶 你站起身拍拍腿", "info")


func _do_atm(p: Node3D) -> bool:
	# v82：最近银行取钱——直接发服务器 interact（withdraw 默认 500，距离/营业时间由服务器判定并回错）
	var best := ""
	var bd := INF
	for bid in State.buildings:
		var b: Dictionary = State.buildings[bid]
		if str(b.get("kind", "")) != "bank":
			continue
		var d: float = p.global_position.distance_to(Vector3(float(b.get("x", 0.0)), 0.0, float(b.get("z", 0.0))))
		if d < bd:
			bd = d
			best = str(b.get("id", bid))
	if best == "":
		State.toast.emit("🏧 这台 ATM 还没接入银行线路", "info")
		return true
	TownClient.request("interact", {"target": best, "interaction": "withdraw"}, func(m):
		if m.get("ok", false):
			State.toast.emit("🏧 " + str(m.get("text", "取款完成")), "ok")
		else:
			State.toast.emit("🏧 " + str(m.get("error", "交易失败")), "error"))
	return true


func _do_food(it: Dictionary) -> bool:
	# v82（§9.3）：扣钱需走服务器 buy/use_item，但两者都要求建筑目标而摊位非建筑——⚠ 按设计"只做表现"
	State.toast.emit("🍢 %s：一份热乎的到手，坐下来呼噜呼噜真香～" % str(it["name"]), "ok")
	FX.ping(main, "street_food")
	return true
