"""统计：GDP、失业率、基尼系数、幸福度、人口等时间序列。"""
from __future__ import annotations

from ..engine import clock


class Stats:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    def snapshot(self, day: int) -> dict:
        w = self.world
        eco, jobs = self.sim.economy, self.sim.jobs
        living = w.living()
        adults = w.adults()
        c = w.counters
        gdp = c.get("consumption", 0.0) + c.get("wages", 0.0) * 0.5 + sum(b.revenue_hist[-1] if b.revenue_hist else 0 for b in w.businesses.values()) * 0.5
        rels = [rl for a in living for rl in a.rel.values()]
        friends = sum(1 for rl in rels if rl.tag in ("朋友", "挚友", "恋人", "配偶")) // 2
        ok, diff = eco.audit()
        st = {
            "day": day + 1,
            "t": w.t,
            "population": len(living) + (self.sim.citizens.count() if getattr(self.sim, "citizens", None) else 0),
            "core_agents": len(living),
            "citizens": (self.sim.citizens.stats if getattr(self.sim, "citizens", None) else {}),
            "adults": len(adults),
            "children": sum(1 for a in living if a.stage == "child"),
            "gdp": round(gdp, 1),
            "consumption": round(c.get("consumption", 0.0), 1),
            "wages": round(c.get("wages", 0.0), 1),
            "unemployment": jobs.unemployment(),
            "avg_wage": jobs.wage_avg(),
            "gini": eco.gini(),
            "price_index": eco.price_index(),
            "treasury": round(w.gov["treasury"], 1),
            "happiness": round(sum(a.happiness for a in living) / len(living), 1) if living else 0,
            "health": round(sum(a.health for a in living) / len(living), 1) if living else 0,
            "avg_wealth": round(sum(a.money + a.deposit - a.loan for a in adults) / len(adults), 1) if adults else 0,
            "total_loans": round(sum(a.loan for a in living), 1),
            "businesses": sum(1 for b in w.businesses.values() if b.status == "open"),
            "orgs": sum(1 for o in w.orgs.values() if o.active),
            "friendships": friends,
            "couples": sum(1 for a in living if a.partner) // 2,
            "crime": c.get("crime", 0),
            "rumors": c.get("rumors", 0),
            "posts": sum(1 for p in w.posts if clock.day_index(p["t"]) == day),
            "approval": w.gov.get("approval", 50),
            "attractiveness": w.meta.get("attractiveness", 0),
            "money_ok": ok,
            "money_diff": diff,
            "llm_tokens": self.sim.llm.tokens_today,
        }
        w.stats.append(st)
        if len(w.stats) > 400:
            w.stats = w.stats[-365:]
        w.bus.send({"type": "stats", "stats": st})
        # 清零当日计数
        for k in ("consumption", "wages", "crime", "rumors", "tx_count", "tx_volume", "rent_default", "patrols"):
            c[k] = 0
        return st

    def view(self) -> dict:
        w = self.world
        eco = self.sim.economy
        wealth = sorted(((a.name, round(a.money + a.deposit - a.loan)) for a in w.adults()), key=lambda x: -x[1])
        biz = [{"id": b.id, "name": b.name, "owner": w.name_of(b.owner), "cash": round(b.cash), "status": b.status,
                "week": round(b.sales_week), "hist": b.revenue_hist[-14:], "prices": b.prices,
                "staff": sum(1 for j in w.jobs.values() if j.building == b.id and j.holder)} for b in w.businesses.values()]
        jobs = [{"title": j.title, "place": w.buildings[j.building].name if j.building in w.buildings else j.building,
                 "wage": j.wage, "holder": w.name_of(j.holder) if j.holder else None, "public": j.public}
                for j in w.jobs.values() if w.buildings.get(j.building) and w.buildings[j.building].status != "closed"]
        return {"series": w.stats[-120:], "wealth": wealth, "businesses": biz, "jobs": jobs,
                "gini": eco.gini(), "price_index": eco.price_index(),
                "money_total": w.money_total, "llm": self.sim.llm.status(), "trends": list(w.trends.values())}
