"""1.2 社交账本（计划 §3.2 / P2）：把 AI 居民的「后果」变成玩家看得见的东西。
- 《星湾晨报》：每天 06:00 从过去 24 小时的事件里挑 3~5 条（有主人公参与的优先），加一栏「街谈巷议」（关于主人公的传闻）。
  有大模型时一次调用改写成报纸口吻（玩家睡觉时跑，算后台调用），没有就用模板，内容以真实事件为准。
- 关系卡：每位具名居民——关系、好感、TA 记得的和你有关的事、当前心结进度、你们之间的约定。
- 深聊结果卡：一轮深聊结束后，对比开始前的快照，给出好感变化 / 新记住的事 / 新约定 / 心结进展。
协议：get_view {system: "ledger", name: "paper" | "people" | "person", args: {npc}}；
推送：morning_paper {paper}（每天一次）、deep_chat 结束的 talk_stream done 消息里带 result（dialogue_llm 调 deep_snapshot / deep_result）。
"""
from __future__ import annotations

import logging

from ..core.system import System
from ..engine import clock

log = logging.getLogger("town.ledger")

SKIP_TYPES = {"post", "talk", "tick", "move", "arrive", "news", "weather", "hour", "chat"}
TAG_ICON = {"you": "⭐", "town": "🏘", "rumor": "🗣", "promise": "🤝", "heart": "💗", "news": "📰"}
PAPER_KEEP = 14
LOG_KEEP_MIN = 2 * 1440


class LedgerSystem(System):
    id, order, version = "ledger", 75, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.d = {"papers": [], "log": [], "paper_day": -1}
        self._snap: dict = {}
        sim.ledger = self
        sim.world.bus.subscribe(self._on_any)

    # ------------------------------------------------------------ 存档 ----
    def save(self) -> dict:
        return self.d

    def load(self, data: dict, version: int) -> None:
        self.d = {"papers": list(data.get("papers") or []), "log": list(data.get("log") or []),
                  "paper_day": int(data.get("paper_day", -1))}

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 事件采集 ----
    def _on_any(self, ev) -> None:
        if ev.type in SKIP_TYPES or not ev.text:
            return
        p = self.player
        mine = p is not None and p.id in (ev.actors or [])
        score = int(ev.importance) + (5 if mine else 0)
        if score < 5:
            return
        self.d["log"].append({"t": ev.t, "type": ev.type, "text": ev.text[:120], "score": score, "mine": mine,
                              "actors": list(ev.actors or [])[:4]})
        if len(self.d["log"]) > 600:
            self.d["log"] = self.d["log"][-400:]

    # ------------------------------------------------------------ 晨报 ----
    def on_hour(self) -> None:
        w = self.world
        day = clock.day_index(w.t)
        if self.d["paper_day"] == day or clock.hour(w.t) < 6:
            return
        self.d["paper_day"] = day
        paper = self.compose(day)
        self.d["papers"].append(paper)
        self.d["papers"] = self.d["papers"][-PAPER_KEEP:]
        self.d["log"] = [e for e in self.d["log"] if w.t - e["t"] < LOG_KEEP_MIN]
        w.bus.send({"type": "morning_paper", "paper": paper})
        if self.sim.llm.available(w.speed) and paper["items"]:
            self.sim._spawn(self._polish(paper))

    def compose(self, day: int) -> dict:
        """模板版晨报：只用真实发生的事。大模型版在 _polish 里覆盖标题和正文（条数、来源不变）。"""
        w, p = self.world, self.player
        since = w.t - 1440
        items: list[dict] = []
        seen: set = set()

        def add(tag: str, title: str, text: str, ref: str = "") -> None:
            key = (title, text)
            if key in seen or len(items) >= 6:
                return
            seen.add(key)
            items.append({"tag": tag, "icon": TAG_ICON.get(tag, "•"), "title": title[:24], "text": text[:140], "ref": ref})

        words = self.sim.systems.get("words")
        if words is not None and p is not None:
            for pr in words.d.get("promises", []):
                if pr.get("t", 0) >= since - 1440 and pr.get("status") in ("kept", "broken") and not pr.get("in_paper"):
                    pr["in_paper"] = True
                    npc = w.agents.get(pr.get("npc"))
                    nm = npc.name if npc else "某位居民"
                    if pr["status"] == "kept":
                        add("promise", f"说到做到：{nm}的约定", f"{pr.get('what', '')}——如约兑现。", pr.get("npc", ""))
                    else:
                        add("promise", f"爽约：{nm}白等了一场", f"{pr.get('what', '')}——有人没有到场。{nm}看起来有点失落。", pr.get("npc", ""))
        evs = [e for e in self.d["log"] if e["t"] >= since]
        evs.sort(key=lambda e: e["score"], reverse=True)
        for e in evs:
            if len(items) >= 4:
                break
            if any(it["text"] == e["text"] or it["title"] == e["text"][:24] for it in items):
                continue
            txt = e["text"].replace(p.name, "你") if (e["mine"] and p is not None and p.name) else e["text"]
            head = _headline({"text": txt})
            # 短事件标题就是全文：正文留空，界面只显示标题（实机截图里标题、正文重复一遍）
            add("you" if e["mine"] else "town", head, "" if head == txt[:24] else txt, e["type"])
        if p is not None:
            rumor = self._rumor(since)
            if rumor:
                add("rumor", "街谈巷议", rumor)
        if w.news:
            n = w.news[-1]
            if n.get("t", 0) >= since:
                add("news", str(n.get("title", "")), str(n.get("body", ""))[:140], "news")
        if not items:
            add("town", "平静的一天", "星湾昨天没什么大事。海风照常吹，咖啡馆照常开门。")
        return {"day": day, "date": " ".join(clock.full_str(w.t).split(" ")[:3]), "items": items, "polished": False}

    def _rumor(self, since: float) -> str:
        """关于主人公、昨天才传开的话（words._relay 写进第三人记忆的 gossip）。"""
        p = self.player
        for a in self.world.agents.values():
            if a.is_player:
                continue
            for m in reversed(a.memory.items[-40:]):
                if m.t < since:
                    break
                if m.kind == "gossip" and p.id in m.people:
                    return f"有人听{a.name}说起你：「{m.text.split('：', 1)[-1][:60]}」"
        return ""

    async def _polish(self, paper: dict) -> None:
        sim = self.sim
        try:
            lines = "\n".join(f"{i + 1}. [{it['tag']}] {it['title']}｜{it['text']}" for i, it in enumerate(paper["items"]))
            sys_p, user_p = sim.prompts.render("morning_paper", items=lines, n=len(paper["items"]),
                                               player=(self.player.name if self.player else "主人公"))
            out = await sim.llm.chat_json(sys_p, user_p, "small", 700, 0.7,
                                          validate=lambda d: isinstance(d.get("items"), list) and len(d["items"]) == len(paper["items"]))
        except Exception:
            log.exception("晨报改写失败（保留模板版）")
            return
        if not out:
            return
        for it, new in zip(paper["items"], out["items"]):
            if isinstance(new, dict) and isinstance(new.get("title"), str) and isinstance(new.get("text"), str):
                it["title"], it["text"] = new["title"][:24] or it["title"], new["text"][:160] or it["text"]
        paper["polished"] = True
        self.world.bus.send({"type": "morning_paper", "paper": paper, "update": True})

    # ------------------------------------------------------------ 关系卡 ----
    def person(self, npc) -> dict:
        p, w = self.player, self.world
        words = self.sim.systems.get("words")
        rl = npc.r(p.id) if p is not None else None
        mems = []
        if p is not None:
            ms = [m for m in npc.memory.items if p.id in m.people]
            ms.sort(key=lambda m: (m.importance, m.t), reverse=True)
            mems = [{"text": m.text, "time": clock.full_str(m.t), "imp": m.importance} for m in ms[:6]]
        heart = None
        if words is not None:
            q = words.d.get("quests", {}).get(npc.id)
            if q:
                heart = {"title": q.get("title", ""), "progress": round(float(q.get("progress", 0))), "solved": bool(q.get("solved"))}
        prom = []
        if words is not None:
            prom = [{"what": x.get("what", ""), "status": x.get("status", "open"), "time": clock.full_str(x.get("t", 0))}
                    for x in words.d.get("promises", []) if x.get("npc") == npc.id][-5:]
        inv = self.sim.systems.get("invites")
        secrets = inv.secrets_of(npc.id) if inv is not None else []
        return {"id": npc.id, "name": npc.name, "occupation": npc.occupation, "age": npc.age, "secrets": secrets,
                "tag": rl.tag if rl else "陌生人", "affinity": round(rl.affinity) if rl else 0,
                "trust": round(rl.trust) if rl else 0, "note": rl.note if rl else "",
                "thought": getattr(npc, "thought", "") or "", "emotion": (npc.emotion or {}).get("label", ""),
                "memories": mems, "heart": heart, "promises": prom}

    def view(self, name: str, args: dict) -> dict | None:
        w = self.world
        if name == "paper":
            papers = self.d["papers"]
            if papers:
                self.sim.track("paper_read")          # 1.2：主线目标「读一份晨报」
            return {"today": papers[-1] if papers else None,
                    "archive": [{"day": x["day"], "date": x["date"], "head": (x["items"][0]["title"] if x["items"] else "")}
                                for x in papers[:-1]][::-1]}
        if name == "people":
            if self.player is None:
                return {"people": []}
            rows = [self.person(a) for a in w.agents.values() if not a.is_player and a.alive and a.stage != "child"]
            rows.sort(key=lambda r: (-r["affinity"], r["name"]))
            return {"people": rows}
        if name == "person":
            a = w.agents.get(str(args.get("npc", "")))
            return self.person(a) if a is not None and self.player is not None else None
        return None

    # ------------------------------------------------------------ 深聊结果卡 ----
    def deep_snapshot(self, key: str) -> None:
        a = self.world.agents.get(key)
        if a is None or self.player is None:
            return
        c = self.person(a)
        self._snap[key] = {"affinity": c["affinity"], "mem_n": len([m for m in a.memory.items if self.player.id in m.people]),
                           "prom": len(c["promises"]), "heart": (c["heart"] or {}).get("progress", 0)}

    def deep_result(self, key: str) -> dict | None:
        s = self._snap.pop(key, None)
        a = self.world.agents.get(key)
        if s is None or a is None or self.player is None:
            return None
        c = self.person(a)
        mine = [m for m in a.memory.items if self.player.id in m.people]
        new_m = [m.text for m in mine[s["mem_n"]:]][-3:]
        new_p = [x["what"] for x in c["promises"][s["prom"]:]] if len(c["promises"]) > s["prom"] else []
        heart = (c["heart"] or {}).get("progress", 0)
        return {"npc": key, "name": a.name, "affinity_delta": c["affinity"] - s["affinity"], "affinity": c["affinity"],
                "tag": c["tag"], "new_memories": new_m, "new_promises": new_p,
                "heart_delta": heart - s["heart"], "heart_title": (c["heart"] or {}).get("title", "")}


def _headline(e: dict) -> str:
    t = e["text"]
    for sep in ("，", "：", "。"):
        if sep in t[:26]:
            return t.split(sep, 1)[0][:24]
    return t[:20]
