#!/usr/bin/env python3
"""v26 画质资产下载：原始资产包 → assets_src/（不进仓库），许可证登记到 assets_src/SOURCES.md。
所有来源均为 CC0（公共领域，可商用、可修改、无需署名；仍在制作名单中致谢）。

  python3 tools/fetch_art.py              全部
  python3 tools/fetch_art.py chars tex    只下载某些组
  python3 tools/fetch_art.py --list

组：chars（KayKit 人物 + 动画）、city（KayKit 城市 + Kenney 城市）、furniture（KayKit / Kenney 家具）、
    food / cars / nature（Kenney）、tex（ambientCG PBR 贴图）、hdri（Poly Haven HDRI）
下载失败不影响游戏（运行时有程序化兜底）。已下载的跳过（按文件存在判断）。
"""
from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "assets_src"
DL = SRC / "dl"

GH = "https://github.com/KayKit-Game-Assets/{repo}/archive/refs/heads/main.zip"
KENNEY = "https://kenney.nl/assets/{slug}"

# (组, 名称, 类型, 参数, 许可证, 来源页)
PACKS = [
    ("chars", "kaykit_adventurers", "gh", "KayKit-Character-Pack-Adventures-1.0", "CC0", "https://kaylousberg.itch.io/kaykit-adventurers"),
    ("chars", "kaykit_skeletons", "gh", "KayKit-Character-Pack-Skeletons-1.0", "CC0", "https://kaylousberg.itch.io/kaykit-skeletons"),
    ("chars", "kenney_mini_characters", "kenney", "mini-characters", "CC0", "https://kenney.nl/assets/mini-characters"),
    ("city", "kaykit_city", "gh", "KayKit-City-Builder-Bits-1.0", "CC0", "https://kaylousberg.itch.io/city-builder-bits"),
    ("city", "kenney_city_commercial", "kenney", "city-kit-commercial", "CC0", "https://kenney.nl/assets/city-kit-commercial"),
    ("city", "kenney_city_suburban", "kenney", "city-kit-suburban", "CC0", "https://kenney.nl/assets/city-kit-suburban"),
    ("city", "kenney_city_roads", "kenney", "city-kit-roads", "CC0", "https://kenney.nl/assets/city-kit-roads"),
    ("furniture", "kaykit_furniture", "gh", "KayKit-Furniture-Bits-1.0", "CC0", "https://kaylousberg.itch.io/furniture-bits"),
    ("furniture", "kaykit_restaurant", "gh", "KayKit-Restaurant-Bits-1.0", "CC0", "https://kaylousberg.itch.io/restaurant-bits"),
    ("furniture", "kenney_furniture", "kenney", "furniture-kit", "CC0", "https://kenney.nl/assets/furniture-kit"),
    ("food", "kenney_food", "kenney", "food-kit", "CC0", "https://kenney.nl/assets/food-kit"),
    ("cars", "kenney_cars", "kenney", "car-kit", "CC0", "https://kenney.nl/assets/car-kit"),
    ("nature", "kenney_nature", "kenney", "nature-kit", "CC0", "https://kenney.nl/assets/nature-kit"),
    ("scifi", "kaykit_space_base", "gh", "KayKit-Space-Base-Bits-1.0", "CC0", "https://kaylousberg.itch.io/space-base-bits"),
]

# ambientCG PBR 贴图（1K JPG，风格化着色器会再做色调统一）
TEXTURES = {
    "ground_grass": "Grass004", "ground_dirt": "Ground037", "asphalt": "Asphalt012", "sidewalk": "PavingStones130",
    "cobble": "PavingStones115", "brick_red": "Bricks076", "brick_white": "Bricks085", "plaster": "Plaster001",
    "concrete": "Concrete034", "wood_floor": "WoodFloor051", "wood_planks": "Planks021", "tiles_white": "Tiles074",
    "tiles_kitchen": "Tiles101", "carpet": "Carpet016", "fabric": "Fabric030", "metal_painted": "PaintedMetal017",
    "roof_tiles": "RoofingTiles013", "marble": "Marble006", "rock": "Rock030", "sand": "Ground054",
}
# Poly Haven HDRI（1K HDR：天空光照 / 反射）
HDRIS = {"day": "kloofendal_48d_partly_cloudy_puresky", "dusk": "kiara_1_dawn", "night": "moonless_golf",
         "overcast": "kloppenheim_06_puresky", "interior": "lebombo"}


def fetch(url: str, dst: Path, tries: int = 3) -> bool:
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 starbay-art-fetch/1.0"})
            with urllib.request.urlopen(req, timeout=300) as r:
                data = r.read()
            if len(data) < 1000:
                raise ValueError(f"响应过小 {len(data)} B")
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(data)
            return True
        except Exception as e:  # noqa: BLE001
            print(f"    重试 {i + 1}/{tries}：{type(e).__name__} {e}")
            time.sleep(2 + i * 3)
    return False


def kenney_zip_url(slug: str) -> str | None:
    import re
    try:
        req = urllib.request.Request(KENNEY.format(slug=slug), headers={"User-Agent": "Mozilla/5.0"})
        html = urllib.request.urlopen(req, timeout=60).read().decode("utf-8", "ignore")
    except Exception as e:  # noqa: BLE001
        print(f"    ✗ 页面读取失败：{e}")
        return None
    m = re.search(r"https://kenney\.nl/media/pages/assets/[a-z0-9/_.-]+\.zip", html)
    return m.group(0) if m else None


def get_pack(name: str, kind: str, arg: str) -> bool:
    out = SRC / name
    if out.exists() and any(out.iterdir()):
        print(f"  · {name} 已存在")
        return True
    url = GH.format(repo=arg) if kind == "gh" else kenney_zip_url(arg)
    if not url:
        return False
    zp = DL / f"{name}.zip"
    print(f"  ↓ {name}  {url}")
    if not (zp.exists() and zp.stat().st_size > 1000) and not fetch(url, zp):
        return False
    out.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(zp) as z:
        z.extractall(out)
    print(f"  ✓ {name}  {zp.stat().st_size // 1024} KB")
    return True


def get_textures() -> list:
    got = []
    for key, aid in TEXTURES.items():
        out = SRC / "textures" / key
        if out.exists() and any(out.glob("*Color*")):
            continue
        url = f"https://ambientcg.com/get?file={aid}_1K-JPG.zip"
        zp = DL / f"tex_{aid}.zip"
        print(f"  ↓ 贴图 {key} ← {aid}")
        if not fetch(url, zp):
            continue
        out.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(zp) as z:
            for m in z.namelist():
                if m.lower().endswith((".jpg", ".png")) and any(t in m for t in ("Color", "NormalGL", "Roughness", "AmbientOcclusion", "Displacement")):
                    (out / Path(m).name).write_bytes(z.read(m))
        got.append((f"textures/{key}", "CC0", f"https://ambientcg.com/view?id={aid}"))
    return got


def get_hdris() -> list:
    got = []
    for key, hid in HDRIS.items():
        dst = SRC / "hdri" / f"{key}.hdr"
        if dst.exists():
            continue
        try:
            meta = json.loads(urllib.request.urlopen(urllib.request.Request(
                f"https://api.polyhaven.com/files/{hid}", headers={"User-Agent": "Mozilla/5.0"}), timeout=60).read())
            url = meta["hdri"]["1k"]["hdr"]["url"]
        except Exception as e:  # noqa: BLE001
            print(f"  ✗ HDRI {key}：{e}")
            continue
        print(f"  ↓ HDRI {key} ← {hid}")
        if fetch(url, dst):
            got.append((f"hdri/{key}.hdr", "CC0", f"https://polyhaven.com/a/{hid}"))
    return got


def register(entries: list) -> None:
    p = SRC / "SOURCES.md"
    old = p.read_text(encoding="utf-8") if p.exists() else "# 原始资产来源与许可（v26）\n\n| 资产 | 许可证 | 来源 |\n|---|---|---|\n"
    for a, lic, src in entries:
        if f"| {a} |" not in old:
            old += f"| {a} | {lic} | {src} |\n"
    p.write_text(old, encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("groups", nargs="*")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    groups = set(a.groups) or {"chars", "city", "furniture", "food", "cars", "nature", "scifi", "tex", "hdri"}
    if a.list:
        for g, n, k, arg, lic, src in PACKS:
            print(f"[{g}] {n:<26} {lic}  {src}")
        return 0
    DL.mkdir(parents=True, exist_ok=True)
    reg = []
    for g, n, k, arg, lic, src in PACKS:
        if g in groups and get_pack(n, k, arg):
            reg.append((n, lic, src))
    if "tex" in groups:
        reg += get_textures()
    if "hdri" in groups:
        reg += get_hdris()
    register(reg)
    print("完成。来源登记：assets_src/SOURCES.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())
