"""随机事件库 + AI 导演 + 天气。"""
from __future__ import annotations

import logging

import yaml

from ..engine import clock
from ..engine.util import clamp, weighted_choice

log = logging.getLogger("town.events_sys")

# 季节天气概率
SEASON_WEATHER = [
    {"sunny": 4, "cloudy": 3, "rain": 3, "fog": 1},
    {"sunny": 6, "cloudy": 2, "rain": 2, "storm": 1},
    {"sunny": 4, "cloudy": 3, "rain": 2, "fog": 2},
    {"sunny": 3, "cloudy": 3, "snow": 3, "fog": 1},
]
SEASON_TEMP = [(10, 22), (24, 34), (12, 24), (-4, 8)]


class RandomEvents:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world
        self.lib: list[dict] = []
        self.director_enabled = True
        path = self.world.content_dir / "events" / "random_events.yaml"
        if path.exists():
            with open(path, encoding="utf-8") as f:
                self.lib = (yaml.safe_load(f) or {}).get("events", [])

    # ------------------------------------------------------------ 天气 ----
    def update_weather(self) -> None:
        """每 3 小时更新一次天气（除非被事件锁定）。"""
        w = self.world
        rng = w.rng
        s = clock.season(w.t)
        lock = w.weather.get("lock_until", 0)
        h = clock.hour(w.t)
        lo, hi = SEASON_TEMP[s]
        daily = lo + (hi - lo) * (0.5 + 0.5 * __import__("math").sin((h - 9) / 24 * 6.283))
        if w.t < lock:
            w.weather["temp"] = round(w.weather.get("forced_temp", daily), 1)
            return
        prev = w.weather.get("kind", "sunny")
        table = SEASON_WEATHER[s]
        # 天气有惯性
        if rng.random() < 0.6 and prev in table:
            kind = prev
        else:
            kind = weighted_choice(rng, list(table.keys()), list(table.values()))
        cloud = {"sunny": 0.15, "cloudy": 0.65, "rain": 0.85, "storm": 1.0, "snow": 0.8, "fog": 0.7}[kind]
        wind = {"sunny": 0.2, "cloudy": 0.35, "rain": 0.5, "storm": 1.0, "snow": 0.4, "fog": 0.05}[kind]
        temp = daily - (3 if kind in ("rain", "storm") else 0)
        changed = kind != prev
        w.weather = {"kind": kind, "temp": round(temp, 1), "wind": wind, "cloud": cloud}
        if changed:
            names = {"sunny": "晴", "cloudy": "多云", "rain": "下雨", "storm": "暴雨", "snow": "下雪", "fog": "起雾"}
            w.bus.emit("weather", f"天气转为{names[kind]}", [], 2)
            w.bus.send({"type": "weather", "weather": w.weather})

    def set_weather(self, kind: str, hours: float, temp: float | None = None) -> None:
        w = self.world
        cloud = {"sunny": 0.15, "cloudy": 0.65, "rain": 0.85, "storm": 1.0, "snow": 0.8, "fog": 0.7}.get(kind, 0.3)
        wind = {"sunny": 0.2, "cloudy": 0.35, "rain": 0.5, "storm": 1.0, "snow": 0.4, "fog": 0.05}.get(kind, 0.2)
        w.weather = {"kind": kind, "temp": temp if temp is not None else w.weather.get("temp", 18), "wind": wind, "cloud": cloud,
                     "lock_until": w.t + hours * 60}
        if temp is not None:
            w.weather["forced_temp"] = temp
        w.bus.send({"type": "weather", "weather": w.weather})

    # ------------------------------------------------------------ 导演 ----
    def boredom(self) -> float:
        """最近 2 天重要事件越少越无聊。"""
        w = self.world
        since = w.t - clock.MIN_PER_DAY * 2
        score = sum(e.importance for e in w.bus.recent if e.t >= since and e.importance >= 6)
        return clamp(1 - score / 40, 0, 1)

    def daily(self) -> None:
        w = self.world
        # 清理过期效果
        w.effects = [e for e in w.effects if e.get("until", 0) > w.t]
        for b in w.buildings.values():
            if b.status == "closed" and b.id in w.meta.get("temp_closed", {}) and w.t >= w.meta["temp_closed"][b.id]:
                b.status = "open"
                w.meta["temp_closed"].pop(b.id)
                w.bus.send({"type": "building", "building": b.to_dict()})
        if not self.director_enabled:
            return
        p = 0.12 + self.boredom() * 0.45
        if w.rng.random() < p:
            self.trigger_random()

    def hourly(self) -> None:
        w = self.world
        tc = w.meta.get("temp_closed", {})
        for bid, until in list(tc.items()):
            if w.t >= until and bid in w.buildings:
                w.buildings[bid].status = "open"
                tc.pop(bid)
                w.bus.send({"type": "building", "building": w.buildings[bid].to_dict()})

    def trigger_random(self) -> dict | None:
        w = self.world
        day = w.day()
        s = clock.season(w.t)
        cds = w.meta.setdefault("event_cd", {})
        pool = []
        for ev in self.lib:
            if day < ev.get("min_day", 0):
                continue
            if "season" in ev and s not in ev["season"]:
                continue
            if day < cds.get(ev["id"], -999):
                continue
            pool.append(ev)
        if not pool:
            return None
        ev = weighted_choice(w.rng, pool, [e.get("weight", 1) for e in pool])
        self.trigger(ev["id"])
        return ev

    def trigger(self, eid: str) -> bool:
        w = self.world
        ev = next((e for e in self.lib if e["id"] == eid), None)
        if ev is None:
            return False
        cds = w.meta.setdefault("event_cd", {})
        cds[eid] = w.day() + ev.get("cooldown", 5)
        eff = ev.get("effect", {})
        if "weather" in eff:
            self.set_weather(eff["weather"], eff.get("hours", 8), eff.get("temp"))
        kind = eff.get("kind")
        if kind == "epidemic":
            w.effects.append({"kind": "epidemic", "until": w.t + eff.get("days", 3) * clock.MIN_PER_DAY, "name": ev["name"]})
            for a in w.living():
                if w.rng.random() < 0.25:
                    a.sick = True
        elif kind in ("recession", "boom"):
            w.effects.append({"kind": kind, "until": w.t + eff.get("days", 3) * clock.MIN_PER_DAY, "name": ev["name"]})
            tech = w.businesses.get("tech")
            if tech:
                tech.export_per_worker *= 0.55 if kind == "recession" else 1.5
                w.meta.setdefault("restore", []).append({"at": w.t + eff.get("days", 3) * clock.MIN_PER_DAY, "biz": "tech",
                                                         "field": "export_per_worker", "factor": 1 / (0.55 if kind == "recession" else 1.5)})
        elif kind == "new_company":
            self._new_company()
        elif kind == "outage":
            tc = w.meta.setdefault("temp_closed", {})
            for bid in eff.get("buildings", []):
                if bid in w.buildings and w.buildings[bid].status == "open":
                    w.buildings[bid].status = "closed"
                    tc[bid] = w.t + eff.get("hours", 4) * 60
                    w.bus.send({"type": "building", "building": w.buildings[bid].to_dict()})
        elif kind == "fire":
            bid = eff.get("building")
            if bid in w.buildings and w.buildings[bid].status == "open":
                w.buildings[bid].status = "closed"
                w.meta.setdefault("temp_closed", {})[bid] = w.t + eff.get("hours", 12) * 60
                w.bus.send({"type": "building", "building": w.buildings[bid].to_dict()})
                w.effects.append({"kind": "fire", "building": bid, "until": w.t + 120})
        elif kind == "donation":
            self.sim.economy.transfer("ext", "gov", eff.get("amount", 5000), "匿名捐款")
        if "gathering" in eff:
            g = eff["gathering"]
            t0 = clock.next_time_of_day(w.t + 60, g.get("hour", 15))
            self.sim.society.schedule_gathering(g.get("kind", "event"), g["label"], g["place"], t0, g.get("minutes", 120),
                                                text=f"{g['label']}在{w.buildings[g['place']].name}举行")
        if "info" in eff:
            self.sim.media.create_info(eff["info"], None, [], eff.get("valence", 0), True,
                                       seed_holders=[a.id for a in w.rng.sample(w.living(), min(2, len(w.living())))])
        if eff.get("fame_boost"):
            for a in w.living():
                if a.followers > 300:
                    a.followers += eff["fame_boost"] // 3
        w.bus.emit("random", ev["text"], [], ev.get("importance", 6), title=ev["name"], event_id=eid)
        w.history.append({"t": w.t, "day": w.day(), "text": ev["name"]})
        # 让所有人知道（新闻级）
        info = self.sim.media.create_info(ev["text"], None, [], 0, True)
        for a in w.living():
            if w.rng.random() < 0.5:
                self.sim.media._learn(a, info)
        return True

    def _new_company(self) -> None:
        w = self.world
        # 空地上盖一座外资办公楼，开放 3 个岗位
        plot = next((pid for pid, pl in w.plots.items() if not pl.get("used_by")), None)
        if plot is None:
            return
        from ..engine.world import Building, Business
        pl = w.plots[plot]
        bid = w.ids.next("b")
        name = w.rng.choice(["远航数据", "云帆科技", "极光传媒", "蓝鲸物流"]) + "星湾办事处"
        b = Building(id=bid, name=name, kind="office", x=pl["x"], z=pl["z"], w=pl["w"] * 0.85, d=pl["d"] * 0.85, h=26,
                     facing="S" if pl["z"] < 140 else "N", capacity=15, hours=[9, 19], owner="ext", status="construction",
                     built_day=w.day(), ready_at=w.t + clock.MIN_PER_DAY * 2, plot=plot, style=w.rng.randrange(5))
        b.zone = w.zone_of(b.x, b.z)
        w.buildings[bid] = b
        pl["used_by"] = bid
        biz = Business(id=bid, name=name, owner="ext", cash=0.0, export_per_worker=420, founded_day=w.day())
        w.businesses[bid] = biz
        self.sim.economy.transfer("ext", f"biz:{bid}", 20000, "外部投资")
        for title, wage in (("工程师", 240), ("运营专员", 170), ("行政", 140)):
            self.sim.jobs._add_job(bid, {"title": title, "wage": wage, "hours": [9, 18]})
        w.bus.send({"type": "building", "building": b.to_dict()})

    def restore_tick(self) -> None:
        w = self.world
        keep = []
        for r in w.meta.get("restore", []):
            if w.t >= r["at"]:
                biz = w.businesses.get(r["biz"])
                if biz:
                    setattr(biz, r["field"], getattr(biz, r["field"]) * r["factor"])
            else:
                keep.append(r)
        w.meta["restore"] = keep

    def catalog(self) -> list[dict]:
        return [{"id": e["id"], "name": e["name"], "text": e["text"]} for e in self.lib]
