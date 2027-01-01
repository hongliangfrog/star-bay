"""城市自我进化（v8）：大模型驱动的「星湾城市规划院」。

每隔 N 天召开一次规划会议：
  1. 汇总城市状态（人口、经济、需求缺口、财政、地块、在建工程、已有设施、科技、市民建议、上期规划）；
  2. 大模型（evolve.md）提出方案：新建项目（从已解锁的设施类型中选，自由命名 / 楼高 / 配色 / 外观描述）、
     升级一栋建筑（加高、改名）、发明一项科技（效果为白名单组合）、调整一项政策（提交议会表决）、开辟新片区（程序化生成）；
  3. 服务器逐项校验（类型、预算、地块、数值上限）后执行；大模型不可用时由规则规划器兜底，城市照样进化。
繁荣度 = f(人口、GDP、建筑、高楼、未来设施、科技、幸福度)；达到阈值进入下一纪元（只升不降），解锁更未来的设施。
所有资金流动走 economy.transfer（公共项目：财政 → 外部；私人项目：外部资本 / AI 居民出资），货币守恒。
推送：evolution_event（会议纪要、纪元跃迁）；视图 evolution.overview。
"""
from __future__ import annotations

import json
import logging
import math

import yaml

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp, dist
from ..engine.world import Business

log = logging.getLogger("town.evolution")


class EvolutionSystem(System):
    id, order, version = "evolution", 240, 1
    requires = ("construction", "city_growth")

    def __init__(self, sim):
        super().__init__(sim)
        p = sim.content.dir / "city" / "evolution.yaml"
        self.cfg: dict = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        self.d: dict = self._blank()
        self._busy = False

    @staticmethod
    def _blank() -> dict:
        return {"era": 0, "score": 0.0, "councils": [], "techs": [], "suggestions": [], "last_day": -99, "expansions": 0,
                "effects": {}, "score_hist": []}

    def save(self):
        return self.d

    def load(self, data, version):
        self.d = {**self._blank(), **(data or {})}

    # ------------------------------------------------------------ 繁荣度 / 纪元 ----
    def eras(self) -> list:
        return self.cfg.get("eras", [{"id": 0, "name": "小镇", "score": 0}])

    def era_info(self, i: int | None = None) -> dict:
        e = self.eras()
        i = self.d["era"] if i is None else i
        return e[min(i, len(e) - 1)]

    def compute_score(self) -> float:
        w = self.world
        cs = self.sim.citizens
        pop = cs.total() if cs else len(w.living())
        st = w.stats[-1] if w.stats else {}
        blds = [b for b in w.buildings.values() if b.status == "open"]
        tall = sum(1 for b in blds if b.h >= 50)
        future = sum(1 for b in blds if self.cfg.get("catalog", {}).get(b.kind, {}).get("era", 0) >= 1)
        gdp = float(st.get("gdp", 0))
        happy = float((cs.stats or {}).get("happiness", st.get("happiness", 55))) if cs else float(st.get("happiness", 55))
        score = (pop / 25.0 + math.sqrt(max(0.0, gdp)) / 4.0 + len(blds) * 0.4 + tall * 1.5 + future * 6.0
                 + len(self.d["techs"]) * 5.0 + (happy - 50) * 0.5 + self.d["expansions"] * 8.0)
        return round(max(0.0, score), 1)

    def _update_era(self) -> None:
        w = self.world
        self.d["score"] = self.compute_score()
        if not self.d["score_hist"]:
            # 1.2：第一次评估时按开局分数直接定纪元，不播报（试玩：新玩家第 1 天一分钟内弹「迈入新纪元·繁华都市」，
            # 还给全镇写记忆、排庆典）。之后的升级照常播报。
            eras = self.eras()
            while self.d["era"] + 1 < len(eras) and self.d["score"] >= float(eras[self.d["era"] + 1]["score"]):
                self.d["era"] += 1
        self.d["score_hist"].append({"day": w.day(), "score": self.d["score"]})
        self.d["score_hist"] = self.d["score_hist"][-90:]
        eras = self.eras()
        while self.d["era"] + 1 < len(eras) and self.d["score"] >= float(eras[self.d["era"] + 1]["score"]):
            self.d["era"] += 1
            e = eras[self.d["era"]]
            text = f"星湾迈入新纪元「{e['name']}」！{e.get('text', '')}"
            w.bus.emit("city.era", text, [], 10, "plaza", title=e["name"])
            w.history.append({"t": w.t, "day": w.day(), "text": f"纪元：{e['name']}"})
            from .city import timeline

            timeline(self.sim, f"迈入新纪元「{e['name']}」", "era")
            w.bus.send({"type": "evolution_event", "kind": "era", "era": self.d["era"], "name": e["name"], "text": text,
                        "color": e.get("color", "#ffffff")})
            for a in w.living():
                a.memory.add(w.t, f"星湾进入了「{e['name']}」时代，{e.get('text', '')}", 7, "news")
            self.sim.society.schedule_gathering("festival", f"{e['name']}庆典", "plaza", clock.next_time_of_day(w.t + 120, 18.0), 180,
                                                text=f"庆祝星湾迈入{e['name']}")

    # ------------------------------------------------------------ 生命周期 ----
    def on_day(self):
        w = self.world
        self._update_era()
        every = int(self.cfg.get("council_every_days", 2))
        if w.day() - self.d["last_day"] >= every and not self._busy:
            self.d["last_day"] = w.day()
            self.convene()

    def on_hour(self):
        # 游戏刚开始时尽快开第一次会（第 1 天上午）
        w = self.world
        if self.d["last_day"] < 0 and clock.hour(w.t) >= float(self.cfg.get("council_hour", 10)) and not self._busy:
            self.d["last_day"] = w.day()
            self._update_era()
            self.convene()

    # ------------------------------------------------------------ 会议 ----
    def convene(self) -> None:
        """召开规划会议：大模型可用时异步生成方案，否则规则规划器立即给出方案。"""
        ctx = self._context()
        if self.sim.llm.available(self.world.speed):
            self._busy = True
            self.sim._spawn(self._llm_council(ctx))
        else:
            self._execute(self._rule_plan(ctx), ctx, source="rule")

    async def _llm_council(self, ctx: dict) -> None:
        try:
            sys, user = self.sim.prompts.render("evolve", **ctx["prompt"])
            data = await self.sim.llm.chat_json(sys, user, "large", 1400, 0.9,
                                                validate=lambda d: isinstance(d.get("projects"), list))
            if data:
                self._execute(data, ctx, source="llm")
            else:
                self._execute(self._rule_plan(ctx), ctx, source="rule")
        except Exception:
            log.exception("规划会议失败，改用规则规划")
            self._execute(self._rule_plan(ctx), ctx, source="rule")
        finally:
            self._busy = False

    def _catalog(self) -> dict:
        """已解锁的设施类型（纪元 ≤ 当前纪元，且设施类型存在）。"""
        ft = self.sim.content.facility_types
        return {k: v for k, v in self.cfg.get("catalog", {}).items() if int(v.get("era", 0)) <= self.d["era"] and k in ft}

    def _budget(self) -> float:
        w = self.world
        cs = self.sim.citizens
        reserve = 10000 + (cs.total() if cs else 50) * float(self.cfg.get("reserve_per_capita", 6))
        return max(0.0, w.gov["treasury"] - reserve)

    def _context(self) -> dict:
        w = self.world
        from .city import _city

        c = _city(self.sim)
        cs = self.sim.citizens
        cst = cs.stats if cs else {}
        st = w.stats[-1] if w.stats else {}
        cat = self._catalog()
        eras = self.eras()
        nxt = eras[self.d["era"] + 1] if self.d["era"] + 1 < len(eras) else None
        free = [pid for pid, pl in w.plots.items() if not pl.get("used_by")]
        cons = self.sim.systems.get("construction")
        sites = [s for s in (cons.d["sites"] if cons else []) if s["status"] == "building"]
        kinds: dict[str, int] = {}
        for b in w.buildings.values():
            if b.status == "open":
                kinds[b.kind] = kinds.get(b.kind, 0) + 1
        upg = sorted((b for b in w.buildings.values() if b.status == "open" and b.kind in ("apartment", "office", "eco_tower",
                                                                                       "innovation_hub", "ai_lab")
                      and b.h < 160), key=lambda b: b.h)[:8]
        last = self.d["councils"][-1] if self.d["councils"] else None
        prompt = {
            "max_projects": int(self.cfg.get("max_projects", 3)), "day": w.day() + 1, "era_name": self.era_info()["name"],
            "era": self.d["era"], "score": self.d["score"], "next_era": nxt["name"] if nxt else "（已是最高纪元）",
            "next_score": nxt["score"] if nxt else "-",
            "stats": f"总人口 {cst.get('total', len(w.living()))}，市民失业率 {float(cst.get('unemployment', 0)) * 100:.0f}%，"
                     f"无房 {cst.get('homeless', 0)} 人，市民幸福度 {cst.get('happiness', '-')}，GDP {st.get('gdp', 0)}，"
                     f"商家 {st.get('businesses', 0)} 家",
            "demand": "、".join(f"{k}:{v}" for k, v in list(c.get("demand", {}).items())[:8]) or "无明显缺口",
            "treasury": round(w.gov["treasury"]), "budget": round(self._budget()),
            "free_plots": len(free), "land_hint": "（地块紧张，可考虑 expand 开辟新片区）" if len(free) < 3 else "",
            "sites": "、".join(f"{s['name']}({s['kind']})" for s in sites[:6]) or "无",
            "facilities": "、".join(f"{k}×{n}" for k, n in sorted(kinds.items(), key=lambda kv: -kv[1])[:22]),
            "techs": "、".join(t["name"] for t in self.d["techs"][-10:]) or "无",
            "catalog": "\n".join(f"- {k}: {v['name']} / {v['cost']} / {v['h'][0]}~{v['h'][1]}米 / {'公共' if v.get('public') else '社会资本'}"
                                 for k, v in cat.items()),
            "upgradable": "\n".join(f"- {b.id}: {b.name} / {b.h:.0f}米" for b in upg) or "- 无",
            "tech_effects": json.dumps(self.cfg.get("tech_effects", {}), ensure_ascii=False),
            "policies": "、".join(self.cfg.get("policies", [])),
            "last": (f"{last['vision']}：{'、'.join(p['name'] for p in last.get('built', []))}" if last else "（第一次会议）"),
            "suggestions": "\n".join(f"- {s['name']}：{s['text']}" for s in self.d["suggestions"][-6:]) or "- 暂无",
        }
        return {"prompt": prompt, "catalog": cat, "free": free, "upgradable": [b.id for b in upg], "demand": c.get("demand", {}),
                "cst": cst}

    # ------------------------------------------------------------ 规则规划器（兜底） ----
    def _rule_plan(self, ctx: dict) -> dict:
        w = self.world
        rng = w.rng
        cat = ctx["catalog"]
        cst = ctx["cst"]
        demand = ctx["demand"]
        prefix = self.cfg.get("name_pool", {}).get("prefix", ["星湾"])
        want: list[str] = []
        if int(cst.get("homeless", 0)) > 20:
            want.append("eco_tower" if "eco_tower" in cat else "apartment")
        if float(cst.get("unemployment", 0)) > 0.08:
            want.append(next((k for k in ("ai_lab", "innovation_hub", "office") if k in cat), "office"))
        need_map = {"health": "hospital", "education": "library", "green": "sky_garden" if "sky_garden" in cat else "pocket_park",
                    "grocery": "vertical_farm" if "vertical_farm" in cat else "supermarket", "food": "robot_cafe" if "robot_cafe" in cat else "restaurant",
                    "leisure": "holo_theater" if "holo_theater" in cat else "theater"}
        for k, v in sorted(demand.items(), key=lambda kv: -kv[1]):
            if v > 0.2 and k in need_map and need_map[k] in cat:
                want.append(need_map[k])
        # 推动纪元：至少建一座最新纪元的设施
        newest = [k for k, v in cat.items() if int(v.get("era", 0)) == self.d["era"]]
        if newest:
            want.append(rng.choice(newest))
        if not want:
            want.append(rng.choice(list(cat.keys())))
        projects = []
        for k in list(dict.fromkeys(want))[: int(self.cfg.get("max_projects", 3))]:
            spec = cat[k]
            projects.append({"kind": k, "name": f"{rng.choice(prefix)}{spec['name']}", "reason": "城市发展需要",
                             "height": rng.uniform(*spec["h"]) if spec["h"][1] > 0 else 0})
        plan = {"vision": rng.choice(["向上生长", "宜居之城", "创新驱动", "绿色未来", "繁荣之路"]),
                "headline": f"规划院发布第 {len(self.d['councils']) + 1} 期城市规划", "projects": projects,
                "narrative": "规划院的蓝图上又多了几笔。塔吊在城市天际线上转动，新的街区正在成形。"}
        if ctx["upgradable"] and rng.random() < 0.5:
            plan["upgrade"] = {"building": rng.choice(ctx["upgradable"]), "reason": "旧楼翻新加高"}
        if rng.random() < 0.35:
            eff = rng.choice(list(self.cfg.get("tech_effects", {"happiness": 5}).keys()))
            plan["tech"] = {"name": rng.choice(["城市数据中台", "绿色建筑标准", "无人配送网络", "智慧交通系统", "社区共享平台"]),
                            "desc": "让城市更聪明一点", "effect": {eff: self.cfg["tech_effects"][eff] * 0.6}}
        if len(ctx["free"]) < 2:
            plan["expand"] = {"name": "", "theme": "新片区"}
        return plan

    # ------------------------------------------------------------ 执行 ----
    def _execute(self, plan: dict, ctx: dict, source: str) -> None:
        w = self.world
        cat = ctx["catalog"]
        cons = self.sim.systems.get("construction")
        built, notes = [], []
        # 1) 扩张（先扩，才有地）
        ex = plan.get("expand")
        if isinstance(ex, dict) and len([p for p in w.plots.values() if not p.get("used_by")]) < 4:
            name = self._expand(str(ex.get("name", ""))[:8], str(ex.get("theme", ""))[:10])
            if name:
                notes.append(f"开辟新片区「{name}」")
        # 2) 新建项目
        budget = self._budget()
        n_max = int(self.cfg.get("max_projects", 3))
        for p in (plan.get("projects") or [])[:n_max]:
            if not isinstance(p, dict):
                continue
            kind = str(p.get("kind", ""))
            spec = cat.get(kind)
            if spec is None or cons is None:
                continue
            plot = cons._free_plot(near=self._center())
            if plot is None:
                notes.append(f"「{p.get('name', '')}」因无地可建暂缓")
                continue
            name = str(p.get("name") or spec["name"]).strip()[:10] or spec["name"]
            h_lo, h_hi = spec["h"]
            try:
                h = clamp(float(p.get("height") or (h_lo + h_hi) / 2), h_lo, h_hi) if h_hi > 0 else 0.0
            except (TypeError, ValueError):
                h = (h_lo + h_hi) / 2
            public = bool(spec.get("public"))
            cost = float(spec["cost"])
            owner = None
            if public and budget < cost:
                # 财政不够：公共项目改为社会资本 PPP
                public = False
            elif public:
                budget -= cost
            if not public:
                investors = [a for a in w.adults() if not a.is_player and a.ambition.get("business", 0) > 0.4
                             and a.money + a.deposit > cost * 0.3 + 3000]
                owner = max(investors, key=lambda a: a.money + a.deposit) if investors and w.rng.random() < 0.6 else None
            site = cons._start_site(kind, name, plot, cost, int(spec["days"]), owner=owner, units=int(spec.get("units", 0)),
                                    rent=float(spec.get("rent", 0)), jobs=int(spec.get("jobs", 0)),
                                    why=str(p.get("reason", ""))[:24] or "规划院规划", public=public)
            if site is None:
                continue
            b = w.buildings[site["building"]]
            b.h = round(h, 1) if h > 0 else b.h
            col = str(p.get("color", ""))
            if len(col) == 7 and col.startswith("#"):
                b.ext["color"] = col
            b.ext["desc"] = str(p.get("desc", ""))[:40]
            b.ext["by_ai"] = True
            b.ext["era"] = int(spec.get("era", 0))
            if public:
                b.owner = "gov"
                site["who"] = "星湾城市规划院"
            w.bus.send({"type": "building", "building": b.to_dict()})
            built.append({"id": b.id, "name": name, "kind": kind, "reason": site["why"], "h": b.h})
        # 3) 升级
        up = plan.get("upgrade")
        if isinstance(up, dict) and up.get("building") in ctx["upgradable"]:
            b = w.buildings[up["building"]]
            cost = 30000.0 + b.h * 300
            # 公有建筑由财政出资（预算够时）；其余由外部资本 / 业主改造，不动用小镇内的钱
            ok = True
            if b.owner == "gov" and self._budget() > cost:
                ok = self.sim.economy.transfer("gov", "ext", cost, f"升级改造{b.name}")
            if ok:
                old = b.h
                b.h = round(min(180.0, b.h * 1.35 + 10), 1)
                if b.ext.get("units"):
                    b.ext["units"] = int(b.ext["units"] * 1.3)
                if b.ext.get("cit_jobs"):
                    b.ext["cit_jobs"] = int(b.ext["cit_jobs"] * 1.3)
                b.ext["upgraded"] = int(b.ext.get("upgraded", 0)) + 1
                w.bus.send({"type": "building", "building": b.to_dict()})
                notes.append(f"「{b.name}」加高改造（{old:.0f} → {b.h:.0f} 米）")
        # 4) 科技
        tech = plan.get("tech")
        if isinstance(tech, dict) and tech.get("name"):
            t = self._invent(tech)
            if t:
                notes.append(f"发明「{t['name']}」")
        # 5) 政策（提交议会表决）
        pol = plan.get("policy")
        if isinstance(pol, dict) and pol.get("param") in self.cfg.get("policies", []):
            self._propose_policy(pol)
            notes.append(f"提请议会调整政策：{pol['param']} {'上调' if pol.get('direction') == 'up' else '下调'}")
        # 纪要
        council = {"no": len(self.d["councils"]) + 1, "day": w.day() + 1, "t": w.t, "source": source,
                   "vision": str(plan.get("vision", ""))[:12], "headline": str(plan.get("headline", ""))[:30],
                   "narrative": str(plan.get("narrative", ""))[:200], "built": built, "notes": notes, "era": self.d["era"],
                   "score": self.d["score"]}
        self.d["councils"].append(council)
        self.d["councils"] = self.d["councils"][-40:]
        self.d["suggestions"] = []
        self._publish(council)

    def _center(self):
        w = self.world
        homes = [(b.x, b.z) for b in w.buildings.values() if b.kind in ("apartment", "eco_tower") and b.status == "open"]
        if not homes:
            return (0, 0)
        return (sum(p[0] for p in homes) / len(homes), sum(p[1] for p in homes) / len(homes))

    def _invent(self, tech: dict) -> dict | None:
        w = self.world
        name = str(tech.get("name", ""))[:12]
        if not name or any(t["name"] == name for t in self.d["techs"]):
            return None
        caps = self.cfg.get("tech_effects", {})
        eff = {}
        for k, v in (tech.get("effect") or {}).items():
            if k in caps:
                try:
                    eff[k] = round(clamp(float(v), 0, float(caps[k])), 3)
                except (TypeError, ValueError):
                    pass
        if not eff:
            k = w.rng.choice(list(caps.keys())) if caps else "happiness"
            eff[k] = float(caps.get(k, 3)) * 0.5
        # 应用效果
        if eff.get("sales_boost"):
            for biz in w.businesses.values():
                biz.cost_ratio = max(0.05, biz.cost_ratio * (1 - eff["sales_boost"]))
        if eff.get("happiness"):
            for a in w.living():
                a.happiness = clamp(a.happiness + eff["happiness"], 0, 100)
            if self.sim.citizens:
                for c in self.sim.citizens.cit.values():
                    c["happy"] = clamp(float(c["happy"]) + eff["happiness"], 0, 100)
        if eff.get("approval"):
            w.gov["approval"] = clamp(w.gov.get("approval", 50) + eff["approval"], 0, 100)
        if eff.get("attractiveness"):
            w.meta["attractiveness"] = float(w.meta.get("attractiveness", 0.3)) + eff["attractiveness"]
            self.d["effects"]["attractiveness"] = self.d["effects"].get("attractiveness", 0) + eff["attractiveness"]
        if eff.get("benefit_bonus"):
            w.gov["policies"]["unemployment_benefit"] = w.policy("unemployment_benefit") + eff["benefit_bonus"]
        if eff.get("wage_boost") and self.sim.citizens:
            for c in self.sim.citizens.cit.values():
                c["wage"] = round(float(c["wage"]) * (1 + eff["wage_boost"]), 0)
        t = {"name": name, "desc": str(tech.get("desc", ""))[:40], "effect": eff, "day": w.day() + 1, "era": self.d["era"]}
        self.d["techs"].append(t)
        w.bus.emit("city.tech", f"星湾发明了「{name}」：{t['desc']}", [], 8, title=name)
        from .city import timeline

        timeline(self.sim, f"科技突破：{name}", "tech")
        return t

    def _propose_policy(self, pol: dict) -> None:
        gov = self.sim.governance
        from .economy import POLICY_META

        param = pol["param"]
        if param not in POLICY_META or any(p["status"] == "voting" and p.get("param") == param for p in self.world.gov["proposals"]):
            return
        lo, hi = POLICY_META[param][1], POLICY_META[param][2]
        step = (hi - lo) * 0.08 * (1 if pol.get("direction") == "up" else -1)
        value = gov._new_value(param, step)
        w = self.world
        proposer = w.agents.get(w.gov.get("mayor")) or next(iter(w.adults()), None)
        if proposer is None:
            return
        prop = {"id": w.ids.next("p"), "key": f"evolve:{param}", "title": f"规划院建议：{POLICY_META[param][0]}调整为 {value:g}",
                "param": param, "value": value, "lean": 0.0, "proposer": proposer.id, "t": w.t,
                "deadline": w.t + clock.MIN_PER_DAY, "votes": {}, "status": "voting"}
        w.gov["proposals"].append(prop)
        w.bus.emit("proposal", f"城市规划院建议：{prop['title']}（{str(pol.get('reason', ''))[:20]}）", [proposer.id], 6, "cityhall")

    # ------------------------------------------------------------ 程序化扩张 ----
    def _expand(self, name: str, theme: str) -> str | None:
        w = self.world
        ex = self.cfg.get("expansion", {})
        cands = ex.get("candidates", [])
        used = {tuple(d.get("center", ())) for d in w.meta.get("districts", [])}
        cand = next((c for c in cands if tuple(c) not in used), None)
        if cand is None:
            return None
        cost = 25000.0
        if w.gov["treasury"] - cost < 5000:
            return None
        self.sim.economy.transfer("gov", "ext", cost, "新片区道路与管网")
        idx = self.d["expansions"]
        name = name or (ex.get("names", ["新区"])[idx % len(ex.get("names", ["新区"]))])
        size = float(ex.get("size", 240))
        ox, oz = cand
        plots = []
        for i, (px, pz) in enumerate([(-60, -45), (0, -45), (60, -45), (-60, 45), (0, 45), (60, 45)]):
            plots.append({"x": px, "z": pz, "w": 44, "d": 30})
        tpl = {"id": f"evo_{idx + 1}", "name": name, "kind": theme or "future", "offset": [ox, oz], "size": size, "plots": plots}
        growth = self.sim.systems.get("city_growth")
        growth.open_district(tpl)
        for d in w.meta.get("districts", []):
            if d["id"] == tpl["id"]:
                d["center"] = [ox, oz]
                d["by_ai"] = True
        self.d["expansions"] += 1
        return name

    # ------------------------------------------------------------ 发布 ----
    def _publish(self, c: dict) -> None:
        w = self.world
        names = "、".join(f"「{b['name']}」" for b in c["built"]) or "暂无新建"
        body = f"{c['narrative']}\n\n本期开工：{names}。" + ("\n" + "；".join(c["notes"]) if c["notes"] else "")
        item = {"id": w.ids.next("n"), "t": w.t, "time": clock.full_str(w.t), "title": c["headline"] or f"第 {c['no']} 期城市规划",
                "body": body, "author": "planning", "author_name": "星湾城市规划院", "events": []}
        w.news.append(item)
        w.news = w.news[-100:]
        w.bus.send({"type": "news", "news": item})
        w.bus.emit("city.council", f"城市规划院第 {c['no']} 期会议：{c['vision']} —— {names}", [], 7, "cityhall", title=c["vision"])
        from .city import timeline

        timeline(self.sim, f"规划院第 {c['no']} 期：{c['vision']}（{names}）", "council")
        w.bus.send({"type": "evolution_event", "kind": "council", **{k: v for k, v in c.items() if k != "t"},
                    "era_name": self.era_info()["name"]})
        log.info("规划院第 %d 期（%s）：%s；%s", c["no"], c["source"], names, "；".join(c["notes"]))

    # ------------------------------------------------------------ 市民 / 玩家建议 ----
    def suggest(self, msg: dict) -> dict:
        from ..llm.safety import SAFETY

        ps = self.sim.player_sys
        a = ps.player if ps else None
        text, bad = SAFETY.clean_input(str(msg.get("text", ""))[:120])
        if a is None or not text or bad:
            return {"ok": False, "error": "建议内容无效"}
        self.d["suggestions"].append({"name": a.name, "text": text, "day": self.world.day() + 1})
        self.d["suggestions"] = self.d["suggestions"][-10:]
        self.sim.track("suggest")
        return {"ok": True, "text": "建议已提交给城市规划院，下次规划会议会参考"}

    # ------------------------------------------------------------ 视图 ----
    def view(self, name, args):
        if name == "overview":
            eras = self.eras()
            nxt = eras[self.d["era"] + 1] if self.d["era"] + 1 < len(eras) else None
            return {"era": self.d["era"], "era_name": self.era_info()["name"], "era_color": self.era_info().get("color", "#fff"),
                    "score": self.d["score"], "next": nxt, "eras": eras, "councils": self.d["councils"][-8:][::-1],
                    "techs": self.d["techs"][-20:][::-1], "score_hist": self.d["score_hist"][-30:],
                    "catalog": {k: v["name"] for k, v in self._catalog().items()}, "busy": self._busy,
                    "suggestions": self.d["suggestions"], "llm": self.sim.llm.available(self.world.speed)}
        if name == "era":
            return {"era": self.d["era"], "name": self.era_info()["name"], "score": self.d["score"]}
        return None

    def command(self, client, msg):
        t = msg.get("type")
        if t == "evolve_suggest":
            return self.suggest(msg)
        if t == "evolve_now":
            if not self.sim.check_token(msg):
                return {"ok": False, "error": "口令错误"}
            if self._busy:
                return {"ok": False, "error": "规划会议进行中"}
            self.d["last_day"] = self.world.day()
            self._update_era()
            self.convene()
            return {"ok": True, "text": "规划院紧急会议已召开"}
        return None
