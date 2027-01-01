"""成长系统（v5）：新手引导 / 成就 / 每日目标 / 等级经验 / 关系里程碑。

数据：content/progress/base.yaml。
其他系统在玩家做事时调用 sim.track(trigger, n=1, **ctx)（trigger 如 "talk"、"service:dine_in"、"ride:bus"）。
状态类成就在每小时和每次触发后检查。
奖励：经验在本系统内；金钱一律 gov → 玩家（economy.transfer，余额不足则跳过，货币守恒）。
推送：progress_event（解锁 / 升级 / 步骤完成）与 progress_state（追踪器数据）。
"""
from __future__ import annotations

import logging
import math

from ..core.system import System
from ..engine import clock

log = logging.getLogger("town.progress")


def _match(pattern: str, trigger: str) -> bool:
    """'service:dine_in|cafe_order' 匹配 'service:cafe_order'；'item:*' 匹配任意 item；'ride' 匹配 'ride:bus'。"""
    if not pattern:
        return False
    head, _, tail = pattern.partition(":")
    th, _, tt = trigger.partition(":")
    if head != th:
        return False
    if not tail:
        return True
    if tail == "*":
        return True
    return tt in tail.split("|")


class ProgressSystem(System):
    id, order, version = "progress", 98, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.d: dict = self._blank()
        sim.track = self.track
        self._move_acc = 0.0
        self._last_pos = None

    @staticmethod
    def _blank() -> dict:
        return {"xp": 0, "level": 1, "counts": {}, "tutorial": 0, "tut_progress": 0, "unlocked": {},
                "daily": {"day": -1, "goals": [], "bonus_done": False}, "places": [], "milestones": {}}

    @property
    def cfg(self) -> dict:
        return self.sim.content.progress or {}

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 存档 ----
    def save(self):
        return self.d

    def load(self, data, version):
        self.d = {**self._blank(), **(data or {})}

    # ------------------------------------------------------------ 等级 ----
    def xp_need(self, level: int) -> int:
        lv = self.cfg.get("levels", {})
        return int(float(lv.get("xp_base", 100)) * float(lv.get("xp_growth", 1.35)) ** (level - 1))

    def title(self) -> str:
        titles = self.cfg.get("levels", {}).get("titles", ["新来的"])
        return titles[min(len(titles) - 1, (self.d["level"] - 1) // 2)]

    def add_xp(self, n: int, reason: str = "") -> None:
        if n <= 0 or self.player is None:
            return
        self.d["xp"] += int(n)
        while self.d["xp"] >= self.xp_need(self.d["level"]):
            self.d["xp"] -= self.xp_need(self.d["level"])
            self.d["level"] += 1
            reward = float(self.cfg.get("levels", {}).get("reward_per_level", 60))
            paid = self._pay(reward, "升级补贴")
            self._event("level", {"level": self.d["level"], "title": self.title(), "money": paid,
                                  "text": f"升到 {self.d['level']} 级！称号：{self.title()}"})
            self.world.bus.emit("player.level", f"{self.player.name}升到了 {self.d['level']} 级", [self.player.id], 4)
            self._check_state()

    def _pay(self, amount: float, memo: str) -> float:
        a = self.player
        if a is None or amount <= 0:
            return 0.0
        amount = min(amount, max(0.0, self.world.gov.get("treasury", 0) * 0.02))
        if amount >= 1 and self.sim.economy.transfer("gov", f"agent:{a.id}", round(amount, 0), memo):
            return round(amount, 0)
        return 0.0

    def _reward(self, rw: dict, memo: str) -> dict:
        out = {}
        if rw.get("xp"):
            out["xp"] = int(rw["xp"])
        if rw.get("money"):
            out["money"] = self._pay(float(rw["money"]), memo)
        if out.get("xp"):
            self.add_xp(out["xp"], memo)
        return out

    # ------------------------------------------------------------ 触发 ----
    def track(self, trigger: str, n: float = 1, **ctx) -> None:
        a = self.player
        if a is None or not a.is_player:
            return
        c = self.d["counts"]
        c[trigger] = c.get(trigger, 0) + n
        head = trigger.partition(":")[0]
        if head != trigger:
            c[head] = c.get(head, 0) + n
        if trigger == "enter" and ctx.get("bid") and ctx["bid"] not in self.d["places"]:
            self.d["places"].append(ctx["bid"])
        # 经验
        if head not in ("move", "talk_to"):
            self.add_xp(int(self.cfg.get("xp", {}).get(head, 0) * n), trigger)
        story = getattr(self.sim, "story", None)
        if story is not None:
            try:
                story.on_track(trigger, n, ctx)
            except Exception:
                log.exception("剧情触发失败")
        changed = self._tutorial_step(trigger, n)
        changed |= self._daily_step(trigger, n)
        changed |= self._check_events(trigger)
        changed |= self._check_state()
        if changed or head != "move":
            self.push()

    def _tutorial_step(self, trigger: str, n: float) -> bool:
        tut = self.cfg.get("tutorial", [])
        i = self.d["tutorial"]
        if i >= len(tut):
            return False
        st = tut[i]
        if not _match(st["trigger"], trigger):
            return False
        self.d["tut_progress"] += n
        if self.d["tut_progress"] >= st.get("count", 1):
            rw = self._reward(st.get("reward", {}), f"新手引导：{st['title']}")
            self.d["tutorial"] += 1
            self.d["tut_progress"] = 0
            done = self.d["tutorial"] >= len(tut)
            self._event("tutorial", {"title": st["title"], "reward": rw, "done": done,
                                     "text": f"引导完成：{st['title']}" + ("  · 新手引导全部完成！" if done else "")})
        return True

    def _daily_step(self, trigger: str, n: float) -> bool:
        dl = self.d["daily"]
        changed = False
        for g in dl.get("goals", []):
            if g.get("done") or not _match(g["trigger"], trigger):
                continue
            g["progress"] = min(g["count"], g.get("progress", 0) + n)
            changed = True
            if g["progress"] >= g["count"]:
                g["done"] = True
                rw = self._reward(g.get("reward", {}), "每日目标")
                self._event("daily", {"text": f"每日目标完成：{g['text']}", "reward": rw})
        if changed and dl.get("goals") and all(g.get("done") for g in dl["goals"]) and not dl.get("bonus_done"):
            dl["bonus_done"] = True
            rw = self._reward(self.cfg.get("daily", {}).get("bonus", {}), "每日目标全勤")
            self._event("daily", {"text": "🎯 今日目标全部完成！", "reward": rw, "bonus": True})
        return changed

    def _unlock(self, ach: dict) -> None:
        self.d["unlocked"][ach["id"]] = self.world.t
        self.add_xp(20, "成就")
        self._event("achievement", {"id": ach["id"], "name": ach["name"], "icon": ach.get("icon", "🏅"),
                                    "desc": ach.get("desc", ""), "cat": ach.get("cat", ""),
                                    "text": f"解锁成就：{ach['name']}"})
        a = self.player
        a.memory.add(self.world.t, f"我达成了「{ach['name']}」——{ach.get('desc', '')}", 4, "event")
        self.world.bus.emit("player.achievement", f"{a.name}达成成就「{ach['name']}」", [a.id], 3)

    def _check_events(self, trigger: str) -> bool:
        changed = False
        c = self.d["counts"]
        for ach in self.cfg.get("achievements", []):
            if ach["id"] in self.d["unlocked"] or not ach.get("trigger"):
                continue
            if not _match(ach["trigger"], trigger):
                continue
            pat = ach["trigger"]
            head, _, tail = pat.partition(":")
            if tail and tail != "*":
                total = sum(c.get(f"{head}:{t}", 0) for t in tail.split("|"))
            else:
                total = c.get(head, 0)
            if total >= ach.get("count", 1):
                self._unlock(ach)
                changed = True
        return changed

    def _state_ok(self, cond: str) -> bool:
        a = self.player
        w = self.world
        if a is None:
            return False
        name, op, val = cond.partition(">=")
        v = float(val) if op else 0.0
        if name == "money":
            return a.money + a.deposit >= v
        if name == "friends":
            return sum(1 for o, rl in a.rel.items() if o in w.agents and w.agents[o].r(a.id).affinity > 40) >= v
        if name == "level":
            return self.d["level"] >= v
        if name == "places":
            return len(self.d["places"]) >= v
        if name == "landmarks":
            album = a.ext.get("album", [])
            spots = {"钟楼", "星湾大桥", "摩天轮", "城门", "灯塔"}
            return len({p.get("subject") for p in album} & spots) >= v
        if name.startswith("skill:"):
            return a.skills.get(name[6:], 0) >= v
        if name == "best_friend":
            return any(o in w.agents and w.agents[o].r(a.id).affinity > 80 for o in a.rel)
        if name == "dating":
            return any(rl.status == "dating" for rl in a.rel.values()) or bool(a.partner)
        if name == "married":
            return bool(a.partner)
        if name == "job":
            return bool(a.job)
        if name == "house":
            b = w.buildings.get(a.home)
            return bool(b and b.owner == a.id)
        if name == "car":
            vs = self.sim.systems.get("vehicle")
            return bool(vs and vs.car_of(a.id))
        if name == "bike":
            ts = self.sim.systems.get("transit")
            return bool(ts and ts.owned)
        return False

    def _check_state(self) -> bool:
        changed = False
        for ach in self.cfg.get("achievements", []):
            if ach["id"] in self.d["unlocked"] or not ach.get("state"):
                continue
            if self._state_ok(ach["state"]):
                self._unlock(ach)
                changed = True
        return changed

    # ------------------------------------------------------------ 每日 ----
    def _roll_daily(self) -> None:
        w = self.world
        day = clock.day_index(w.t)
        dl = self.d["daily"]
        if dl.get("day") == day:
            return
        cfg = self.cfg.get("daily", {})
        pool = [g for g in cfg.get("pool", []) if self.d["level"] >= g.get("min_level", 1)]
        w.rng.shuffle(pool)
        self.d["daily"] = {"day": day, "bonus_done": False,
                           "goals": [{**g, "progress": 0, "done": False} for g in pool[:int(cfg.get("count", 3))]]}
        if self.player is not None:
            self._event("daily_new", {"text": "新的一天，新的目标！打开右侧追踪器查看"})

    # ------------------------------------------------------------ 关系里程碑 ----
    def _milestones(self) -> None:
        a = self.player
        w = self.world
        ms = self.cfg.get("milestones", [])
        if a is None or not ms:
            return
        ps = self.sim.player_sys
        for oid in list(a.rel.keys()):
            o = w.agents.get(oid)
            if o is None or o.is_player or not o.alive:
                continue
            aff = o.r(a.id).affinity
            reached = self.d["milestones"].get(oid, 0)
            for m in ms:
                if aff >= m["at"] > reached:
                    self.d["milestones"][oid] = m["at"]
                    reached = m["at"]
                    o.memory.add(w.t, f"我和{a.name}的关系更近了一步（{m['tag']}）。", 6, "event", [a.id])
                    if ps:
                        ps.message(o, a, m["text"])
                    life = getattr(self.sim, "life", None)
                    if life is not None and m["at"] >= 45:
                        life.add(a, "new_friend", f"和{o.name}成了{m['tag']}")
                        life.d["day_stats"].setdefault("friends", []).append(o.name)
                    self._event("milestone", {"text": f"你和{o.name}成为了{m['tag']}", "npc": o.id, "name": o.name, "tag": m["tag"]})

    # ------------------------------------------------------------ 生命周期 ----
    def on_hour(self):
        if self.player is None:
            return
        self._roll_daily()
        self._milestones()
        if self._check_state():
            self.push()

    def on_load(self):
        self._roll_daily()

    def setup(self):
        self._roll_daily()

    def on_player_pos(self, pos) -> None:
        """由 player.update_pos 调用：累计步行距离（新手引导第一步）。"""
        if self._last_pos is not None:
            d = math.hypot(pos[0] - self._last_pos[0], pos[1] - self._last_pos[1])
            if d < 15:
                self._move_acc += d
        self._last_pos = list(pos)
        if self._move_acc >= 5:
            n = self._move_acc
            self._move_acc = 0.0
            self.track("move", n)

    # ------------------------------------------------------------ 推送 / 视图 ----
    def _event(self, kind: str, data: dict) -> None:
        self.world.bus.send({"type": "progress_event", "kind": kind, **data})

    def state(self) -> dict:
        tut = self.cfg.get("tutorial", [])
        i = self.d["tutorial"]
        cur = tut[i] if i < len(tut) else None
        dl = self.d["daily"]
        return {"level": self.d["level"], "xp": self.d["xp"], "xp_need": self.xp_need(self.d["level"]), "title": self.title(),
                "tutorial": ({"index": i, "total": len(tut), "title": cur["title"], "text": cur["text"],
                              "progress": round(self.d["tut_progress"]), "count": cur.get("count", 1)} if cur else None),
                "daily": [{"text": g["text"], "progress": round(g.get("progress", 0)), "count": g["count"], "done": g.get("done", False)}
                          for g in dl.get("goals", [])],
                "daily_bonus": dl.get("bonus_done", False),
                "achievements": {"unlocked": len(self.d["unlocked"]), "total": len(self.cfg.get("achievements", []))}}

    def push(self) -> None:
        self.world.bus.send({"type": "progress_state", **self.state()})

    def view(self, name, args):
        if name == "state":
            return self.state()
        if name == "achievements":
            un = self.d["unlocked"]
            c = self.d["counts"]
            out = []
            for ach in self.cfg.get("achievements", []):
                prog = None
                if ach.get("trigger") and ach["id"] not in un:
                    head, _, tail = ach["trigger"].partition(":")
                    total = sum(c.get(f"{head}:{t}", 0) for t in tail.split("|")) if tail and tail != "*" else c.get(head, 0)
                    prog = [min(int(total), int(ach.get("count", 1))), int(ach.get("count", 1))]
                out.append({"id": ach["id"], "name": ach["name"], "icon": ach.get("icon", "🏅"), "desc": ach.get("desc", ""),
                            "cat": ach.get("cat", ""), "unlocked": ach["id"] in un,
                            "time": clock.full_str(un[ach["id"]]) if ach["id"] in un else "", "progress": prog})
            return {"achievements": out, **self.state()}
        if name == "ai":
            return self.sim.llm.status()
        return None

    def command(self, client, msg):
        if msg.get("type") == "progress_ping":
            what = str(msg.get("what", ""))[:48]
            if what in ("phone",):
                self.track(what)
            # v45：剧情关卡 / 客户端玩法事件 → ev:<名字>（只计数 + 推进剧情；不给 xp / 金钱）
            elif what.startswith("ev:") and what[3:].replace("_", "").isalnum():
                self.track(what)
            return {"ok": True}
        return None
