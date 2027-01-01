"""v82 深聊系统（R6，设计 §7.1-2/3/4）。

职责：
- command 路由：`deep_open {npc, via}` / `deep_send {npc, text, via}` / `deep_stop {sid}`。
  未识别的 type 一律返回 None（由 server.py 的 catch-all 广播给各系统，不改动 server.py）。
- 持久化：`sim.director.deep_hist`（每个对象的深聊历史）随存档读写，load 时 setdefault 兼容旧档。
- 对象解析：真实居民用 `director.from_agent`；虚拟 NPC（id 形如 `npc:<bid>:<idx>`）用
  `director.virtual`，名字 / 人设与室内快聊 NPC 一致（懒导入 interior 的 NPC_NAMES / PERSONAS）。
- 距离限制（§7.1-4）：面对面深聊要求玩家与居民距离 < 6 米（或同一建筑），`via == "phone"` 时豁免。
"""
from __future__ import annotations

import logging

from ..core.system import System
from ..engine.util import dist

log = logging.getLogger("town.deep_talk")

FACE_RANGE = 6.0     # v82：面对面深聊最大距离（米，§7.1-4）
MAX_TEXT = 1000      # v82：深聊单条最长（字符，§7.1-3）


class DeepTalkSystem(System):
    id, order, version = "deep_talk", 66, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        # v82：存档段。deep_hist 真身在 sim.director 上，这里只在 save/load 时搬运。
        self.d = {"deep_hist": {}}
        sim.deep_sys = self

    # ------------------------------------------------------------ 生命周期 ----
    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def save(self) -> dict:
        dh = getattr(self.sim.director, "deep_hist", None)
        if isinstance(dh, dict):
            self.d["deep_hist"] = dh
        return self.d

    def load(self, data: dict, version: int) -> None:
        self.d.update(data or {})
        self.d.setdefault("deep_hist", {})
        dh = self.d.get("deep_hist")
        if isinstance(dh, dict):
            # v82：读档还原到 director；逐条补默认值兼容旧档
            for rec in dh.values():
                if isinstance(rec, dict):
                    rec.setdefault("msgs", [])
                    rec.setdefault("summary", "")
            self.sim.director.deep_hist = dh

    # ------------------------------------------------------------ 对象解析 ----
    def _resolve(self, npc_id: str, player):
        """返回 (Speaker dict, agent|None)。真实居民 → from_agent(agent)；虚拟 NPC → virtual。找不到 → (None, None)。"""
        d = self.sim.director
        agent = self.world.agents.get(npc_id)
        if agent is not None:
            return d.from_agent(agent, player), agent
        if str(npc_id).startswith("npc:"):
            sp = self._virtual_speaker(str(npc_id))
            if sp is not None:
                return sp, None
        return None, None

    def _virtual_speaker(self, npc_id: str):
        """室内虚拟 NPC（`npc:<bid>:<idx>`）人设，取名 / 人设与 interior.npc_talk 完全一致。"""
        parts = npc_id.split(":")
        if len(parts) != 3:
            return None
        bid, idx_s = parts[1], parts[2]
        b = self.world.buildings.get(bid)
        if b is None:
            return None
        try:
            idx = int(idx_s)
        except (TypeError, ValueError):
            idx = 0
        from .interior import NPC_NAMES, PERSONAS        # v82：懒导入，避免模块循环
        seed = abs(hash((bid, idx))) % 10000
        name = NPC_NAMES[seed % len(NPC_NAMES)]
        persona = PERSONAS[(seed // 7) % len(PERSONAS)]
        return self.sim.director.virtual(npc_id, name, "顾客", b.name, persona)

    # ------------------------------------------------------------ 指令 ----
    def command(self, client, msg: dict):
        t = msg.get("type")
        if t == "deep_open":
            return self._open(msg)
        if t == "deep_send":
            return self._send(msg)
        if t == "deep_stop":
            return self._stop(msg)
        return None

    def _open(self, msg: dict) -> dict:
        a = self.player
        if a is None:
            return {"ok": False, "error": "还没有创建角色"}
        npc_id = str(msg.get("npc", ""))
        via = str(msg.get("via", ""))
        sp, agent = self._resolve(npc_id, a)
        if sp is None:
            return {"ok": False, "error": "对方不在"}
        if agent is not None:
            if not agent.alive or getattr(agent, "is_player", False):
                return {"ok": False, "error": "对象不存在"}
            if (agent.action or {}).get("type") == "sleep":
                return {"ok": False, "error": f"{agent.name}在睡觉"}
            # v82：距离限制（§7.1-4）——非手机时要求 < 6 米或同建筑；虚拟 NPC 已在建筑内，不额外判
            if via != "phone" and dist(a.pos, agent.pos) > FACE_RANGE and a.place != agent.place:
                return {"ok": False, "error": "离得太远了"}
        d = self.sim.director
        rec = d.deep_hist.get(sp["id"], {"msgs": [], "summary": ""})
        ps = self.sim.player_sys
        if agent is not None and ps is not None:
            card = ps._npc_card(agent)
        else:
            card = {"id": sp["id"], "name": sp["name"]}
        return {"ok": True, "npc": card, "summary": rec.get("summary", ""),
                "history": self._recent(rec, 20), "llm": bool(d.enabled())}

    def _send(self, msg: dict) -> dict:
        a = self.player
        if a is None:
            return {"ok": False, "error": "还没有创建角色"}
        text = str(msg.get("text", ""))[:MAX_TEXT].strip()
        if not text:
            return {"ok": False, "error": "没内容"}
        npc_id = str(msg.get("npc", ""))
        via = str(msg.get("via", ""))
        sp, agent = self._resolve(npc_id, a)
        if sp is None:
            return {"ok": False, "error": "对方不在"}
        d = self.sim.director
        sid = d.deep_start(agent if agent is not None else sp, a, text, via=via)
        return {"ok": True, "sid": sid, "pending": sid, "llm": bool(d.enabled())}

    def _stop(self, msg: dict) -> dict:
        self.sim.director.deep_stop(str(msg.get("sid", "")))
        return {"ok": True}

    # ------------------------------------------------------------ 工具 ----
    @staticmethod
    def _recent(rec: dict, n: int) -> list:
        out: list = []
        for m in rec.get("msgs", [])[-n:]:
            if isinstance(m, dict):
                out.append({"role": str(m.get("role", "")), "text": str(m.get("content", ""))})
        return out
