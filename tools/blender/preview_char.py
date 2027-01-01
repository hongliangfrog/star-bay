"""角色预览渲染：blender -b --factory-startup -P tools/blender/preview_char.py -- <glb> <out.png> [动作名] [帧] [角度°]
三点布光、EEVEE，1024×1024；同时输出一张卡通参照（townsfolk_a）并排对比可选：多给几个 glb 用逗号分隔。
例：-- a.glb,b.glb out.png Idle 10 30"""
import math
import sys

import bpy
from mathutils import Vector

a = sys.argv[sys.argv.index("--") + 1:]
srcs, out = a[0].split(","), a[1]
act = a[2] if len(a) > 2 else ""
frame = int(a[3]) if len(a) > 3 else 10
ang = math.radians(float(a[4])) if len(a) > 4 else math.radians(25)
bpy.ops.wm.read_factory_settings(use_empty=True)
for i, src in enumerate(srcs):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=src)
    new = [o for o in bpy.data.objects if o not in before]
    rig = next((o for o in new if o.type == "ARMATURE"), None)
    for o in new:
        if o.parent is None:
            o.location.x += (i - (len(srcs) - 1) / 2) * 1.1
        if o.type == "MESH" and o.name.startswith("Icosphere"):
            o.hide_render = True
    if rig and act:
        acts = [x for x in bpy.data.actions if x.name.split(".")[0] == act]
        if acts:
            rig.animation_data_create()
            for tr in list(rig.animation_data.nla_tracks):
                tr.mute = True
            rig.animation_data.action = acts[-1]
bpy.context.scene.frame_set(frame)
sc = bpy.context.scene
sc.render.engine = "BLENDER_EEVEE"
sc.render.resolution_x = 1024 * max(1, len(srcs)) // max(1, min(len(srcs), 2))
sc.render.resolution_y = 1024
w = bpy.data.worlds.new("w")
w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.5, 0.6, 1)
w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
sc.world = w
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam)
cam.data.lens = 50
dist = 3.6 + 0.9 * (len(srcs) - 1)
cam.location = (math.sin(ang) * dist, -math.cos(ang) * dist, 1.25)
d = Vector((0, 0, 0.92)) - cam.location
cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
sc.camera = cam
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 3.5
sun.data.color = (1.0, 0.95, 0.88)
sun.rotation_euler = (math.radians(50), 0, math.radians(35))
sc.collection.objects.link(sun)
rim = bpy.data.objects.new("rim", bpy.data.lights.new("rim", "AREA"))
rim.data.energy = 400
rim.data.size = 3
rim.location = (0, 3, 2.5)
rim.rotation_euler = (Vector((0, 0, 1)) - Vector((0, 3, 2.5))).to_track_quat("-Z", "Y").to_euler()
sc.collection.objects.link(rim)
bpy.ops.mesh.primitive_plane_add(size=20)
pl = bpy.context.active_object
pm = bpy.data.materials.new("ground")
pm.use_nodes = True
pm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.35, 0.33, 0.3, 1)
pl.data.materials.append(pm)
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
print("PREVIEW", out)
