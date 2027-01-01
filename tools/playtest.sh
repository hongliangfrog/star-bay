#!/usr/bin/env bash
# 1.2 自动试玩：新玩家（全新用户数据，首启须知会出现）按主线走一遍 + 第二天晨报 / 邀约，逐步截图。
# 用法：tools/playtest.sh <输出目录> [mock|local]   报告：<输出目录>/report.json，截图 NN_*.png
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
OUT="$(realpath -m "${1:?输出目录}")"; MODE="${2:-mock}"
PORT="${PORT:-8792}"
export DISPLAY="${DISPLAY:-:1}"
rm -rf "$OUT"; mkdir -p "$OUT/userdata" "$OUT/data"
ARGS=(--new --seed 7 --no-save --port "$PORT" --data-dir "$OUT/data")
[ "$MODE" = mock ] && ARGS+=(--mock-llm)
( cd "$ROOT/server" && TOWN_DEBUG=1 LLM_SETTINGS_JSON=/nonexistent exec python3 -m town "${ARGS[@]}" ) > "$OUT/server.log" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null; wait $SRV 2>/dev/null' EXIT
for _ in $(seq 1 60); do grep -q "WebSocket 服务已启动" "$OUT/server.log" && break; sleep 1; done
XDG_DATA_HOME="$OUT/userdata" timeout "${PLAYTEST_TIMEOUT:-1200}" "$GODOT" --path "$ROOT/client" --resolution 1600x900 -- \
  --no-launch --server="ws://127.0.0.1:$PORT" --quality=1 --no-music --playtest --playtest-out="$OUT" ${PLAYTEST_ARGS:-} > "$OUT/client.log" 2>&1
CODE=$?
grep -E '\[PLAYTEST\]|\[AUDIT\]|\[PROBE\]' "$OUT/client.log"
echo "SCRIPT ERROR: $(grep -c 'SCRIPT ERROR' "$OUT/client.log")  服务器 Traceback: $(grep -c Traceback "$OUT/server.log")  退出码: $CODE"
exit $CODE
