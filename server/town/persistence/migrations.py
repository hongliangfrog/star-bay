"""存档迁移（v2.0 F6）。

存档顶层 format 表示整体格式版本；读档时从旧版本依次迁移到 CURRENT。
新增迁移：写一个 _vN_to_vN+1(data) 函数并加入 STEPS。迁移前 SaveManager 会自动备份。
"""
from __future__ import annotations

import logging

log = logging.getLogger("town.migrate")

CURRENT = 2


def _v1_to_v2(d: dict) -> dict:
    """v1（首版 JSON）→ v2：增加 sections（系统私有存档段）、建筑 district/ext、居民 ext/出行字段。"""
    d.setdefault("sections", {})
    for b in d.get("buildings", []):
        b.setdefault("district", None)
        b.setdefault("ext", {})
    for a in d.get("agents", []):
        a.setdefault("ext", {})
        a.setdefault("travel_mode", "walk")
        a.setdefault("path_speed", 5.0)
    meta = d.setdefault("meta", {})
    meta.setdefault("districts", [{"id": "starbay", "name": "星湾镇", "rect": [-200, -200, 200, 200], "day": 0}])
    return d


STEPS = {1: _v1_to_v2}


def migrate(d: dict) -> dict:
    v = int(d.get("format", d.get("version", 1)))
    while v < CURRENT:
        step = STEPS.get(v)
        if step is None:
            raise ValueError(f"缺少从存档格式 v{v} 的迁移")
        log.info("迁移存档：v%d → v%d", v, v + 1)
        d = step(d)
        v += 1
    d["format"] = CURRENT
    return d
