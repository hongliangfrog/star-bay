"""媒体：信息/谣言实体、镇圈（社交媒体）、记者采访与新闻。

信息是一等实体：{id, text, source, about, truth, valence, chain, holders, t, mutations}
转述时有概率失真（谣言），失真概率与转述者的神经质、八卦程度相关。
"""
from __future__ import annotations

import logging

from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.media")

DISTORT = [
    ("在谈恋爱", "偷偷订婚了"), ("吵架了", "闹翻了，据说要绝交"), ("倒闭了", "欠了一屁股债跑路了"),
    ("要开", "拿了一大笔神秘投资要开"), ("在讨论", "已经内定了"), ("告白被拒了", "被当众拒绝，哭着跑了"),
    ("生病了", "得了重病"), ("当选", "据说是靠拉票当选"), ("投资", "高利贷"),
]

POST_CHANCE = {"coffee": 0.12, "film": 0.9, "workout": 0.2, "walk_park": 0.1, "movie": 0.25, "drink": 0.15,
               "shopping": 0.2, "attend": 0.5, "work": 0.03, "eat_out": 0.08}
POST_KIND = {"coffee": "coffee", "film": "film", "workout": "workout", "walk_park": "park", "movie": "mood_good",
             "drink": "mood_good", "shopping": "mood_good", "attend": "festival", "work": "work", "eat_out": "coffee"}


class Media:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    # ------------------------------------------------------------ 信息 ----
    def create_info(self, text: str, source: str | None, about: list, valence: float, truth: bool,
                    seed_holders: list | None = None) -> dict:
        w = self.world
        iid = w.ids.next("i")
        info = {"id": iid, "text": text, "source": source, "about": list(about), "truth": truth,
                "valence": valence, "t": w.t, "chain": [], "holders": [], "mutations": 0, "origin": iid}
        w.infos[iid] = info
        for h in seed_holders or []:
            self._learn(w.agents.get(h), info)
        # 清理太旧的信息
        if len(w.infos) > 400:
            old = sorted(w.infos.values(), key=lambda i: i["t"])[:100]
            for o in old:
                w.infos.pop(o["id"], None)
        return info

    def _learn(self, agent, info) -> None:
        if agent is None:
            return
        if info["id"] not in agent.knows:
            agent.knows.append(info["id"])
            agent.knows = agent.knows[-60:]
        if agent.id not in info["holders"]:
            info["holders"].append(agent.id)

    def gossip_for(self, a, b) -> dict | None:
        """a 有什么值得告诉 b 的信息。"""
        w = self.world
        best, best_s = None, 0.0
        for iid in reversed(a.knows[-20:]):
            info = w.infos.get(iid)
            if not info or b.id in info["about"] and info["valence"] < 0:
                continue
            if w.t - info["t"] > clock.MIN_PER_DAY * 5:
                continue
            s = 0.4 + abs(info["valence"]) + (0.5 if iid not in b.knows else -0.3)
            if any(p in b.rel and b.rel[p].familiarity > 20 for p in info["about"]):
                s += 0.4
            if s > best_s:
                best, best_s = info, s
        return best

    def spread(self, iid: str, src, dst) -> None:
        w = self.world
        info = w.infos.get(iid)
        if info is None or src is None or dst is None:
            return
        if iid in dst.knows:
            return
        rng = w.rng
        p_distort = 0.08 + src.p("N") * 0.15 + (0.12 if "八卦" in src.traits else 0) + (0.1 if src.followers > 500 else 0)
        new = info
        if rng.random() < p_distort:
            text = info["text"]
            for a, b in DISTORT:
                if a in text:
                    text = text.replace(a, b, 1)
                    break
            else:
                text = text + rng.choice(["，而且好像还有隐情", "，据说闹得很大", "，听说镇长也知道"])
            new = self.create_info(text, src.id, info["about"], info["valence"] - 0.15, False)
            new["origin"] = info.get("origin", info["id"])
            new["mutations"] = info.get("mutations", 0) + 1
            new["chain"] = info["chain"] + [src.id]
            w.counters["rumors"] = w.counters.get("rumors", 0) + 1
            if new["mutations"] == 1:
                w.bus.emit("rumor", f"谣言在传播：「{text}」", [src.id], 4)
        else:
            info["chain"].append(src.id)
        self._learn(dst, new)
        trust = dst.r(src.id).trust
        dst.memory.add(w.t, f"听{src.name}说：{new['text']}。", 4 + int(abs(new["valence"]) * 3), "news", [src.id] + new["about"])
        # 对所涉人物的看法
        for p in new["about"]:
            if p in (dst.id, src.id) or p not in w.agents:
                continue
            rl = dst.r(p)
            rl.affinity = clamp(rl.affinity + new["valence"] * 6 * trust / 60, -100, 100)
            dst.beliefs[p] = new["text"][:40]

    # ------------------------------------------------------------ 镇圈 ----
    def publish_post(self, agent, text: str, kind: str = "mood", importance: int = 3, image: str | None = None) -> dict:
        w = self.world
        post = {"id": w.ids.next("s"), "author": agent.id, "author_name": agent.name, "text": text[:200],
                "t": w.t, "time": clock.full_str(w.t), "likes": 0, "comments": [], "kind": kind,
                "place": agent.place, "liked_by": []}
        w.posts.append(post)
        if len(w.posts) > 400:
            w.posts = w.posts[-300:]
        agent.last_post_t = w.t
        w.bus.send({"type": "post", "post": self._post_view(post)})
        if importance >= 6:
            w.bus.emit("post", f"{agent.name}在镇圈发帖：「{text[:30]}」", [agent.id], importance)
        return post

    def _post_view(self, p) -> dict:
        return {k: v for k, v in p.items() if k != "liked_by"}

    def maybe_post_after(self, agent, atype: str, place: str) -> None:
        w = self.world
        if agent.is_player:
            return
        p = POST_CHANCE.get(atype, 0.0)
        if not p:
            return
        p *= 0.4 + agent.p("E") + (0.8 if agent.followers > 500 else 0)
        if w.t - agent.last_post_t < 180:
            p *= 0.1
        if w.rng.random() >= p:
            return
        kind = POST_KIND.get(atype, "mood_good")
        if agent.emotion.get("valence", 0) < -0.3 and w.rng.random() < 0.6:
            kind = "mood_bad"
        if agent.partner and w.rng.random() < 0.15:
            kind = "love"
        text = self.sim.mock.post(agent, kind, place=place, fest=place)
        self.publish_post(agent, text, kind)
        if atype == "film":
            gain = int(w.rng.randint(2, 25) * (0.5 + agent.skill("media")))
            agent.followers += gain

    def hourly(self) -> None:
        """居民刷镇圈：点赞、评论、关注。"""
        w = self.world
        rng = w.rng
        recent = [p for p in w.posts[-30:] if w.t - p["t"] < 360]
        if not recent:
            return
        for a in w.living():
            if a.is_player or (a.action or {}).get("type") == "sleep":
                continue
            if rng.random() > 0.25 + a.p("E") * 0.2:
                continue
            p = rng.choice(recent)
            if p["author"] == a.id or a.id in p["liked_by"]:
                continue
            au = w.agents.get(p["author"])
            if au is None:
                continue
            rl = a.r(au.id)
            like_p = 0.35 + rl.affinity / 150 + (0.2 if au.followers > 800 else 0)
            if rng.random() < like_p:
                p["likes"] += 1
                p["liked_by"].append(a.id)
                rl.familiarity = clamp(rl.familiarity + 0.4, 0, 100)
                au.r(a.id).familiarity = clamp(au.r(a.id).familiarity + 0.3, 0, 100)
                if rng.random() < 0.3:
                    au.followers += 1
            if rng.random() < 0.15 + a.p("E") * 0.1:
                sent = "pos" if rl.affinity > 15 else ("neg" if rl.affinity < -20 else "neu")
                c = {"author": a.id, "author_name": a.name, "text": self.sim.mock.comment(sent), "t": w.t}
                p["comments"].append(c)
                p["comments"] = p["comments"][-12:]
                w.bus.send({"type": "post_update", "post": self._post_view(p)})
                if sent == "neg":
                    au.r(a.id).affinity = clamp(au.r(a.id).affinity - 2, -100, 100)
        # 外部粉丝增长（网红）
        for a in w.living():
            if a.followers > 0 and rng.random() < 0.1:
                a.followers += rng.randint(0, 3)

    # ------------------------------------------------------------ 新闻 ----
    def interview(self, reporter, bid: str | None) -> None:
        """记者采访：从当前场所的人那里获得信息与记忆。"""
        w = self.world
        if bid is None:
            return
        people = [o for o in w.occupants(bid) if o.id != reporter.id]
        for o in people[:2]:
            for iid in o.knows[-3:]:
                info = w.infos.get(iid)
                if info:
                    self._learn(reporter, info)
            reporter.r(o.id).familiarity = clamp(reporter.r(o.id).familiarity + 2, 0, 100)
        reporter.memory.add(w.t, f"在{w.buildings[bid].name}做了采访。", 3, "observation", [o.id for o in people[:2]], bid)

    def daily_news(self) -> None:
        """每天傍晚，记者从当天重要事件里挑头条写新闻。"""
        w = self.world
        reporters = [w.agents[j.holder] for j in w.jobs.values()
                     if j.building == "news" and j.holder and j.holder in w.agents and w.agents[j.holder].alive]
        if not reporters:
            return
        day0 = clock.day_start(w.t) - clock.MIN_PER_DAY * 0.5
        evs = [e for e in w.bus.recent if e.t >= day0 and e.importance >= 5 and e.type not in ("post", "talk", "news")]
        if not evs:
            return
        evs.sort(key=lambda e: e.importance, reverse=True)
        rep = reporters[0]
        # 记者的立场会影响选材：和镇长关系紧张的记者更爱报道政府负面
        mayor = w.gov.get("mayor")
        if mayor and rep.r(mayor).affinity < -20:
            evs.sort(key=lambda e: (e.type in ("policy", "proposal_rejected", "business_closed", "fired", "crime")) * 2 + e.importance, reverse=True)
        top = evs[:3]
        art = self.sim.mock.news(rep, top)
        item = {"id": w.ids.next("n"), "t": w.t, "time": clock.full_str(w.t), "title": art["title"], "body": art["body"],
                "author": rep.id, "author_name": rep.name, "events": [e.id for e in top]}
        w.news.append(item)
        if len(w.news) > 120:
            w.news = w.news[-100:]
        self.sim.request_llm_news(rep, item, top)
        w.bus.send({"type": "news", "news": item})
        w.bus.emit("news", f"小镇新闻站发布：{item['title']}", [rep.id], 5, "news")
        rep.reputation = clamp(rep.reputation + 1.5, 0, 100)
        # 看新闻的人获得信息
        info = self.create_info(item["title"], rep.id, top[0].actors[:2], 0.0, True)
        for a in w.living():
            if w.rng.random() < 0.55:
                self._learn(a, info)
                a.memory.add(w.t, f"看到新闻：{item['title']}", 3, "news", top[0].actors[:2])
        if mayor and any(e.type in ("policy", "business_closed", "fired", "crime") for e in top):
            m = w.agents.get(mayor)
            if m:
                m.r(rep.id).affinity = clamp(m.r(rep.id).affinity - 1.5, -100, 100)

    def feed(self, n: int = 60) -> list[dict]:
        return [self._post_view(p) for p in self.world.posts[-n:]][::-1]
