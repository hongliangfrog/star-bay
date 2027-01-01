"""v82 零工系统（R1 人生经营 · 设计 §5.3）。

主人公在特定建筑可接零工（送外卖 / 摆摊 / 代驾 / 家教 / 发传单）。
`gig_list` 列出当前建筑可接的零工（按类型 / 时段 / 每日次数 / 体力过滤）；
`gig_do` 校验后走 `economy.transfer("ext", agent)` 发报酬、扣体力、快进时间。
数据来自 content/life/gigs.yaml。
"""
from __future__ import annotations

import logging

import yaml

from ..core.system import System
from ..engine import clock

log = logging.getLogger("town.gigs")


class GigSystem(System):
    id, order, version = "gigs", 61, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        p = sim.content.dir / "life" / "gigs.yaml"
        cfg: dict = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        self.gigs: list = list(cfg.get("gigs", []))
        self.index: dict = {str(g["id"]): g for g in self.gigs if g.get("id")}
        # 存档：day = 计数归属的游戏日；counts = {gig_id: 今日已做次数}
        self.d = {"day": -1, "counts": {}}
        sim.gig_sys = self

    # ------------------------------------------------------------ 生命周期 ----
    def save(self) -> dict:
        return self.d

    def load(self, data: dict, version: int) -> None:
        self.d.update(data or {})
        # v82：兼容旧存档 / 缺字段
        self.d.setdefault("day", -1)
        self.d.setdefault("counts", {})

    def on_day(self) -> None:
        self._ensure_day()

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 每日次数 ----
    def _ensure_day(self) -> None:
        day = int(self.world.day())
        if self.d.get("day") != day:
            self.d["day"] = day
            self.d["counts"] = {}

    def _today_count(self, gid: str) -> int:
        return int(self.d.get("counts", {}).get(gid, 0))

    # ------------------------------------------------------------ 时段判定 ----
    @staticmethod
    def _in_hours(g: dict, h: float) -> bool:
        hrs = g.get("hours")
        if not hrs:
            return True
        o, c = float(hrs[0]), float(hrs[1])
        hh = h + 24.0 if (c > 24 and h < o) else h      # 跨零点（止 > 24）
        return o <= hh < c

    # ------------------------------------------------------------ 协议 ----
    def command(self, client, msg: dict):
        t = msg.get("type")
        if t == "gig_list":
            return self._list(msg.get("target"))
        if t == "gig_do":
            return self._do(msg.get("target"), msg.get("gig"))
        return None

    def _list(self, target):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        self._ensure_day()
        b = self.world.buildings.get(str(target)) if target else None
        kind = b.kind if b else ""
        h = clock.hour(self.world.t)
        out = []
        for g in self.gigs:
            if not g.get("id"):
                continue
            if kind not in (g.get("at") or []):
                continue
            if not self._in_hours(g, h):
                continue
            if self._today_count(str(g["id"])) >= int(g.get("daily_max", 99)):
                continue
            if a.needs.get("energy", 0) < float(g.get("need_energy", 0)):
                continue
            pr = g.get("pay") or [0, 0]
            out.append({"id": str(g["id"]), "name": str(g.get("name", "")), "icon": str(g.get("icon", "")),
                        "minutes": int(g.get("minutes", 0)), "pay_min": float(pr[0]), "pay_max": float(pr[1]),
                        "need_energy": float(g.get("need_energy", 0)), "left": int(g.get("daily_max", 0)) - self._today_count(str(g["id"]))})
        return {"ok": True, "gigs": out, "building": (b.name if b else "")}

    def _do(self, target, gig_id):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        self._ensure_day()
        g = self.index.get(str(gig_id))
        if not g:
            return {"ok": False, "error": "没有这个零工"}
        b = self.world.buildings.get(str(target)) if target else None
        if b is None or b.kind not in (g.get("at") or []):
            return {"ok": False, "error": "这里没有这份零工"}
        h = clock.hour(self.world.t)
        if not self._in_hours(g, h):
            return {"ok": False, "error": "这个时段不开放"}
        if self._today_count(str(g["id"])) >= int(g.get("daily_max", 99)):
            return {"ok": False, "error": "今天已经做得够多了"}
        need_e = float(g.get("need_energy", 0))
        if a.needs.get("energy", 0) < need_e:
            return {"ok": False, "error": "体力不够，先歇会儿"}
        # 报酬：区间内随机，技能加成 (1 + skill*0.5)
        pr = g.get("pay") or [0, 0]
        pay = self.world.rng.uniform(float(pr[0]), float(pr[1]))
        skill = g.get("skill")
        if skill:
            sk = a.skills.get(str(skill), 0.2)
            pay *= (1.0 + sk * 0.5)
        pay = round(pay, 1)
        eco = self.sim.economy
        ok = eco.transfer("ext", f"agent:{a.id}", pay, f"零工·{g.get('name', '')}")
        a.adjust_need("energy", -need_e)
        ps = self.sim.player_sys
        if ps:
            ps.fast_forward(float(g.get("minutes", 0)))
        self.d["counts"][str(g["id"])] = self._today_count(str(g["id"])) + 1
        mins = int(g.get("minutes", 0))
        text = (f"{g.get('icon', '')} {g.get('name', '')}：{mins} 分钟，赚了 {pay:.0f} 镇币"
                if ok else f"{g.get('name', '')}：累了一场，钱没结到")
        return {"ok": bool(ok), "text": text, "pay": pay, "minutes": mins}
