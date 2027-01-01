extends Node
## 用户设置（Autoload: Settings）：画质、FPS 显示、音量、服务器地址等，持久化到 user://settings.cfg。

signal changed

const PATH := "user://settings.cfg"
const QUALITY_NAMES := ["低", "中", "高"]
const VERSION := "1.2.0"
## v79 安全模式下不挂载的纯装饰系统（无交互、无存档，跳过不影响主线与收集）
const SAFE_SKIP := ["res://scripts/world/sky_traffic.gd", "res://scripts/world/player_fx.gd"]

var quality: int = 1              # v77：默认中画质（高画质在 GTX 1060 上 5~7fps）
var show_fps: bool = false
var show_names: bool = true
var auto_camera: bool = false
var glass_blur: bool = true
var master_volume: float = 0.8
var server_url: String = "ws://127.0.0.1:8765"
var token: String = ""
var player_name: String = "旅人"
# v14.1 无障碍 / 通用
var shake_scale: float = 1.0      # 镜头震动强度 0~1（晕动症）
var flashes: bool = true          # 闪白 / 闪屏（光敏）
var slowmo: bool = true           # 慢动作 / 顿帧
var subtitle_scale: float = 1.0   # 字幕放大 1.0 / 1.25 / 1.5
var language: String = "zh"       # zh / en
var telemetry: bool = false       # 遥测（默认关闭，只写本地）
var first_run_done: bool = false
# v26：精品美术资产（CC0 套件模型 / PBR 贴图 / 骨骼角色）。关闭后回到全程序化外观（对比 / 排错用）
var kit_art: bool = true
# v74：画风 "toon"（当前卡通风，默认）/ "real"（写实：真人比例角色 + 电影级调色）。设置页 / F7 切换，写实角色缺失时自动回落卡通模型
var art_style: String = "toon"     # v76：用户选定卡通（成熟比例 adult_*）为默认
# v79（1.0）：安全模式——强制低画质、不挂纯装饰系统、关闭街头机器人与氛围小生命。弱机 / 易卡死机器用；重启生效
var safe_mode: bool = OS.has_feature("template")   # 1.2：导出版首次启动默认安全模式（低画质），设置里可关；编辑器运行不变


func _ready() -> void:
	_ensure_audio_buses()
	load_settings()
	var env_tok := OS.get_environment("TOWN_TOKEN")
	if token == "" and env_tok != "":
		token = env_tok
	var env_port := OS.get_environment("TOWN_PORT")
	if env_port != "" and server_url == "ws://127.0.0.1:8765":
		server_url = "ws://127.0.0.1:%s" % env_port
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server="):
			server_url = arg.substr(9)
		elif arg.begins_with("--quality="):
			quality = clampi(int(arg.substr(10)), 0, 2)
		elif arg == "--safe":
			safe_mode = true
	if safe_mode:
		quality = 0
	apply_audio()


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	quality = clampi(int(cf.get_value("video", "quality", quality)), 0, 2)
	show_fps = bool(cf.get_value("video", "show_fps", show_fps))
	show_names = bool(cf.get_value("video", "show_names", show_names))
	auto_camera = bool(cf.get_value("video", "auto_camera", auto_camera))
	glass_blur = bool(cf.get_value("video", "glass_blur", glass_blur))
	master_volume = clampf(float(cf.get_value("audio", "master", master_volume)), 0.0, 1.0)
	server_url = str(cf.get_value("net", "server_url", server_url))
	token = str(cf.get_value("net", "token", token))
	player_name = str(cf.get_value("player", "name", player_name))
	shake_scale = clampf(float(cf.get_value("access", "shake_scale", shake_scale)), 0.0, 1.0)
	flashes = bool(cf.get_value("access", "flashes", flashes))
	slowmo = bool(cf.get_value("access", "slowmo", slowmo))
	subtitle_scale = clampf(float(cf.get_value("access", "subtitle_scale", subtitle_scale)), 1.0, 1.5)
	language = str(cf.get_value("general", "language", language))
	telemetry = bool(cf.get_value("general", "telemetry", telemetry))
	first_run_done = bool(cf.get_value("general", "first_run_done", first_run_done))
	kit_art = bool(cf.get_value("video", "kit_art", kit_art))
	if "--no-kit" in OS.get_cmdline_user_args():
		kit_art = false
	art_style = str(cf.get_value("video", "art_style", art_style))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--art="):
			art_style = arg.substr(6)
	if not (art_style in ["toon", "real"]):
		art_style = "toon"
	safe_mode = bool(cf.get_value("video", "safe_mode", safe_mode))


func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("video", "quality", quality)
	cf.set_value("video", "show_fps", show_fps)
	cf.set_value("video", "show_names", show_names)
	cf.set_value("video", "auto_camera", auto_camera)
	cf.set_value("video", "glass_blur", glass_blur)
	cf.set_value("audio", "master", master_volume)
	cf.set_value("net", "server_url", server_url)
	cf.set_value("net", "token", token)
	cf.set_value("player", "name", player_name)
	cf.set_value("access", "shake_scale", shake_scale)
	cf.set_value("access", "flashes", flashes)
	cf.set_value("access", "slowmo", slowmo)
	cf.set_value("access", "subtitle_scale", subtitle_scale)
	cf.set_value("general", "language", language)
	cf.set_value("general", "telemetry", telemetry)
	cf.set_value("general", "first_run_done", first_run_done)
	cf.set_value("video", "kit_art", kit_art)
	cf.set_value("video", "art_style", art_style)
	cf.set_value("video", "safe_mode", safe_mode)
	cf.save(PATH)


func is_real() -> bool:
	return art_style == "real"


func set_value(key: String, value) -> void:
	set(key, value)
	save_settings()
	if key == "master_volume":
		apply_audio()
	if key == "telemetry" and TownClient:
		TownClient.send({"type": "telemetry_opt", "on": bool(value)})
	changed.emit()


func _ensure_audio_buses() -> void:
	# 预留音频总线：无音频资源时静默
	for bus_name in ["Music", "SFX", "Ambience"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func apply_audio() -> void:
	var idx := AudioServer.get_bus_index("Master")
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(master_volume, 0.0001)))
		AudioServer.set_bus_mute(idx, master_volume <= 0.001)


## 切换渲染器（重启生效）：写入 override.cfg
func set_renderer_forward_plus(on: bool) -> bool:
	var method := "forward_plus" if on else "mobile"
	ProjectSettings.set_setting("rendering/renderer/rendering_method", method)
	return ProjectSettings.save_custom("override.cfg") == OK


func is_forward_plus() -> bool:
	return str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "mobile")) == "forward_plus"
