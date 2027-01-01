"""按"差分"测角色亮度：同一机位两张图（卡通 / 写实），只统计两图差异大的像素（= 角色所在处）在各自图里的平均亮度。
python3 tools/char_lum.py toon.png real.png"""
import sys

import numpy as np
from PIL import Image

a = np.asarray(Image.open(sys.argv[1]).convert("RGB")).astype(np.float32) / 255.0
b = np.asarray(Image.open(sys.argv[2]).convert("RGB")).astype(np.float32) / 255.0
la = 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]
lb = 0.2126 * b[..., 0] + 0.7152 * b[..., 1] + 0.0722 * b[..., 2]
diff = np.abs(a - b).sum(-1)
m = diff > 0.25
print("mask=%.1f%%  toon_char=%.3f  real_char=%.3f  ratio=%.2f  real_dark(<0.1)=%.1f%%" % (
    m.mean() * 100, la[m].mean() if m.any() else 0, lb[m].mean() if m.any() else 0,
    (lb[m].mean() / max(1e-4, la[m].mean())) if m.any() else 0, ((lb < 0.1) & m).sum() / max(1, m.sum()) * 100))
