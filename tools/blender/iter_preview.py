"""v82 交付迭代：建模 → 摆 Idle 中间帧 → 三视角渲染，单 Blender 进程闭环（不导出 glb）。

用法：
  /snap/blender/current/blender -b --factory-startup -P tools/blender/iter_preview.py \
      -- assets_src/kaykit_adventurers [变体名] [输出目录]
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy
import mathutils

_argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = Path(_argv[0]) if len(_argv) >= 1 else Path("assets_src/kaykit_adventurers")
VARIANT = _argv[1] if len(_argv) >= 2 else "hero_m"
OUTD = Path(_argv[2]) if len(_argv) >= 3 else Path("/tmp/v82_iter")

sys.path.insert(0, str(Path(__file__).resolve().parent))
import char_v82  # noqa: E402

char_v82.SRC = SRC

rig = char_v82.import_rig()
char_v82.strip_original_meshes(rig)
parts: list = []
spec = char_v82.VARIANTS[VARIANT]
char_v82.build_body(rig, parts)
char_v82.build_head(rig, parts)
char_v82.build_hair(rig, parts, int(spec.get("hair", 0)))
char_v82.build_clothing(rig, parts, spec)
body = char_v82.join_parts(rig, parts)
char_v82.build_expressions(rig, [body] if body else [])

# 摆 Idle 中间帧（看动画姿态下的贴合度）
act = bpy.data.actions.get("Idle")
if act is not None:
    rig.animation_data_create()
    for tr in list(rig.animation_data.nla_tracks):
        tr.mute = True
    rig.animation_data.action = act
    bpy.context.scene.frame_set(int(act.frame_range[1] // 2))
bpy.context.view_layer.update()

sun_d = bpy.data.lights.new("sun", "SUN")
sun_d.energy = 4.0
sun = bpy.data.objects.new("sun", sun_d)
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(30))
bpy.context.collection.objects.link(sun)

mins = mathutils.Vector((1e9,) * 3)
maxs = mathutils.Vector((-1e9,) * 3)
for o in bpy.data.objects:
    if o.type == "MESH":
        for c in o.bound_box:
            w = o.matrix_world @ mathutils.Vector(c)
            mins = mathutils.Vector((min(mins[i], w[i]) for i in range(3)))
            maxs = mathutils.Vector((max(maxs[i], w[i]) for i in range(3)))
ctr = (mins + maxs) / 2
zmin = mathutils.Vector((mins.x, mins.y, 0.0))      # 按身高框（忽略 IK 骨的假象包围盒）
ctr = (zmin + maxs) / 2
print(f"ITER bbox z=[{mins.z:.2f},{maxs.z:.2f}] xy=[{mins.x:.2f},{maxs.x:.2f}]", flush=True)

scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE_NEXT" if hasattr(bpy.types, "EEVEE_NEXT") else "BLENDER_EEVEE"
scene.render.resolution_x = 560
scene.render.resolution_y = 720
scene.render.film_transparent = True
OUTD.mkdir(parents=True, exist_ok=True)
r = max((maxs - zmin).length * 1.25, 1.0)
head_ctr = mathutils.Vector((ctr.x, ctr.y, 1.40))
for nm, loc, tgt in (("front", (ctr.x, ctr.y - r, ctr.z), ctr), ("side", (ctr.x + r, ctr.y, ctr.z), ctr),
                     ("face", (head_ctr.x, head_ctr.y - 0.7, head_ctr.z + 0.05), head_ctr)):
    cd = bpy.data.cameras.new(nm)
    cam = bpy.data.objects.new(nm, cd)
    bpy.context.collection.objects.link(cam)
    cam.location = loc
    d = tgt - mathutils.Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    scene.render.filepath = str(OUTD / f"{VARIANT}_{nm}.png")
    bpy.ops.render.render(write_still=True)
print("ITER DONE", flush=True)
