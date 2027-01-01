"""服务接口（v2.0 F5）：出行 / 市政 / 服务覆盖。

每个接口一个最简实现；通过 content/world.yaml 的 services 段可以换成别的实现：
    services:
      mobility: town.services.mobility:DefaultMobility
"""
from __future__ import annotations

from ..core.system import load_class

DEFAULTS = {
    "mobility": "town.services.mobility:DefaultMobility",
    "utilities": "town.services.utilities:DefaultUtilities",
    "coverage": "town.services.coverage:DefaultCoverage",
}


def build_services(sim, overrides: dict | None = None) -> dict:
    spec = dict(DEFAULTS)
    spec.update(overrides or {})
    return {name: load_class(path)(sim) for name, path in spec.items()}
