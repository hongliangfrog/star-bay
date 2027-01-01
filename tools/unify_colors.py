#!/usr/bin/env python3
"""色板统一（v11）：把 GDScript 里的 Color(...) 字面量吸附到 ArtStyle.SW 命名色板。

规则
- 解析 Color(r, g, b[, a]) 与 Color("#rrggbb[aa]")（仅数字 / 十六进制字面量；带变量的不动）
- 在 CIE Lab 空间找最近的色板色；ΔE ≤ 阈值（默认 18）才替换，太远的保留并报告（需要人工判断）
- 发光强度 > 1 的 HDR 颜色（分量 > 1）不替换
- 透明度保留：Color(1, 1, 1, 0.5) → ArtStyle.sw("white", 0.5)
- 豁免文件：色板定义本身（art_style / palette / ui_theme）；行尾有 `# color-ok` 的行
- 需要常量表达式的位置（const / 默认参数 / match 分支）不替换（ArtStyle.sw() 不是常量）

用法
  python3 tools/unify_colors.py            # 预览（dry-run）：列出每个文件可替换数量
  python3 tools/unify_colors.py --apply    # 执行替换，并自动补 const ArtStyle := preload(...)
  python3 tools/unify_colors.py --apply --max-de 12 client/scripts/world/zoo.gd
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "client" / "scripts"
ART = SRC / "core" / "art_style.gd"
EXEMPT = {"core/art_style.gd", "core/palette.gd", "ui/ui_theme.gd"}
PRELOAD = 'const ArtStyle := preload("res://scripts/core/art_style.gd")'

NUM = r"-?\d+(?:\.\d+)?"
PAT_NUM = re.compile(rf"\bColor\(\s*({NUM})\s*,\s*({NUM})\s*,\s*({NUM})\s*(?:,\s*({NUM})\s*)?\)")
PAT_HEX = re.compile(r'\bColor\(\s*"#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?"\s*(?:,\s*(' + NUM + r')\s*)?\)')


def load_swatches() -> dict[str, tuple[float, float, float]]:
    txt = ART.read_text(encoding="utf-8")
    block = txt[txt.index("const SW := {"): txt.index("}", txt.index("const SW := {"))]
    out = {}
    for name, hx in re.findall(r'"([a-z_]+)":\s*Color\("#([0-9a-fA-F]{6})"\)', block):
        out[name] = tuple(int(hx[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return out


def _lin(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lab(rgb) -> tuple[float, float, float]:
    r, g, b = (_lin(max(0.0, min(1.0, x))) for x in rgb)
    x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883

    def f(t):
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
    fx, fy, fz = f(x), f(y), f(z)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def nearest(rgb, sw_lab) -> tuple[str, float]:
    L = lab(rgb)
    best, bd = "", 1e9
    for n, l2 in sw_lab.items():
        d = sum((a - b) ** 2 for a, b in zip(L, l2)) ** 0.5
        if d < bd:
            best, bd = n, d
    return best, bd


def const_context(line: str) -> bool:
    s = line.lstrip()
    if s.startswith("@export"):
        return True
    # 函数签名里的默认参数
    if s.startswith(("func ", "static func ")):
        return True
    return False


def process(p: Path, sw_lab, max_de: float, apply: bool) -> tuple[int, int, list]:
    lines = p.read_text(encoding="utf-8").split("\n")
    rep = skip = 0
    far = []
    in_const = False
    for i, line in enumerate(lines):
        st = line.lstrip()
        if st.startswith("const ") and ("[" in st or "{" in st) and not st.rstrip().endswith(("]", "}")):
            in_const = True
        elif in_const and st.rstrip().endswith(("]", "}")):
            in_const = False
            const_line = True
        else:
            const_line = False
        # const 上下文：只能用常量表达式 → ArtStyle.SW["name"]（无透明度）；带透明度的保留
        is_const = st.startswith("const ") or in_const or const_line
        if "color-ok" in line or const_context(line):
            continue

        def sub_num(m):
            nonlocal rep, skip
            r, g, b = float(m.group(1)), float(m.group(2)), float(m.group(3))
            a = m.group(4)
            if max(r, g, b) > 1.0 or min(r, g, b) < 0.0:
                skip += 1
                return m.group(0)
            name, d = nearest((r, g, b), sw_lab)
            if d > max_de:
                far.append((i + 1, m.group(0), name, round(d, 1)))
                skip += 1
                return m.group(0)
            has_a = a is not None and float(a) < 0.999
            if is_const:
                if has_a:
                    skip += 1
                    return m.group(0)
                rep += 1
                return f'ArtStyle.SW["{name}"]'
            rep += 1
            return f'ArtStyle.sw("{name}", {a})' if has_a else f'ArtStyle.sw("{name}")'

        def sub_hex(m):
            nonlocal rep, skip
            hx = m.group(1)
            rgb = tuple(int(hx[k:k + 2], 16) / 255 for k in (0, 2, 4))
            a = int(m.group(2), 16) / 255 if m.group(2) else (float(m.group(3)) if m.group(3) else 1.0)
            name, d = nearest(rgb, sw_lab)
            if d > max_de:
                far.append((i + 1, m.group(0), name, round(d, 1)))
                skip += 1
                return m.group(0)
            if is_const:
                if a < 0.999:
                    skip += 1
                    return m.group(0)
                rep += 1
                return f'ArtStyle.SW["{name}"]'
            rep += 1
            return f'ArtStyle.sw("{name}", {round(a, 3)})' if a < 0.999 else f'ArtStyle.sw("{name}")'

        new = PAT_HEX.sub(sub_hex, PAT_NUM.sub(sub_num, line))
        lines[i] = new
    if apply and rep:
        txt = "\n".join(lines)
        if "const ArtStyle" not in txt:
            # 插在第一条 const / preload 之前（extends 与 ## 文档注释之后）
            idx = 0
            for k, ln in enumerate(lines):
                if ln.startswith(("extends", "class_name", "##", "@tool")) or ln.strip() == "":
                    idx = k + 1
                    continue
                break
            lines.insert(idx, PRELOAD)
            txt = "\n".join(lines)
        p.write_text(txt, encoding="utf-8")
    return rep, skip, far


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="*")
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--max-de", type=float, default=18.0)
    ap.add_argument("--show-far", action="store_true")
    args = ap.parse_args()
    sw = load_swatches()
    sw_lab = {n: lab(c) for n, c in sw.items()}
    files = [Path(f).resolve() for f in args.files] if args.files else sorted(SRC.rglob("*.gd"))
    tot_r = tot_s = 0
    for p in files:
        rel = p.relative_to(SRC).as_posix()
        if rel in EXEMPT:
            continue
        r, s, far = process(p, sw_lab, args.max_de, args.apply)
        if r or s:
            print(f"{rel:<40} 替换 {r:3d}   保留 {s:3d}")
        if args.show_far:
            for ln, orig, name, d in far[:8]:
                print(f"      L{ln}: {orig}  → 最近 {name}（ΔE {d}）")
        tot_r += r
        tot_s += s
    print(f"\n合计：替换 {tot_r}，保留 {tot_s}（{'已写入' if args.apply else '预览，未写入；加 --apply 执行'}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
