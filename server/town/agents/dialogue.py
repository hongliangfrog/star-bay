"""面对面对话（方案 7.2）。

流程：发起判定 → 选话题（剧本骨架） → 逐句生成（LLM 或 Mock） → 结算。
对话在游戏时间中逐句推进（每句间隔若干游戏分钟），客户端显示气泡。
LLM 模式下每句台词异步生成；未返回前对话暂停在当前句，超时则该句降级为 Mock。
"""
from __future__ import annotations

import asyncio
import logging

from ..engine import clock
from ..engine.util import clamp, dist
from .actions import ACTIONS
from .brain import nudge_emotion

log = logging.getLogger("town.dialogue")

TALK_RADIUS = 14.0
MAX_TURNS = 8
LINE_GAP = 1.4        # 两句之间的游戏分钟
BUBBLE_MIN = 3.5      # 气泡最短停留（游戏分钟）


class Conversation:
    def __init__(self, cid, a, b, topics, place):
        self.id = cid
        self.a = a
        self.b = b
        self.steps: list[dict] = []
        self.topics = topics
        self.place = place
        self.lines: list[dict] = []
        self.next_t = 0.0
        self.pending: asyncio.Task | None = None
        self.pending_since = 0.0
        self.outcomes: list[dict] = []
        self.mood_a = 0.0
        self.mood_b = 0.0
        self.ended = False
        self.use_llm = False
        self.player: str | None = None

    def people(self):
        return [self.a, self.b]


class DialogueSystem:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    # ------------------------------------------------------------ 发起判定 ----
    def on_arrive(self, agent) -> None:
        self.try_start(agent)

    def tick(self) -> None:
        w = self.world
        # 推进进行中的对话
        for conv in list(w.conversations.values()):
            self._advance(conv)
        # 随机发起：每步抽样少量空闲居民
        idle = [a for a in w.living() if not a.convo and not a.path and not a.is_player
                and (a.action or {}).get("type") not in ("sleep", "nap", "work_focus")]
        w.rng.shuffle(idle)
        for a in idle[:3]:
            self.try_start(a)

    def _want(self, a, b) -> float:
        """a 想和 b 聊天的倾向 0~1。"""
        w = self.world
        rl = a.r(b.id)
        need = (100 - a.needs["social"]) / 100
        base = 0.08 + need * 0.35 + a.p("E") * 0.25
        base += clamp(rl.affinity, -60, 80) / 250
        base += rl.romance / 200
        if rl.familiarity < 5:
            base *= 0.35 + a.p("E") * 0.8
        if rl.affinity < -35:
            base += 0.08 * a.p("N")  # 想吵架
        since = (w.t - rl.last_t) if rl.last_t >= 0 else 9999
        if since < 180:
            base *= 0.08
        elif since < 600:
            base *= 0.5
        act = (a.action or {}).get("type")
        if act == "work":
            base *= 0.25
        if act in ("talk", "attend", "coffee", "drink", "hangout", "eat_out", "wander", "walk_park"):
            base *= 1.4
        if w.t - a.last_talk_t < 40:
            base *= 0.2
        return clamp(base, 0, 0.95)

    def try_start(self, a) -> bool:
        w = self.world
        if a.convo or a.path or not a.alive or a.is_player:
            return False
        if (a.action or {}).get("type") in ("sleep", "nap", "shower", "movie"):
            return False
        if w.t - a.last_talk_t < 20:
            return False
        near = []
        for b in w.living():
            if b.id == a.id or b.convo or b.path or b.is_player:
                continue
            if (b.action or {}).get("type") in ("sleep", "nap", "shower", "movie"):
                continue
            same_place = a.place and b.place == a.place
            if not same_place and dist(a.pos, b.pos) > TALK_RADIUS:
                continue
            near.append(b)
        if not near:
            return False
        w.rng.shuffle(near)
        for b in near[:4]:
            pa = self._want(a, b)
            pb = self._want(b, a)
            # 对方也要愿意（除非是熟人）
            if w.rng.random() < pa * 0.5 and w.rng.random() < 0.35 + pb:
                self.start(a, b)
                return True
        return False

    # ------------------------------------------------------------ 剧本 ----
    def _script(self, a, b) -> list[dict]:
        """选话题，生成一段 3~8 句的对话骨架；每步 {speaker, kind, role, ...}。"""
        w = self.world
        rng = w.rng
        ra, rb = a.r(b.id), b.r(a.id)
        steps: list[dict] = []

        def pair(kind, **kw):
            steps.append({"speaker": "a", "kind": kind, "role": "open", **kw})
            steps.append({"speaker": "b", "kind": kind, "role": "reply", **kw})

        steps.append({"speaker": "a", "kind": "greet", "role": "open"})
        steps.append({"speaker": "b", "kind": "greet", "role": "reply"})
        topics: list[tuple[str, float]] = [("small", 1.0)]
        if a.goals and ra.familiarity > 25:
            topics.append(("goal", 0.6 + ra.affinity / 100))
        common = [i for i in a.interests if i in b.interests]
        if a.interests:
            topics.append(("interest", 0.5 + 0.8 * bool(common)))
        info = self.sim.media.gossip_for(a, b)
        if info:
            topics.append(("gossip", 0.8 + a.p("E") * 0.6 + (0.8 if "八卦" in a.traits else 0)))
        if b.emotion.get("valence", 0) < -0.25 and ra.affinity > 15:
            topics.append(("comfort", 1.2 + a.p("A")))
        if ra.affinity > 20 and a.needs["social"] < 70:
            topics.append(("invite", 0.55 + a.p("E") * 0.5))
        if ra.romance > 25 and not ra.status and a.romance_open and b.romance_open and ra.familiarity > 20:
            topics.append(("compliment", 0.7 + ra.romance / 80))
        if ra.romance > 60 and not ra.status and ra.familiarity > 35 and a.romance_open:
            topics.append(("confess", 0.4 + (ra.romance - 60) / 50 + (1 - a.p("N")) * 0.3))
        if ra.status == "dating" and ra.romance > 75 and ra.familiarity > 70 and not a.partner:
            topics.append(("propose", 0.25 + (ra.romance - 75) / 40))
        if ra.affinity < -25:
            topics.append(("argue", 0.6 + a.p("N") + (1 - a.p("A"))))
        gv = self.world.gov
        if gv.get("campaign") or self.world.gov["policy_history"]:
            topics.append(("politics", 0.35 + ("politics" in a.ambition) * 0.8))
        if ("business" in a.ambition or "wealth" in a.ambition) and ("business" in b.ambition or "wealth" in b.ambition):
            topics.append(("business", 0.9))
        if self.world.news and w.t - self.world.news[-1]["t"] < 1440:
            topics.append(("news", 0.5))
        n_topics = 1 if ra.familiarity < 10 else rng.choice([1, 2, 2, 3])
        chosen = []
        pool = list(topics)
        for _ in range(n_topics):
            if not pool:
                break
            from ..engine.util import weighted_choice
            tp = weighted_choice(rng, pool, [p[1] for p in pool])
            pool.remove(tp)
            chosen.append(tp[0])
        # 高风险话题放最后
        order = {"confess": 9, "propose": 10, "argue": 8, "invite": 7}
        chosen.sort(key=lambda k: order.get(k, 0))
        for k in chosen:
            if k == "goal":
                pair("goal", goal=a.goals[0]["text"])
            elif k == "interest":
                it = rng.choice(common) if common else rng.choice(a.interests)
                pair("interest", interest=it)
            elif k == "gossip" and info:
                known = info["id"] in b.knows
                pair("gossip", info_id=info["id"], info_text=info["text"], valence=info.get("valence", 0), known=known)
            elif k == "comfort":
                pair("comfort")
            elif k == "invite":
                inv = self._make_invite(a, b)
                if inv:
                    pair("invite", **inv)
            elif k == "compliment":
                pair("compliment")
            elif k == "confess":
                accept = self._accept_romance(b, a)
                pair("confess", accepted=accept)
            elif k == "propose":
                accept = self._accept_romance(b, a, marriage=True)
                pair("propose", accepted=accept)
            elif k == "argue":
                sub = "journalist" if (a.id != "zhao_yiming" and b.occupation == "记者") else ("politics" if w.gov.get("policy_history") and w.rng.random() < 0.4 else "personal")
                pair("argue", sub=sub, policy_opinion=rng.choice(["加税", "乱花钱", "什么都搞数字化", "不管老百姓死活"]))
                if a.p("A") + b.p("A") > 1.0 or rng.random() < 0.35:
                    steps.append({"speaker": "a", "kind": "argue", "role": "soft"})
            elif k == "politics":
                mayor = w.name_of(w.gov.get("mayor")) if w.gov.get("mayor") else "镇长"
                pol = w.gov["policy_history"][-1]["title"] if w.gov.get("policy_history") else "新政策"
                pair("politics", mayor=mayor, policy=pol, stance_key=self.sim.governance.stance_key(b))
            elif k == "business":
                interested = self.sim.economy.investment_interest(b, a)
                pair("business", interested=interested)
            elif k == "news":
                pair("news", headline=w.news[-1]["title"])
            else:
                pair("small")
        if rng.random() < 0.5 and len(steps) < 6:
            pair("small")
        steps.append({"speaker": "a" if rng.random() < 0.5 else "b", "kind": "farewell", "role": "open"})
        steps.append({"speaker": "b" if steps[-1]["speaker"] == "a" else "a", "kind": "farewell", "role": "reply"})
        return steps[:MAX_TURNS + 2]

    def _accept_romance(self, target, suitor, marriage=False) -> bool:
        rl = target.r(suitor.id)
        if not target.romance_open or target.partner and target.partner != suitor.id:
            return False
        score = rl.romance / 100 * 0.6 + rl.affinity / 100 * 0.3 + rl.trust / 100 * 0.2
        if marriage:
            score += (rl.familiarity - 60) / 200
            return rl.status == "dating" and score > 0.62
        return score > 0.42 + self.world.rng.random() * 0.15

    def _make_invite(self, a, b) -> dict | None:
        w = self.world
        rng = w.rng
        opts = [("coffee", "cafe"), ("walk_park", "park"), ("eat_out", "restaurant"), ("drink", "bar"), ("movie", "theater"), ("workout", "gym")]
        if a.p("E") < 0.4:
            opts = [("coffee", "cafe"), ("walk_park", "park"), ("read", "library")]
        rng.shuffle(opts)
        for act, bid in opts:
            if bid not in w.buildings or w.buildings[bid].status != "open":
                continue
            day = w.day() + rng.choice([0, 1, 1, 2])
            base_h = 19.5 if act in ("drink", "movie") else rng.choice([10, 14, 15.5, 16.5])
            target = clock.at(day, base_h)
            if target < w.t + 90:
                target += clock.MIN_PER_DAY
            bld = w.buildings[bid]
            if not bld.is_open(target):
                continue
            from ..llm.mock import _time_phrase
            return {"act": act, "place": bid, "place_name": bld.name,
                    "act_label": ACTIONS[act].label.replace("喝咖啡", "喝杯咖啡"),
                    "t": target, "when": _time_phrase(w.t, target),
                    "accepted": self._accept_invite(a, b, target)}
        return None

    def _accept_invite(self, inviter, invitee, t) -> bool:
        from .brain import in_shift, works_today
        rl = invitee.r(inviter.id)
        if works_today(self.sim, invitee, t) and in_shift(self.sim, invitee, t):
            return False
        score = 0.25 + rl.affinity / 110 + rl.romance / 200 + invitee.p("E") * 0.2 + invitee.p("A") * 0.1
        return self.world.rng.random() < score

    # ------------------------------------------------------------ 开始 ----
    def start(self, a, b, player_line: str | None = None) -> Conversation:
        w = self.world
        cid = w.ids.next("c")
        conv = Conversation(cid, a.id, b.id, [], a.place or b.place)
        conv.steps = self._script(a, b) if player_line is None else []
        conv.topics = sorted({s["kind"] for s in conv.steps if s["kind"] not in ("greet", "farewell")})
        conv.next_t = w.t
        # 1.2：只有玩家看得见的闲聊才用大模型，其余走模板（sim.near_player）
        conv.use_llm = self.sim.llm.available(w.speed) and self.sim.near_player(a, b)
        w.conversations[cid] = conv
        for ag, other in ((a, b), (b, a)):
            ag.convo = cid
            ag.last_talk_t = w.t
            if ag.action and ag.action.get("type") not in ("talk",):
                ag.action["paused"] = True
            # 面向对方
            import math
            ag.heading = math.atan2(other.pos[0] - ag.pos[0], other.pos[1] - ag.pos[1])
            ag.touch()
        w.bus.send({"type": "dialogue_start", "id": cid, "a": a.id, "b": b.id,
                    "a_name": a.name, "b_name": b.name, "place": conv.place, "t": w.t,
                    "place_name": w.buildings[conv.place].name if conv.place in w.buildings else "路边"})
        return conv

    # ------------------------------------------------------------ 推进 ----
    def _advance(self, conv: Conversation) -> None:
        w = self.world
        a, b = w.agents.get(conv.a), w.agents.get(conv.b)
        if a is None or b is None or not a.alive or not b.alive:
            self._end(conv)
            return
        if conv.player:
            return
        if w.t < conv.next_t:
            return
        if conv.pending is not None:
            if not conv.pending.done():
                if w.t - conv.pending_since < 25:  # 最多等 25 游戏分钟
                    return
                conv.pending.cancel()
                conv.pending = None
                res = None
            else:
                try:
                    res = conv.pending.result()
                except Exception:
                    res = None
                conv.pending = None
            idx = len(conv.lines)
            if idx >= len(conv.steps):
                self._end(conv)
                return
            self._emit_line(conv, idx, res)
            return
        idx = len(conv.lines)
        if idx >= len(conv.steps):
            self._end(conv)
            return
        if conv.use_llm and self.sim.llm.available(w.speed):
            conv.pending = asyncio.ensure_future(self.sim.llm_line(conv, idx))
            conv.pending_since = w.t
            return
        self._emit_line(conv, idx, None)

    def _ctx(self, conv, idx):
        w = self.world
        st = conv.steps[idx]
        sp = w.agents[conv.a] if st["speaker"] == "a" else w.agents[conv.b]
        ls = w.agents[conv.b] if st["speaker"] == "a" else w.agents[conv.a]
        return {"speaker": sp, "listener": ls, "step": st, "conv": conv}

    def _emit_line(self, conv: Conversation, idx: int, llm_res: dict | None) -> None:
        w = self.world
        ctx = self._ctx(conv, idx)
        sp, ls, st = ctx["speaker"], ctx["listener"], ctx["step"]
        res = self.sim.mock.line(ctx)
        if llm_res and isinstance(llm_res.get("utterance"), str) and llm_res["utterance"].strip():
            res["utterance"] = llm_res["utterance"].strip()[:120]
            if isinstance(llm_res.get("emotion"), str):
                res["emotion"] = llm_res["emotion"][:6]
            if llm_res.get("end_conversation") and idx >= 3:
                # 让对话自然收尾：跳到告别
                rest = [s for s in conv.steps[idx + 1:] if s["kind"] == "farewell"]
                conv.steps = conv.steps[: idx + 1] + rest[-1:]
        text = res["utterance"]
        line = {"speaker": sp.id, "name": sp.name, "text": text, "intent": res.get("intent", "chat"),
                "emotion": res.get("emotion", "平静"), "t": w.t, "kind": st["kind"]}
        conv.lines.append(line)
        dur = max(BUBBLE_MIN, len(text) * 0.12 + 1.5)
        sp.bubble = {"text": text, "kind": "say", "until": w.t + dur, "emotion": line["emotion"]}
        sp.touch()
        w.bus.send({"type": "dialogue_line", "conv": conv.id, "speaker": sp.id, "listener": ls.id,
                    "name": sp.name, "to_name": ls.name, "text": text, "emotion": line["emotion"],
                    "intent": line["intent"], "t": w.t, "time": clock.clock_str(w.t)})
        self._apply_step_effect(conv, st, sp, ls)
        conv.next_t = w.t + max(LINE_GAP, len(text) * 0.08 + 0.8)

    def _apply_step_effect(self, conv, st, sp, ls) -> None:
        """每句台词对关系/情绪的即时影响，结构化结果进入 conv.outcomes。"""
        w = self.world
        kind, role = st["kind"], st["role"]
        rs, rl = sp.r(ls.id), ls.r(sp.id)
        if kind in ("small", "interest", "goal", "news", "politics", "greet"):
            bonus = 1.5 if kind == "interest" and st.get("interest") in ls.interests else 0.6
            if role == "reply":
                rl.affinity = clamp(rl.affinity + bonus * (0.5 + ls.p("A")), -100, 100)
                rs.affinity = clamp(rs.affinity + bonus * (0.5 + sp.p("A")), -100, 100)
        if kind == "gossip" and role == "open":
            conv.outcomes.append({"type": "info", "info": st.get("info_id"), "from": sp.id, "to": ls.id})
        if kind == "comfort" and role == "reply":
            ls.r(sp.id).affinity = clamp(ls.r(sp.id).affinity + 3, -100, 100)
            sp.r(ls.id).affinity = clamp(sp.r(ls.id).affinity + 5, -100, 100)
            nudge_emotion(sp, 0.18)
        if kind == "compliment" and role == "reply":
            ls.r(sp.id).romance = clamp(ls.r(sp.id).romance + 1.5, 0, 100)
            sp.r(ls.id).romance = clamp(sp.r(ls.id).romance + 3 * (sp.r(ls.id).affinity > 10), 0, 100)
        if kind == "invite" and role == "reply" and st.get("accepted"):
            conv.outcomes.append({"type": "commit", "t": st["t"], "place": st["place"], "activity": st["act"],
                                  "what": f"一起{ACTIONS[st['act']].label}"})
        if kind == "confess" and role == "reply":
            conv.outcomes.append({"type": "confess", "accepted": bool(st.get("accepted"))})
        if kind == "propose" and role == "reply":
            conv.outcomes.append({"type": "propose", "accepted": bool(st.get("accepted"))})
        if kind == "argue":
            if role in ("open", "reply"):
                rs.affinity = clamp(rs.affinity - 4, -100, 100)
                rl.affinity = clamp(rl.affinity - 4, -100, 100)
                nudge_emotion(sp, -0.12, 0.2, "生气")
                conv.outcomes.append({"type": "argue"})
            else:
                rs.affinity = clamp(rs.affinity + 6, -100, 100)
                rl.affinity = clamp(rl.affinity + 5, -100, 100)
                conv.outcomes.append({"type": "reconcile"})
        if kind == "business" and role == "reply" and st.get("interested"):
            conv.outcomes.append({"type": "business"})

    # ------------------------------------------------------------ 结算 ----
    def _end(self, conv: Conversation) -> None:
        w = self.world
        if conv.ended:
            return
        conv.ended = True
        if conv.pending is not None and not conv.pending.done():
            conv.pending.cancel()
        w.conversations.pop(conv.id, None)
        a, b = w.agents.get(conv.a), w.agents.get(conv.b)
        for ag in (a, b):
            if ag is None:
                continue
            ag.convo = None
            ag.last_talk_t = w.t
            if ag.action:
                ag.action.pop("paused", None)
                # 聊天占用的时间顺延
                ag.action["until"] = ag.action.get("until", w.t) + min(20, len(conv.lines) * LINE_GAP)
            ag.touch()
        w.bus.send({"type": "dialogue_end", "id": conv.id, "t": w.t})
        if a is None or b is None or not conv.lines:
            return
        n = len(conv.lines)
        for x, y in ((a, b), (b, a)):
            rl = x.r(y.id)
            rl.familiarity = clamp(rl.familiarity + 2.0 + n * 0.6, 0, 100)
            rl.trust = clamp(rl.trust + 0.6, 0, 100)
            rl.talks += 1
            rl.last_t = w.t
            x.adjust_need("social", 5 + n * 1.5)
            x.adjust_need("fun", 1 + n * 0.5)
        self._settle(conv, a, b)

    def _settle(self, conv, a, b) -> None:
        w = self.world
        rng = w.rng
        topics = [t for t in conv.topics]
        topic_cn = {"small": "闲聊", "goal": "理想", "interest": "爱好", "gossip": "八卦", "invite": "邀约",
                    "compliment": "夸奖", "confess": "告白", "propose": "求婚", "comfort": "安慰", "argue": "争吵",
                    "politics": "镇上的政治", "business": "生意", "news": "新闻"}
        summary_topics = "、".join(topic_cn.get(t, t) for t in topics) or "闲聊"
        place = w.buildings[conv.place].name if conv.place in w.buildings else "路上"
        imp = 2 + (3 if any(t in topics for t in ("confess", "propose", "argue")) else 0) + (1 if "invite" in topics else 0)
        last_lines = [ln["text"] for ln in conv.lines if ln["speaker"] == b.id][-1:]
        quote = f"{b.name}说：「{last_lines[0][:40]}」" if last_lines else ""
        a.memory.add(w.t, f"在{place}和{b.name}聊了{summary_topics}。{quote}", imp, "dialogue", [b.id], conv.place)
        last_a = [ln["text"] for ln in conv.lines if ln["speaker"] == a.id][-1:]
        quote_a = f"{a.name}说：「{last_a[0][:40]}」" if last_a else ""
        b.memory.add(w.t, f"在{place}和{a.name}聊了{summary_topics}。{quote_a}", imp, "dialogue", [a.id], conv.place)
        importance = 2
        for oc in conv.outcomes:
            t = oc["type"]
            if t == "info":
                self.sim.media.spread(oc["info"], w.agents.get(oc["from"]), w.agents.get(oc["to"]))
            elif t == "commit":
                for x, y in ((a, b), (b, a)):
                    x.commitments.append({"t": oc["t"], "place": oc["place"], "activity": oc["activity"], "with": y.id, "what": oc["what"]})
                    x.memory.add(w.t, f"和{y.name}约好{clock.full_str(oc['t'])}在{w.buildings[oc['place']].name}{oc['what']}。", 5, "plan", [y.id])
                importance = max(importance, 3)
            elif t == "confess":
                if oc["accepted"]:
                    for x, y in ((a, b), (b, a)):
                        rl = x.r(y.id)
                        rl.status = "dating"
                        rl.romance = clamp(rl.romance + 15, 0, 100)
                        rl.affinity = clamp(rl.affinity + 12, -100, 100)
                        nudge_emotion(x, 0.45, 0.3, "幸福")
                        x.memory.add(w.t, f"我和{y.name}在一起了！", 9, "event", [y.id])
                    w.bus.emit("dating", f"{a.name}向{b.name}告白成功，两人开始交往", [a.id, b.id], 7, conv.place)
                    self.sim.media.create_info(f"{a.name}和{b.name}在谈恋爱", a.id, [a.id, b.id], 0.4, True, seed_holders=[a.id, b.id])
                else:
                    a.r(b.id).romance = clamp(a.r(b.id).romance - 25, 0, 100)
                    nudge_emotion(a, -0.5, 0.2, "难过")
                    a.memory.add(w.t, f"我向{b.name}告白，被拒绝了。", 8, "event", [b.id])
                    b.memory.add(w.t, f"{a.name}向我告白了，我拒绝了。", 6, "event", [a.id])
                    w.bus.emit("confess_fail", f"{a.name}向{b.name}告白，被婉拒", [a.id, b.id], 5, conv.place)
                    self.sim.media.create_info(f"{a.name}向{b.name}告白被拒了", b.id, [a.id, b.id], -0.3, True, seed_holders=[b.id])
            elif t == "propose":
                if oc["accepted"]:
                    self.sim.population.marry(a, b)
                else:
                    nudge_emotion(a, -0.3)
                    a.memory.add(w.t, f"我向{b.name}求婚，对方说还需要时间。", 7, "event", [b.id])
            elif t == "argue":
                importance = max(importance, 4)
            elif t == "reconcile":
                pass
            elif t == "business":
                self.sim.economy.propose_investment(a, b)
        if any(oc["type"] == "argue" for oc in conv.outcomes) and not any(oc["type"] == "reconcile" for oc in conv.outcomes):
            w.bus.emit("argue", f"{a.name}和{b.name}在{place}吵了一架", [a.id, b.id], 5, conv.place)
            self.sim.media.create_info(f"{a.name}和{b.name}吵架了", a.id, [a.id, b.id], -0.4, True, seed_holders=[a.id, b.id])
            if abs(a.r(b.id).affinity) > 40:
                a.r(b.id).status = a.r(b.id).status or "rival"
        else:
            w.bus.emit("talk", f"{a.name}和{b.name}在{place}聊{summary_topics}", [a.id, b.id], importance, conv.place,
                       conv=conv.id, lines=[{"n": ln["name"], "t": ln["text"]} for ln in conv.lines])
        # 印象
        for x, y in ((a, b), (b, a)):
            rl = x.r(y.id)
            if rl.talks % 3 == 1 or not rl.note:
                if rl.affinity > 50:
                    rl.note = rng.choice(["很聊得来", "值得信赖", "在一起很开心", "真心朋友"])
                elif rl.affinity > 15:
                    rl.note = rng.choice(["人不错", "挺有意思的", "还算合得来"])
                elif rl.affinity < -25:
                    rl.note = rng.choice(["话不投机", "看不惯", "得提防着点"])

    # ------------------------------------------------------------ 玩家 ----
    def player_say(self, agent_id: str, text: str, player_name: str = "旅人") -> dict | None:
        """居民模式：玩家对某位居民说话，返回一条回复（Mock 立即；LLM 异步后通过推送）。"""
        w = self.world
        ag = w.agents.get(agent_id)
        if ag is None or not ag.alive:
            return None
        text = text.strip()[:200]
        ag.memory.add(w.t, f"一位叫{player_name}的访客对我说：「{text[:60]}」", 4, "dialogue", ["player"])
        ag.adjust_need("social", 6)
        w.bus.send({"type": "dialogue_line", "conv": "player", "speaker": "player", "listener": ag.id,
                    "name": player_name, "to_name": ag.name, "text": text, "emotion": "平静", "intent": "chat",
                    "t": w.t, "time": clock.clock_str(w.t)})
        return {"agent": ag, "text": text, "player_name": player_name}
