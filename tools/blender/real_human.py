"""v74 写实人体（程序化）：真人比例 7.5 头身、连续皮肤网格（Skin 修改器 + 细分 + 雕刻式位移）、衣物分层、PBR 材质。
骨架直接复用 KayKit 源角色（Knight.glb）的骨架与 76 个动作 → 骨骼名与卡通角色一致，游戏里动作映射通用。

运行：
  blender -b --factory-startup -P tools/blender/real_human.py -- <KayKit gltf 目录> <输出目录> [变体名 ...]
输出：<输出目录>/real_<a..f>.glb（每个 ~1.5~3MB，贴图内嵌）

流程（每个变体）：
  1) 导入 Knight.glb → 删除原网格，只留骨架 + 动作
  2) 读取静止姿态骨骼位置 → 按"真人比例"重新摆放骨骼（腿更长、头更小、肩更宽）——只改 rest，不改动作曲线
     （动作是旋转为主，骨长变化只影响幅度，观感自然）
  3) 沿骨骼生成骨干顶点 + Skin 修改器半径（按体型） → 应用 → 细分 2 级 → 雕刻噪波位移（肌肉 / 锁骨 / 膝盖起伏）
  4) 头部：单独球体变形（下颌 / 颧骨 / 眉弓 / 鼻梁）+ 头发壳（发型按变体）
  5) 衣物：按区域复制身体顶点并外扩（上衣 / 裤子 / 外套下摆 / 鞋）
  6) 自动权重蒙皮（ARMATURE_AUTO）；手指合并为"手套形"避免穿插
  7) PBR 材质：skin（SSS / 粗糙度 0.45）、cloth（织物粗糙 0.9 + 噪波法线）、leather、hair（各向异性近似）
     材质名以 real_skin / real_top / real_bottom / real_coat / real_shoes / real_hair 命名 → 游戏按人设换色
  8) 缩放到目标身高，脚底原点，导出（保留 76 个动作）
"""
from __future__ import annotations

import math
import random
import sys
import time
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector, noise

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = Path(argv[0]) if argv else Path("assets_src/kaykit_adventurers/KayKit-Character-Pack-Adventures-1.0-main/addons/kaykit_character_pack_adventures/Characters/gltf")
OUT = Path(argv[1]) if len(argv) > 1 else Path("client/assets/models/characters")
ONLY = set(argv[2:])
OUT.mkdir(parents=True, exist_ok=True)

# 变体：性别 / 身高 / 体型（肩宽、腰、四肢粗细）/ 服装 / 发型 / 肤色 / 衣色
VARIANTS = {
    "real_a": {"sex": "m", "h": 1.80, "build": 1.00, "outfit": "jacket", "hair": "short", "skin": (0.80, 0.60, 0.48), "top": (0.12, 0.13, 0.15), "bottom": (0.10, 0.12, 0.18)},
    "real_b": {"sex": "m", "h": 1.76, "build": 1.15, "outfit": "workwear", "hair": "buzz", "skin": (0.62, 0.43, 0.32), "top": (0.35, 0.30, 0.22), "bottom": (0.22, 0.24, 0.20)},
    "real_c": {"sex": "f", "h": 1.66, "build": 0.90, "outfit": "coat", "hair": "long", "skin": (0.88, 0.70, 0.60), "top": (0.55, 0.45, 0.36), "bottom": (0.12, 0.12, 0.14)},
    "real_d": {"sex": "f", "h": 1.68, "build": 0.92, "outfit": "hoodie", "hair": "bun", "skin": (0.84, 0.64, 0.52), "top": (0.32, 0.36, 0.42), "bottom": (0.16, 0.18, 0.22)},
    "real_e": {"sex": "m", "h": 1.82, "build": 1.02, "outfit": "suit", "hair": "side", "skin": (0.76, 0.56, 0.44), "top": (0.08, 0.09, 0.11), "bottom": (0.08, 0.09, 0.11)},
    "real_f": {"sex": "m", "h": 1.72, "build": 0.95, "outfit": "shirt", "hair": "gray", "skin": (0.78, 0.60, 0.50), "top": (0.72, 0.72, 0.68), "bottom": (0.30, 0.28, 0.25)},
}

# v75 风格：--style stylized → 风格化写实（7 头身、头稍大、面部柔和、发型体块感），输出 sty_<a..f>.glb
STYLE = "real"
for _a in list(ONLY):
    if _a.startswith("--style="):
        STYLE = _a.split("=", 1)[1]
        ONLY.discard(_a)
print("STYLE", STYLE, "ONLY", sorted(ONLY), flush=True)
HEAD_K = 1.12 if STYLE == "stylized" else 1.0          # 头部放大
FACE_K = 0.45 if STYLE == "stylized" else 1.0          # 面部骨骼起伏幅度
PREFIX = "sty_" if STYLE == "stylized" else "real_"

# 真人比例骨骼目标（单位：米，身高 1.0 归一化后乘身高；z 向上、人物面朝 -Y）
# 7.5 头身：头高 0.133；肩高 0.818；髋 0.53；膝 0.285；踝 0.04
PROP = {
    "hips": (0.0, 0.535), "spine": (0.0, 0.60), "chest": (0.0, 0.70), "head": (0.0, 0.855),
    "upperarm": (0.118, 0.815), "lowerarm": (0.30, 0.815), "wrist": (0.455, 0.815), "hand": (0.475, 0.815),
    "upperleg": (0.056, 0.515), "lowerleg": (0.056, 0.285), "foot": (0.056, 0.045),
}


# ================================================================ 工具 ====
def lin(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


def pbr(name: str, color, rough: float, sss: float = 0.0, sheen: float = 0.0, metal: float = 0.0, bump: float = 0.0, scale: float = 60.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = lin(color)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if sss > 0:
        b.inputs["Subsurface Weight"].default_value = sss
        b.inputs["Subsurface Radius"].default_value = (1.0, 0.35, 0.2)
        b.inputs["Subsurface Scale"].default_value = 0.01
    if sheen > 0:
        b.inputs["Sheen Weight"].default_value = sheen
    if bump > 0:
        tex = nt.nodes.new("ShaderNodeTexNoise")
        tex.inputs["Scale"].default_value = scale
        tex.inputs["Detail"].default_value = 8.0
        bm = nt.nodes.new("ShaderNodeBump")
        bm.inputs["Strength"].default_value = bump
        nt.links.new(tex.outputs["Fac"], bm.inputs["Height"])
        nt.links.new(bm.outputs["Normal"], b.inputs["Normal"])
    return m


def import_rig():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SRC / "Knight.glb"))
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    for o in list(bpy.data.objects):
        if o.type != "ARMATURE":
            bpy.data.objects.remove(o, do_unlink=True)        # 原网格 + KayKit 调试球 Icosphere
    # 只有形变骨参与自动权重（手槽 / IK / 控制骨关掉 deform）
    for b in rig.data.bones:
        if b.name.startswith(("handslot", "control")) or "IK" in b.name or b.name == "root":
            b.use_deform = False
    return rig


def _fix_hips_axes(rig) -> None:
    """KayKit 的 hips 静止朝向是"骨轴 = 世界 +Y"（matrix_local 把 Z 转到 -Y），reproportion 把 hips 改成竖直骨后
    骨局部轴变了：原动作的 location（骨局部 y=前后 / z=上下）会被解释错（坐下变成向后飘）。
    这里把 hips 的 roll / 轴向恢复成与原始一致：tail 方向沿 +Y（水平），保持旋转曲线语义不变。"""
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    eb = rig.data.edit_bones
    if "hips" in eb:
        h = eb["hips"]
        ln = max(0.05, (h.tail - h.head).length)
        h.tail = h.head + Vector((0, 0, ln))
        h.roll = 0.0
    bpy.ops.object.mode_set(mode="OBJECT")


def retarget_actions(rig, k_hips: float) -> None:
    """骨长改了以后，KayKit 动作里每根骨的 location 关键帧（相对原骨长的偏移）会把关节拉开 / 顶出。
    写实骨架：只保留 hips 的位移（按身高比例缩放，保留走路起伏 / 坐下下沉），其余骨删掉 location 曲线，纯旋转驱动。"""
    for act in bpy.data.actions:
        try:
            bags = [cb for layer in act.layers for st in layer.strips for cb in st.channelbags]
        except AttributeError:
            bags = []
        for cb in bags:
            for fc in list(cb.fcurves):
                if not fc.data_path.endswith("location") or '"' not in fc.data_path:
                    continue
                bone = fc.data_path.split('"')[1]
                if bone == "hips":
                    for kp in fc.keyframe_points:
                        kp.co.y *= k_hips
                        kp.handle_left.y *= k_hips
                        kp.handle_right.y *= k_hips
                else:
                    cb.fcurves.remove(fc)


def reproportion(rig, H: float, build: float, sex: str) -> None:
    """按真人比例重摆 rest 骨骼（只动 edit_bones 的 head/tail，保留层级与朝向）。
    KayKit 原始：身高 ~1.5（含大头），脚底 z=0。"""
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    eb = rig.data.edit_bones
    sh = 1.08 if sex == "m" else 0.94       # 肩宽系数
    hp = 0.96 if sex == "m" else 1.08       # 髋宽系数

    def put(name, head, tail):
        if name in eb:
            eb[name].head = Vector(head)
            eb[name].tail = Vector(tail)

    z = lambda k: PROP[k][1] * H
    put("hips", (0, 0, z("hips")), (0, 0, z("spine")))
    put("spine", (0, 0, z("spine")), (0, 0, z("chest")))
    put("chest", (0, 0, z("chest")), (0, 0, z("head") - 0.02 * H))
    put("head", (0, 0, z("head") - 0.03 * H), (0, 0, H))
    for s, side in ((1, "l"), (-1, "r")):
        ux = PROP["upperarm"][0] * H * sh * build ** 0.3
        put(f"upperarm.{side}", (s * ux, 0, z("upperarm")), (s * PROP["lowerarm"][0] * H * sh, 0.004, z("upperarm")))
        put(f"lowerarm.{side}", (s * PROP["lowerarm"][0] * H * sh, 0.004, z("upperarm")), (s * PROP["wrist"][0] * H * sh, 0, z("upperarm")))
        put(f"wrist.{side}", (s * PROP["wrist"][0] * H * sh, 0, z("upperarm")), (s * PROP["hand"][0] * H * sh, 0, z("upperarm")))
        put(f"hand.{side}", (s * PROP["hand"][0] * H * sh, 0, z("upperarm")), (s * (PROP["hand"][0] + 0.055) * H * sh, 0, z("upperarm")))
        if f"handslot.{side}" in eb:
            hx = s * (PROP["hand"][0] + 0.045) * H * sh
            put(f"handslot.{side}", (hx, 0, z("upperarm") - 0.02 * H), (hx, -0.06 * H, z("upperarm") - 0.02 * H))
        lx = PROP["upperleg"][0] * H * hp
        put(f"upperleg.{side}", (s * lx, 0, z("upperleg")), (s * lx, -0.004, z("lowerleg")))
        put(f"lowerleg.{side}", (s * lx, -0.004, z("lowerleg")), (s * lx, 0.01, z("foot")))
        put(f"foot.{side}", (s * lx, 0.01, z("foot")), (s * lx, -0.07 * H, 0.012 * H))
        put(f"toes.{side}", (s * lx, -0.07 * H, 0.012 * H), (s * lx, -0.13 * H, 0.012 * H))
        # IK / 控制骨：跟随到新位置（避免导入 Godot 后 IK 目标错位）
        for ik, ref in ((f"kneeIK.{side}", f"lowerleg.{side}"), (f"elbowIK.{side}", f"lowerarm.{side}"), (f"handIK.{side}", f"wrist.{side}")):
            if ik in eb and ref in eb:
                d = eb[ik].tail - eb[ik].head
                eb[ik].head = eb[ref].head + Vector((0, -0.3 if "knee" in ik else 0.3, 0))
                eb[ik].tail = eb[ik].head + d
    bpy.ops.object.mode_set(mode="OBJECT")


# ================================================================ 身体网格 ====
def bone_pts(rig) -> dict:
    mw = rig.matrix_world
    return {b.name: (mw @ b.head_local, mw @ b.tail_local) for b in rig.data.bones}


def skin_body(rig, H: float, build: float, sex: str):
    """骨干（顶点 + 边）→ Skin 修改器 → 连续人体。半径表按真人体型。"""
    bp = bone_pts(rig)
    me = bpy.data.meshes.new("body_skel")
    bm = bmesh.new()
    rad = {}

    def v(p, r):
        vert = bm.verts.new(p)
        rad[vert] = r
        return vert

    f = 1.0 if sex == "m" else 0.9
    b = build
    # 躯干：骨盆 → 腰 → 胸 → 肩线 → 颈 → 头底
    pelvis = v(bp["hips"][0], (0.085 * H * (1.08 if sex == "f" else 1.0)) * b)
    waist = v(bp["spine"][0] + Vector((0, 0.0, 0.02 * H)), 0.072 * H * b * (0.92 if sex == "f" else 1.0))
    chest = v(bp["chest"][0] + Vector((0, -0.005 * H, 0.03 * H)), 0.088 * H * b * f)
    upchest = v(bp["chest"][0] + Vector((0, 0, 0.085 * H)), 0.082 * H * b * f)
    neck = v(bp["head"][0] + Vector((0, 0, -0.005 * H)), 0.033 * H * b ** 0.5)
    neck_top = v(bp["head"][0] + Vector((0, 0, 0.03 * H)), 0.03 * H)
    chain = [pelvis, waist, chest, upchest, neck, neck_top]
    for a, c in zip(chain, chain[1:]):
        bm.edges.new((a, c))
    for s, side in ((1, "l"), (-1, "r")):
        ua0, ua1 = bp[f"upperarm.{side}"]
        la0, la1 = bp[f"lowerarm.{side}"]
        h0, h1 = bp[f"hand.{side}"]
        sh = v(ua0 + Vector((-s * 0.02 * H, 0, 0.005 * H)), 0.05 * H * b * f)
        bm.edges.new((upchest, sh))
        biceps = v(ua0.lerp(ua1, 0.4), 0.036 * H * b * f)
        elbow = v(ua1, 0.028 * H * b)
        fore = v(la0.lerp(la1, 0.3), 0.03 * H * b)
        wrist = v(la1, 0.019 * H)
        palm = v(h0.lerp(h1, 0.4), 0.022 * H)
        fing = v(h1 + (h1 - h0).normalized() * 0.04 * H, 0.014 * H)
        for a, c in ((sh, biceps), (biceps, elbow), (elbow, fore), (fore, wrist), (wrist, palm), (palm, fing)):
            bm.edges.new((a, c))
        ul0, ul1 = bp[f"upperleg.{side}"]
        ll0, ll1 = bp[f"lowerleg.{side}"]
        ft0, ft1 = bp[f"foot.{side}"]
        to0, to1 = bp[f"toes.{side}"]
        hipj = v(ul0 + Vector((0, 0, 0.02 * H)), 0.062 * H * b)
        bm.edges.new((pelvis, hipj))
        thigh = v(ul0.lerp(ul1, 0.35), 0.055 * H * b)
        knee = v(ul1, 0.034 * H * b)
        calf = v(ll0.lerp(ll1, 0.3), 0.036 * H * b)
        ankle = v(ll1, 0.02 * H)
        heel = v(ft0 + Vector((0, 0.025 * H, -0.02 * H)), 0.022 * H)
        ball = v(to0, 0.024 * H)
        toe = v(to1.lerp(to0, 0.3), 0.018 * H)
        for a, c in ((hipj, thigh), (thigh, knee), (knee, calf), (calf, ankle), (ankle, heel), (ankle, ball), (ball, toe)):
            bm.edges.new((a, c))
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("Body", me)
    bpy.context.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    md = o.modifiers.new("skin", "SKIN")
    md.use_smooth_shade = True
    sv = me.skin_vertices[0].data
    # bmesh.to_mesh 保持顶点顺序：按插入顺序写半径
    for i, r in enumerate(rad.values()):
        sv[i].radius = (r, r * 0.82)
    sv[0].use_root = True
    sub = o.modifiers.new("sub", "SUBSURF")
    sub.levels = 2
    sub.render_levels = 2
    bpy.ops.object.modifier_apply(modifier="skin")
    bpy.ops.object.modifier_apply(modifier="sub")
    # 雕刻式起伏：低频肌肉 + 高频皮肤（沿法线位移）
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.normal_update()
    for vert in bm.verts:
        p = vert.co
        n1 = noise.noise(p * 9.0) * 0.004 * H * (0.4 if STYLE == "stylized" else 1.0)
        n2 = noise.noise(p * 40.0) * 0.0008 * H * (0.0 if STYLE == "stylized" else 1.0)
        # 胸 / 臀略饱满
        k = 0.0
        if sex == "f" and abs(p.z - bp["chest"][0].z - 0.05 * H) < 0.05 * H and p.y < 0:
            k = 0.012 * H * max(0.0, 1.0 - abs(abs(p.x) - 0.045 * H) / (0.05 * H))
        vert.co += vert.normal * (n1 + n2 + k)
    bm.to_mesh(o.data)
    bm.free()
    bpy.ops.object.shade_smooth()
    return o


def head_mesh(rig, H: float, sex: str):
    hb = bone_pts(rig)["head"][0]
    r = 0.062 * H * HEAD_K
    c = hb + Vector((0, -0.005 * H, 0.068 * H))
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=32, radius=r, location=c)
    o = bpy.context.active_object
    o.name = "Head"
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for vert in bm.verts:
        p = vert.co        # 局部坐标（以球心为原点）
        x, y, z = p.x / r, p.y / r, p.z / r
        # 前后略长、左右略窄
        p.x *= 0.86
        p.y *= 1.06
        # 下颌：下半部收窄并前伸
        if z < -0.2:
            k = (-0.2 - z) / 0.8
            p.x *= 1.0 - 0.35 * FACE_K * k * (0.7 if sex == "m" else 1.0)
            p.y += -0.08 * r * k if y < 0 else 0.0
            p.z -= 0.12 * r * k
        # 颧骨 / 眉弓 / 鼻梁（前脸 y<0）
        if y < -0.6:
            if 0.05 < z < 0.3:
                p.y -= 0.06 * FACE_K * r * max(0.0, 1.0 - abs(x) * 1.6)                 # 眉弓
            if -0.35 < z < 0.1 and abs(x) < 0.18:
                p.y -= 0.16 * FACE_K * r * (1.0 - abs(x) / 0.18) * (1.0 - abs(z + 0.12) / 0.25)   # 鼻
            if -0.05 < z < 0.12 and 0.22 < abs(x) < 0.5:
                p.y += 0.05 * FACE_K * r                                            # 眼窝
            if -0.25 < z < 0.0 and 0.45 < abs(x) < 0.75:
                p.x *= 1.0 + 0.04 * FACE_K                                          # 颧骨
        # 耳朵
        if abs(x) > 0.92 and -0.25 < z < 0.2 and abs(y) < 0.2:
            p.x *= 1.08
    bm.to_mesh(o.data)
    bm.free()
    bpy.ops.object.shade_smooth()
    return o


def hair_mesh(head, style: str, H: float):
    if style == "buzz":
        scale, cut = 1.02, -0.05
    elif style in ("long", "bun"):
        scale, cut = 1.07, -0.9
    else:
        scale, cut = 1.05, -0.15
    o = head.copy()
    o.data = head.data.copy()
    o.name = "Hair"
    bpy.context.collection.objects.link(o)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    r = 0.062 * H * HEAD_K
    kill = []
    for vert in bm.verts:
        z = vert.co.z / r
        y = vert.co.y / r
        # 前额发际线：前脸 z<0.35 不要；后脑按 cut
        if (y < -0.3 and z < 0.35) or z < cut:
            kill.append(vert)
        else:
            vert.co *= scale
            vert.co += Vector((0, 0.01 * r, 0.02 * r)) + vert.normal * noise.noise(vert.co * 120.0) * 0.002
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    if style == "long":
        bpy.ops.mesh.primitive_cube_add(size=1, location=head.location + Vector((0, 0.035 * H, -0.08 * H)))
        tail = bpy.context.active_object
        tail.scale = (0.1 * H, 0.03 * H, 0.18 * H)
        md = tail.modifiers.new("sub", "SUBSURF")
        md.levels = 2
        bpy.ops.object.modifier_apply(modifier="sub")
        tail.name = "HairTail"
        return [o, tail]
    if style == "bun":
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.03 * H, location=head.location + Vector((0, 0.045 * H, 0.05 * H)))
        bun = bpy.context.active_object
        bun.name = "HairBun"
        bpy.ops.object.shade_smooth()
        return [o, bun]
    return [o]


def cloth_shell(body, name: str, z_lo: float, z_hi: float, push: float, material, x_max: float = 9.0, keep_arms: bool = True):
    """复制身体里 z∈[z_lo, z_hi] 的面，沿法线外扩 push → 衣物壳。"""
    o = body.copy()
    o.data = body.data.copy()
    o.name = name
    bpy.context.collection.objects.link(o)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    kill = [f for f in bm.faces if not (z_lo <= f.calc_center_median().z <= z_hi and abs(f.calc_center_median().x) <= x_max)]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.normal_update()
    for vert in bm.verts:
        vert.co += vert.normal * (push + noise.noise(vert.co * 25.0) * push * 0.25)
    bm.to_mesh(o.data)
    bm.free()
    o.data.materials.clear()
    o.data.materials.append(material)
    sol = o.modifiers.new("thick", "SOLIDIFY")
    sol.thickness = 0.004
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier="thick")
    bpy.ops.object.shade_smooth()
    return o


def dress(body, cfg: dict, H: float, mats: dict) -> list:
    out = []
    bz = lambda k: PROP[k][1] * H
    arm_reach = PROP["wrist"][0] * H * 1.1
    outfit = cfg["outfit"]
    # 裤子：髋 → 脚踝
    out.append(cloth_shell(body, "Pants", bz("foot") + 0.02 * H, bz("hips") + 0.03 * H, 0.006 * H, mats["bottom"], 9.0))
    # 上衣：腰 → 颈根；袖长
    sleeve = arm_reach if outfit in ("jacket", "coat", "hoodie", "suit", "workwear") else PROP["lowerarm"][0] * H * 1.05
    out.append(cloth_shell(body, "Top", bz("hips") - 0.01 * H, bz("head") - 0.035 * H, 0.008 * H, mats["top"], sleeve))
    if outfit in ("coat", "suit", "jacket"):
        # 外套：更宽松、下摆更长（风衣到膝）
        lo = bz("lowerleg") + 0.04 * H if outfit == "coat" else bz("hips") - 0.06 * H
        out.append(cloth_shell(body, "Coat", lo, bz("head") - 0.04 * H, 0.016 * H, mats["coat"], arm_reach))
    # 鞋
    out.append(cloth_shell(body, "Shoes", -1.0, bz("foot") + 0.03 * H, 0.007 * H, mats["shoes"], 9.0))
    return out


# ================================================================ 组装 ====
def build(name: str, cfg: dict) -> None:
    t0 = time.time()
    random.seed(hash(name))
    rig = import_rig()
    H0 = 1.0        # 先按身高 1.0 建，最后整体缩放
    hips0 = rig.data.bones["hips"].head_local.z
    reproportion(rig, H0, cfg["build"], cfg["sex"])
    # hips 位移缩放：按"腿长"比（大腿 + 小腿，坐下下沉 / 走路起伏都和腿长成正比）
    retarget_actions(rig, (PROP["hips"][1] * H0) / max(0.01, hips0))
    mats = {
        "skin": pbr("real_skin", cfg["skin"], 0.45, sss=0.25, bump=0.08, scale=400.0),
        "top": pbr("real_top", cfg["top"], 0.88, sheen=0.4, bump=0.15, scale=260.0),
        "bottom": pbr("real_bottom", cfg["bottom"], 0.9, sheen=0.3, bump=0.2, scale=220.0),
        "coat": pbr("real_coat", tuple(c * 0.85 for c in cfg["top"]), 0.75, sheen=0.2, bump=0.12, scale=180.0),
        "shoes": pbr("real_shoes", (0.06, 0.05, 0.05), 0.35, bump=0.05),
        "hair": pbr("real_hair", (0.55, 0.55, 0.55) if cfg["hair"] == "gray" else (0.05, 0.035, 0.025), 0.4, sheen=0.6, bump=0.3, scale=900.0),
    }
    body = skin_body(rig, H0, cfg["build"], cfg["sex"])
    body.data.materials.append(mats["skin"])
    head = head_mesh(rig, H0, cfg["sex"])
    head.data.materials.append(mats["skin"])
    hair = hair_mesh(head, cfg["hair"], H0)
    for hobj in hair:
        hobj.data.materials.clear()
        hobj.data.materials.append(mats["hair"])
    clothes = dress(body, cfg, H0, mats)
    # 眼睛（深色 + 高光：粗糙度低）
    eyes = []
    for s in (-1, 1):
        c = head.location + Vector((s * 0.021 * HEAD_K, -0.057 * HEAD_K, 0.006))
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=0.0085 * (1.15 if STYLE == "stylized" else 1.0), location=c)
        e = bpy.context.active_object
        e.name = f"Eye_{s}"
        e.data.materials.append(pbr("real_eye", (0.08, 0.06, 0.05), 0.08))
        eyes.append(e)
    parts = [body, head] + hair + clothes + eyes
    # 蒙皮：合并 → 自动权重
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    mesh = bpy.context.active_object
    mesh.name = "Body"
    # 头部 / 头发 / 眼睛 刚性跟随 head 骨：自动权重后头部偶有被 chest 拉扯，先整体自动，再修正头部顶点组
    bpy.ops.object.select_all(action="DESELECT")
    mesh.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    hz = bone_pts(rig)["head"][0].z + 0.01
    vg_head = mesh.vertex_groups.get("head")
    if vg_head:
        for vtx in mesh.data.vertices:
            if vtx.co.z > hz + 0.02:
                for g in list(vtx.groups):
                    mesh.vertex_groups[g.group].remove([vtx.index])
                vg_head.add([vtx.index], 1.0, "REPLACE")
    # 控制骨（IK / roll）不参与形变
    for vg in list(mesh.vertex_groups):
        if "IK" in vg.name or vg.name.startswith("control") or vg.name == "root":
            mesh.vertex_groups.remove(vg)
    # 缩放到目标身高，脚底原点
    rig.scale = rig.scale * cfg["h"]
    bpy.context.view_layer.update()
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    dst = OUT / f"{name.replace('real_', PREFIX)}.glb"
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=str(dst), export_format="GLB", export_animations=True,
        export_animation_mode="ACTIONS", export_force_sampling=True,
        export_yup=True, export_apply=False, export_skins=True,
        export_morph=False, export_lights=False, export_cameras=False,
    )
    tris = sum(len(p.vertices) - 2 for p in mesh.data.polygons)
    print(f"OK {name} tris≈{tris} actions={len(bpy.data.actions)} {dst.stat().st_size // 1024}KB {time.time() - t0:.1f}s", flush=True)


for vn, vc in VARIANTS.items():
    if ONLY and vn not in ONLY:
        continue
    try:
        build(vn, vc)
    except Exception as ex:  # noqa: BLE001
        import traceback
        traceback.print_exc()
        print(f"FAIL {vn}: {type(ex).__name__} {ex}", flush=True)
