#!/usr/bin/env python3
"""硬编码颜色检查（v11）：统计客户端脚本里的 Color(...) / Color("#...") 字面量。

- 默认：按文件列出数量，并与白名单比较；超过白名单上限 → 退出码 1
- --update：把当前数量写成新的白名单上限（只允许下降，防止回升）
- 白名单：tools/color_allowlist.json {"文件": 上限}；未登记文件上限为 0
- 豁免：art_style.gd / palette.gd / ui_theme.gd（色板定义本身）；行尾带 `# color-ok` 的行
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "client" / "scripts"
ALLOW = ROOT / "tools" / "color_allowlist.json"
EXEMPT = {"core/art_style.gd", "core/palette.gd", "ui/ui_theme.gd"}
PAT = re.compile(r"\bColor\(\s*(\"#|[0-9.])")


def count() -> dict[str, int]:
    out = {}
    for p in sorted(SRC.rglob("*.gd")):
        rel = p.relative_to(SRC).as_posix()
        if rel in EXEMPT:
            continue
        n = sum(1 for ln in p.read_text(encoding="utf-8").splitlines() if PAT.search(ln) and "color-ok" not in ln)
        if n:
            out[rel] = n
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--update", action="store_true")
    args = ap.parse_args()
    cur = count()
    total = sum(cur.values())
    allow = json.loads(ALLOW.read_text(encoding="utf-8")) if ALLOW.exists() else {}
    if args.update:
        new = {k: min(v, allow.get(k, v)) if allow else v for k, v in cur.items()}
        ALLOW.write_text(json.dumps(new, ensure_ascii=False, indent=1, sort_keys=True), encoding="utf-8")
        print(f"白名单已更新：{len(new)} 个文件，共 {sum(new.values())} 处")
        return 0
    over = {k: (v, allow.get(k, 0)) for k, v in cur.items() if v > allow.get(k, 0)}
    for k, v in sorted(cur.items(), key=lambda x: -x[1])[:25]:
        print(f"{v:5d}  {k}")
    print(f"合计 {total} 处硬编码颜色（目标 < 50）")
    if over:
        print("\n超出白名单（新增了硬编码颜色，请改用 ArtStyle.pick() / Palette 语义色）：")
        for k, (v, a) in over.items():
            print(f"  {k}: {v} > {a}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
