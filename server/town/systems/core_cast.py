"""核心居民（v11）：content/agents/core/<id>.yaml 手写内容，让玩家记住"那个人"。

- 口头禅覆盖、角色定位、标志性地点、每日固定仪式 → 写进人设（大模型提示词）
- 每日仪式：到点时让居民前往固定地点做固定的事（不打断对话 / 睡觉 / 玩家互动），并留下一条记忆
- 心动事件：2/4/6/8/10 心使用手写骨架（标题 / 台词 / 纪念品）；有大模型时只做润色，保持骨架不变

不改变经济（仪式里的行动走正常结算）。
"""
from __future__ import annotations

import glob
import logging
from pathlib import Path

import yaml

from ..core.system import System
from ..engine import clock

log = logging.getLogger("town.core_cast")


class CoreCastSystem(System):
    id, order, version = "core_cast", 96, 1

    def __init__(self, sim):
        super().__init__(sim)
        self.cast: dict[str, dict] = {}
        d = Path(sim.content.dir) / "agents" / "core"
        for fp in sorted(glob.glob(str(d / "*.yaml"))):
            doc = yaml.safe_load(Path(fp).read_text(encoding="utf-8")) or {}
            if doc.get("id"):
                self.cast[str(doc["id"])] = doc
        self._done: dict[str, int] = {}     # "agent:ritual_idx" → 最近执行的日子
        import random
        self.rng = random.Random((getattr(sim.cfg, "seed", None) or 0) + 2222)
        sim.core_cast = self
        self._wrap_persona()

    # ------------------------------------------------------------ 人设 ----
    def setup(self) -> None:
        self._apply()

    def on_load(self) -> None:
        self._apply()

    def _apply(self) -> None:
        for aid, c in self.cast.items():
            a = self.world.agents.get(aid)
            if a is None:
                continue
            if c.get("catchphrases"):
                a.catchphrases = list(c["catchphrases"])

    def _wrap_persona(self) -> None:
        orig = self.sim.persona

        def persona(a) -> str:
            base = orig(a)
            c = self.cast.get(a.id)
            if not c:
                return base
            extra = []
            if c.get("role"):
                extra.append(f"在小镇中的角色：{c['role']}")
            spot = c.get("spot")
            if spot and spot in self.world.buildings:
                extra.append(f"最常出现的地方：{self.world.buildings[spot].name}")
            rit = [f"{self._hm(r['hour'])} {r['text']}" for r in c.get("rituals", [])]
            if rit:
                extra.append("每天的固定习惯：" + "；".join(rit))
            return base + "\n" + "\n".join(extra)

        self.sim.persona = persona

    @staticmethod
    def _hm(h: float) -> str:
        return f"{int(h):02d}:{int(round((h % 1) * 60)):02d}"

    def save(self):
        return {"done": self._done}

    def load(self, data, version):
        self._done = dict((data or {}).get("done", {}))

    # ------------------------------------------------------------ 每日仪式 ----
    def on_hour(self) -> None:
        w = self.world
        day = w.day()
        h = clock.hour(w.t)
        for aid, c in self.cast.items():
            a = w.agents.get(aid)
            if a is None or not a.alive or a.is_player:
                continue
            for i, r in enumerate(c.get("rituals", [])):
                key = f"{aid}:{i}"
                if self._done.get(key) == day:
                    continue
                rh = float(r.get("hour", 0))
                if not (rh <= h < rh + 1.0):
                    continue
                if not self._free(a):
                    continue
                self._done[key] = day
                self._perform(a, r)

    @staticmethod
    def _free(a) -> bool:
        act = (a.action or {}).get("type")
        return not a.convo and act not in ("sleep",) and not getattr(a, "busy_with_player", False)

    def _perform(self, a, r: dict) -> None:
        w = self.world
        place = r.get("place")
        if place not in w.buildings:
            return
        # 走过去做固定的事：走 brain.start（正常寻路 + 结算）；行动对该地点无效时退回"闲逛"
        from ..agents import brain as brain_mod
        from ..agents.actions import ACTIONS

        act = str(r.get("action", "stroll"))
        kind = w.buildings[place].kind
        ad = ACTIONS.get(act)
        if ad is None or (ad.kinds and kind not in ad.kinds):
            act = next((x for x in ("stroll", "chat", "rest") if x in ACTIONS and (not ACTIONS[x].kinds or kind in ACTIONS[x].kinds)), "")
        if act:
            # 独立随机源：仪式不消耗 world.rng，其它系统的随机序列保持不变（可复现）
            saved = w.rng
            w.rng = self.rng
            try:
                brain_mod.start(self.sim, a, act, place, {"label": str(r["text"])[:24]})
            except Exception as e:     # 寻路失败等：只留记忆与念头，不影响模拟
                log.debug("ritual %s 未能执行：%s", a.id, e)
            finally:
                w.rng = saved
        a.memory.add(w.t, f"照例{r['text']}", 3, "routine")
        a.thought = str(r["text"])[:60]
        a.touch()

    # ------------------------------------------------------------ 心动事件 ----
    def heart_script(self, npc_id: str, hearts: int) -> dict | None:
        c = self.cast.get(npc_id)
        if not c:
            return None
        h = (c.get("hearts") or {}).get(hearts) or (c.get("hearts") or {}).get(str(hearts))
        return h if isinstance(h, dict) and h.get("lines") else None

    def view(self, name, args):
        if name == "cast":
            return {"cast": [{"id": k, "role": v.get("role", ""), "spot": v.get("spot", "")} for k, v in self.cast.items()]}
        return None
