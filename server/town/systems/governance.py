"""治理：镇长选举、提案、投票、政策生效。

政策以参数形式生效（world.gov.policies），直接影响经济等系统。
"""
from __future__ import annotations

import logging

from ..engine import clock
from ..engine.util import clamp
from .economy import POLICY_META

log = logging.getLogger("town.gov")

ELECTION_PERIOD_DAYS = 28
CAMPAIGN_DAYS = 5

# 提案库：key, 标题, 参数变化, 立场倾向（-1 福利 / +1 市场）
PROPOSALS = [
    ("tax_cut", "下调所得税至 {v:.0%}", "income_tax", -0.03, 0.8),
    ("tax_up", "上调所得税至 {v:.0%}，增加公共投入", "income_tax", 0.03, -0.8),
    ("min_wage_up", "最低日薪提高到 {v:.0f} 镇币", "min_wage", 15, -0.7),
    ("benefit_up", "失业救济提高到 {v:.0f} 镇币/天", "unemployment_benefit", 15, -0.8),
    ("subsidy_up", "创业补贴提高到 {v:.0f} 镇币", "startup_subsidy", 800, 0.6),
    ("rent_down", "公租房租金下调至 {v:.0%}", "rent_multiplier", -0.1, -0.6),
    ("sales_tax_down", "消费税下调至 {v:.0%}", "sales_tax", -0.02, 0.5),
    ("noise_ban", "实行夜间噪音管制", "night_noise_ban", 1.0, -0.2),
    ("park_fund", "设立公园建设基金，每天 {v:.0f} 镇币", "park_fund", 150, -0.3),
    ("public_wage_up", "公职人员工资系数上调至 {v:.2f}", "public_wage_multiplier", 0.1, -0.4),
]


class Governance:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    def setup(self) -> None:
        w = self.world
        w.gov.setdefault("next_election_day", ELECTION_PERIOD_DAYS - 1)
        w.gov.setdefault("approval", 55.0)
        w.gov.setdefault("term", 1)

    # ------------------------------------------------------------ 立场 ----
    def stance_key(self, agent) -> str:
        w = self.world
        mayor = w.gov.get("mayor")
        if not mayor or mayor == agent.id:
            return "support" if mayor == agent.id else "neutral"
        if mayor not in w.agents:
            return "neutral"
        rl = agent.r(mayor)
        score = rl.affinity / 60 + rl.trust / 200 - abs(agent.stance - w.agents[mayor].stance) * 0.6
        score += (agent.happiness - 55) / 60
        if score > 0.35:
            return "support"
        if score < -0.1:
            return "oppose"
        return "neutral"

    def approval(self) -> float:
        w = self.world
        adults = [a for a in w.adults() if a.id != w.gov.get("mayor")]
        if not adults:
            return 50.0
        s = sum({"support": 1.0, "neutral": 0.5, "oppose": 0.0}[self.stance_key(a)] for a in adults)
        return round(s / len(adults) * 100, 1)

    # ------------------------------------------------------------ 每小时 ----
    def hourly(self) -> None:
        w = self.world
        camp = w.gov.get("campaign")
        day = w.day()
        h = clock.hour(w.t)
        if camp is None and day >= w.gov["next_election_day"] - CAMPAIGN_DAYS and day < w.gov["next_election_day"]:
            self._open_campaign()
        camp = w.gov.get("campaign")
        if camp:
            if day == camp["vote_day"] - 1 and 18 <= h < 19 and not camp.get("debate_done"):
                camp["debate_done"] = True
                self._debate()
            if day == camp["vote_day"] and h >= 20 and not camp.get("closed"):
                self._close_election()
        # 提案投票结算
        for prop in w.gov["proposals"]:
            if prop["status"] == "voting" and w.t >= prop["deadline"]:
                self._settle_proposal(prop)

    def daily(self) -> None:
        w = self.world
        w.gov["approval"] = self.approval()
        # 镇长或热衷政治的居民提出提案（每 3~5 天）
        if not any(p["status"] == "voting" for p in w.gov["proposals"]) and w.rng.random() < 0.3:
            proposer = self._pick_proposer()
            if proposer:
                self.propose(proposer)

    # ------------------------------------------------------------ 选举 ----
    def _candidates(self) -> list:
        w = self.world
        cands = []
        mayor = w.gov.get("mayor")
        if mayor and mayor in w.agents and w.agents[mayor].alive:
            cands.append(mayor)
        # 主人公报名参选
        pid = w.meta.get("player_running")
        if pid and pid in w.agents and pid != mayor:
            cands.append(pid)
            w.meta["player_running"] = None
        scored = []
        for a in w.adults():
            if a.id == mayor or a.is_player or a.age < 25 or a.id in cands:
                continue
            drive = a.ambition.get("politics", 0) + a.ambition.get("justice", 0) * 0.3 + a.reputation / 200
            if mayor:
                drive += max(0, -a.r(mayor).affinity) / 80
            drive += a.skills.get("speech", 0) * 0.4
            scored.append((drive + w.rng.random() * 0.3, a.id))
        scored.sort(reverse=True)
        for s, aid in scored[:2]:
            if s > 0.55 or len(cands) < 2:
                cands.append(aid)
        return cands[:3]

    def _open_campaign(self) -> None:
        w = self.world
        cands = self._candidates()
        if len(cands) < 2:
            w.gov["next_election_day"] += ELECTION_PERIOD_DAYS
            return
        vote_day = w.gov["next_election_day"]
        platforms = {}
        for cid in cands:
            platforms[cid] = self._platform(w.agents[cid])
        w.gov["campaign"] = {"candidates": cands, "vote_day": vote_day, "votes": {}, "platforms": platforms,
                             "speeches": {}, "opened": w.t}
        names = "、".join(w.name_of(c) for c in cands)
        w.bus.emit("campaign", f"第{w.gov.get('term', 1) + 1}届镇长选举启动，候选人：{names}", cands, 8, "cityhall")
        for cid in cands:
            a = w.agents[cid]
            a.memory.add(w.t, "我决定参加镇长竞选。", 8, "event")
            a.goals.insert(0, {"text": "赢得镇长选举", "kind": "politics"})
            speech = self.sim.mock.speech(a, [p["title"] for p in platforms[cid]])
            w.gov["campaign"]["speeches"][cid] = speech
            self.sim.request_llm_speech(a, platforms[cid])
            self.sim.media.publish_post(a, speech[:120], kind="politics", importance=6)
        # 竞选集会：广场
        self.sim.society.schedule_gathering(
            "rally", "竞选集会", "plaza", clock.at(vote_day - 2, 17.0), 120,
            hosts=cands, text="候选人在中心广场发表竞选演讲")

    def _platform(self, a) -> list[dict]:
        w = self.world
        out = []
        pool = sorted(PROPOSALS, key=lambda p: -p[4] * a.stance + w.rng.random() * 0.6)
        for key, title, param, delta, lean in pool[:2]:
            v = self._new_value(param, delta)
            out.append({"key": key, "param": param, "value": v, "title": title.format(v=v)})
        return out

    def _debate(self) -> None:
        w = self.world
        camp = w.gov["campaign"]
        cands = [w.agents[c] for c in camp["candidates"] if c in w.agents]
        if len(cands) < 2:
            return
        a, b = cands[0], cands[1]
        a.r(b.id).affinity = clamp(a.r(b.id).affinity - 3, -100, 100)
        b.r(a.id).affinity = clamp(b.r(a.id).affinity - 3, -100, 100)
        winner = max(cands, key=lambda c: c.skills.get("speech", 0.3) + w.rng.random() * 0.4)
        winner.reputation = clamp(winner.reputation + 5, 0, 100)
        w.bus.emit("debate", f"镇长候选人辩论会举行，{winner.name}表现抢眼", [c.id for c in cands], 7, "cityhall")

    def wants_to_vote(self, agent) -> bool:
        w = self.world
        camp = w.gov.get("campaign")
        if not camp or camp.get("closed") or agent.stage == "child":
            return False
        if w.day() != camp["vote_day"] or agent.id in camp["votes"]:
            return False
        h = clock.hour(w.t)
        if not (9 <= h < 19):
            return False
        # 更尽责的人更早去投票
        return w.rng.random() < 0.06 + agent.p("C") * 0.08

    def _choose(self, voter) -> str:
        w = self.world
        camp = w.gov["campaign"]
        best, best_s = None, -9e9
        for cid in camp["candidates"]:
            if cid == voter.id:
                return cid
            c = w.agents.get(cid)
            if c is None:
                continue
            rl = voter.r(cid)
            s = rl.affinity / 40 + rl.trust / 80 - abs(voter.stance - c.stance) * 1.2 + c.reputation / 60
            if cid == w.gov.get("mayor"):
                s += (voter.happiness - 55) / 25
            # 媒体与朋友影响
            s += sum(voter.r(f).affinity / 400 for f, fr in voter.rel.items() if f in w.agents and w.agents[f].vote_for == cid)
            s += w.rng.gauss(0, 0.35)
            if s > best_s:
                best, best_s = cid, s
        return best

    def cast_vote(self, agent) -> None:
        w = self.world
        camp = w.gov.get("campaign")
        if not camp or agent.id in camp["votes"] or camp.get("closed"):
            return
        choice = agent.ext.get("vote_choice") if agent.is_player else self._choose(agent)
        if choice is None or choice not in camp["candidates"]:
            return
        camp["votes"][agent.id] = choice
        agent.vote_for = choice
        agent.memory.add(w.t, f"我在镇长选举中投了{w.name_of(choice)}一票。", 5, "event", [choice], "cityhall")

    def _close_election(self) -> None:
        w = self.world
        camp = w.gov["campaign"]
        camp["closed"] = True
        # 没来投票的人按意向补投（视为网上投票）
        for a in w.adults():
            if a.id not in camp["votes"] and not a.is_player and w.rng.random() < 0.6:
                camp["votes"][a.id] = self._choose(a)
        tally: dict[str, int] = {c: 0 for c in camp["candidates"]}
        for v in camp["votes"].values():
            if v in tally:
                tally[v] += 1
        winner = max(tally, key=lambda c: (tally[c], w.agents[c].reputation if c in w.agents else 0))
        old = w.gov.get("mayor")
        # 换届
        mayor_job = next((j for j in w.jobs.values() if j.elected), None)
        if mayor_job and winner != old:
            if old and old in w.agents:
                self.sim.jobs.quit(w.agents[old], "选举落败，卸任镇长")
            wa = w.agents[winner]
            if wa.job:
                self.sim.jobs.quit(wa, "当选镇长")
            mayor_job.holder = winner
            wa.job = mayor_job.id
            wa.occupation = "镇长"
        w.gov["mayor"] = winner
        w.gov["term"] = w.gov.get("term", 1) + 1
        summary = "，".join(f"{w.name_of(c)} {n} 票" for c, n in sorted(tally.items(), key=lambda x: -x[1]))
        w.gov["elections"].append({"day": w.day(), "t": w.t, "tally": tally, "winner": winner,
                                   "turnout": len(camp["votes"]), "summary": summary})
        text = f"{w.name_of(winner)}当选星湾镇镇长（{summary}）" if winner != old else f"{w.name_of(winner)}成功连任镇长（{summary}）"
        w.bus.emit("election", text, [winner] + [c for c in camp["candidates"] if c != winner], 9, "cityhall", title=w.name_of(winner))
        w.history.append({"t": w.t, "day": w.day(), "text": text})
        for cid in camp["candidates"]:
            a = w.agents.get(cid)
            if not a:
                continue
            a.goals = [g for g in a.goals if g["text"] != "赢得镇长选举"]
            from ..agents.brain import nudge_emotion
            if cid == winner:
                nudge_emotion(a, 0.6, 0.4, "兴奋")
                a.memory.add(w.t, "我赢得了镇长选举！", 10, "event")
                a.reputation = clamp(a.reputation + 10, 0, 100)
            else:
                nudge_emotion(a, -0.45, 0.2, "低落")
                a.memory.add(w.t, f"我在选举中输给了{w.name_of(winner)}。", 8, "event", [winner])
        # 当选者兑现第一项政纲
        plat = camp["platforms"].get(winner) or []
        if plat:
            p = plat[0]
            self.enact(p["param"], p["value"], p["title"], by=winner)
        for a in w.agents.values():
            a.vote_for = None
        w.gov["campaign"] = None
        w.gov["next_election_day"] = w.day() + ELECTION_PERIOD_DAYS

    # ------------------------------------------------------------ 提案 ----
    def _pick_proposer(self):
        w = self.world
        mayor = w.agents.get(w.gov.get("mayor"))
        pool = [a for a in w.adults() if a.ambition.get("politics", 0) + a.ambition.get("justice", 0) > 0.5 and not a.is_player]
        if mayor and w.rng.random() < 0.6:
            return mayor
        return w.rng.choice(pool) if pool else mayor

    def _new_value(self, param, delta):
        w = self.world
        lo, hi = POLICY_META[param][1], POLICY_META[param][2]
        cur = w.policy(param)
        if param == "night_noise_ban":
            return 0.0 if cur >= 1 else 1.0
        return round(clamp(cur + delta, lo, hi), 4)

    def propose(self, proposer, key: str | None = None) -> dict | None:
        w = self.world
        cands = [p for p in PROPOSALS if key is None or p[0] == key]
        if not cands:
            return None
        # 按立场选择
        cands.sort(key=lambda p: -p[4] * proposer.stance + w.rng.random())
        k, title, param, delta, lean = cands[0]
        v = self._new_value(param, delta)
        if abs(v - w.policy(param)) < 1e-6:
            return None
        t = title.format(v=v)
        if param == "night_noise_ban" and v == 0:
            t = "取消夜间噪音管制"
        prop = {"id": w.ids.next("p"), "key": k, "title": t, "param": param, "value": v, "lean": lean,
                "proposer": proposer.id, "t": w.t, "deadline": w.t + clock.MIN_PER_DAY * 2, "votes": {}, "status": "voting"}
        w.gov["proposals"].append(prop)
        w.gov["proposals"] = w.gov["proposals"][-40:]
        w.bus.emit("proposal", f"{proposer.name}提出议案：{t}（两天后表决）", [proposer.id], 6, "cityhall", title=t)
        self.sim.media.create_info(f"镇上在讨论「{t}」", proposer.id, [proposer.id], 0.0, True, seed_holders=[proposer.id])
        self.sim.society.schedule_gathering("meeting", "市政厅议事会", "cityhall", clock.next_time_of_day(w.t, 18.5), 90,
                                            hosts=[proposer.id], text=f"市政厅议事会讨论「{t}」")
        return prop

    def _settle_proposal(self, prop) -> None:
        w = self.world
        yes = no = 0
        for a in w.adults():
            if a.is_player:
                pv = prop.get("player_vote")
                if pv in ("yes", "no"):
                    prop["votes"][a.id] = pv
                    yes += pv == "yes"
                    no += pv == "no"
                continue
            s = prop["lean"] * a.stance  # 立场一致为正
            if prop.get("project"):
                s += 0.25   # 建设类议案普遍受欢迎
            pr = w.agents.get(prop["proposer"])
            if pr:
                s += a.r(pr.id).affinity / 150
            if prop["param"] in ("min_wage", "unemployment_benefit") and a.job is None:
                s += 0.5
            if prop["param"] == "income_tax" and prop["value"] > w.policy("income_tax") and a.money + a.deposit > 20000:
                s -= 0.5
            s += w.rng.gauss(0, 0.3)
            if s >= 0:
                yes += 1
                prop["votes"][a.id] = "yes"
            else:
                no += 1
                prop["votes"][a.id] = "no"
        # v7：900 位市民共同表决
        cs = getattr(self.sim, "citizens", None)
        if cs is not None and cs.cit:
            cy, cn = cs.vote(prop)
            yes += cy
            no += cn
        passed = yes > no
        prop["status"] = "passed" if passed else "rejected"
        prop["result"] = f"赞成 {yes} / 反对 {no}"
        # v7：请愿 / 新片区议案由 construction 系统处理
        if prop.get("petition") or prop.get("district") or prop.get("private"):
            cons = self.sim.systems.get("construction")
            if cons:
                cons.on_vote(prop, passed)
            w.bus.emit("proposal_passed" if passed else "proposal_rejected",
                       f"议案「{prop['title']}」{'通过' if passed else '未获通过'}（{prop['result']}）", [prop["proposer"]] if prop["proposer"] in w.agents else [], 6, "cityhall")
            return
        # 建设类议案（城市预算系统提交，param 为 None）
        if prop.get("project"):
            budget = self.sim.systems.get("city_budget")
            if budget:
                budget.on_project_vote(prop, passed)
            w.bus.emit("proposal_passed" if passed else "proposal_rejected",
                       f"议案「{prop['title']}」{'通过' if passed else '未获通过'}（{prop['result']}）", [prop["proposer"]], 6, "cityhall")
            return
        if passed:
            self.enact(prop["param"], prop["value"], prop["title"], by=prop["proposer"])
        else:
            w.bus.emit("proposal_rejected", f"议案「{prop['title']}」未获通过（{prop['result']}）", [prop["proposer"]], 6, "cityhall")

    def enact(self, param: str, value: float, title: str, by: str | None = None) -> None:
        w = self.world
        old = w.policy(param)
        w.gov["policies"][param] = value
        w.gov["policy_history"].append({"t": w.t, "day": w.day(), "param": param, "old": old, "value": value,
                                        "title": title, "by": by})
        w.bus.emit("policy", f"新政生效：{title}", [by] if by else [], 8, "cityhall", title=title)
        w.history.append({"t": w.t, "day": w.day(), "text": f"政策：{title}"})
        if param == "night_noise_ban":
            bar = w.buildings.get("bar")
            if bar:
                bar.hours = [17, 23] if value >= 1 else [17, 2]

    def god_set(self, param: str, value: float) -> bool:
        if param not in POLICY_META:
            return False
        lo, hi = POLICY_META[param][1], POLICY_META[param][2]
        v = clamp(float(value), lo, hi)
        self.enact(param, v, f"（上帝模式）{POLICY_META[param][0]}调整为 {v:g}")
        return True

    def view(self) -> dict:
        w = self.world
        g = w.gov
        camp = g.get("campaign")
        return {
            "mayor": g.get("mayor"), "mayor_name": w.name_of(g.get("mayor")), "treasury": round(g["treasury"]),
            "approval": g.get("approval", 50), "term": g.get("term", 1),
            "next_election_day": g.get("next_election_day", 0) + 1,
            "policies": [{"key": k, "name": POLICY_META[k][0], "value": v, "min": POLICY_META[k][1],
                          "max": POLICY_META[k][2], "unit": POLICY_META[k][3]} for k, v in g["policies"].items() if k in POLICY_META],
            "policy_history": g["policy_history"][-30:],
            "proposals": [{**{k: v for k, v in p.items() if k != "votes"}, "proposer_name": w.name_of(p["proposer"]),
                           "yes": sum(1 for x in p["votes"].values() if x == "yes"),
                           "no": sum(1 for x in p["votes"].values() if x == "no")} for p in g["proposals"][-15:]],
            "elections": g["elections"][-10:],
            "campaign": None if not camp else {
                "candidates": [{"id": c, "name": w.name_of(c), "platform": camp["platforms"].get(c, []),
                                "speech": camp["speeches"].get(c, ""),
                                "votes": sum(1 for v in camp["votes"].values() if v == c)} for c in camp["candidates"]],
                "vote_day": camp["vote_day"] + 1,
            },
        }
