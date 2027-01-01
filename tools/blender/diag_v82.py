"""v82 调试：对比 glb 内各网格世界包围盒 vs 绑定骨 rest 位置，定位刚性绑骨偏移。
用法：blender -b -P tools/blender/diag_v82.py -- <glb路径>
"""
import sys
from pathlib import Path

import bpy
import mathutils

argv = sys.argv[sys.argv.index("--") + 1:]
GLB = Path(argv[0])

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(GLB))

rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
print("RIG", rig.name, "scale", tuple(rig.scale))
print("--- bones (head in armature space, world) ---")
for b in rig.data.bones:
    if b.name.lower() in ("hips", "spine", "chest", "neck", "head",
                          "upperarm.l", "upperarm.r", "hand.l", "hand.r",
                          "upperleg.l", "lowerleg.l", "foot.l", "foot.r"):
        h_world = rig.matrix_world @ b.head_local
        print(f"  {b.name:16s} head=({h_world.x:.3f},{h_world.y:.3f},{h_world.z:.3f})")

print("--- meshes: world bbox z-range / x-range ---")
for o in sorted(bpy.data.objects, key=lambda x: x.name):
    if o.type != "MESH":
        continue
    cs = [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
    xs = [c.x for c in cs]; ys = [c.y for c in cs]; zs = [c.z for c in cs]
    par = o.parent.name if o.parent else "-"
    mods = [m.type for m in o.modifiers]
    print(f"  {o.name:22s} x=({min(xs):+.2f},{max(xs):+.2f}) y=({min(ys):+.2f},{max(ys):+.2f}) z=({min(zs):+.2f},{max(zs):+.2f}) parent={par} mods={mods}")
