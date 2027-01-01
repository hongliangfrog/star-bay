"""批量打印模型尺寸（Blender 坐标：x 宽、y 深、z 高）。
  blender -b --factory-startup -P tools/blender/dims.py -- <file_or_dir> [...]
"""
import sys
from pathlib import Path

import bpy
from mathutils import Vector

paths = []
for a in sys.argv[sys.argv.index("--") + 1:]:
    p = Path(a)
    paths += sorted(p.rglob("*.gl*")) if p.is_dir() else [p]
for p in paths:
    if p.suffix not in (".glb", ".gltf"):
        continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    try:
        bpy.ops.import_scene.gltf(filepath=str(p))
    except Exception as e:  # noqa: BLE001
        print("DIM", p.name, "ERR", e, flush=True)
        continue
    lo = Vector((1e9,) * 3)
    hi = Vector((-1e9,) * 3)
    tris = 0
    for o in bpy.data.objects:
        if o.type != "MESH":
            continue
        tris += sum(len(f.vertices) - 2 for f in o.data.polygons)
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    s = hi - lo
    print(f"DIM {p.name} {s.x:.2f} {s.y:.2f} {s.z:.2f} tris={tris} mats={[m.name for m in bpy.data.materials]}", flush=True)
