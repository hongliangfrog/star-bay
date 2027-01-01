"""交通（v4）：公交（线路 / 站点 / 班次 / 刷卡）、出租车（叫车 / 计价 / 司机聊天）、共享单车、个人自行车与电动车。

- 公交线路由 content/transit/lines.yaml 定义，站点引用设施 id，站点坐标 = 该设施门口外侧的人行道。
  车辆位置按"发车时刻 + 线路长度 / 速度"确定性推算，客户端可以自行复现，不需要逐帧同步。
- 出租车：玩家叫车 → 派单（优先选有车且空闲的真实居民当司机，否则值班司机）→ 客户端表现接驾与行驶 → 到达结算车费。
- 共享单车 / 个人两轮车：只做计费、购买和速度校验，骑行在客户端完成。
"""
from __future__ import annotations

import math

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp, dist

DRIVER_NAMES = ["王师傅", "李师傅", "张师傅", "赵师傅", "陈师傅", "刘师傅"]


class TransitSystem(System):
    id, order, version = "transit", 97, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.ride: dict | None = None        # 当前乘车：{mode, line?, from, fare, t0, driver?}
        self.rental: dict | None = None      # 共享单车租赁：{t0, kind}
        self.owned: dict = {}                # 玩家拥有的两轮车：{"bike": {...}, "ebike": {...}}
        self._lines: list | None = None

    # ------------------------------------------------------------ 存档 ----
    def save(self):
        return {"owned": self.owned, "rental": self.rental}

    def load(self, data, version):
        self.owned = dict(data.get("owned", {}))
        self.rental = data.get("rental")

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    @property
    def cfg(self) -> dict:
        return self.sim.content.transit or {}

    # ------------------------------------------------------------ 公交线路 ----
    def _stop_pos(self, b) -> list[float]:
        dirs = {"N": (0, -1), "S": (0, 1), "E": (1, 0), "W": (-1, 0)}
        dx, dz = dirs.get(getattr(b, "facing", "S"), (0, 1))
        return [round(b.door[0] + dx * 4.0, 2), round(b.door[1] + dz * 4.0, 2)]

    def lines(self) -> list[dict]:
        if self._lines is not None:
            return self._lines
        w = self.world
        bus = self.cfg.get("bus", {})
        out = []
        for ln in bus.get("lines", []):
            stops = []
            for sid in ln.get("stops", []):
                b = w.buildings.get(sid)
                if b is None or b.status == "construction":
                    continue
                stops.append({"id": sid, "name": b.name, "pos": self._stop_pos(b)})
            if len(stops) < 2:
                continue
            path = self._route([s["pos"] for s in stops], bool(ln.get("loop")))
            length = sum(dist(path[i], path[i + 1]) for i in range(len(path) - 1))
            # 每个站点在路径上的里程
            acc, j, marks = 0.0, 0, []
            for s in stops:
                best, bi = 1e9, 0
                a2 = 0.0
                for i in range(len(path) - 1):
                    d0 = dist(path[i], s["pos"])
                    if d0 < best:
                        best, bi, acc = d0, i, a2
                    a2 += dist(path[i], path[i + 1])
                marks.append(round(acc, 1))
            for s, m in zip(stops, marks):
                s["s"] = m
            out.append({"id": str(ln["id"]), "name": ln.get("name", ""), "color": ln.get("color", "#e0574f"),
                        "loop": bool(ln.get("loop")), "stops": stops, "path": path, "length": round(length, 1)})
        self._lines = out
        return out

    def _route(self, pts: list, loop: bool) -> list:
        """把站点用曼哈顿折线连起来（沿道路方向），闭环线回到起点。"""
        seq = pts + ([pts[0]] if loop else [])
        path = [list(seq[0])]
        for p in seq[1:]:
            last = path[-1]
            if abs(p[0] - last[0]) > 1 and abs(p[1] - last[1]) > 1:
                path.append([p[0], last[1]])
            path.append(list(p))
        return path

    def schedule(self) -> dict:
        bus = self.cfg.get("bus", {})
        return {"lines": self.lines(), "speed": float(bus.get("speed", 9.0)), "dwell": float(bus.get("dwell", 6)),
                "headway": float(bus.get("headway_min", 12)), "hours": bus.get("service_hours", [6, 23]),
                "fare": float(bus.get("fare", 2)), "t": self.world.t, "taxi": self.cfg.get("taxi", {}),
                "bike_share": self.cfg.get("bike_share", {}), "personal": self.cfg.get("personal", {}),
                "owned": self.owned, "rental": self.rental, "ride": self.ride}

    def next_bus(self, line_id: str, stop_id: str) -> float | None:
        """下一班车到站还有多少游戏分钟（客户端显示倒计时）。"""
        ln = next((x for x in self.lines() if x["id"] == line_id), None)
        if ln is None:
            return None
        st = next((s for s in ln["stops"] if s["id"] == stop_id), None)
        if st is None:
            return None
        bus = self.cfg.get("bus", {})
        headway = float(bus.get("headway_min", 12))
        # ×1 速度下 1 真实秒 = 1 游戏分钟：到站耗时（游戏分钟）= 里程 / 车速 + 前面各站的停靠
        idx = ln["stops"].index(st)
        travel = st["s"] / max(1.0, float(bus.get("speed", 9.0))) + idx * float(bus.get("dwell", 6))
        phase = (self.world.t - travel) % headway
        return round(headway - phase, 1)

    # ------------------------------------------------------------ 公交 ----
    def board(self, msg: dict) -> dict:
        a = self.player
        if a is None:
            return {"ok": False, "error": "还没有角色"}
        ln = next((x for x in self.lines() if x["id"] == str(msg.get("line", ""))), None)
        if ln is None:
            return {"ok": False, "error": "没有这条线路"}
        h = clock.hour(self.world.t)
        hrs = self.cfg.get("bus", {}).get("service_hours", [6, 23])
        if not (hrs[0] <= h < hrs[1]):
            return {"ok": False, "error": f"公交已经停运（运营 {hrs[0]}:00-{hrs[1]}:00），可以打车"}
        st = min(ln["stops"], key=lambda s: dist(s["pos"], a.pos))
        if dist(st["pos"], a.pos) > 25:
            return {"ok": False, "error": "要在公交站台上车"}
        fare = float(self.cfg.get("bus", {}).get("fare", 2))
        inv = self.sim.systems.get("inventory")
        paid = inv.card_pay(a, fare, "gov", "公交车费") if inv else self.sim.economy.transfer(f"agent:{a.id}", "gov", fare, "公交车费")
        if not paid:
            return {"ok": False, "error": "钱不够坐车"}
        self.ride = {"mode": "bus", "line": ln["id"], "from": st["id"], "fare": fare, "t0": self.world.t}
        a.ext.setdefault("player", {})["mode"] = "bus"
        # 车上的其他乘客：附近等车的居民
        riders = [o.id for o in self.world.living() if not o.is_player and dist(o.pos, st["pos"]) < 30 and not o.convo][:4]
        self.sim.player_sys.log(f"在{st['name']}坐上了{ln['name']}")
        self.sim.track("ride:bus")
        bal = round(float(a.ext.get("card_balance", 0)), 1)
        return {"ok": True, "text": f"🚌 嘀——交通卡扣费 {fare:.0f} 元，余额 {bal:.0f}", "line": ln, "from": st, "riders": riders}

    def alight(self, msg: dict) -> dict:
        a = self.player
        if a is None or self.ride is None:
            return {"ok": False, "error": "你不在车上"}
        r = self.ride
        self.ride = None
        try:
            x, z = float(msg["pos"][0]), float(msg["pos"][1])
            a.pos = [round(x, 2), round(z, 2)]
        except (KeyError, TypeError, ValueError, IndexError):
            pass
        a.ext.setdefault("player", {})["mode"] = "walk"
        a.place = self.sim.player_sys._place_at(*a.pos)
        a.touch()
        self.sim.player_sys.last_pos_real = 0.0
        if r["mode"] == "taxi":
            return self._taxi_pay(a, r, msg)
        return {"ok": True, "text": "到站了，下车。"}

    # ------------------------------------------------------------ 出租车 ----
    def taxi_call(self, msg: dict) -> dict:
        a = self.player
        w = self.world
        if a is None:
            return {"ok": False, "error": "还没有角色"}
        dest = str(msg.get("to", ""))
        b = w.buildings.get(dest)
        if b is None:
            return {"ok": False, "error": "目的地不存在"}
        tx = self.cfg.get("taxi", {})
        km = (abs(b.door[0] - a.pos[0]) + abs(b.door[1] - a.pos[1])) / 1000 * 10    # 小镇尺度 ×10
        fare = round(float(tx.get("flag_fall", 8)) + km * float(tx.get("per_km", 2.4)), 1)
        if a.money + a.deposit < fare:
            return {"ok": False, "error": f"车费大约 {fare:.0f}，钱不够"}
        # 司机：有车、空闲的真实居民，或值班司机
        vs = self.sim.systems.get("vehicle")
        cands = []
        if vs:
            for c in vs.cars.values():
                o = w.agents.get(c["owner"])
                if o and not o.is_player and o.alive and not o.convo and (o.action or {}).get("type") not in ("sleep", "work"):
                    cands.append(o)
        driver = w.rng.choice(cands) if cands and w.rng.random() < 0.5 else None
        dinfo = ({"id": driver.id, "name": driver.name, "virtual": False, "car": vs.car_of(driver.id)} if driver else
                 {"id": f"taxi:{w.rng.randint(100, 999)}", "name": w.rng.choice(DRIVER_NAMES), "virtual": True, "car": None})
        self.ride = {"mode": "taxi", "to": dest, "fare": fare, "t0": w.t, "driver": dinfo, "from_pos": list(a.pos)}
        return {"ok": True, "text": f"🚕 {dinfo['name']}接单了，预计车费 {fare:.0f} 镇币", "driver": dinfo, "fare": fare,
                "to": {"id": b.id, "name": b.name, "pos": list(b.door)}, "wait": float(tx.get("wait_min", 3))}

    def taxi_board(self) -> dict:
        a = self.player
        if a is None or not self.ride or self.ride.get("mode") != "taxi":
            return {"ok": False, "error": "没有叫车"}
        a.ext.setdefault("player", {})["mode"] = "taxi"
        return {"ok": True}

    def _taxi_pay(self, a, r: dict, msg: dict) -> dict:
        w = self.world
        fare = float(r["fare"])
        d = r.get("driver") or {}
        drv = w.agents.get(d.get("id", "")) if not d.get("virtual") else None
        eco = self.sim.economy
        if a.money < fare:
            eco.withdraw(a, fare - a.money + 1)
        dst = f"agent:{drv.id}" if drv else "ext"
        ok = eco.transfer(f"agent:{a.id}", dst, fare, "出租车费")
        if drv:
            drv.memory.add(w.t, f"开车送{a.name}去了{w.buildings[r['to']].name}。", 3, "event", [a.id])
            drv.r(a.id).familiarity = clamp(drv.r(a.id).familiarity + 4, 0, 100)
        self.sim.player_sys.log(f"打车去{w.buildings[r['to']].name}，{fare:.0f} 镇币")
        self.sim.track("ride:taxi")
        return {"ok": True, "text": f"到了，车费 {fare:.0f} 镇币" if ok else "到了（车费没付成）"}

    def taxi_cancel(self) -> dict:
        if self.ride and self.ride.get("mode") == "taxi":
            self.ride = None
        return {"ok": True}

    def taxi_talk(self, text: str) -> dict:
        """和出租车司机聊天（大模型）。"""
        a = self.player
        r = self.ride
        if a is None or not r or r.get("mode") != "taxi":
            return {"ok": False, "error": "不在车上"}
        w = self.world
        d = r["driver"]
        director = self.sim.director
        drv = w.agents.get(d["id"]) if not d.get("virtual") else None
        role = f"你正在开车送乘客去{w.buildings[r['to']].name}，是顺路拉活的司机。"
        sp = director.from_agent(drv, a, text, role) if drv else \
            director.virtual(d["id"], d["name"], "出租车司机", "星湾出租", "爽朗健谈，对小镇大街小巷了如指掌，爱聊八卦和路况")
        sp["role"] = role
        if director.enabled():
            director.start(sp, a, text, intent="乘客在车上和你搭话", channel="taxi")
        else:
            w.bus.send({"type": "talk_stream", "sid": "mock", "channel": "taxi", "speaker": d["id"], "name": d["name"],
                        "text": w.rng.choice(["这个点路上还好，不堵。", "您是去办事还是去玩啊？", "星湾这两年变化可大了！"]), "done": True})
        return {"ok": True}

    # ------------------------------------------------------------ 两轮车 ----
    def bike_rent(self, msg: dict) -> dict:
        a = self.player
        if a is None:
            return {"ok": False}
        if self.rental:
            return {"ok": False, "error": "你已经租了一辆"}
        bs = self.cfg.get("bike_share", {})
        fee = float(bs.get("unlock", 1.5))
        inv = self.sim.systems.get("inventory")
        if not (inv.card_pay(a, fee, "gov", "共享单车") if inv else self.sim.economy.transfer(f"agent:{a.id}", "gov", fee, "共享单车")):
            return {"ok": False, "error": "余额不足"}
        self.rental = {"t0": self.world.t, "kind": "bike"}
        self.sim.track("ride:bike")
        return {"ok": True, "text": f"🚲 扫码开锁，{fee:.1f} 元", "spec": self.cfg.get("personal", {}).get("bike", {})}

    def bike_return(self) -> dict:
        a = self.player
        if a is None or not self.rental:
            return {"ok": False, "error": "没有在租的车"}
        bs = self.cfg.get("bike_share", {})
        mins = self.world.t - self.rental["t0"]
        fee = round(math.ceil(max(0.0, mins) / 30.0) * float(bs.get("per_30min", 1.5)), 1)
        inv = self.sim.systems.get("inventory")
        if fee > 0:
            if inv:
                inv.card_pay(a, fee, "gov", "共享单车")
            else:
                self.sim.economy.transfer(f"agent:{a.id}", "gov", fee, "共享单车", allow_negative=True)
        self.rental = None
        return {"ok": True, "text": f"还车成功，骑行 {mins:.0f} 分钟，{fee:.1f} 元"}

    def buy_two_wheeler(self, kind: str) -> dict:
        a = self.player
        spec = self.cfg.get("personal", {}).get(kind)
        if a is None or spec is None:
            return {"ok": False, "error": "没有这款车"}
        if kind in self.owned:
            return {"ok": False, "error": "你已经有了"}
        price = float(spec.get("price", 500))
        eco = self.sim.economy
        if a.money < price:
            eco.withdraw(a, price - a.money)
        if not eco.transfer(f"agent:{a.id}", "ext", price, f"购买{spec['name']}"):
            return {"ok": False, "error": "钱不够"}
        self.owned[kind] = {"kind": kind, "pos": list(a.pos), "charge": 100.0}
        inv = self.sim.systems.get("inventory")
        if inv:
            inv.add(a, "bike_key")
        self.world.bus.emit("vehicle.bought", f"{a.name}买了一辆{spec['name']}", [a.id], 4)
        return {"ok": True, "text": f"买了一辆{spec['name']}！按 B 骑上它。", "spec": spec}

    def ride_start(self, kind: str) -> dict:
        if kind in self.owned:
            self.sim.track("ride:bike")
        return {"ok": True}

    def park_two_wheeler(self, kind: str, pos) -> dict:
        if kind in self.owned:
            try:
                self.owned[kind]["pos"] = [round(float(pos[0]), 2), round(float(pos[1]), 2)]
            except (TypeError, ValueError, IndexError):
                pass
        return {"ok": True}

    # ------------------------------------------------------------ 地铁（v7） ----
    def metro_lines(self) -> list[dict]:
        w = self.world
        out = []
        for ln in self.cfg.get("metro", {}).get("lines", []):
            sts = []
            path = [list(p) for p in ln.get("path", [])]
            for sid in ln.get("stations", []):
                b = w.buildings.get(sid)
                if b is None:
                    continue
                # 站点在轨道上的里程：投影到最近的折线顶点
                acc, best, bs = 0.0, 1e9, 0.0
                for i in range(len(path)):
                    d0 = dist(path[i], (b.x, b.z))
                    if d0 < best:
                        best, bs = d0, acc
                    if i < len(path) - 1:
                        acc += dist(path[i], path[i + 1])
                sts.append({"id": sid, "name": b.name, "pos": [b.x, b.z], "s": round(bs, 1)})
            length = sum(dist(path[i], path[i + 1]) for i in range(len(path) - 1))
            out.append({"id": ln["id"], "name": ln["name"], "color": ln.get("color", "#e03c3c"), "stations": sts,
                        "path": path, "length": round(length, 1)})
        return out

    def metro_ride(self, msg: dict) -> dict:
        a = self.player
        if a is None:
            return {"ok": False}
        m = self.cfg.get("metro", {})
        h = clock.hour(self.world.t)
        hrs = m.get("service_hours", [5, 24])
        if not (hrs[0] <= h < hrs[1]):
            return {"ok": False, "error": "地铁已停运"}
        lines = self.metro_lines()
        frm, to = str(msg.get("from", "")), str(msg.get("to", ""))
        ln = next((x for x in lines if any(s["id"] == frm for s in x["stations"]) and any(s["id"] == to for s in x["stations"])), None)
        if ln is None:
            return {"ok": False, "error": "这两站不在同一条线上（可以先坐到换乘方向）"}
        b = self.world.buildings.get(frm)
        if b and dist(a.pos, (b.x, b.z)) > 40:
            return {"ok": False, "error": "要先走到地铁站"}
        fare = float(m.get("fare", 3))
        inv = self.sim.systems.get("inventory")
        if not (inv.card_pay(a, fare, "gov", "地铁票") if inv else self.sim.economy.transfer(f"agent:{a.id}", "gov", fare, "地铁票")):
            return {"ok": False, "error": "余额不足"}
        self.ride = {"mode": "metro", "line": ln["id"], "from": frm, "to": to, "fare": fare, "t0": self.world.t}
        self.sim.track("ride:metro")
        self.sim.player_sys.log(f"乘坐{ln['name']}：{self.world.buildings[frm].name} → {self.world.buildings[to].name}")
        return {"ok": True, "text": f"🚇 刷卡进站，{fare:.0f} 元", "line": ln, "from": frm, "to": to,
                "speed": float(m.get("speed", 16)), "height": float(m.get("height", 9))}

    # ------------------------------------------------------------ 火车一日游（v7） ----
    def train_trip(self, msg: dict) -> dict:
        a = self.player
        w = self.world
        rail = self.cfg.get("rail", {})
        trip = next((t for t in rail.get("trips", []) if t["id"] == msg.get("trip")), None)
        st = w.buildings.get(rail.get("station", ""))
        if a is None or trip is None:
            return {"ok": False, "error": "没有这趟车"}
        if st and dist(a.pos, st.door) > 60:
            return {"ok": False, "error": "要先到火车站"}
        price = float(trip["price"])
        if a.money < price:
            self.sim.economy.withdraw(a, price - a.money)
        if not self.sim.economy.transfer(f"agent:{a.id}", "ext", price, f"火车票：{trip['name']}"):
            return {"ok": False, "error": "钱不够买票"}
        from ..agents.agent import NEEDS

        for k, v in (trip.get("effects") or {}).items():
            if k in NEEDS:
                a.adjust_need(k, float(v))
        if trip.get("item"):
            inv = self.sim.systems.get("inventory")
            if inv:
                inv.add(a, trip["item"])
        a.memory.add(w.t, f"坐火车去了{trip['name']}。{trip['text']}", 7, "event")
        self.sim.player_sys.fast_forward(float(trip["hours"]) * 60)
        self.sim.player_sys.log(f"火车旅行：{trip['name']}")
        self.sim.track("ride:train")
        return {"ok": True, "text": trip["text"], "trip": trip, "hours": trip["hours"]}

    # ------------------------------------------------------------ 协议 ----
    def view(self, name, args):
        if name == "schedule":
            return {**self.schedule(), "metro": {**{k: v for k, v in self.cfg.get("metro", {}).items() if k != "lines"},
                                                 "lines": self.metro_lines()},
                    "rail": self.cfg.get("rail", {})}
        if name == "next_bus":
            return {"minutes": self.next_bus(str(args.get("line", "")), str(args.get("stop", "")))}
        return None

    def command(self, client, msg):
        t = msg.get("type")
        if t == "bus_board":
            return self.board(msg)
        if t == "metro_ride":
            return self.metro_ride(msg)
        if t == "train_trip":
            return self.train_trip(msg)
        if t in ("bus_alight", "ride_end"):
            return self.alight(msg)
        if t == "taxi_call":
            return self.taxi_call(msg)
        if t == "taxi_board":
            return self.taxi_board()
        if t == "taxi_cancel":
            return self.taxi_cancel()
        if t == "taxi_talk":
            return self.taxi_talk(str(msg.get("text", ""))[:200])
        if t == "bike_rent":
            return self.bike_rent(msg)
        if t == "bike_return":
            return self.bike_return()
        if t == "bike_buy":
            return self.buy_two_wheeler(str(msg.get("kind", "bike")))
        if t == "bike_ride":
            return self.ride_start(str(msg.get("kind", "bike")))
        if t == "bike_park":
            return self.park_two_wheeler(str(msg.get("kind", "bike")), msg.get("pos"))
        return None
