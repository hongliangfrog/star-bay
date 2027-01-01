"""表情动作与附近频道（v14，对标《魔兽世界》/wave /bow + /say）：

- emote {emote, target?}：对某位居民（或附近所有人）做表情；AI 居民按人设、关系、心情回应
  （大模型：一句话 + 回应动作；不可用时按关系与性格从模板里挑）
- say {text}：附近频道；8 米内的居民都"听到"，好感最高 / 最外向的 1~2 位插话
- 每位居民对同一表情 30 秒冷却，避免刷好感；好感变化有上限（±2 / 次）

推送：emote_reply {id, name, text, anim}
"""
from __future__ import annotations

import logging
import math
import time

from ..core.system import System
from ..engine.util import clamp

log = logging.getLogger("town.emote")

EMOTES = {
    "wave": ("挥手", "向你挥手", 1.0), "bow": ("鞠躬", "向你鞠了一躬", 1.5), "dance": ("跳舞", "跳起了舞", 1.0),
    "cheer": ("欢呼", "欢呼起来", 1.0), "sit": ("坐下", "坐了下来", 0.0), "laugh": ("大笑", "哈哈大笑", 0.8),
    "cry": ("哭", "难过地哭了", 0.0), "hug": ("拥抱", "张开双臂想拥抱你", 2.0), "clap": ("鼓掌", "为你鼓掌", 1.0),
    "thank": ("感谢", "向你道谢", 1.5),
}
# 模板回应：[(条件, 台词, 回应动作)]；条件：warm / neutral / cold / sad（玩家哭时）
REPLY = {
    "wave": {"warm": [("嘿！{p}！", "cheer"), ("你好呀～", "talk")], "neutral": [("哦，你好。", "talk")], "cold": [("……", "idle")]},
    "bow": {"warm": [("哎呀，这么客气干嘛！", "cheer"), ("你也太有礼貌了吧～", "talk")], "neutral": [("不用这么客气。", "talk")],
            "cold": [("嗯。", "idle")]},
    "dance": {"warm": [("哈哈，带我一个！", "cheer"), ("跳得不错嘛！", "cheer")], "neutral": [("……你心情挺好啊。", "talk")],
              "cold": [("注意点影响。", "idle")]},
    "cheer": {"warm": [("什么好事？说来听听！", "cheer")], "neutral": [("怎么这么开心？", "talk")], "cold": [("……", "idle")]},
    "laugh": {"warm": [("你笑什么呀？我也想笑了！", "cheer")], "neutral": [("有什么好笑的？", "talk")], "cold": [("笑什么笑。", "idle")]},
    "cry": {"warm": [("怎么了？别哭别哭……我在呢。", "talk")], "neutral": [("你……还好吗？", "talk")], "cold": [("有事就说。", "idle")]},
    "hug": {"warm": [("来，抱一个！", "cheer")], "neutral": [("啊，这个……好吧。", "talk")], "cold": [("别这样。", "idle")]},
    "clap": {"warm": [("谢谢谢谢！", "cheer")], "neutral": [("嗯？", "talk")], "cold": [("……", "idle")]},
    "thank": {"warm": [("跟我还客气什么！", "cheer")], "neutral": [("不客气。", "talk")], "cold": [("嗯。", "idle")]},
    "sit": {"warm": [("累了吧？坐会儿。", "talk")], "neutral": [], "cold": []},
}


class SocialEmoteSystem(System):
    id, order, version = "social_emote", 92, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self._cd: dict[str, float] = {}

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def _near(self, a, r: float) -> list:
        w = self.world
        out = []
        for ag in w.living():
            if ag.is_player or not ag.pos or not ag.alive:
                continue
            if (ag.place or None) != (a.place or None):     # 同一室内，或者都在户外
                continue
            d = math.hypot(ag.pos[0] - a.pos[0], ag.pos[1] - a.pos[1])
            if d <= r:
                out.append((d, ag))
        out.sort(key=lambda x: x[0])
        return [ag for _, ag in out]

    def _warm(self, npc, a) -> str:
        rl = npc.r(a.id)
        v = rl.affinity + npc.p("A") * 20 + npc.p("E") * 10
        return "warm" if v > 30 else ("neutral" if v > -10 else "cold")

    # ------------------------------------------------------------ 表情 ----
    def emote(self, emote: str, target: str | None) -> dict:
        a = self.player
        if a is None or emote not in EMOTES:
            return {"ok": False, "error": "未知表情"}
        w = self.world
        label, desc, aff = EMOTES[emote]
        targets = []
        if target and target in w.agents:
            targets = [w.agents[target]]
        else:
            targets = self._near(a, 8.0)[:3]
        a.ext.setdefault("player", {})["anim"] = emote
        replied = 0
        now = time.monotonic()
        for npc in targets:
            key = f"{npc.id}:{emote}"
            if now - self._cd.get(key, -99) < 30:
                continue
            self._cd[key] = now
            warm = self._warm(npc, a)
            rl = npc.r(a.id)
            if aff > 0 and warm != "cold":
                rl.affinity = clamp(rl.affinity + min(2.0, aff), -100, 100)
            npc.memory.add(w.t, f"{a.name}{desc}", 3, "observation", [a.id])
            self._reply(npc, a, emote, warm, replied)
            replied += 1
        return {"ok": True, "emote": emote, "label": label, "targets": [n.id for n in targets]}

    def _reply(self, npc, a, emote: str, warm: str, idx: int) -> None:
        w = self.world
        pool = REPLY.get(emote, {}).get(warm, [])
        if not pool:
            return
        text, anim = pool[w.rng.randrange(len(pool))]
        text = text.replace("{p}", a.name)
        self._push(npc, text, anim)
        sim = self.sim
        if sim.director.enabled() and sim.llm.player_available() and idx == 0:
            label, desc, _ = EMOTES[emote]

            async def run():
                sys, user = sim.prompts.render(
                    "life_writer", task=f"主人公对你做了一个动作：{desc}（/{label}）。用一句话（不超过 20 字）自然地回应，并选一个回应动作。",
                    persona=sim.persona(npc), relation=sim.rel_desc(npc, a),
                    memories="\n".join(f"- {m.text}" for m in npc.memory.about(a.id, 4)) or "- 无", player=a.name,
                    format='{"text": "你的回应", "anim": "cheer|talk|idle|wave"}')
                d = await sim.llm.chat_json(sys, user, "small", 150, 0.9, priority=True, validate=lambda x: isinstance(x.get("text"), str))
                if d and d["text"].strip():
                    an = d.get("anim") if d.get("anim") in ("cheer", "talk", "idle", "wave") else anim
                    self._push(npc, d["text"][:30], an)

            sim._spawn(run())

    def _push(self, npc, text: str, anim: str) -> None:
        w = self.world
        npc.bubble = {"text": text, "kind": "say", "until": w.t + 6, "emotion": npc.emotion.get("label")}
        npc.touch()
        w.bus.send({"type": "emote_reply", "id": npc.id, "name": npc.name, "text": text, "anim": "cheer" if anim == "wave" else anim})

    # ------------------------------------------------------------ 附近频道 ----
    def say(self, text: str) -> dict:
        a = self.player
        text = (text or "").strip()[:80]
        if a is None or not text:
            return {"ok": False}
        w = self.world
        from ..llm.safety import SAFETY
        text, _ = SAFETY.clean_input(text)
        near = self._near(a, 8.0)
        a.bubble = {"text": text, "kind": "say", "until": w.t + 5}
        a.touch()
        w.bus.send({"type": "nearby_say", "id": a.id, "name": a.name, "text": text})
        for npc in near:
            npc.memory.add(w.t, f"听到{a.name}说：「{text[:30]}」", 2, "observation", [a.id])
        # 最想接话的 1~2 位：好感 + 外向
        cands = sorted(near, key=lambda n: -(n.r(a.id).affinity + n.p("E") * 30))[:2]
        sim = self.sim
        for i, npc in enumerate(cands):
            if self._warm(npc, a) == "cold" and i > 0:
                continue
            if sim.director.enabled() and sim.llm.player_available():
                self._llm_chime(npc, a, text, i)
            elif w.rng.random() < 0.6:
                self._push(npc, w.rng.choice(["哈哈，是吗？", "真的假的？", "我也这么觉得！", "嗯嗯。", "说得对。"]), "talk")
        return {"ok": True, "heard": [n.id for n in near]}

    def _llm_chime(self, npc, a, text: str, i: int) -> None:
        sim = self.sim

        async def run():
            sys, user = sim.prompts.render(
                "life_writer", task=f"你在附近听到主人公说了一句话：「{text}」。像旁边的人自然插话那样回一句（不超过 25 字）；"
                                    f"如果和你无关、不想接话，text 留空。",
                persona=sim.persona(npc), relation=sim.rel_desc(npc, a),
                memories="\n".join(f"- {m.text}" for m in npc.memory.about(a.id, 3)) or "- 无", player=a.name,
                format='{"text": "插话或空字符串"}')
            d = await sim.llm.chat_json(sys, user, "small", 120, 0.9, priority=True, validate=lambda x: isinstance(x.get("text"), str))
            if d and d["text"].strip():
                import asyncio
                await asyncio.sleep(0.6 * i)
                self._push(npc, d["text"][:30], "talk")

        sim._spawn(run())

    def command(self, client, msg):
        t = msg.get("type")
        if t == "emote":
            return self.emote(str(msg.get("emote", "")), msg.get("target"))
        if t == "nearby_say":
            return self.say(str(msg.get("text", "")))
        return None
