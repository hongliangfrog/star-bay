"""一天的节奏导演（v11）：保证每天至少 1 个"安静时刻"和 1 个"惊喜时刻"，并避免事件扎堆或冷场。

参考《动森》《星露谷》的节奏：大事件之间留白，玩家心情低落时给一点温暖，太久没事发生时安排一次偶遇。

- 事件密度：统计最近 3 个游戏小时推送给主人公的"有感事件"（消息 / 心动 / 剧情 / 升级 / 来信 …）
  密度 ≥ 3：冷却，不再安排；密度 = 0 且超过 4 小时：安排一个小惊喜
- 安静时刻：日落前后（17:30~19:00）主人公在户外 → 提示"去海边 / 广场看看夕阳"，并加一个情绪加成
- 惊喜时刻（每天一次，10:00~20:00 随机时刻，受密度调度）：
    偶遇：一位好感最高的核心居民主动来找你搭话（npc_approach，复用现有协议）
    小事：捡到东西 / 路边小猫 / 天空彩虹（雨后），带情绪加成
- 心情低落（情绪档位 不开心 / 崩溃）：优先安排温暖类惊喜

只发通知 / 情绪加成 / 主动搭话，不改经济，不影响 AI 居民自治。
"""
from __future__ import annotations

import logging

from ..core.system import System
from ..engine import clock

log = logging.getLogger("town.director")

FELT = {"phone_message", "story_event", "life_event", "npc_approach", "progress_event", "notification"}

SMALL_THINGS = [
    {"text": "你在路边捡到一枚闪亮的旧硬币，上面印着四十年前的星湾渡口。", "moodlet": "lucky_find", "icon": "🪙"},
    {"text": "一只橘猫从墙头跳下来，蹭了蹭你的裤脚，又大摇大摆地走了。", "moodlet": "cute_moment", "icon": "🐈"},
    {"text": "街角面包房飘来刚出炉的香味，老板娘冲你招了招手。", "moodlet": "cozy", "icon": "🥐"},
    {"text": "有个小朋友塞给你一张画，上面画着一个笑脸，说是送给「新来的人」。", "moodlet": "warm_heart", "icon": "🖍"},
]
RAINBOW = {"text": "雨停了。抬头一看，一道彩虹横跨整个海湾。", "moodlet": "rainbow", "icon": "🌈"}


class RhythmDirector(System):
    id, order, version = "rhythm", 98, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.d = {"day": -1, "quiet_done": False, "surprise_done": False, "surprise_h": 14.0, "felt": [], "last_rain": False}
        # 独立随机源：不消耗 world.rng，避免改变其它系统的随机序列（可复现）
        import random
        self.rng = random.Random((getattr(sim.cfg, "seed", None) or 0) + 1111)
        self._wrap_bus()

    def save(self):
        return self.d

    def load(self, data, version):
        self.d.update(data or {})

    def enabled(self) -> bool:
        feats = self.sim.content.world_cfg.get("features") or {}
        return bool(feats.get("director", True))

    # ------------------------------------------------------------ 事件密度 ----
    def _wrap_bus(self) -> None:
        bus = self.world.bus
        orig = bus.send

        def send(msg: dict, *a, **k):
            try:
                if msg.get("type") in FELT:
                    self.d["felt"].append(self.world.t)
                    self.d["felt"] = self.d["felt"][-40:]
            except Exception:
                pass
            return orig(msg, *a, **k)

        bus.send = send

    def density(self, hours: float = 3.0) -> int:
        t0 = self.world.t - hours * 60
        return sum(1 for t in self.d["felt"] if t >= t0)

    def idle_minutes(self) -> float:
        return self.world.t - (self.d["felt"][-1] if self.d["felt"] else self.world.t - 999)

    # ------------------------------------------------------------ 调度 ----
    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def on_hour(self) -> None:
        if not self.enabled():
            return
        a = self.player
        if a is None:
            return
        w = self.world
        day = w.day()
        if self.d["day"] != day:
            self.d.update({"day": day, "quiet_done": False, "surprise_done": False,
                           "surprise_h": round(self.rng.uniform(10.0, 20.0), 1)})
        h = clock.hour(w.t)
        sleeping = (a.action or {}).get("type") == "sleep"
        if sleeping:
            return
        rainy = str(w.weather.get("kind", "")) in ("rain", "storm")
        # 雨后彩虹：优先级最高的"惊喜"
        if self.d.get("last_rain") and not rainy and 8 <= h < 18 and not self.d["surprise_done"]:
            self._small_thing(a, RAINBOW)
        self.d["last_rain"] = rainy
        # 安静时刻：日落
        if not self.d["quiet_done"] and 17.5 <= h < 19.0 and not rainy and a.place is None:
            self.d["quiet_done"] = True
            self._quiet(a)
        # 惊喜时刻：到点 + 不扎堆；或者冷场太久
        dens = self.density()
        due = h >= self.d["surprise_h"] and h < 21.0
        cold = self.idle_minutes() > 240 and 9 <= h < 21
        if not self.d["surprise_done"] and (due or cold) and dens < 3:
            self._surprise(a)

    def _mood_low(self, a) -> bool:
        life = self.sim.systems.get("life")
        if not life:
            return False
        try:
            return life.mood(a).get("level") in ("不开心", "崩溃")
        except Exception:
            return False

    def _quiet(self, a) -> None:
        w = self.world
        ps = self.sim.player_sys
        adv = getattr(self.sim, "adventure", None)
        roof = adv is not None and "climb" in adv.d.get("abilities", [])
        text = ("🌅 太阳快落山了。爬上咖啡馆的屋顶看看吧——整个星湾都是金色的。" if roof and self.rng.random() < 0.5
                else "🌅 太阳快落山了。去海边或广场坐一会儿吧——星湾的黄昏很值得看。")
        w.bus.send({"type": "notification", "kind": "quiet", "text": text})
        life = self.sim.systems.get("life")
        if life:
            life.add(a, "sunset", "星湾的黄昏")
        if ps:
            ps.log("安静时刻：黄昏")

    def _surprise(self, a) -> None:
        w = self.world
        self.d["surprise_done"] = True
        low = self._mood_low(a)
        # 偶遇（60%，心情低落时 80%）：好感最高、此刻空闲的核心居民主动来找你
        if self.rng.random() < (0.8 if low else 0.6) and self._encounter(a, low):
            return
        self._small_thing(a, self.rng.choice(SMALL_THINGS))

    def _encounter(self, a, low: bool) -> bool:
        w = self.world
        cc = getattr(self.sim, "core_cast", None)
        pool = list(cc.cast) if cc else []
        cands = []
        for nid in pool:
            n = w.agents.get(nid)
            if n is None or not n.alive or n.convo or (n.action or {}).get("type") in ("sleep", "work"):
                continue
            cands.append((n.r(a.id).affinity if a.id in n.rel else 0.0, n))
        if not cands:
            return False
        cands.sort(key=lambda x: -x[0])
        npc = cands[0][1]
        import math

        line = (f"{a.name}，你看起来有点累。走，陪你走一段。" if low else f"嘿，{a.name}！正好碰到你——")
        npc.heading = math.atan2(a.pos[0] - npc.pos[0], a.pos[1] - npc.pos[1])
        npc.bubble = {"text": line, "kind": "say", "until": w.t + 8, "emotion": npc.emotion.get("label")}
        npc.touch()
        npc.memory.add(w.t, f"特地去找了{a.name}", 4, "event", [a.id])
        w.bus.send({"type": "npc_approach", "id": npc.id, "name": npc.name, "text": line})
        return True

    def _small_thing(self, a, st: dict) -> None:
        w = self.world
        self.d["surprise_done"] = True
        w.bus.send({"type": "notification", "kind": "surprise", "text": f"{st['icon']} {st['text']}"})
        life = self.sim.systems.get("life")
        if life:
            life.add(a, st["moodlet"], st["text"][:16])
        a.memory.add(w.t, st["text"], 5, "event")

    def view(self, name, args):
        if name == "state":
            return {**{k: v for k, v in self.d.items() if k != "felt"}, "density": self.density(), "idle_min": round(self.idle_minutes())}
        return None
