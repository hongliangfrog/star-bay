extends Node
## 本地服务器自动拉起（v11，v10 遗留）：
##   客户端启动后若连不上本地服务器（ws://127.0.0.1:*），自动在后台启动：
##     1) 单机版：可执行文件同目录的 starbay_server(.exe)（tools/package.py 产物）
##     2) 开发环境：仓库 server/ 下 `python3 -m town --mock-llm`
##   退出游戏时结束由自己拉起的进程。
##   关闭：命令行 --no-launch，或 server_url 不是本机地址时不启动。

var pid := -1
var _tried := false


func _ready() -> void:
	if "--no-launch" in OS.get_cmdline_user_args():
		return
	var url := Settings.server_url
	if not (url.contains("127.0.0.1") or url.contains("localhost")):
		return
	# 给正常连接 2 秒；仍未连上再拉起
	get_tree().create_timer(2.0).timeout.connect(_check)


func _check() -> void:
	if State.ready_world or _tried:
		return
	_tried = true
	var port := Settings.server_url.get_slice(":", 2).to_int()
	if port <= 0:
		port = 8765
	var exe_dir := OS.get_executable_path().get_base_dir()
	var bin := exe_dir.path_join("../starbay_server" + (".exe" if OS.get_name() == "Windows" else ""))
	# v79：不再强制 --mock-llm。服务器自己按 .env / settings.json 判断：配了大模型就用，没配自动回落 Mock。
	# 想强制零成本可用命令行 --mock-llm（客户端参数原样透传）。
	# 把自己的进程号交给服务器：客户端被强退 / 崩溃时服务器自己存档退出（_notification 里的 kill 只在正常关闭时执行）
	var args := PackedStringArray(["--port", str(port), "--parent-pid", str(OS.get_process_id())])
	if "--mock-llm" in OS.get_cmdline_user_args():
		args.append("--mock-llm")
	if FileAccess.file_exists(bin):
		args.append_array(["--content-dir", exe_dir.path_join("../content"), "--data-dir", exe_dir.path_join("../saves")])
		pid = OS.create_process(bin, args)
	else:
		var repo := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
		var srv := repo.path_join("server")
		if not DirAccess.dir_exists_absolute(srv):
			return
		var py := "python" if OS.get_name() == "Windows" else "python3"
		# 在 server/ 目录里运行 -m town（通过 -c 切换工作目录，避免依赖 shell）
		var code := "import os,sys,runpy; os.chdir(r'%s'); sys.path.insert(0, r'%s'); sys.argv=['town'] + sys.argv[1:]; runpy.run_module('town', run_name='__main__')" % [srv, srv]
		var full := PackedStringArray(["-c", code])
		full.append_array(args)
		pid = OS.create_process(py, full)
	if pid > 0:
		State.toast.emit("正在启动本地小镇服务器……", "info")
		print("[launcher] 已拉起本地服务器 pid=", pid)
		# 让网络层重连
		get_tree().create_timer(2.5).timeout.connect(func():
			if not State.ready_world:
				TownClient.reconnect())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if pid > 0 and OS.is_process_running(pid):
			OS.kill(pid)
			pid = -1
