"""建筑正面判断：统计底层（0~35% 高度）贴近四个外立面的顶点数——门、橱窗、台阶、雨棚让正面细节最多。
输出 glTF 坐标（+Z = Blender -Y）。
  blender -b --factory-startup -P tools/blender/front.py -- <file> [...]
"""
import sys

import bpy

for f in sys.argv[sys.argv.index("--") + 1:]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=f)
    pts = []
    for o in bpy.data.objects:
        if o.type == "MESH":
            pts += [o.matrix_world @ v.co for v in o.data.vertices]
    if not pts:
        continue
    gx = [p.x for p in pts]
    gz = [-p.y for p in pts]
    hz = [p.z for p in pts]
    x0, x1, z0, z1, h0, h1 = min(gx), max(gx), min(gz), max(gz), min(hz), max(hz)
    band = 0.18
    cnt = {"+X": 0, "-X": 0, "+Z": 0, "-Z": 0}
    for x, z, h in zip(gx, gz, hz):
        if h > h0 + (h1 - h0) * 0.35:
            continue
        if x > x1 - (x1 - x0) * band:
            cnt["+X"] += 1
        if x < x0 + (x1 - x0) * band:
            cnt["-X"] += 1
        if z > z1 - (z1 - z0) * band:
            cnt["+Z"] += 1
        if z < z0 + (z1 - z0) * band:
            cnt["-Z"] += 1
    best = max(cnt, key=cnt.get)
    print(f"FRONT {f.split('/')[-1]} {best} {cnt}", flush=True)
