"""目标与任务（G4）：人生目标（玩家可选）+ 日常任务。委托由 player 系统维护。"""
from __future__ import annotations

from ..core.system import System
from ..engine.util import clamp

LIFE_GOALS = {
    "mayor": {"name": "成为镇长", "desc": "在镇长选举中胜出", "steps": ["认识 8 位居民", "声望达到 60", "当选镇长"]},
    "owner": {"name": "开一家自己的店", "desc": "拥有一家营业中的店铺", "steps": ["存款达到 6000", "开店", "店铺连续 7 天盈利"]},
    "family": {"name": "组建幸福家庭", "desc": "结婚生子，家庭氛围良好", "steps": ["谈一场恋爱", "结婚", "有一个孩子"]},
    "influencer": {"name": "成为镇圈大V", "desc": "镇圈粉丝达到 1000", "steps": ["发 5 条帖子", "粉丝 300", "粉丝 1000"]},
    "rich": {"name": "财务自由", "desc": "净资产达到 10 万", "steps": ["净资产 2 万", "净资产 5 万", "净资产 10 万"]},
}

DAILY = [
    {"id": "meet2", "text": "今天和 2 个人聊天", "check": "talks", "value": 2, "reward": 30},
    {"id": "save", "text": "今天存下 200 镇币", "check": "save", "value": 200, "reward": 20},
    {"id": "workout", "text": "去运动一次（健身 / 跑步 / 篮球）", "check": "action", "value": ["workout", "jog", "basketball"], "reward": 20},
    {"id": "family", "text": "陪家人做一件事", "check": "action", "value": ["play_kid", "chores", "cook"], "reward": 25},
]


class QuestSystem(System):
    id, order, version = "quest", 95, 1
    events = ("player.talk", "election", "startup", "marriage", "birth", "dating")

    def __init__(self, sim):
        super().__init__(sim)
        self.goal: str | None = None
        self.progress: list[bool] = []
        self.daily: list[dict] = []
        self.stats: dict = {"talks_today": 0, "money_start": 0.0, "actions_today": []}

    def save(self):
        return {"goal": self.goal, "progress": self.progress, "daily": self.daily, "stats": self.stats}

    def load(self, data, version):
        self.goal = data.get("goal")
        self.progress = data.get("progress", [])
        self.daily = data.get("daily", [])
        self.stats = data.get("stats", self.stats)

    def player(self):
        return self.sim.player_sys.player if getattr(self.sim, "player_sys", None) else None

    def set_goal(self, gid: str) -> dict:
        if gid not in LIFE_GOALS:
            return {"ok": False}
        self.goal = gid
        self.progress = [False] * len(LIFE_GOALS[gid]["steps"])
        a = self.player()
        if a:
            a.goals = [{"text": LIFE_GOALS[gid]["name"], "kind": "life"}] + [g for g in a.goals if g.get("kind") != "life"]
        return {"ok": True}

    def on_event(self, ev):
        a = self.player()
        if a and ev.type == "player.talk" and a.id in ev.actors:
            self.stats["talks_today"] = self.stats.get("talks_today", 0) + 1
        self.evaluate()

    def on_hour(self):
        a = self.player()
        if a and a.action:
            t = a.action.get("type")
            acts = self.stats.setdefault("actions_today", [])
            if t and t not in acts:
                acts.append(t)
        self.evaluate()

    def on_day(self):
        a = self.player()
        if a is None:
            return
        rng = self.world.rng
        self.daily = [dict(d, done=False) for d in rng.sample(DAILY, 2)]
        self.stats = {"talks_today": 0, "money_start": a.money + a.deposit, "actions_today": []}
        self.world.bus.send({"type": "quest_daily", "daily": self.daily})

    def evaluate(self):
        w = self.world
        a = self.player()
        if a is None:
            return
        # 日常
        for d in self.daily:
            if d.get("done"):
                continue
            ok = False
            if d["check"] == "talks":
                ok = self.stats.get("talks_today", 0) >= d["value"]
            elif d["check"] == "save":
                ok = a.money + a.deposit - self.stats.get("money_start", 0) >= d["value"]
            elif d["check"] == "action":
                ok = any(x in self.stats.get("actions_today", []) for x in d["value"])
            if ok:
                d["done"] = True
                self.sim.economy.transfer("gov", f"agent:{a.id}", d["reward"], "日常奖励（社区积分兑换）")
                a.reputation = clamp(a.reputation + 0.5, 0, 100)
                w.bus.send({"type": "notification", "kind": "quest", "text": f"✅ 完成日常：{d['text']}（+{d['reward']}）"})
        # 人生目标
        if not self.goal:
            return
        g = LIFE_GOALS[self.goal]
        checks = self._goal_checks(a)
        for i, ok in enumerate(checks):
            if ok and not self.progress[i]:
                self.progress[i] = True
                w.bus.send({"type": "notification", "kind": "quest", "text": f"🎯 人生目标进度：{g['steps'][i]}"})
                if all(self.progress):
                    w.bus.emit("player.life_goal", f"{a.name}实现了人生目标：{g['name']}", [a.id], 9)
                    w.history.append({"t": w.t, "day": w.day(), "text": f"{a.name}实现人生目标：{g['name']}"})

    def _goal_checks(self, a) -> list[bool]:
        w = self.world
        known = sum(1 for rl in a.rel.values() if rl.familiarity >= 15)
        net = a.money + a.deposit - a.loan
        own_biz = [b for b in w.businesses.values() if b.owner == a.id and b.status == "open"]
        posts = sum(1 for p in w.posts if p["author"] == a.id)
        dating = any(rl.status in ("dating", "married") for rl in a.rel.values())
        return {
            "mayor": [known >= 8, a.reputation >= 60, w.gov.get("mayor") == a.id],
            "owner": [net >= 6000, bool(own_biz), any(sum(b.revenue_hist[-7:]) > 0 and len(b.revenue_hist) >= 7 for b in own_biz)],
            "family": [dating, bool(a.partner), bool(a.children)],
            "influencer": [posts >= 5, a.followers >= 300, a.followers >= 1000],
            "rich": [net >= 20000, net >= 50000, net >= 100000],
        }[self.goal]

    def view(self, name, args):
        if name != "quests":
            return None
        ps = self.sim.player_sys
        return {"goal": self.goal, "goal_info": LIFE_GOALS.get(self.goal) if self.goal else None, "progress": self.progress,
                "life_goals": LIFE_GOALS, "daily": self.daily,
                "favors": [r for r in ps.requests.values()][-30:] if ps else []}

    def command(self, client, msg):
        if msg.get("type") == "set_life_goal":
            return self.set_goal(str(msg.get("goal", "")))
        return None
