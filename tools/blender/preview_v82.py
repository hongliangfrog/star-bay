"""v82 调试：headless 渲染 v82 glb 静态预览（正面+侧面），判断模型本身 vs 游戏动画侧问题。
用法：blender -b -P tools/blender/preview_v82.py -- <glb路径> <输出png前缀>
"""
import math
import sys
from pathlib import Path

import bpy

argv = sys.argv[sys.argv.index("--") + 1:]
GLB = Path(argv[0]) if len(argv) >= 1 else Path("client/assets/models/characters/v82/hero_m.glb")
OUTP = Path(argv[1]) if len(argv) >= 2 else Path("/tmp/preview_v82")
OUTP.parent.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(GLB))

# 太阳灯
sun_data = bpy.data.lights.new("sun", "SUN")
sun_data.energy = 4.0
sun = bpy.data.objects.new("sun", sun_data)
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(30))
bpy.context.collection.objects.link(sun)

scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE_NEXT" if hasattr(bpy.types, "EEVEE_NEXT") else "BLENDER_EEVEE"
scene.render.resolution_x = 640
scene.render.resolution_y = 800
scene.render.film_transparent = True

# 找网格包围盒中心
import mathutils
mins = mathutils.Vector((1e9, 1e9, 1e9))
maxs = mathutils.Vector((-1e9, -1e9, -1e9))
for o in bpy.data.objects:
    if o.type == "MESH":
        for c in o.bound_box:
            w = o.matrix_world @ mathutils.Vector(c)
            mins = Vector_min = mathutils.Vector((min(mins[i], w[i]) for i in range(3)))
            maxs = mathutils.Vector((max(maxs[i], w[i]) for i in range(3)))
ctr = (mins + maxs) / 2
print("BBOX min", tuple(round(v, 3) for v in mins), "max", tuple(round(v, 3) for v in maxs))


def shot(name, loc):
    cam_data = bpy.data.cameras.new(name)
    cam = bpy.data.objects.new(name, cam_data)
    bpy.context.collection.objects.link(cam)
    cam.location = loc
    d = ctr - mathutils.Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    scene.render.filepath = str(OUTP.parent / f"{OUTP.stem}_{name}.png")
    bpy.ops.render.render(write_still=True)


r = max((maxs - mins).length * 1.4, 1.0)
shot("front", (ctr.x, ctr.y - r, ctr.z))          # Blender -Y = 角色正面
shot("side", (ctr.x + r, ctr.y, ctr.z))
shot("back", (ctr.x, ctr.y + r, ctr.z))
print("PREVIEW DONE")
