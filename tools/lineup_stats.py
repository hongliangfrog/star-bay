"""影棚对比图：把与背景色差异大的像素当作角色，统计每个角色（6 列）的平均亮度 / 暗像素比例。
python3 tools/lineup_stats.py shots/lineup_toon.png shots/lineup_real.png"""
import sys

import numpy as np
from PIL import Image

for f in sys.argv[1:]:
    a = np.asarray(Image.open(f).convert("RGB")).astype(np.float32) / 255.0
    h, w, _ = a.shape
    bg = a[int(h * 0.05), int(w * 0.5)]                 # 顶部背景色
    gr = a[int(h * 0.95), int(w * 0.5)]                 # 底部地面色
    lum = 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]
    m = (np.abs(a - bg).sum(-1) > 0.18) & (np.abs(a - gr).sum(-1) > 0.18)
    m[int(h * 0.9):] = False
    cols = []
    x0, x1 = int(w * 0.2), int(w * 0.8)
    for i in range(6):
        sl = slice(x0 + (x1 - x0) * i // 6, x0 + (x1 - x0) * (i + 1) // 6)
        mm = m[:, sl]
        ll = lum[:, sl]
        cols.append("%.2f/%d%%" % (ll[mm].mean() if mm.any() else 0, int((ll[mm] < 0.1).mean() * 100) if mm.any() else 0))
    print("%-18s char_px=%.1f%%  mean=%.3f  dark=%.1f%%  per_char=%s" % (f.split("/")[-1], m.mean() * 100, lum[m].mean(), (lum[m] < 0.1).mean() * 100, " ".join(cols)))
