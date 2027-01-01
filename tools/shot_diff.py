#!/usr/bin/env python3
"""截图回归（v11）：逐机位比较基线与本次截图，输出 SSIM、主色偏移，并生成前后对比图。

用法：python3 tools/shot_diff.py shots/baseline shots/<run> [--threshold 0.92]
退出码：有机位低于阈值 → 1（可用于 CI 报警）
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import uniform_filter


def load(p: Path, size=(800, 450)) -> np.ndarray:
    return np.asarray(Image.open(p).convert("RGB").resize(size, Image.BILINEAR), dtype=np.float64) / 255.0


def ssim(a: np.ndarray, b: np.ndarray) -> float:
    """灰度 SSIM（7×7 均值窗）。"""
    ga = a @ [0.299, 0.587, 0.114]
    gb = b @ [0.299, 0.587, 0.114]
    c1, c2 = 0.01 ** 2, 0.03 ** 2
    mu_a, mu_b = uniform_filter(ga, 7), uniform_filter(gb, 7)
    va = uniform_filter(ga * ga, 7) - mu_a ** 2
    vb = uniform_filter(gb * gb, 7) - mu_b ** 2
    cov = uniform_filter(ga * gb, 7) - mu_a * mu_b
    m = ((2 * mu_a * mu_b + c1) * (2 * cov + c2)) / ((mu_a ** 2 + mu_b ** 2 + c1) * (va + vb + c2))
    return float(m.mean())


def stats(img: np.ndarray) -> dict:
    lum = img @ [0.299, 0.587, 0.114]
    mx, mn = img.max(axis=2), img.min(axis=2)
    sat = np.where(mx > 1e-6, (mx - mn) / np.maximum(mx, 1e-6), 0)
    return {"lum": float(lum.mean()), "contrast": float(lum.std()), "sat": float(sat.mean()),
            "rgb": [round(float(x), 3) for x in img.reshape(-1, 3).mean(axis=0)]}


def side_by_side(a: Path, b: Path, out: Path, label: str) -> None:
    ia, ib = Image.open(a).convert("RGB"), Image.open(b).convert("RGB")
    w, h = 800, 450
    ia, ib = ia.resize((w, h)), ib.resize((w, h))
    canvas = Image.new("RGB", (w * 2 + 18, h + 40), (21, 24, 29))
    canvas.paste(ia, (6, 34))
    canvas.paste(ib, (w + 12, 34))
    d = ImageDraw.Draw(canvas)
    d.text((10, 8), "基线 baseline", fill=(200, 210, 220))
    d.text((w + 16, 8), f"本次 current   {label}", fill=(200, 210, 220))
    canvas.save(out)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("base")
    ap.add_argument("cur")
    ap.add_argument("--threshold", type=float, default=0.92)
    args = ap.parse_args()
    base, cur = Path(args.base), Path(args.cur)
    diff_dir = cur / "diff"
    diff_dir.mkdir(exist_ok=True)
    report, bad = [], 0
    for pc in sorted(cur.glob("0*.png")):
        pb = base / pc.name
        if not pb.exists():
            continue
        a, b = load(pb), load(pc)
        s = ssim(a, b)
        sa, sb = stats(a), stats(b)
        flag = s < args.threshold
        bad += flag
        label = f"SSIM {s:.3f}" + ("  ⚠ 变化较大" if flag else "")
        side_by_side(pb, pc, diff_dir / pc.name, label)
        report.append({"id": pc.stem, "ssim": round(s, 4), "changed": flag,
                       "d_lum": round(sb["lum"] - sa["lum"], 3), "d_sat": round(sb["sat"] - sa["sat"], 3),
                       "d_contrast": round(sb["contrast"] - sa["contrast"], 3), "base": sa, "cur": sb})
    (cur / "diff.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    for r in report:
        mark = "⚠" if r["changed"] else "✓"
        print(f"{mark} {r['id']:<18} SSIM {r['ssim']:.3f}  亮度 {r['d_lum']:+.3f}  饱和 {r['d_sat']:+.3f}  对比 {r['d_contrast']:+.3f}")
    print(f"对比图：{diff_dir}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
