"""车辆（G2）：车辆资产、购买、停车登记、停车费、油电费、违章罚单。

车辆数据存在系统私有存档段：cars = {car_id: {id, owner, model, color, parked_at, pos, heading, fuel}}
AI 居民通过出行服务（services/mobility.py）决定是否开车；主人公的驾驶在客户端完成，这里只结算节点。
"""
from __future__ import annotations

from ..core.system import System
from ..engine.util import dist

FUEL_PRICE = 1.2       # 每公里 × 车型油耗系数
SPEEDING_FINE = 80
RED_LIGHT_FINE = 120
ILLEGAL_PARK_FINE = 60


class VehicleSystem(System):
    id, order, version = "vehicle", 80, 1

    def __init__(self, sim):
        super().__init__(sim)
        self.cars: dict[str, dict] = {}

    # ------------------------------------------------------------ 存档 ----
    def save(self):
        return {"cars": self.cars}

    def load(self, data, version):
        self.cars = dict(data.get("cars", {}))

    def setup(self):
        # 预设：郑海和林晓有车，孙警官有一辆警车
        for aid, model, color in (("zheng_hai", "suv", "#2b2b2b"), ("lin_xiao", "compact", "#3a6ed9"),
                                  ("sun_jingguan", "compact", "#f2f2f2"), ("zhou_yu", "ev_mini", "#8ed1c6")):
            a = self.world.agents.get(aid)
            if a:
                self.give_car(a, model, color, free=True)

    # ------------------------------------------------------------ 查询 ----
    def car_of(self, aid: str) -> dict | None:
        for c in self.cars.values():
            if c["owner"] == aid:
                return c
        return None

    def parking_lots(self) -> list:
        return [b for b in self.world.buildings.values() if b.kind == "parking_lot" and b.status == "open"]

    def nearest_parking(self, x: float, z: float) -> str | None:
        lots = self.parking_lots()
        if not lots:
            return None
        lot = min(lots, key=lambda b: dist((x, z), (b.x, b.z)))
        return lot.id if dist((x, z), (lot.x, lot.z)) < 180 else None

    def parking_price(self, lot: str | None) -> float:
        if not lot:
            return 0.0
        fee = self.sim.content.ftype("parking_lot").get("parking_fee", 5)
        return float(self.world.buildings[lot].ext.get("fee", fee))

    def fuel_cost(self, meters: float, model: str = "compact") -> float:
        spec = self.sim.content.vehicles.get(model, {})
        disc = 1 - self.world.meta.get("fuel_discount", 0.0)
        return round(meters / 1000 * float(spec.get("fuel_per_km", 1.0)) * FUEL_PRICE * disc * 10, 1)

    def occupancy(self, lot: str) -> int:
        return sum(1 for c in self.cars.values() if c.get("parked_at") == lot)

    # ------------------------------------------------------------ 操作 ----
    def give_car(self, agent, model: str, color: str | None = None, free: bool = False) -> dict | None:
        spec = self.sim.content.vehicles.get(model)
        if spec is None:
            return None
        if not free:
            price = float(spec["price"])
            eco = self.sim.economy
            if agent.money < price:
                eco.withdraw(agent, price - agent.money)
            if not eco.transfer(f"agent:{agent.id}", "ext", price, f"购买{spec['name']}"):
                return None
        cid = self.world.ids.next("car")
        home = self.world.buildings.get(agent.home)
        car = {"id": cid, "owner": agent.id, "model": model, "color": color or spec["colors"][0],
               "parked_at": agent.home, "pos": [home.door[0] + 3, home.door[1] + 3] if home else list(agent.pos),
               "heading": 0.0, "fuel": 100.0}
        self.cars[cid] = car
        if not free:
            self.world.bus.emit("vehicle.bought", f"{agent.name}买了一辆{spec['name']}", [agent.id], 5)
            agent.memory.add(self.world.t, f"我买了一辆{spec['name']}！", 7, "event")
        self.world.bus.send({"type": "vehicle", "car": car})
        return car

    def park(self, agent, lot: str | None, pos=None, heading: float = 0.0) -> dict:
        """停车结算。lot 为停车设施 id；None 表示路边。返回 {ok, fee, fine}"""
        w = self.world
        car = self.car_of(agent.id)
        if car is None:
            return {"ok": False, "error": "你没有车"}
        res = {"ok": True, "fee": 0.0, "fine": 0.0}
        if lot and lot in w.buildings and w.buildings[lot].kind == "parking_lot":
            cap = w.buildings[lot].capacity
            if self.occupancy(lot) >= cap:
                return {"ok": False, "error": "车位已满"}
            fee = self.parking_price(lot)
            if fee > 0 and self.sim.economy.transfer(f"agent:{agent.id}", "gov", fee, "停车费"):
                res["fee"] = fee
            car["parked_at"] = lot
        elif lot and lot == agent.home:
            car["parked_at"] = lot
        else:
            car["parked_at"] = None
            # 路边停车：附近 60 米内没有停车场才算合法，否则有概率被贴罚单
            near = self.nearest_parking(*(pos or agent.pos))
            if near and dist(pos or agent.pos, (w.buildings[near].x, w.buildings[near].z)) < 60 and w.rng.random() < 0.35:
                res["fine"] = self.fine(agent, ILLEGAL_PARK_FINE, "违章停车")
        if pos:
            car["pos"] = [round(float(pos[0]), 2), round(float(pos[1]), 2)]
            car["heading"] = float(heading)
        w.bus.send({"type": "vehicle", "car": car})
        return res

    def drive_cost(self, agent, meters: float) -> float:
        car = self.car_of(agent.id)
        if car is None or meters <= 0:
            return 0.0
        cost = self.fuel_cost(meters, car["model"])
        car["fuel"] = max(0.0, car["fuel"] - meters / 1000 * 2.5)
        if cost > 0:
            self.sim.economy.transfer(f"agent:{agent.id}", "ext", cost, "油电费", allow_negative=False)
        return cost

    def refuel(self, agent) -> float:
        car = self.car_of(agent.id)
        if car is None:
            return 0.0
        need = 100.0 - car["fuel"]
        cost = round(need * 0.6 * (1 - self.world.meta.get("fuel_discount", 0.0)), 1)
        if cost > 0 and self.sim.economy.transfer(f"agent:{agent.id}", "ext", cost, "加油"):
            car["fuel"] = 100.0
            return cost
        return 0.0

    def fine(self, agent, amount: float, reason: str) -> float:
        w = self.world
        amount = min(amount, max(0.0, agent.money))
        if amount <= 0:
            return 0.0
        self.sim.economy.transfer(f"agent:{agent.id}", "gov", amount, f"罚款：{reason}")
        agent.memory.add(w.t, f"因为{reason}被罚了 {amount:.0f} 镇币。", 5, "event")
        w.bus.emit("traffic.fine", f"{agent.name}因{reason}被罚款 {amount:.0f} 镇币", [agent.id], 4, reason=reason)
        # 目击的人会议论
        self.sim.media.create_info(f"{agent.name}{reason}被罚了", None, [agent.id], -0.3, True,
                                   seed_holders=[a.id for a in w.living() if a.id != agent.id and dist(a.pos, agent.pos) < 40][:3])
        w.bus.send({"type": "notification", "kind": "fine", "text": f"罚单：{reason}，罚款 {amount:.0f} 镇币", "target": agent.id})
        return amount

    def report_violation(self, agent, kind: str) -> float:
        """客户端上报的违章（闯红灯 / 超速）：附近有警察或巡逻时才会被罚。"""
        w = self.world
        cops = [a for a in w.living() if (w.jobs.get(a.job) and w.buildings.get(w.jobs[a.job].building)
                                          and w.buildings[w.jobs[a.job].building].kind == "police")]
        seen = any(dist(c.pos, agent.pos) < 90 for c in cops) or w.rng.random() < 0.08
        if not seen:
            return 0.0
        return self.fine(agent, RED_LIGHT_FINE if kind == "red_light" else SPEEDING_FINE,
                         "闯红灯" if kind == "red_light" else "超速")

    def view(self, name, args):
        if name == "cars":
            return {"cars": list(self.cars.values()), "models": self.sim.content.vehicles}
        return None
