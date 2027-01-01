"""判断模型朝向：打印高处顶点（靠背 / 床头）在 glTF 坐标里的 z 偏向。
  blender -b --factory-startup -P tools/blender/facing.py -- <file> [...]
glTF: +Z = Blender -Y。输出 back_z > 0 表示靠背在 +Z 一侧（人面朝 -Z）。
"""
import sys

import bpy
from mathutils import Vector

for f in sys.argv[sys.argv.index("--") + 1:]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=f)
    pts = []
    for o in bpy.data.objects:
        if o.type == "MESH":
            pts += [o.matrix_world @ v.co for v in o.data.vertices]
    if not pts:
        continue
    zmax = max(p.z for p in pts)
    zmin = min(p.z for p in pts)
    top = [p for p in pts if p.z > zmin + (zmax - zmin) * 0.75]
    cy = sum(p.y for p in pts) / len(pts)
    ty = sum(p.y for p in top) / len(top)
    print(f"FACE {f.split('/')[-1]} back_z={-(ty - cy):+.3f}", flush=True)
