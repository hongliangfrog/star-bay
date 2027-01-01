#!/usr/bin/env bash
# 冒烟测试（v23）：起一个独立的 Mock 服务器（不写存档）→ 客户端 --smoke 自动走完各模式 → 汇总报告与脚本错误。
# 用法：tools/smoke.sh [social|adventure]   需要显示器（DISPLAY，默认 :1）；退出码：有失败步骤或脚本错误 → 1
#   social（默认）：1.2 社交版配置（冒险线停放，skate/rush/invasion/realm 记 SKIP）
#   adventure：打开冒险线（服务器 TOWN_FEATURES、客户端 --features），跑全部 7 步，确认停放的代码没坏
set -uo pipefail
SUITE="${1:-social}"
FEAT_ARG=""
if [[ "$SUITE" == "adventure" ]]; then
  export TOWN_FEATURES="adventure=1,saga_2056=1"
  FEAT_ARG="--features=adventure=1,saga_2056=1"
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
PORT="${SMOKE_PORT:-8797}"
TMP="$(mktemp -d)"
export DISPLAY="${DISPLAY:-:1}"

( cd "$ROOT/server" && exec python3 -m town --mock-llm --new --no-save --port "$PORT" --data-dir "$TMP/data" ) >"$TMP/server.log" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null; wait $SRV 2>/dev/null' EXIT
for _ in $(seq 1 60); do
  grep -q "WebSocket 服务已启动" "$TMP/server.log" && break
  sleep 1
done

timeout ${SMOKE_TIMEOUT:-300} "$GODOT" ${GODOT_FLAGS:-} --path "$ROOT/client" -- --no-launch --server="ws://127.0.0.1:$PORT" --smoke $FEAT_ARG ${SMOKE_ARGS:-} >"$TMP/client.log" 2>&1
CODE=$?

echo "===== 步骤（$SUITE 套）====="
grep '\[SMOKE\]' "$TMP/client.log" || echo "（没有步骤输出，客户端可能启动即崩溃）"
ERRS=$(grep -E -A2 'SCRIPT ERROR|^ERROR' "$TMP/client.log" | grep -vE 'ALSA|pulse|audio|Vulkan|vk_|XInput|ICD' | head -60)
if [[ -n "$ERRS" ]]; then
  echo "===== 客户端错误 ====="
  echo "$ERRS"
  CODE=1
fi
SERR=$(grep -E 'Traceback|ERROR' "$TMP/server.log" | head -20)
if [[ -n "$SERR" ]]; then
  echo "===== 服务器错误 ====="
  echo "$SERR"
  grep -A12 'Traceback' "$TMP/server.log" | head -60
  CODE=1
fi
FAILS=$(grep -c '\[SMOKE\].*FAIL' "$TMP/client.log")
[[ "$FAILS" -gt 0 ]] && CODE=1
echo "报告：$ROOT/shots/smoke.json   日志：$TMP"
exit $CODE
