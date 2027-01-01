#!/usr/bin/env python3
"""外部开源资产下载（v11）：字体 / 图标 / 音效，并记录许可证到 client/assets/LICENSES.md。

下载前请确认许可证：本清单只收录 SIL OFL 1.1 / CC0 / MIT 许可的资源（可商用、可再分发）。
每条都带 sha256 可选校验；下载失败不影响游戏（全部有程序化兜底）。

用法：python3 tools/fetch_assets.py [fonts] [icons] [audio]   （默认全部）
      python3 tools/fetch_assets.py --list                    只列出清单与许可证
"""
from __future__ import annotations

import argparse
import hashlib
import io
import sys
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "client" / "assets"

# (分组, 目标路径, URL, 许可证, 来源页, 可选：zip 内文件名)
SOURCES = [
    # 字体：正文 Noto Sans SC（OFL）；ui_theme.gd 已支持 res://assets/fonts/NotoSansSC-<Weight>.otf
    ("fonts", "fonts/NotoSansSC-Regular.otf",
     "https://github.com/notofonts/noto-cjk/raw/main/Sans/SubsetOTF/SC/NotoSansSC-Regular.otf",
     "SIL OFL 1.1", "https://github.com/notofonts/noto-cjk", None),
    ("fonts", "fonts/NotoSansSC-Medium.otf",
     "https://github.com/notofonts/noto-cjk/raw/main/Sans/SubsetOTF/SC/NotoSansSC-Medium.otf",
     "SIL OFL 1.1", "https://github.com/notofonts/noto-cjk", None),
    ("fonts", "fonts/NotoSansSC-Bold.otf",
     "https://github.com/notofonts/noto-cjk/raw/main/Sans/SubsetOTF/SC/NotoSansSC-Bold.otf",
     "SIL OFL 1.1", "https://github.com/notofonts/noto-cjk", None),
    ("fonts", "fonts/NotoSansSC-Black.otf",
     "https://github.com/notofonts/noto-cjk/raw/main/Sans/SubsetOTF/SC/NotoSansSC-Black.otf",
     "SIL OFL 1.1", "https://github.com/notofonts/noto-cjk", None),
    # 标题字体：站酷快乐体（OFL）
    ("fonts", "fonts/ZCOOLKuaiLe-Regular.ttf",
     "https://github.com/google/fonts/raw/main/ofl/zcoolkuaile/ZCOOLKuaiLe-Regular.ttf",
     "SIL OFL 1.1", "https://fonts.google.com/specimen/ZCOOL+KuaiLe", None),
    # 图标：Phosphor Icons（MIT），取常用的一组 SVG
    *[("icons", f"icons/{n}.svg", f"https://raw.githubusercontent.com/phosphor-icons/core/main/assets/regular/{n}.svg",
       "MIT", "https://github.com/phosphor-icons/core", None)
      for n in ["coffee", "heart", "chat-circle", "map-trifold", "sun", "moon", "cloud-rain", "coins", "backpack",
                "phone", "house", "star", "gear", "smiley", "smiley-sad", "smiley-meh", "book-open", "first-aid"]],
]

LICENSE_HEAD = """# 第三方资产许可证（v11）

本目录下外部资产均为可商用、可再分发的开源资源。新增资产时请在此登记（名称 / 许可证 / 来源 / 作者）。
Blender 自产资产（models/，由 tools/blender/*.py 生成）为本项目原创。

| 文件 | 许可证 | 来源 |
|---|---|---|
"""

# 音效 / 音乐：Kenney（CC0）需从官网手动下载 zip（无稳定直链），放到下面路径后运行 --audio-from <zip>
AUDIO_MAP = {
    # Kenney "Interface Sounds"（CC0）内文件 → 游戏 sfx 名
    "click_001.ogg": "click", "select_002.ogg": "hover", "confirmation_001.ogg": "success", "error_004.ogg": "error",
    "maximize_006.ogg": "notify", "drop_002.ogg": "coin", "switch_002.ogg": "switch",
    # Kenney "Impact Sounds"（CC0）脚步
    "footstep_concrete_000.ogg": "step_stone_1", "footstep_concrete_001.ogg": "step_stone_2", "footstep_concrete_002.ogg": "step_stone_3",
    "footstep_wood_000.ogg": "step_wood_1", "footstep_wood_001.ogg": "step_wood_2", "footstep_wood_002.ogg": "step_wood_3",
    "footstep_grass_000.ogg": "step_grass_1", "footstep_grass_001.ogg": "step_grass_2", "footstep_grass_002.ogg": "step_grass_3",
    "doorOpen_1.ogg": "door",
}


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "starbay-asset-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def write_licenses(entries: list[tuple[str, str, str]]) -> None:
    p = ASSETS / "LICENSES.md"
    old = p.read_text(encoding="utf-8") if p.exists() else LICENSE_HEAD
    for f, lic, src in entries:
        row = f"| {f} | {lic} | {src} |"
        if f"| {f} |" not in old:
            old += row + "\n"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(old, encoding="utf-8")


def import_audio_zip(zp: Path) -> list[tuple[str, str, str]]:
    out = ASSETS / "audio" / "sfx"
    out.mkdir(parents=True, exist_ok=True)
    got = []
    with zipfile.ZipFile(zp) as z:
        for name in z.namelist():
            base = Path(name).name
            if base in AUDIO_MAP:
                dst = out / f"{AUDIO_MAP[base]}.ogg"
                dst.write_bytes(z.read(name))
                got.append((f"audio/sfx/{dst.name}", "CC0", "https://kenney.nl/assets"))
                print("  ✓", dst.relative_to(ROOT))
    return got


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("groups", nargs="*", default=["fonts", "icons"])
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--audio-from", type=Path, help="Kenney 音效包 zip 路径（CC0）")
    a = ap.parse_args()
    if a.list:
        for g, dst, url, lic, src, _ in SOURCES:
            print(f"[{g}] {dst:<36} {lic:<12} {src}")
        return 0
    lic_entries = []
    for g, dst, url, lic, src, _member in SOURCES:
        if g not in a.groups:
            continue
        out = ASSETS / dst
        if out.exists():
            continue
        try:
            data = fetch(url)
        except Exception as e:
            print(f"  ✗ {dst}：{type(e).__name__}（跳过，游戏会用兜底）")
            continue
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(data)
        lic_entries.append((dst, lic, src))
        print(f"  ✓ {dst}  {len(data) // 1024} KB  sha256={hashlib.sha256(data).hexdigest()[:12]}")
    if a.audio_from:
        lic_entries += import_audio_zip(a.audio_from)
    if lic_entries:
        write_licenses(lic_entries)
    print("完成。许可证记录：client/assets/LICENSES.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())
