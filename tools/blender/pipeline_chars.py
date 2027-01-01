"""v26 角色管线：KayKit Adventurers（CC0）→ 游戏可用的骨骼角色 glb。
  blender -b --factory-startup -P tools/blender/pipeline_chars.py -- <src_gltf_dir> <out_dir>

每个源角色：
  - 去掉武器 / 盾牌 / 头盔 / 披风 / 调试球（小镇居民不带兵器），保留身体 + 头 + 四肢（可选保留帽子）
  - 统一身高 1.8 m（缩放 Rig 对象，不改动作曲线，导出后 Godot 里是节点缩放）
  - 脚底对齐原点（按静止姿态包围盒最低点平移）
  - 朝向：KayKit 面朝 Blender -Y → glTF +Z，与 character.gd 的 atan2(dir.x, dir.z) 一致
  - 保留全部动作（NLA 轨道 / actions），导出 glb（贴图内嵌）
"""
import sys
import time
from pathlib import Path

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
SRC = Path(argv[0])
OUT = Path(argv[1])
OUT.mkdir(parents=True, exist_ok=True)
TARGET_H = 1.8

# 输出名 → (源文件, 保留的附加件)
VARIANTS = {
    "townsfolk_a": ("Knight.glb", []),              # 板甲底衣（去头盔 / 披风）
    "townsfolk_b": ("Barbarian.glb", []),           # 粗布背心
    "townsfolk_c": ("Mage.glb", []),                # 长袍（去尖帽）
    "townsfolk_d": ("Rogue.glb", []),               # 皮夹克
    "townsfolk_e": ("Rogue_Hooded.glb", ["Rogue_Head_Hooded"]),  # 连帽衫
    "townsfolk_f": ("Mage.glb", ["Mage_Hat"]),      # 戴帽子的长者
    "townsfolk_g": ("Barbarian.glb", ["Barbarian_Hat"]),
}
BODY_PARTS = ("_ArmLeft", "_ArmRight", "_Body", "_Head", "_LegLeft", "_LegRight")


def keep(name: str, extra: list) -> bool:
    if name in extra:
        return True
    return any(name.endswith(p) for p in BODY_PARTS)


def world_bbox(objs) -> tuple:
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    dg = bpy.context.evaluated_depsgraph_get()
    for o in objs:
        ev = o.evaluated_get(dg)
        for v in ev.to_mesh().vertices:
            w = ev.matrix_world @ v.co
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
        ev.to_mesh_clear()
    return lo, hi


def rest_pose(rig) -> None:
    rig.data.pose_position = "REST"
    bpy.context.view_layer.update()


# v76 成熟比例：骨骼 → (沿骨长, 横向) 缩放。头 / 手 / 脚等比缩
MATURE = {
    "head": (0.58, 0.58),
    "spine": (1.22, 0.94), "chest": (1.08, 0.92),
    "upperleg.l": (1.5, 0.9), "upperleg.r": (1.5, 0.9), "lowerleg.l": (1.5, 0.88), "lowerleg.r": (1.5, 0.88),
    "upperarm.l": (1.28, 0.88), "upperarm.r": (1.28, 0.88), "lowerarm.l": (1.28, 0.86), "lowerarm.r": (1.28, 0.86),
    "hand.l": (0.75, 0.75), "hand.r": (0.75, 0.75), "foot.l": (0.9, 0.9), "foot.r": (0.9, 0.9),
}
LEG_K = 1.5


def _all_actions_bags():
    for act in bpy.data.actions:
        try:
            for layer in act.layers:
                for st in layer.strips:
                    for cb in st.channelbags:
                        yield cb
        except AttributeError:
            continue


def _bone_parented_to_skinned(rig, meshes) -> None:
    """帽子 / 兜帽等"骨骼父级"附件 → 普通蒙皮网格（全部权重给父骨），这样姿态缩放（头 ×0.58）会一起作用。"""
    for m in meshes:
        if m.parent == rig and m.parent_type == "BONE" and m.parent_bone:
            bone = m.parent_bone
            mw = m.matrix_world.copy()
            m.parent_type = "OBJECT"
            m.parent_bone = ""
            m.matrix_world = mw
            bpy.context.view_layer.objects.active = m
            bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
            m.parent = rig
            m.matrix_parent_inverse = rig.matrix_world.inverted()
            vg = m.vertex_groups.new(name=bone)
            vg.add(list(range(len(m.data.vertices))), 1.0, "REPLACE")
            md = m.modifiers.new("Armature", "ARMATURE")
            md.object = rig


def mature(rig, meshes) -> None:
    """改比例：姿态缩放 → 烘进网格 → 设为新静止姿态。动作只保留旋转语义，hips 位移按腿长放大。"""
    _bone_parented_to_skinned(rig, meshes)
    bpy.context.view_layer.objects.active = rig
    ad = rig.animation_data
    saved = ad.action if ad else None
    if ad:
        ad.action = None
        for tr in ad.nla_tracks:
            tr.mute = True
    rig.data.pose_position = "POSE"
    bpy.ops.object.mode_set(mode="POSE")
    for pb in rig.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.rotation_euler = (0, 0, 0)
        pb.scale = (1, 1, 1)
    for pb in rig.pose.bones:
        if pb.name in MATURE:
            ln, wd = MATURE[pb.name]
            pb.bone.inherit_scale = "NONE"
            pb.scale = (wd, ln, wd)          # 骨局部 Y = 沿骨长
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.context.view_layer.update()
    # 网格：应用骨骼修改器（烘进形变）→ 之后重新加
    for m in meshes:
        bpy.context.view_layer.objects.active = m
        mods = [md for md in m.modifiers if md.type == "ARMATURE"]
        for md in mods:
            bpy.ops.object.modifier_apply(modifier=md.name)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.select_all(action="SELECT")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in rig.pose.bones:
        pb.bone.inherit_scale = "FULL"
    for m in meshes:
        md = m.modifiers.new("Armature", "ARMATURE")
        md.object = rig
    # 动作：去掉除 hips 以外的位移（原值是相对旧骨长的偏移，会把关节拉开），hips 位移 × 腿长比
    for cb in _all_actions_bags():
        for fc in list(cb.fcurves):
            if '"' not in fc.data_path:
                continue
            bone = fc.data_path.split('"')[1]
            if fc.data_path.endswith("scale") and bone in MATURE:
                cb.fcurves.remove(fc)
            elif fc.data_path.endswith("location"):
                if bone == "hips":
                    for kp in fc.keyframe_points:
                        kp.co.y *= LEG_K
                        kp.handle_left.y *= LEG_K
                        kp.handle_right.y *= LEG_K
                elif bone in MATURE or bone in ("spine", "chest", "head"):
                    cb.fcurves.remove(fc)
    if ad:
        for tr in ad.nla_tracks:
            tr.mute = False
        ad.action = saved


def head_ratio(rig, meshes) -> float:
    lo, hi = world_bbox(meshes)
    hz = (rig.matrix_world @ rig.data.bones["head"].head_local).z
    return (hi.z - lo.z) / max(1e-3, hi.z - hz)


def build(out_name: str, src_file: str, extra: list) -> None:
    t0 = time.time()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SRC / src_file))
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    # 头盔 / 兜帽替换头：Rogue_Hooded 的头叫 Rogue_Head_Hooded，已在 extra
    for o in list(bpy.data.objects):
        if o.type == "MESH" and not keep(o.name, extra):
            bpy.data.objects.remove(o, do_unlink=True)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if MATURE_ON:
        r0 = head_ratio(rig, meshes)
        mature(rig, meshes)
        print(f"HEADS {out_name} {r0:.2f} -> {head_ratio(rig, meshes):.2f}", flush=True)
        out_name = out_name.replace("townsfolk_", "adult_")
    rest_pose(rig)
    # 身高只按身体部件算（帽子不计入），兜帽头算作头
    body = [m for m in meshes if m.name not in extra or "Head" in m.name]
    lo, hi = world_bbox(body)
    h = hi.z - lo.z
    k = TARGET_H / max(h, 1e-3)
    rig.scale = rig.scale * k
    rig.location.z -= lo.z * k
    bpy.context.view_layer.update()
    lo2, hi2 = world_bbox(meshes)
    # 合并为一个网格（同一张图集材质 → 每个角色 1 次 draw call）
    if len(meshes) > 1:
        bpy.ops.object.select_all(action="DESELECT")
        for m in meshes:
            m.select_set(True)
        bpy.context.view_layer.objects.active = meshes[0]
        bpy.ops.object.join()
        meshes[0].name = "Body"
        meshes = [meshes[0]]
    rig.data.pose_position = "POSE"
    # 清掉孤立数据
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    dst = OUT / f"{out_name}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(dst), export_format="GLB", export_animations=True,
        export_animation_mode="ACTIONS", export_force_sampling=True,
        export_yup=True, export_apply=False, export_skins=True,
        export_morph=False, export_lights=False, export_cameras=False,
    )
    print(f"OK {out_name} src={src_file} h0={h:.3f} k={k:.3f} z=[{lo2.z:.3f},{hi2.z:.3f}] "
          f"meshes={[m.name for m in meshes]} actions={len(bpy.data.actions)} "
          f"{dst.stat().st_size // 1024}KB {time.time() - t0:.1f}s", flush=True)


only = set(a for a in argv[2:] if not a.startswith("--"))
MATURE_ON = "--mature" in argv
for name, (src, extra) in VARIANTS.items():
    if only and name not in only:
        continue
    try:
        build(name, src, extra)
    except Exception as e:  # noqa: BLE001
        print(f"FAIL {name}: {type(e).__name__} {e}", flush=True)
