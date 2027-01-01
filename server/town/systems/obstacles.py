"""v82 客户端独有建筑障碍（R3 穿墙修复 A 段）。

服务器寻路（RoadNav 道路图）不知道只有客户端才有的建筑体量：静态地标
（城堡 / 博物馆 / 展览馆 / 大学 / 美术馆）、v81 CBD 塔楼、v82 海堤。居民路径会
从这些建筑里穿过。本系统在启动 / 读档时把 `content/city/obstacles_v82.yaml`
的矩形写入 `world.map["obstacles"]`，并交给 `world.nav` 用于重建可走路段。

设计 §3.2 假设"网格 + invalidate 重建"，现有代码是道路图：适配为
`RoadNav.obstacles` 属性 + `invalidate()` 依据障碍表重算边（见 engine/world.py）。
"""
from __future__ import annotations

import logging

import yaml

from ..core.system import System

log = logging.getLogger("town.obstacles")


class ObstaclesSystem(System):
    # v82：order 原为 5 与 metro 同序，并列按 id 字母序会把本系统插到 metro 前，
    #   而 _apply 依赖 metro 建好的道路图；改 6 保证 metro 最先（见 test_game.test_content_loaded）
    id, order, version = "obstacles", 6, 1

    def __init__(self, sim):
        super().__init__(sim)
        p = sim.content.dir / "city" / "obstacles_v82.yaml"
        cfg: dict = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        # 归一化为 rect 列表 [x0, z0, x1, z1]（float），供 RoadNav 采样判定
        self.rects: list[list[float]] = []
        for o in (cfg.get("obstacles") or []):
            r = o.get("rect")
            if r and len(r) == 4:
                self.rects.append([float(v) for v in r])

    # ------------------------------------------------------------ 应用 ----
    def _apply(self) -> None:
        w = self.world
        if not w.map:
            return
        w.map["obstacles"] = self.rects          # v82：存档 / 其它系统可读取的障碍表
        nav = w.nav
        if nav is not None:
            nav.obstacles = self.rects           # v82：交给寻路，重算被建筑横穿的路段
            nav.invalidate()
            log.info("v82 障碍已载入：寻路避让 %d 个建筑矩形", len(self.rects))

    def setup(self):
        self._apply()

    def on_load(self):
        self._apply()
