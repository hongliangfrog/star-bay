#!/usr/bin/env bash
# 截图闭环（v11）：启动服务器（mock LLM）→ 真实 GPU 运行客户端 → 8 机位截图 → 拼总览图 → 与基线对比
# 用法：tools/shot.sh [run_name]        （默认用时间戳）
#       tools/shot.sh --baseline        把本次结果设为基线 shots/baseline/
# 环境变量：GODOT（默认 ~/tools/godot/Godot_v4.7.2-stable_linux.x86_64）、DISPLAY（默认 :1）、PORT（默认 8799）
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
export DISPLAY="${DISPLAY:-:1}"
PORT="${PORT:-8799}"
RUN="${1:-$(date +%Y%m%d_%H%M%S)}"
BASELINE=0
if [[ "$RUN" == "--baseline" ]]; then BASELINE=1; RUN="baseline_$(date +%Y%m%d_%H%M%S)"; fi
OUT="$ROOT/shots/$RUN"
mkdir -p "$OUT"

# 1) 服务器：新世界、固定种子、mock 大模型、不存档
( cd "$ROOT/server" && exec python3 -m town --mock-llm --new --seed 7 --no-save --port "$PORT" --data-dir /tmp/town_shot ) \
  > "$OUT/server.log" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null || true' EXIT
for i in $(seq 1 60); do
  if (echo > "/dev/tcp/127.0.0.1/$PORT") 2>/dev/null; then break; fi
  sleep 0.5
done

# 2) 客户端：窗口 1600x900，高画质，截图巡检
timeout 300 "$GODOT" --path "$ROOT/client" --resolution 1600x900 -- --no-launch \
  --server="ws://127.0.0.1:$PORT" --quality=2 --shot-tour="$RUN" --no-music ${SHOT_ARGS:-} > "$OUT/client.log" 2>&1 || true

# 3) 拼总览图（4×2），每张下方标注机位名
if command -v montage >/dev/null && ls "$OUT"/*.png >/dev/null 2>&1; then
  montage "$OUT"/0*.png -tile 4x2 -geometry 800x450+6+6 -background '#15181d' \
    -fill '#dfe6ee' -pointsize 18 -label '%t' "$OUT/contact.png" 2>/dev/null || true
  echo "总览图：$OUT/contact.png"
fi

# 4) 与基线对比
if [[ $BASELINE -eq 1 ]]; then
  rm -rf "$ROOT/shots/baseline" && cp -r "$OUT" "$ROOT/shots/baseline"
  echo "已设为基线：shots/baseline/"
elif [[ -d "$ROOT/shots/baseline" ]]; then
  python3 "$ROOT/tools/shot_diff.py" "$ROOT/shots/baseline" "$OUT" || true
fi
ln -sfn "$OUT" "$ROOT/shots/latest"
