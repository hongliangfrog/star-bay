#!/usr/bin/env bash
# 脚本编译检查（v11）：headless 导入工程，输出所有 GDScript 解析 / 编译错误（带文件与行号）。
# v82：追加第二段 compile_all——import 不覆盖运行期才 load 的脚本，全量 load 堆起来检查。
# 用法：tools/check_scripts.sh      退出码：有错误 → 1
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
OUT=$(timeout 180 "$GODOT" --headless --path "$ROOT/client" --import 2>&1 | tr -d '\r')
ERR=$(echo "$OUT" | grep -E -A1 'SCRIPT ERROR|Parse Error|Compile Error' | grep -E 'Error|at: ' | sed 's/^ *//' | paste -sd'\n' -)
if [[ -n "$ERR" ]]; then
  echo "$ERR" | awk '/Error/{e=$0; next} /at: /{print $0 "\n    " e "\n"}' | sort -u | head -80
  exit 1
fi
# v82 第二段：全量强制编译（res://scripts + res://scenes 每个 .gd 都 load）
OUT2=$(timeout 300 "$GODOT" --headless --path "$ROOT/client" --script res://scripts/debug/compile_all.gd 2>&1 | tr -d '\r')
if echo "$OUT2" | grep -qE 'COMPILE FAIL|Parse Error|Compile Error'; then
  echo "$OUT2" | grep -E 'COMPILE FAIL|Parse Error|Compile Error|SCRIPT ERROR|at: ' | sed 's/^ *//' | sort -u | head -80
  exit 1
fi
echo "✓ 所有脚本编译通过（import + compile_all）"
