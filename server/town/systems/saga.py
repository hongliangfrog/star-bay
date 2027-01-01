"""群像与世界（v15/v16，对标梦幻西游 + 魔兽世界）：
- 群像支线：content/myth/sidequests.yaml —— 每位核心居民 3 段任务链（talk / kill / realm / lingyun）
- 师徒对话：拜师后每完成 3 次师门日常解锁一段（sects.yaml 的 bonds）
- 奇遇：content/myth/encounters.yaml —— 夜里在镇上户外时小概率触发，每晚最多一次；选择影响声望 / 物品 / 灵蕴 / 觉醒 / 情绪
- 世界事件：content/myth/world_events.yaml —— 每晚 20:00~02:00 一个；击杀推进 + 居民每小时贡献；完成领奖
- 声望商人：content/myth/rep_vendor.yaml —— 声望达到等级后，用灵蕴兑换（不用金钱，经济守恒）
- 山海经图鉴：击败即收录；大模型补写一段传说（模板兜底）
- 后日谈：终章抉择后，每位核心居民一段（大模型，模板兜底）
依赖 MythSystem（myth.py）：灵蕴 / 声望 / 物品 / 觉醒 / 章节 / 门派都复用它的数据。
协议：saga_state / saga_accept {id} / saga_talk {npc} / saga_choose {id, i} / saga_buy {vendor, item} / saga_bestiary / saga_vendor {npc}
推送：saga_event {kind: side_accept|side_step|side_done|bond|encounter|world_start|world_progress|world_done|bestiary|epilogue|buy}
"""
from __future__ import annotations

import logging
from pathlib import Path

import yaml

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.saga")


def _load(p: Path) -> dict:
    return (yaml.safe_load(p.read_text(encoding="utf-8")) or {}) if p.exists() else {}


LORE_TEMPLATES = [
    "《山海经·补遗》载：{name}，{kind}之属。夜行于倒悬山下，见灯则避，遇人则怒。",
    "{name}者，山海界之旧民也。相传千年前随封印一同沉睡，醒时已忘来路。",
    "星湾老人言：{name}出没之夜，井水倒流，犬不敢吠。守灯人以棍逐之，三日方绝。",
]
EPILOGUE_FALLBACK = {
    "su_qing": "苏晴的咖啡馆多了一道新菜：狐火茶。她说，那是给半夜回家的人准备的。",
    "wang_jianguo": "老王把那封千年前的信裱了起来，挂在社区中心。每天早上，他都会对着它喝一杯茶。",
    "liu_xiaoman": "小满的画展开在了咖啡馆的墙上。最中间那幅，画的是一个提着灯的人。",
    "lin_xiao": "林晓在市政厅的档案里，悄悄加了一页：'守灯人，功在一方。'",
    "zhou_yu": "诊所窗台上的花开了。周雨每周都会拍一张照片，发给你。",
}
REP_TIERS = [(0, "冷淡"), (300, "友善"), (900, "尊敬"), (2100, "崇敬"), (4200, "崇拜")]
TIER_ORDER = ["冷淡", "中立", "友善", "尊敬", "崇敬", "崇拜"]


class SagaSystem(System):
    id, order, version = "saga", 94, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        d = Path(sim.content.dir) / "myth"
        self.chains = {c["id"]: c for c in _load(d / "sidequests.yaml").get("chains", [])}
        self.encounters = {e["id"]: e for e in _load(d / "encounters.yaml").get("encounters", [])}
        self.events = {e["id"]: e for e in _load(d / "world_events.yaml").get("events", [])}
        self.vendors = {v["id"]: v for v in _load(d / "rep_vendor.yaml").get("vendors", [])}
        self.d = {"side": {}, "bond_n": 0, "bonds_seen": 0, "enc_day": -1, "enc_pending": None, "enc_done": [],
                  "world": None, "world_day": -1, "bestiary": {}, "epilogue": {}, "sect_daily_seen": -1}
        import random
        self.rng = random.Random((getattr(sim.cfg, "seed", None) or 0) + 1616)
        sim.saga = self
        self._wrapped = False

    def save(self):
        return self.d

    def load(self, data, version):
        self.d.update(data or {})

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    @property
    def myth(self):
        return getattr(self.sim, "myth", None)

    # ------------------------------------------------------------ 钩子 ----
    def setup(self) -> None:
        self._wrap()

    def on_load(self) -> None:
        self._wrap()

    def _wrap(self) -> None:
        """包装 myth.kill：击杀同时推进支线 / 世界事件 / 图鉴；包装结局选择 → 后日谈。"""
        if self._wrapped or self.myth is None:
            return
        self._wrapped = True
        m = self.myth
        orig_kill = m.kill
        orig_end = m.choose_end

        def kill(eid: str, dur: float) -> dict:
            out = orig_kill(eid, dur)
            if out.get("ok"):
                try:
                    self.on_kill(eid)
                except Exception:
                    log.exception("saga on_kill")
            return out

        def choose_end(cid: str) -> dict:
            out = orig_end(cid)
            if out.get("ok"):
                try:
                    self._epilogues(cid)
                except Exception:
                    log.exception("saga epilogue")
            return out

        m.kill = kill
        m.choose_end = choose_end

    # ------------------------------------------------------------ 通用奖励 ----
    def _reward(self, rw: dict, reason: str) -> list:
        m = self.myth
        a = self.player
        out = []
        if not rw or m is None:
            return out
        pg = self.sim.systems.get("progress")
        if rw.get("xp") and pg:
            pg.add_xp(int(rw["xp"]), reason)
            out.append(f"经验 +{int(rw['xp'])}")
        for f, n in (rw.get("rep") or {}).items():
            m.add_rep(f, float(n))
            out.append(f"{'星湾镇民' if f == 'town' else '山海界' if f == 'realm' else '门派'}声望 +{int(n)}")
        for aid, n in (rw.get("awaken") or {}).items():
            m.d["awaken"][aid] = clamp(float(m.d["awaken"].get(aid, 0)) + float(n), 0, 100)
            out.append(f"{self.world.name_of(aid)}的前世记忆 +{int(n)}")
        if rw.get("item"):
            info = m.give_item(str(rw["item"]))
            if info:
                out.append(f"获得「{info['name']}」")
        if rw.get("lingyun"):
            m.d["lingyun"] += int(rw["lingyun"])
            out.append(f"灵蕴 +{int(rw['lingyun'])}")
        if rw.get("moodlet") and a:
            life = self.sim.systems.get("life")
            if life:
                life.add(a, str(rw["moodlet"]), reason[:12])
        return out

    def _push(self, kind: str, **kw) -> None:
        self.world.bus.send({"type": "saga_event", "kind": kind, **kw})

    # ================================================================ 群像支线 ====
    def side_status(self, cid: str) -> str:
        st = self.d["side"].get(cid)
        if st:
            return "done" if st.get("done") else "active"
        c = self.chains.get(cid)
        m = self.myth
        if not c or m is None:
            return "locked"
        return "available" if int(m.d.get("chapter", 0)) >= int(c.get("requires_chapter", 0)) else "locked"

    def side_view(self, cid: str) -> dict:
        c = self.chains[cid]
        st = self.d["side"].get(cid, {})
        step = int(st.get("step", 0))
        steps = c.get("steps", [])
        return {"id": cid, "title": c["title"], "giver": c.get("giver"), "giver_name": self.world.name_of(c.get("giver")),
                "status": self.side_status(cid), "step": step, "total": len(steps),
                "objectives": [{"text": s.get("text", ""), "done": i < step, "current": i == step,
                                "progress": int(st.get("got", 0)) if i == step else (int(s.get("count", 1)) if i < step else 0),
                                "count": int(s.get("count", 1))} for i, s in enumerate(steps)],
                "reward": c.get("reward", {}), "desc": steps[0].get("text", "") if steps else ""}

    def accept(self, cid: str) -> dict:
        if self.side_status(cid) != "available":
            return {"ok": False, "error": "现在还不能接这个任务"}
        self.d["side"][cid] = {"step": 0, "got": 0, "done": False}
        self._push("side_accept", id=cid, title=self.chains[cid]["title"])
        if self.sim.player_sys:
            self.sim.player_sys.log(f"接受支线「{self.chains[cid]['title']}」")
        # 第一步若是和委托人本人聊天，接受即完成
        c = self.chains[cid]
        s0 = (c.get("steps") or [{}])[0]
        if s0.get("kind") == "talk" and s0.get("target") == c.get("giver"):
            return {"ok": True, **self._advance(cid)}
        return {"ok": True, "quest": self.side_view(cid)}

    def _step(self, cid: str) -> dict | None:
        st = self.d["side"].get(cid)
        if not st or st.get("done"):
            return None
        steps = self.chains[cid].get("steps", [])
        return steps[st["step"]] if st["step"] < len(steps) else None

    def _advance(self, cid: str) -> dict:
        c = self.chains[cid]
        st = self.d["side"][cid]
        s = self._step(cid)
        lines = [{"who": self.world.name_of(ln.get("who")) if ln.get("who") != "narrator" else "",
                  "role": ln.get("who", "narrator"), "text": ln.get("text", "")} for ln in (s or {}).get("lines", [])]
        st["step"] += 1
        st["got"] = 0
        out = {"quest": self.side_view(cid), "lines": lines}
        if st["step"] >= len(c.get("steps", [])):
            st["done"] = True
            out["rewards"] = self._reward(c.get("reward", {}), c["title"])
            npc = self.world.agents.get(c.get("giver", ""))
            a = self.player
            if npc and a:
                npc.memory.add(self.world.t, f"{a.name}陪我走完了「{c['title']}」", 9, "event", [a.id])
                rl = npc.r(a.id)
                rl.affinity = clamp(rl.affinity + 10, -100, 100)
            self._push("side_done", id=cid, title=c["title"], rewards=out["rewards"], lines=lines)
            self.sim.track("quest_done")
        else:
            self._push("side_step", id=cid, title=c["title"], text=self.chains[cid]["steps"][st["step"]].get("text", ""), lines=lines)
        return out

    def talk(self, npc_id: str) -> dict:
        """和居民说话：推进 talk 步骤；或提供可接的支线。"""
        for cid in self.chains:
            s = self._step(cid)
            if s and s.get("kind") == "talk" and s.get("target") == npc_id:
                return {"ok": True, "action": "step", **self._advance(cid)}
        for cid, c in self.chains.items():
            if c.get("giver") == npc_id and self.side_status(cid) == "available":
                return {"ok": True, "action": "offer", "quest": self.side_view(cid)}
        return {"ok": True, "action": None}

    def pay_lingyun(self, cid: str) -> dict:
        s = self._step(cid)
        m = self.myth
        if not s or s.get("kind") != "lingyun" or m is None:
            return {"ok": False, "error": "现在不需要交付灵蕴"}
        n = int(s.get("count", 0))
        if m.d["lingyun"] < n:
            return {"ok": False, "error": f"灵蕴不够（需要 {n}）"}
        m.d["lingyun"] -= n
        return {"ok": True, **self._advance(cid)}

    def on_kill(self, eid: str) -> None:
        # 支线击杀步骤
        for cid in list(self.chains):
            s = self._step(cid)
            if s and s.get("kind") == "kill" and s.get("target") == eid:
                st = self.d["side"][cid]
                st["got"] = int(st.get("got", 0)) + 1
                if st["got"] >= int(s.get("count", 1)):
                    self._advance(cid)
                else:
                    self._push("side_progress", id=cid, title=self.chains[cid]["title"], text=s.get("text", ""),
                               progress=st["got"], count=int(s.get("count", 1)))
        # 世界事件
        we = self.d.get("world")
        if we and not we.get("done") and self.events.get(we["id"], {}).get("target") == eid:
            self._world_add(1)
        # 图鉴
        self._bestiary(eid)
        # 师徒对话（师门日常完成计数）
        m = self.myth
        sd = m.d.get("sect_daily", {}) if m else {}
        if sd.get("done") and sd.get("day") != self.d.get("sect_daily_seen"):
            self.d["sect_daily_seen"] = sd.get("day")
            self.d["bond_n"] += 1
            if self.d["bond_n"] % 3 == 0:
                self._bond()

    # ================================================================ 师徒 ====
    def _bond(self) -> None:
        m = self.myth
        sect = m.sects.get(m.d.get("sect") or "") if m else None
        if not sect:
            return
        bonds = sect.get("bonds", [])
        i = self.d["bonds_seen"]
        if i >= len(bonds):
            return
        self.d["bonds_seen"] += 1
        text = str(bonds[i])
        who, _, line = text.partition("：")
        master = self.world.agents.get(sect.get("master", ""))
        a = self.player
        if master and a:
            master.memory.add(self.world.t, f"和徒弟{a.name}说了心里话", 7, "event", [a.id])
            master.r(a.id).affinity = clamp(master.r(a.id).affinity + 6, -100, 100)
        self._push("bond", sect=sect["name"], who=who, text=line or text, index=i + 1, total=len(bonds))

    # ================================================================ 奇遇 ====
    def _maybe_encounter(self) -> None:
        a = self.player
        w = self.world
        if a is None or a.place is not None:
            return
        h = clock.hour(w.t)
        if not (h >= 19.0 or h < 3.0):
            return
        day = w.day() if h >= 19 else w.day() - 1
        if self.d["enc_day"] == day or self.d.get("enc_pending"):
            return
        if self.rng.random() > 0.35:
            return
        pool = [k for k in self.encounters if k not in self.d["enc_done"]] or list(self.encounters)
        if not pool:
            return
        self.d["enc_day"] = day
        eid = self.rng.choice(pool)
        e = self.encounters[eid]
        self.d["enc_pending"] = eid
        self._push("encounter", id=eid, title=e["title"], text=e["text"],
                   options=[{"i": i, "label": o["label"]} for i, o in enumerate(e.get("options", []))])

    def choose(self, eid: str, i: int) -> dict:
        e = self.encounters.get(eid)
        if not e or self.d.get("enc_pending") != eid:
            return {"ok": False, "error": "奇遇已经消散了"}
        opts = e.get("options", [])
        if not (0 <= i < len(opts)):
            return {"ok": False}
        o = opts[i]
        m = self.myth
        if o.get("cost_lingyun") and m is not None:
            if m.d["lingyun"] < int(o["cost_lingyun"]):
                return {"ok": False, "error": f"灵蕴不够（需要 {int(o['cost_lingyun'])}）"}
            m.d["lingyun"] -= int(o["cost_lingyun"])
        self.d["enc_pending"] = None
        if eid not in self.d["enc_done"]:
            self.d["enc_done"].append(eid)
        rewards = self._reward({k: o[k] for k in ("rep", "item", "lingyun", "awaken", "moodlet") if k in o}, e["title"])
        a = self.player
        if a:
            a.memory.add(self.world.t, f"奇遇「{e['title']}」：{o['result'][:30]}", 7, "event")
        if self.sim.player_sys:
            self.sim.player_sys.log(f"奇遇「{e['title']}」")
        return {"ok": True, "result": o["result"], "rewards": rewards}

    # ================================================================ 世界事件 ====
    def _world_tick(self) -> None:
        w = self.world
        h = clock.hour(w.t)
        night = h >= 20.0 or h < 2.0
        day = w.day() if h >= 20 else w.day() - 1
        we = self.d.get("world")
        if night and self.d["world_day"] != day and self.events:
            self.d["world_day"] = day
            eid = list(self.events)[day % len(self.events)]
            e = self.events[eid]
            self.d["world"] = {"id": eid, "progress": 0, "done": False}
            self._push("world_start", **self._world_view())
            w.bus.send({"type": "notification", "kind": "myth", "text": f"🌕 世界事件「{e['title']}」开始了：{e['desc']}"})
            return
        if we and not we.get("done"):
            if night:
                self._world_add(int(self.events.get(we["id"], {}).get("town_join", 1)), town=True)
            else:
                we["done"] = True
                self._push("world_end", **self._world_view(), failed=True)

    def _world_add(self, n: int, town: bool = False) -> None:
        we = self.d.get("world")
        e = self.events.get(we["id"]) if we else None
        if not e or we.get("done"):
            return
        we["progress"] = min(int(e["goal"]), int(we["progress"]) + n)
        if not town:
            we["mine"] = int(we.get("mine", 0)) + n
        if we["progress"] >= int(e["goal"]):
            we["done"] = True
            rewards = self._reward(e.get("reward", {}), e["title"]) if int(we.get("mine", 0)) > 0 else []
            self._push("world_done", **self._world_view(), rewards=rewards)
        else:
            self._push("world_progress", **self._world_view())

    def _world_view(self) -> dict:
        we = self.d.get("world")
        if not we:
            return {}
        e = self.events.get(we["id"], {})
        return {"id": we["id"], "title": e.get("title", ""), "desc": e.get("desc", ""), "progress": int(we["progress"]),
                "goal": int(e.get("goal", 1)), "color": e.get("color", "#ffd28a"), "done": bool(we.get("done")),
                "mine": int(we.get("mine", 0)), "target": e.get("target")}

    # ================================================================ 声望商人 ====
    @staticmethod
    def _tier_of(v: float) -> str:
        name = REP_TIERS[0][1]
        for t, n in REP_TIERS:
            if v >= t:
                name = n
        return name

    def vendor_view(self, vid: str) -> dict | None:
        v = self.vendors.get(vid)
        m = self.myth
        if not v or m is None:
            return None
        rep = float(m.d["rep"].get(v["faction"], 0))
        tier = self._tier_of(rep)
        stock = []
        for s in v.get("stock", []):
            info = m._item_info(s["item"])
            need = s.get("tier", "友善")
            ok = TIER_ORDER.index(tier) >= TIER_ORDER.index(need) if need in TIER_ORDER and tier in TIER_ORDER else False
            stock.append({**info, "tier": need, "cost": int(s["cost"]), "unlocked": ok, "owned": s["item"] in m.d["bag"]})
        npc = v.get("npc")
        if npc == "master":
            npc = (m.sects.get(m.d.get("sect") or "") or {}).get("master")
        return {"id": vid, "name": v["name"], "npc": npc, "faction": v["faction"], "rep": int(rep), "tier": tier,
                "lingyun": int(m.d["lingyun"]), "stock": stock}

    def vendor_for(self, npc_id: str) -> str | None:
        for vid in self.vendors:
            vv = self.vendor_view(vid)
            if vv and vv["npc"] == npc_id:
                return vid
        return None

    def buy(self, vid: str, iid: str) -> dict:
        vv = self.vendor_view(vid)
        m = self.myth
        if vv is None or m is None:
            return {"ok": False, "error": "商人不在"}
        s = next((x for x in vv["stock"] if x["id"] == iid), None)
        if s is None:
            return {"ok": False, "error": "没有这件商品"}
        if not s["unlocked"]:
            return {"ok": False, "error": f"需要{s['tier']}声望"}
        if s["owned"]:
            return {"ok": False, "error": "你已经有了"}
        if m.d["lingyun"] < s["cost"]:
            return {"ok": False, "error": f"灵蕴不够（需要 {s['cost']}）"}
        m.d["lingyun"] -= s["cost"]
        info = m.give_item(iid)
        self._push("buy", item=info, vendor=vv["name"])
        return {"ok": True, "item": info, **(self.vendor_view(vid) or {})}

    # ================================================================ 图鉴 ====
    def _bestiary(self, eid: str) -> None:
        m = self.myth
        if m is None:
            return
        spec = m.enemies.get(eid) or m.bosses.get(eid)
        if not spec:
            return
        b = self.d["bestiary"].setdefault(eid, {"n": 0, "lore": ""})
        b["n"] += 1
        if b["n"] > 1:
            return
        kind = "大妖" if eid in m.bosses else ("精怪" if spec.get("kind") == "elite" else "小妖")
        b["lore"] = self.rng.choice(LORE_TEMPLATES).format(name=spec["name"], kind=kind)
        self._push("bestiary", id=eid, name=spec["name"], lore=b["lore"], boss=eid in m.bosses)
        sim = self.sim
        if sim.director.enabled() and sim.llm.available(self.world.speed):
            async def run():
                sys, user = sim.prompts.render(
                    "life_writer", task=f"仿《山海经》文风，为山海界的妖物「{spec['name']}」（{kind}，{spec.get('epithet', '')}）写一段 40~70 字的志怪条目。",
                    persona="博闻的说书人", relation="", memories="- 无", player="", format='{"text": "条目正文"}')
                d = await sim.llm.chat_json(sys, user, "small", 250, 0.9, validate=lambda x: isinstance(x.get("text"), str))
                if d and d["text"].strip():
                    b["lore"] = d["text"][:120]
                    self._push("bestiary", id=eid, name=spec["name"], lore=b["lore"], boss=eid in m.bosses, update=True)
            sim._spawn(run())

    def bestiary_view(self) -> list:
        m = self.myth
        out = []
        if m is None:
            return out
        for eid, spec in list(m.enemies.items()) + list(m.bosses.items()):
            b = self.d["bestiary"].get(eid)
            out.append({"id": eid, "name": spec["name"] if b else "？？？", "known": bool(b), "n": int(b["n"]) if b else 0,
                        "lore": b["lore"] if b else "尚未遭遇。", "boss": eid in m.bosses, "epithet": spec.get("epithet", "") if b else ""})
        return out

    # ================================================================ 后日谈 ====
    def _epilogues(self, choice: str) -> None:
        w = self.world
        sim = self.sim
        a = self.player
        for aid, text in EPILOGUE_FALLBACK.items():
            if aid not in w.agents:
                continue
            self.d["epilogue"][aid] = text
            self._push("epilogue", npc=aid, name=w.name_of(aid), text=text)
            if sim.director.enabled() and sim.llm.player_available() and a:
                npc = w.agents[aid]

                async def run(npc=npc, aid=aid):
                    sys, user = sim.prompts.render(
                        "life_writer", task=f"《山海录》结局（主人公的选择：{choice}）之后，写{npc.name}的后日谈：一段 50~80 字的旁白，温暖、留白，"
                                            f"写 TA 之后的生活里一个具体的画面，提到主人公。",
                        persona=sim.persona(npc), relation=sim.rel_desc(npc, a),
                        memories="\n".join(f"- {m.text}" for m in npc.memory.about(a.id, 6)) or "- 无", player=a.name,
                        format='{"text": "后日谈正文"}')
                    d = await sim.llm.chat_json(sys, user, "large", 300, 0.85, validate=lambda x: isinstance(x.get("text"), str))
                    if d and d["text"].strip():
                        self.d["epilogue"][aid] = d["text"][:160]
                        self._push("epilogue", npc=aid, name=npc.name, text=self.d["epilogue"][aid], update=True)

                sim._spawn(run())

    # ================================================================ 每小时 ====
    def on_hour(self) -> None:
        if self.player is None or self.myth is None:
            return
        self._wrap()
        self._world_tick()
        self._maybe_encounter()

    # ================================================================ 标记（并入 myth.markers） ====
    def markers(self) -> dict:
        out = {}
        for cid, c in self.chains.items():
            st = self.side_status(cid)
            if st == "available":
                out.setdefault(c["giver"], "side")
            s = self._step(cid)
            if s and s.get("kind") == "talk":
                out[s["target"]] = "turnin"
        return out

    # ================================================================ 视图 / 协议 ====
    def state(self) -> dict:
        return {"side": [self.side_view(c) for c in self.chains if self.side_status(c) != "locked"],
                "world": self._world_view(), "encounter": self.d.get("enc_pending"),
                "bestiary_known": len(self.d["bestiary"]), "bestiary_total": len(self.bestiary_view()),
                "epilogue": self.d["epilogue"], "bonds_seen": self.d["bonds_seen"]}

    def command(self, client, msg):
        t = msg.get("type")
        if t == "saga_state":
            return {"ok": True, **self.state()}
        if t == "saga_accept":
            return self.accept(str(msg.get("id", "")))
        if t == "saga_talk":
            npc = str(msg.get("npc", ""))
            out = self.talk(npc)
            vid = self.vendor_for(npc)
            if vid:
                out["vendor"] = vid
            return out
        if t == "saga_pay":
            return self.pay_lingyun(str(msg.get("id", "")))
        if t == "saga_choose":
            return self.choose(str(msg.get("id", "")), int(msg.get("i", 0) or 0))
        if t == "saga_vendor":
            vid = str(msg.get("vendor", "")) or (self.vendor_for(str(msg.get("npc", ""))) or "")
            vv = self.vendor_view(vid)
            return {"ok": vv is not None, **(vv or {"error": "这里没有商人"})}
        if t == "saga_buy":
            return self.buy(str(msg.get("vendor", "")), str(msg.get("item", "")))
        if t == "saga_bestiary":
            return {"ok": True, "entries": self.bestiary_view()}
        return None

    def view(self, name, args):
        if name == "state":
            return self.state()
        if name == "bestiary":
            return {"entries": self.bestiary_view()}
        if name == "markers":
            return {"markers": self.markers()}
        return None
