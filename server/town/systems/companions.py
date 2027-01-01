"""组队与 AI 同伴（v14.1，对标魔兽世界的组队感）。

- 邀请：invite(npc) —— 按好感 / 信任 / 性格（外向 E、开放 O、神经质 N）算意愿；最多 2 位同伴
  也可以在聊天里自然地邀请（v12 words：{"do": "join_party"}，大模型按人设决定）
- 职责：按人设推断 healer（医生 / 咖啡馆老板 / 厨艺高）/ tank（尽责高）/ fighter
- 同伴台词：进入山海界 / Boss 登场 / 玩家低血 / 击败 Boss / 玩家倒下 等时机，
  由大模型按人设 + 当前剧情生成一句（异步推送 party_say），模板兜底（同步返回）
- 记忆与关系：一起击败 Boss → 双方重要记忆 + 好感 / 信任大幅上升
协议：party_invite {id} / party_leave {id} / party_state / party_line {moment}
"""
from __future__ import annotations

import logging

from ..core.system import System
from ..engine.util import clamp

log = logging.getLogger("town.companions")

MOMENTS = {
    "enter": ["这里就是山海界……跟紧我。", "好冷……不过有你在，我不怕。", "我们小心一点。"],
    "boss": ["来了！这家伙好大！", "别慌，我掩护你！", "看准它的前摇再躲！"],
    "low_hp": ["你撑住！我来帮你！", "快喝葫芦！", "别硬扛，先退一步！"],
    "heal": ["别动，我给你包扎一下。", "喝口这个，会好一点。"],
    "boss_down": ["我们……赢了！", "太好了！回去我请你喝一杯！", "你刚才那一下太帅了！"],
    "player_down": ["不——！快起来！", "我还在，我们再来一次！"],
    "kill": ["漂亮！", "又一个！", "好身手！"],
}


class CompanionSystem(System):
    id, order, version = "companions", 91, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.d = {"party": [], "bonds": {}}
        import random
        self.rng = random.Random((getattr(sim.cfg, "seed", None) or 0) + 4242)
        sim.companions = self

    def save(self):
        return self.d

    def load(self, data, version):
        self.d.update(data or {})

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 邀请 ----
    def willingness(self, npc) -> float:
        a = self.player
        rl = npc.r(a.id)
        return rl.affinity * 0.6 + rl.trust * 0.4 + npc.p("E") * 15 + npc.p("O") * 10 - npc.p("N") * 12

    def invite(self, npc_id: str) -> dict:
        w = self.world
        a = self.player
        npc = w.agents.get(npc_id)
        if a is None or npc is None or npc.is_player or not npc.alive:
            return {"ok": False, "error": "找不到这个人"}
        if npc_id in self.d["party"]:
            return {"ok": True, "party": self.party_view(), "text": f"{npc.name}已经在队伍里了"}
        if len(self.d["party"]) >= 2:
            return {"ok": False, "error": "队伍满了（最多 2 位同伴）"}
        if npc.stage == "child":
            return {"ok": False, "error": "带小孩子去山海界太危险了"}
        if self.willingness(npc) < 22:
            npc.memory.add(w.t, f"{a.name}邀请我去山海界，我没敢答应", 5, "event", [a.id])
            return {"ok": False, "error": f"{npc.name}有些犹豫……再多相处一段时间吧", "accept": False}
        self.d["party"].append(npc_id)
        npc.memory.add(w.t, f"答应和{a.name}一起去山海界降妖", 7, "event", [a.id])
        w.bus.send({"type": "party_update", "party": self.party_view(), "joined": npc_id, "name": npc.name})
        self.sim.track("party")
        if self.sim.player_sys:
            self.sim.player_sys.log(f"{npc.name}加入了队伍")
        return {"ok": True, "party": self.party_view(), "accept": True, "text": f"{npc.name}加入了队伍"}

    def leave(self, npc_id: str) -> dict:
        if npc_id in self.d["party"]:
            self.d["party"].remove(npc_id)
        self.world.bus.send({"type": "party_update", "party": self.party_view()})
        return {"ok": True, "party": self.party_view()}

    def role_of(self, npc) -> str:
        if npc.occupation in ("医生", "咖啡馆老板") or npc.skills.get("medicine", 0) > 0.5 or npc.skills.get("cooking", 0) > 0.6:
            return "healer"
        if npc.p("C") > 0.75 or npc.occupation in ("警察",):
            return "tank"
        return "fighter"

    def party_view(self) -> list:
        w = self.world
        out = []
        for nid in self.d["party"]:
            n = w.agents.get(nid)
            if n is None or not n.alive:
                continue
            # v22：勇气 = 外向 + 尽责 − 神经质（血月时决定围剿还是逃窜）
            courage = max(0.0, min(1.0, 0.5 + (n.p("E") - 0.5) * 0.6 + (n.p("C") - 0.5) * 0.4 - (n.p("N") - 0.5) * 0.9))
            out.append({"id": nid, "name": n.name, "role": self.role_of(n), "appearance": n.appearance,
                        "bond": int(self.d["bonds"].get(nid, 0)), "courage": round(courage, 2)})
        return out

    # ------------------------------------------------------------ 台词 ----
    def line(self, moment: str, npc_id: str | None = None) -> dict:
        w = self.world
        party = [x for x in self.d["party"] if x in w.agents]
        if not party:
            return {"ok": False}
        nid = npc_id if npc_id in party else self.rng.choice(party)
        npc = w.agents[nid]
        base = self.rng.choice(MOMENTS.get(moment, MOMENTS["kill"]))
        sim = self.sim
        if sim.director.enabled() and sim.llm.player_available() and moment in ("enter", "boss", "boss_down", "player_down"):
            a = self.player
            myth = getattr(sim, "myth", None)
            ctx = ""
            try:
                obj = myth.objective() if myth else None
                ctx = f"当前剧情目标：{obj.get('text', '')}" if obj else ""
            except Exception:
                ctx = ""

            async def run():
                sys, user = sim.prompts.render(
                    "life_writer", task=f"你正和{a.name}一起在神话世界'山海界'里降妖。此刻：{moment}（{base}）。{ctx}。"
                                        f"用你的口吻说一句短短的话（不超过 20 字），符合你的性格和你们的关系。",
                    persona=sim.persona(npc), relation=sim.rel_desc(npc, a), memories="- 无", player=a.name,
                    format='{"text": "一句话"}')
                d = await sim.llm.chat_json(sys, user, "small", 120, 0.9, priority=True, validate=lambda x: isinstance(x.get("text"), str))
                if d and d["text"].strip():
                    w.bus.send({"type": "party_say", "npc": nid, "name": npc.name, "text": d["text"][:30], "moment": moment})

            sim._spawn(run())
        return {"ok": True, "npc": nid, "name": npc.name, "text": base}

    # ------------------------------------------------------------ 战斗结算 ----
    def victory(self, boss_name: str) -> None:
        w = self.world
        a = self.player
        if a is None:
            return
        for nid in self.d["party"]:
            n = w.agents.get(nid)
            if not n:
                continue
            rl = n.r(a.id)
            rl.affinity = clamp(rl.affinity + 10, -100, 100)
            rl.trust = clamp(rl.trust + 10, 0, 100)
            self.d["bonds"][nid] = self.d["bonds"].get(nid, 0) + 1
            n.memory.add(w.t, f"和{a.name}一起在山海界击败了{boss_name}", 9, "event", [a.id])
            a.memory.add(w.t, f"和{n.name}一起击败了{boss_name}", 8, "event", [n.id])
            life = self.sim.systems.get("life")
            if life:
                life.add(n, "deep_talk", f"和{a.name}并肩作战")

    def on_track(self, trigger: str) -> None:
        if trigger.startswith("boss:") and self.d["party"]:
            myth = getattr(self.sim, "myth", None)
            name = trigger[5:]
            if myth is not None:
                name = (myth.bosses.get(name) or {}).get("name", name)
            self.victory(name)

    def setup(self) -> None:
        self._wrap()

    def on_load(self) -> None:
        self._wrap()

    def _wrap(self) -> None:
        if getattr(self.sim, "_comp_wrapped", False):
            return
        self.sim._comp_wrapped = True
        orig = self.sim.track

        def track(trigger: str, n: float = 1, **ctx):
            orig(trigger, n, **ctx)
            try:
                self.on_track(trigger)
                # v14.1 遥测：关键玩法事件（只记事件名，不记内容）
                from ..ops.telemetry import TELEMETRY
                head = trigger.partition(":")[0]
                ev = {"boss": "boss_down", "adventure": "challenge", "enter_realm": "realm_enter", "quest_done": "quest_done"}.get(head)
                if ev:
                    TELEMETRY.event(ev, what=trigger)
            except Exception:
                log.exception("companions track")

        self.sim.track = track

    # ------------------------------------------------------------ 协议 ----
    def command(self, client, msg):
        t = msg.get("type")
        if t == "party_invite":
            return self.invite(str(msg.get("id", "")))
        if t == "party_leave":
            return self.leave(str(msg.get("id", "")))
        if t == "party_state":
            return {"ok": True, "party": self.party_view()}
        if t == "party_line":
            return self.line(str(msg.get("moment", "kill")), msg.get("npc"))
        return None

    def view(self, name, args):
        if name == "party":
            return {"party": self.party_view()}
        return None
