"""v82 玩家钱包账本（R1 人生经营）。

包装 `sim.economy.transfer`：任何涉及主人公的转账成功后，记一条流水（最近 50 笔），
并累计今日收入 / 支出。提供 `view("wallet")`：余额 / 存款 / 贷款 / 账本 / 今
日收支。不改 `economy.transfer` 的签名（设计 §5.2）。

注册在 content/world.yaml 的 systems 里（见 B11）。
"""
from __future__ import annotations

from ..core.system import System


class WalletSystem(System):
    id, order, version = "wallet", 60, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        # 存档数据：ledger 最近 50 笔流水；income/spend_today 当日累计；stat_day 记录累计归属的游戏日
        self.d = {"ledger": [], "income_today": 0.0, "spend_today": 0.0, "stat_day": -1}
        sim.wallet_sys = self

    # ------------------------------------------------------------ 生命周期 ----
    def setup(self) -> None:
        self._hook()

    def on_load(self) -> None:
        self._hook()

    def save(self) -> dict:
        return self.d

    def load(self, data: dict, version: int) -> None:
        self.d.update(data or {})
        # v82：兼容旧存档 / 缺字段，用 setdefault 补默认值
        self.d.setdefault("ledger", [])
        self.d.setdefault("income_today", 0.0)
        self.d.setdefault("spend_today", 0.0)
        self.d.setdefault("stat_day", -1)

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 包装转账 ----
    def _hook(self) -> None:
        """包装 economy.transfer：成功且涉及主人公时记账（用 _v82_wrapped 防重复包装）。"""
        eco = self.sim.economy
        if getattr(eco, "_v82_wrapped", False):
            return
        orig = eco.transfer

        def wrapped(src, dst, amount, memo="", allow_negative=False):
            ok = orig(src, dst, amount, memo, allow_negative)
            if ok:
                self._record(src, dst, amount, memo)
            return ok

        eco.transfer = wrapped
        eco._v82_wrapped = True

    def _pid(self) -> str:
        a = self.player
        return f"agent:{a.id}" if a else ""

    def _record(self, src, dst, amount, memo) -> None:
        """只记录主人公相关的流水；delta 以主人公视角记正负（进账为正）。"""
        pid = self._pid()
        if not pid:
            return
        amt = round(float(amount), 2)
        if src == pid:
            delta = -amt
        elif dst == pid:
            delta = amt
        else:
            return
        a = self.player
        balance = round(float(a.money), 2) if a else 0.0
        led = self.d["ledger"]
        led.append({"t": round(float(self.world.t), 2), "delta": delta,
                    "memo": str(memo or ""), "balance": balance})
        if len(led) > 50:
            del led[0:len(led) - 50]
        # 今日收支累计：按游戏日切换时清零（避免 on_day 未触发时的漂移）
        day = int(self.world.day())
        if self.d.get("stat_day") != day:
            self.d["stat_day"] = day
            self.d["income_today"] = 0.0
            self.d["spend_today"] = 0.0
        if delta >= 0:
            self.d["income_today"] = round(float(self.d.get("income_today", 0.0)) + delta, 2)
        else:
            self.d["spend_today"] = round(float(self.d.get("spend_today", 0.0)) - delta, 2)

    # ------------------------------------------------------------ 日切 ----
    def on_day(self) -> None:
        self.d["income_today"] = 0.0
        self.d["spend_today"] = 0.0
        self.d["stat_day"] = int(self.world.day())

    # ------------------------------------------------------------ 视图 ----
    def view(self, name: str, args: dict):
        if name != "wallet":
            return None
        a = self.player
        if a is None:
            return {"money": 0.0, "deposit": 0.0, "loan": 0.0, "ledger": [],
                    "income_today": 0.0, "spend_today": 0.0}
        return {
            "money": round(float(a.money), 2),
            "deposit": round(float(a.deposit), 2),
            "loan": round(float(a.loan), 2),
            "ledger": list(self.d.get("ledger", [])),
            "income_today": round(float(self.d.get("income_today", 0.0)), 2),
            "spend_today": round(float(self.d.get("spend_today", 0.0)), 2),
        }
