"""数值检查角色 glb：静止 / 某动作某帧的包围盒、脚底高度、头顶高度、左右手 / 脚位置、无权重顶点比例。
blender -b --factory-startup -P tools/blender/check_char.py -- <glb> [动作 帧 ...]"""
import sys

import bpy
from mathutils import Vector

a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
meshes = [o for o in bpy.data.objects if o.type == "MESH"]


def bbox():
    dg = bpy.context.evaluated_depsgraph_get()
    lo = Vector((1e9,) * 3)
    hi = Vector((-1e9,) * 3)
    for o in meshes:
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        for v in me.vertices:
            w = ev.matrix_world @ v.co
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
        ev.to_mesh_clear()
    return lo, hi


def bones():
    out = {}
    for n in ("head", "hand.l", "hand.r", "foot.l", "foot.r"):
        pb = rig.pose.bones.get(n)
        if pb:
            p = rig.matrix_world @ pb.head
            out[n] = "(%.2f,%.2f,%.2f)" % (p.x, p.y, p.z)
    return out


unw = 0
tot = 0
for o in meshes:
    for v in o.data.vertices:
        tot += 1
        if not v.groups or sum(g.weight for g in v.groups) < 0.01:
            unw += 1
print("CHK verts=%d unweighted=%d (%.1f%%)" % (tot, unw, 100.0 * unw / max(1, tot)))
rig.data.pose_position = "REST"
bpy.context.view_layer.update()
lo, hi = bbox()
print("CHK REST size=(%.2f,%.2f,%.2f) z=[%.3f,%.3f]" % (hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, lo.z, hi.z), bones())
rig.data.pose_position = "POSE"
rig.animation_data_create()
for tr in list(rig.animation_data.nla_tracks):
    tr.mute = True
pairs = list(zip(a[1::2], a[2::2]))
for act, fr in pairs:
    if act not in bpy.data.actions:
        print("CHK missing action", act)
        continue
    rig.animation_data.action = bpy.data.actions[act]
    bpy.context.scene.frame_set(int(fr))
    bpy.context.view_layer.update()
    lo, hi = bbox()
    print("CHK %s@%s size=(%.2f,%.2f,%.2f) z=[%.3f,%.3f]" % (act, fr, hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, lo.z, hi.z), bones())
