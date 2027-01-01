extends Node
## 照片模式（v9，对标 GTA / 荒野大镖客）：F12 进入 / 退出。
##   自由相机：WASD 平移、Q/E 升降、按住右键转视角、滚轮调焦距（FOV）
##   [ / ] 调光圈（景深强度）   1~5 滤镜（原片 / 胶片 / 黑白 / 暖阳 / 赛博）   - / = 曝光
##   H 隐藏 / 显示提示   回车 拍照（保存到 user://photos/，计入图鉴与情绪加成）
## 进入时暂停时间流逝、隐藏所有 UI；退出时恢复。

const ArtStyle := preload("res://scripts/core/art_style.gd")
const FXU := preload("res://scripts/world/fx_util.gd")
signal toggled(on: bool)

var active := false
var cam: Camera3D
var _prev_cam: Camera3D
var _yaw := 0.0
var _pitch := -0.2
var _drag := false
var _filter := 0
var _hint: Label
var _layer: CanvasLayer
var _hidden_layers: Array = []
var _saved_env := {}
const FILTERS := ["原片", "胶片", "黑白", "暖阳", "赛博"]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 50
	add_child(_layer)
	_hint = Label.new()
	_hint.position = Vector2(24, 24)
	_hint.add_theme_font_size_override("font_size", 15)
	_hint.add_theme_color_override("font_color", ArtStyle.sw("white", 0.9))
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.add_theme_color_override("font_outline_color", ArtStyle.sw("black", 0.8))
	_layer.add_child(_hint)
	_layer.visible = false


func toggle() -> void:
	if active:
		_exit()
	else:
		_enter()


func _env() -> Environment:
	var we := get_viewport().world_3d
	return we.environment if we and we.environment else null


func _enter() -> void:
	_prev_cam = get_viewport().get_camera_3d()
	if _prev_cam == null:
		return
	active = true
	cam = Camera3D.new()
	cam.far = 3000
	cam.fov = _prev_cam.fov
	get_tree().current_scene.add_child(cam)
	cam.global_transform = _prev_cam.global_transform
	_yaw = cam.rotation.y
	_pitch = cam.rotation.x
	cam.current = true
	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_far_distance = 40.0
	attrs.dof_blur_near_enabled = false
	attrs.dof_blur_amount = 0.08
	cam.attributes = attrs
	# 隐藏所有 UI 层
	_hidden_layers.clear()
	for n in get_tree().current_scene.get_children():
		if n is CanvasLayer and n.visible:
			n.visible = false
			_hidden_layers.append(n)
	var env := _env()
	if env:
		_saved_env = {"sat": env.adjustment_saturation, "con": env.adjustment_contrast, "exp": env.tonemap_exposure,
			"bri": env.adjustment_brightness}
	TownClient.send({"type": "pause", "paused": true})
	_layer.visible = true
	_update_hint()
	toggled.emit(true)


func _exit() -> void:
	active = false
	if cam:
		cam.queue_free()
		cam = null
	if _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	for n in _hidden_layers:
		if is_instance_valid(n):
			n.visible = true
	var env := _env()
	if env and not _saved_env.is_empty():
		env.adjustment_saturation = _saved_env["sat"]
		env.adjustment_contrast = _saved_env["con"]
		env.tonemap_exposure = _saved_env["exp"]
		env.adjustment_brightness = _saved_env["bri"]
	TownClient.send({"type": "pause", "paused": false})
	_layer.visible = false
	toggled.emit(false)


func _apply_filter() -> void:
	var env := _env()
	if env == null or _saved_env.is_empty():
		return
	env.adjustment_enabled = true
	var s: float = _saved_env["sat"]
	var c: float = _saved_env["con"]
	match _filter:
		0:
			env.adjustment_saturation = s
			env.adjustment_contrast = c
		1:
			env.adjustment_saturation = s * 0.8
			env.adjustment_contrast = c * 1.15
		2:
			env.adjustment_saturation = 0.0
			env.adjustment_contrast = c * 1.2
		3:
			env.adjustment_saturation = s * 1.25
			env.adjustment_contrast = c * 1.05
		4:
			env.adjustment_saturation = s * 1.6
			env.adjustment_contrast = c * 1.3


func _update_hint() -> void:
	var dof := (cam.attributes as CameraAttributesPractical).dof_blur_amount if cam and cam.attributes else 0.0
	_hint.text = "📷 照片模式    WASD 移动 · Q/E 升降 · 右键转向 · 滚轮焦距\n[ ] 景深 %.2f  ·  1~5 滤镜：%s  ·  -/= 曝光  ·  H 隐藏提示  ·  回车 拍照  ·  F12 退出" % [dof, FILTERS[_filter]]


func _unhandled_input(ev: InputEvent) -> void:
	if not active:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_drag = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			cam.fov = clampf(cam.fov - 3.0, 12.0, 100.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			cam.fov = clampf(cam.fov + 3.0, 12.0, 100.0)
		get_viewport().set_input_as_handled()
	elif ev is InputEventMouseMotion and _drag:
		var mm := ev as InputEventMouseMotion
		_yaw -= mm.relative.x * 0.004
		_pitch = clampf(_pitch - mm.relative.y * 0.004, -1.5, 1.4)
		get_viewport().set_input_as_handled()
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		var k := (ev as InputEventKey).keycode
		var attrs := cam.attributes as CameraAttributesPractical
		match k:
			KEY_F12, KEY_ESCAPE:
				_exit()
			KEY_BRACKETLEFT:
				attrs.dof_blur_amount = clampf(attrs.dof_blur_amount - 0.02, 0.0, 0.3)
				attrs.dof_blur_far_enabled = attrs.dof_blur_amount > 0.0
			KEY_BRACKETRIGHT:
				attrs.dof_blur_amount = clampf(attrs.dof_blur_amount + 0.02, 0.0, 0.3)
				attrs.dof_blur_far_enabled = true
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				_filter = k - KEY_1
				_apply_filter()
			KEY_MINUS:
				var e := _env()
				if e:
					e.tonemap_exposure = maxf(0.2, e.tonemap_exposure - 0.1)
			KEY_EQUAL:
				var e2 := _env()
				if e2:
					e2.tonemap_exposure = minf(3.0, e2.tonemap_exposure + 0.1)
			KEY_H:
				_hint.visible = not _hint.visible
			KEY_ENTER, KEY_KP_ENTER:
				_snap()
		_update_hint()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active or cam == null:
		return
	var mv := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		mv.z -= 1
	if Input.is_key_pressed(KEY_S):
		mv.z += 1
	if Input.is_key_pressed(KEY_A):
		mv.x -= 1
	if Input.is_key_pressed(KEY_D):
		mv.x += 1
	if Input.is_key_pressed(KEY_E):
		mv.y += 1
	if Input.is_key_pressed(KEY_Q):
		mv.y -= 1
	var sp := 24.0 if Input.is_key_pressed(KEY_SHIFT) else 8.0
	cam.rotation = Vector3(_pitch, _yaw, 0)
	cam.global_position += (cam.global_transform.basis * Vector3(mv.x, 0, mv.z) + Vector3(0, mv.y, 0)) * sp * delta
	# 景深对焦：镜头前方地面的距离
	var attrs := cam.attributes as CameraAttributesPractical
	if attrs:
		attrs.dof_blur_far_distance = clampf(cam.global_position.y * 2.5 + 20.0, 15.0, 400.0)


func _snap() -> void:
	var was := _hint.visible
	_hint.visible = false
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_hint.visible = was
	DirAccess.make_dir_recursive_absolute("user://photos")
	var dt := Time.get_datetime_dict_from_system()
	var path := "user://photos/starbay_%04d%02d%02d_%02d%02d%02d.png" % [dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second]
	img.save_png(path)
	TownClient.send({"type": "photo_taken"})
	var s = get_tree().get_first_node_in_group("sfx")
	if s:
		s.play("switch", 0.7)
	var feed := _post_social()
	_hint.text = "✅ 已保存：%s\n（文件位置：%s）\n%s" % [path.get_file(), ProjectSettings.globalize_path(path), feed]


## v79（原 v73）：自由拍照也发布到"星湾圈"——与剧情晒图关卡共用 user://social.json。
## 评分简化：滤镜 / 景深 / 黄昏清晨光线加分；同一游戏小时内重复发布收益递减，防刷粉。
const SOCIAL := "user://social.json"
const COMMENTS := ["这光影绝了！📸", "求机位！", "已设为壁纸", "好看！", "想去这里", "滤镜好有感觉", "星湾真美", "点赞"]
const NAMES := ["苏晴", "刘小满", "王建国", "林晓", "周屿", "小湾", "路过的机器人 R-7", "星湾日报", "匿名网友"]


func _post_social() -> String:
	var soc: Dictionary = FXU.read_json(SOCIAL)
	var h := State.hour_f()
	var score := 40
	if _filter != 0:
		score += 15
	var attrs: CameraAttributesPractical = null
	if cam:
		attrs = cam.attributes as CameraAttributesPractical
	if attrs and attrs.dof_blur_amount >= 0.06:
		score += 10
	if (h >= 5.5 and h <= 8.0) or (h >= 17.0 and h <= 19.5):
		score += 20
	score = clampi(score + randi() % 15, 0, 100)
	var slot := int(float(State.game_t) / 60.0)          # 游戏内小时编号
	var same := int(soc.get("free_slot", -1)) == slot
	var cnt := int(soc.get("free_slot_n", 0)) + 1 if same else 1
	soc["free_slot"] = slot
	soc["free_slot_n"] = cnt
	var gain := int(score * score / 40.0 / cnt) + randi() % 10
	soc["followers"] = int(soc.get("followers", 0)) + gain
	soc["posts"] = int(soc.get("posts", 0)) + 1
	soc["free_posts"] = int(soc.get("free_posts", 0)) + 1
	FXU.write_json(SOCIAL, soc)
	var main: Node = get_tree().current_scene
	FXU.ping(main, "photo_free")
	FXU.stamp_check(main)
	var line := "📱 星湾圈 · %d 分 · 👥 +%d 粉丝（共 %d）" % [score, gain, int(soc["followers"])]
	for i in 2:
		line += "\n💬 %s：%s" % [NAMES[randi() % NAMES.size()], COMMENTS[randi() % COMMENTS.size()]]
	return line


