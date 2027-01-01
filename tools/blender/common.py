"""Blender 程序化资产公共库（v11）。

- 色板：从 client/scripts/core/art_style.gd 读取 ArtStyle.SW（与游戏内完全一致）
- 统一造型语言：所有体块 0.04m 倒角（Bevel 修改器，2 段）+ 加权法线
- 顶点色 AO：按高度与凹角近似烘焙到顶点色（导入 Godot 后 vertex_color 乘到 albedo）
- 导出：glTF 2.0 二进制（.glb），+Y 朝上，应用修改器
用法：在其它脚本里 `from common import *`（sys.path 已由调用脚本设置）。
"""
from __future__ import annotations

import math
import re
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "client" / "scripts" / "core" / "art_style.gd"
OUT = ROOT / "client" / "assets" / "models"
BEVEL = 0.04


def palette() -> dict[str, tuple[float, float, float, float]]:
    txt = ART.read_text(encoding="utf-8")
    start = txt.index("const SW := {")
    block = txt[start: txt.index("\n}", start)]
    out = {}
    for name, hx in re.findall(r'"([a-z_]+)":\s*Color\("#([0-9a-fA-F]{6})"\)', block):
        r, g, b = (int(hx[i:i + 2], 16) / 255 for i in (0, 2, 4))
        # sRGB → 线性（Blender 材质颜色是线性的）
        lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in (r, g, b)]
        out[name] = (*lin, 1.0)
    return out


PAL = palette()
_MATS: dict[str, bpy.types.Material] = {}


def reset_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.armatures, bpy.data.actions):
        for x in list(block):
            if x.users == 0:
                block.remove(x)
    _MATS.clear()


def mat(name: str, rough: float = 0.85, metal: float = 0.0, emit: float = 0.0, alpha: float = 1.0) -> bpy.types.Material:
    """色板材质（名字 = 色板键）；glTF 导出为 PBR baseColor / roughness / metallic / emissive。"""
    key = f"{name}_{rough}_{metal}_{emit}_{alpha}"
    if key in _MATS:
        return _MATS[key]
    m = bpy.data.materials.new(f"sw_{name}" + (f"_e{emit}" if emit else ""))
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    col = PAL.get(name, PAL["gray"])
    bsdf.inputs["Base Color"].default_value = col
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit > 0:
        bsdf.inputs["Emission Color"].default_value = col
        bsdf.inputs["Emission Strength"].default_value = emit
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        m.blend_method = "BLEND" if hasattr(m, "blend_method") else m.blend_method
    # 顶点色（AO）乘到底色
    vc = m.node_tree.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    mix = m.node_tree.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    mix.inputs[6].default_value = col
    m.node_tree.links.new(vc.outputs["Color"], mix.inputs[7])
    m.node_tree.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    _MATS[key] = m
    return m


def box(name: str, size, loc, material, bevel: float = BEVEL, parent=None) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    o.data.materials.append(material)
    if bevel > 0 and min(size) > bevel * 2.5:
        md = o.modifiers.new("bevel", "BEVEL")
        md.width = bevel
        md.segments = 2
        md.limit_method = "ANGLE"
        wn = o.modifiers.new("wn", "WEIGHTED_NORMAL")
        wn.keep_sharp = True
    if parent is not None:
        o.parent = parent
    return o


def cyl(name: str, r: float, h: float, loc, material, verts: int = 12, parent=None, r2: float | None = None) -> bpy.types.Object:
    if r2 is None:
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=h, location=loc)
    else:
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r2, depth=h, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.data.materials.append(material)
    bpy.ops.object.shade_smooth()
    if parent is not None:
        o.parent = parent
    return o


def sphere(name: str, r: float, loc, material, subdiv: int = 2, parent=None, scale=(1, 1, 1)) -> bpy.types.Object:
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdiv, radius=r, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    bpy.ops.object.transform_apply(scale=True)
    o.data.materials.append(material)
    bpy.ops.object.shade_flat()
    if parent is not None:
        o.parent = parent
    return o


def empty(name: str, loc=(0, 0, 0)) -> bpy.types.Object:
    o = bpy.data.objects.new(name, None)
    o.location = loc
    bpy.context.collection.objects.link(o)
    return o


def bake_vertex_ao(obj: bpy.types.Object, ground_ao: float = 0.72, height: float = 1.4) -> None:
    """近似 AO：离地越近越暗 + 顶点法线朝下更暗；写入顶点色 'Col'。"""
    if obj.type != "MESH":
        return
    me = obj.data
    if "Col" not in me.color_attributes:
        me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    ca = me.color_attributes["Col"]
    mw = obj.matrix_world
    for poly in me.polygons:
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index]
            wz = (mw @ v.co).z
            n = (mw.to_3x3() @ v.normal).normalized()
            k = ground_ao + (1 - ground_ao) * min(1.0, max(0.0, wz / height))
            k *= 0.88 + 0.12 * (n.z * 0.5 + 0.5)
            ca.data[li].color = (k, k, k, 1.0)


def finalize(objs=None) -> None:
    for o in (objs or bpy.context.scene.objects):
        if o.type == "MESH":
            bpy.context.view_layer.objects.active = o
            bake_vertex_ao(o)


def export(rel_path: str, root: bpy.types.Object | None = None) -> Path:
    out = OUT / rel_path
    out.parent.mkdir(parents=True, exist_ok=True)
    finalize()
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=str(out), export_format="GLB", use_selection=True, export_apply=True,
                              export_yup=True, export_attributes=True, export_animations=True)
    print(f"[export] {out}")
    return out


def join_under(root_name: str) -> bpy.types.Object:
    """把场景里所有无父物体挂到一个空物体下（导出后在 Godot 里是一个 Node3D 根）。"""
    root = empty(root_name)
    for o in list(bpy.context.scene.objects):
        if o is not root and o.parent is None:
            o.parent = root
    return root
