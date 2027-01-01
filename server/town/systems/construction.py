"""AI 自主建设（v7）：城市由居民自己建设。

四条建设渠道（每天评估一次，全部走 economy.transfer，货币守恒）：
1. 开发商：无房市民多 → 有经商野心的富裕 AI 居民出资盖住宅楼，建成后当业主收房租；没有合适人选时由外部地产商出资。
2. 企业家：市民失业率高 → AI 居民 / 外部资本投资写字楼，提供岗位。
3. 市民请愿：公共需求缺口（医疗 / 教育 / 绿地 / 托育 / 休闲）→ 发起请愿，市民每天签名；
   签名达标后提交议会（全体核心居民 + 市民投票），通过后由财政出资，财政不足时市民众筹。
4. 新片区：空地用尽 → 议会表决开辟新片区（修路划地）。
主人公可以签名、捐款（petition_sign / petition_donate）。
施工：建筑按工期从地基逐步长高（building.ext.progress，客户端按进度显示）。
"""
from __future__ import annotations

import logging

from ..core.system import System
from ..engine import clock
from ..engine.util import dist
from ..engine.world import Business

log = logging.getLogger("town.construction")

# 请愿需求 → 可建设施（名字模板、造价、工期、市民岗位）
PETITIONS = {
    "health": {"kind": "clinic", "name": "社区卫生服务中心", "cost": 60000, "days": 8, "jobs": 15, "text": "看病要排好久的队"},
    "childcare": {"kind": "kindergarten", "name": "阳光幼儿园", "cost": 40000, "days": 6, "jobs": 10, "text": "孩子没地方上幼儿园"},
    "education": {"kind": "library", "name": "社区图书室", "cost": 35000, "days": 6, "jobs": 6, "text": "想有个安静读书的地方"},
    "green": {"kind": "pocket_park", "name": "街心花园", "cost": 15000, "days": 4, "jobs": 2, "text": "楼下没地方散步"},
    "leisure": {"kind": "sports_court", "name": "全民健身广场", "cost": 18000, "days": 4, "jobs": 2, "text": "下班后没地方锻炼"},
    "transit": {"kind": "bus_stop", "name": "新公交站", "cost": 8000, "days": 2, "jobs": 0, "text": "出门坐车太远了"},
}
TOWER_NAMES = ["星河湾", "锦绣园", "翠湖居", "阳光城", "云顶苑", "湾畔花园", "江景豪庭", "悦府", "和园", "青枫里"]
OFFICE_NAMES = ["科创大厦", "未来中心", "星湾国际", "汇智大厦", "数字港", "创新工场"]


class ConstructionSystem(System):
    id, order, version = "construction", 225, 1
    requires = ("city_growth",)

    def __init__(self, sim):
        super().__init__(sim)
        self.d: dict = {"petitions": [], "sites": [], "log": [], "seq": 0}

    def save(self):
        return self.d

    def load(self, data, version):
        self.d = {**{"petitions": [], "sites": [], "log": [], "seq": 0}, **(data or {})}

    # ------------------------------------------------------------ 工具 ----
    def _note(self, text: str, kind: str = "build", place: str | None = None) -> None:
        from .city import timeline

        self.d["log"].append({"t": self.world.t, "day": self.world.day() + 1, "text": text, "kind": kind})
        self.d["log"] = self.d["log"][-120:]
        timeline(self.sim, text, kind, place)

    def _free_plot(self, prefer: str | None = None, near=None) -> str | None:
        w = self.world
        free = [pid for pid, pl in w.plots.items() if not pl.get("used_by")]
        if not free:
            return None
        if prefer:
            pf = [p for p in free if w.plots[p].get("district") == prefer]
            if pf:
                free = pf
        if near is not None:
            free.sort(key=lambda p: dist((w.plots[p]["x"], w.plots[p]["z"]), near))
        return free[0]

    def _cit(self):
        return self.sim.citizens

    # ------------------------------------------------------------ 每日评估 ----
    def on_day(self):
        cs = self._cit()
        if cs is None:
            return
        st = cs.stats or {}
        self._progress_sites()
        self._developer(st)
        self._entrepreneur(st)
        self._petitions()
        self._land()

    def _developer(self, st: dict) -> None:
        w = self.world
        homeless = int(st.get("homeless", 0))
        if homeless < 30 or any(s["kind"] == "apartment" and s["status"] == "building" for s in self.d["sites"]):
            return
        plot = self._free_plot("north_residential")
        if plot is None:
            return
        cost = 80000.0
        devs = [a for a in w.adults() if not a.is_player and a.ambition.get("business", 0) > 0.4 and a.money + a.deposit > cost * 0.3 + 2000]
        dev = max(devs, key=lambda a: a.money + a.deposit) if devs else None
        name = f"{w.rng.choice(TOWER_NAMES)}{w.rng.choice(['', '二期', '三期'])}"
        units = min(200, max(80, homeless + 40))
        self._start_site("apartment", name, plot, cost, 7, owner=dev, units=units, rent=9, why=f"{homeless} 位市民还没有住处")

    def _entrepreneur(self, st: dict) -> None:
        w = self.world
        if float(st.get("unemployment", 0)) < 0.12 or any(s["kind"] == "office" and s["status"] == "building" for s in self.d["sites"]):
            return
        plot = self._free_plot("east_business") or self._free_plot()
        if plot is None:
            return
        ents = [a for a in w.adults() if not a.is_player and a.ambition.get("business", 0) > 0.5 and a.money + a.deposit > 20000]
        ent = w.rng.choice(ents) if ents else None
        jobs = min(120, max(40, int(st.get("unemployed", 0) * 0.7)))
        self._start_site("office", w.rng.choice(OFFICE_NAMES), plot, 70000.0, 8, owner=ent, jobs=jobs,
                         why=f"失业率 {float(st.get('unemployment', 0)) * 100:.0f}%")

    def _start_site(self, kind: str, name: str, plot: str, cost: float, days: int, owner=None, units: int = 0,
                    rent: float = 0.0, jobs: int = 0, why: str = "", public: bool = False) -> dict | None:
        w = self.world
        eco = self.sim.economy
        pl = w.plots[plot]
        who = owner.name if owner else ("镇政府" if public else "外地开发商")
        if owner is not None:
            share = cost * 0.3
            if owner.money < share:
                eco.withdraw(owner, share - owner.money)
            if not eco.transfer(f"agent:{owner.id}", "ext", share, f"投资建设{name}"):
                owner = None
                who = "外地开发商"
        elif public:
            if not eco.transfer("gov", "ext", cost, f"建设{name}"):
                return None
        h = {"apartment": 50 + w.rng.uniform(0, 30), "office": 60 + w.rng.uniform(0, 40)}.get(kind, 8.0)
        b = w.add_facility({"type": kind, "name": name, "x": pl["x"], "z": pl["z"], "w": pl["w"] * 0.85, "d": pl["d"] * 0.85, "h": round(h, 0),
                            "facing": pl.get("facing", "S"), "owner": owner.id if owner else ("gov" if public else "ext"),
                            "status": "construction", "built_day": w.day(), "ready_at": w.t + days * clock.MIN_PER_DAY, "plot": plot},
                           self.sim.content)
        b.ext.update({"progress": 0.0, "units": units, "cit_rent": rent, "cit_jobs": jobs, "builder": who})
        pl["used_by"] = b.id
        self.d["seq"] += 1
        site = {"id": f"site{self.d['seq']}", "building": b.id, "kind": kind, "name": name, "owner": owner.id if owner else None,
                "who": who, "cost": cost, "days": days, "start": w.t, "status": "building", "why": why}
        self.d["sites"].append(site)
        w.nav.invalidate()
        text = f"{who}投资 {cost / 10000:.0f} 万建设「{name}」" + (f"（{why}）" if why else "")
        w.bus.emit("construction_start", text, [owner.id] if owner else [], 7, b.id, title=name)
        w.bus.send({"type": "building", "building": b.to_dict()})
        self._note(text, "build", b.id)
        if owner is not None:
            owner.memory.add(w.t, f"我投资建设了「{name}」。{why}，这是个机会。", 8, "event", place=b.id)
            self.sim.media.create_info(f"{owner.name}在盖{name}", owner.id, [owner.id], 0.4, True, seed_holders=[owner.id])
        return site

    def _progress_sites(self) -> None:
        w = self.world
        for s in self.d["sites"]:
            if s["status"] != "building":
                continue
            b = w.buildings.get(s["building"])
            if b is None:
                s["status"] = "failed"
                continue
            p = min(1.0, (w.t - s["start"]) / (s["days"] * clock.MIN_PER_DAY))
            b.ext["progress"] = round(p, 3)
            if p >= 1.0 or b.status == "open":
                self._complete(s, b)
            else:
                w.bus.send({"type": "building", "building": b.to_dict()})

    def _complete(self, s: dict, b) -> None:
        w = self.world
        s["status"] = "done"
        b.status = "open"
        b.ext["progress"] = 1.0
        if b.kind not in ("apartment", "house", "villa", "pocket_park", "sports_court", "bus_stop", "park") and b.id not in w.businesses \
                and b.owner != "gov":
            w.businesses[b.id] = Business(id=b.id, name=b.name, owner=b.owner or "ext", cash=0.0, cost_ratio=0.3, founded_day=w.day())
        pk = PETITIONS.get(s.get("need", ""), {})
        if b.kind in ("clinic", "kindergarten", "library") and pk:
            for _ in range(2):
                self.sim.jobs._add_job(b.id, {"title": {"clinic": "医生", "kindergarten": "幼师", "library": "管理员"}[b.kind],
                                              "wage": 150, "hours": [8, 18]}, public=True)
        w.nav.invalidate()
        text = f"「{b.name}」竣工启用（{s['who']}建设）"
        w.bus.emit("construction", text, [s["owner"]] if s.get("owner") in w.agents else [], 8, b.id, title=b.name)
        w.bus.send({"type": "building", "building": b.to_dict()})
        w.history.append({"t": w.t, "day": w.day(), "text": text})
        self._note(text, "done", b.id)
        cs = self._cit()
        if cs:
            cs._rehouse()
            cs._rehire()
        self.sim.track("build_done")

    # ------------------------------------------------------------ 请愿 ----
    def _petitions(self) -> None:
        w = self.world
        from .city import _city

        demand = _city(self.sim).get("demand", {})
        cs = self._cit()
        adults = sum(1 for c in cs.cit.values() if c["age"] >= 18)
        need_sig = max(60, int(adults * 0.15))
        open_needs = {p["need"] for p in self.d["petitions"] if p["status"] in ("collecting", "voting", "funding")}
        # 新请愿：需求最高的公共缺口（每 3 天最多一个）
        if w.day() % 3 == 0 and len(open_needs) < 2:
            cands = sorted(((k, v) for k, v in demand.items() if k in PETITIONS and k not in open_needs), key=lambda kv: -kv[1])
            if cands and cands[0][1] > 0.2:
                self._new_petition(cands[0][0], need_sig)
        for p in self.d["petitions"]:
            if p["status"] == "collecting" and w.t - p["t"] > 14 * clock.MIN_PER_DAY:
                p["status"] = "expired"
            elif p["status"] == "collecting":
                gain = cs.sign(int(w.rng.uniform(0.02, 0.06) * adults * (1 + float(demand.get(p["need"], 0)))))
                p["signatures"] = min(adults, p["signatures"] + gain)
                if p["signatures"] >= p["need_sig"]:
                    self._to_council(p)
            elif p["status"] == "funding":
                self._fund(p)

    def _new_petition(self, need: str, need_sig: int) -> dict:
        w = self.world
        spec = PETITIONS[need]
        cs = self._cit()
        starter = w.rng.choice([c for c in cs.cit.values() if c["age"] >= 18]) if cs.cit else None
        self.d["seq"] += 1
        p = {"id": f"pt{self.d['seq']}", "need": need, "title": f"建设{spec['name']}", "kind": spec["kind"], "cost": spec["cost"],
             "days": spec["days"], "reason": spec["text"], "starter": starter["name"] if starter else "市民",
             "signatures": 1, "need_sig": need_sig, "status": "collecting", "t": w.t, "raised": 0.0, "player_signed": False}
        self.d["petitions"].append(p)
        self.d["petitions"] = self.d["petitions"][-30:]
        text = f"市民{p['starter']}发起请愿「{p['title']}」：{spec['text']}"
        w.bus.emit("petition", text, [], 6, "cityhall", title=p["title"])
        self._note(text, "petition")
        return p

    def _to_council(self, p: dict) -> None:
        w = self.world
        p["status"] = "voting"
        proposer = w.agents.get(w.gov.get("mayor")) or next(iter(w.adults()), None)
        prop = {"id": w.ids.next("p"), "key": f"petition:{p['id']}", "title": f"{p['title']}（{p['signatures']} 人联名）",
                "param": None, "value": None, "lean": -0.3, "proposer": proposer.id if proposer else "",
                "t": w.t, "deadline": w.t + clock.MIN_PER_DAY, "votes": {}, "status": "voting", "petition": p["id"]}
        w.gov["proposals"].append(prop)
        w.bus.emit("proposal", f"请愿「{p['title']}」签名达标，提交议会表决（明天出结果）", [], 7, "cityhall", title=p["title"])

    def _fund(self, p: dict) -> None:
        w = self.world
        eco = self.sim.economy
        left = p["cost"] - p["raised"]
        # 财政出一部分（保留储备），不足部分市民众筹
        reserve = 10000 + self.sim.citizens.total() * 5
        can = max(0.0, min(left, w.gov["treasury"] - reserve))
        if can > 0:
            p["raised"] += can
            p["gov_paid"] = p.get("gov_paid", 0.0) + can
        left = p["cost"] - p["raised"]
        if left > 0:
            got = self.sim.citizens.crowdfund(min(left, 12000), f"众筹：{p['title']}")
            p["raised"] += got
            p["crowd"] = p.get("crowd", 0.0) + got
        if p["raised"] >= p["cost"] - 1:
            plot = self._free_plot(near=(0, 0))
            if plot is None:
                return
            # 已筹资金（财政部分尚在财政账户，众筹部分已进财政）一并支付施工
            if not eco.transfer("gov", "ext", p["cost"], f"建设{p['title']}"):
                return
            site = self._start_site(p["kind"], PETITIONS[p["need"]]["name"], plot, p["cost"], p["days"],
                                    jobs=PETITIONS[p["need"]]["jobs"], public=False, why=f"{p['signatures']} 位市民联名请愿")
            if site:
                b = self.world.buildings[site["building"]]
                b.owner = "gov"
                site["who"] = "镇政府（市民众筹）" if p.get("crowd") else "镇政府"
                site["need"] = p["need"]
                p["status"] = "building"
                p["site"] = site["id"]

    # ------------------------------------------------------------ 新片区 ----
    def _land(self) -> None:
        w = self.world
        free = sum(1 for pl in w.plots.values() if not pl.get("used_by"))
        if free > 1 or any(pr.get("district") and pr["status"] == "voting" for pr in w.gov["proposals"]):
            return
        used = {d["id"] for d in w.meta.get("districts", [])}
        tpl = next((t for t in self.sim.content.district_templates.values() if t["id"] not in used), None)
        if tpl is None or w.day() % 5:
            return
        proposer = w.agents.get(w.gov.get("mayor")) or next(iter(w.adults()), None)
        prop = {"id": w.ids.next("p"), "key": f"district:{tpl['id']}", "title": f"开辟新片区「{tpl['name']}」（道路投资 {tpl.get('road_cost', 20000):,}）",
                "param": None, "value": None, "lean": 0.1, "proposer": proposer.id if proposer else "", "t": w.t,
                "deadline": w.t + clock.MIN_PER_DAY, "votes": {}, "status": "voting", "district": tpl["id"]}
        w.gov["proposals"].append(prop)
        w.bus.emit("proposal", f"城市用地紧张，议会将表决{prop['title']}", [], 7, "cityhall")

    def on_vote(self, prop: dict, passed: bool) -> None:
        w = self.world
        if prop.get("petition"):
            p = next((x for x in self.d["petitions"] if x["id"] == prop["petition"]), None)
            if p:
                p["status"] = "funding" if passed else "rejected"
                self._note(f"请愿「{p['title']}」{'获议会通过，开始筹资' if passed else '未获通过'}（{prop.get('result', '')}）", "petition")
                if passed:
                    self._fund(p)
        elif prop.get("district") and passed:
            tpl = self.sim.content.district_templates.get(prop["district"])
            growth = self.sim.systems.get("city_growth")
            if tpl and growth and w.gov["treasury"] > float(tpl.get("road_cost", 20000)):
                self.sim.economy.transfer("gov", "ext", float(tpl.get("road_cost", 20000)), f"{tpl['name']}道路与管网")
                growth.open_district(tpl)
                self._note(f"议会通过：开辟新片区「{tpl['name']}」", "district")

    # ------------------------------------------------------------ 主人公参与 ----
    def sign(self, pid: str) -> dict:
        p = next((x for x in self.d["petitions"] if x["id"] == pid), None)
        if p is None or p["status"] != "collecting":
            return {"ok": False, "error": "这份请愿已经结束了"}
        if p["player_signed"]:
            return {"ok": False, "error": "你已经签过名了"}
        p["player_signed"] = True
        p["signatures"] += 1
        self.sim.track("petition")
        if p["signatures"] >= p["need_sig"]:
            self._to_council(p)
        return {"ok": True, "text": f"你在「{p['title']}」上签了名（{p['signatures']}/{p['need_sig']}）"}

    def donate(self, pid: str, amount: float) -> dict:
        ps = self.sim.player_sys
        a = ps.player if ps else None
        p = next((x for x in self.d["petitions"] if x["id"] == pid), None)
        if a is None or p is None or p["status"] not in ("collecting", "voting", "funding"):
            return {"ok": False, "error": "现在不能捐款"}
        amount = max(1.0, min(float(amount), a.money))
        if not self.sim.economy.transfer(f"agent:{a.id}", "gov", amount, f"捐款：{p['title']}"):
            return {"ok": False, "error": "钱不够"}
        p["raised"] += amount
        p["player_donated"] = p.get("player_donated", 0.0) + amount
        a.reputation = min(100.0, a.reputation + amount / 500)
        self.sim.track("donate", amount)
        if p["status"] == "funding":
            self._fund(p)
        return {"ok": True, "text": f"为「{p['title']}」捐款 {amount:.0f} 镇币，谢谢你！"}

    # ------------------------------------------------------------ 视图 ----
    def view(self, name, args):
        if name == "overview":
            w = self.world
            cs = self._cit()
            sites = []
            for s in self.d["sites"][-20:]:
                b = w.buildings.get(s["building"])
                sites.append({**s, "progress": float(b.ext.get("progress", 1.0)) if b else 1.0,
                              "owner_name": w.name_of(s["owner"]) if s.get("owner") else s["who"]})
            return {"petitions": self.d["petitions"][-12:][::-1], "sites": sites[::-1], "log": self.d["log"][-30:][::-1],
                    "citizens": cs.stats if cs else {}, "free_plots": sum(1 for pl in w.plots.values() if not pl.get("used_by"))}
        return None

    def command(self, client, msg):
        t = msg.get("type")
        if t == "petition_sign":
            return self.sign(str(msg.get("id", "")))
        if t == "petition_donate":
            return self.donate(str(msg.get("id", "")), float(msg.get("amount", 100) or 100))
        return None
