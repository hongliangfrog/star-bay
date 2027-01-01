#!/usr/bin/env bash
# 录屏检查（v11）：录制游戏窗口 N 秒（默认 10），并按 30fps 抽帧，用于检查动画硬切 / 镜头抖动。
# 用法：先手动运行游戏并进入生活模式，然后：tools/rec.sh [秒数] [名字]
# 输出：shots/rec/<名字>.mp4 + shots/rec/<名字>_frames/*.png + 帧间差异曲线 <名字>_jerk.txt
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SECS="${1:-10}"
NAME="${2:-rec_$(date +%H%M%S)}"
export DISPLAY="${DISPLAY:-:1}"
OUT="$ROOT/shots/rec"
mkdir -p "$OUT/${NAME}_frames"

# 找到 Godot 窗口几何（找不到时录全屏）
GEOM=""
if command -v xdotool >/dev/null; then
  WID=$(xdotool search --name "数字小镇" | head -1 || true)
  if [[ -n "$WID" ]]; then
    eval "$(xdotool getwindowgeometry --shell "$WID")"
    GEOM="-video_size ${WIDTH}x${HEIGHT} -i ${DISPLAY}+${X},${Y}"
  fi
fi
[[ -z "$GEOM" ]] && GEOM="-i ${DISPLAY}"

ffmpeg -y -loglevel error -f x11grab -framerate 60 $GEOM -t "$SECS" -c:v libx264 -preset veryfast -crf 18 "$OUT/$NAME.mp4"
ffmpeg -y -loglevel error -i "$OUT/$NAME.mp4" -vf fps=30,scale=640:-1 "$OUT/${NAME}_frames/%04d.png"

# 帧间差异：突变（硬切 / 跳帧 / 镜头抖动）会表现为尖峰
python3 - "$OUT/${NAME}_frames" "$OUT/${NAME}_jerk.txt" <<'PY'
import sys, numpy as np
from pathlib import Path
from PIL import Image
fr = sorted(Path(sys.argv[1]).glob("*.png"))
prev, diffs = None, []
for f in fr:
    a = np.asarray(Image.open(f).convert("L"), dtype=np.float32) / 255
    if prev is not None:
        diffs.append(float(np.abs(a - prev).mean()))
    prev = a
d = np.array(diffs) if diffs else np.zeros(1)
med = float(np.median(d)); spikes = [i + 1 for i, x in enumerate(d) if x > med * 3.5 and x > 0.02]
Path(sys.argv[2]).write_text("\n".join(f"{i+1}\t{x:.4f}" for i, x in enumerate(d)), encoding="utf-8")
print(f"帧数 {len(fr)}  帧间差中位数 {med:.4f}  疑似突变帧 {spikes[:20]}")
PY
echo "录屏：$OUT/$NAME.mp4"
