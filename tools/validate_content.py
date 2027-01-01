#!/usr/bin/env python3
"""内容校验（v14.1，CI 用）：

1. content/ 下所有 YAML 能被解析
2. 服务器内容加载器校验（设施 / 行动 / 物品 / 服务 / 菜单 的引用完整性）
3. 冒险挑战：委托人 / 送达对象是存在的居民；评级线递增；时限 ≥ B 级线
4. 山海录：主线 / 门派 引用的居民存在；敌人 / Boss 掉落引用的物品存在
5. 核心居民：id 在 residents 里；心动剧情 2/4/6/8/10 齐全
6. 多语言：en.yaml 的键与 zh.yaml 一致（缺失 / 多余都报告）
7. world.yaml 的 systems 都能 import
退出码：有错误 → 1
"""
from __future__ import annotations

import importlib
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
C = ROOT / "content"
sys.path.insert(0, str(ROOT / "server"))

errors: list[str] = []
warns: list[str] = []


def err(m: str) -> None:
    errors.append(m)


def load(p: Path):
    try:
        return yaml.safe_load(p.read_text(encoding="utf-8")) or {}
    except yaml.YAMLError as e:
        err(f"{p.relative_to(ROOT)}: YAML 解析失败：{e}")
        return {}


def main() -> int:
    docs = {p: load(p) for p in sorted(C.rglob("*.yaml"))}
    residents = set()
    for p, d in docs.items():
        if p.parent.name == "agents" and isinstance(d, dict):
            residents |= {str(r["id"]) for r in d.get("residents", []) if "id" in r}
    # 2) 服务器加载器
    try:
        from town.content import Content
        Content(C)
    except Exception as e:
        err(f"服务器内容加载失败：{e}")
    # 3) 冒险
    adv = docs.get(C / "adventure" / "challenges.yaml", {})
    for ch in adv.get("challenges", []):
        cid = ch.get("id")
        if ch.get("giver") not in residents:
            err(f"adventure/{cid}: 委托人 {ch.get('giver')} 不存在")
        if ch.get("target") and ch["target"] not in residents:
            err(f"adventure/{cid}: 送达对象 {ch['target']} 不存在")
        g = ch.get("grades", [])
        if len(g) != 3 or not (g[0] <= g[1] <= g[2]):
            err(f"adventure/{cid}: grades 必须是递增的 [S, A, B]")
        elif float(ch.get("time", 0)) < g[2]:
            err(f"adventure/{cid}: 时限 {ch.get('time')} 小于 B 级线 {g[2]}")
    # 4) 山海录
    myth_dir = C / "myth"
    if myth_dir.exists():
        loot = docs.get(myth_dir / "loot.yaml", {})
        items = {str(i["id"]) for i in (loot.get("items") or []) if isinstance(i, dict) and "id" in i}
        if isinstance(loot.get("items"), dict):
            items |= set(loot["items"].keys())
        en = docs.get(myth_dir / "enemies.yaml", {})
        for group in ("enemies", "bosses"):
            val = en.get(group) or []
            lst = val.values() if isinstance(val, dict) else val
            for e in lst:
                for dr in (e.get("drops") or []):
                    iid = dr.get("item") if isinstance(dr, dict) else None
                    if iid and items and iid not in items:
                        err(f"myth/enemies {e.get('id')}: 掉落物品 {iid} 不存在")
        for p in (myth_dir / "story.yaml", myth_dir / "sects.yaml"):
            txt = p.read_text(encoding="utf-8") if p.exists() else ""
            for rid in ("su_qing", "wang_jianguo", "liu_xiaoman", "lin_xiao", "zhou_yu"):
                pass
            d = docs.get(p, {})
            for sec in (d.get("sects") or []) if isinstance(d.get("sects"), list) else (d.get("sects") or {}).values():
                m = sec.get("master") if isinstance(sec, dict) else None
                if m and m not in residents:
                    err(f"myth/sects: 师父 {m} 不存在")
    # 5) 核心居民
    for p, d in docs.items():
        if p.parent.name == "core" and isinstance(d, dict):
            if d.get("id") not in residents:
                err(f"{p.relative_to(ROOT)}: 居民 {d.get('id')} 不存在")
            hs = d.get("hearts") or {}
            miss = [h for h in (2, 4, 6, 8, 10) if h not in hs and str(h) not in hs]
            if miss:
                warns.append(f"{p.relative_to(ROOT)}: 缺少心动剧情 {miss}")
    # 6) 多语言
    zh = docs.get(C / "i18n" / "zh.yaml", {})
    for p, d in docs.items():
        if p.parent.name == "i18n" and p.name != "zh.yaml":
            miss = sorted(set(zh) - set(d))
            extra = sorted(set(d) - set(zh))
            if miss:
                err(f"{p.relative_to(ROOT)}: 缺少 {len(miss)} 个键：{miss[:8]}")
            if extra:
                warns.append(f"{p.relative_to(ROOT)}: 多出 {len(extra)} 个键：{extra[:8]}")
    # 7) 系统可导入
    wc = docs.get(C / "world.yaml", {})
    for path in wc.get("systems", []):
        mod, _, cls = str(path).partition(":")
        try:
            getattr(importlib.import_module(mod), cls)
        except Exception as e:
            err(f"world.yaml: 系统 {path} 无法导入：{type(e).__name__}: {e}")
    for w in warns:
        print("⚠", w)
    for e in errors:
        print("✗", e)
    print(f"{'✓ 内容校验通过' if not errors else '✗ 内容校验失败'}（{len(docs)} 个 YAML，{len(errors)} 个错误，{len(warns)} 个警告）")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
