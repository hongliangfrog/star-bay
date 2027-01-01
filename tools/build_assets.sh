#!/usr/bin/env bash
# 生成全部自产资产（v11）：Blender 脚本 → client/assets/models/*.glb，并重新导入 Godot 工程。
# 用法：tools/build_assets.sh [buildings|props|characters]（默认全部）
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLENDER="${BLENDER:-blender}"
GODOT="${GODOT:-$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
WHAT="${1:-all}"
[[ "$WHAT" == all || "$WHAT" == buildings ]] && "$BLENDER" -b --factory-startup -P "$ROOT/tools/blender/kit_building.py"
[[ "$WHAT" == all || "$WHAT" == props ]] && "$BLENDER" -b --factory-startup -P "$ROOT/tools/blender/kit_props.py"
[[ "$WHAT" == all || "$WHAT" == characters ]] && "$BLENDER" -b --factory-startup -P "$ROOT/tools/blender/char_base.py"
# v29：2056 人机共生机器人高精度模型（存在即被 props_lib 优先使用；不跑也不影响游戏，走程序化版本）
[[ "$WHAT" == all || "$WHAT" == robots ]] && "$BLENDER" -b --factory-startup -P "$ROOT/tools/blender/robots_2056.py" -- "$ROOT/client/assets/models/robots"
# v35：节庆与地标精修件（灯笼 / 集市摊位 / 花拱门 / 城堡垛口 / 多立克柱 / 铸铁长椅）
[[ "$WHAT" == all || "$WHAT" == props_v35 ]] && "$BLENDER" -b --factory-startup -P "$ROOT/tools/blender/props_v35.py" -- "$ROOT/client/assets/models/props_v35"
echo "导入 Godot……"
timeout 300 "$GODOT" --headless --path "$ROOT/client" --import > /dev/null 2>&1 || true
ls -la "$ROOT/client/assets/models"/*/ 2>/dev/null
