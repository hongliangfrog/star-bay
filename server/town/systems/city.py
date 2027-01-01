"""城市自运转与自主演化（方案第 8 章）。

CityDemand   需求信号：采集"想做却做不成"、满员、空置率、空岗，生成每日需求表
CityBudget   季度预算与公共项目库：镇长立项 → 议事会表决 → 施工 → 开业
CityGrowth   城市成长：按需开店 / 转型、地块用尽时开辟新片区、城市等级
CityEra      时代演进：科技 / 制度 / 文化轨道按城市状态解锁
ExternalWorld 外部世界：宏观经济周期
Stabilizer   自动稳定器：宏观指标越界时温和干预
"""
from __future__ import annotations

import logging

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp, dist
from ..engine.world import Business

log = logging.getLogger("town.city")

# 行动 → 需求类别
ACTION_DEMAND = {
    "groceries": "grocery", "snack": "grocery", "eat_out": "food", "coffee": "food", "drink": "nightlife",
    "shopping": "shopping", "see_doctor": "health", "movie": "leisure", "workout": "leisure", "haircut": "service",
    "parcel": "service", "basketball": "leisure", "walk_park": "green", "read": "education", "study": "education",
    "pickup_child": "childcare", "kindergarten_day": "childcare", "refuel": "fuel",
}
# 需求类别 → 商业可以补位的设施类型（按优先顺序）
COMMERCIAL_FILL = {
    "grocery": ["supermarket", "market", "convenience"], "food": ["restaurant", "cafe", "milk_tea"],
    "nightlife": ["bar"], "shopping": ["boutique"], "leisure": ["gym", "theater"], "service": ["barber", "express"],
    "fuel": ["gas_station"], "health": ["pharmacy"],
}
# 新店的经营参数模板
BIZ_TEMPLATES = {
    "supermarket": {"prices": {"groceries": 40, "snack": 10}, "cost_ratio": 0.6, "jobs": [{"title": "店员", "wage": 115, "count": 2, "hours": [8, 16]}], "w": 36, "d": 18, "h": 8},
    "market": {"prices": {"groceries": 36}, "cost_ratio": 0.55, "jobs": [{"title": "摊主", "wage": 110, "count": 2, "hours": [6, 16]}], "w": 30, "d": 20, "h": 6},
    "convenience": {"prices": {"groceries": 46, "snack": 12}, "cost_ratio": 0.6, "jobs": [{"title": "店员", "wage": 110, "count": 1, "hours": [14, 22]}], "w": 16, "d": 12, "h": 5},
    "restaurant": {"prices": {"eat_out": 34}, "cost_ratio": 0.4, "jobs": [{"title": "厨师", "wage": 140, "count": 1, "hours": [10, 20], "skill": "cooking"}], "w": 22, "d": 14, "h": 8},
    "cafe": {"prices": {"coffee": 16, "eat_out": 30}, "cost_ratio": 0.35, "jobs": [{"title": "咖啡师", "wage": 115, "count": 1, "hours": [8, 16]}], "w": 18, "d": 12, "h": 7},
    "milk_tea": {"prices": {"coffee": 14}, "cost_ratio": 0.3, "jobs": [{"title": "店员", "wage": 105, "count": 1, "hours": [10, 20]}], "w": 12, "d": 10, "h": 5},
    "bar": {"prices": {"drink": 28}, "cost_ratio": 0.35, "jobs": [{"title": "调酒师", "wage": 125, "count": 1, "hours": [17, 24]}], "w": 18, "d": 12, "h": 7},
    "boutique": {"prices": {"shopping": 110, "clothes": 150}, "cost_ratio": 0.5, "jobs": [{"title": "导购", "wage": 110, "count": 1, "hours": [10, 18]}], "w": 16, "d": 12, "h": 7},
    "gym": {"prices": {"workout": 18}, "cost_ratio": 0.15, "jobs": [{"title": "教练", "wage": 130, "count": 1, "hours": [9, 18], "skill": "sports"}], "w": 22, "d": 14, "h": 8},
    "theater": {"prices": {"movie": 40}, "cost_ratio": 0.3, "jobs": [{"title": "放映员", "wage": 115, "count": 1, "hours": [14, 23]}], "w": 30, "d": 18, "h": 12},
    "barber": {"prices": {"haircut": 32}, "cost_ratio": 0.1, "jobs": [{"title": "理发师", "wage": 120, "count": 1, "hours": [9, 20]}], "w": 12, "d": 10, "h": 5},
    "express": {"prices": {}, "cost_ratio": 0.1, "jobs": [{"title": "驿站店员", "wage": 105, "count": 1, "hours": [8, 20]}], "w": 12, "d": 10, "h": 5},
    "gas_station": {"prices": {}, "cost_ratio": 0.5, "jobs": [{"title": "加油员", "wage": 110, "count": 1, "hours": [7, 22]}], "w": 20, "d": 16, "h": 5},
    "pharmacy": {"prices": {"medicine": 30}, "cost_ratio": 0.5, "jobs": [{"title": "药剂师", "wage": 140, "count": 1, "hours": [8, 20], "skill": "medicine"}], "w": 14, "d": 10, "h": 6},
}
SHOP_NAMES = ["阳光", "街角", "邻家", "星光", "晨曦", "暖暖", "悦享", "老王", "小满", "湾畔", "青柠", "新新"]


def _city(sim):
    return sim.world.meta.setdefault("city", {"level": 1, "demand": {}, "demand_hist": [], "unmet": {}, "techs": [],
                                              "budget": {}, "projects": [], "timeline": [], "cycle": {"phase": "normal", "until": 0}})


def timeline(sim, text: str, kind: str = "city", place: str | None = None) -> None:
    c = _city(sim)
    w = sim.world
    c["timeline"].append({"t": w.t, "day": w.day() + 1, "text": text, "kind": kind, "place": place})
    c["timeline"] = c["timeline"][-300:]


# ============================================================ 需求信号 ====
class CityDemand(System):
    id, order = "city_demand", 200

    def setup(self):
        _city(self.sim)

    def report_unmet(self, agent, atype: str) -> None:
        """效用 AI 在某个行动找不到可用设施时调用。"""
        cat = ACTION_DEMAND.get(atype)
        if not cat:
            return
        u = _city(self.sim)["unmet"]
        u[cat] = u.get(cat, 0) + 1

    def on_day(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        pop = max(1, len(w.living()))
        unmet = c.get("unmet", {})
        demand: dict[str, float] = {}
        # 1) 未满足需求（按人均）
        for cat, n in unmet.items():
            demand[cat] = demand.get(cat, 0) + min(1.5, n / pop * 0.8)
        # 2) 商家供需：营收高 → 缺口；长期营收低 → 过剩
        by_cat: dict[str, list] = {}
        for biz in w.businesses.values():
            b = w.buildings.get(biz.id)
            if not b or biz.status != "open":
                continue
            for cat in sim.content.ftype(b.kind).get("demand", []):
                by_cat.setdefault(cat, []).append(biz)
        for cat, bl in by_cat.items():
            avg = sum(sum(x.revenue_hist[-7:]) / max(1, len(x.revenue_hist[-7:])) for x in bl) / len(bl)
            if avg > 450:
                demand[cat] = demand.get(cat, 0) + 0.3
            elif avg < 60 and len(bl) > 1:
                demand[cat] = demand.get(cat, 0) - 0.4
        # 3) 住房：空置率
        cap, used = sim.jobs.housing_capacity()
        vac = (cap - used) / max(1, cap)
        homeless = sum(1 for a in w.living() if not a.home)
        demand["housing"] = round((0.15 - vac) * 4 + homeless * 0.5, 2)
        # 4) 就业：失业人口多 → 需要企业
        demand["jobs"] = round(sim.jobs.unemployment() * 3 - len(sim.jobs.vacancies()) / pop, 2)
        # 5) 公共服务覆盖
        cov = sim.services["coverage"]
        kids = sum(1 for a in w.living() if a.stage == "child" and a.age < 7)
        if kids:
            demand["childcare"] = demand.get("childcare", 0) + (1 - cov.coverage("childcare")) * (0.5 + kids * 0.2)
        demand["health"] = demand.get("health", 0) + (1 - cov.coverage("healthcare")) * 0.6
        demand["green"] = demand.get("green", 0) + (1 - cov.coverage("green")) * 0.4
        vs = sim.systems.get("vehicle")
        if vs:
            cars = len(vs.cars)
            lots = sum(b.capacity for b in vs.parking_lots())
            demand["parking"] = round(max(0.0, cars - lots * 0.6) / 4, 2)
            if cars >= 4 and not any(b.kind == "gas_station" for b in w.buildings.values() if b.status == "open"):
                demand["fuel"] = demand.get("fuel", 0) + 0.6
        c["demand"] = {k: round(v, 2) for k, v in sorted(demand.items(), key=lambda kv: -kv[1])}
        c["demand_hist"].append({"day": w.day(), **c["demand"]})
        c["demand_hist"] = c["demand_hist"][-60:]
        c["unmet"] = {}

    def view(self, name, args):
        if name != "city":
            return None
        return city_view(self.sim)


# ============================================================ 预算与项目 ====
class CityBudget(System):
    id, order, requires = "city_budget", 210, ("city_demand", "governance")
    INVEST_SHARE = 0.45        # 预算中用于新建项目的比例（上限）

    def on_day(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        # 施工完成：生成设施与岗位
        for p in c["projects"]:
            if p["status"] == "building" and w.t >= p["ready_at"]:
                self._complete(p)
        # 已通过的项目开工
        for p in c["projects"]:
            if p["status"] == "approved":
                self._start(p)
        # 公共设施维护费
        upkeep = sum(p.get("upkeep", 0) for p in c["projects"] if p["status"] == "done")
        if upkeep:
            sim.economy.transfer("gov", "ext", upkeep, "公共设施维护", allow_negative=False)
        # 季度立项（每 7 天一次，周一）
        if clock.weekday(w.t) == 0:
            self._plan_quarter()

    def _plan_quarter(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        gov = w.gov
        treasury = gov["treasury"]
        reserve = 10000 + len(w.living()) * 400
        budget = max(0.0, (treasury - reserve) * self.INVEST_SHARE)
        c["budget"] = {"day": w.day(), "treasury": round(treasury), "reserve": round(reserve), "invest": round(budget)}
        if budget < 8000 or any(p["status"] in ("proposed", "approved", "building") for p in c["projects"]):
            return
        mayor = w.agents.get(gov.get("mayor"))
        demand = c.get("demand", {})
        best, best_s = None, 0.25
        for pid, spec in sim.content.projects.items():
            if spec["cost"] > budget or not self._requires_ok(spec.get("requires", {})):
                continue
            need = max((demand.get(x, 0) for x in spec.get("addresses", [])), default=0)
            if need <= 0.2:
                continue
            s = need - spec["cost"] / 400000
            if mayor:
                s += -spec.get("lean", 0) * mayor.stance * 0.3   # 与镇长立场一致更受青睐
            if s > best_s:
                best, best_s = pid, s
        if best is None:
            return
        spec = sim.content.projects[best]
        plot = self._find_plot(spec)
        if plot is None:
            return
        proj = {"id": w.ids.next("pj"), "spec": best, "name": spec["name"], "cost": spec["cost"], "days": spec["days"],
                "upkeep": spec.get("upkeep", 0), "plot": plot, "status": "proposed", "t": w.t, "by": gov.get("mayor"),
                "addresses": spec.get("addresses", [])}
        c["projects"].append(proj)
        # 走现有的提案表决流程（param 为 None 的"建设类议案"）
        proposer = mayor or next(iter(w.adults()), None)
        if proposer is None:
            return
        prop = {"id": w.ids.next("p"), "key": f"project:{proj['id']}", "title": f"建设{spec['name']}（预算 {spec['cost']:,} 镇币）",
                "param": None, "value": None, "lean": spec.get("lean", 0), "proposer": proposer.id, "t": w.t,
                "deadline": w.t + clock.MIN_PER_DAY * 2, "votes": {}, "status": "voting", "project": proj["id"]}
        w.gov["proposals"].append(prop)
        w.bus.emit("proposal", f"{proposer.name}提出议案：{prop['title']}（两天后表决）", [proposer.id], 6, "cityhall", title=prop["title"])
        self.sim.media.create_info(f"镇上打算建{spec['name']}", proposer.id, [proposer.id], 0.3, True, seed_holders=[proposer.id])
        timeline(sim, f"立项：{spec['name']}", "project")

    def on_project_vote(self, prop: dict, passed: bool) -> None:
        c = _city(self.sim)
        for p in c["projects"]:
            if p["id"] == prop.get("project"):
                p["status"] = "approved" if passed else "rejected"
                if not passed and p.get("plot") in self.world.plots:
                    self.world.plots[p["plot"]]["used_by"] = None

    def _requires_ok(self, req: dict) -> bool:
        sim, w = self.sim, self.world
        c = _city(sim)
        vs = sim.systems.get("vehicle")
        facts = {"population": len(w.living()), "level": c.get("level", 1),
                 "children": sum(1 for a in w.living() if a.stage == "child"),
                 "cars": len(vs.cars) if vs else 0}
        return all(facts.get(k, 0) >= v for k, v in req.items())

    def _find_plot(self, spec) -> str | None:
        w = self.world
        free = [pid for pid, pl in w.plots.items() if not pl.get("used_by")]
        if not free:
            return None
        # 优先选需求最集中的片区附近：这里按离居民住所的平均距离最近
        homes = [w.buildings[a.home] for a in w.living() if a.home in w.buildings]
        if not homes:
            return free[0]
        cx = sum(b.x for b in homes) / len(homes)
        cz = sum(b.z for b in homes) / len(homes)
        pid = min(free, key=lambda p: dist((w.plots[p]["x"], w.plots[p]["z"]), (cx, cz)))
        w.plots[pid]["used_by"] = "reserved"
        return pid

    def _start(self, p):
        sim, w = self.sim, self.world
        if not sim.economy.transfer("gov", "ext", p["cost"], f"建设{p['name']}"):
            p["status"] = "rejected"
            w.plots[p["plot"]]["used_by"] = None
            return
        spec = sim.content.projects[p["spec"]]
        pl = w.plots[p["plot"]]
        fs = {"type": spec["facility"], "name": spec["name"], "x": pl["x"], "z": pl["z"],
              "w": pl["w"] * 0.85, "d": pl["d"] * 0.85, "facing": pl.get("facing", "S" if pl["z"] < 140 else "N"),
              "owner": "gov", "status": "construction", "built_day": w.day(),
              "ready_at": w.t + spec["days"] * clock.MIN_PER_DAY, "plot": p["plot"], "rent": spec.get("rent", 0)}
        if spec.get("capacity"):
            fs["capacity"] = spec["capacity"]
        b = w.add_facility(fs, sim.content)
        pl["used_by"] = b.id
        p["building"] = b.id
        p["ready_at"] = b.ready_at
        p["status"] = "building"
        w.nav.invalidate()
        w.bus.emit("construction_start", f"{spec['name']}开工建设（预计 {spec['days']} 天）", [], 6, b.id, title=spec["name"])
        w.bus.send({"type": "building", "building": b.to_dict()})

    def _complete(self, p):
        sim, w = self.sim, self.world
        b = w.buildings.get(p.get("building"))
        p["status"] = "done"
        if b is None:
            return
        spec = sim.content.projects[p["spec"]]
        for j in spec.get("jobs", []):
            for _ in range(int(j.get("count", 1))):
                sim.jobs._add_job(b.id, j, public=True)
        # jobs.daily 的施工完成逻辑会把 status 置为 open；这里确保一次
        if b.status == "construction":
            b.status = "open"
            w.nav.invalidate()
            w.bus.emit("construction", f"{b.name}正式启用", [], 7, b.id, title=b.name)
            w.bus.send({"type": "building", "building": b.to_dict()})
        timeline(sim, f"{b.name}建成启用", "project", b.id)
        w.history.append({"t": w.t, "day": w.day(), "text": f"公共项目{b.name}建成"})


# ============================================================ 城市成长 ====
class CityGrowth(System):
    id, order, requires = "city_growth", 220, ("city_demand",)

    def on_day(self):
        self._market_fill()
        self._transform()
        self._expand()
        self._level()

    # ---- 1) 市场补位：外部资本 / 有钱居民按缺口开店 ----
    def _market_fill(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        demand = c.get("demand", {})
        rng = w.rng
        for cat, v in demand.items():
            if v < 0.45 or cat not in COMMERCIAL_FILL:
                continue
            if rng.random() > min(0.5, v * 0.35):
                continue
            unlocked = self.unlocked_facilities()
            kinds = [k for k in COMMERCIAL_FILL[cat] if k in unlocked and k in BIZ_TEMPLATES]
            if not kinds:
                continue
            kind = kinds[0] if rng.random() < 0.6 else rng.choice(kinds)
            plot = next((pid for pid, pl in sorted(w.plots.items(), key=lambda kv: rng.random()) if not pl.get("used_by")), None)
            if plot is None:
                c.setdefault("land_shortage", 0)
                c["land_shortage"] += 1
                return
            # 有经营野心的居民优先；否则外部资本
            founders = [a for a in w.adults() if not a.is_player and a.ambition.get("business", 0) > 0.5
                        and a.money + a.deposit > 7000 and not any(b.owner == a.id and b.status == "open" for b in w.businesses.values())]
            owner = rng.choice(founders) if founders and rng.random() < 0.5 else None
            self.open_shop(kind, plot, owner)
            return   # 每天最多开一家

    def open_shop(self, kind: str, plot: str, owner=None) -> str | None:
        sim, w = self.sim, self.world
        tpl = BIZ_TEMPLATES[kind]
        pl = w.plots[plot]
        name = f"{w.rng.choice(SHOP_NAMES)}{sim.content.ftype(kind).get('name', kind)}"
        invest = 8000.0
        eco = sim.economy
        if owner is not None:
            eco.withdraw(owner, max(0.0, invest - owner.money))
            if not eco.transfer(f"agent:{owner.id}", "ext", invest * 0.5, "装修施工"):
                return None
            src = f"agent:{owner.id}"
        else:
            src = "ext"
        b = w.add_facility({"type": kind, "name": name, "x": pl["x"], "z": pl["z"], "w": min(pl["w"] * 0.8, tpl["w"]),
                            "d": min(pl["d"] * 0.8, tpl["d"]), "h": tpl["h"], "facing": pl.get("facing", "S" if pl["z"] < 140 else "N"),
                            "owner": owner.id if owner else "ext", "status": "construction", "built_day": w.day(),
                            "ready_at": w.t + clock.MIN_PER_DAY * 3, "plot": plot}, sim.content)
        pl["used_by"] = b.id
        biz = Business(id=b.id, name=name, owner=owner.id if owner else "ext", cash=0.0, prices=dict(tpl["prices"]),
                       base_prices=dict(tpl["prices"]), cost_ratio=tpl["cost_ratio"], founded_day=w.day())
        w.businesses[b.id] = biz
        eco.transfer(src, f"biz:{b.id}", invest * 0.5 if owner else invest * 0.6, "启动资金", allow_negative=(src == "ext"))
        for j in tpl["jobs"]:
            for _ in range(int(j.get("count", 1))):
                sim.jobs._add_job(b.id, j)
        if owner:
            if owner.job and not w.jobs[owner.job].elected:
                sim.jobs.quit(owner, f"辞职开{name}")
            sim.jobs.assign(owner, b.id, "老板")
            owner.occupation = f"{name}老板"
            owner.memory.add(w.t, f"镇上缺{sim.content.ftype(kind).get('name')}，我决定开一家「{name}」。", 9, "event", place=b.id)
        text = f"{'外地商家' if owner is None else owner.name}看准需求，在{self._dname(b.district)}开设「{name}」"
        w.bus.emit("startup", text, [owner.id] if owner else [], 7, b.id, title=name)
        w.bus.send({"type": "building", "building": b.to_dict()})
        timeline(sim, f"「{name}」开始装修", "business", b.id)
        return b.id

    def _dname(self, did):
        for d in self.world.meta.get("districts", []):
            if d["id"] == did:
                return d["name"]
        return "镇上"

    # ---- 2) 业态转型：长期亏损的店改做缺口最大的业态 ----
    def _transform(self):
        sim, w = self.sim, self.world
        demand = _city(sim).get("demand", {})
        for biz in list(w.businesses.values()):
            b = w.buildings.get(biz.id)
            if not b or biz.status != "open" or b.kind not in BIZ_TEMPLATES:
                continue
            if biz.loss_days < 4 or biz.cash > 0:
                continue
            best = max(((cat, v) for cat, v in demand.items() if cat in COMMERCIAL_FILL), key=lambda x: x[1], default=None)
            if not best or best[1] < 0.5:
                continue
            kinds = [k for k in COMMERCIAL_FILL[best[0]] if k in BIZ_TEMPLATES and k != b.kind and k in self.unlocked_facilities()]
            if not kinds or w.rng.random() > 0.4:
                continue
            nk = kinds[0]
            old = sim.content.ftype(b.kind).get("name", b.kind)
            tpl = BIZ_TEMPLATES[nk]
            b.kind = nk
            b.name = f"{b.name[:2]}{sim.content.ftype(nk).get('name', nk)}"
            biz.name = b.name
            biz.prices = dict(tpl["prices"])
            biz.base_prices = dict(tpl["prices"])
            biz.cost_ratio = tpl["cost_ratio"]
            biz.loss_days = 0
            sim.economy.transfer("ext", f"biz:{b.id}", 2000, "转型注资")
            w.bus.emit("business.transform", f"亏损的{old}转型为「{b.name}」", [biz.owner] if biz.owner in w.agents else [], 6, b.id)
            w.bus.send({"type": "building", "building": b.to_dict()})
            timeline(sim, f"{old}转型为「{b.name}」", "business", b.id)

    # ---- 3) 片区扩张：地块不够时开辟新片区 ----
    def _expand(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        free = sum(1 for pl in w.plots.values() if not pl.get("used_by"))
        pressure = c.get("land_shortage", 0) + max(0.0, c.get("demand", {}).get("housing", 0)) * 2
        if free > 1 or pressure < 2:
            return
        used_ids = {d["id"] for d in w.meta.get("districts", [])}
        tpl = next((t for t in sim.content.district_templates.values() if t["id"] not in used_ids), None)
        if tpl is None:
            return
        cost = float(tpl.get("road_cost", 20000))
        if w.gov["treasury"] < cost + 8000:
            return
        sim.economy.transfer("gov", "ext", cost, f"{tpl['name']}道路与管网建设")
        self.open_district(tpl)
        c["land_shortage"] = 0

    def open_district(self, tpl: dict) -> None:
        w = self.world
        ox, oz = tpl["offset"]
        half = tpl.get("size", 240) / 2
        d = {"id": tpl["id"], "name": tpl["name"], "kind": tpl.get("kind"), "rect": [ox - half, oz - half, ox + half, oz + half], "day": w.day()}
        w.meta.setdefault("districts", []).append(d)
        # 道路：片区中心十字路 + 连接主城的干道
        extra = w.meta.setdefault("extra_roads", {"vertical": [], "horizontal": []})
        span_v = [min(oz - half, -160), max(oz + half, 160)] if ox == 0 else [oz - half, oz + half]
        span_h = [min(ox - half, -160), max(ox + half, 160)] if oz == 0 else [ox - half, ox + half]
        if ox == 0:
            # 南北向片区：延长中轴大道，增加片区横路
            extra["vertical"].append({"x": 0.1 * (1 if oz > 0 else -1), "width": 12, "span": span_v, "name": f"{tpl['name']}大道", "district": tpl["id"]})
            extra["horizontal"].append({"z": oz, "width": 9, "span": [ox - half, ox + half], "district": tpl["id"]})
        else:
            extra["horizontal"].append({"z": 0.1 * (1 if ox > 0 else -1), "width": 12, "span": span_h, "name": f"{tpl['name']}大道", "district": tpl["id"]})
            extra["vertical"].append({"x": ox, "width": 9, "span": [oz - half, oz + half], "district": tpl["id"]})
        for i, p in enumerate(tpl.get("plots", [])):
            pid = f"{tpl['id']}_{i + 1}"
            w.plots[pid] = {"id": pid, "x": ox + p["x"], "z": oz + p["z"], "w": p["w"], "d": p["d"], "used_by": None, "district": tpl["id"],
                            "facing": "S" if p["z"] < 0 else "N"}
        w.load_map()
        w.nav.invalidate()
        w.bus.emit("district.opened", f"新片区「{tpl['name']}」开放建设", [], 9, title=tpl["name"])
        w.history.append({"t": w.t, "day": w.day(), "text": f"开辟新片区{tpl['name']}"})
        timeline(self.sim, f"新片区「{tpl['name']}」开放", "district")
        w.bus.send({"type": "map_update", "map": self.sim.map_data()})

    # ---- 4) 城市等级 ----
    def _level(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        cur = c.get("level", 1)
        facts = self.facts()
        new = 1
        for lv in sorted(sim.content.city_levels, key=lambda x: x["level"]):
            if all(facts.get(k, 0) >= v for k, v in (lv.get("requires") or {}).items()):
                new = lv["level"]
            else:
                break
        # 降级需要连续 14 天不达标
        if new < cur:
            c["down_days"] = c.get("down_days", 0) + 1
            if c["down_days"] < 14:
                return
        else:
            c["down_days"] = 0
        if new != cur:
            c["level"] = new
            lv = next(x for x in sim.content.city_levels if x["level"] == new)
            if new > cur:
                w.bus.emit("city.level_up", f"星湾升级为「{lv['name']}」！", [], 10, "plaza", title=lv["name"])
                sim.society.schedule_gathering("festival", f"{lv['name']}庆典", "plaza", clock.next_time_of_day(w.t + 120, 17.0), 180,
                                               text=f"庆祝星湾升级为{lv['name']}")
                for a in w.living():
                    a.memory.add(w.t, f"星湾升级成了{lv['name']}，镇上越来越热闹了。", 6, "news")
            else:
                w.bus.emit("city.level_down", f"星湾降级为「{lv['name']}」", [], 8, title=lv["name"])
            w.history.append({"t": w.t, "day": w.day(), "text": f"城市等级：{lv['name']}"})
            timeline(sim, f"城市等级变为「{lv['name']}」", "level")

    def facts(self) -> dict:
        sim, w = self.sim, self.world
        c = _city(sim)
        stats = w.stats[-14:]
        vs = sim.systems.get("vehicle")
        return {
            "population": len(w.living()),
            "gdp_avg": (sum(s.get("gdp", 0) for s in stats) / len(stats)) if stats else 0,
            "businesses": sum(1 for b in w.businesses.values() if b.status == "open"),
            "treasury": w.gov["treasury"],
            "districts": len(w.meta.get("districts", [])),
            "tech_companies": sum(1 for b in w.buildings.values() if b.kind in ("office", "incubator") and b.status == "open"),
            "days": w.day(),
            "level": c.get("level", 1),
            "cars": len(vs.cars) if vs else 0,
            "policies_passed": sum(1 for p in w.gov["proposals"] if p.get("status") == "passed"),
            "welfare_policies": sum(1 for p in w.gov["policy_history"] if p.get("param") in ("unemployment_benefit", "min_wage", "rent_multiplier")),
            "orgs": sum(1 for o in w.orgs.values() if o.active),
            "elections": len(w.gov.get("elections", [])),
            "festivals_held": sum(1 for e in w.bus.recent if e.type == "festival") + c.get("festivals_total", 0),
        }

    def unlocked_facilities(self) -> set:
        sim = self.sim
        c = _city(sim)
        base = {"supermarket", "convenience", "restaurant", "cafe", "milk_tea", "bar", "boutique", "gym", "theater", "barber",
                "express", "apartment", "house", "office", "pocket_park", "parking_lot", "sports_court", "kindergarten", "fire_station"}
        for lv in sim.content.city_levels:
            if lv["level"] <= c.get("level", 1):
                base.update((lv.get("unlock") or {}).get("facilities", []))
        for tid in c.get("techs", []):
            t = sim.content.techs.get(tid, {})
            base.update((t.get("unlock") or {}).get("facilities", []))
        return base

    def view(self, name, args):
        return city_view(self.sim) if name == "city" else None


# ============================================================ 时代演进 ====
class CityEra(System):
    id, order, requires = "city_era", 230, ("city_growth",)
    events = ("festival",)

    def on_event(self, ev):
        c = _city(self.sim)
        c["festivals_total"] = c.get("festivals_total", 0) + 1

    def on_day(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        growth = sim.systems.get("city_growth")
        if growth is None:
            return
        facts = growth.facts()
        have = set(c.get("techs", []))
        for tid, t in sim.content.techs.items():
            if tid in have:
                continue
            req = dict(t.get("requires") or {})
            after = req.pop("after", [])
            if any(x not in have for x in after):
                continue
            if all(facts.get(k, 0) >= v for k, v in req.items()):
                self.unlock(tid)
                return   # 每天最多一项

    def unlock(self, tid: str) -> None:
        sim, w = self.sim, self.world
        c = _city(sim)
        t = sim.content.techs[tid]
        c.setdefault("techs", []).append(tid)
        eff = t.get("effect") or {}
        if eff.get("fuel_discount"):
            w.meta["fuel_discount"] = eff["fuel_discount"]
        if eff.get("sales_boost"):
            for biz in w.businesses.values():
                biz.cost_ratio = max(0.05, biz.cost_ratio * (1 - eff["sales_boost"]))
        if eff.get("benefit_bonus"):
            w.gov["policies"]["unemployment_benefit"] = w.policy("unemployment_benefit") + eff["benefit_bonus"]
        if eff.get("approval"):
            w.gov["approval"] = clamp(w.gov.get("approval", 50) + eff["approval"], 0, 100)
        if eff.get("happiness"):
            for a in w.living():
                a.happiness = clamp(a.happiness + eff["happiness"], 0, 100)
        if eff.get("new_festival"):
            name = w.rng.choice(["星湾灯火节", "湾畔音乐周", "邻里美食节", "星湾马拉松"])
            w.festivals.append({"season": clock.season(w.t), "day": (clock.day_index(w.t) % clock.DAYS_PER_SEASON + 7) % clock.DAYS_PER_SEASON,
                                "name": name, "place": "plaza", "hour": 16.0, "minutes": 240, "custom": True})
        for j in eff.get("new_jobs", []):
            fac = next((b for b in w.buildings.values() if b.kind == j["facility"] and b.status == "open"), None)
            if fac:
                for _ in range(int(j.get("count", 1))):
                    sim.jobs._add_job(fac.id, j)
        track = {"tech": "科技", "system": "制度", "culture": "文化"}.get(t.get("track"), "")
        w.bus.emit("city.era", f"【{track}】{t['name']}：{t.get('text', '')}", [], 9, title=t["name"])
        w.history.append({"t": w.t, "day": w.day(), "text": f"{track}演进：{t['name']}"})
        timeline(sim, f"{track}演进：{t['name']}", "era")
        info = sim.media.create_info(t.get("text", t["name"]), None, [], 0.3, True)
        for a in w.living():
            if w.rng.random() < 0.6:
                sim.media._learn(a, info)


# ============================================================ 外部世界 ====
class ExternalWorld(System):
    id, order = "external", 240

    def on_day(self):
        sim, w = self.sim, self.world
        c = _city(sim)
        cyc = c.setdefault("cycle", {"phase": "normal", "until": 0})
        if w.day() < cyc.get("until", 0):
            return
        # 进入下一阶段：繁荣 / 平稳 / 衰退，每段 20~45 天
        prev = cyc["phase"]
        phase = w.rng.choice({"normal": ["boom", "recession", "normal"], "boom": ["normal", "normal", "recession"],
                              "recession": ["normal", "normal", "boom"]}[prev])
        cyc["phase"] = phase
        cyc["until"] = w.day() + w.rng.randint(20, 45)
        factor = {"boom": 1.25, "normal": 1.0, "recession": 0.75}[phase]
        old = cyc.get("factor", 1.0)
        for biz in w.businesses.values():
            if biz.export_per_worker:
                biz.export_per_worker = round(biz.export_per_worker / old * factor, 1)
        cyc["factor"] = factor
        if phase != prev:
            text = {"boom": "外部经济进入繁荣期，订单增多", "recession": "外部经济下行，出口订单减少", "normal": "外部经济趋于平稳"}[phase]
            w.bus.emit("external.cycle", text, [], 6)
            timeline(sim, text, "economy")


# ============================================================ 稳定器 ====
class Stabilizer(System):
    id, order = "stabilizer", 250

    def on_day(self):
        sim, w = self.sim, self.world
        st = w.stats[-1] if w.stats else None
        if not st:
            return
        # 人口过少：提高迁入
        if st["population"] < 6:
            sim.population.spawn_migrant()
            self._note("人口过少，镇政府推出人才引进计划")
        # 失业率过高：外部企业入驻概率上升
        if st["unemployment"] > 0.25 and w.rng.random() < 0.3:
            sim.events.trigger("new_company")
            self._note("失业率过高，招商引资力度加大")
        # 财政赤字：自动提出增税议案
        if w.gov["treasury"] < 3000 and not any(p["status"] == "voting" for p in w.gov["proposals"]):
            mayor = w.agents.get(w.gov.get("mayor"))
            if mayor:
                sim.governance.propose(mayor, key="tax_up")
                self._note("财政吃紧，镇长提出增税议案")
        # 大面积贫困：央行（外部）发放消费券
        poor = [a for a in w.adults() if a.money + a.deposit < 50]
        if len(poor) > len(w.adults()) * 0.4:
            for a in poor:
                sim.economy.transfer("ext", f"agent:{a.id}", 150, "纾困消费券")
            self._note("大面积居民陷入困境，发放纾困消费券")

    def _note(self, text):
        self.world.bus.emit("stabilizer", text, [], 6)
        timeline(self.sim, text, "stabilizer")


# ============================================================ 视图 ====
def city_view(sim) -> dict:
    w = sim.world
    c = _city(sim)
    growth = sim.systems.get("city_growth")
    lvl = c.get("level", 1)
    levels = sorted(sim.content.city_levels, key=lambda x: x["level"])
    cur = next((x for x in levels if x["level"] == lvl), {"name": "小镇"})
    nxt = next((x for x in levels if x["level"] == lvl + 1), None)
    facts = growth.facts() if growth else {}
    progress = []
    if nxt:
        for k, v in (nxt.get("requires") or {}).items():
            progress.append({"key": k, "need": v, "have": round(facts.get(k, 0), 1)})
    cov = sim.services["coverage"]
    return {
        "level": lvl, "level_name": cur["name"], "next": nxt["name"] if nxt else None, "progress": progress,
        "demand": c.get("demand", {}), "budget": c.get("budget", {}),
        "projects": c.get("projects", [])[-20:], "techs": [{"id": t, **{k: v for k, v in sim.content.techs[t].items() if k != "_file"}}
                                                           for t in c.get("techs", []) if t in sim.content.techs],
        "techs_all": [{"id": k, "name": v["name"], "track": v.get("track"), "done": k in c.get("techs", [])} for k, v in sim.content.techs.items()],
        "districts": w.meta.get("districts", []), "timeline": c.get("timeline", [])[-80:][::-1],
        "cycle": c.get("cycle", {}), "facts": facts,
        "coverage": {s: cov.coverage(s) for s in ("healthcare", "school", "childcare", "green", "police", "fire", "parking", "transit")},
        "free_plots": sum(1 for pl in w.plots.values() if not pl.get("used_by")),
        "facility_count": sum(1 for b in w.buildings.values() if b.status == "open"),
    }
