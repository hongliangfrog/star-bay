"""系统注册表（v2.0 F1）。

所有社会系统继承 System，由 Simulation 按 order 统一调度。
新增系统：写一个类 → 在 content/world.yaml 的 systems 列表里加一行（或在 REGISTRY 注册）。
"""
from __future__ import annotations

import importlib
import logging

log = logging.getLogger("town.system")


class System:
    id: str = ""                 # 唯一标识，也是存档段名
    version: int = 1             # 存档段版本
    order: int = 100             # 调度顺序（小的先执行）
    requires: tuple = ()         # 依赖的系统 id
    events: tuple = ()           # 订阅的事件类型（空 = 不订阅）

    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    # 生命周期 ----------------------------------------------------------
    def setup(self) -> None:
        """新世界初始化。"""

    def on_load(self) -> None:
        """读档后调用。"""

    def on_hour(self) -> None:
        pass

    def on_day(self) -> None:
        pass

    def on_event(self, ev) -> None:
        pass

    # 存档 --------------------------------------------------------------
    def save(self) -> dict:
        return {}

    def load(self, data: dict, version: int) -> None:
        pass

    # 视图（客户端 get_view）------------------------------------------------
    def view(self, name: str, args: dict) -> dict | None:
        return None

    # 客户端指令（返回 None 表示不处理）---------------------------------------
    def command(self, client, msg: dict) -> dict | None:
        return None


def load_class(path: str):
    """'town.systems.city:CityDemand' → 类对象。"""
    mod, _, cls = path.partition(":")
    return getattr(importlib.import_module(mod), cls)


class Registry:
    def __init__(self):
        self.items: list[System] = []
        self.by_id: dict[str, System] = {}

    def add(self, sys: System) -> System:
        if sys.id in self.by_id:
            raise ValueError(f"系统重复注册：{sys.id}")
        self.items.append(sys)
        self.by_id[sys.id] = sys
        self.items.sort(key=lambda s: s.order)
        return sys

    def get(self, sid: str) -> System | None:
        return self.by_id.get(sid)

    def check(self) -> None:
        for s in self.items:
            missing = [r for r in s.requires if r not in self.by_id]
            if missing:
                raise RuntimeError(f"系统 {s.id} 缺少依赖：{', '.join(missing)}")

    def __iter__(self):
        return iter(list(self.items))

    def call(self, method: str, *args) -> None:
        for s in list(self.items):
            try:
                getattr(s, method)(*args)
            except Exception as e:
                log.exception("系统 %s.%s 出错（已跳过）", s.id, method)
                try:
                    from ..ops.telemetry import TELEMETRY
                    TELEMETRY.error(e, where=f"{s.id}.{method}")
                except Exception:
                    pass
