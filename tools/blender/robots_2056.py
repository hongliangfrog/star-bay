"""v29 · 2056 人机共生机器人高精度模型（Blender 程序化建模 → glb）。
  blender -b --factory-startup -P tools/blender/robots_2056.py -- client/assets/models/robots [名字...]

六种形态（与 content/lore/2056_robots.md、props_lib.gd 的 bot_* 一一对应）：
  bot_companion 家庭陪伴型 / bot_industrial 产业协作型 / bot_medic 医疗看护型
  bot_service 城市服务型（四足）/ bot_tutor 教育伴学型（悬浮环）/ bot_rescue 探索应急型（六足）
相比游戏内程序化版本：倒角（Bevel）+ 细分平滑（Subsurf）+ 面板缝线（凹槽）+ 自发光材质，
尺寸与朝向对齐游戏约定：米制、原点在底面中心、正面朝 glTF -Z（与 props_lib 一致）。
游戏端：props_lib.make() 发现 res://assets/models/robots/<kind>.glb 存在时优先实例化该模型。
"""
import math
import sys
from pathlib import Path

import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = Path(argv[0] if argv else "client/assets/models/robots")
ONLY = set(argv[1:])
OUT.mkdir(parents=True, exist_ok=True)


# ------------------------------------------------------------ 工具 ----
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name, rgb, rough=0.4, metal=0.0, emit=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit > 0.0:
        b.inputs["Emission Color"].default_value = (*rgb, 1.0)
        b.inputs["Emission Strength"].default_value = emit
    return m


def finish(o, m, bevel=0.02, subsurf=1):
    o.data.materials.append(m)
    if bevel > 0:
        bv = o.modifiers.new("Bevel", "BEVEL")
        bv.width = bevel
        bv.segments = 3
    if subsurf > 0:
        ss = o.modifiers.new("Sub", "SUBSURF")
        ss.levels = subsurf
        ss.render_levels = subsurf
    bpy.ops.object.shade_smooth()
    return o


# Blender 坐标：Z 向上，游戏正面 -Z(glTF) = Blender +Y
def box(name, size, loc, m, rot=(0, 0, 0), bevel=0.02, sub=1):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, m, bevel, sub)


def cyl(name, r, h, loc, m, rot=(0, 0, 0), verts=24, bevel=0.01, sub=0):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=h, location=loc, rotation=rot, vertices=verts)
    o = bpy.context.active_object
    o.name = name
    return finish(o, m, bevel, sub)


def sph(name, r, loc, m, scale=(1, 1, 1), sub=2):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=32, ring_count=16)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, m, 0, sub)


def torus(name, R, r, loc, m):
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, location=loc, major_segments=48, minor_segments=12)
    o = bpy.context.active_object
    o.name = name
    return finish(o, m, 0, 0)


def export(name):
    # 原点：底面中心
    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    zmin = min((o.matrix_world @ v.co).z for o in objs for v in o.data.vertices)
    for o in objs:
        o.location.z -= zmin
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB", export_apply=True, export_yup=True)
    print("OK", name, flush=True)


WHITE = (0.93, 0.94, 0.95)
INK = (0.08, 0.09, 0.11)
GRAPH = (0.22, 0.24, 0.27)
AMBER = (0.95, 0.65, 0.12)
CYAN = (0.2, 0.9, 1.0)
ORANGE = (0.95, 0.42, 0.1)
LAV = (0.78, 0.72, 0.95)
PINK = (1.0, 0.35, 0.7)
RED = (0.9, 0.12, 0.12)


# ------------------------------------------------------------ 六种形态 ----
def bot_companion():
    w = mat("shell", WHITE, 0.25)
    f = mat("face", CYAN, 0.1, 0, 4.0)
    g = mat("joint", (0.7, 0.74, 0.8), 0.35, 0.3)
    sph("Body", 0.28, (0, 0, 0.58), w, (1, 0.9, 1.3))
    sph("Head", 0.21, (0, 0, 1.05), w, (1.05, 1, 0.95))
    sph("Face", 0.16, (0, 0.12, 1.05), f, (0.95, 0.35, 0.8))
    for s in (-1, 1):
        sph(f"Eye{s}", 0.025, (s * 0.06, 0.18, 1.08), mat("eye", (1, 1, 1), 0.1, 0, 6.0))
        cyl(f"Arm{s}", 0.05, 0.5, (s * 0.31, 0, 0.58), w, (0, s * 0.3, 0), 16, 0.01, 1)
        sph(f"Hand{s}", 0.06, (s * 0.38, 0, 0.33), g)
    cyl("Base", 0.24, 0.1, (0, 0, 0.05), g, verts=32)
    torus("Ring", 0.24, 0.015, (0, 0, 0.1), f)


def bot_industrial():
    y = mat("paint", AMBER, 0.35, 0.2)
    k = mat("black", INK, 0.5, 0.3)
    m = mat("steel", (0.6, 0.62, 0.65), 0.25, 0.9)
    box("Chassis", (0.9, 0.6, 0.3), (0, 0, 0.15), k, bevel=0.04, sub=0)
    for s in (-1, 1):
        cyl(f"Track{s}", 0.15, 0.62, (s * 0.42, 0, 0.15), k, (math.pi / 2, 0, 0), 24, 0.02)
    box("Torso", (0.7, 0.5, 0.55), (0, 0, 0.62), y, bevel=0.05, sub=0)
    for i in range(5):
        box(f"Stripe{i}", (0.04, 0.02, 0.5), (-0.3 + i * 0.15, 0.26, 0.62), k, (0, 0, 0.6), 0, 0)
    box("Sensor", (0.3, 0.1, 0.12), (0, 0.26, 0.82), mat("lens", CYAN, 0.1, 0, 3.0), bevel=0.02, sub=0)
    for s in (-1, 1):
        sph(f"Shoulder{s}", 0.09, (s * 0.4, 0, 0.9), m)
        cyl(f"Upper{s}", 0.055, 0.5, (s * 0.4, 0.05, 1.15), y, (0.3, 0, 0), 16, 0.01)
        sph(f"Elbow{s}", 0.07, (s * 0.4, 0.13, 1.38), m)
        cyl(f"Fore{s}", 0.045, 0.42, (s * 0.4, 0.3, 1.3), y, (1.3, 0, 0), 16, 0.01)
        for j in (-1, 1):
            box(f"Claw{s}{j}", (0.02, 0.1, 0.03), (s * 0.4 + j * 0.03, 0.52, 1.26), m, bevel=0.005, sub=0)


def bot_medic():
    w = mat("sterile", WHITE, 0.15, 0.05)
    c = mat("cross", RED, 0.3, 0, 3.0)
    b = mat("blue", (0.5, 0.75, 1.0), 0.1, 0, 3.0)
    cyl("Column", 0.24, 1.0, (0, 0, 0.5), w, verts=32, bevel=0.03, sub=1)
    sph("Head", 0.19, (0, 0, 1.16), w, (1, 1, 0.9))
    box("Visor", (0.28, 0.05, 0.08), (0, 0.16, 1.18), b, bevel=0.02, sub=0)
    box("CrossV", (0.05, 0.02, 0.16), (0, 0.245, 0.72), c, bevel=0.005, sub=0)
    box("CrossH", (0.16, 0.02, 0.05), (0, 0.245, 0.72), c, bevel=0.005, sub=0)
    for s in (-1, 1):
        sph(f"J1{s}", 0.05, (s * 0.26, 0, 0.88), w)
        cyl(f"A1{s}", 0.035, 0.4, (s * 0.4, 0.1, 0.8), w, (0.6, s * 0.9, 0), 16, 0.01, 1)
        sph(f"J2{s}", 0.04, (s * 0.52, 0.22, 0.68), w)
        cyl(f"A2{s}", 0.028, 0.32, (s * 0.52, 0.38, 0.62), w, (1.2, 0, 0), 16, 0.01, 1)
    torus("Base", 0.26, 0.02, (0, 0, 0.02), b)


def bot_service():
    g = mat("body", GRAPH, 0.35, 0.4)
    k = mat("leg", INK, 0.45, 0.5)
    a = mat("pack", AMBER, 0.4, 0.1)
    l = mat("band", CYAN, 0.1, 0, 3.0)
    box("Torso", (0.42, 0.72, 0.2), (0, 0, 0.48), g, bevel=0.04, sub=1)
    box("Band", (0.44, 0.5, 0.03), (0, 0, 0.59), l, bevel=0.01, sub=0)
    box("Pack", (0.32, 0.3, 0.22), (0, -0.2, 0.68), a, bevel=0.03, sub=0)
    sph("Head", 0.1, (0, 0.4, 0.52), g, (1, 1.2, 0.8))
    sph("Lens", 0.04, (0, 0.5, 0.53), l)
    for sx in (-1, 1):
        for sy in (-1, 1):
            base = (sx * 0.22, sy * 0.3, 0.44)
            sph(f"Hip{sx}{sy}", 0.05, base, k)
            cyl(f"Th{sx}{sy}", 0.035, 0.26, (base[0], base[1] - sy * 0.05, 0.32), k, (-sy * 0.4, 0, 0), 16, 0.01)
            sph(f"Kn{sx}{sy}", 0.04, (base[0], base[1] - sy * 0.1, 0.2), k)
            cyl(f"Sh{sx}{sy}", 0.03, 0.22, (base[0], base[1] - sy * 0.02, 0.1), k, (sy * 0.35, 0, 0), 16, 0.01)
            sph(f"Ft{sx}{sy}", 0.04, (base[0], base[1] + sy * 0.03, 0.02), mat("rubber", (0.05, 0.05, 0.05), 0.9))


def bot_tutor():
    b = mat("lav", LAV, 0.2, 0.1)
    f = mat("face", CYAN, 0.1, 0, 3.5)
    r = mat("ring", PINK, 0.1, 0, 4.0)
    torus("HoverRing", 0.19, 0.03, (0, 0, 0.18), r)
    sph("Body", 0.24, (0, 0, 0.66), b, (1, 1, 1.15))
    sph("Face", 0.15, (0, 0.14, 0.7), f, (0.95, 0.3, 0.75))
    for s in (-1, 1):
        sph(f"Ear{s}", 0.05, (s * 0.24, 0, 0.8), r)
    torus("Halo", 0.12, 0.012, (0, 0, 0.98), r)


def bot_rescue():
    o = mat("orange", ORANGE, 0.4, 0.2)
    k = mat("black", INK, 0.5, 0.4)
    lamp = mat("lamp", (1.0, 0.85, 0.5), 0.1, 0, 6.0)
    cyl("Body", 0.18, 0.62, (0, 0, 0.42), o, (math.pi / 2, 0, 0), 24, 0.03, 1)
    box("Armor", (0.3, 0.5, 0.06), (0, 0, 0.6), k, bevel=0.02, sub=0)
    cyl("Lamp", 0.07, 0.08, (0, 0.36, 0.48), lamp, (math.pi / 2, 0, 0), 20)
    for i in range(3):
        for s in (-1, 1):
            y = -0.22 + i * 0.22
            sph(f"Hip{i}{s}", 0.04, (s * 0.17, y, 0.42), k)
            cyl(f"Up{i}{s}", 0.022, 0.3, (s * 0.3, y, 0.48), k, (0, s * 1.1, 0), 12, 0.005)
            sph(f"Kn{i}{s}", 0.03, (s * 0.43, y, 0.55), o)
            cyl(f"Lo{i}{s}", 0.018, 0.5, (s * 0.5, y, 0.3), k, (0, s * 0.25, 0), 12, 0.005)
    cyl("ArmBase", 0.05, 0.12, (0, 0.2, 0.64), k, verts=16)
    cyl("Arm", 0.025, 0.4, (0, 0.38, 0.72), o, (1.1, 0, 0), 12, 0.005)


BUILDERS = {k: v for k, v in globals().items() if k.startswith("bot_")}
for name, fn in BUILDERS.items():
    if ONLY and name not in ONLY:
        continue
    reset()
    fn()
    export(name)
