"""1.2 趣味（社交主干）：让居民主动来找你，让关系有「解锁」的盼头。
- 邀约：每天 07:00 后，1~2 位认识你的居民发来邀约（content/life/invites.yaml）。答应 → 进 words 的约定，
  居民自己也会按时去（commitments）；到点你在场 = 兑现（好感 +5、上晨报），不在 = 爽约。婉拒 / 不回 = 好感 -1。
- 秘密：和具名居民的关系第一次到「朋友」「挚友」时，TA 告诉你一个秘密（content/life/secrets.yaml），
  写进双方记忆（深聊时会接着聊），事件进晨报，关系卡里能翻看。
协议：invite_answer {id, yes} → {ok, text}；get_view {system: invites, name: pending | secrets, args: {npc}}
推送：invite {invite}、secret_unlocked {npc, name, tier, text}
"""
from __future__ import annotations

import logging

import yaml

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.invites")

TIERS = (("friend", "朋友", ("朋友", "挚友", "恋人", "配偶")), ("bestie", "挚友", ("挚友", "恋人", "配偶")))
MAX_PER_DAY = 2


class InvitesSystem(System):
    id, order, version = "invites", 72, 1
    requires = ("player", "words")

    def __init__(self, sim):
        super().__init__(sim)
        self.d = {"pending": [], "day": -1, "seq": 0, "unlocked": {}, "used": {}}
        base = sim.content.dir / "life"
        self.pool = _load(base / "invites.yaml").get("invites") or {}
        self.secrets = _load(base / "secrets.yaml").get("secrets") or {}

    def save(self) -> dict:
        return self.d

    def load(self, data: dict, version: int) -> None:
        for k, v in self.d.items():
            data.setdefault(k, v)
        self.d = data

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 每小时 ----
    def on_hour(self) -> None:
        p = self.player
        if p is None:
            return
        self._expire()
        self._milestones(p)
        w = self.world
        day = clock.day_index(w.t)
        if self.d["day"] != day and clock.hour(w.t) >= 7:
            self.d["day"] = day
            self._send_invites(p)

    def _send_invites(self, p) -> None:
        w = self.world
        words = self.sim.systems.get("words")
        busy = {x["npc"] for x in (words.d.get("promises", []) if words else []) if x.get("status") == "open"}
        busy |= {x["npc"] for x in self.d["pending"]}
        cands = []
        for nid, opts in self.pool.items():
            a = w.agents.get(nid)
            if a is None or not a.alive or nid in busy or not opts:
                continue
            rl = a.r(p.id)
            if rl.familiarity < 3 and rl.affinity < 5:      # 还不认识你的人不会突然约你
                continue
            # 同一个人尽量不连着两天约你——昨天约过的排到最后，没别人时才轮到（试玩：第 2 天一个邀约都没有）
            recent = self.d.setdefault("last_day", {}).get(nid, -9) >= clock.day_index(w.t) - 1
            cands.append((rl.affinity + w.rng.random() * 25 - (1000 if recent else 0), a, opts))
        cands.sort(key=lambda x: x[0], reverse=True)
        for _score, a, opts in cands[:MAX_PER_DAY]:
            used = self.d["used"].setdefault(a.id, 0)
            o = opts[used % len(opts)]
            self.d["used"][a.id] = used + 1
            if o.get("at") not in w.buildings:
                continue
            t = clock.next_time_of_day(w.t + 120, float(o.get("hour", 15)))
            self.d["seq"] += 1
            inv = {"id": f"iv{self.d['seq']}", "npc": a.id, "name": a.name, "what": str(o.get("what", "")),
                   "place": o["at"], "place_name": w.buildings[o["at"]].name, "t": t, "time": clock.full_str(t)}
            self.d["pending"].append(inv)
            self.d.setdefault("last_day", {})[a.id] = clock.day_index(w.t)
            log.info("邀约：%s → %s @ %s", a.name, inv["what"], inv["time"])
            w.bus.send({"type": "invite", "invite": inv})
            ps = self.sim.player_sys
            if ps is not None and hasattr(ps, "log"):
                ps.log(f"{a.name}约你：{inv['what']}")

    def _expire(self) -> None:
        w = self.world
        keep = []
        for inv in self.d["pending"]:
            if w.t >= inv["t"] - 30:                          # 快到点还没回 = 当作没理
                a = w.agents.get(inv["npc"])
                p = self.player
                if a is not None and p is not None:
                    # 1.2 试玩调整：没看到手机不算失礼，不扣好感（以前每天悄悄 -1，玩家不知道为什么关系在掉）
                    a.memory.add(w.t, f"约{p.name}{inv['what'][:16]}，对方没回我", 3, "event", [p.id])
                continue
            keep.append(inv)
        self.d["pending"] = keep

    def answer(self, iid: str, yes: bool) -> dict:
        w, p = self.world, self.player
        inv = next((x for x in self.d["pending"] if x["id"] == iid), None)
        if inv is None or p is None:
            return {"ok": False, "error": "邀约已经过期了"}
        self.d["pending"].remove(inv)
        a = w.agents.get(inv["npc"])
        if a is None:
            return {"ok": False, "error": "对方不在镇上了"}
        rl = a.r(p.id)
        if not yes:
            rl.affinity = clamp(rl.affinity - 1, -100, 100)
            a.memory.add(w.t, f"约{p.name}{inv['what'][:16]}，被婉拒了", 4, "event", [p.id])
            return {"ok": True, "text": f"你婉拒了{a.name}。"}
        words = self.sim.systems.get("words")
        words.d["seq"] = words.d.get("seq", 0) + 1
        words.d["promises"].append({"id": f"pi{words.d['seq']}", "npc": a.id, "by": "player", "kind": "invite",
                                    "what": f"{inv['time'][-5:]} 和{a.name}：{inv['what']}", "place": inv["place"],
                                    "t": inv["t"], "status": "open"})
        a.commitments.append({"t": inv["t"], "place": inv["place"], "activity": "hangout", "with": p.id, "what": inv["what"]})
        rl.affinity = clamp(rl.affinity + 1, -100, 100)
        a.memory.add(w.t, f"{p.name}答应了我的邀约：{inv['what']}", 5, "dialogue", [p.id])
        self.sim.track("invite_accept", 1, npc=a.id)
        return {"ok": True, "text": f"🤝 答应了{a.name}：{inv['time']} 在{inv['place_name']}（手机 → 约定）"}

    # ------------------------------------------------------------ 秘密 ----
    def _milestones(self, p) -> None:
        w = self.world
        for nid, sec in self.secrets.items():
            a = w.agents.get(nid)
            if a is None or not a.alive:
                continue
            tag = a.r(p.id).tag
            got = self.d["unlocked"].setdefault(nid, [])
            for key, label, ok_tags in TIERS:
                if key in got or tag not in ok_tags or not sec.get(key):
                    continue
                got.append(key)
                text = str(sec[key])
                a.memory.add(w.t, f"我把心里话告诉了{p.name}：{text}", 8, "dialogue", [p.id])
                p.memory.add(w.t, f"{a.name}告诉我：{text}", 7, "dialogue", [a.id])
                w.bus.emit("bond", f"你和{a.name}成了{label}", [p.id, a.id], 7)
                w.bus.send({"type": "secret_unlocked", "npc": nid, "name": a.name, "tier": label, "text": text})
                self.sim.track("secret", 1, npc=nid)

    def secrets_of(self, nid: str) -> list:
        sec = self.secrets.get(nid) or {}
        return [{"tier": label, "text": str(sec.get(key, ""))} for key, label, _ in TIERS if key in self.d["unlocked"].get(nid, [])]

    # ------------------------------------------------------------ 协议 ----
    def command(self, client, msg: dict):
        if msg.get("type") == "invite_answer":
            return self.answer(str(msg.get("id", "")), bool(msg.get("yes", False)))
        return None

    def view(self, name: str, args: dict):
        if name == "pending":
            return {"pending": list(self.d["pending"])}
        if name == "secrets":
            return {"secrets": self.secrets_of(str(args.get("npc", "")))}
        return None


def _load(p) -> dict:
    try:
        return (yaml.safe_load(p.read_text(encoding="utf-8")) or {}) if p.exists() else {}
    except Exception:
        log.exception("读取 %s 失败", p)
        return {}
