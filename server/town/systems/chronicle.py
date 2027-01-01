"""编年史：每日《星湾日报》与大事记。"""
from __future__ import annotations

from ..engine import clock


class Chronicle:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    def daily(self, day: int, stats: dict) -> dict:
        """在新的一天开始时，为刚过去的 day 生成日报。"""
        w = self.world
        t0 = clock.at(day, 0)
        t1 = t0 + clock.MIN_PER_DAY
        evs = [e for e in w.bus.recent if t0 <= e.t < t1 and e.type not in ("weather", "post", "news", "talk")]
        evs.sort(key=lambda e: (e.importance, e.t), reverse=True)
        # 挑有代表性的对话一条
        talks = [e for e in w.bus.recent if t0 <= e.t < t1 and e.type == "talk" and e.data.get("lines")]
        rep = self.sim.mock.daily_report(day, evs, stats)
        if talks:
            tk = max(talks, key=lambda e: e.importance)
            ln = max(tk.data["lines"], key=lambda x: len(x["t"]))
            rep["body"] += f"\n【街头声音】{ln['n']}：「{ln['t'][:40]}」"
        item = {"day": day + 1, "t": w.t, "title": rep["title"], "body": rep["body"],
                "headlines": [e.text for e in evs[:6]], "stats": stats}
        w.chronicle.append(item)
        if len(w.chronicle) > 150:
            w.chronicle = w.chronicle[-120:]
        w.bus.send({"type": "chronicle", "item": item})
        self.sim.request_llm_report(item, evs[:8])
        return item

    def view(self) -> dict:
        w = self.world
        return {"daily": w.chronicle[-30:][::-1], "history": w.history[-200:][::-1]}
