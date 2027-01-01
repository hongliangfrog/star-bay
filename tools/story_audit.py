"""主线剧情静态审查（只读数据，不启动游戏）：
  - 每章每个 objective 的 piece.kind 是否有 client/scripts/story/sp_<kind>.gd
  - piece.at / rings / shots 坐标是否落在建筑占地内（content/town.yaml + world.yaml extra_facilities + 静态地标）
  - 坐标是否在河里（|z-222| < 22）
  - trigger 是否重复（同名 ev: 会被提前完成）
  - scene 的 who 是否在 cast 或居民里
python3 tools/story_audit.py
"""
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
C = ROOT / "content"
SP = ROOT / "client" / "scripts" / "story"

town = yaml.safe_load((C / "town.yaml").read_text(encoding="utf-8"))
world = yaml.safe_load((C / "world.yaml").read_text(encoding="utf-8")) or {}
rects = []
heights = {}
for b in town.get("buildings", []) + (world.get("extra_facilities") or []):
    if str(b.get("kind", b.get("type", ""))) in ("park", "plaza", "pocket_park", "sports_court", "parking_lot", "bus_stop"):
        continue
    rects.append((b.get("id"), float(b["x"]), float(b["z"]), float(b.get("w", 10)), float(b.get("d", 10))))
    heights[b.get("id")] = float(b.get("h", 8))
# 静态地标（interior_manager.STATIC_BUILDINGS）
for bid, x, z, w, d in [("castle_main", 200, -165, 36, 36), ("museum_main", 210, -110, 28, 40), ("expo_main", 212, -30, 24, 36),
                        ("university_main", 208, 45, 34, 60), ("gallery_main", 212, 115, 24, 34)]:
    rects.append((bid, x, z, w, d))


def inside(x, z):
    for bid, bx, bz, w, d in rects:
        if abs(x - bx) < w / 2 - 0.5 and abs(z - bz) < d / 2 - 0.5:
            return bid
    if abs(z - 222) < 22:
        return "river"
    return None


agents = {p.stem for p in (C / "agents").rglob("*.yaml")}
issues = []
triggers = {}
nch = 0
for f in ["starbay_main.yaml", "starbay_2056.yaml"]:
    data = yaml.safe_load((C / "story" / f).read_text(encoding="utf-8")) or {}
    cast = set((data.get("cast") or {}).keys())
    for ch in data.get("chapters", []):
        nch += 1
        cid = ch.get("id")
        for i, st in enumerate(ch.get("steps", [])):
            t = st.get("type")
            where = f"{f}:{cid}#{i}"
            if t == "objective":
                trig = str(st.get("trigger", ""))
                if trig.startswith("ev:"):
                    if trig in triggers:
                        issues.append(f"{where} 触发器重复 {trig}（首次 {triggers[trig]}）")
                    triggers[trig] = where
                pc = st.get("piece")
                if isinstance(pc, dict):
                    k = pc.get("kind")
                    if not (SP / f"sp_{k}.gd").exists():
                        issues.append(f"{where} 关卡脚本缺失 sp_{k}.gd")
                    pts = []
                    if isinstance(pc.get("at"), list):
                        pts.append(("at", pc["at"]))
                    for r in pc.get("rings", []) or []:
                        pts.append(("ring", r))
                    for s in pc.get("shots", []) or []:
                        if isinstance(s, dict) and isinstance(s.get("at"), list):
                            pts.append(("shot", s["at"]))
                    for p in pc.get("route", []) or pc.get("path", []) or []:
                        if isinstance(p, list):
                            pts.append(("route", p))
                    for tag, p in pts:
                        hit = inside(float(p[0]), float(p[1]))
                        if not hit or tag == "shot":
                            continue
                        # 跑酷光环带高度：在屋顶上（y ≥ 楼高 - 1）是有意设计，只有"高度在楼体内"才算穿模
                        if tag == "ring" and len(p) > 2 and hit in heights and float(p[2]) >= heights[hit] - 1.0:
                            continue
                        issues.append(f"{where} {k}.{tag} {p} 落在 {hit} 内" + (f"（楼高 {heights.get(hit)}）" if hit in heights else ""))
                elif trig.startswith("ev:"):
                    issues.append(f"{where} ev 触发器 {trig} 但没有 piece（无人能触发）")
            elif t == "scene":
                for ln in st.get("lines", []):
                    w = ln.get("who")
                    if w not in ("narrator", "player") and w not in cast and w not in agents:
                        issues.append(f"{where} 未知角色 who={w}")
print(f"章节 {nch}，ev 触发器 {len(triggers)}，问题 {len(issues)}")
for s in issues:
    print(" -", s)
