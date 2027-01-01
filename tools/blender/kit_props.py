"""道具套件（v11）：长椅、路灯、花箱、遮阳伞、自行车架、树（3 种）、灌木。

运行：blender -b -P tools/blender/kit_props.py [-- 名字 ...]
输出：client/assets/models/props/<name>.glb、nature/<name>.glb
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import box, cyl, empty, export, mat, reset_scene, sphere  # noqa: E402


def bench():
    r = empty("bench")
    for i in range(4):
        box("slat", (1.8, 0.1, 0.04), (0, -0.2 + i * 0.12, 0.45), mat("wood_light", 0.75), 0.01, r)
    for i in range(3):
        o = box("back", (1.8, 0.04, 0.1), (0, 0.24, 0.62 + i * 0.13), mat("wood_light", 0.75), 0.01, r)
        o.rotation_euler.x = math.radians(-10)
    for s in (-1, 1):
        box("leg", (0.06, 0.5, 0.45), (s * 0.8, 0, 0.22), mat("charcoal", 0.45, 0.7), 0.01, r)
        box("arm", (0.06, 0.45, 0.05), (s * 0.84, 0, 0.65), mat("charcoal", 0.45, 0.7), 0.01, r)


def street_lamp():
    r = empty("street_lamp")
    cyl("base", 0.14, 0.4, (0, 0, 0.2), mat("charcoal", 0.5, 0.7), 12, r)
    cyl("pole", 0.05, 3.6, (0, 0, 2.2), mat("charcoal", 0.45, 0.7), 10, r)
    cyl("collar", 0.08, 0.1, (0, 0, 3.95), mat("gold", 0.35, 0.8), 10, r)
    cyl("lantern", 0.2, 0.45, (0, 0, 4.25), mat("lamp_warm", 0.3, 0, 3.0), 6, r)
    cyl("cap", 0.28, 0.16, (0, 0, 4.55), mat("charcoal", 0.45, 0.7), 6, r, r2=0.04)


def planter():
    r = empty("planter")
    box("box", (1.2, 0.5, 0.45), (0, 0, 0.23), mat("terracotta", 0.85), 0.03, r)
    box("soil", (1.1, 0.4, 0.04), (0, 0, 0.44), mat("cocoa", 0.95), 0, r)
    rnd = random.Random(3)
    for i in range(7):
        c = rnd.choice(["pink", "coral", "amber", "lavender", "white"])
        sphere("flower", 0.09, (-0.45 + i * 0.15, rnd.uniform(-0.12, 0.12), 0.55 + rnd.uniform(0, 0.08)), mat(c, 0.9), 1, r)
        sphere("leaf", 0.12, (-0.4 + i * 0.14, rnd.uniform(-0.1, 0.1), 0.48), mat("leaf", 0.9), 1, r)


def parasol():
    r = empty("parasol")
    cyl("pole", 0.03, 2.4, (0, 0, 1.2), mat("offwhite", 0.5), 8, r)
    cyl("canopy", 1.4, 0.4, (0, 0, 2.35), mat("red", 0.8), 8, r, r2=0.05)
    cyl("base", 0.3, 0.08, (0, 0, 0.04), mat("charcoal", 0.6, 0.5), 12, r)


def bike_rack():
    r = empty("bike_rack")
    for i in range(4):
        x = -0.9 + i * 0.6
        for s in (-1, 1):
            cyl("leg", 0.025, 0.7, (x, s * 0.25, 0.35), mat("silver", 0.35, 0.8), 8, r)
        o = cyl("top", 0.025, 0.5, (x, 0, 0.7), mat("silver", 0.35, 0.8), 8, r)
        o.rotation_euler.x = math.radians(90)


def tree(kind: str):
    r = empty(f"tree_{kind}")
    rnd = random.Random(hash(kind) & 0xffff)
    trunk_h = {"round": 2.2, "tall": 3.4, "pine": 1.2}[kind]
    cyl("trunk", 0.16, trunk_h, (0, 0, trunk_h / 2), mat("wood", 0.9), 8, r, r2=0.11)
    if kind == "round":
        for i in range(5):
            sphere("crown", rnd.uniform(0.9, 1.3), (rnd.uniform(-0.6, 0.6), rnd.uniform(-0.6, 0.6), trunk_h + 0.8 + rnd.uniform(0, 0.8)),
                   mat(rnd.choice(["leaf", "grass", "forest"]), 0.9), 1, r)
    elif kind == "tall":
        sphere("crown", 1.0, (0, 0, trunk_h + 1.5), mat("leaf", 0.9), 2, r, scale=(1, 1, 1.9))
        sphere("crown2", 0.7, (0.3, 0.2, trunk_h + 2.8), mat("grass", 0.9), 1, r)
    else:
        for i, (rad, z) in enumerate(((1.4, 1.6), (1.1, 2.6), (0.75, 3.5))):
            cyl("tier", rad, 1.4, (0, 0, trunk_h + z - 0.8), mat("forest" if i % 2 == 0 else "moss", 0.9), 8, r, r2=0.05)


def shrub():
    r = empty("shrub")
    rnd = random.Random(11)
    for i in range(4):
        sphere("bush", rnd.uniform(0.35, 0.55), (rnd.uniform(-0.4, 0.4), rnd.uniform(-0.3, 0.3), 0.35 + rnd.uniform(0, 0.15)),
               mat(rnd.choice(["leaf", "grass"]), 0.9), 1, r)


PROPS = {"bench": ("props", bench), "street_lamp": ("props", street_lamp), "planter": ("props", planter), "parasol": ("props", parasol),
         "bike_rack": ("props", bike_rack), "tree_round": ("nature", lambda: tree("round")), "tree_tall": ("nature", lambda: tree("tall")),
         "tree_pine": ("nature", lambda: tree("pine")), "shrub": ("nature", shrub)}


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for name in (argv or list(PROPS)):
        folder, fn = PROPS[name]
        reset_scene()
        fn()
        export(f"{folder}/{name}.glb")


if __name__ == "__main__":
    main()
