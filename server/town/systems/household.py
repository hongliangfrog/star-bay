"""家庭户（G3）：家庭成员、住房、家庭账本、家务分工、家庭规则、家庭目标、家人主动互动。

户是经济与居住单位。现有的 partner / children / rent_share 字段继续有效；
这里在其之上维护户的视图与玩法数据（存档段 households）。
"""
from __future__ import annotations

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

RULES = {
    "kid_bedtime": {"name": "孩子 21 点前睡觉", "desc": "孩子晚上按时上床"},
    "family_dinner": {"name": "每天一起吃晚饭", "desc": "家人尽量 18~20 点在家吃饭"},
    "weekend_outing": {"name": "周末全家出游", "desc": "周六下午全家去公园"},
    "save_money": {"name": "节俭持家", "desc": "家人减少非必要消费"},
}

GOALS = [
    {"id": "bigger_home", "text": "换一套更大的房子", "check": "house"},
    {"id": "savings_20k", "text": "家庭存款达到 2 万", "check": "savings", "value": 20000},
    {"id": "family_trip", "text": "全家一起参加一次节日", "check": "festival"},
    {"id": "buy_car", "text": "买一辆家用车", "check": "car"},
]


class HouseholdSystem(System):
    id, order, version = "household", 85, 1

    def __init__(self, sim):
        super().__init__(sim)
        self.homes: dict[str, dict] = {}     # hid -> {id, members, home, rules, goals, ledger, album, chores}

    def save(self):
        return {"homes": self.homes}

    def load(self, data, version):
        self.homes = dict(data.get("homes", {}))

    def setup(self):
        self.rebuild()

    def on_load(self):
        self.rebuild()

    # ------------------------------------------------------------ 户的维护 ----
    def rebuild(self) -> None:
        """根据居民的伴侣 / 子女 / 住所关系重建户（保留已有户的规则、目标、账本）。"""
        w = self.world
        seen = set()
        old = self.homes
        new: dict[str, dict] = {}
        for a in sorted(w.living(), key=lambda x: (not x.is_player, x.id)):
            if a.id in seen:
                continue
            members = [a.id]
            if a.partner and a.partner in w.agents and w.agents[a.partner].alive:
                members.append(a.partner)
            for c in a.children:
                if c in w.agents and w.agents[c].alive and w.agents[c].stage == "child":
                    members.append(c)
            members = list(dict.fromkeys(members))
            seen.update(members)
            hid = a.ext.get("household", {}).get("id") or f"h_{a.id}"
            prev = old.get(hid, {})
            h = {"id": hid, "members": members, "home": a.home, "rules": prev.get("rules", []),
                 "goals": prev.get("goals", []), "ledger": prev.get("ledger", [])[-120:],
                 "album": prev.get("album", [])[-60:], "chores": prev.get("chores", {}),
                 "mood": prev.get("mood", 70.0)}
            new[hid] = h
            for m in members:
                w.agents[m].ext.setdefault("household", {})["id"] = hid
        self.homes = new

    def of(self, aid: str) -> dict | None:
        a = self.world.agents.get(aid)
        if not a:
            return None
        hid = a.ext.get("household", {}).get("id")
        return self.homes.get(hid)

    def members(self, h) -> list:
        return [self.world.agents[m] for m in h["members"] if m in self.world.agents]

    def record(self, h, text: str, amount: float = 0.0, kind: str = "note") -> None:
        h["ledger"].append({"t": self.world.t, "day": self.world.day() + 1, "text": text, "amount": round(amount, 1), "kind": kind})
        h["ledger"] = h["ledger"][-120:]

    def memory(self, h, text: str) -> None:
        h["album"].append({"t": self.world.t, "day": self.world.day() + 1, "text": text})

    # ------------------------------------------------------------ 事件 ----
    events = ("marriage", "birth", "breakup", "death", "departure")

    def on_event(self, ev):
        self.rebuild()
        if ev.type in ("marriage", "birth"):
            h = self.of(ev.actors[0]) if ev.actors else None
            if h:
                self.memory(h, ev.text)

    # ------------------------------------------------------------ 每日 ----
    def on_day(self):
        w = self.world
        self.rebuild()
        for h in self.homes.values():
            ms = self.members(h)
            if not ms:
                continue
            # 家庭收支（汇总成员当日现金变化）
            total = sum(m.money + m.deposit for m in ms)
            prev = h.get("last_total")
            if prev is not None and abs(total - prev) > 1:
                self.record(h, "当日家庭收支", total - prev, "summary")
            h["last_total"] = round(total, 2)
            # 家庭氛围：成员之间的平均好感 + 家务是否完成 + 规则遵守
            adults = [m for m in ms if m.stage != "child"]
            aff = []
            for i, x in enumerate(ms):
                for y in ms[i + 1:]:
                    aff.append((x.r(y.id).affinity + y.r(x.id).affinity) / 2)
            base = (sum(aff) / len(aff)) if aff else 50
            chores_ok = h["chores"].get("done_today", 0)
            h["mood"] = round(clamp(h["mood"] * 0.7 + (base * 0.6 + 20 + chores_ok * 5) * 0.3, 0, 100), 1)
            h["chores"]["done_today"] = 0
            # 目标
            self._check_goals(h, ms)
            if len(h["goals"]) < 2 and len(adults) >= 1 and w.rng.random() < 0.15:
                g = w.rng.choice(GOALS)
                if not any(x["id"] == g["id"] for x in h["goals"]):
                    h["goals"].append({**g, "done": False, "t": w.t})
                    proposer = w.rng.choice(adults)
                    proposer.memory.add(w.t, f"我希望我们家能{g['text']}。", 5, "plan")
            # 规则：节俭
            if "save_money" in h["rules"]:
                for m in ms:
                    if not m.is_player:
                        m.personality["C"] = clamp(m.personality.get("C", 0.5) + 0.002, 0, 1)
            # 孩子成长：陪伴不足时情绪下降
            for c in [m for m in ms if m.stage == "child"]:
                care = sum(c.r(p.id).familiarity for p in adults) / max(1, len(adults))
                if c.ext.get("household", {}).get("played_today"):
                    c.ext["household"]["played_today"] = False
                elif care < 90:
                    c.needs["social"] = clamp(c.needs["social"] - 8, 0, 100)

    def on_hour(self):
        w = self.world
        h24 = int(clock.hour(w.t))
        for h in self.homes.values():
            ms = self.members(h)
            player = next((m for m in ms if m.is_player), None)
            if player is None:
                continue
            # AI 家人主动找主人公：伴侣约周末、孩子要陪玩、家务提醒
            for m in ms:
                if m.is_player or (m.action or {}).get("type") == "sleep":
                    continue
                if w.rng.random() > 0.06:
                    continue
                if m.stage == "child" and 17 <= h24 <= 20:
                    self.sim.player_sys.ai_request(m, player, "陪我玩一会儿嘛！", kind="family", reward={"affinity": 6})
                elif m.id == player.partner and clock.weekday(w.t) == 4 and 12 <= h24 <= 20:
                    self.sim.player_sys.ai_request(m, player, "周末我们一起去公园走走吧？", kind="family",
                                                   reward={"affinity": 8, "commit": {"place": "park", "activity": "walk_park", "day_offset": 1, "hour": 15}})
                elif m.id == player.partner and h24 == 19 and "family_dinner" in h["rules"] and player.place != h["home"]:
                    self.sim.player_sys.message(m, player, "晚饭做好了，你什么时候回来？")
            # 规则：孩子按时睡觉
            if "kid_bedtime" in h["rules"] and h24 == 21:
                for c in [m for m in ms if m.stage == "child"]:
                    if (c.action or {}).get("type") != "sleep" and c.home:
                        from ..agents import brain
                        disobey = c.p("A") < 0.35 and w.rng.random() < 0.4
                        if disobey:
                            c.memory.add(w.t, "才不要这么早睡！", 3, "observation")
                        else:
                            brain.start(self.sim, c, "sleep", c.home)

    def _check_goals(self, h, ms):
        w = self.world
        vs = self.sim.systems.get("vehicle")
        for g in h["goals"]:
            if g.get("done"):
                continue
            ok = False
            if g["check"] == "savings":
                ok = sum(m.deposit + m.money for m in ms) >= g.get("value", 20000)
            elif g["check"] == "car":
                ok = vs is not None and any(vs.car_of(m.id) for m in ms)
            elif g["check"] == "house":
                b = w.buildings.get(h["home"])
                ok = b is not None and b.kind == "house" and b.owner in h["members"]
            elif g["check"] == "festival":
                ok = h.get("festival_together", False)
            if ok:
                g["done"] = True
                self.memory(h, f"完成家庭目标：{g['text']}")
                w.bus.emit("household.goal", f"{ms[0].name}一家完成了目标：{g['text']}", [m.id for m in ms], 6)
                for m in ms:
                    from ..agents.brain import nudge_emotion
                    nudge_emotion(m, 0.3)

    # ------------------------------------------------------------ 玩家操作 ----
    def set_rule(self, player, rule: str, on: bool) -> dict:
        h = self.of(player.id)
        if h is None or rule not in RULES:
            return {"ok": False}
        if on and rule not in h["rules"]:
            h["rules"].append(rule)
        elif not on and rule in h["rules"]:
            h["rules"].remove(rule)
        # 家人对规则的看法
        for m in self.members(h):
            if m.is_player:
                continue
            like = (m.p("C") - 0.5) * (1 if on else -1) + (0.2 if rule in ("family_dinner", "weekend_outing") else 0)
            if m.stage == "child" and rule == "kid_bedtime":
                like -= 0.4
            m.r(player.id).affinity = clamp(m.r(player.id).affinity + like * 6, -100, 100)
        return {"ok": True, "rules": h["rules"]}

    def do_chore(self, player) -> None:
        h = self.of(player.id)
        if h is None:
            return
        h["chores"]["done_today"] = h["chores"].get("done_today", 0) + 1
        for m in self.members(h):
            if m.id != player.id and m.stage != "child":
                m.r(player.id).affinity = clamp(m.r(player.id).affinity + 1.5, -100, 100)

    def play_with_kid(self, player) -> list:
        h = self.of(player.id)
        out = []
        if h is None:
            return out
        for c in [m for m in self.members(h) if m.stage == "child"]:
            c.r(player.id).affinity = clamp(c.r(player.id).affinity + 5, -100, 100)
            c.r(player.id).familiarity = clamp(c.r(player.id).familiarity + 3, 0, 100)
            c.needs["social"] = clamp(c.needs["social"] + 30, 0, 100)
            c.needs["fun"] = clamp(c.needs["fun"] + 30, 0, 100)
            c.ext.setdefault("household", {})["played_today"] = True
            c.memory.add(self.world.t, f"{player.name}陪我玩了，好开心！", 5, "event", [player.id])
            out.append(c.name)
        if out:
            self.memory(h, f"{player.name}陪{'、'.join(out)}玩了一会儿")
        return out

    def view(self, name, args):
        if name != "household":
            return None
        aid = args.get("id") or (self.sim.player_sys.player_id or "")
        h = self.of(aid)
        if h is None:
            return {"household": None, "rules_catalog": RULES}
        w = self.world
        ms = self.members(h)
        home = w.buildings.get(h["home"])
        return {"household": {
            **{k: v for k, v in h.items() if k not in ("members",)},
            "home_name": home.name if home else "无",
            "members": [{"id": m.id, "name": m.name, "age": m.age, "stage": m.stage, "is_player": m.is_player,
                         "role": ("我" if m.id == aid else (m.r(aid).kin or m.r(aid).tag) if aid in w.agents else ""),
                         "money": round(m.money), "deposit": round(m.deposit), "loan": round(m.loan),
                         "emotion": m.emotion.get("label"), "happiness": round(m.happiness),
                         "affinity": round(m.r(aid).affinity) if m.id != aid else None,
                         "job": m.public(w)["job"], "action": (m.action or {}).get("label", "")} for m in ms],
            "total": round(sum(m.money + m.deposit - m.loan for m in ms)),
        }, "rules_catalog": RULES}
