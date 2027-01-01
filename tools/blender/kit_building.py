"""模块化建筑套件（v11）：用同一套部件拼出样板街的 5 栋建筑 + 散件。

运行：blender -b -P tools/blender/kit_building.py            （全部）
      blender -b -P tools/blender/kit_building.py -- cafe    （只生成一栋）
输出：client/assets/models/buildings/<id>.glb  +  kit/<part>.glb
尺度规范（v11 方案 4.1）：层高 3.0m、门 1.1×2.2m、人物 1.7m。建筑正面朝 +Z（Godot 中 facing S = 0°）。

部件
  墙段 wall_{2,3,4}m（带层间腰线）/ 窗 window_{a,b,c}（窗框 + 窗台 + 玻璃）/ 门 door（门框 + 门廊台阶）
  屋檐 eaves / 雨棚 awning（条纹）/ 招牌板 sign / 阳台 balcony / 烟囱 chimney / 坡屋顶 roof_gable
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import box, cyl, empty, export, mat, reset_scene  # noqa: E402

import bpy  # noqa: E402

FLOOR_H = 3.0
DOOR_W, DOOR_H = 1.1, 2.2


# ================================================================ 部件 ====
def window(parent, x, z_face, y, style="a", wall="cream", frame="offwhite"):
    """窗：窗框 + 玻璃 + 窗台（+ b 款百叶，c 款拱形顶饰）。z_face 为墙面 z 坐标。"""
    w, h = (1.1, 1.4) if style != "c" else (0.9, 1.6)
    fm = mat(frame, 0.7)
    box("frame_t", (w + 0.16, 0.1, 0.08), (x, z_face + 0.04, y + h / 2 + 0.05), fm, 0.015, parent)
    box("frame_b", (w + 0.16, 0.1, 0.08), (x, z_face + 0.04, y - h / 2 - 0.05), fm, 0.015, parent)
    box("frame_l", (0.08, 0.1, h), (x - w / 2 - 0.04, z_face + 0.04, y), fm, 0.015, parent)
    box("frame_r", (0.08, 0.1, h), (x + w / 2 + 0.04, z_face + 0.04, y), fm, 0.015, parent)
    box("mullion", (0.04, 0.06, h), (x, z_face + 0.03, y), fm, 0, parent)
    box("glass", (w, 0.02, h), (x, z_face - 0.02, y), mat("glass", 0.08, 0.3), 0, parent)
    box("sill", (w + 0.3, 0.22, 0.07), (x, z_face + 0.1, y - h / 2 - 0.12), mat("paper", 0.8), 0.02, parent)
    if style == "b":
        for s in (-1, 1):
            sh = box("shutter", (0.42, 0.05, h + 0.05), (x + s * (w / 2 + 0.3), z_face + 0.05, y), mat(wall_accent(wall), 0.7), 0.012, parent)
            for k in range(6):
                box("slat", (0.36, 0.03, 0.03), (x + s * (w / 2 + 0.3), z_face + 0.08, y - h / 2 + 0.15 + k * h / 6.2), mat(wall_accent(wall), 0.7), 0, parent)
    if style == "c":
        box("arch", (w + 0.3, 0.12, 0.18), (x, z_face + 0.06, y + h / 2 + 0.2), mat(frame, 0.7), 0.03, parent)
        # 花箱
        box("planter", (w + 0.1, 0.25, 0.22), (x, z_face + 0.2, y - h / 2 - 0.25), mat("wood", 0.8), 0.02, parent)
        for k in range(4):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.13, location=(x - w / 2 + 0.15 + k * w / 3.3, z_face + 0.22, y - h / 2 - 0.06))
            o = bpy.context.active_object
            o.data.materials.append(mat(["pink", "coral", "leaf", "amber"][k % 4], 0.9))
            o.parent = parent


def wall_accent(wall: str) -> str:
    return {"cream": "sage", "blush": "fog_blue", "fog_blue": "navy", "sage": "moss", "sand": "terracotta"}.get(wall, "moss")


def door(parent, x, z_face, color="moss", frame="offwhite", steps=True, glass=False):
    fm = mat(frame, 0.7)
    box("door_frame_t", (DOOR_W + 0.3, 0.14, 0.14), (x, z_face + 0.06, DOOR_H + 0.07 + 0.25), fm, 0.02, parent)
    box("door_frame_l", (0.14, 0.14, DOOR_H), (x - DOOR_W / 2 - 0.07, z_face + 0.06, DOOR_H / 2 + 0.25), fm, 0.02, parent)
    box("door_frame_r", (0.14, 0.14, DOOR_H), (x + DOOR_W / 2 + 0.07, z_face + 0.06, DOOR_H / 2 + 0.25), fm, 0.02, parent)
    if glass:
        box("door_glass", (DOOR_W, 0.03, DOOR_H - 0.2), (x, z_face - 0.02, DOOR_H / 2 + 0.3), mat("glass", 0.08, 0.3), 0, parent)
        box("door_rail", (DOOR_W, 0.06, 0.12), (x, z_face, 0.35), mat(color, 0.6), 0.01, parent)
    else:
        box("door", (DOOR_W, 0.06, DOOR_H), (x, z_face, DOOR_H / 2 + 0.25), mat(color, 0.6), 0.015, parent)
        for py in (0.9, 1.9):
            box("panel", (DOOR_W - 0.3, 0.02, 0.7), (x, z_face + 0.035, py), mat(color, 0.55), 0.01, parent)
    cyl("knob", 0.04, 0.06, (x + DOOR_W / 2 - 0.15, z_face + 0.07, 1.25), mat("gold", 0.3, 0.8), 8, parent)
    if steps:
        box("step1", (DOOR_W + 0.8, 0.5, 0.12), (x, z_face + 0.35, 0.06), mat("pave", 0.9), 0.02, parent)
        box("step2", (DOOR_W + 0.5, 0.35, 0.13), (x, z_face + 0.2, 0.18), mat("pave", 0.9), 0.02, parent)
    # 门灯
    box("lamp_arm", (0.05, 0.25, 0.05), (x + DOOR_W / 2 + 0.35, z_face + 0.12, 2.55), mat("charcoal", 0.5, 0.6), 0, parent)
    box("lamp", (0.16, 0.16, 0.22), (x + DOOR_W / 2 + 0.35, z_face + 0.25, 2.45), mat("lamp_warm", 0.4, 0, 2.5), 0.02, parent)


def awning(parent, x, z_face, y, w, a="red", b="offwhite"):
    """条纹雨棚：斜面 + 垂边。"""
    n = max(3, int(w / 0.5))
    sw = w / n
    for i in range(n):
        c = mat(a if i % 2 == 0 else b, 0.8)
        o = box("awn", (sw, 1.2, 0.04), (x - w / 2 + sw * (i + 0.5), z_face + 0.55, y), c, 0, parent)
        o.rotation_euler.x = math.radians(-22)
        box("awn_flap", (sw, 0.03, 0.25), (x - w / 2 + sw * (i + 0.5), z_face + 1.1, y - 0.33), c, 0, parent)
    for s in (-1, 1):
        box("awn_arm", (0.03, 1.1, 0.03), (x + s * (w / 2 - 0.05), z_face + 0.55, y - 0.1), mat("charcoal", 0.5, 0.6), 0, parent)


def sign_board(parent, x, z_face, y, w, color="navy", trim="gold"):
    box("sign", (w, 0.1, 0.6), (x, z_face + 0.08, y), mat(color, 0.6), 0.02, parent)
    box("sign_trim", (w + 0.1, 0.06, 0.08), (x, z_face + 0.12, y + 0.32), mat(trim, 0.4, 0.5), 0, parent)
    box("sign_trim2", (w + 0.1, 0.06, 0.08), (x, z_face + 0.12, y - 0.32), mat(trim, 0.4, 0.5), 0, parent)


def balcony(parent, x, z_face, y, w=1.8):
    box("balc_slab", (w, 0.8, 0.12), (x, z_face + 0.4, y), mat("paper", 0.8), 0.02, parent)
    n = int(w / 0.14)
    for i in range(n + 1):
        cyl("baluster", 0.018, 0.8, (x - w / 2 + i * w / n, z_face + 0.76, y + 0.46), mat("charcoal", 0.5, 0.6), 6, parent)
    box("rail", (w, 0.06, 0.05), (x, z_face + 0.76, y + 0.88), mat("charcoal", 0.5, 0.6), 0, parent)


def eaves(parent, w, d, y, color="offwhite"):
    box("cornice", (w + 0.5, d + 0.5, 0.25), (0, 0, y + 0.12), mat(color, 0.8), 0.05, parent)
    box("cornice2", (w + 0.3, d + 0.3, 0.12), (0, 0, y - 0.08), mat(color, 0.8), 0.03, parent)


def roof_gable(parent, w, d, y, color="terracotta", pitch=32.0):
    rise = (w / 2) * math.tan(math.radians(pitch))
    slope = math.hypot(w / 2, rise)
    for s in (-1, 1):
        o = box("roof", (slope + 0.35, d + 0.6, 0.16), (s * w / 4, 0, y + rise / 2), mat(color, 0.8), 0.03, parent)
        o.rotation_euler.y = math.radians(-pitch * s)
    # 山墙三角
    bpy.ops.mesh.primitive_cone_add(vertices=3, radius1=1, depth=d, location=(0, 0, y))
    tri = bpy.context.active_object
    tri.rotation_euler = (math.radians(90), 0, math.radians(90))
    tri.scale = (rise / 1.5 * 1.0, w / 1.73, 1)
    tri.name = "gable"
    tri.data.materials.append(mat("cream", 0.85))
    tri.parent = parent


def chimney(parent, x, y0, z=0.0):
    box("chimney", (0.6, 0.6, 1.6), (x, z, y0 + 0.8), mat("brick", 0.9), 0.03, parent)
    box("chimney_cap", (0.75, 0.75, 0.12), (x, z, y0 + 1.66), mat("charcoal", 0.8), 0.02, parent)


def body(parent, w, d, floors, wall="cream", base="stone_dark"):
    h = floors * FLOOR_H
    box("body", (w, d, h), (0, 0, h / 2 + 0.25), mat(wall, 0.88), 0.06, parent)
    box("plinth", (w + 0.12, d + 0.12, 0.5), (0, 0, 0.25), mat(base, 0.9), 0.03, parent)
    for f in range(1, floors):
        box("belt", (w + 0.08, d + 0.08, 0.12), (0, 0, f * FLOOR_H + 0.25), mat("offwhite", 0.8), 0.02, parent)
    return h + 0.25


# Blender 坐标：X 右、Y 深（-Y 为正面 → 导出 +Y up 后正面朝 +Z），Z 上
def front(d):
    return -d / 2


# ================================================================ 建筑 ====
def build_cafe():
    """晴空咖啡馆：2 层，一层大玻璃橱窗 + 条纹雨棚 + 招牌 + 户外座位。占地 20×14（地块），体块 12×9。"""
    root = empty("cafe")
    w, d = 12.0, 9.0
    top = body(root, w, d, 2, "blush")
    zf = front(d) - 0.01
    # 一层：橱窗 + 玻璃门
    for x in (-3.8, 3.2):
        box("shop_glass", (3.6, 0.04, 2.2), (x, zf - 0.02, 1.55), mat("glass", 0.06, 0.3), 0, root)
        box("shop_frame", (3.8, 0.12, 0.12), (x, zf + 0.02, 2.7), mat("moss", 0.6), 0.02, root)
        box("shop_frame_b", (3.8, 0.12, 0.3), (x, zf + 0.02, 0.4), mat("moss", 0.6), 0.02, root)
    door(root, -0.3, zf, "moss", glass=True, steps=False)
    awning(root, 0, zf, 3.3, w - 0.6, "red", "offwhite")
    sign_board(root, 0, zf, 3.95, 5.0, "moss", "gold")
    # 二层：3 扇窗 c 款（花箱）
    for x in (-4, 0, 4):
        window(root, x, zf, FLOOR_H + 1.75, "c", "blush")
    eaves(root, w, d, top)
    # 屋顶小露台栏杆
    for x in range(-5, 6):
        cyl("roof_post", 0.03, 0.7, (x, front(d) + 0.3, top + 0.55), mat("charcoal", 0.5, 0.6), 6, root)
    # 户外座位（2 组桌椅 + 遮阳伞）
    for x in (-4.0, 4.0):
        table_set(root, x, zf - 2.6)
    return root


def table_set(parent, x, y):
    cyl("table_top", 0.45, 0.05, (x, y, 0.75), mat("offwhite", 0.6), 16, parent)
    cyl("table_leg", 0.04, 0.72, (x, y, 0.37), mat("charcoal", 0.4, 0.7), 8, parent)
    for a in (0, 180):
        cx = x + 0.75 * math.cos(math.radians(a))
        box("chair_seat", (0.42, 0.42, 0.05), (cx, y, 0.45), mat("wood_light", 0.7), 0.01, parent)
        box("chair_back", (0.05, 0.42, 0.45), (cx + 0.2 * (1 if a == 0 else -1), y, 0.7), mat("wood_light", 0.7), 0.01, parent)
        for dx in (-0.17, 0.17):
            for dy in (-0.17, 0.17):
                cyl("chair_leg", 0.018, 0.44, (cx + dx, y + dy, 0.22), mat("charcoal", 0.4, 0.7), 6, parent)
    cyl("umbrella_pole", 0.025, 2.4, (x, y, 1.2), mat("offwhite", 0.5), 8, parent)
    cyl("umbrella", 1.3, 0.35, (x, y, 2.4), mat("offwhite", 0.8), 8, parent, r2=0.05)


def build_bookstore():
    """书店：3 层窄楼，百叶窗、深色木门、竖向招牌、阳台。体块 9×9。"""
    root = empty("bookstore")
    w, d = 9.0, 9.0
    top = body(root, w, d, 3, "fog_blue")
    zf = front(d) - 0.01
    box("shop_glass", (4.0, 0.04, 2.1), (-1.8, zf - 0.02, 1.5), mat("glass", 0.06, 0.3), 0, root)
    box("shop_frame", (4.2, 0.12, 0.14), (-1.8, zf + 0.02, 2.6), mat("wood_dark", 0.6), 0.02, root)
    door(root, 2.6, zf, "wood_dark")
    sign_board(root, -1.8, zf, 3.1, 4.2, "navy", "gold")
    for f in (1, 2):
        for x in (-2.4, 2.4):
            window(root, x, zf, f * FLOOR_H + 1.75, "b", "fog_blue")
    balcony(root, 0, zf, FLOOR_H * 2 + 0.3, 2.4)
    eaves(root, w, d, top, "offwhite")
    # 竖向挂牌
    box("blade_arm", (0.05, 0.8, 0.05), (w / 2 - 0.3, zf - 0.4, 5.2), mat("charcoal", 0.5, 0.6), 0, root)
    box("blade", (0.08, 0.7, 1.4), (w / 2 - 0.3, zf - 0.7, 4.5), mat("amber", 0.6), 0.02, root)
    return root


def build_bakery():
    """面包房：1.5 层小屋，坡屋顶 + 烟囱 + 窗前面包架。体块 10×8。"""
    root = empty("bakery")
    w, d = 10.0, 8.0
    top = body(root, w, d, 1, "sand")
    box("attic", (w, d, 1.2), (0, 0, top + 0.6), mat("sand", 0.88), 0.05, root)
    zf = front(d) - 0.01
    box("shop_glass", (3.4, 0.04, 1.8), (-2.6, zf - 0.02, 1.5), mat("glass", 0.06, 0.3), 0, root)
    box("shop_frame", (3.6, 0.12, 0.12), (-2.6, zf + 0.02, 2.45), mat("terracotta", 0.6), 0.02, root)
    door(root, 1.6, zf, "terracotta")
    awning(root, -2.6, zf, 2.9, 3.8, "amber", "offwhite")
    sign_board(root, 1.6, zf, 3.35, 2.6, "terracotta", "offwhite")
    roof_gable(root, w + 0.2, d, top + 1.2, "rust")
    chimney(root, 3.0, top + 2.4, 1.5)
    return root


def build_clinic():
    """诊所：2 层白楼，绿十字灯箱、双开玻璃门、带雨篷门廊。体块 14×10。"""
    root = empty("clinic")
    w, d = 14.0, 10.0
    top = body(root, w, d, 2, "offwhite", "slate")
    zf = front(d) - 0.01
    door(root, -0.6, zf, "fog_blue", glass=True)
    door(root, 0.6, zf, "fog_blue", glass=True, steps=False)
    box("canopy", (4.0, 2.0, 0.18), (0, zf - 1.0, 3.0), mat("paper", 0.7), 0.04, root)
    for s in (-1, 1):
        cyl("canopy_post", 0.07, 2.9, (s * 1.8, zf - 1.8, 1.45), mat("offwhite", 0.6), 10, root)
    for x in (-5, -3, 3, 5):
        window(root, x, zf, 1.6, "a", "offwhite", "silver")
    for x in (-5, -2.5, 0, 2.5, 5):
        window(root, x, zf, FLOOR_H + 1.75, "a", "offwhite", "silver")
    eaves(root, w, d, top, "mist")
    # 十字灯箱
    box("cross_v", (0.35, 0.15, 1.1), (w / 2 - 1.0, zf - 0.1, top - 1.0), mat("green", 0.5, 0, 2.0), 0.02, root)
    box("cross_h", (1.1, 0.15, 0.35), (w / 2 - 1.0, zf - 0.1, top - 1.0), mat("green", 0.5, 0, 2.0), 0.02, root)
    return root


def build_apartment():
    """主人公公寓（河畔小屋）：2 层小屋，坡屋顶、门廊、阳台、花箱。体块 9×8。"""
    root = empty("home")
    w, d = 9.0, 8.0
    top = body(root, w, d, 2, "cream")
    zf = front(d) - 0.01
    door(root, -2.0, zf, "navy")
    box("porch_roof", (2.4, 1.4, 0.12), (-2.0, zf - 0.7, 2.95), mat("terracotta", 0.8), 0.03, root)
    for s in (-1, 1):
        cyl("porch_post", 0.06, 2.7, (-2.0 + s * 1.05, zf - 1.3, 1.35), mat("offwhite", 0.6), 10, root)
    window(root, 1.8, zf, 1.6, "b", "cream")
    for x in (-2.0, 1.8):
        window(root, x, zf, FLOOR_H + 1.75, "c", "cream")
    balcony(root, 1.8, zf, FLOOR_H + 0.3, 2.0)
    roof_gable(root, w + 0.2, d, top, "terracotta")
    chimney(root, -2.6, top + 1.2, 1.2)
    return root


BUILDINGS = {"cafe": build_cafe, "bookstore": build_bookstore, "bakery": build_bakery, "clinic": build_clinic, "home": build_apartment}


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    todo = argv or list(BUILDINGS)
    for name in todo:
        reset_scene()
        BUILDINGS[name]()
        export(f"buildings/{name}.glb")


if __name__ == "__main__":
    main()
