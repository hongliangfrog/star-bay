"""v82 玩家开店系统（R1 人生经营 · 设计 §5.5）。

主人公选一块空地 → 出资创业（首付 30% + 贷款 70%）→ 交给 construction 建造 →
竣工后成为玩家名下 Business（设价 / 招岗）→ 每天从店铺现金超额部分分红 →
可升级（提升客流与调价上限）/ 调价。数据来自 content/life/ventures.yaml。

关键约束（易错点）：`construction._start_site` 内部已从业主扣 30% 首付，本系统**不再重复扣款**；
其余 70% 通过 `economy.lend` 贷款到账后立即 `economy.transfer` 投入建设（ext），保持货币守恒。
所有钱的增减只走 economy.transfer / lend。
"""
from __future__ import annotations

import logging

import yaml

from ..core.system import System
from ..llm.safety import SAFETY

log = logging.getLogger("town.venture")


class VentureSystem(System):
    id, order, version = "venture", 63, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        p = sim.content.dir / "life" / "ventures.yaml"
        cfg: dict = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        self.ventures: list = list(cfg.get("ventures", []))
        self.index: dict = {str(v["id"]): v for v in self.ventures if v.get("id")}
        self.upgrades: list = list(cfg.get("upgrades", []))
        self.up_by_level: dict = {int(u["level"]): u for u in self.upgrades if u.get("level")}
        # v82：ventures = {building_id: {venture, level, price_mult, price_cap, day0, activated}}
        self.d: dict = {"ventures": {}}
        sim.venture_sys = self

    # ------------------------------------------------------------ 生命周期 ----
    def save(self) -> dict:
        return self.d

    def load(self, data: dict, version: int) -> None:
        self.d.update(data or {})
        self.d.setdefault("ventures", {})

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 协议 ----
    def command(self, client, msg: dict):
        t = msg.get("type")
        if t == "venture_plots":
            return self._plots()
        if t == "venture_start":
            return self._start(msg.get("plot"), msg.get("venture"), msg.get("name"))
        if t == "venture_upgrade":
            return self._upgrade(msg.get("target"))
        if t == "venture_price":
            return self._price(msg.get("target"), msg.get("mult"))
        return None

    # ------------------------------------------------------------ 选址 ----
    def _plots(self):
        out = []
        for pid, pl in self.world.plots.items():
            if pl.get("used_by"):
                continue
            out.append({"id": str(pid), "x": float(pl.get("x", 0)), "z": float(pl.get("z", 0)),
                        "w": float(pl.get("w", 0)), "d": float(pl.get("d", 0))})
        catalog = [{"id": str(v["id"]), "name": str(v.get("name", "")), "kind": str(v.get("kind", "")),
                    "cost": float(v.get("cost", 0)), "days": int(v.get("days", 3))} for v in self.ventures if v.get("id")]
        return {"ok": True, "plots": out, "catalog": catalog}

    # ------------------------------------------------------------ 开店 ----
    def _start(self, plot_id, venture_id, name):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        w = self.world
        v = self.index.get(str(venture_id)) if venture_id else None
        if not v:
            return {"ok": False, "error": "没有这种店铺"}
        pl = w.plots.get(str(plot_id)) if plot_id else None
        if pl is None or pl.get("used_by"):
            return {"ok": False, "error": "这块地不能建"}
        # v82：店名 2~10 字，过安全过滤
        clean, suspicious = SAFETY.clean_input(str(name or ""))
        clean = clean.strip()
        if suspicious or len(clean) < 2 or len(clean) > 10:
            return {"ok": False, "error": "店名要 2~10 个字"}
        cost = float(v.get("cost", 0))
        down = round(cost * 0.3, 2)
        rest = round(cost - down, 2)
        if a.money + a.deposit < down:
            return {"ok": False, "error": f"首付不够，需要 {down:.0f} 镇币"}
        cs = self.sim.systems.get("construction")
        if cs is None:
            return {"ok": False, "error": "建造系统不可用"}
        total_jobs = sum(int(j.get("count", 1)) for j in (v.get("jobs") or []))
        # v82：_start_site 内部会扣 30% 首付（owner 为 None 时降级为外地开发商）——这里不重复扣款
        site = cs._start_site(str(v["kind"]), clean, str(plot_id), cost, int(v.get("days", 3)),
                              owner=a, jobs=total_jobs, why="主人公创业")
        if site is None or site.get("owner") != a.id:
            return {"ok": False, "error": "开不了（地块被占或资金不足）"}
        bid = str(site["building"])
        eco = self.sim.economy
        # v82：其余 70% 贷款承担；贷款到账后立即投入建设（转 ext），避免玩家凭空多得钱、保持货币守恒
        if rest > 0 and eco.lend(a, rest, "开店"):
            eco.transfer(f"agent:{a.id}", "ext", rest, "开店投资（贷款部分）")
        self.d["ventures"][bid] = {"venture": str(v["id"]), "level": 1, "price_mult": 1.0,
                                   "price_cap": 1.0, "day0": int(w.day()), "activated": False}
        return {"ok": True, "text": f"「{clean}」开工了，预计 {int(v.get('days', 3))} 天后开业。", "building": bid}

    # ------------------------------------------------------------ 竣工激活 ----
    def _activate(self, bid: str, b, info: dict) -> None:
        v = self.index.get(str(info.get("venture")))
        if not v:
            info["activated"] = True
            return
        biz = self.world.businesses.get(bid)
        if biz is None:
            # v82：construction 竣工的下一分钟 tick 才创建 Business；缺 biz 时不能跳过设价还标 activated，
            #   退回不标记，次日 on_day 重试（实测 bug：价目永远为空、无法调价）
            return
        prices = {str(k): float(p) for k, p in (v.get("prices") or {}).items()}
        biz.prices = dict(prices)                   # v82：覆盖 construction 建 Business 时的空价目
        biz.base_prices = dict(prices)              # v82：base 供调价还原
        if not info.get("jobs_done"):               # v82：延迟激活重试时岗位不重复加
            jsys = self.sim.jobs
            if jsys is not None:
                for jspec in (v.get("jobs") or []):
                    for _ in range(int(jspec.get("count", 1))):
                        jsys._add_job(bid, {"title": jspec.get("title", "店员"), "wage": jspec.get("wage", 120),
                                            "hours": jspec.get("hours", [9, 17])}, public=False)
            info["jobs_done"] = True
        info["activated"] = True

    # ------------------------------------------------------------ 每日：激活检测 + 分红 ----
    def on_day(self) -> None:
        w = self.world
        a = self.player
        eco = self.sim.economy
        for bid, info in list(self.d["ventures"].items()):
            b = w.buildings.get(bid)
            if b is None:
                continue
            if not info.get("activated"):
                if b.status == "open":
                    self._activate(bid, b, info)
                continue
            biz = w.businesses.get(bid)
            if biz is None or a is None:
                continue
            if biz.cash > 3000:                      # v82：现金超 3000 的部分 70% 分红给玩家
                amt = round((biz.cash - 3000) * 0.7, 2)
                if amt > 0 and eco.transfer(f"biz:{bid}", f"agent:{a.id}", amt, "店铺分红"):
                    w.bus.emit("venture_dividend", f"你的「{b.name}」分红 {amt:.0f} 镇币", [a.id], 3, bid)

    # ------------------------------------------------------------ 升级 ----
    def _upgrade(self, target):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        bid = str(target) if target else ""
        info = self.d["ventures"].get(bid)
        if info is None or not self._owned(bid, a):
            return {"ok": False, "error": "这不是你的店"}
        nxt = self.up_by_level.get(int(info.get("level", 1)) + 1)
        if not nxt:
            return {"ok": False, "error": "已经满级了"}
        cost = float(nxt.get("cost", 0))
        if a.money + a.deposit < cost:
            return {"ok": False, "error": f"升级要 {cost:.0f} 镇币，钱不够"}
        eco = self.sim.economy
        if a.money < cost:
            eco.withdraw(a, cost - a.money + 20)
        if not eco.transfer(f"agent:{a.id}", "ext", cost, f"升级·{nxt.get('label', '')}"):
            return {"ok": False, "error": "升级失败"}
        info["level"] = int(nxt["level"])
        info["price_cap"] = float(nxt.get("price_cap", info.get("price_cap", 1.0)))
        b = self.world.buildings.get(bid)
        if b is not None:
            b.ext["traffic"] = float(nxt.get("traffic", 1.0))   # v82：brain.plan_bonus 读此加权（§5.5-5，B10）
        return {"ok": True, "text": f"升级成「{nxt.get('label', '')}」，客流更旺了。", "level": info["level"]}

    # ------------------------------------------------------------ 调价 ----
    def _price(self, target, mult):
        bid = str(target) if target else ""
        info = self.d["ventures"].get(bid)
        a = self.player
        if info is None or a is None or not self._owned(bid, a):
            return {"ok": False, "error": "这不是你的店"}
        biz = self.world.businesses.get(bid)
        if biz is None:
            return {"ok": False, "error": "店还没开业"}
        try:
            m = float(mult)
        except (TypeError, ValueError):
            return {"ok": False, "error": "倍率不对"}
        cap = float(info.get("price_cap", 1.0))
        if m < 0.7 or m > cap:
            return {"ok": False, "error": f"定价倍率要在 0.7 ~ {cap:.2f} 之间"}
        for k, base in (biz.base_prices or {}).items():        # v82：以 base 为基准重算，避免叠乘
            biz.prices[str(k)] = round(float(base) * m, 1)
        info["price_mult"] = m
        return {"ok": True, "text": f"价格调到基准的 {m:.2f} 倍。", "mult": m}

    # ------------------------------------------------------------ 归属 / 视图 ----
    def _owned(self, bid: str, a) -> bool:
        b = self.world.buildings.get(bid)
        biz = self.world.businesses.get(bid)
        return (b is not None and b.owner == a.id) or (biz is not None and biz.owner == a.id)

    def view(self, name: str, args: dict):
        if name != "ventures":
            return None
        a = self.player
        if a is None:
            return {"ok": False, "shops": []}
        w = self.world
        shops = []
        for bid, info in self.d["ventures"].items():
            if not self._owned(bid, a):
                continue
            b = w.buildings.get(bid)
            biz = w.businesses.get(bid)
            staff = sum(1 for j in w.jobs.values() if j.building == bid and j.holder)
            shops.append({"bid": bid, "name": (b.name if b else ""), "kind": (b.kind if b else ""),
                          "level": int(info.get("level", 1)), "status": (b.status if b else ""),
                          "activated": bool(info.get("activated")), "today": round(float(biz.sales_today) if biz else 0.0, 1),
                          "week": round(float(biz.sales_week) if biz else 0.0, 1), "cash": round(float(biz.cash) if biz else 0.0, 1),
                          "staff": staff, "mult": float(info.get("price_mult", 1.0)), "cap": float(info.get("price_cap", 1.0))})
        return {"ok": True, "shops": shops}
