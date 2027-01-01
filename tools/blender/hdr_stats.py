"""HDRI 亮度统计（上半球平均、地平线附近、峰值），用于校准天空着色器能量。
  blender -b --factory-startup -P tools/blender/hdr_stats.py -- a.hdr b.hdr
"""
import sys

import bpy

for f in sys.argv[sys.argv.index("--") + 1:]:
    img = bpy.data.images.load(f)
    w, h = img.size
    px = img.pixels[:]
    def avg(y0, y1):
        s = [0.0, 0.0, 0.0]
        n = 0
        for y in range(y0, y1, 4):
            for x in range(0, w, 8):
                i = (y * w + x) * 4
                for k in range(3):
                    s[k] += px[i + k]
                n += 1
        return [round(v / max(n, 1), 3) for v in s]
    # Blender 图像原点在左下：上半球 = y 从 h/2 到 h
    print("HDR", f.split("/")[-1], "size", w, h, "sky", avg(h // 2, h), "horizon", avg(h // 2, h // 2 + h // 12), "ground", avg(0, h // 2), flush=True)
