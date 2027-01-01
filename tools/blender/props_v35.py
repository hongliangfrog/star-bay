"""v35 · 节庆与地标精修件（Blender 程序化建模 → glb）。
  blender -b --factory-startup -P tools/blender/props_v35.py -- client/assets/models/props_v35 [名字...]

统一约定：米制、原点在底面中心、正面朝 glTF -Z（Blender +Y）。
需要游戏端替换为发光材质的部件，材质名以 "Glow" 开头（model_cache.gd 会识别）。
"""
import math
import random
import sys
from pathlib import Path

import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = Path(argv[0] if argv else "client/assets/models/props_v35")
ONLY = set(argv[1:])
OUT.mkdir(parents=True, exist_ok=True)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name, rgb, rough=0.5, metal=0.0, emit=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit > 0:
        b.inputs["Emission Color"].default_value = (*rgb, 1.0)
        b.inputs["Emission Strength"].default_value = emit
    return m


def active():
    return bpy.context.active_object


def finish(o, m, bevel=0.0, sub=0, smooth=True):
    o.data.materials.append(m)
    if bevel > 0:
        md = o.modifiers.new("Bevel", "BEVEL")
        md.width = bevel
        md.segments = 2
    if sub > 0:
        md = o.modifiers.new("Sub", "SUBSURF")
        md.levels = sub
        md.render_levels = sub
    if smooth:
        bpy.ops.object.shade_smooth()
    return o


def box(size, loc, m, rot=(0, 0, 0), bevel=0.01, sub=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = active()
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, m, bevel, sub, smooth=sub > 0)


def cyl(r, h, loc, m, rot=(0, 0, 0), verts=24, bevel=0.0, sub=0):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=h, location=loc, rotation=rot, vertices=verts)
    return finish(active(), m, bevel, sub)


def sph(r, loc, m, scale=(1, 1, 1), sub=1):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=24, ring_count=12)
    o = active()
    o.scale = scale
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, m, 0, sub)


def export(name):
    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    zmin = min((o.matrix_world @ v.co).z for o in objs for v in o.data.vertices)
    for o in objs:
        o.location.z -= zmin
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB", export_apply=True, export_yup=True)
    print("OK", name, flush=True)


RED = (0.85, 0.1, 0.08)
GOLD = (0.95, 0.72, 0.2)
WOOD = (0.55, 0.38, 0.22)
WOOD_D = (0.3, 0.2, 0.12)
STONE = (0.62, 0.6, 0.56)
MARBLE = (0.92, 0.9, 0.85)
IRON = (0.12, 0.13, 0.15)


def lantern():
    # 8 瓣灯身：每瓣是压扁的球，绕 Z 轴排布，合起来形成竖向棱纹
    glow = mat("GlowLantern", RED, 0.5, 0, 3.0)
    g = mat("gold", GOLD, 0.3, 0.8)
    for i in range(8):
        a = math.tau * i / 8
        sph(0.26, (math.cos(a) * 0.08, math.sin(a) * 0.08, 0.55), glow, (0.55, 0.55, 1.0))
    cyl(0.16, 0.06, (0, 0, 0.86), g, verts=24, bevel=0.01)
    cyl(0.16, 0.06, (0, 0, 0.24), g, verts=24, bevel=0.01)
    cyl(0.015, 0.2, (0, 0, 0.98), g, verts=8)
    for i in range(12):
        a = math.tau * i / 12
        cyl(0.006, 0.22, (math.cos(a) * 0.08, math.sin(a) * 0.08, 0.1), mat("tassel", (0.9, 0.15, 0.1), 0.8), verts=6)


def market_stall():
    w = mat("wood", WOOD, 0.8)
    wd = mat("wood_d", WOOD_D, 0.85)
    c1 = mat("cloth_a", (0.95, 0.35, 0.35), 0.9)
    c2 = mat("cloth_b", (0.97, 0.95, 0.9), 0.9)
    box((2.4, 1.2, 0.9), (0, 0, 0.45), w, bevel=0.02)
    box((2.5, 1.3, 0.05), (0, 0, 0.92), wd, bevel=0.01)
    for sx in (-1.15, 1.15):
        for sy in (-0.55, 0.55):
            cyl(0.04, 2.4, (sx, sy, 1.2), wd, verts=12)
    # 顶棚：条纹布，带下垂的波浪边
    n = 8
    for i in range(n):
        x = -1.25 + (i + 0.5) * 2.5 / n
        box((2.5 / n, 1.6, 0.04), (x, 0, 2.45), c1 if i % 2 == 0 else c2, rot=(0.12, 0, 0), bevel=0)
        sph(0.16, (x, 0.82, 2.33), c1 if i % 2 == 0 else c2, (1.0, 0.3, 0.6), sub=0)
    # 货架
    box((2.2, 0.3, 0.04), (0, -0.45, 1.4), w, bevel=0.005)


def flower_arch():
    stem = mat("stem", (0.2, 0.5, 0.2), 0.8)
    cols = [(1.0, 0.55, 0.7), (1.0, 0.85, 0.3), (0.95, 0.45, 0.35), (0.75, 0.6, 0.95), (0.98, 0.98, 0.95)]
    mats = [mat(f"petal{i}", c, 0.9) for i, c in enumerate(cols)]
    random.seed(35)
    R = 4.0
    for i in range(40):
        a = math.pi * i / 39
        x, z = math.cos(a) * R, math.sin(a) * R + 0.3
        cyl(0.08, 0.3, (x, 0, z), stem, rot=(0, a - math.pi / 2, 0), verts=8)
        for k in range(2):
            sph(0.28 + random.random() * 0.1, (x + random.uniform(-0.2, 0.2), random.uniform(-0.3, 0.3), z + random.uniform(-0.15, 0.15)),
                mats[random.randrange(len(mats))], sub=1)
    for sx in (-R, R):
        cyl(0.18, 0.6, (sx, 0, 0.3), mat("pot", (0.7, 0.45, 0.3), 0.8), verts=16)


def castle_merlon():
    s = mat("stone", STONE, 0.9)
    o = box((1.4, 1.4, 0.8), (0, 0, 0.4), s, bevel=0.06)
    d = o.modifiers.new("Disp", "DISPLACE")
    tex = bpy.data.textures.new("rock", "CLOUDS")
    tex.noise_scale = 0.25
    d.texture = tex
    d.strength = 0.04
    sub = o.modifiers.new("Sub", "SUBSURF")
    sub.levels = 2
    o.modifiers.move(o.modifiers.find("Sub"), 0)


def column_doric():
    m = mat("marble", MARBLE, 0.4)
    h = 7.0
    cyl(0.55, h, (0, 0, h / 2 + 0.3), m, verts=40, bevel=0.0)
    # 20 条凹槽：用细长方块做布尔差集
    shaft = active()
    for i in range(20):
        a = math.tau * i / 20
        cutter = box((0.08, 0.08, h * 0.96), (math.cos(a) * 0.56, math.sin(a) * 0.56, h / 2 + 0.3), m, bevel=0)
        bo = shaft.modifiers.new(f"Flute{i}", "BOOLEAN")
        bo.operation = "DIFFERENCE"
        bo.object = cutter
        cutter.hide_render = True
        cutter.hide_viewport = True
    bpy.context.view_layer.objects.active = shaft
    for md in list(shaft.modifiers):
        bpy.ops.object.modifier_apply(modifier=md.name)
    for o in [o for o in bpy.data.objects if o.hide_viewport]:
        bpy.data.objects.remove(o, do_unlink=True)
    cyl(0.68, 0.3, (0, 0, 0.15), m, verts=40, bevel=0.02)                 # 柱础
    cyl(0.7, 0.25, (0, 0, h + 0.42), m, verts=40, bevel=0.02)             # 柱头圆盘
    box((1.5, 1.5, 0.22), (0, 0, h + 0.66), m, bevel=0.02)                 # 顶板


def park_bench():
    w = mat("wood", WOOD, 0.75)
    i = mat("iron", IRON, 0.4, 0.8)
    for k in range(5):
        box((1.8, 0.08, 0.04), (0, -0.2 + k * 0.1, 0.45), w, bevel=0.008)
    for k in range(3):
        box((1.8, 0.04, 0.08), (0, 0.28, 0.6 + k * 0.12), w, rot=(0.2, 0, 0), bevel=0.008)
    for sx in (-0.8, 0.8):
        # 铸铁侧架：弧形扶手 + 腿
        for k in range(8):
            a = math.pi * k / 7
            box((0.05, 0.05, 0.08), (sx, math.cos(a) * 0.25, 0.55 + math.sin(a) * 0.15), i, bevel=0.005)
        box((0.06, 0.06, 0.45), (sx, -0.22, 0.22), i, rot=(0.15, 0, 0), bevel=0.005)
        box((0.06, 0.06, 0.8), (sx, 0.26, 0.4), i, rot=(-0.2, 0, 0), bevel=0.005)


BUILDERS = {"lantern": lantern, "market_stall": market_stall, "flower_arch": flower_arch,
            "castle_merlon": castle_merlon, "column_doric": column_doric, "park_bench": park_bench}
for name, fn in BUILDERS.items():
    if ONLY and name not in ONLY:
        continue
    reset()
    fn()
    export(name)
