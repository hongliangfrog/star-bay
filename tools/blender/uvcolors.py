"""统计模型各面在贴图上采样到的颜色（按面积加权），并区分朝上 / 竖直面。用于识别"窗玻璃"色。
  blender -b --factory-startup -P tools/blender/uvcolors.py -- <colormap.png> <model> [...]
"""
import sys
from collections import Counter

import bpy

args = sys.argv[sys.argv.index("--") + 1:]
img = bpy.data.images.load(args[0])
W, H = img.size
px = list(img.pixels)


def color(u, v):
    x = min(W - 1, max(0, int(u * W)))
    y = min(H - 1, max(0, int(v * H)))
    i = (y * W + x) * 4
    return "#%02x%02x%02x" % tuple(int(px[i + k] * 255) for k in range(3))


for f in args[1:]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    img = bpy.data.images.load(args[0])
    bpy.ops.import_scene.gltf(filepath=f)
    vert = Counter()
    for o in bpy.data.objects:
        if o.type != "MESH" or not o.data.uv_layers:
            continue
        uv = o.data.uv_layers.active.data
        for p in o.data.polygons:
            us = [uv[li].uv for li in p.loop_indices]
            u = sum(a.x for a in us) / len(us)
            v = sum(a.y for a in us) / len(us)
            if abs(p.normal.z) < 0.3:
                vert[color(u, v)] += p.area
    tot = sum(vert.values()) or 1
    print("UVC", f.split("/")[-1], [(c, round(a / tot, 3)) for c, a in vert.most_common(8)], flush=True)
