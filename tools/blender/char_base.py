"""带骨骼的风格化人物简模（v11）：头身比约 1:3.5，身高 1.7m；附 idle / walk / run / sit / talk / wave 动作。

作为外购角色（Quaternius 等）到位前的过渡，同时验证 Godot 端 AnimationPlayer 接管管线
（content/assets/manifest.yaml → characters.default）。
运行：blender -b -P tools/blender/char_base.py
输出：client/assets/models/characters/human.glb

骨架：root → hips → spine → chest → neck → head；chest → upper_arm.L/R → forearm.L/R；hips → thigh.L/R → shin.L/R
蒙皮：每个部件刚性绑定到一根骨（风格化低多边形不需要平滑权重，变形干净、不穿插）
颜色：顶点色为白，导入后由游戏按人设着色（manifest 里 tint: true）；材质按部位命名 skin / top / bottom / shoes / hair
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import export, mat, reset_scene  # noqa: E402

import bpy  # noqa: E402
from mathutils import Euler, Vector  # noqa: E402

H = 1.7
HEAD_R = H / 3.5 / 2 * 0.95     # 头身比 1:3.5
FPS = 30

# 骨骼：名字 → (头, 尾, 父)
BONES = {
    "root": ((0, 0, 0), (0, 0, 0.1), None),
    "hips": ((0, 0, 0.88), (0, 0, 0.98), "root"),
    "spine": ((0, 0, 0.98), (0, 0, 1.12), "hips"),
    "chest": ((0, 0, 1.12), (0, 0, 1.3), "spine"),
    "neck": ((0, 0, 1.3), (0, 0, 1.36), "chest"),
    "head": ((0, 0, 1.36), (0, 0, 1.36 + HEAD_R * 2), "neck"),
    "upper_arm.L": ((0.2, 0, 1.28), (0.22, 0, 1.02), "chest"),
    "forearm.L": ((0.22, 0, 1.02), (0.23, 0, 0.78), "upper_arm.L"),
    "upper_arm.R": ((-0.2, 0, 1.28), (-0.22, 0, 1.02), "chest"),
    "forearm.R": ((-0.22, 0, 1.02), (-0.23, 0, 0.78), "upper_arm.R"),
    "thigh.L": ((0.1, 0, 0.88), (0.1, 0, 0.48), "hips"),
    "shin.L": ((0.1, 0, 0.48), (0.1, 0, 0.06), "thigh.L"),
    "thigh.R": ((-0.1, 0, 0.88), (-0.1, 0, 0.48), "hips"),
    "shin.R": ((-0.1, 0, 0.48), (-0.1, 0, 0.06), "thigh.R"),
}


def make_armature():
    bpy.ops.object.armature_add(enter_editmode=True, location=(0, 0, 0))
    arm = bpy.context.active_object
    arm.name = "Armature"
    eb = arm.data.edit_bones
    eb.remove(eb[0])
    for name, (h, t, parent) in BONES.items():
        b = eb.new(name)
        b.head = h
        b.tail = t
        if parent:
            b.parent = eb[parent]
            b.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def part(name, prim, loc, scale, material, bone, arm, rot=(0, 0, 0)):
    if prim == "capsule":
        bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=8, radius=1, location=loc)
    elif prim == "sphere":
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=1, location=loc)
    else:
        bpy.ops.mesh.primitive_cube_add(size=2, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    o.rotation_euler = rot
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.ops.object.shade_smooth()
    if prim == "cube":
        md = o.modifiers.new("bevel", "BEVEL")
        md.width = 0.02
        md.segments = 2
        bpy.ops.object.modifier_apply(modifier="bevel")
    o.data.materials.append(material)
    vg = o.vertex_groups.new(name=bone)
    vg.add(list(range(len(o.data.vertices))), 1.0, "REPLACE")
    o.parent = arm
    md = o.modifiers.new("arm", "ARMATURE")
    md.object = arm
    return o


def build_body(arm):
    skin = mat("skin_light", 0.6)
    top = mat("navy", 0.85)
    bottom = mat("charcoal", 0.85)
    shoes = mat("ink", 0.5)
    hair = mat("cocoa", 0.7)
    for m, n in ((skin, "skin"), (top, "top"), (bottom, "bottom"), (shoes, "shoes"), (hair, "hair")):
        m.name = n
    part("head", "sphere", (0, 0, 1.36 + HEAD_R), (HEAD_R, HEAD_R * 0.95, HEAD_R * 1.05), skin, "head", arm)
    part("hair", "sphere", (0, 0.02, 1.36 + HEAD_R * 1.25), (HEAD_R * 1.06, HEAD_R * 1.04, HEAD_R * 0.8), hair, "head", arm)
    for s in (-1, 1):
        part(f"eye_{s}", "sphere", (0.07 * s, -HEAD_R * 0.9, 1.36 + HEAD_R * 1.05), (0.028, 0.012, 0.034), mat("ink", 0.3), "head", arm)
    part("neck", "capsule", (0, 0, 1.33), (0.055, 0.055, 0.05), skin, "neck", arm)
    part("chest", "capsule", (0, 0, 1.18), (0.2, 0.13, 0.16), top, "chest", arm)
    part("belly", "capsule", (0, 0, 1.0), (0.18, 0.12, 0.12), top, "spine", arm)
    part("pelvis", "capsule", (0, 0, 0.9), (0.18, 0.12, 0.09), bottom, "hips", arm)
    for s, side in ((1, "L"), (-1, "R")):
        part(f"uarm.{side}", "capsule", (0.215 * s, 0, 1.15), (0.055, 0.055, 0.14), top, f"upper_arm.{side}", arm)
        part(f"farm.{side}", "capsule", (0.225 * s, 0, 0.9), (0.045, 0.045, 0.13), skin, f"forearm.{side}", arm)
        part(f"hand.{side}", "sphere", (0.23 * s, 0, 0.76), (0.05, 0.035, 0.06), skin, f"forearm.{side}", arm)
        part(f"thigh.{side}", "capsule", (0.1 * s, 0, 0.68), (0.075, 0.075, 0.22), bottom, f"thigh.{side}", arm)
        part(f"shin.{side}", "capsule", (0.1 * s, 0, 0.28), (0.06, 0.06, 0.22), bottom, f"shin.{side}", arm)
        part(f"shoe.{side}", "cube", (0.1 * s, -0.04, 0.04), (0.06, 0.12, 0.04), shoes, f"shin.{side}", arm)


# ================================================================ 动作 ====
def pose_key(arm, frame, rots: dict, loc_hips=None):
    pb = arm.pose.bones
    for name in BONES:
        r = rots.get(name, (0, 0, 0))
        pb[name].rotation_mode = "XYZ"
        pb[name].rotation_euler = Euler([math.radians(x) for x in r])
        pb[name].keyframe_insert("rotation_euler", frame=frame)
    pb["hips"].location = Vector(loc_hips or (0, 0, 0))
    pb["hips"].keyframe_insert("location", frame=frame)


def action(arm, name, keys, length):
    """keys: [(帧, {骨: (x,y,z 度)}, hips 位移)]；最后一帧 = 第一帧，保证循环无缝。"""
    act = bpy.data.actions.new(name)
    arm.animation_data_create()
    arm.animation_data.action = act
    for f, rots, hl in keys:
        pose_key(arm, f, rots, hl)
    pose_key(arm, length, keys[0][1], keys[0][2])
    act.use_fake_user = True
    # 推到 NLA，glTF 会把每个 action 导出成独立动画
    tr = arm.animation_data.nla_tracks.new()
    tr.name = name
    tr.strips.new(name, 1, act)
    arm.animation_data.action = None
    return act


def gait(swing, knee, arm_sw, bob, lean=0.0):
    """步态两相：A（左腿前）/ B（右腿前）"""
    a = {"thigh.L": (-swing, 0, 0), "thigh.R": (swing, 0, 0), "shin.L": (knee * 0.3, 0, 0), "shin.R": (knee, 0, 0),
         "upper_arm.L": (arm_sw, 0, 0), "upper_arm.R": (-arm_sw, 0, 0), "forearm.L": (-15, 0, 0), "forearm.R": (-15, 0, 0),
         "spine": (lean, 0, 0)}
    b = {"thigh.L": (swing, 0, 0), "thigh.R": (-swing, 0, 0), "shin.L": (knee, 0, 0), "shin.R": (knee * 0.3, 0, 0),
         "upper_arm.L": (-arm_sw, 0, 0), "upper_arm.R": (arm_sw, 0, 0), "forearm.L": (-15, 0, 0), "forearm.R": (-15, 0, 0),
         "spine": (lean, 0, 0)}
    mid = {k: (0, 0, 0) for k in a}
    mid["spine"] = (lean, 0, 0)
    mid["forearm.L"] = mid["forearm.R"] = (-15, 0, 0)
    return a, b, mid, bob


def build_actions(arm):
    arms_down = {"upper_arm.L": (0, 0, -6), "upper_arm.R": (0, 0, 6), "forearm.L": (-8, 0, 0), "forearm.R": (-8, 0, 0)}
    # idle：呼吸 + 重心轻移
    action(arm, "Idle", [
        (1, {**arms_down, "chest": (0, 0, 0), "head": (0, 0, 0)}, (0, 0, 0)),
        (30, {**arms_down, "chest": (-2, 0, 0), "head": (2, 0, 3)}, (0.01, 0, 0.005)),
        (60, {**arms_down, "chest": (0, 0, 0), "head": (0, 0, -2)}, (0, 0, 0)),
    ], 90)
    a, b, mid, bob = gait(28, 35, 22, 0.035)
    action(arm, "Walk", [(1, a, (0, 0, 0)), (8, mid, (0, 0, bob)), (16, b, (0, 0, 0)), (24, mid, (0, 0, bob))], 32)
    a, b, mid, bob = gait(45, 70, 50, 0.07, lean=8)
    for d in (a, b):
        d["forearm.L"] = d["forearm.R"] = (-70, 0, 0)
    action(arm, "Run", [(1, a, (0, 0, 0)), (5, mid, (0, 0, bob)), (10, b, (0, 0, 0)), (15, mid, (0, 0, bob))], 20)
    sit = {"thigh.L": (-88, 0, 0), "thigh.R": (-88, 0, 0), "shin.L": (88, 0, 0), "shin.R": (88, 0, 0),
           "upper_arm.L": (-25, 0, 0), "upper_arm.R": (-25, 0, 0), "forearm.L": (-40, 0, 0), "forearm.R": (-40, 0, 0)}
    action(arm, "Sitting", [(1, sit, (0, 0, -0.42)), (45, {**sit, "chest": (-2, 0, 0)}, (0, 0, -0.42))], 90)
    talk_a = {**arms_down, "upper_arm.R": (-30, 0, 15), "forearm.R": (-50, 0, 0), "head": (0, 0, 5)}
    talk_b = {**arms_down, "upper_arm.R": (-45, 0, 25), "forearm.R": (-70, 0, 0), "upper_arm.L": (-15, 0, -10), "head": (4, 0, -4)}
    action(arm, "Talking", [(1, talk_a, (0, 0, 0)), (20, talk_b, (0, 0, 0)), (40, talk_a, (0, 0, 0)), (60, {**talk_b, "head": (-2, 0, 6)}, (0, 0, 0))], 80)
    wave_up = {**arms_down, "upper_arm.R": (0, 0, 150), "forearm.R": (0, 0, 20)}
    wave_b = {**arms_down, "upper_arm.R": (0, 0, 150), "forearm.R": (0, 0, -25)}
    action(arm, "Wave", [(1, arms_down, (0, 0, 0)), (8, wave_up, (0, 0, 0)), (16, wave_b, (0, 0, 0)), (24, wave_up, (0, 0, 0)),
                         (32, wave_b, (0, 0, 0)), (40, wave_up, (0, 0, 0))], 50)


def main() -> None:
    reset_scene()
    bpy.context.scene.render.fps = FPS
    arm = make_armature()
    build_body(arm)
    build_actions(arm)
    export("characters/human.glb")


if __name__ == "__main__":
    main()
