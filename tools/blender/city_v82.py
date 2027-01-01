"""v82 · 城市元素 60 种程序化建模（§9.3 R9，I2~I5）→ glb。
  blender -b --factory-startup -P tools/blender/city_v82.py -- client/assets/models/city_v82 [名字...]

统一约定（与 props_v35.py 一致）：米制、原点在底面中心、正面朝 glTF -Z（Blender +Y）。
需要游戏端替换为发光材质的部件，材质名以 "Glow" 开头（model_cache.gd 会识别）。
每个模型一个生成函数 `def m_<model>():`，<model> 与 content/city/elements_v82.yaml 的 model 字段同名。
分块落地：I2=1~17（休闲/公园/广场）、I3=18~33（美食街/商业）、I4=34~49（交通）、I5=50~60（市政/自然）。
"""
import math
import sys
from pathlib import Path

import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = Path(argv[0] if argv else "client/assets/models/city_v82")
ONLY = set(a for a in argv[1:] if not a.startswith("--"))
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


def cone(r, h, loc, m, rot=(0, 0, 0), verts=24, bevel=0.0):
    # v82：锥体（亭顶 / 塔尖）。Blender 锥默认 +Z 为尖。
    bpy.ops.mesh.primitive_cone_add(radius1=r, depth=h, location=loc, rotation=rot, vertices=verts)
    return finish(active(), m, bevel, 0)


def export(name):
    # 底面对齐 z=0（游戏端按原点落地）
    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    if not objs:
        print("EMPTY", name, flush=True)
        return
    zmin = min((o.matrix_world @ v.co).z for o in objs for v in o.data.vertices)
    for o in objs:
        o.location.z -= zmin
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB",
                              export_apply=True, export_yup=True)
    print("OK", name, flush=True)


# --------------------------------------------------------------- 色板 ----
WOOD = (0.55, 0.38, 0.22)
WOOD_D = (0.3, 0.2, 0.12)
STONE = (0.62, 0.6, 0.56)
MARBLE = (0.92, 0.9, 0.85)
IRON = (0.12, 0.13, 0.15)
WHITE = (0.92, 0.92, 0.9)
RED = (0.85, 0.1, 0.08)
GOLD = (0.95, 0.72, 0.2)
GREEN = (0.2, 0.55, 0.25)
SAND = (0.9, 0.8, 0.55)
KITE_COLORS = [(0.9, 0.2, 0.2), (0.2, 0.5, 0.9), (0.95, 0.75, 0.2),
               (0.55, 0.3, 0.85), (0.2, 0.7, 0.45), (0.95, 0.5, 0.15)]


# ============================================================ 1~2 休闲 ====
def m_kite_stall():
    """1 风筝摊：木架 + 挂着 6 只彩色风筝（§9.3 表 #1，交互 kite）。"""
    w = mat("wood", WOOD, 0.8)
    wd = mat("wood_d", WOOD_D, 0.85)
    box((2.6, 1.1, 0.06), (0, 0, 0.9), w, rot=(-0.08, 0, 0))          # 台面
    for sx in (-1.2, 1.2):                                            # 桌腿
        for sy in (-0.45, 0.45):
            box((0.08, 0.08, 0.9), (sx, sy, 0.45), wd)
    for i in range(6):                                                # 立着展示的 6 只风筝（菱形薄板插在台面）
        a = -1.05 + i * 0.42
        c = mat(f"GlowKite{i}", KITE_COLORS[i % 6], 0.6, 0, 0.25)
        box((0.34, 0.03, 0.5), (a, 0, 1.2), c, rot=(0, math.radians(45), 0), bevel=0)
    for sx in (-1.25, 1.25):                                          # 两根旗杆 + 遮阳布
        cyl(0.035, 2.6, (sx, -0.5, 1.3), wd, verts=12)
    box((2.7, 1.3, 0.04), (0, -0.1, 2.55), mat("cloth", (0.95, 0.35, 0.35), 0.9), rot=(0.18, 0, 0))


def m_kite_flying():
    """2 天上的风筝：菱形 + 尾巴（§9.3 表 #2，游戏里飘动）。"""
    c = mat("GlowKiteBody", (0.9, 0.25, 0.2), 0.6, 0, 0.3)
    box((0.9, 0.03, 1.2), (0, 0, 0), c, rot=(0, math.radians(45), 0), bevel=0)
    st = mat("kite_stick", (0.4, 0.3, 0.15), 0.8)
    box((0.95, 0.02, 0.03), (0, 0.02, 0), st, bevel=0)
    box((0.03, 0.02, 1.25), (0, 0.02, 0), st, bevel=0)
    t = mat("kite_tail", (0.95, 0.8, 0.25), 0.7)
    for i in range(6):                                                 # 波浪尾巴
        box((0.08, 0.02, 0.05), (0.12 * math.sin(i * 1.3), 0, -0.75 - i * 0.22), t, bevel=0)


# =========================================================== 3~12 公园 ====
def m_park_gazebo():
    """3 凉亭：六角亭 + 坐凳（§9.3 表 #3，可坐）。"""
    st = mat("stone", STONE, 0.7)
    wd = mat("wood", WOOD, 0.8)
    ir = mat("iron", IRON, 0.4, 0.8)
    cyl(2.0, 0.15, (0, 0, 0.075), st, verts=6)                        # 六角地砖台
    for i in range(6):                                                # 六角柱
        a = math.tau * i / 6
        cyl(0.09, 2.4, (math.cos(a) * 1.7, math.sin(a) * 1.7, 1.3), wd, verts=12)
    cone(2.1, 1.1, (0, 0, 3.05), mat("roof", (0.25, 0.35, 0.45), 0.6), verts=6)   # 六角攒尖顶
    cyl(0.12, 0.35, (0, 0, 3.75), mat("finial", GOLD, 0.3, 0.8), verts=8)
    for i in range(6):                                                # 环形坐凳（隔柱摆放 3 条凳）
        if i % 2:
            continue
        a = math.tau * i / 6
        box((1.0, 0.35, 0.08), (math.cos(a) * 1.35, math.sin(a) * 1.35, 0.55), wd, rot=(0, 0, a))
        box((0.08, 0.3, 0.35), (math.cos(a) * 1.35, math.sin(a) * 1.35, 0.35), ir, rot=(0, 0, a))


def m_park_fountain():
    """4 公园喷泉：三层水盘 + Glow 水（§9.3 表 #4）。"""
    st = mat("stone", STONE, 0.7)
    water = mat("GlowWater", (0.25, 0.55, 0.8), 0.15, 0, 0.5)
    cyl(2.6, 0.5, (0, 0, 0.25), st, verts=32)                         # 底层大池
    cyl(2.4, 0.12, (0, 0, 0.5), water, verts=32)
    cyl(0.35, 1.0, (0, 0, 0.9), st, verts=16)                         # 中柱
    cyl(1.3, 0.25, (0, 0, 1.4), st, verts=24)                         # 二层盘
    cyl(1.15, 0.1, (0, 0, 1.55), water, verts=24)
    cyl(0.25, 0.5, (0, 0, 1.75), st, verts=12)
    cyl(0.6, 0.15, (0, 0, 2.05), st, verts=16)                        # 三层小盘
    cyl(0.5, 0.08, (0, 0, 2.15), water, verts=16)
    sph(0.16, (0, 0, 2.35), water, sub=1)                             # 顶水珠


def m_park_slide():
    """5 滑梯：平台 + 滑道 + 梯子（§9.3 表 #5）。"""
    m1 = mat("slide_body", (0.2, 0.5, 0.85), 0.4)
    m2 = mat("slide_lane", (0.9, 0.65, 0.15), 0.35)
    st = mat("steel", (0.6, 0.62, 0.65), 0.35, 0.8)
    box((1.2, 1.2, 0.08), (0, 0, 1.7), m1)                            # 平台
    for sx in (-0.5, 0.5):
        for sy in (-0.5, 0.5):
            box((0.08, 0.08, 1.7), (sx, sy, 0.85), st)               # 支柱
    box((0.7, 0.05, 2.4), (0, 1.6, 0.85), m2, rot=(math.radians(40), 0, 0))   # 滑道（沿 +Y 前侧下伸）
    for sx in (-0.42, 0.42):                                          # 滑道两侧护栏
        box((0.06, 0.05, 2.4), (sx, 1.6, 1.05), m1, rot=(math.radians(40), 0, 0), bevel=0)
    for k in range(5):                                                # 后梯
        box((0.9, 0.05, 0.05), (0, -0.9 - k * 0.02, 0.35 + k * 0.32), st, bevel=0)
    for sx in (-0.42, 0.42):
        box((0.06, 0.06, 1.85), (sx, -1.0, 0.9), st, rot=(math.radians(8), 0, 0))


def m_park_swing():
    """6 秋千：A 字架 + 2 个座（§9.3 表 #6）。"""
    st = mat("steel", (0.65, 0.2, 0.25), 0.4, 0.6)
    for sx in (-1.6, 1.6):                                            # 两端 A 字架
        cyl(0.07, 2.8, (sx, -0.45, 1.3), st, rot=(math.radians(18), 0, 0), verts=12)
        cyl(0.07, 2.8, (sx, 0.45, 1.3), st, rot=(math.radians(-18), 0, 0), verts=12)
    cyl(0.07, 3.6, (0, 0, 2.5), st, rot=(0, math.radians(90), 0), verts=12)    # 上横杆
    rope = mat("rope", (0.85, 0.75, 0.5), 0.9)
    seat = mat("seat", (0.15, 0.35, 0.6), 0.5)
    for oy in (-0.7, 0.7):                                            # 两副秋千
        for sx in (-0.25, 0.25):
            box((0.02, 0.02, 1.9), (sx, oy, 1.5), rope, bevel=0)
        box((0.6, 0.25, 0.05), (0, oy, 0.55), seat)


def m_park_seesaw():
    """7 跷跷板（§9.3 表 #7）：支点 + 微倾板 + 把手。"""
    base = mat("seesaw_base", (0.5, 0.5, 0.52), 0.6)
    board = mat("seesaw_board", (0.85, 0.55, 0.15), 0.5)
    rr = mat("seesaw_rubber", (0.9, 0.25, 0.3), 0.6)
    box((0.5, 0.6, 0.7), (0, 0, 0.35), base)
    box((3.6, 0.35, 0.08), (0, 0, 0.82), board, rot=(0, math.radians(6), 0))
    for sx in (-1.7, 1.7):
        box((0.05, 0.05, 0.5), (sx, 0, 1.1), rr, rot=(0, math.radians(6), 0))   # 端部把手
        box((0.2, 0.06, 0.05), (sx, 0, 1.35), rr, rot=(0, math.radians(6), 0), bevel=0)


def m_park_sandbox():
    """8 沙池（§9.3 表 #8）：围板 + 沙面 + 小玩具色点。"""
    wd = mat("wood_d", WOOD_D, 0.85)
    sd = mat("sand", SAND, 0.95)
    for i in range(4):                                                # 四周围板
        a = math.tau * i / 4
        box((2.4, 0.12, 0.35), (math.cos(a) * 1.2, math.sin(a) * 1.2, 0.17), wd, rot=(0, 0, a))
    box((2.3, 2.3, 0.2), (0, 0, 0.1), sd, bevel=0)                    # 沙面
    toy = mat("bucket", (0.9, 0.3, 0.35), 0.6)
    cyl(0.12, 0.16, (0.5, -0.4, 0.28), toy, verts=12)
    cyl(0.09, 0.13, (-0.6, 0.5, 0.26), mat("shovel", (0.3, 0.6, 0.3), 0.6), verts=10)


def m_park_fitness():
    """9 户外健身器（§9.3 表 #9）：3 件套（漫步机 / 扭腰器 / 单杠）。"""
    st = mat("steel_g", (0.72, 0.74, 0.78), 0.35, 0.85)
    yc = mat("yellow", (0.9, 0.7, 0.1), 0.4, 0.3)
    for sx in (-2.6, 0.0, 2.6):                                       # 三台共用立柱风格
        box((0.1, 0.1, 2.2), (sx, 0, 1.1), st)
    # 漫步机：立柱 + 两摆杆踏板
    for dz in (-0.3, 0.3):
        box((0.05, 0.05, 1.4), (-2.6, dz, 1.35), yc, rot=(math.radians(12 if dz > 0 else -12), 0, 0), bevel=0)
        box((0.3, 0.14, 0.04), (-2.6, dz, 0.68), st)
    # 扭腰器：转盘 + 扶圈
    cyl(0.4, 0.08, (0, 0, 0.1), yc, verts=20)
    cyl(0.04, 1.3, (0.35, 0, 0.8), st, verts=10)
    tor = bpy.ops.mesh.primitive_torus_add if hasattr(bpy.ops.mesh, "primitive_torus_add") else None
    if tor:
        bpy.ops.mesh.primitive_torus_add(major_radius=0.35, minor_radius=0.03, location=(0, 0, 1.4))
        finish(active(), st, 0, 0)
    # 高低单杠：横杠两根
    for h in (1.2, 2.0):
        box((0.06, 0.06, 1.2), (2.0, 0, h), st, rot=(0, math.radians(90), 0), bevel=0)


def m_park_flowerbed():
    """10 花坛（§9.3 表 #10）：圆形石沿 + 多色花。"""
    st = mat("stone", STONE, 0.75)
    soil = mat("soil", (0.25, 0.18, 0.12), 0.95)
    cyl(1.5, 0.35, (0, 0, 0.175), st, verts=28)
    cyl(1.3, 0.1, (0, 0, 0.35), soil, verts=28)
    colors = [(0.9, 0.25, 0.35), (0.95, 0.8, 0.2), (0.75, 0.35, 0.85), (0.95, 0.5, 0.25)]
    for i in range(14):
        a = math.tau * i / 14
        r = 0.5 if i % 2 else 0.95
        sph(0.1, (math.cos(a) * r, math.sin(a) * r, 0.48), mat(f"flower{i % 4}", colors[i % 4], 0.8), (1, 1, 0.7), sub=0)
        cyl(0.015, 0.2, (math.cos(a) * r, math.sin(a) * r, 0.36), mat("stem", GREEN, 0.8), verts=6)


def m_park_lamp():
    """11 公园灯（§9.3 表 #11）：复古双头路灯。"""
    ir = mat("iron", IRON, 0.45, 0.75)
    gl = mat("GlowLamp", (1.0, 0.85, 0.55), 0.3, 0, 3.0)
    cyl(0.28, 0.2, (0, 0, 0.1), ir, verts=16)                         # 底座
    cyl(0.07, 3.2, (0, 0, 1.7), ir, verts=12)                         # 灯柱
    for sx in (-1, 1):                                                # 双弯臂 + 灯头
        box((0.5, 0.05, 0.05), (sx * 0.3, 0, 3.3), ir, rot=(0, math.radians(18), 0), bevel=0)
        cone(0.22, 0.3, (sx * 0.55, 0, 3.42), ir, verts=12)
        sph(0.13, (sx * 0.55, 0, 3.3), gl, (1, 1, 0.8))


def m_park_bin():
    """12 分类垃圾桶（§9.3 表 #12）：4 色一组。"""
    colors = [(0.2, 0.45, 0.85), (0.85, 0.3, 0.25), (0.25, 0.65, 0.3), (0.85, 0.7, 0.15)]
    lid = mat("bin_lid", (0.2, 0.22, 0.24), 0.5, 0.6)
    base = mat("bin_base", (0.3, 0.32, 0.34), 0.6, 0.4)
    for i, c in enumerate(colors):
        x = -0.45 + i * 0.3
        cyl(0.14, 0.9, (x, 0, 0.45), mat(f"bin_{i}", c, 0.5, 0.1), verts=16)
        cyl(0.15, 0.05, (x, 0, 0.92), lid, verts=16)
        box((0.05, 0.03, 0.02), (x, -0.15, 0.7), lid, bevel=0)        # 翻盖把手
    box((1.1, 0.34, 0.06), (0, 0, 0.03), base)                        # 共用地座


# ========================================================== 13~17 广场 ====
def m_plaza_statue():
    """13 广场雕塑（§9.3 表 #13）：抽象星形 + 底座。"""
    st = mat("marble", MARBLE, 0.35, 0.1)
    br = mat("bronze", (0.55, 0.35, 0.15), 0.3, 0.9)
    box((2.2, 2.2, 1.0), (0, 0, 0.5), st)                             # 方座
    box((1.6, 1.6, 0.15), (0, 0, 1.07), st, bevel=0.02)
    for i in range(3):                                                # 三条相交梁构成抽象星形
        a = math.tau * i / 3
        box((0.3, 0.3, 4.6), (0, 0, 3.4), br, rot=(math.radians(55), 0, a), bevel=0.03)
    sph(0.35, (0, 0, 3.4), mat("GlowCore", (0.95, 0.8, 0.35), 0.25, 0.4, 1.2))   # 中心发光核


def m_plaza_clock():
    """14 钟楼（§9.3 表 #14）：4 面钟。"""
    st = mat("brick", (0.68, 0.42, 0.3), 0.8)
    wh = mat("clock_face", WHITE, 0.4)
    bl = mat("clock_hand", IRON, 0.4, 0.5)
    box((2.4, 2.4, 5.5), (0, 0, 2.75), st)                            # 塔身
    box((2.8, 2.8, 0.3), (0, 0, 5.65), st)                            # 檐
    for i in range(4):                                                # 4 面钟盘（+Y 正面起绕 Z）
        a = math.tau * i / 4
        cyl(0.7, 0.08, (math.sin(a) * 1.22, math.cos(a) * 1.22, 4.4), wh, rot=(math.radians(90), 0, a), verts=24)
        box((0.06, 0.02, 0.45), (math.sin(a) * 1.28, math.cos(a) * 1.28, 4.55), bl, rot=(0, 0, a + 0.8), bevel=0)
        box((0.06, 0.02, 0.3), (math.sin(a) * 1.28, math.cos(a) * 1.28, 4.35), bl, rot=(math.radians(70), 0, a), bevel=0)
    cone(1.5, 1.6, (0, 0, 6.6), mat("roof", (0.2, 0.4, 0.35), 0.6), verts=4)     # 四坡尖顶
    sph(0.14, (0, 0, 7.5), mat("GlowFinial", GOLD, 0.3, 0.8, 0.6))


def m_plaza_stage():
    """15 露天舞台（§9.3 表 #15）：舞台 + 音箱 + 灯架（Glow 灯）。"""
    dk = mat("stage_dark", (0.15, 0.15, 0.18), 0.6)
    sp = mat("speaker", (0.1, 0.1, 0.12), 0.55)
    gl = mat("GlowStage", (0.9, 0.3, 0.8), 0.3, 0, 2.5)
    box((8, 5, 1.0), (0, 0, 0.5), dk)                                 # 台基
    box((8, 0.1, 0.06), (0, -2.55, 1.0), mat("stage_edge", (0.75, 0.2, 0.25), 0.5))
    for sx in (-3.4, 3.4):                                            # 背景架立柱
        box((0.18, 0.18, 4.5), (sx, 1.8, 2.75), sp)
    box((7.0, 0.18, 0.18), (0, 1.8, 5.0), sp)                         # 顶横杆
    for i in range(5):                                                # 灯架挂灯
        x = -2.8 + i * 1.4
        cyl(0.12, 0.2, (x, 1.8, 4.75), gl, verts=12)
    for sx in (-3.9, 3.9):                                            # 两侧音箱
        box((0.9, 0.9, 1.6), (sx, -1.6, 1.8), sp)
        cyl(0.3, 0.06, (sx, -2.06, 1.6), gl, rot=(math.radians(90), 0, 0), verts=16)


def m_plaza_screen():
    """16 户外大屏（§9.3 表 #16）：Glow 屏幕 + 双柱。"""
    ir = mat("iron", IRON, 0.45, 0.7)
    sc = mat("GlowScreen", (0.25, 0.6, 0.95), 0.2, 0, 2.0)
    for sx in (-2.2, 2.2):
        box((0.25, 0.25, 4.2), (sx, 0, 2.1), ir)
    box((6.4, 0.3, 3.8), (0, 0, 5.4), ir)                             # 屏框背板
    box((6.0, 0.06, 3.4), (0, 0.18, 5.4), sc, bevel=0)                # 屏面（约定正面朝 Blender +Y）
    box((5.0, 0.2, 0.5), (0, 0.1, 3.0), mat("rack", (0.2, 0.2, 0.22), 0.6))


def m_plaza_musicfountain():
    """17 音乐喷泉（§9.3 表 #17）：地面喷头阵列 + Glow 水柱。"""
    st = mat("basin", STONE, 0.7)
    noz = mat("nozzle", (0.5, 0.52, 0.55), 0.4, 0.7)
    ws = mat("GlowJet", (0.4, 0.7, 0.95), 0.2, 0, 1.2)
    cyl(4.0, 0.18, (0, 0, 0.09), st, verts=40)                        # 浅池盘
    rings = [(0.0, 1), (1.6, 8), (3.0, 12)]
    for r, n in rings:
        for i in range(n):
            a = math.tau * i / n
            x, y = math.cos(a) * r, math.sin(a) * r
            cyl(0.08, 0.16, (x, y, 0.26), noz, verts=10, bevel=0)
            h = 0.9 if r == 0 else (0.5 if r < 2 else 0.32)
            cyl(0.09 if r == 0 else 0.06, h, (x, y, 0.34 + h / 2), ws, verts=10)


# ========================================================= 18~26 美食街 ====
def m_food_skewer():
    """18 烤串摊：烤架 + 遮阳棚（§9.3 表 #18，food）。"""
    ir = mat("grill", IRON, 0.4, 0.7)
    wd = mat("wood", WOOD, 0.85)
    box((2.2, 0.9, 0.9), (0, 0, 0.45), wd)                          # 车身
    box((1.6, 0.6, 0.12), (0, -0.1, 0.98), ir)                       # 烤架
    for i in range(8):
        box((0.02, 0.55, 0.02), (-0.7 + i * 0.2, -0.1, 1.04), ir, bevel=0)
    for sx in (-1.0, 1.0):
        cyl(0.03, 2.2, (sx, 0.3, 1.1), wd, verts=10)
    box((2.2, 1.4, 0.05), (0, 0.2, 2.15), mat("cloth", (0.9, 0.35, 0.2), 0.9), rot=(0.2, 0, 0))
    cyl(0.28, 0.06, (0.6, -0.1, 1.05), mat("GlowCoals", (1.0, 0.4, 0.1), 0.5, 0, 2.5), verts=16)


def m_food_noodle():
    """19 面馆摊：大锅 + 蒸汽（§9.3 表 #19，food）。"""
    st = mat("steel", (0.7, 0.72, 0.75), 0.3, 0.85)
    wd = mat("wood", WOOD, 0.85)
    box((2.0, 1.0, 0.8), (0, 0, 0.4), wd)
    cyl(0.5, 0.5, (0, 0, 1.05), st, verts=24)                        # 大锅
    cyl(0.52, 0.06, (0, 0, 1.3), mat("noodle", (0.95, 0.9, 0.7), 0.6), verts=24)
    for i in range(4):                                               # 蒸汽（半透明白球上升）
        sph(0.16 + i * 0.05, (0.1 * math.sin(i), 0.1, 1.5 + i * 0.35), mat(f"GlowSteam{i}", (0.9, 0.9, 0.95), 0.9, 0, 0.4), (1, 1, 1), sub=1)


def m_food_tea():
    """20 奶茶车：小车 + 招牌 Glow（§9.3 表 #20，food）。"""
    body = mat("tea_body", (0.95, 0.85, 0.7), 0.5)
    box((2.4, 1.3, 1.4), (0, 0, 0.9), body)
    box((2.4, 1.35, 0.1), (0, 0, 1.65), mat("tea_roof", (0.85, 0.5, 0.6), 0.5))
    for sx in (-0.8, 0.8):
        for sy in (-0.6, 0.6):
            cyl(0.28, 0.12, (sx, sy, 0.28), mat("wheel", IRON, 0.5, 0.3), rot=(math.radians(90), 0, 0), verts=16)
    box((1.6, 0.06, 0.5), (0, 0.68, 1.9), mat("GlowSign", (0.95, 0.6, 0.8), 0.3, 0, 2.5))  # 招牌（正朝 +Y）


def m_food_icecream():
    """21 冰淇淋车（§9.3 表 #21，food）。"""
    body = mat("ice_body", (0.6, 0.85, 0.95), 0.4)
    box((2.6, 1.4, 1.5), (0, 0, 1.0), body)
    sph(0.5, (0, 0, 2.1), mat("cream", (0.98, 0.95, 0.9), 0.4))       # 车顶冰淇淋球
    cone(0.4, 0.7, (0, 0, 1.7), mat("cone_top", WOOD_D, 0.7), verts=16)
    box((1.0, 0.06, 0.7), (0.6, 0.73, 1.2), mat("window", (0.85, 0.95, 1.0), 0.1, 0.2))   # 售卖窗（正朝 +Y）
    for sx in (-0.9, 0.9):
        for sy in (-0.6, 0.6):
            cyl(0.3, 0.12, (sx, sy, 0.3), mat("wheel", IRON, 0.5, 0.3), rot=(math.radians(90), 0, 0), verts=16)


def m_food_dumpling():
    """22 包子铺：蒸笼塔（§9.3 表 #22，food）。"""
    wd = mat("bamboo", (0.75, 0.6, 0.35), 0.8)
    box((1.8, 1.0, 0.7), (0, 0, 0.35), mat("wood", WOOD, 0.85))
    for k in range(4):
        cyl(0.5, 0.22, (0, 0, 0.9 + k * 0.24), wd, verts=24, bevel=0.01)
    cyl(0.52, 0.14, (0, 0, 1.94), mat("lid", (0.65, 0.5, 0.3), 0.8), verts=24)
    sph(0.12, (0, 0, 2.05), mat("knob", IRON, 0.4, 0.5))


def m_food_fruit():
    """23 水果摊：箱子 + 水果（§9.3 表 #23，food）。"""
    wd = mat("wood_d", WOOD_D, 0.85)
    box((2.4, 1.2, 0.9), (0, 0, 0.45), wd)
    fruits = [(0.9, 0.2, 0.2), (0.95, 0.7, 0.15), (0.4, 0.7, 0.25), (0.75, 0.25, 0.6)]
    for bx in (-0.8, 0.0, 0.8):
        box((0.7, 0.9, 0.4), (bx, 0, 1.05), mat("crate", WOOD, 0.85))
        for i in range(5):
            sph(0.13, (bx - 0.2 + (i % 3) * 0.2, -0.2 + (i // 3) * 0.3, 1.28), mat(f"fruit{i}", fruits[i % 4], 0.6))


def m_food_lantern():
    """24 灯笼串：红灯笼 Glow（§9.3 表 #24）。"""
    g = mat("gold", GOLD, 0.3, 0.8)
    glow = mat("GlowLantern", RED, 0.5, 0, 3.0)
    box((0.06, 0.06, 3.2), (-0.03, 0, 1.6), g)                        # 立杆
    box((0.05, 3.0, 0.05), (0, 0, 3.2), g, bevel=0)                    # 横杆（沿 +Y）
    for i in range(3):
        y = -1.0 + i * 1.0
        for k in range(6):
            a = math.tau * k / 6
            sph(0.22, (math.cos(a) * 0.06, y, 2.8), glow, (0.55, 0.55, 1.0), sub=0)
        cyl(0.12, 0.05, (0, y, 3.05), g, verts=12)
        cyl(0.12, 0.05, (0, y, 2.55), g, verts=12)


def m_food_table():
    """25 夜市桌椅：折叠桌 + 4 凳（§9.3 表 #25，sit）。"""
    wd = mat("table", WOOD, 0.8)
    ir = mat("iron", IRON, 0.4, 0.8)
    box((1.6, 0.9, 0.06), (0, 0, 0.72), wd)                          # 桌面
    for sx in (-0.7, 0.7):
        box((0.05, 0.05, 0.7), (sx, 0, 0.36), ir)                    # 桌腿
    stool = mat("stool", (0.7, 0.3, 0.25), 0.6)
    for i in range(4):
        a = math.tau * i / 4 + math.radians(45)
        cx, cy = math.cos(a) * 1.15, math.sin(a) * 0.95
        cyl(0.2, 0.05, (cx, cy, 0.45), stool, verts=16)
        for k in range(3):
            b = math.tau * k / 3
            cyl(0.02, 0.45, (cx + math.cos(b) * 0.13, cy + math.sin(b) * 0.13, 0.22), ir, verts=8)


def m_food_arch():
    """26 美食街牌坊（§9.3 表 #26）：双柱 + 匾额 + 檐。"""
    red = mat("arch_red", (0.7, 0.12, 0.12), 0.6)
    gold = mat("GlowPlaque", GOLD, 0.3, 0.5, 0.8)
    for sx in (-3.5, 3.5):
        box((0.6, 0.6, 5.5), (sx, 0, 2.75), red)                     # 主柱
        box((0.9, 0.9, 0.3), (sx, 0, 0.15), mat("base", STONE, 0.7))
    box((7.6, 0.5, 1.2), (0, 0, 5.4), red)                           # 额梁
    box((3.2, 0.1, 0.8), (0, -0.3, 5.4), gold)                       # 匾额（牌坊前后两面，单面示例朝 -Y）
    box((8.6, 1.0, 0.3), (0, 0, 6.1), mat("roof", (0.2, 0.2, 0.24), 0.6))   # 顶檐
    for sx in (-4.3, 4.3):
        box((0.6, 1.2, 0.5), (sx, 0, 6.35), mat("eave", (0.85, 0.6, 0.2), 0.5), rot=(0, math.radians(20), 0))


# =========================================================== 27~33 商业 ====
def m_mall_entrance():
    """27 商场入口：玻璃雨棚 + 旋转门（§9.3 表 #27）。"""
    glass = mat("mall_glass", (0.7, 0.85, 0.95), 0.1, 0.2)
    ir = mat("steel", (0.5, 0.52, 0.55), 0.3, 0.85)
    for sx in (-2.5, 2.5):
        box((0.15, 1.4, 3.4), (sx, 0.4, 1.7), ir)                    # 立柱
    box((5.4, 2.2, 0.1), (0, 0.2, 3.4), glass)                        # 雨棚（微前倾）
    cyl(1.2, 3.2, (0, 0, 1.6), glass, verts=4)                        # 旋转门四翼（方柱近似的四扇玻璃）
    box((0.08, 0.08, 3.2), (0, 0, 1.6), ir, bevel=0)
    box((0.08, 0.08, 3.2), (0, 0, 1.6), ir, rot=(0, math.radians(90), 0), bevel=0)


def m_mall_kiosk():
    """28 商场中岛（§9.3 表 #28）：环形柜台 + 顶棚。"""
    counter = mat("kiosk_counter", (0.85, 0.75, 0.6), 0.5)
    wood = mat("wood_d", WOOD_D, 0.8)
    cyl(1.4, 1.0, (0, 0, 0.5), counter, verts=28, bevel=0.02)
    cyl(1.5, 0.08, (0, 0, 1.05), wood, verts=28)                     # 台面环
    cyl(1.6, 0.1, (0, 0, 2.6), mat("kiosk_top", (0.3, 0.4, 0.6), 0.5), verts=28)  # 顶棚
    cyl(0.06, 1.5, (0, 0, 1.85), mat("pole", IRON, 0.4, 0.6), verts=10)


def m_shop_neon():
    """29 霓虹招牌（§9.3 表 #29）：Glow 字块 + 边框。"""
    frame = mat("neon_frame", IRON, 0.4, 0.6)
    glow = mat("GlowNeon", (0.95, 0.25, 0.7), 0.3, 0, 3.5)
    box((3.0, 0.2, 1.2), (0, 0, 0), frame)                           # 背板框
    for i in range(4):
        box((0.5, 0.05, 0.6), (-1.0 + i * 0.68, 0.13, 0), glow, bevel=0)   # 字块（正朝 +Y）
    cyl(0.03, 0.4, (-1.4, 0.1, 0), frame, rot=(math.radians(90), 0, 0), verts=8)
    cyl(0.03, 0.4, (1.4, 0.1, 0), frame, rot=(math.radians(90), 0, 0), verts=8)


def m_shop_awning():
    """30 店铺遮阳篷：条纹（§9.3 表 #30）。后墙（y=-0.5）高、前缘（y=+0.5）低的斜面。"""
    c1 = mat("awn_a", (0.9, 0.3, 0.3), 0.9)
    c2 = mat("awn_b", (0.97, 0.95, 0.9), 0.9)
    n = 6
    slope = 0.5                                                      # 前后落差
    for i in range(n):
        y = -0.5 + (i + 0.5) * (1.0 / n)
        z = 2.6 - (i + 0.5) * (slope / n)
        box((3.0, 1.0 / n + 0.02, 0.05), (0, y, z), c1 if i % 2 == 0 else c2, rot=(math.radians(-26), 0, 0), bevel=0)
    for i in range(8):                                               # 前缘波浪布边
        x = -1.5 + (i + 0.5) * (3.0 / 8)
        sph(0.12, (x, 0.55, 2.02), c1 if i % 2 == 0 else c2, (1.0, 0.3, 0.6), sub=0)


def m_atm():
    """31 ATM 机（§9.3 表 #31，atm）。"""
    body = mat("atm_body", (0.25, 0.3, 0.4), 0.4, 0.3)
    scr = mat("GlowATM", (0.2, 0.85, 0.9), 0.2, 0, 1.5)
    box((1.1, 0.5, 2.0), (0, 0, 1.0), body)
    box((0.6, 0.05, 0.4), (0, 0.28, 1.5), scr)                       # 屏（正朝 +Y）
    box((0.5, 0.05, 0.08), (0, 0.28, 1.0), mat("slot", IRON, 0.3, 0.7))   # 出钞口
    box((0.4, 0.05, 0.3), (0, 0.28, 0.55), mat("keys", (0.1, 0.1, 0.12), 0.5))


def m_vending():
    """32 自动售货机（§9.3 表 #32）：已有同类在 city_props.gd，模型替换。"""
    body = mat("vend_body", (0.85, 0.3, 0.25), 0.4, 0.2)
    glass = mat("vend_glass", (0.75, 0.88, 0.95), 0.1, 0.2)
    box((1.6, 0.7, 2.4), (0, 0, 1.2), body)
    box((1.1, 0.05, 1.7), (-0.2, 0.36, 1.4), glass)                  # 展示窗（正朝 +Y）
    for r in range(3):
        for c in range(3):
            sph(0.09, (-0.55 + c * 0.35, 0.32, 0.8 + r * 0.5), mat(f"drink{r*3+c}", KITE_COLORS[(r * 3 + c) % 6], 0.5))
    box((0.35, 0.05, 0.5), (0.55, 0.36, 1.4), mat("panel", IRON, 0.3, 0.6))
    box((0.3, 0.05, 0.2), (0.55, 0.38, 0.5), mat("GlowVendBtn", (0.2, 1.0, 0.4), 0.3, 0, 1.5))


def m_billboard():
    """33 立式广告牌（§9.3 表 #33）。"""
    fr = mat("bill_frame", IRON, 0.45, 0.6)
    ad = mat("bill_board", (0.9, 0.9, 0.95), 0.5)
    for sx in (-1.6, 1.6):
        box((0.12, 0.12, 5.0), (sx, 0, 2.5), fr)
        box((0.12, 0.6, 0.12), (sx, 0, 0.06), fr)
    box((3.6, 0.15, 2.4), (0, 0, 4.0), ad)                           # 板体
    box((3.6, 0.05, 2.4), (0, 0.11, 4.0), mat("GlowBill", (0.4, 0.7, 1.0), 0.3, 0, 0.8))   # 画面（正朝 +Y）


# ============================================================ 34~49 交通 ====
def m_train_platform():
    """34 火车站台（§9.3 表 #34）：雨棚 + 站牌。沿 +Y 长向 20 米。"""
    st = mat("plat_stone", (0.55, 0.56, 0.58), 0.7)
    ir = mat("steel", (0.5, 0.52, 0.55), 0.35, 0.85)
    box((4.0, 20.0, 0.9), (0, 0, 0.45), st)                          # 站台面
    box((4.0, 20.0, 0.06), (0, 0, 0.94), mat("yellow", (0.9, 0.75, 0.15), 0.5))   # 安全线
    for k in range(5):
        y = -8.0 + k * 4.0
        for sx in (-1.6, 1.6):
            box((0.14, 0.14, 3.2), (sx, y, 2.5), ir)
        box((3.8, 0.3, 0.15), (0, y, 4.15), ir)                       # 每段雨棚梁
    box((3.6, 19.6, 0.1), (0, 0, 4.35), mat("canopy", (0.3, 0.42, 0.55), 0.45))
    box((0.15, 2.6, 0.9), (-1.7, 8.0, 2.0), mat("sign_board", (0.15, 0.3, 0.6), 0.5))   # 站牌
    box((0.05, 2.2, 0.06), (-1.7, 8.0, 2.3), mat("GlowSignBoard", (0.9, 0.95, 1.0), 0.3, 0, 1.2))


def m_train_car():
    """35 火车车厢（§9.3 表 #35）：尺寸对齐 rail.gd _train_mesh（宽 2.9 高 3.0 长 12.0，y 为长轴）。"""
    body = mat("car_body", (0.92, 0.93, 0.95), 0.4)
    win = mat("car_window", (0.2, 0.35, 0.55), 0.15, 0.3)
    band = mat("car_band", (0.75, 0.2, 0.25), 0.4, 0.2)
    box((2.9, 12.0, 3.0), (0, 0, 1.9), body)                         # 车体（底 z≈0.4，export 自动对齐落地）
    box((2.95, 10.6, 0.9), (0, 0, 2.4), win, bevel=0)                # 窗带
    box((2.95, 12.0, 0.3), (0, 0, 1.2), band, bevel=0)               # 色带
    box((2.4, 0.3, 0.12), (0, 5.95, 2.9), mat("roof", (0.35, 0.38, 0.42), 0.5))
    for sy in (-4.6, 4.6):
        for sx in (-1.05, 1.05):
            cyl(0.42, 0.18, (sx, sy, 0.5), mat("wheel", IRON, 0.45, 0.6), rot=(math.radians(90), 0, 0), verts=18)
    box((2.2, 0.5, 0.4), (0, 6.05, 1.0), mat("draft", (0.2, 0.2, 0.22), 0.6))   # 车钩端（正朝 +Y）


def m_train_signal():
    """36 铁路信号灯（§9.3 表 #36）：Glow 红绿。"""
    ir = mat("iron", IRON, 0.45, 0.7)
    box((0.18, 0.18, 3.6), (0, 0, 1.8), ir)                          # 立杆
    box((0.5, 0.3, 1.3), (0, 0.1, 4.1), mat("head", (0.18, 0.2, 0.22), 0.5))
    sph(0.18, (0, -0.08, 4.45), mat("GlowRed", (1.0, 0.12, 0.1), 0.3, 0, 3.0), sub=1)
    sph(0.18, (0, -0.08, 3.8), mat("GlowGreen", (0.15, 1.0, 0.3), 0.3, 0, 3.0), sub=1)
    box((0.7, 0.7, 0.1), (0, 0, 0.05), mat("base", STONE, 0.75))


def m_heli_pad():
    """37 直升机坪（§9.3 表 #37）：H 标 + 灯环。"""
    pad = mat("pad", (0.35, 0.4, 0.45), 0.7)
    wh = mat("mark", WHITE, 0.5)
    glow = mat("GlowPad", (1.0, 0.85, 0.3), 0.3, 0, 2.0)
    cyl(6.0, 0.15, (0, 0, 0.075), pad, verts=40)
    box((2.6, 0.5, 0.03), (0, 0, 0.16), wh, bevel=0)                 # H：两横一笔
    for sx in (-0.9, 0.9):
        box((0.5, 2.4, 0.03), (sx, 0, 0.16), wh, bevel=0)            # H：两竖（沿 Y）
    for i in range(12):
        a = math.tau * i / 12
        cyl(0.12, 0.12, (math.cos(a) * 5.5, math.sin(a) * 5.5, 0.2), glow, verts=10)


def m_airport_terminal():
    """38 小型机场航站楼（§9.3 表 #38）：两层 + 玻璃幕墙。正面朝 +Y（glTF -Z）。"""
    wall = mat("term_wall", (0.88, 0.86, 0.8), 0.6)
    glass = mat("term_glass", (0.55, 0.75, 0.9), 0.12, 0.25)
    roof = mat("term_roof", (0.3, 0.35, 0.42), 0.5, 0.3)
    box((40, 20, 7), (0, 0, 3.5), wall)                              # 主体两层
    box((36, 14, 4.5), (0, -9.2, 3.2), glass, bevel=0.02)            # 前幕墙（向 +Y 伸出）
    box((42, 22, 0.5), (0, 0, 7.3), roof)                            # 屋顶
    box((44, 4, 1.2), (0, -11.5, 1.6), roof)                         # 门前雨棚
    for sx in (-6, 0, 6):
        box((3.0, 0.1, 3.2), (sx, -12.2, 1.6), mat("door", (0.3, 0.5, 0.65), 0.15, 0.2))
    box((14, 1.0, 1.6), (0, -12.6, 6.2), mat("GlowTermSign", (0.2, 0.8, 1.0), 0.3, 0, 1.8))   # 发光站名


def m_airport_tower():
    """39 机场塔台（§9.3 表 #39）：柱 + 环形指挥室。"""
    conc = mat("tower_conc", (0.75, 0.73, 0.7), 0.7)
    glass = mat("tower_glass", (0.45, 0.65, 0.8), 0.12, 0.25)
    cyl(2.2, 14, (0, 0, 7), conc, verts=20)                          # 塔柱
    cyl(4.2, 0.3, (0, 0, 14.2), conc, verts=24)                      # 平台
    cyl(3.6, 2.6, (0, 0, 15.6), glass, verts=24)                     # 指挥室玻璃环
    cone(3.9, 1.4, (0, 0, 17.6), mat("tower_roof", (0.3, 0.35, 0.42), 0.5, 0.3), verts=24)
    cyl(0.08, 2.2, (0, 0, 19.2), mat("antenna", IRON, 0.4, 0.7), verts=8)
    sph(0.2, (0, 0, 20.4), mat("GlowBeacon", (1.0, 0.2, 0.15), 0.3, 0, 3.0))


def m_airplane_parked():
    """40 停机坪客机（§9.3 表 #40）：小型支线客机（机身沿 +Y 头朝 +Y）。"""
    fus = mat("plane_body", (0.92, 0.93, 0.96), 0.35, 0.15)
    acc = mat("plane_acc", (0.15, 0.35, 0.65), 0.4, 0.2)
    cyl(1.6, 16, (0, 0, 2.6), fus, verts=24)                          # 机身（沿 Z 立着？需横放：rot X 90°）
    # v82：把机身转到沿 Y 水平——用旋转后的副本替换（Blender 柱体默认轴向 Z）
    bpy.context.active_object.rotation_euler = (math.radians(90), 0, 0)
    bpy.ops.object.transform_apply(rotation=True)
    sph(1.6, (0, 8.0, 2.6), fus)                                      # 机头球
    cone(1.6, 3.0, (0, -9.4, 2.6), fus, rot=(math.radians(-90), 0, 0), verts=20)  # 机尾锥
    box((12, 3.2, 0.25), (0, 1.0, 2.4), acc, rot=(0, 0, 0), bevel=0.05)            # 主翼（x 展向）
    box((4.5, 1.6, 0.2), (0, -8.0, 3.8), acc, rot=(math.radians(-20), 0, 0), bevel=0.04)   # 尾翼
    box((0.6, 1.6, 2.0), (0, -8.0, 3.4), fus, bevel=0.04)            # 垂尾根
    for sx in (-3.4, 3.4):
        cyl(0.5, 1.6, (sx, 2.2, 1.5), mat("engine", (0.5, 0.52, 0.55), 0.35, 0.6), rot=(math.radians(90), 0, 0), verts=16)
    for sx in (-1.1, 1.1):
        for sy in (5.0, -6.0):
            cyl(0.35, 0.15, (sx, sy, 0.4), mat("gear", IRON, 0.4, 0.6), verts=12)


def m_runway_light():
    """41 跑道灯（§9.3 表 #41）：矮桩 + Glow 灯头。"""
    base = mat("rwl_base", (0.3, 0.32, 0.34), 0.6, 0.4)
    cyl(0.18, 0.25, (0, 0, 0.125), base, verts=12)
    cyl(0.05, 0.25, (0, 0, 0.35), base, verts=8)
    sph(0.1, (0, 0, 0.55), mat("GlowRunway", (1.0, 0.9, 0.4), 0.25, 0, 3.0))


def m_viaduct_straight():
    """42 高架桥直段（§9.3 表 #42）：20 米一段，桥面 + 护栏（桥面带碰撞可走车，游戏端另加一层 Box 碰撞）。"""
    deck = mat("deck", (0.58, 0.58, 0.6), 0.75)
    railc = mat("barrier", (0.72, 0.72, 0.74), 0.65)
    box((12, 20, 0.5), (0, 0, 0.25), deck)                           # 桥面板（本段局部 z=0，游戏端拾到 height=9）
    for sx in (-5.7, 5.7):
        box((0.5, 20, 0.9), (sx, 0, 0.95), railc)                    # 防撞墙
    box((11, 0.12, 0.02), (0, 0, 0.51), mat("lane", (0.85, 0.85, 0.2), 0.6), bevel=0)   # 中线
    for k in range(5):
        box((12, 0.06, 0.03), (0, -8 + k * 4, 0.51), mat("joint", (0.35, 0.35, 0.38), 0.7), bevel=0)   # 伸缩缝


def m_viaduct_pier():
    """43 高架桥墩（§9.3 表 #43）：T 形墩。"""
    conc = mat("pier", (0.62, 0.61, 0.58), 0.8)
    box((3.0, 3.0, 8.5), (0, 0, 4.25), conc)                         # 墩柱（高度与 bridge height 9 匹配，顶部接梁）
    box((12.6, 2.2, 0.7), (0, 0, 8.85), conc)                        # T 横梁（托住直段桥面）
    box((5.0, 5.0, 0.4), (0, 0, 0.2), mat("footing", (0.5, 0.5, 0.48), 0.85))


def m_viaduct_ramp():
    """44 高架匝道（§9.3 表 #44）：坡度 6%（20 米降 1.2 米），两端接地。"""
    deck = mat("deck", (0.58, 0.58, 0.6), 0.75)
    o = box((12, 20.04, 0.5), (0, 0, 8.9 - 1.2 / 2 * 0.5), deck, rot=(math.radians(-3.44), 0, 0), bevel=0)   # 6% ≈ 3.44°
    for sx in (-5.7, 5.7):
        box((0.5, 20, 0.9), (sx, 0, 9.55 - 1.2 / 2 * 0.5), mat("barrier", (0.72, 0.72, 0.74), 0.65), rot=(math.radians(-3.44), 0, 0))


def m_bus_shelter():
    """45 公交候车亭（§9.3 表 #45）。"""
    ir = mat("steel", (0.45, 0.48, 0.52), 0.35, 0.8)
    glass = mat("shelter_glass", (0.6, 0.8, 0.9), 0.12, 0.2)
    for sx in (-1.8, 1.8):
        for sz in (-0.6, 0.6):
            box((0.08, 0.08, 2.4), (sx, sz, 1.2), ir)
    box((4.2, 1.8, 0.1), (0, 0, 2.5), ir)                            # 顶棚
    box((3.8, 0.05, 1.6), (0, -0.75, 1.35), glass)                   # 后背板
    box((3.8, 1.6, 0.05), (0, 0.2, 1.5), glass, bevel=0)             # 侧广告位（半透）
    box((1.8, 0.45, 0.08), (0.6, -0.45, 0.55), mat("bench", (0.3, 0.35, 0.4), 0.5))   # 长凳
    box((1.6, 0.06, 0.5), (0, 0.85, 2.0), mat("GlowRoute", (1.0, 0.9, 0.4), 0.3, 0, 1.5))   # 线路牌


def m_bike_share():
    """46 共享单车桩（§9.3 表 #46）：5 辆。"""
    dock = mat("dock", (0.25, 0.3, 0.35), 0.4, 0.5)
    frame = mat("bike", (0.95, 0.55, 0.1), 0.4, 0.2)
    tire = mat("tire", (0.1, 0.1, 0.11), 0.8)
    box((0.5, 0.8, 0.9), (0, 0, 0.45), dock)                         # 桩体
    cyl(0.06, 0.7, (0, -0.2, 1.2), dock, verts=10)                   # 锁止臂
    for k in range(5):
        y = -1.2 + k * 0.6
        for sy in (-0.35, 0.35):
            cyl(0.28, 0.05, (0.15, y + sy, 0.28), tire, rot=(math.radians(90), 0, 0), verts=14)
        box((0.04, 0.6, 0.04), (0.15, y, 0.55), frame, rot=(math.radians(20), 0, 0), bevel=0)
        box((0.04, 0.5, 0.04), (0.35, y, 0.45), frame, rot=(math.radians(-30), 0, 0), bevel=0)


def m_traffic_light():
    """47 红绿灯（§9.3 表 #47）。"""
    ir = mat("iron", IRON, 0.45, 0.7)
    box((0.22, 0.22, 4.6), (0, 0, 2.3), ir)                          # 立杆
    box((0.16, 1.8, 0.16), (0, 0.9, 4.5), ir)                        # 横臂
    box((0.4, 0.28, 1.2), (0, 1.75, 4.3), mat("tl_box", (0.15, 0.17, 0.18), 0.5))   # 灯箱（ facing +Y 行车）
    gl = [(1.0, 0.15, 0.1), (1.0, 0.75, 0.12), (0.2, 0.95, 0.3)]
    for i, c in enumerate(gl):
        sph(0.13, (0, -0.02, 4.72 - i * 0.42), mat(f"GlowTL{i}", c, 0.3, 0, 3.0), (1, 0.5, 1), sub=1)
    box((0.7, 0.7, 0.12), (0, 0, 0.06), mat("base", STONE, 0.75))


def m_crosswalk_sign():
    """48 人行横道牌（§9.3 表 #48）。"""
    ir = mat("steel", (0.5, 0.52, 0.55), 0.4, 0.8)
    box((0.08, 0.08, 2.4), (0, 0, 1.2), ir)
    box((0.7, 0.05, 0.7), (0, 0, 2.5), mat("sign_yellow", (0.95, 0.8, 0.1), 0.4, 0.1), rot=(0, math.radians(45), 0))   # 菱形牌
    box((0.4, 0.02, 0.4), (0, -0.04, 2.5), mat("ped", IRON, 0.4), rot=(0, math.radians(45), 0), bevel=0)               # 小人剪影
    box((0.35, 0.06, 0.18), (0, 0, 3.0), mat("GlowXwalk", (1.0, 0.9, 0.3), 0.3, 0, 1.2))   # 顶部闪光牌


def m_parking_meter():
    """49 停车咪表（§9.3 表 #49）。"""
    hd = mat("meter", (0.3, 0.35, 0.42), 0.4, 0.5)
    cyl(0.07, 1.2, (0, 0, 0.6), hd, verts=12)
    box((0.35, 0.25, 0.5), (0, 0, 1.4), hd)
    box((0.26, 0.03, 0.22), (0, 0.14, 1.5), mat("GlowMeter", (0.2, 0.9, 0.5), 0.25, 0, 1.5))   # 屏（正朝 +Y）
    box((0.12, 0.08, 0.05), (0, 0.14, 1.22), mat("coin", GOLD, 0.3, 0.8))


# =========================================================== 50~57 市政 ====
def m_fire_hydrant():
    """50 消防栓（§9.3 表 #50）。"""
    red = mat("hydrant", (0.85, 0.12, 0.1), 0.45, 0.15)
    yl = mat("cap", (0.95, 0.8, 0.15), 0.4, 0.2)
    cyl(0.26, 0.8, (0, 0, 0.45), red, verts=16, bevel=0.02)
    cyl(0.32, 0.14, (0, 0, 0.95), yl, verts=16)                      # 顶帽
    for a in (0.0, math.pi):                                          # 两侧出水口
        cyl(0.11, 0.5, (math.cos(a) * 0.34, math.sin(a) * 0.34, 0.55), red, rot=(0, math.radians(90), a), verts=12)
    cyl(0.05, 0.3, (0.34, 0, 0.25), yl, rot=(0, math.radians(90), 0), verts=8)   # 底阀螺栓


def m_mailbox():
    """51 邮筒（§9.3 表 #51）。"""
    gr = mat("mail", (0.25, 0.45, 0.85), 0.45, 0.15)
    dk = mat("mail_dark", (0.15, 0.28, 0.55), 0.5)
    cyl(0.32, 1.0, (0, 0, 0.5), gr, verts=20)
    sph(0.32, (0, 0, 1.0), gr)                                        # 圆顶
    box((0.4, 0.06, 0.08), (0, 0.32, 0.82), dk)                      # 投信口（正朝 +Y）
    box((0.3, 0.05, 0.2), (0, 0.34, 0.78), mat("mail_logo", (0.95, 0.95, 0.6), 0.4, 0.3))
    box((0.7, 0.7, 0.08), (0, 0, 0.04), mat("base", STONE, 0.7))


def m_phone_booth():
    """52 电话亭（§9.3 表 #52）。"""
    fr = mat("booth_frame", (0.75, 0.15, 0.15), 0.5)
    gl = mat("booth_glass", (0.7, 0.85, 0.9), 0.1, 0.2)
    box((1.2, 1.2, 2.4), (0, 0, 1.2), fr)                             # 框架（实心近似，玻璃件由游戏端透明度处理）
    box((1.0, 0.06, 1.6), (0, -0.6, 1.3), gl)                        # 三面玻璃（前朝 +Y）
    box((0.06, 1.0, 1.6), (0.53, 0, 1.3), gl)
    box((0.06, 1.0, 1.6), (-0.53, 0, 1.3), gl)
    box((1.3, 1.3, 0.15), (0, 0, 2.45), fr)                          # 顶
    box((0.35, 0.15, 0.5), (0.3, -0.2, 1.6), mat("phone", IRON, 0.4, 0.4))   # 机座


def m_newsstand():
    """53 报刊亭（§9.3 表 #53）。"""
    wd = mat("news_wood", WOOD, 0.8)
    box((3.0, 2.0, 2.2), (0, 0, 1.1), wd)                            # 亭身
    box((3.6, 2.6, 0.12), (0, 0, 2.4), mat("news_roof", (0.2, 0.45, 0.35), 0.55))
    box((2.6, 0.06, 1.2), (0, 1.05, 1.5), mat("counter", WOOD_D, 0.8))   # 售报台面（正朝 +Y）
    for i in range(4):
        box((0.5, 0.04, 0.7), (-0.9 + i * 0.6, 1.12, 1.75), mat(f"paper{i}", (0.95, 0.95, 0.9), 0.85), rot=(math.radians(15), 0, 0), bevel=0)
    box((2.2, 0.05, 0.6), (0, -1.03, 1.7), mat("GlowNews", (1.0, 0.85, 0.4), 0.3, 0, 1.0))   # 背面发光招牌


def m_public_toilet():
    """54 公共厕所（§9.3 表 #54）：双门小房。"""
    wall = mat("wc_wall", (0.85, 0.85, 0.82), 0.65)
    roof = mat("wc_roof", (0.4, 0.45, 0.5), 0.55)
    box((4.0, 2.6, 2.8), (0, 0, 1.4), wall)
    box((4.4, 3.0, 0.18), (0, 0, 2.9), roof)                         # 檐顶
    for sx in (-1.0, 1.0):
        box((0.9, 0.06, 2.1), (sx, 1.34, 1.05), mat("wc_door", (0.3, 0.5, 0.6), 0.4))    # 双门朝 +Y
        box((0.1, 0.03, 0.3), (sx + 0.3, 1.4, 1.1), mat("handle", GOLD, 0.3, 0.8))
    box((0.5, 0.02, 0.5), (-1.0, 1.37, 2.35), mat("wc_m", (0.9, 0.9, 0.9), 0.4))
    box((0.5, 0.02, 0.5), (1.0, 1.37, 2.35), mat("wc_w", (0.95, 0.55, 0.7), 0.4))


def m_water_tower():
    """55 水塔（§9.3 表 #55）：支腿 + 罐体。"""
    st = mat("wt_steel", (0.68, 0.7, 0.72), 0.4, 0.6)
    tank = mat("wt_tank", (0.85, 0.87, 0.9), 0.45, 0.2)
    for i in range(4):
        a = math.tau * i / 4 + math.radians(45)
        cyl(0.22, 14, (math.cos(a) * 3.0, math.sin(a) * 3.0, 7), st, rot=(math.radians(6) * math.cos(a), math.radians(6) * math.sin(a), 0), verts=12)
    cyl(4.2, 5.5, (0, 0, 16.7), tank, verts=28)                      # 罐体
    cone(4.4, 2.2, (0, 0, 20.5), st, verts=28)                        # 锥顶
    cyl(0.06, 10, (0, 0, 22.5), st, verts=6)                         # 雷针
    for k in range(5):
        cyl(4.35, 0.12, (0, 0, 14.5 + k * 1.1), mat("wt_band", (0.5, 0.52, 0.55), 0.4, 0.7), verts=28)   # 加强环


def m_wind_turbine():
    """56 风力发电机（§9.3 表 #56）：叶片单独命名节点 turbine_blades，游戏里转。"""
    tw = mat("turbine", (0.92, 0.93, 0.95), 0.45, 0.1)
    hub = mat("turbine_hub", (0.75, 0.78, 0.82), 0.35, 0.5)
    box((2.2, 2.2, 0.3), (0, 0, 0.15), mat("foot", STONE, 0.75))
    cyl(1.1, 26, (0, 0, 13), tw, verts=20)                            # 塔筒（微锥形用两段）
    cyl(0.9, 4, (0, 0, 27), tw, verts=20)
    o = box((1.2, 2.6, 2.2), (0, 0.6, 29.2), hub)                    # 机舱
    sph(0.7, (0, 2.0, 29.2), hub)                                     # 轮毂
    blades = []
    for i in range(3):
        a = math.tau * i / 3
        b = box((0.35, 0.9, 12), (math.cos(a) * 6.2, 2.6 + math.sin(a) * 0.6, 29.2 + math.sin(a) * 6.2), mat("blade", (0.97, 0.97, 0.98), 0.4), rot=(0, math.sin(a) * 0.2, a), bevel=0.03)  # 简化：三叶绕轮毂 Y 轴径向分布
        blades.append(b)
    # v82：叶片归组到命名 Empty "turbine_blades"，游戏端（I7）绕自身 Y 轴转它即可带动三叶
    bpy.ops.object.empty_add(location=(0, 2.6, 29.2))
    root = active()
    root.name = "turbine_blades"
    for b in blades:
        b.parent = root


def m_solar_bench():
    """57 太阳能座椅（§9.3 表 #57）：座椅 + 顶板光伏。"""
    fr = mat("bench_frame", (0.4, 0.42, 0.45), 0.4, 0.7)
    seat = mat("bench_seat", WOOD, 0.75)
    pv = mat("solar_pv", (0.08, 0.12, 0.3), 0.2, 0.4)
    box((2.4, 0.6, 0.08), (0, 0, 0.5), seat)                         # 坐面
    box((2.4, 0.08, 0.5), (0, 0.3, 0.75), seat, rot=(math.radians(10), 0, 0))   # 靠背
    for sx in (-1.0, 1.0):
        box((0.1, 0.55, 0.5), (sx, 0, 0.25), fr)
        box((0.1, 0.1, 2.3), (sx, -0.1, 1.3), fr)                    # 立柱
    box((2.6, 1.2, 0.08), (0, -0.1, 2.45), pv, rot=(math.radians(20), 0, 0))    # 光伏板
    box((0.5, 0.3, 0.1), (0.9, -0.55, 0.9), mat("GlowUSB", (0.2, 0.9, 0.5), 0.3, 0, 1.2))   # USB 口


# =========================================================== 58~60 自然 ====
def m_cherry_tree():
    """58 樱花树（§9.3 表 #58）：粉色树冠（颜色后续可换 ArtStyle 风格板，Blender 端独立 RGB）。"""
    trunk = mat("trunk", (0.35, 0.22, 0.15), 0.85)
    pk = [(0.95, 0.72, 0.8), (0.97, 0.6, 0.72), (0.99, 0.82, 0.87)]
    cyl(0.28, 2.4, (0, 0, 1.2), trunk, verts=12)                     # 主干
    for i in range(3):
        a = math.tau * i / 3
        cyl(0.1, 1.4, (math.cos(a) * 0.5, math.sin(a) * 0.5, 2.6), trunk, rot=(math.radians(28) * math.cos(a + math.pi / 2), math.radians(28) * math.sin(a + math.pi / 2), 0), verts=8)
    for i in range(7):
        a = math.tau * i / 7
        r = 1.1 if i % 2 else 0.55
        sph(0.85 - (i % 3) * 0.12, (math.cos(a) * r, math.sin(a) * r, 3.1 + (i % 3) * 0.35), mat(f"blossom{i % 3}", pk[i % 3], 0.75))


def m_lotus_pond():
    """59 荷花池（§9.3 表 #59）：水面 + 荷叶 + 花。"""
    edge = mat("pond_edge", STONE, 0.75)
    water = mat("pond_water", (0.25, 0.5, 0.45), 0.15, 0, 0.25)
    cyl(4.0, 0.4, (0, 0, 0.2), edge, verts=36)                       # 石沿
    cyl(3.6, 0.3, (0, 0, 0.25), water, verts=36)                     # 水面
    leaf = mat("lotus_leaf", (0.2, 0.55, 0.3), 0.7)
    for i in range(8):
        a = math.tau * i / 8 + 0.3
        r = 1.2 + (i % 3) * 0.7
        cyl(0.55 - (i % 2) * 0.15, 0.03, (math.cos(a) * r, math.sin(a) * r, 0.42), leaf, verts=14, bevel=0)   # 荷叶（扁平盘）
    fl = mat("lotus_flower", (0.97, 0.65, 0.75), 0.6, 0, 0.4)
    for i in range(3):
        a = math.tau * i / 3 + 1.0
        sph(0.22, (math.cos(a) * 1.8, math.sin(a) * 1.8, 0.62), fl, (1, 1, 0.7))
        cyl(0.03, 0.25, (math.cos(a) * 1.8, math.sin(a) * 1.8, 0.45), mat("lotus_stem", (0.25, 0.5, 0.3), 0.7), verts=6)


def m_rock_garden():
    """60 假山（§9.3 表 #60）：堆叠不规则岩块 + 石灯点缀。"""
    rk = mat("rock", (0.45, 0.44, 0.42), 0.9)
    rk2 = mat("rock_d", (0.35, 0.34, 0.33), 0.9)
    for i, (s, h, z) in enumerate([(2.4, 1.6, 0.7), (1.8, 1.9, 2.1), (1.2, 1.3, 3.4), (0.8, 0.9, 4.3)]):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=s / 2, location=((i % 2 - 0.5) * 1.2, (i % 3 - 1) * 0.7, z))
        o = active()
        o.scale = (1.0, 0.85, h / s)
        bpy.ops.object.transform_apply(scale=True)
        finish(o, rk if i % 2 == 0 else rk2, 0, 0, smooth=False)
    st = mat("stone_lantern", MARBLE, 0.6)
    cyl(0.3, 0.1, (2.2, -1.4, 0.05), st, verts=12)
    cyl(0.12, 0.7, (2.2, -1.4, 0.45), st, verts=10)
    box((0.4, 0.4, 0.35), (2.2, -1.4, 0.98), mat("GlowStone", (1.0, 0.85, 0.5), 0.3, 0, 1.5))   # 石灯发光窗
    cone(0.35, 0.3, (2.2, -1.4, 1.3), st, verts=4)


# --------------------------------------------------------------- 注册表 ----
# v82：I2 登 1~17、I3 登 18~33、I4 登 34~49；I5 追加 50~60。
BUILDERS = {
    "kite_stall": m_kite_stall, "kite_flying": m_kite_flying,
    "park_gazebo": m_park_gazebo, "park_fountain": m_park_fountain,
    "park_slide": m_park_slide, "park_swing": m_park_swing,
    "park_seesaw": m_park_seesaw, "park_sandbox": m_park_sandbox,
    "park_fitness": m_park_fitness, "park_flowerbed": m_park_flowerbed,
    "park_lamp": m_park_lamp, "park_bin": m_park_bin,
    "plaza_statue": m_plaza_statue, "plaza_clock": m_plaza_clock,
    "plaza_stage": m_plaza_stage, "plaza_screen": m_plaza_screen,
    "plaza_musicfountain": m_plaza_musicfountain,
    "food_skewer": m_food_skewer, "food_noodle": m_food_noodle,
    "food_tea": m_food_tea, "food_icecream": m_food_icecream,
    "food_dumpling": m_food_dumpling, "food_fruit": m_food_fruit,
    "food_lantern": m_food_lantern, "food_table": m_food_table,
    "food_arch": m_food_arch,
    "mall_entrance": m_mall_entrance, "mall_kiosk": m_mall_kiosk,
    "shop_neon": m_shop_neon, "shop_awning": m_shop_awning,
    "atm": m_atm, "vending": m_vending, "billboard": m_billboard,
    "train_platform": m_train_platform, "train_car": m_train_car,
    "train_signal": m_train_signal, "heli_pad": m_heli_pad,
    "airport_terminal": m_airport_terminal, "airport_tower": m_airport_tower,
    "airplane_parked": m_airplane_parked, "runway_light": m_runway_light,
    "viaduct_straight": m_viaduct_straight, "viaduct_pier": m_viaduct_pier,
    "viaduct_ramp": m_viaduct_ramp, "bus_shelter": m_bus_shelter,
    "bike_share": m_bike_share, "traffic_light": m_traffic_light,
    "crosswalk_sign": m_crosswalk_sign, "parking_meter": m_parking_meter,
    "fire_hydrant": m_fire_hydrant, "mailbox": m_mailbox,
    "phone_booth": m_phone_booth, "newsstand": m_newsstand,
    "public_toilet": m_public_toilet, "water_tower": m_water_tower,
    "wind_turbine": m_wind_turbine, "solar_bench": m_solar_bench,
    "cherry_tree": m_cherry_tree, "lotus_pond": m_lotus_pond,
    "rock_garden": m_rock_garden,
}

for _name, _fn in BUILDERS.items():
    if ONLY and _name not in ONLY:
        continue
    try:
        reset()
        _fn()
        export(_name)
    except Exception as e:  # v82：单个模型失败不影响其余
        print("FAIL", _name, repr(e), flush=True)
