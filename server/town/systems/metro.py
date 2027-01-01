"""都市版图（v7）：按 content/city/metro.yaml 扩展地图——延长 / 新增道路、地图尺寸、新片区、建筑、地块。

- 道路与地图尺寸存在 town.yaml 之外，每次启动（新世界与读档）都重新叠加到 world.map；
- 建筑、地块、片区只在第一次应用（world.meta["metro_applied"] 记录版本），旧存档读档时自动补齐；
- 建筑的 ext 字段（units / cit_jobs / cit_rent）供市民系统使用。
"""
from __future__ import annotations

import logging

import yaml

from ..core.system import System
from ..engine.world import RoadNav

log = logging.getLogger("town.metro")

VERSION = 1


class MetroSystem(System):
    id, order, version = "metro", 5, 1

    def __init__(self, sim):
        super().__init__(sim)
        p = sim.content.dir / "city" / "metro.yaml"
        self.cfg: dict = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        self._patch_map()

    # ------------------------------------------------------------ 道路 / 尺寸 ----
    def _patch_map(self) -> None:
        w = self.world
        m = w.map
        if not self.cfg or not m:
            return
        m["size"] = max(float(m.get("size", 400)), float(self.cfg.get("map_size", 400)))
        roads = m.setdefault("roads", {"vertical": [], "horizontal": []})
        if m.get("_metro_patched"):
            return
        ext = self.cfg.get("roads_extend", {})
        for axis, key in (("vertical", "x"), ("horizontal", "z")):
            for r in roads.get(axis, []):
                span = ext.get(axis, {}).get(str(int(r[key])) if float(r[key]).is_integer() else str(r[key]))
                if span:
                    r["span"] = [min(r.get("span", [-160, 160])[0], span[0]), max(r.get("span", [-160, 160])[1], span[1])]
            for r in self.cfg.get("roads_add", {}).get(axis, []):
                if not any(abs(float(x[key]) - float(r[key])) < 0.01 for x in roads[axis]):
                    roads[axis].append(dict(r))
        m["_metro_patched"] = True
        w.nav = RoadNav(w.all_roads())

    # ------------------------------------------------------------ 建筑 / 地块 ----
    def _apply(self) -> None:
        w = self.world
        if w.meta.get("metro_applied", 0) >= VERSION or not self.cfg:
            return
        c = self.sim.content
        known = {d["id"] for d in w.meta.get("districts", [])}
        for d in self.cfg.get("districts", []):
            if d["id"] not in known:
                w.meta.setdefault("districts", []).append({**d, "day": w.day()})
        n = 0
        for spec in self.cfg.get("buildings", []):
            if spec["id"] in w.buildings:
                continue
            b = w.add_facility({k: v for k, v in spec.items() if k != "ext"}, c)
            b.ext.update(spec.get("ext") or {})
            n += 1
        # 老城已有公寓也给市民留出房源
        for b in w.buildings.values():
            if b.kind == "apartment" and "units" not in b.ext:
                b.ext["units"] = 40
                b.ext["cit_rent"] = 7
        for p in self.cfg.get("plots", []):
            if p["id"] not in w.plots:
                w.plots[p["id"]] = {**p, "used_by": None}
        for b in w.buildings.values():
            b.district = w.district_of(b.x, b.z)
        w.meta["metro_applied"] = VERSION
        w.nav.invalidate()
        log.info("都市版图已应用：新增建筑 %d 座，地图尺寸 %.0f", n, w.map.get("size", 400))
        w.bus.send({"type": "map_update", "map": self.sim.map_data()})

    def setup(self):
        self._apply()

    def on_load(self):
        self._apply()
