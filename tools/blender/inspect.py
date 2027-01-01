"""检查一个 glb：对象 / 骨骼 / 动作 / 尺寸。用法：blender -b --factory-startup -P tools/blender/inspect.py -- <file.glb>"""
import sys
import time

import bpy

path = sys.argv[sys.argv.index("--") + 1]
t0 = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=path)
print("IMPORT_S", round(time.time() - t0, 1), flush=True)
for o in bpy.data.objects:
    print("OBJ", o.name, o.type, tuple(round(v, 3) for v in o.dimensions), o.parent.name if o.parent else "", flush=True)
print("ACTIONS", len(bpy.data.actions), sorted(a.name for a in bpy.data.actions), flush=True)
arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
if arms:
    print("BONES", len(arms[0].data.bones), [b.name for b in arms[0].data.bones], flush=True)
print("MATS", [m.name for m in bpy.data.materials], flush=True)
