#!/usr/bin/env bash
# 星湾 1.0 一键启动（开发机）：客户端会通过 ServerLauncher 自动拉起本地服务器。
# 用法：./start.sh            正常启动（默认中画质）
#       ./start.sh --safe     安全模式（低画质 + 关闭装饰系统；易卡死机器推荐）
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
GODOT="${GODOT:-$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
exec "$GODOT" --path "$ROOT/client" -- "$@"
