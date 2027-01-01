"""截图亮度统计：python3 tools/lum_stats.py <png> [...]
输出 全图 / 中心 40% 区域 的平均亮度、暗像素（<0.08）占比——用于判断角色是否"发黑"。"""
import sys

import numpy as np
from PIL import Image

for f in sys.argv[1:]:
    a = np.asarray(Image.open(f).convert("RGB")).astype(np.float32) / 255.0
    lum = 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]
    h, w = lum.shape
    c = lum[int(h * 0.3):int(h * 0.7), int(w * 0.3):int(w * 0.7)]
    print("%s  all=%.3f  center=%.3f  dark_center=%.1f%%" % (f.split("/")[-1], lum.mean(), c.mean(), (c < 0.08).mean() * 100))
