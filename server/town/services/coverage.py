"""服务覆盖。

DefaultCoverage：按直线距离找最近的同类设施；覆盖率 = 服务半径内居民占比（半径来自设施类型的 service_radius）。
以后替换为按路网可达时间计算的实现。
"""
from __future__ import annotations

from ..engine.util import dist


class DefaultCoverage:
    def __init__(self, sim):
        self.sim = sim

    def providers(self, service: str) -> list:
        w = self.sim.world
        ft = self.sim.content.facility_types
        out = []
        for b in w.buildings.values():
            if b.status != "open":
                continue
            spec = ft.get(b.kind, {})
            if service in spec.get("services", []) or b.kind == service:
                out.append(b)
        return out

    def best_provider(self, agent, service: str) -> str | None:
        ps = self.providers(service)
        if not ps:
            return None
        return min(ps, key=lambda b: dist(agent.pos, (b.x, b.z))).id

    def coverage(self, service: str) -> float:
        w = self.sim.world
        ps = self.providers(service)
        people = w.living()
        if not people:
            return 0.0
        if not ps:
            return 0.0
        ft = self.sim.content.facility_types
        n = 0
        for a in people:
            home = w.buildings.get(a.home)
            p = (home.x, home.z) if home else a.pos
            for b in ps:
                r = float(ft.get(b.kind, {}).get("service_radius", 220))
                if dist(p, (b.x, b.z)) <= r:
                    n += 1
                    break
        return round(n / len(people), 3)
