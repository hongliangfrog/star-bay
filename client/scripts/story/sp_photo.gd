extends "res://scripts/story/set_piece.gd"
## v50 晒图关卡（"网红之路"）：按目标清单拍照，按 构图（目标在画面三分线 / 中心附近）+ 距离 + 时段光线 + 天气 打分，
## 发布到"星湾圈"后 AI 居民评论、粉丝数增长。按 C 拍照（关卡内），拍到全部目标即完成。
## 参数：shots: [{name, at:[x,z,y], r: 目标半径, tip}]   need（默认 = 全部）  s/a/b
## 粉丝总数记 user://social.json（followers / posts），供后续章节与称号使用。

const SOCIAL := "user://social.json"
const COMMENTS_GOOD := ["这光影绝了！📸", "求机位！", "星湾最美的一角被你拍到了", "已设为壁纸", "构图满分，关注了", "这是手机拍的？？"]
const COMMENTS_OK := ["不错哦～", "下次试试黄昏去拍", "好看！", "点赞", "想去这里"]
const COMMENTS_BAD := ["有点糊……", "主体呢？", "再靠近一点更好", "加油～"]
const NAMES := ["苏晴", "刘小满", "王建国", "林晓", "周屿", "小湾", "路过的机器人 R-7", "星湾日报", "匿名网友"]

var _shots: Array = []          # [{name, pos, r, tip, done, marker, score}]
var _need := 0
var _done := 0
var _total := 0
var _flash: ColorRect
var _frame: Control
var _social: Dictionary = {}
var _feed: Label


func _build() -> void:
	_social = FX.read_json(SOCIAL)
	for s in p.get("shots", []):
		var d: Dictionary = s
		var pos := vec(d.get("at", [0, 0, 2]))
		if (d.get("at", []) as Array).size() < 3:
			pos.y = 3.0
		var mk := FX.label(self, "📷 %s" % str(d.get("name", "")), Vector3.ZERO, 56, Color(1.0, 0.85, 1.2), false)
		mk.no_depth_test = true
		mk.global_position = pos + Vector3(0, 3.0, 0)
		_shots.append({"name": d.get("name", ""), "pos": pos, "r": float(d.get("r", 6.0)), "tip": str(d.get("tip", "")),
			"done": false, "marker": mk, "score": 0})
	_need = int(p.get("need", _shots.size()))
	# 取景框 HUD（四角）
	_frame = Control.new()
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.draw.connect(_draw_frame)
	hud.add_child(_frame)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_flash)
	_feed = Label.new()
	_feed.anchor_left = 0.72
	_feed.anchor_right = 0.99
	_feed.anchor_top = 0.3
	_feed.anchor_bottom = 0.8
	_feed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feed.add_theme_font_size_override("font_size", 15)
	_feed.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_feed.add_theme_constant_override("outline_size", 6)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_feed)
	say("C 键拍照 · 目标在画面三分线附近、光线好（清晨 / 黄昏）分数更高", 5.0)


func _draw_frame() -> void:
	var sz := _frame.size
	var m := 40.0
	var L := 50.0
	var c := Color(1, 1, 1, 0.7)
	for corner in [Vector2(m, m), Vector2(sz.x - m, m), Vector2(m, sz.y - m), Vector2(sz.x - m, sz.y - m)]:
		var sx := 1.0 if corner.x < sz.x / 2 else -1.0
		var sy := 1.0 if corner.y < sz.y / 2 else -1.0
		_frame.draw_line(corner, corner + Vector2(L * sx, 0), c, 3.0)
		_frame.draw_line(corner, corner + Vector2(0, L * sy), c, 3.0)
	# 三分线
	var g := Color(1, 1, 1, 0.18)
	for k in [1, 2]:
		_frame.draw_line(Vector2(sz.x * k / 3.0, 0), Vector2(sz.x * k / 3.0, sz.y), g, 1.0)
		_frame.draw_line(Vector2(0, sz.y * k / 3.0), Vector2(sz.x, sz.y * k / 3.0), g, 1.0)


func _key(k: int) -> bool:
	if k == KEY_C:
		_snap()
		return true
	return false


func _score_for(s: Dictionary, cam: Camera3D) -> int:
	var pos: Vector3 = s["pos"]
	if cam.is_position_behind(pos):
		return 0
	var vp := get_viewport().get_visible_rect().size
	var sp := cam.unproject_position(pos)
	if sp.x < 0 or sp.y < 0 or sp.x > vp.x or sp.y > vp.y:
		return 0
	var d := cam.global_position.distance_to(pos)
	# 构图：距离最近的三分点 / 中心
	var best := 1e9
	for fx in [1.0 / 3.0, 0.5, 2.0 / 3.0]:
		for fy in [1.0 / 3.0, 0.5, 2.0 / 3.0]:
			best = minf(best, sp.distance_to(Vector2(vp.x * fx, vp.y * fy)) / vp.y)
	var comp := clampf(1.0 - best * 3.0, 0.0, 1.0) * 40.0
	# 距离：目标半径的 1.5~6 倍最佳
	var r: float = s["r"]
	var dist_s := 30.0 * clampf(1.0 - absf(d - r * 3.0) / (r * 4.0), 0.0, 1.0)
	# 光线：黄金时刻 / 蓝调
	var h := State.hour_f()
	var light := 10.0
	if (h >= 6.0 and h < 8.0) or (h >= 17.0 and h < 19.0):
		light = 20.0
	elif h >= 19.0 or h < 5.0:
		light = 14.0
	var kind := str(State.weather.get("kind", "sunny"))
	var wx: float = {"sunny": 10.0, "cloudy": 6.0, "rain": 8.0, "fog": 9.0, "snow": 10.0, "storm": 4.0}.get(kind, 6.0)
	return int(comp + dist_s + light + wx)


func _snap() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	FX.sfx(self, "click", 0.6)
	var tw := create_tween()
	_flash.color.a = 0.9
	tw.tween_property(_flash, "color:a", 0.0, 0.35)
	var best: Dictionary = {}
	var bs := 0
	for s in _shots:
		if s["done"]:
			continue
		var sc := _score_for(s, cam)
		if sc > bs:
			bs = sc
			best = s
	if best.is_empty() or bs < 25:
		say("画面里没有目标……试着对准标记的地点", 2.0)
		return
	best["done"] = true
	best["score"] = bs
	(best["marker"] as Label3D).modulate = Color(0.6, 1.3, 0.7)
	(best["marker"] as Label3D).text = "✔ %s" % str(best["name"])
	_done += 1
	_total += bs
	# 截图存相册
	_save_photo(str(best["name"]))
	# 社交反馈
	var gain := int(bs * bs / 20.0) + randi() % 30
	_social["followers"] = int(_social.get("followers", 0)) + gain
	_social["posts"] = int(_social.get("posts", 0)) + 1
	FX.write_json(SOCIAL, _social)
	var pool: Array = COMMENTS_GOOD if bs >= 75 else (COMMENTS_OK if bs >= 50 else COMMENTS_BAD)
	var lines := "📱 星湾圈 · 你发布了「%s」  %d 分\n👥 +%d 粉丝（共 %d）\n" % [str(best["name"]), bs, gain, int(_social["followers"])]
	for i in 3:
		lines += "💬 %s：%s\n" % [NAMES[randi() % NAMES.size()], pool[randi() % pool.size()]]
	_feed.text = lines
	big("%d 分" % bs, Color(1.0, 0.9, 0.5) if bs >= 75 else Color.WHITE, 0.8)
	FX.ping(main, "ev:photo")
	if _done >= _need:
		win(_total)


func _save_photo(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://photos")
	img.save_png("user://photos/story_%d_%s.png" % [int(Time.get_unix_time_from_system()), tag.md5_text().substr(0, 6)])


func _extra_status() -> String:
	return "📷 %d / %d   总分 %d   粉丝 %d" % [_done, _need, _total, int(_social.get("followers", 0))]


func _tick(_delta: float) -> void:
	_frame.queue_redraw()


func cleanup() -> void:
	for s in _shots:
		if is_instance_valid(s["marker"]):
			(s["marker"] as Node).queue_free()
	super.cleanup()
