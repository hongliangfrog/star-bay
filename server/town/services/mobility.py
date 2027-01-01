"""出行服务。

DefaultMobility：AI 居民步行；有车的居民在距离较远时开车（按直线路径近似，停到目的地附近的停车场）。
以后可以替换为带拥堵、公交、找车位时间的实现，调用方不变。
"""
from __future__ import annotations

from dataclasses import dataclass, field

from ..engine.util import dist
from ..engine.world import WALK_SPEED, path_length

DRIVE_SPEED = WALK_SPEED * 4.5     # 米 / 游戏分钟
DRIVE_MIN_DIST = 140.0             # 超过这个直线距离才考虑开车


@dataclass
class Trip:
    mode: str                       # walk / drive
    path: list
    minutes: float
    cost: float = 0.0
    parking: str | None = None      # 停车设施 id
    speed: float = WALK_SPEED
    extra: dict = field(default_factory=dict)


class DefaultMobility:
    def __init__(self, sim):
        self.sim = sim

    def plan_trip(self, agent, dest: str) -> Trip:
        w = self.sim.world
        path = w.route(agent.place, agent.pos, dest)
        length = path_length(path)
        veh_sys = self.sim.systems.get("vehicle")
        car = veh_sys.car_of(agent.id) if veh_sys else None
        b = w.buildings[dest]
        if car and not agent.is_player and dist(agent.pos, (b.x, b.z)) > DRIVE_MIN_DIST \
                and w.weather.get("kind") != "snow" and car.get("parked_at") in (agent.place, agent.home):
            lot = veh_sys.nearest_parking(b.x, b.z)
            cost = veh_sys.parking_price(lot) + veh_sys.fuel_cost(length)
            if agent.money >= cost:
                return Trip("drive", path, length / DRIVE_SPEED, cost, lot, DRIVE_SPEED)
        return Trip("walk", path, length / WALK_SPEED)
