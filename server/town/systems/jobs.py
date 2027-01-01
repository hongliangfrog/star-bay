"""就业：岗位、招聘、解雇、创业开店、倒闭、新建筑。"""
from __future__ import annotations

import logging

from ..engine import clock
from ..engine.util import clamp
from ..engine.world import Building, Business, Job

log = logging.getLogger("town.jobs")

STARTUP_NAMES = {
    "startup": ["互助", "星链", "晨光", "萤火", "小镇通", "邻里帮", "拾光", "青禾"],
    "cafe2": ["慢时光", "角落", "拾叁", "云朵"],
    "restaurant2": ["家常", "炊烟", "味道", "巷口"],
    "gym2": ["燃", "跃动", "轻盈"],
}


class Jobs:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    # ------------------------------------------------------------ 初始化 ----
    def setup(self) -> None:
        w = self.world
        for bid, spec in (w.map.get("businesses") or {}).items():
            if bid not in w.buildings:
                continue
            b = w.buildings[bid]
            biz = Business(
                id=bid, name=b.name, owner=b.owner if b.owner not in (None, "gov") else "ext",
                cash=float(spec.get("cash", 2000)), prices=dict(spec.get("prices", {})),
                base_prices=dict(spec.get("prices", {})), cost_ratio=float(spec.get("cost_ratio", 0.4)),
                export_per_worker=float(spec.get("export_per_worker", 0)), ad_revenue=float(spec.get("ad_revenue", 0)),
                gov_subsidy=float(spec.get("gov_subsidy", 0)),
            )
            w.businesses[bid] = biz
            for jspec in spec.get("jobs", []):
                for _ in range(int(jspec.get("count", 1))):
                    self._add_job(bid, jspec, public=False)
        for bid, specs in (w.map.get("public_jobs") or {}).items():
            for jspec in specs:
                for _ in range(int(jspec.get("count", 1))):
                    self._add_job(bid, jspec, public=True)

    def _add_job(self, bid, spec, public=False) -> Job:
        w = self.world
        j = Job(id=w.ids.next("j"), building=bid, title=spec["title"], wage=float(spec.get("wage", 120)),
                hours=list(spec.get("hours", [9, 17])), skill=spec.get("skill"), public=public,
                elected=bool(spec.get("elected")), volunteer=bool(spec.get("volunteer")))
        w.jobs[j.id] = j
        return j

    def assign(self, agent, bid: str, title: str) -> Job | None:
        w = self.world
        # 老板：新建一个老板岗位（不领工资）
        if title == "老板":
            j = self._add_job(bid, {"title": "老板", "wage": 0, "hours": w.buildings[bid].hours or [8, 20]})
            j.holder = agent.id
            agent.job = j.id
            if bid in w.businesses:
                w.businesses[bid].owner = agent.id
            w.buildings[bid].owner = agent.id
            return j
        for j in w.jobs.values():
            if j.building == bid and j.title == title and j.holder is None:
                j.holder = agent.id
                agent.job = j.id
                if j.elected:
                    w.gov["mayor"] = agent.id
                return j
        log.warning("找不到岗位 %s:%s（%s）", bid, title, agent.name)
        return None

    def vacancies(self) -> list[Job]:
        w = self.world
        return [j for j in w.jobs.values() if j.holder is None and not j.elected and j.title != "老板"
                and w.buildings.get(j.building) and w.buildings[j.building].status == "open"
                and (j.public or (w.businesses.get(j.building) and w.businesses[j.building].status == "open"))]

    def quit(self, agent, reason: str = "") -> None:
        w = self.world
        job = w.jobs.get(agent.job) if agent.job else None
        if job is None:
            return
        job.holder = None
        agent.job = None
        if job.elected:
            w.gov["mayor"] = None
        if reason:
            agent.memory.add(w.t, f"我离开了{w.buildings[job.building].name}的{job.title}岗位：{reason}", 7, "event", place=job.building)
        agent.touch()

    # ------------------------------------------------------------ 每日 ----
    def daily(self) -> None:
        w = self.world
        rng = w.rng
        # 1) 求职：失业的成年人去匹配空岗
        vac = self.vacancies()
        seekers = [a for a in w.adults() if a.job is None and a.age < 65 and not a.is_player
                   and (a.occupation != "自媒体博主" or a.money + a.deposit < 300)
                   and not (a.occupation == "学生" and a.money > 400)]
        rng.shuffle(seekers)
        for ag in seekers:
            if not vac:
                break
            best, best_s = None, -1.0
            for j in vac:
                s = j.wage / 100 + ag.skill(j.skill) * 3 + (1 if j.public else 0) + rng.random()
                if j.volunteer:
                    s -= 4
                if s > best_s:
                    best, best_s = j, s
            if best is None or best.volunteer:
                continue
            # 雇主是否录用
            hire_p = 0.35 + ag.skill(best.skill) * 0.5 + ag.reputation / 250
            if rng.random() < hire_p:
                best.holder = ag.id
                ag.job = best.id
                vac.remove(best)
                bname = w.buildings[best.building].name
                ag.memory.add(w.t, f"我被{bname}录用为{best.title}了！", 7, "event", place=best.building)
                ag.occupation = best.title if ag.occupation not in ("学生",) else ag.occupation
                from ..agents.brain import nudge_emotion
                nudge_emotion(ag, 0.35, 0.2, "开心")
                w.bus.emit("hired", f"{ag.name}入职{bname}，担任{best.title}", [ag.id], 5, best.building, title=f"{bname}{best.title}")
                ag.touch()
        # 2) 解雇：长期缺勤
        for j in list(w.jobs.values()):
            if not j.holder or j.elected or j.title == "老板" or j.volunteer:
                continue
            ag = w.agents.get(j.holder)
            if ag is None or not ag.alive:
                j.holder = None
                continue
            if ag.work_attendance < 0.35 and rng.random() < 0.5:
                bname = w.buildings[j.building].name
                self.quit(ag, "长期缺勤被辞退")
                from ..agents.brain import nudge_emotion
                nudge_emotion(ag, -0.45, 0.3, "难过")
                w.bus.emit("fired", f"{ag.name}因长期缺勤被{bname}辞退", [ag.id], 6, j.building)
                ag.work_attendance = 1.0
        # 3) 倒闭：连续亏损
        for biz in list(w.businesses.values()):
            if biz.status != "open" or biz.id in ("bank",):
                continue
            if biz.loss_days >= 7 and biz.cash < -500:
                self.close_business(biz, "连续亏损")
        # 4) 创业
        for ag in w.adults():
            if ag.is_player:
                continue
            self._maybe_startup(ag)
        # 5) 施工完成
        for b in w.buildings.values():
            if b.status == "construction" and w.t >= b.ready_at:
                b.status = "open"
                w.nav.invalidate()
                w.bus.emit("construction", f"{b.name}正式开业", [b.owner] if b.owner in w.agents else [], 7, b.id, title=b.name)
                w.history.append({"t": w.t, "day": w.day(), "text": f"{b.name}落成开业"})
                w.bus.send({"type": "building", "building": b.to_dict()})

    def close_business(self, biz, reason: str) -> None:
        w = self.world
        biz.status = "bankrupt"
        b = w.buildings.get(biz.id)
        if b:
            b.status = "closed"
            w.bus.send({"type": "building", "building": b.to_dict()})
        for j in list(w.jobs.values()):
            if j.building == biz.id and j.holder:
                ag = w.agents.get(j.holder)
                if ag:
                    self.quit(ag, f"{biz.name}倒闭")
                    from ..agents.brain import nudge_emotion
                    nudge_emotion(ag, -0.4, 0.3, "低落")
        # 剩余资产/负债转给所有者
        if biz.cash != 0:
            owner_acc = f"agent:{biz.owner}" if biz.owner in w.agents else "ext"
            if biz.cash > 0:
                self.sim.economy.transfer(f"biz:{biz.id}", owner_acc, biz.cash, "清算")
            else:
                self.sim.economy.transfer("ext", f"biz:{biz.id}", -biz.cash, "债务核销")
        w.bus.emit("business_closed", f"{biz.name}因{reason}停业", [biz.owner] if biz.owner in w.agents else [], 8, biz.id)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{biz.name}停业"})
        self.sim.media.create_info(f"{biz.name}倒闭了", None, [], -0.5, False)

    # ------------------------------------------------------------ 创业 ----
    def _maybe_startup(self, ag) -> None:
        w = self.world
        rng = w.rng
        # 已经在经营（或正在筹建）自己的店就不再创业
        if any(b.owner == ag.id and b.status == "construction" for b in w.buildings.values()):
            return
        if any(biz.owner == ag.id and biz.status == "open" for biz in w.businesses.values()):
            return
        job = w.jobs.get(ag.job) if ag.job else None
        if job and job.elected:
            return
        drive = ag.ambition.get("business", 0) * 0.6 + ag.ambition.get("wealth", 0) * 0.2 + ag.p("O") * 0.2
        capital = ag.money + ag.deposit
        subsidy = w.policy("startup_subsidy")
        if drive < 0.55 or capital + subsidy < 6000:
            return
        # 越久没实现越想做
        days = w.day() - ag.arrived_day
        p = 0.012 * drive * (1 + days / 14) * (1.5 if any(g.get("investor") for g in ag.goals) else 1.0)
        if rng.random() > p:
            return
        plot = next((pid for pid, pl in w.plots.items() if not pl.get("used_by")), None)
        if plot is None:
            return
        if ag.skills.get("programming", 0) > 0.5:
            bp_key = "startup"
        elif ag.skills.get("cooking", 0) > 0.5:
            bp_key = rng.choice(["cafe2", "restaurant2"])
        elif ag.skills.get("sports", 0) > 0.6:
            bp_key = "gym2"
        else:
            bp_key = rng.choice(["startup", "cafe2", "restaurant2"])
        self.found(ag, bp_key, plot)

    def found(self, ag, bp_key: str, plot_id: str, name: str | None = None) -> Building | None:
        w = self.world
        rng = w.rng
        bp = w.blueprints.get(bp_key)
        pl = w.plots.get(plot_id)
        if bp is None or pl is None or pl.get("used_by"):
            return None
        eco = self.sim.economy
        invest = 5000.0
        # 资金：自有 + 创业补贴 + 必要时贷款
        if ag.money < invest:
            eco.withdraw(ag, invest - ag.money)
        sub = min(w.policy("startup_subsidy"), w.gov["treasury"] * 0.2)
        if sub > 0:
            eco.transfer("gov", f"agent:{ag.id}", sub, "创业补贴")
        if ag.money < invest:
            eco.lend(ag, round(invest - ag.money + 500, -2), "创业")
        if ag.money < invest:
            return None
        base = name or f"{rng.choice(STARTUP_NAMES.get(bp_key, ['新']))}{bp['name_suffix']}"
        bid = w.ids.next("b")
        facing = "S" if pl["z"] < 140 else "N"
        b = Building(id=bid, name=base, kind=bp["kind"], x=pl["x"], z=pl["z"], w=pl["w"] * 0.85, d=pl["d"] * 0.85,
                     h=bp.get("h", 10), facing=facing, capacity=bp.get("capacity", 10), hours=bp.get("hours"),
                     owner=ag.id, rent=bp.get("rent", 0.0), status="construction", built_day=w.day(),
                     ready_at=w.t + clock.MIN_PER_DAY * 2, plot=plot_id, style=rng.randrange(5))
        b.zone = w.zone_of(b.x, b.z)
        w.buildings[bid] = b
        pl["used_by"] = bid
        biz = Business(id=bid, name=base, owner=ag.id, cash=0.0, founded_day=w.day())
        w.businesses[bid] = biz
        # 施工费付给外部，剩余作为启动资金
        eco.transfer(f"agent:{ag.id}", "ext", invest * 0.5, "施工费")
        eco.transfer(f"agent:{ag.id}", f"biz:{bid}", invest * 0.5, "启动资金")
        if bp["kind"] == "office":
            biz.export_per_worker = 380 + ag.skills.get("programming", 0.3) * 250
            self._add_job(bid, {"title": "工程师", "wage": 220, "hours": [9, 18], "skill": "programming"})
            self._add_job(bid, {"title": "运营", "wage": 160, "hours": [9, 18]})
        elif bp["kind"] == "cafe":
            biz.prices = {"coffee": 16, "eat_out": 30}
            biz.cost_ratio = 0.35
            self._add_job(bid, {"title": "咖啡师", "wage": 115, "hours": [8, 16], "skill": "cooking"})
        elif bp["kind"] == "restaurant":
            biz.prices = {"eat_out": 34}
            biz.cost_ratio = 0.4
            self._add_job(bid, {"title": "厨师", "wage": 140, "hours": [10, 20], "skill": "cooking"})
        elif bp["kind"] == "gym":
            biz.prices = {"workout": 18}
            biz.cost_ratio = 0.15
            self._add_job(bid, {"title": "教练", "wage": 130, "hours": [9, 18], "skill": "sports"})
        elif bp["kind"] == "apartment":
            b.owner = ag.id
        biz.base_prices = dict(biz.prices)
        # 创业者辞去原工作，当老板
        old = w.jobs.get(ag.job) if ag.job else None
        if old and not old.elected:
            self.quit(ag, f"辞职创办{base}")
        if not old or not old.elected:
            self.assign(ag, bid, "老板")
            ag.occupation = f"{base}创始人"
        from ..agents.brain import nudge_emotion
        nudge_emotion(ag, 0.5, 0.4, "兴奋")
        ag.memory.add(w.t, f"我创办了「{base}」！正在施工，两天后开业。", 9, "event", place=bid)
        ag.goals = [g for g in ag.goals if g.get("kind") != "business"] + [{"text": f"把「{base}」经营好", "kind": "business"}]
        w.bus.emit("startup", f"{ag.name}创办「{base}」，新店开始施工", [ag.id], 8, bid, title=base)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{ag.name}创办{base}"})
        w.bus.send({"type": "building", "building": b.to_dict()})
        self.sim.media.create_info(f"{ag.name}要开一家叫「{base}」的新店", ag.id, [ag.id], 0.5, True, seed_holders=[ag.id])
        return b

    def build_public(self, bp_key: str, name: str) -> Building | None:
        """政府出资建设（如公寓）。"""
        w = self.world
        plot = next((pid for pid, pl in w.plots.items() if not pl.get("used_by")), None)
        bp = w.blueprints.get(bp_key)
        if plot is None or bp is None:
            return None
        cost = 12000.0
        if not self.sim.economy.transfer("gov", "ext", cost, f"建设{name}"):
            return None
        pl = w.plots[plot]
        bid = w.ids.next("b")
        b = Building(id=bid, name=name, kind=bp["kind"], x=pl["x"], z=pl["z"], w=pl["w"] * 0.85, d=pl["d"] * 0.85,
                     h=bp.get("h", 10), facing="S" if pl["z"] < 140 else "N", capacity=bp.get("capacity", 8),
                     hours=bp.get("hours"), owner="gov", rent=bp.get("rent", 0.0), status="construction",
                     built_day=w.day(), ready_at=w.t + clock.MIN_PER_DAY * 3, plot=plot, style=w.rng.randrange(5))
        b.zone = w.zone_of(b.x, b.z)
        w.buildings[bid] = b
        pl["used_by"] = bid
        w.bus.emit("construction_start", f"镇政府开工建设{name}", [], 6, bid, title=name)
        w.bus.send({"type": "building", "building": b.to_dict()})
        return b

    def housing_capacity(self) -> tuple[int, int]:
        w = self.world
        cap = sum(b.capacity for b in w.buildings.values() if b.kind in ("apartment", "house") and b.status == "open")
        used = sum(1 for a in w.living() if a.home)
        return cap, used

    def find_home(self, agent) -> str | None:
        w = self.world
        best = None
        for b in w.buildings.values():
            if b.kind not in ("apartment", "house") or b.status != "open":
                continue
            occ = sum(1 for a in w.living() if a.home == b.id)
            if occ >= b.capacity:
                continue
            if b.kind == "house" and b.owner not in ("gov", None, "ext"):
                continue
            if b.kind == "house" and occ > 0:
                continue
            score = -b.rent + w.rng.random() * 50
            if best is None or score > best[0]:
                best = (score, b.id)
        return best[1] if best else None

    def wage_avg(self) -> float:
        w = self.world
        ws = [j.wage for j in w.jobs.values() if j.holder and not j.volunteer and j.title != "老板"]
        return round(sum(ws) / len(ws), 1) if ws else 0.0

    def unemployment(self) -> float:
        w = self.world
        labor = [a for a in w.adults() if a.age < 65 and a.occupation not in ("学生", "退休")]
        if not labor:
            return 0.0
        jobless = [a for a in labor if a.job is None and a.followers < 800]
        return round(len(jobless) / len(labor), 3)


def clamp01(x):
    return clamp(x, 0, 1)
