#!/usr/bin/env python3
"""v26：把 assets_src/ 里用到的 CC0 模型拷进 Godot 工程 client/assets/kit/<pack>/，并生成许可登记。
  python3 tools/stage_assets.py

只拷清单里用到的文件（gltf + bin + 贴图 / glb + Textures），不拷整包。
尺寸适配在运行时做（asset_library._fit / fit_height），这里不改模型。
"""
from __future__ import annotations

import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "assets_src"
DST = ROOT / "client" / "assets" / "kit"

PACKS = {
    # 包名: (源目录（相对 assets_src，支持 * 通配）, 文件模式列表, 作者, 来源)
    "kenney_commercial": ("kenney_city_commercial/Models/GLB format", [r"building-[a-n]\.glb", r"building-skyscraper-[a-e]\.glb", r"detail-.*\.glb"],
                          "Kenney", "https://kenney.nl/assets/city-kit-commercial"),
    "kenney_suburban": ("kenney_city_suburban/Models/GLB format", [r"building-type-[a-u]\.glb", r"fence.*\.glb", r"planter\.glb", r"tree-(large|small)\.glb", r"path-.*\.glb"],
                        "Kenney", "https://kenney.nl/assets/city-kit-suburban"),
    "kenney_roads": ("kenney_city_roads/Models/GLB format", [r"light-(curved|square)(-double)?\.glb", r"traffic-light.*\.glb", r"construction-.*\.glb", r"road-sign-.*\.glb", r"electricity-pole\.glb", r"dumpster\.glb"],
                     "Kenney", "https://kenney.nl/assets/city-kit-roads"),
    "kenney_cars": ("kenney_cars/Models/GLB format", [r"(ambulance|delivery|firetruck|garbage-truck|hatchback-sports|police|race|race-future|sedan|sedan-sports|suv|suv-luxury|taxi|van|truck)\.glb", r"kart-.*\.glb"],
                    "Kenney", "https://kenney.nl/assets/car-kit"),
    "kaykit_city": ("kaykit_city/*/addons/*/Assets/gltf", [r"(bench|streetlight|firehydrant|dumpster|trash_[AB]|trafficlight_[ABC]|bush|watertower|box_[AB]|car_\w+|building_[A-H])\.gltf"],
                    "Kay Lousberg", "https://kaylousberg.itch.io/city-builder-bits"),
    "kaykit_furniture": ("kaykit_furniture/*/addons/*/Assets/gltf", [r".*\.gltf"],
                         "Kay Lousberg", "https://kaylousberg.itch.io/furniture-bits"),
    "kaykit_restaurant": ("kaykit_restaurant/*/addons/*/Assets/gltf", [r".*\.gltf"],
                          "Kay Lousberg", "https://kaylousberg.itch.io/restaurant-bits"),
    "kenney_food": ("kenney_food/Models/GLB format", [r".*\.glb"],
                    "Kenney", "https://kenney.nl/assets/food-kit"),
    "kenney_nature": ("kenney_nature/Models/GLTF format", [r"tree_(default|detailed|fat|oak|tall|cone|pineRound[A-C]|pineTall[A-B]|palmTall|plateau|simple)(_fall|_dark)?\.glb",
                                                            r"plant_bush(Large|Detailed|Small)?\.glb", r"flower_(purple|red|yellow)[AB]\.glb", r"grass(_large|_leafs)?\.glb", r"rock_(small|large)[A-C]\.glb"],
                      "Kenney", "https://kenney.nl/assets/nature-kit"),
    "kaykit_skeletons": ("kaykit_skeletons/*/addons/*/Characters/gltf", [r".*\.glb"],
                         "Kay Lousberg", "https://kaylousberg.itch.io/kaykit-skeletons"),
}


def resolve(rel: str) -> Path | None:
    hits = sorted(SRC.glob(rel))
    return hits[0] if hits else None


def gltf_deps(p: Path) -> list[str]:
    """gltf 引用的外部文件（bin / 贴图）；glb 引用的外部贴图。"""
    try:
        txt = p.read_bytes()[:400000].decode("utf-8", "ignore")
    except OSError:
        return []
    return sorted(set(re.findall(r'"uri"\s*:\s*"([^"]+)"', txt)) - {""})


def stage_textures() -> int:
    """ambientCG → client/assets/textures/<key>/{albedo,normal,rough,ao}.jpg（固定文件名，着色器按名加载）"""
    src = SRC / "textures"
    dst = ROOT / "client" / "assets" / "textures"
    n = 0
    if not src.exists():
        return 0
    for d in sorted(src.iterdir()):
        if not d.is_dir():
            continue
        out = dst / d.name
        out.mkdir(parents=True, exist_ok=True)
        for tag, name in (("_Color", "albedo"), ("_NormalGL", "normal"), ("_Roughness", "rough"), ("_AmbientOcclusion", "ao")):
            hit = next((f for f in d.iterdir() if tag in f.name), None)
            if hit:
                shutil.copy2(hit, out / f"{name}{hit.suffix.lower()}")
        n += 1
    return n


def stage_hdri() -> int:
    src = SRC / "hdri"
    dst = ROOT / "client" / "assets" / "hdri"
    if not src.exists():
        return 0
    dst.mkdir(parents=True, exist_ok=True)
    n = 0
    for f in src.glob("*.hdr"):
        shutil.copy2(f, dst / f.name)
        n += 1
    return n


def main() -> None:
    DST.mkdir(parents=True, exist_ok=True)
    print(f"  ✓ 贴图 {stage_textures()} 套，HDRI {stage_hdri()} 张")
    rows = []
    total = 0
    for pack, (rel, pats, author, url) in PACKS.items():
        src = resolve(rel)
        if src is None:
            print(f"  · {pack}: 源目录不存在（先运行 tools/fetch_art.py）")
            continue
        out = DST / pack
        out.mkdir(parents=True, exist_ok=True)
        n = 0
        for f in sorted(src.iterdir()):
            if not any(re.fullmatch(p, f.name) for p in pats):
                continue
            shutil.copy2(f, out / f.name)
            for dep in gltf_deps(f):
                if dep.startswith("data:"):
                    continue
                s = src / dep
                d = out / dep
                if s.exists():
                    d.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(s, d)
            n += 1
        total += n
        rows.append(f"| kit/{pack}/ | {n} 个模型 | {author} | CC0 1.0 | {url} |")
        print(f"  ✓ {pack}: {n}")
    lic = ROOT / "client" / "assets" / "LICENSES.md"
    head = "# 第三方资产许可登记（v26）\n\n全部为 CC0 1.0（公共领域，可商用、可修改、无需署名）。仍在制作名单中致谢作者。\n\n" \
           "| 目录 | 数量 | 作者 | 许可 | 来源 |\n|---|---|---|---|---|\n"
    extra = ["| models/characters/townsfolk_*.glb | 7 个角色（去武器、统一尺寸，76 个动作） | Kay Lousberg（KayKit Adventurers） | CC0 1.0 | https://kaylousberg.itch.io/kaykit-adventurers |"]
    tex = ROOT / "client" / "assets" / "textures"
    if tex.exists():
        extra.append("| textures/ | PBR 贴图 | ambientCG | CC0 1.0 | https://ambientcg.com |")
    hdri = ROOT / "client" / "assets" / "hdri"
    if hdri.exists():
        extra.append("| hdri/ | HDRI 天空 | Poly Haven | CC0 1.0 | https://polyhaven.com |")
    lic.write_text(head + "\n".join(rows + extra) + "\n", encoding="utf-8")
    print(f"完成：{total} 个模型 → {DST}；许可 → {lic}")


if __name__ == "__main__":
    main()
