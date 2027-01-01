"""冒险挑战（v13）：跑酷 / 飞车 / 寻宝 / 追逐 / 信使，全部由 AI 居民委托。

协议（客户端 → 服务器）
  adv_list                           → 可接的挑战（按委托人好感与时间过滤）+ 已解锁能力 + 个人纪录
  adv_accept {id}                    → 接受：返回挑战规格（路线点、时限、评级线、开场白、送达目标位置）
  adv_finish {id, time, ok, misses}  → 结算：评级、奖励、结算台词、解锁、纪录
  adv_abilities                      → 已解锁的移动能力
推送（服务器 → 客户端）
  adv_offer {id, giver, name, title, line}   居民主动来委托（节奏导演 / 对话触发）
  adv_line  {id, giver, name, text, kind}    大模型改写后的台词（开场 / 结算）

防作弊：结算时校验 用时 ≥ 理论最短时间（路线长度 / 最大速度）；一场挑战 10 分钟内有效；
        每个挑战每个游戏日最多结算 3 次；奖励不含金钱（经济守恒）。
"""
from __future__ import annotations

import logging
import math
import time
from pathlib import Path

import yaml

from ..core.system import System
from ..engine.util import clamp

log = logging.getLogger("town.adventure")

BASE_ABILITIES = ["jump", "sprint", "vault", "climb"]
MAX_MOVE_SPEED = {"courier": 14.0, "stars": 14.0, "treasure": 14.0, "chase": 14.0, "rush": 60.0, "tank_rush": 22.0}


class AdventureSystem(System):
    id, order, version = "adventure", 94, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        p = Path(sim.content.dir) / "adventure" / "challenges.yaml"
        doc = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        self.defs: dict[str, dict] = {str(c["id"]): c for c in (doc or {}).get("challenges", [])}
        self.d = {"abilities": list(BASE_ABILITIES), "records": {}, "done": {}, "runs": {}, "offer_day": -1, "stars": 0}
        self._active: dict[str, dict] = {}     # id → {t0_real, spec}
        sim.adventure = self

    def save(self):
        return self.d

    def load(self, data, version):
        self.d.update(data or {})
        for ab in BASE_ABILITIES:
            if ab not in self.d["abilities"]:
                self.d["abilities"].append(ab)

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 规格 ----
    def _giver(self, c: dict):
        return self.world.agents.get(str(c.get("giver", "")))

    def _fmt(self, c: dict, text: str) -> str:
        a = self.player
        return str(text).replace("{riddle}", str(c.get("riddle", ""))).replace("{player}", a.name if a else "你")

    def spec(self, cid: str) -> dict | None:
        c = self.defs.get(cid)
        if not c:
            return None
        w = self.world
        g = self._giver(c)
        out = {"id": cid, "type": c["type"], "title": c["title"], "time": float(c["time"]), "grades": list(c["grades"]),
               "giver": c.get("giver"), "giver_name": g.name if g else "", "points": c.get("points", []),
               "item": c.get("item", ""), "riddle": c.get("riddle", ""),
               "intro": self._fmt(c, c.get("lines", {}).get("intro", "")), "best": self.d["records"].get(cid)}
        if c["type"] == "courier":
            tgt = w.agents.get(str(c.get("target", "")))
            if tgt:
                out["target"] = tgt.id
                out["target_name"] = tgt.name
                pos = list(tgt.pos)
                if tgt.place and tgt.place in w.buildings:
                    pos = list(w.buildings[tgt.place].door)
                out["points"] = [[pos[0], 0.5, pos[1]]]
        return out

    def available(self) -> list:
        a = self.player
        out = []
        if a is None:
            return out
        day = self.world.day()
        for cid, c in self.defs.items():
            g = self._giver(c)
            if g is None or not g.alive:
                continue
            runs = self.d["runs"].get(cid, {})
            if runs.get("day") == day and runs.get("n", 0) >= 3:
                continue
            if not self._unlocked(c):
                continue
            out.append({"id": cid, "title": c["title"], "type": c["type"], "giver": g.id, "giver_name": g.name,
                        "best": self.d["records"].get(cid), "done": cid in self.d["done"]})
        return out

    # ------------------------------------------------------------ 委托（居民主动） ----
    def on_hour(self) -> None:
        a = self.player
        if a is None:
            return
        w = self.world
        day = w.day()
        if self.d["offer_day"] == day:
            return
        h = (w.t % 1440) / 60
        if not (10 <= h < 19):
            return
        rd = self.sim.systems.get("rhythm")
        if rd is not None and rd.density() >= 3:
            return
        todo = [cid for cid in self.defs if cid not in self.d["done"] and self._unlocked(self.defs[cid])]
        pool = todo or [cid for cid in self.defs if self._unlocked(self.defs[cid])]
        if not pool:
            return
        self.d["offer_day"] = day
        cid = pool[day % len(pool)]
        self.offer(cid)

    def offer(self, cid: str) -> None:
        c = self.defs.get(cid)
        g = self._giver(c) if c else None
        if not c or g is None:
            return
        line = self._fmt(c, c.get("lines", {}).get("intro", ""))
        self.world.bus.send({"type": "adv_offer", "id": cid, "giver": g.id, "name": g.name, "title": c["title"], "line": line})
        g.bubble = {"text": line[:40], "kind": "say", "until": self.world.t + 8, "emotion": g.emotion.get("label")}
        g.touch()
        self._llm_line(cid, "intro", line)

    # ------------------------------------------------------------ 接受 / 结算 ----
    def _unlocked(self, c: dict) -> bool:
        """v18：前置条件（例如全城狂飙需要先守住保卫战第一回）。"""
        need = c.get("requires_invasion")
        if need:
            inv = getattr(self.sim, "invasion", None)
            return bool(inv and need in inv.d.get("cleared", []))
        return True

    def accept(self, cid: str) -> dict:
        sp = self.spec(cid)
        if sp is None:
            return {"ok": False, "error": "没有这个挑战"}
        if not self._unlocked(self.defs[cid]):
            return {"ok": False, "error": "先守住星湾保卫战第一回，孙警官才会批准坦克上街"}
        runs = self.d["runs"].setdefault(cid, {"day": -1, "n": 0})
        if runs["day"] == self.world.day() and runs["n"] >= 3:
            return {"ok": False, "error": "今天已经挑战好几次了，明天再来吧"}
        self._active[cid] = {"t0": time.monotonic(), "spec": sp}
        return {"ok": True, "spec": sp, "abilities": self.d["abilities"]}

    def _min_time(self, sp: dict) -> float:
        pts = sp.get("points") or []
        a = self.player
        if not pts or a is None:
            return 0.0
        prev = (a.pos[0], a.pos[1])
        dist = 0.0
        for p in pts:
            dist += math.hypot(p[0] - prev[0], p[2] - prev[1]) if sp["type"] != "stars" else 0.0
            prev = (p[0], p[2])
        return dist / MAX_MOVE_SPEED.get(sp["type"], 14.0) * 0.7

    def finish(self, cid: str, used: float, ok: bool, misses: int = 0) -> dict:
        act = self._active.pop(cid, None)
        c = self.defs.get(cid)
        a = self.player
        if act is None or c is None or a is None:
            return {"ok": False, "error": "挑战未开始或已失效"}
        sp = act["spec"]
        real = time.monotonic() - act["t0"]
        if real > 600:
            return {"ok": False, "error": "挑战超时失效"}
        try:
            used = float(used)
        except (TypeError, ValueError):
            used = real
        used = max(used, min(real, used + 2.0), self._min_time(sp))    # 客户端报的用时不能比真实时间短太多
        w = self.world
        runs = self.d["runs"].setdefault(cid, {"day": -1, "n": 0})
        if runs["day"] != w.day():
            runs.update({"day": w.day(), "n": 0})
        runs["n"] += 1
        g = self._giver(c)
        lines = c.get("lines", {})
        if not ok or used > float(c["time"]):
            text = self._fmt(c, lines.get("fail", "没关系，下次再来！"))
            if g:
                g.memory.add(w.t, f"{a.name}帮我「{c['title']}」，差一点点就成功了", 4, "event", [a.id])
            self._llm_line(cid, "fail", text)
            return {"ok": True, "grade": "F", "text": text, "giver_name": g.name if g else "", "used": round(used, 1)}
        s, a_, b = (float(x) for x in c["grades"])
        grade = "S" if used <= s else "A" if used <= a_ else "B" if used <= b else "C"
        if grade in ("S", "A") and misses > 3:
            grade = "A" if grade == "S" else "B"
        text = self._fmt(c, lines.get(grade, lines.get("A", "谢谢你！")))
        rw = dict(c.get("reward", {}))
        mult = {"S": 1.5, "A": 1.2, "B": 1.0, "C": 0.7}[grade]
        first = cid not in self.d["done"]
        out = {"ok": True, "grade": grade, "text": text, "used": round(used, 1), "giver_name": g.name if g else "", "first": first}
        # 奖励：经验 / 好感 / 情绪 / 图鉴（无金钱）
        pg = self.sim.systems.get("progress")
        if pg and rw.get("xp"):
            pg.add_xp(int(rw["xp"] * mult * (1.0 if first else 0.4)), f"挑战：{c['title']}")
            out["xp"] = int(rw["xp"] * mult * (1.0 if first else 0.4))
        if g:
            rl = g.r(a.id)
            d_aff = float(rw.get("affinity", 5)) * mult * (1.0 if first else 0.3)
            rl.affinity = clamp(rl.affinity + d_aff, -100, 100)
            rl.trust = clamp(rl.trust + (4 if grade in ("S", "A") else 2), 0, 100)
            out["affinity"] = round(d_aff, 1)
            g.memory.add(w.t, f"{a.name}帮我完成了「{c['title']}」，只用了 {used:.0f} 秒（{grade} 级）", 7 if grade == "S" else 6, "event", [a.id])
            # 口碑：委托人把战绩传给一位熟人（v12 传话）
            words = getattr(self.sim, "words", None)
            if words is not None and grade in ("S", "A"):
                fr = words._friends(g, 1)
                if fr:
                    words._relay(g, fr[0], a, f"「{c['title']}」只用了 {used:.0f} 秒")
        life = self.sim.systems.get("life")
        if life and rw.get("moodlet"):
            life.add(a, str(rw["moodlet"]), c["title"])
        if rw.get("collect") and life:
            col = life.d.setdefault("collect", {}).setdefault("adventure", [])
            if rw["collect"] not in col:
                col.append(rw["collect"])
        best = self.d["records"].get(cid)
        if best is None or used < float(best.get("time", 1e9)):
            self.d["records"][cid] = {"time": round(used, 1), "grade": grade, "day": w.day() + 1}
            out["record"] = True
        self.d["done"][cid] = self.d["done"].get(cid, 0) + 1
        # 解锁
        new = [ab for ab in c.get("unlock", []) if ab not in self.d["abilities"]]
        if len(self.d["done"]) >= 3 and "double_jump" not in self.d["abilities"] and "double_jump" not in new:
            new.append("double_jump")
        self.d["abilities"].extend(new)
        out["unlocked"] = new
        out["abilities"] = self.d["abilities"]
        self.sim.track(f"adventure:{c['type']}")
        if self.sim.player_sys:
            self.sim.player_sys.log(f"挑战「{c['title']}」{grade} 级（{used:.0f} 秒）")
        self._llm_line(cid, grade, text)
        return out

    # ------------------------------------------------------------ 大模型改写台词 ----
    def _llm_line(self, cid: str, kind: str, base: str) -> None:
        c = self.defs.get(cid)
        g = self._giver(c) if c else None
        sim = self.sim
        if g is None or not sim.director.enabled() or not sim.llm.player_available():
            return
        a = self.player

        async def run():
            sys, user = sim.prompts.render(
                "life_writer", task=f"用{g.name}的口吻改写这句台词，保持意思不变，更贴合人设与你们的关系，不超过 50 字：{base}",
                persona=sim.persona(g), relation=sim.rel_desc(g, a) if a else "",
                memories="\n".join(f"- {m.text}" for m in g.memory.about(a.id, 4)) if a else "- 无", player=a.name if a else "",
                format='{"text": "改写后的台词"}')
            d = await sim.llm.chat_json(sys, user, "small", 200, 0.8, priority=True, validate=lambda x: isinstance(x.get("text"), str))
            if d and d["text"].strip():
                self.world.bus.send({"type": "adv_line", "id": cid, "giver": g.id, "name": g.name, "text": d["text"][:80], "kind": kind})

        sim._spawn(run())

    # ------------------------------------------------------------ 协议 ----
    def command(self, client, msg):
        t = msg.get("type")
        if t == "adv_list":
            return {"ok": True, "list": self.available(), "abilities": self.d["abilities"], "records": self.d["records"]}
        if t == "adv_accept":
            return self.accept(str(msg.get("id", "")))
        if t == "adv_finish":
            return self.finish(str(msg.get("id", "")), msg.get("time", 0), bool(msg.get("ok", False)), int(msg.get("misses", 0) or 0))
        if t == "adv_abilities":
            return {"ok": True, "abilities": self.d["abilities"]}
        return None

    def view(self, name, args):
        if name == "list":
            return {"list": self.available(), "abilities": self.d["abilities"], "records": self.d["records"]}
        if name == "abilities":
            return {"abilities": self.d["abilities"]}
        return None
