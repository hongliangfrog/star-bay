"""v82 卡通精美角色（R8，设计 §9.2）：复用 KayKit `Knight.glb` 的骨架与全部动作，删掉原网格，
程序化生成"卡通成熟 6 头身"新身体（头 / 五官 / 躯干 / 四肢），刚性自动权重绑到 KayKit 骨，导出 per 变体 glb。

运行（v82 交付期实机验证中，由主程执行）：
  /snap/blender/current/blender -b --factory-startup -P tools/blender/char_v82.py \
      -- assets_src/kaykit_adventurers client/assets/models/characters/v82

约定：米制、原点在脚底中心、正面朝 glTF -Z（Blender +Y）——与 pipeline_chars.py / props_v35.py 一致。
材质名只能取 real_skin / real_top / real_bottom / real_coat / real_shoes / real_hair（character.gd
_REAL_PART 按此换人设色）；发光件材质名以 Glow 开头（model_cache.gd 自动识别）；眼白/瞳孔/嘴用
sw_white / sw_ink / mouth（游戏可换形状）。

本文件分三阶段落地（TODOLIST H1/H2/H3）：
  H1（本稿）：骨架复用 + 6 头身身体（real_skin 裸体块）+ 头部五官。
  H2：8 种发型 + 服装分层（real_top/bottom/coat/shoes）+ 10 变体参数表 + 主循环。
  H3：形态键 smile/angry/sad/blink（或"眼皮/嘴分网格挂 head 骨"降级）。
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

# 复用 common 的 glTF 导出封装依赖 OUT；这里只做本脚本自包含导出，避免 OUT 常量指向 models/ 根。
sys.path.insert(0, str(Path(__file__).resolve().parent))

# ---------------------------------------------------------------- 命令行参数 ----
_argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = Path(_argv[0]) if len(_argv) >= 1 else Path("assets_src/kaykit_adventurers")
OUT = Path(_argv[1]) if len(_argv) >= 2 else Path("client/assets/models/characters/v82")

# ---------------------------------------------------------------- 身体度量（v82 交付版：按骨骼 rest 实测标定）----
# v82 实机校准（diag_v82.py）：Knight.glb 是 **A-pose**（手臂水平），骨位：
#   hips 0.406 / spine 0.598 / chest 0.973 / head 1.241 / upperarm(±0.212, z1.107) /
#   hand(±0.787, z1.107) / upperleg(±0.171, 0.519) / lowerleg(±0.171, 0.292) / foot(±0.171, 0.145)
#   骨骼无 neck 骨（head 直接接 chest）；**部件必须按骨 rest 姿态制作**，否则动画播放时关节散架
#   （初版按 1.75m 站立手臂下垂做，游戏里头浮起/鞋分离，已废）。
HEAD_R = 0.16            # v82 三轮：头半径（头顶≈1.56，≈5.5 头身卡通比）
SHOULDER_W = 0.424       # v82：肩宽（upperarm 骨 ±0.212）
HALF_SHOULDER = SHOULDER_W / 2.0
# v82：自脚底向上的关键高度（骨骼 rest 坐标系）
Z_HIP = 0.46             # 骨盆中心
Z_BELLY = 0.64           # 腹中心
Z_CHEST = 0.88           # 胸中心
Z_NECK = 1.215           # v82 三轮：颈中心（头骨原点 1.241，颈 1.15→1.28 与胸/头双重叠）
Z_HEAD_C = 1.40          # v82 三轮：头心
Z_ARM = 1.107            # v82：A-pose 手臂水平线高度
X_UPPERARM_C = 0.34      # 上臂网格中心（骨 0.212 → 肘 0.50）
X_FOREARM_C = 0.63       # 前臂网格中心（肘 0.50 → 腕 ≈0.75）
X_HAND = 0.80            # 手掌心（贴腕 0.75，v82 二轮：从 0.84 内收消除手袖缝）
X_HIP = 0.171            # 腿中线 x（upperleg 骨）
Z_THIGH_C = 0.41
Z_SHIN_C = 0.22
Z_FOOT = 0.06
Z_SHOULDER_CAP = 1.05    # v82 三轮：肩章球心高（盖胸/臂关节缝）

# v82：KayKit Adventurers 骨架骨名（源自现网 pipeline_chars.MATURE，同一角色包）
BONE_ROOT = "hips"


def _bone(rig, name):
    """v82：取骨对象（大小写/分隔容错），找不到返回 None——绝不抛错。"""
    b = rig.data.bones.get(name)
    if b is None:
        for cand in (name.lower(), name.capitalize(), name.replace(".", "_")):
            b = rig.data.bones.get(cand)
            if b is not None:
                break
    return b


# ---------------------------------------------------------------- 材质（精确名）----
_MATS: dict[str, bpy.types.Material] = {}


def _palette_skin():
    """v82：尽量取 art_style 色板里的肤色/布料色；取不到用固定 RGBA。"""
    def _try(key, fallback):
        try:
            from common import PAL  # noqa: PLC0415
            v = PAL.get(key)
            if v is not None:
                return tuple(v)
        except Exception:
            pass
        return fallback
    return {
        "real_skin": _try("skin_light", (0.87, 0.68, 0.55, 1.0)),
        "real_top": _try("navy", (0.16, 0.24, 0.42, 1.0)),
        "real_bottom": _try("charcoal", (0.16, 0.16, 0.18, 1.0)),
        "real_coat": _try("olive", (0.30, 0.34, 0.26, 1.0)),
        "real_shoes": _try("ink", (0.08, 0.08, 0.10, 1.0)),
        "real_hair": _try("cocoa", (0.28, 0.18, 0.11, 1.0)),
        "mouth": (0.55, 0.24, 0.24, 1.0),
        "sw_white": (0.94, 0.95, 0.97, 1.0),
        "sw_ink": (0.10, 0.10, 0.12, 1.0),
    }


PAL_S = _palette_skin()


def _alive(x) -> bool:
    """v82：Blender 坑：glTF 导出会 purge 无主材质，旧 Python 引用变死 StructRNA；
    访问 .name 抛 ReferenceError 即已失效。"""
    try:
        _ = x.name
        return True
    except ReferenceError:
        return False


def real_mat(name: str, rgba, rough: float = 0.6, metal: float = 0.0, emit: float = 0.0):
    """v82：创建/复用一个材质，**名字严格等于 name**（供 character.gd _REAL_PART / model_cache 识别）。"""
    cached = _MATS.get(name)
    if cached is not None and _alive(cached):
        return cached
    _MATS.pop(name, None)             # v82：死引用剔出缓存，重建
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.name = name
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
        if emit > 0.0:
            try:
                bsdf.inputs["Emission Color"].default_value = rgba
                bsdf.inputs["Emission Strength"].default_value = emit
            except KeyError:
                pass
    _MATS[name] = m
    return m


# ---------------------------------------------------------------- 几何基元（本地）----
def _prim(kind: str, name: str, loc, material, r=0.1, size=None, scale=None,
          verts: int = 16, r2=None):
    """v82：创建图元网格并赋材质；kind ∈ sphere/cyl/cone/box。返回对象（未绑定骨骼）。"""
    if kind == "sphere":
        bpy.ops.mesh.primitive_uv_sphere_add(segments=verts, ring_count=max(6, verts // 2),
                                             radius=r, location=loc)
    elif kind == "cyl":
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=(size or r * 2), location=loc)
    elif kind == "cone":
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=(r2 or 0.0),
                                        depth=(size or r * 2), location=loc)
    else:  # box
        bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.active_object
    o.name = name
    if kind == "box" and size:
        o.scale = (size[0], size[1], size[2])
    elif scale:
        o.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if kind != "box":
        bpy.ops.object.shade_smooth()
    o.data.materials.append(material)
    return o


def bind(obj: bpy.types.Object, bone: str, rig: bpy.types.Object) -> bpy.types.Object:
    """v82：刚性自动权重——整块网格全权重绑到一根骨，加 Armature 修改器并挂到骨架下。"""
    if _bone(rig, bone) is None:
        obj.parent = rig
        return obj
    vg = obj.vertex_groups.new(name=bone)
    vg.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
    obj.parent = rig
    md = obj.modifiers.new("Armature", "ARMATURE")
    md.object = rig
    return obj


def _mirror(sx: float) -> float:
    return sx


def _hcyl(name: str, loc, material, r: float, length: float, verts: int = 16):
    """v82：沿 X 轴的水平圆柱（A-pose 手臂 / 袖子）。"""
    o = _prim("cyl", name, loc, material, r=r, size=length, verts=verts)
    o.rotation_euler = (0.0, math.radians(90), 0.0)
    bpy.ops.object.transform_apply(rotation=True)
    return o


def build_body(rig, parts: list) -> None:
    """v82：卡通身体（按骨骼 rest/A-pose 摆位；左右对称部件绑对应 .l/.r 骨）。

    v82 交付修正：.l 骨在 +X（diag 实测 upperarm.l x=+0.212），初版左右接反；
    骨骼无 neck 骨，颈部件改绑 chest（转头时由头部网格自身遮盖接缝）。
    """
    skin = real_mat("real_skin", PAL_S["real_skin"], rough=0.55)
    # ---- 躯干（沿中轴；v82 三轮：关节处大重叠，动画摆姿势不露缝）----
    parts.append(bind(_prim("cyl", "pelvis", (0, 0, Z_HIP), skin, r=0.115, size=0.22, scale=(1.5, 1.0, 1.0)), "hips", rig))
    parts.append(bind(_prim("cyl", "belly", (0, 0, Z_BELLY), skin, r=0.125, size=0.26, scale=(1.4, 1.0, 1.0)), "spine", rig))
    parts.append(bind(_prim("cyl", "chest", (0, 0, Z_CHEST), skin, r=0.145, size=0.38, scale=(SHOULDER_W / 0.29, 1.0, 1.0)), "chest", rig))
    parts.append(bind(_prim("cyl", "neck", (0, 0, Z_NECK), skin, r=0.06, size=0.24), "chest", rig))   # v82 三轮：1.15→1.28，下埋胸上埋头
    # v82 三轮：肩关节由服装层 cloth_yoke（肩胸甲）覆盖，不再放皮肤肩球（会从甲侧鼓出）
    # ---- 头（球体变形，五官见 build_head）----
    head = _prim("sphere", "head", (0, 0, Z_HEAD_C), skin, r=HEAD_R, verts=24,
                 scale=(0.95, 1.0, 1.02))
    parts.append(bind(head, "head", rig))
    # ---- 四肢（左右；.l = +X）----
    for side, sx in (("l", 1.0), ("r", -1.0)):
        parts.append(bind(_hcyl(f"uarm.{side}", (X_UPPERARM_C * sx, 0, Z_ARM), skin, 0.05, 0.24), f"upperarm.{side}", rig))
        parts.append(bind(_hcyl(f"farm.{side}", (X_FOREARM_C * sx, 0, Z_ARM), skin, 0.044, 0.22), f"lowerarm.{side}", rig))
        parts.append(bind(_prim("sphere", f"hand.{side}", (X_HAND * sx, 0, Z_ARM), skin, r=0.05, verts=12, scale=(1.2, 1.0, 0.9)), f"hand.{side}", rig))
        lx = X_HIP * sx
        parts.append(bind(_prim("cyl", f"thigh.{side}", (lx, 0, Z_THIGH_C), skin, r=0.075, size=0.24), f"upperleg.{side}", rig))
        parts.append(bind(_prim("cyl", f"shin.{side}", (lx, 0, Z_SHIN_C), skin, r=0.058, size=0.17), f"lowerleg.{side}", rig))
        parts.append(bind(_prim("box", f"foot.{side}", (lx, -0.05, Z_FOOT), skin, size=(0.09, 0.20, 0.12)), f"foot.{side}", rig))


def build_head(rig, parts: list) -> None:
    """v82：头部五官（§9.2）——眼白/瞳孔/高光、眉毛、鼻、嘴、耳，全部绑到 head 骨。"""
    white = real_mat("sw_white", PAL_S["sw_white"], rough=0.4)
    ink = real_mat("sw_ink", PAL_S["sw_ink"], rough=0.3)
    glow = real_mat("Glow_eye", (1.0, 1.0, 1.0, 1.0), rough=0.3, emit=2.0)   # v82：Glow 前缀→model_cache 识别
    skin = real_mat("real_skin", PAL_S["real_skin"], rough=0.55)
    mouth = real_mat("mouth", PAL_S["mouth"], rough=0.5)
    hair = real_mat("real_hair", PAL_S["real_hair"], rough=0.7)

    front = -HEAD_R * 0.92          # v82：脸朝 Blender -Y（glTF +Z），五官在 -Y 侧
    # v82 三轮五官重做（特写实锤：眼白太大像死鱼眼、瞳孔扁条漂浮、眉毛悬空）：
    # 眼睛 = 小卵形眼白 + 大瞳孔盖满 + 高光点；眉毛贴头皮。
    eye_dx, eye_z = 0.058, HEAD_R * 0.10
    for sx in (-1.0, 1.0):
        ex = eye_dx * sx
        base = (ex, front + 0.008, Z_HEAD_C + eye_z)
        parts.append(bind(_prim("sphere", f"eyeball.{sx}", base, white, r=0.021, verts=16, scale=(0.85, 0.5, 1.15)), "head", rig))
        parts.append(bind(_prim("sphere", f"pupil.{sx}", (ex, front - 0.004, Z_HEAD_C + eye_z), ink, r=0.0135, verts=14,
                           scale=(0.8, 0.5, 1.1)), "head", rig))
        parts.append(bind(_prim("sphere", f"spec.{sx}", (ex + 0.006 * sx, front - 0.012, Z_HEAD_C + eye_z + 0.012), glow, r=0.004, verts=8), "head", rig))
        # v82：眉毛 = 扁 box（v82 三轮：下移到发帽缘以下，不再被刘海埋掉）
        parts.append(bind(_prim("box", f"brow.{sx}", (ex, front + 0.026, Z_HEAD_C + eye_z + 0.030), hair, size=(0.040, 0.012, 0.008)), "head", rig))
    # v82：鼻 = 小锥（朝前 -Y；v82 三轮：后缩贴脸，侧视不再外凸）
    nose = _prim("cone", "nose", (0, front + 0.012, Z_HEAD_C - 0.012), skin, r=0.016, size=0.030, verts=10)
    nose.rotation_euler = (math.radians(-90), 0, 0)
    bpy.ops.object.transform_apply(rotation=True)
    parts.append(bind(nose, "head", rig))
    # v82 三轮：嘴 = 贴脸薄唇线带（box，从任何角度都是细线；旧版平片外凸 2cm 成“黑洞”）
    parts.append(bind(_prim("box", "mouth", (0, -0.140, Z_HEAD_C - 0.07), mouth, size=(0.044, 0.010, 0.007)), "head", rig))
    # v82：耳 = 扁球，贴头两侧（v82 三轮：缩小，不再像耳机）
    for sx in (-1.0, 1.0):
        parts.append(bind(_prim("sphere", f"ear.{sx}", (HEAD_R * 0.90 * sx, 0, Z_HEAD_C - 0.01), skin, r=0.032, verts=12,
                               scale=(0.35, 0.9, 1.1)), "head", rig))


# ---------------------------------------------------------------- 导入骨架 ----
def import_rig():
    """v82：递归找 Knight.glb → 导入 → 返回 armature 对象（保留其所有 actions）。"""
    glb = next(iter(SRC.rglob("Knight.glb")), None)
    if glb is None:
        raise FileNotFoundError(f"未找到 Knight.glb：{SRC}")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb))
    rig = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
    if rig is None:
        raise RuntimeError("Knight.glb 未含骨架")
    return rig


def strip_original_meshes(rig) -> None:
    """v82：删除 KayKit 原网格（保留骨架与动作）。"""
    for o in list(bpy.data.objects):
        if o.type == "MESH":
            bpy.data.objects.remove(o, do_unlink=True)


# ---------------------------------------------------------------- 导出 ----
def join_parts(rig, parts: list):
    """v82：把所有部件合并成单网格 "Body"（顶点组/材质槽保留）。

    交付实锤：Godot 4.7 glTF 导入对 **48 个网格节点共享 1 个 skin** 的文件会剔除真实骨骼的动画轨道
    （Idle 只剩 7 条 IK 控制骨轨道 → 游戏内 T-pose）；adult_*（单网格节点）同样数据导入后 53 条轨道正常。
    故导出前合并为单网格。合并前先统一原点为世界原点，避免 join 后的节点偏移。"""
    meshes = [o for o in parts if o is not None and _alive(o) and o.type == "MESH"]
    if len(meshes) < 2:
        return meshes[0] if meshes else None
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.context.scene.cursor.location = (0, 0, 0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.ops.object.join()
    joined = bpy.context.active_object
    joined.name = "Body"
    return joined


def export_variant(rig, name: str, parts: list) -> None:
    """v82：把当前 rig+新网格导出为一个变体 glb（保留动画、蒙皮，不 apply 修改器）。

    v82 交付修正：只选择 rig 与 parts 列表——初版选“场景内全部 MESH”，把 Knight.glb 残留的
    Icosphere（无父装饰球）也带进了导出。"""
    OUT.mkdir(parents=True, exist_ok=True)
    dst = OUT / f"{name}.glb"
    # v82 交付实锤：这里必须置 "POSE"——实验对比：REST 下 export_force_sampling 把全部骨骼轨道
    # 采成首尾两帧常量（upperarm.l rot keys=2），Godot 导入器剪重复常量轨道后 Idle 只剩 7 条
    # IK 轨道 → 游戏 T-pose；POSE 下与 adult_a 一致（keys=26）。
    rig.data.pose_position = "POSE"
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    for o in parts:
        if o is not None and _alive(o) and o.type == "MESH":
            o.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.export_scene.gltf(
        filepath=str(dst), export_format="GLB", use_selection=True,
        export_animations=True, export_animation_mode="ACTIONS", export_force_sampling=True,
        export_yup=True, export_apply=False, export_skins=True, export_morph=True,
        export_lights=False, export_cameras=False)
    print(f"[char_v82] export {dst} ({dst.stat().st_size // 1024}KB)", flush=True)


# ---------------------------------------------------------------- 发型（§9.2 8 种）----
def _cap(rig, parts, hair, r_scale=(1.05, 1.05, 0.92)):
    """v82：基础发帽——**斜切上半球壳**（脸前高、脑后低），绑 head 骨。

    交付修正：初版是整球，把整张脸埋进头发里（预览图实锤）；bisect 斜平面切掉脸部区域。"""
    o = _prim("sphere", "hair_cap", (0, 0.01, Z_HEAD_C + HEAD_R * 0.12), hair,
              r=HEAD_R * 1.02, verts=20, scale=r_scale)
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    # 平面过 (0,0,头心+0.045)，法向 (0,+0.42,1)：-Y（脸）侧切口更高露出五官，+Y（脑后）侧盖到枕部
    bpy.ops.mesh.bisect(plane_co=(0, 0, Z_HEAD_C + 0.045), plane_no=(0, 0.42, 1.0),
                        clear_inner=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    parts.append(bind(o, "head", rig))
    return o


def build_hair(rig, parts, hair_id: int) -> None:
    """v82：按 id 生成 8 种独立发型网格（材质 real_hair，绑 head 骨）。0短发 1侧分 2寸头 3马尾 4波波头 5长直 6卷发 7丸子头。"""
    hair = real_mat("real_hair", PAL_S["real_hair"], rough=0.7)
    front = -HEAD_R
    if hair_id == 2:                       # 寸头：紧贴头皮的薄壳
        _cap(rig, parts, hair, r_scale=(1.02, 1.02, 0.86))
    elif hair_id == 1:                      # 侧分：发帽 + 一缕贴头皮的薄斜刘海（v82 三轮：不再是“砖头”）
        _cap(rig, parts, hair)
        parts.append(bind(_prim("box", "hair_sweep", (HEAD_R * 0.42, -0.095, Z_HEAD_C + HEAD_R * 0.52), hair,
                                size=(HEAD_R * 0.7, HEAD_R * 0.08, HEAD_R * 0.1)), "head", rig))
    elif hair_id == 3:                      # 马尾：发帽 + 脑后一束
        _cap(rig, parts, hair)
        tail = _prim("cyl", "hair_tail", (0, -front * 0.7, Z_HEAD_C + HEAD_R * 0.5), hair, r=0.05, size=0.34, verts=10)
        tail.rotation_euler = (math.radians(35), 0, 0)
        bpy.ops.object.transform_apply(rotation=True)
        parts.append(bind(tail, "head", rig))
    elif hair_id == 4:                      # 波波头：发帽 + 两侧及后垂到下颌
        _cap(rig, parts, hair, r_scale=(1.12, 1.10, 1.02))
        for sx in (-1.0, 1.0):
            parts.append(bind(_prim("box", f"hair_bob.{sx}", (HEAD_R * 0.92 * sx, 0, Z_HEAD_C - HEAD_R * 0.5), hair,
                                    size=(HEAD_R * 0.4, HEAD_R * 1.0, HEAD_R * 1.1)), "head", rig))
    elif hair_id == 5:                      # 长直：发帽 + 背部长发片到肩
        _cap(rig, parts, hair, r_scale=(1.10, 1.12, 1.05))
        parts.append(bind(_prim("box", "hair_long_back", (0, HEAD_R * 0.7, Z_HEAD_C - HEAD_R * 0.9), hair,
                                size=(HEAD_R * 1.7, HEAD_R * 0.45, HEAD_R * 2.4)), "head", rig))
    elif hair_id == 6:                      # 卷发：发帽 + 若干卷发球环绕
        _cap(rig, parts, hair, r_scale=(1.14, 1.14, 1.06))
        for k, ang in enumerate(range(0, 360, 45)):
            a = math.radians(ang)
            px = math.cos(a) * HEAD_R * 1.05
            py = math.sin(a) * HEAD_R * 1.05
            parts.append(bind(_prim("sphere", f"hair_curl.{k}", (px, py, Z_HEAD_C + HEAD_R * 0.35), hair,
                                    r=0.06, verts=10), "head", rig))
    elif hair_id == 7:                      # 丸子头：发帽 + 顶上一束丸子
        _cap(rig, parts, hair)
        parts.append(bind(_prim("sphere", "hair_bun", (0, HEAD_R * 0.2, Z_HEAD_C + HEAD_R * 1.1), hair,
                                r=0.09, verts=14), "head", rig))
    else:                                   # 0 短发（默认；v82 三轮：侧发改薄贴头，不再像耳机）
        _cap(rig, parts, hair, r_scale=(1.06, 1.06, 0.95))
        for sx in (-1.0, 1.0):
            parts.append(bind(_prim("box", f"hair_side.{sx}", (HEAD_R * 0.86 * sx, -0.01, Z_HEAD_C - HEAD_R * 0.08), hair,
                                    size=(0.016, HEAD_R * 0.55, HEAD_R * 0.5)), "head", rig))


# ---------------------------------------------------------------- 服装分层（§9.2）----
def build_clothing(rig, parts, spec: dict) -> None:
    """v82：上衣/外套 real_top/real_coat、裤子或裙子 real_bottom、鞋 real_shoes，均为略大于身体的壳，绑对应骨。

    仅用允许的材质名（real_top/real_bottom/real_coat/real_shoes）；hero 变体 detail=True 加领口/腰带/鞋带。
    """
    top = real_mat("real_top", PAL_S["real_top"], rough=0.8)
    bottom = real_mat("real_bottom", PAL_S["real_bottom"], rough=0.8)
    shoes = real_mat("real_shoes", PAL_S["real_shoes"], rough=0.5)
    # ---- 上衣（v82 三轮：肩宽腰窄 V 形锥体；半径必须包住躯干皮肤但不能宽于肩点）----
    parts.append(bind(_prim("cone", "cloth_top", (0, 0, 0.855), top, r=0.158, size=0.55, verts=20, r2=0.190,
                          scale=(1.25, 1.0, 1.0)), "chest", rig))
    parts.append(bind(_prim("cone", "cloth_waist", (0, 0, 0.585), top, r=0.158, size=0.20, verts=20, r2=0.168,
                          scale=(1.20, 1.0, 1.0)), "spine", rig))
    # 肩胸甲（绑 chest）：盖住肩关节，手臂下摆时仍嵌入甲内
    parts.append(bind(_prim("sphere", "cloth_yoke", (0, 0, 1.05), top, r=0.175, verts=20, scale=(1.20, 0.85, 0.45)), "chest", rig))
    for side, sx in (("l", 1.0), ("r", -1.0)):
        parts.append(bind(_hcyl(f"cloth_uarm.{side}", (0.356 * sx, 0, Z_ARM), top, 0.068, 0.30), f"upperarm.{side}", rig))
    # ---- 外套（卫衣/外套/hero）：更外层锥形 + 满袖（包到肘）----
    if spec.get("coat"):
        coat = real_mat("real_coat", PAL_S["real_coat"], rough=0.85)
        parts.append(bind(_prim("cone", "cloth_coat", (0, 0, 0.83), coat, r=0.172, size=0.62, verts=20, r2=0.208,
                              scale=(1.24, 1.0, 1.0)), "chest", rig))
        parts.append(bind(_prim("cone", "cloth_coat_hip", (0, 0, 0.545), coat, r=0.168, size=0.13, verts=20, r2=0.178,
                              scale=(1.14, 1.0, 1.0)), "hips", rig))
        for side, sx in (("l", 1.0), ("r", -1.0)):
            parts.append(bind(_hcyl(f"cloth_sleeve.{side}", (0.375 * sx, 0, Z_ARM), coat, 0.078, 0.35),
                              f"upperarm.{side}", rig))
            parts.append(bind(_hcyl(f"cloth_forearm.{side}", (0.615 * sx, 0, Z_ARM), coat, 0.07, 0.26),
                              f"lowerarm.{side}", rig))
    # ---- 下装：裤 or 裙（v82 三轮：裤到髋、裤脚到靴口，全程无皮肤暴露）----
    if spec.get("bottom") == "skirt":
        parts.append(bind(_prim("cone", "cloth_skirt", (0, 0, 0.36), bottom, r=0.26, size=0.36, verts=20, r2=0.14), "hips", rig))
        # v82 三轮：过膝袜（大腿也不露皮肤，裙下不空腿）
        for side, sx in (("l", 1.0), ("r", -1.0)):
            lx = X_HIP * sx
            parts.append(bind(_prim("cyl", f"cloth_thighstocking.{side}", (lx, 0, 0.40), bottom, r=0.084, size=0.32), f"upperleg.{side}", rig))
            parts.append(bind(_prim("cyl", f"cloth_stocking.{side}", (lx, 0, Z_SHIN_C - 0.02), bottom, r=0.062, size=0.30), f"lowerleg.{side}", rig))
    else:
        # 裆部遮片（v82 三轮：两裤管之间不再露骨盆皮肤）
        parts.append(bind(_prim("cyl", "cloth_crotch", (0, 0, 0.44), bottom, r=0.125, size=0.18, scale=(1.45, 1.05, 1.0)), "hips", rig))
        for side, sx in (("l", 1.0), ("r", -1.0)):
            lx = X_HIP * sx
            parts.append(bind(_prim("cyl", f"cloth_thigh.{side}", (lx, 0, Z_THIGH_C + 0.05), bottom, r=0.095, size=0.34), f"upperleg.{side}", rig))
            parts.append(bind(_prim("cyl", f"cloth_shin.{side}", (lx, 0, 0.22), bottom, r=0.078, size=0.32), f"lowerleg.{side}", rig))
    # ---- 鞋（v82 三轮：短靴，靴口接裤脚）----
    for side, sx in (("l", 1.0), ("r", -1.0)):
        parts.append(bind(_prim("box", f"cloth_shoe.{side}", (X_HIP * sx, -0.05, 0.075), shoes, size=(0.105, 0.23, 0.15)), f"foot.{side}", rig))
    # ---- hero 细节：领口 + 腰带 + 鞋带（v82 三轮：领口贴脖 r0.075；腰带贴衣摆 r0.15）----
    if spec.get("detail"):
        parts.append(bind(_prim("cyl", "cloth_collar", (0, 0, 1.145), top, r=0.075, size=0.06, verts=16), "chest", rig))
        parts.append(bind(_prim("cyl", "cloth_belt", (0, 0, 0.60), shoes, r=0.142, size=0.05, scale=(1.35, 1.05, 1.0)), "hips", rig))
        for side, sx in (("l", 1.0), ("r", -1.0)):
            parts.append(bind(_prim("box", f"cloth_lace.{side}", (X_HIP * sx, -0.13, 0.10), real_mat("sw_white", PAL_S["sw_white"], 0.4),
                                    size=(0.06, 0.02, 0.012)), f"foot.{side}", rig))


# ---------------------------------------------------------------- 形态键（§9.2 表情/眨眼）----
def add_shape_key(obj, name: str, deform) -> None:
    """v82：给网格加一个命名形态键，顶点坐标由 deform(local_co) 给出（已有同名的不重复加）。

    shape key 的 data.co 初始等于静止局部坐标；导出时 `export_morph=True` 会带出为 glTF morph target。
    """
    if obj is None or obj.type != "MESH":
        return
    if obj.data.shape_keys is None:
        obj.shape_key_add(name="Basis", from_mix=False)
    if name in [k.name for k in obj.data.shape_keys.key_blocks]:
        return
    key = obj.shape_key_add(name=name, from_mix=False)
    for i, v in enumerate(obj.data.vertices):
        try:
            key.data[i].co = deform(v.co)
        except Exception:  # noqa: BLE001
            key.data[i].co = v.co


def build_expressions(rig, parts) -> None:
    """v82：在**合并后的单网格**上按区域加形态键：嘴角 smile/sad/angry、眼白 blink、眉毛 angry。

    交付修正：初版逐部件加 shape key 后 join 会丢失；改为先 join 再按顶点到五官中心的空间距离判定区域。
    若客户端找不到形态键（H5 已做“找不到就跳过”兼容），自动降级为不显示表情，不报错。
    """
    body = next((o for o in parts if o is not None and o.name == "Body"), None)
    if body is None:
        return
    front = -HEAD_R * 0.92
    mouth_c = Vector((0, -0.140, Z_HEAD_C - 0.07))                      # v82 三轮：与 build_head 现位置同步
    eye_cs = [Vector((0.058 * s, front + 0.008, Z_HEAD_C + HEAD_R * 0.10)) for s in (-1.0, 1.0)]
    brow_cs = [Vector((0.058 * s, front + 0.026, Z_HEAD_C + HEAD_R * 0.10 + 0.030)) for s in (-1.0, 1.0)]

    def _mw(co):                      # 嘴角落权重：离嘴中心越近、越靠两侧越大
        if (co - mouth_c).length > 0.055:
            return 0.0
        return min(1.0, abs(co.x) / 0.036) ** 2

    def _near(co, c, r):
        return (co - c).length <= r

    def smile(co):
        return co + Vector((0, 0, 0.011 * _mw(co)))

    def sad(co):
        return co + Vector((0, 0, -0.011 * _mw(co)))

    def angry(co):
        d = Vector((0, 0, 0.006 - 0.014 * _mw(co))) if (co - mouth_c).length <= 0.055 else Vector((0, 0, 0))
        for bc in brow_cs:
            if _near(co, bc, 0.035):
                d = d + Vector((0, 0, -0.012 * (1.0 if bc.x > 0 else -1.0) * (1.0 if co.x * bc.x > 0 else 0.0)))
        return co + d

    def blink(co):
        for ec in eye_cs:
            if _near(co, ec, 0.036):
                return Vector((co.x, ec.y + (co.y - ec.y) * 0.15, co.z))
        return co

    add_shape_key(body, "smile", smile)
    add_shape_key(body, "sad", sad)
    add_shape_key(body, "angry", angry)
    add_shape_key(body, "blink", blink)


# ---------------------------------------------------------------- 变体表（§9.2 10 个）----
# v82：scale 女 1.65/男 1.75；hair 0~7；top/bottom 分层；coat 是否有外套；detail hero 专属。
VARIANTS: dict[str, dict] = {
    "hero_m": {"scale": 1.00, "hair": 1, "top": "shirt", "bottom": "pants", "coat": True, "detail": True},
    "hero_f": {"scale": 1.65 / 1.75, "hair": 5, "top": "shirt", "bottom": "skirt", "coat": True, "detail": True},
    "cit_a": {"scale": 1.00, "hair": 0, "top": "tee", "bottom": "pants", "coat": False, "detail": False},
    "cit_b": {"scale": 0.98, "hair": 2, "top": "tee", "bottom": "pants", "coat": False, "detail": False},
    "cit_c": {"scale": 1.65 / 1.75, "hair": 4, "top": "tee", "bottom": "skirt", "coat": False, "detail": False},
    "cit_d": {"scale": 1.02, "hair": 3, "top": "hoodie", "bottom": "pants", "coat": True, "detail": False},
    "cit_e": {"scale": 1.00, "hair": 6, "top": "shirt", "bottom": "pants", "coat": False, "detail": False},
    "cit_f": {"scale": 1.65 / 1.75, "hair": 7, "top": "tee", "bottom": "pants", "coat": False, "detail": False},
    "cit_g": {"scale": 1.01, "hair": 5, "top": "tee", "bottom": "pants", "coat": False, "detail": False},
    "cit_h": {"scale": 0.97, "hair": 1, "top": "hoodie", "bottom": "pants", "coat": True, "detail": False},
}


# ---------------------------------------------------------------- 主流程 ----
def build_variant(name: str, spec: dict) -> None:
    """v82：单变体 = 全新导入骨架 + 生成身体/五官/发型/服装 → 导出（每次重导入，互不污染）。

    H3 会在此后追加形态键 smile/angry/sad/blink 的导出。
    """
    rig = import_rig()
    strip_original_meshes(rig)
    parts: list = []
    build_body(rig, parts)
    build_head(rig, parts)
    build_hair(rig, parts, int(spec.get("hair", 0)))
    build_clothing(rig, parts, spec)
    body = join_parts(rig, parts)              # v82：先合并单网格（Godot 导入器对多节点共享 skin 会剔动画轨道）
    parts = [body] if body is not None else []  # v82：join 会删除部件对象，旧引用变死 StructRNA——列表必须重建
    build_expressions(rig, parts)               # v82：H5 在 Body 上按区域加 smile/angry/sad/blink 形态键
    scale = float(spec.get("scale", 1.0))
    if scale != 1.0:
        rig.scale = (scale, scale, scale)    # v82：统一缩骨架，子网格随父继承（女 1.65 / 男 1.75）
    bpy.context.view_layer.update()
    export_variant(rig, name, parts)


def main() -> None:
    # v82：10 变体全部生成（H4 在 manifest/asset_library 接入，文件缺失时游戏回落 adult_*）。
    only = set(a for a in _argv[2:] if not a.startswith("--"))
    for name, spec in VARIANTS.items():
        if only and name not in only:
            continue
        try:
            build_variant(name, spec)
        except Exception as e:  # noqa: BLE001
            print(f"[char_v82] FAIL {name}: {type(e).__name__} {e}", flush=True)


if __name__ == "__main__":
    main()
