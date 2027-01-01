#!/usr/bin/env bash
# 性能巡航（v11）：固定路线飞行 N 秒（默认 60），输出平均帧 / 1% 低帧 / Draw Call → shots/perf.json
# 验收：GTX 1060 中画质平均 ≥ 60、1% 低帧 ≥ 45
# 用法：tools/perf.sh [秒数] [画质 0/1/2]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
export DISPLAY="${DISPLAY:-:1}"
PORT="${PORT:-8798}"
SECS="${1:-60}"
Q="${2:-1}"
mkdir -p "$ROOT/shots"
( cd "$ROOT/server" && exec python3 -m town --mock-llm --new --seed 7 --no-save --port "$PORT" --data-dir /tmp/town_perf ) \
  > "$ROOT/shots/perf_server.log" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 60); do (echo > "/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && break; sleep 0.5; done
timeout $((SECS + 120)) "$GODOT" --path "$ROOT/client" --resolution 1600x900 -- --no-launch \
  --server="ws://127.0.0.1:$PORT" --quality="$Q" --perf="$SECS" --no-music ${PERF_ARGS:-} > "$ROOT/shots/perf_client.log" 2>&1 || true
python3 -c "import json;d=json.load(open('$ROOT/shots/perf.json'));print(('✓ 通过' if d['pass'] else '✗ 未达标'), f\"平均 {d['avg_fps']:.1f} fps  1%低帧 {d['low1_fps']:.1f}  峰值DrawCall {d['peak_draw_calls']:.0f}  {d['gpu']}\")"
