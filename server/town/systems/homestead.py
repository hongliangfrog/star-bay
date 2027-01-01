"""v82 家与家具系统（R1 人生经营 · 设计 §5.4）。

主人公在家居馆买家具 → 放进自己家的槽位 → 提升家的舒适度。
- `home_shop_list`：家具商品列表（id / name / price / comfort / slot / model）。
- `home_buy`：走 economy.purchase（商家在，钱进商家）或 economy.transfer(ext)（商家是普通建筑、非 business）扣钱 → 加入 owned。
- `home_place` / `home_remove`：在自己家里摆放 / 收起家具（槽位上限按住宅类型，§5.4）。
- `rent_home`：空置公寓设为主人公的家（周租由 economy.daily 收取）。
- `view("home")`：返回 {slots, comfort, owned}，客户端进家时按 interior/home_slots.gd 摆放。
- 舒适度增益：on_hour 里玩家在家且睡觉时，按 comfort 额外回体力 / 心情。
数据来自 content/goods/furniture_v82.yaml。存档放 self.d（JSON 落盘，槽位键统一用 str）。
"""
from __future__ import annotations

import logging

import yaml

from ..core.system import System

log = logging.getLogger("town.homestead")

# v82：住宅类型 → 槽位上限（与客户端 interior/home_slots.gd 对应，§5.4）
SLOT_LIMIT = {"apartment": 5, "house": 8, "villa": 8}


class HomesteadSystem(System):
    id, order, version = "homestead", 62, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        p = sim.content.dir / "goods" / "furniture_v82.yaml"
        cfg: dict = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        self.furniture: list = list(cfg.get("furniture", []))
        self.index: dict = {str(f["id"]): f for f in self.furniture if f.get("id")}
        # v82：homes = {bid: {"slots": {slot_index(str): furniture_id}}}；owned = 已购买家具 id 列表
        self.d: dict = {"homes": {}, "owned": []}
        sim.home_sys = self

    # ------------------------------------------------------------ 生命周期 ----
    def save(self) -> dict:
        return self.d

    def load(self, data: dict, version: int) -> None:
        self.d.update(data or {})
        # v82：兼容旧存档 / 缺字段
        self.d.setdefault("homes", {})
        self.d.setdefault("owned", [])

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 槽位助手 ----
    def _slots(self, bid: str) -> dict:
        """返回该家的槽位字典（{slot_index(str): furniture_id}），不存在则创建。"""
        return self.d["homes"].setdefault(str(bid), {}).setdefault("slots", {})

    def _comfort(self, bid: str) -> float:
        """家中已摆放家具的舒适度之和。"""
        total = 0.0
        for fid in self._slots(bid).values():
            f = self.index.get(str(fid))
            if f:
                total += float(f.get("comfort", 0))
        return round(total, 1)

    # ------------------------------------------------------------ 协议 ----
    def command(self, client, msg: dict):
        t = msg.get("type")
        if t == "home_shop_list":
            return self._shop_list()
        if t == "home_buy":
            return self._buy(msg.get("item"), msg.get("target"))
        if t == "home_place":
            return self._place(msg.get("slot"), msg.get("item"))
        if t == "home_remove":
            return self._remove(msg.get("slot"))
        if t == "rent_home":
            return self._rent(msg.get("target"))
        return None

    def _shop_list(self):
        out = []
        for f in self.furniture:
            if not f.get("id"):
                continue
            out.append({"id": str(f["id"]), "name": str(f.get("name", "")), "price": float(f.get("price", 0)),
                        "comfort": float(f.get("comfort", 0)), "slot": str(f.get("slot", "")),
                        "model": str(f.get("model", "")), "owned": str(f["id"]) in [str(x) for x in self.d.get("owned", [])]})
        return {"ok": True, "furniture": out}

    def _buy(self, item, target):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        f = self.index.get(str(item)) if item else None
        if not f:
            return {"ok": False, "error": "没有这件家具"}
        price = float(f.get("price", 0))
        if a.money + a.deposit < price:
            return {"ok": False, "error": f"钱不够，{f.get('name', '')}要 {price:.0f} 镇币"}
        eco = self.sim.economy
        label = f"买家具·{f.get('name', '')}"
        # v82：解析店铺 bid（优先消息 target，其次玩家所在建筑）；
        #      若它是 open business → purchase（商家收钱）；否则（家居馆是普通建筑、非 business）→ transfer 到 ext。
        store = str(target) if target else (str(a.place) if a.place else "")
        biz = self.world.businesses.get(store) if store else None
        if biz is not None and biz.status == "open":
            ok = eco.purchase(a, store, price, label)
        else:
            if a.money < price:
                eco.withdraw(a, price - a.money + 20)      # v82：与 purchase 一致，先取存款补足现金
            ok = eco.transfer(f"agent:{a.id}", "ext", price, label)
        if not ok:
            return {"ok": False, "error": "买不了（钱不够或店里没货）"}
        self.d["owned"].append(str(item))
        return {"ok": True, "text": f"买下了「{f.get('name', '')}」，花 {price:.0f} 镇币，去家里摆放吧。",
                "item": str(item), "owned": list(self.d["owned"])}

    def _place(self, slot, item):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        home = str(a.home) if a.home else ""
        hb = self.world.buildings.get(home) if home else None
        if hb is None:
            return {"ok": False, "error": "你得先有个家"}
        f = self.index.get(str(item)) if item else None
        if not f:
            return {"ok": False, "error": "没有这件家具"}
        if str(item) not in [str(x) for x in self.d.get("owned", [])]:
            return {"ok": False, "error": "你还没买这件家具"}
        try:
            idx = int(slot)
        except (TypeError, ValueError):
            return {"ok": False, "error": "槽位不对"}
        if idx < 0 or idx >= SLOT_LIMIT.get(hb.kind, 5):
            return {"ok": False, "error": f"家里没有第 {idx} 个位置"}
        key = str(idx)                                          # v82：JSON 落盘，槽位键统一 str
        slots = self._slots(home)
        if key in slots:
            return {"ok": False, "error": "这个位置已经放了东西"}
        slots[key] = str(item)
        return {"ok": True, "text": f"把「{f.get('name', '')}」放好了，家更舒服了。",
                "comfort": self._comfort(home)}

    def _remove(self, slot):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        home = str(a.home) if a.home else ""
        if not home:
            return {"ok": False, "error": "你得先有个家"}
        try:
            key = str(int(slot))
        except (TypeError, ValueError):
            return {"ok": False, "error": "槽位不对"}
        slots = self._slots(home)
        if key not in slots:
            return {"ok": False, "error": "这个位置是空的"}
        del slots[key]                                          # v82：收起，家具仍在 owned
        return {"ok": True, "text": "收起来了。", "comfort": self._comfort(home)}

    def _rent(self, target):
        a = self.player
        if a is None:
            return {"ok": False, "error": "找不到主人公"}
        b = self.world.buildings.get(str(target)) if target else None
        if b is None or b.kind != "apartment":
            return {"ok": False, "error": "只能租空置的公寓"}
        if any(o.home == b.id for o in self.world.living() if o.id != a.id):
            return {"ok": False, "error": "这间已经有人住了"}
        a.home = b.id                                           # v82：换房；周租 = b.rent，由 economy.daily 每周一收
        return {"ok": True, "text": f"租下了「{b.name}」，周租 {b.rent:.0f} 镇币。", "home": b.id, "rent": round(b.rent, 1)}

    # ------------------------------------------------------------ 视图 ----
    def view(self, name: str, args: dict):
        if name != "home":
            return None
        a = self.player
        home = str(args.get("target")) if args and args.get("target") else (str(a.home) if a and a.home else "")
        hb = self.world.buildings.get(home) if home else None
        slots = []
        raw = self.d.get("homes", {}).get(home, {}).get("slots", {}) if home else {}   # v82：只读，不创建
        for key, fid in raw.items():
            f = self.index.get(str(fid))
            if not f:
                continue
            slots.append({"index": int(key), "item": str(fid), "name": str(f.get("name", "")),
                          "model": str(f.get("model", "")), "comfort": float(f.get("comfort", 0))})
        return {"home": home, "kind": (hb.kind if hb else ""), "slots": slots,
                "comfort": self._comfort(home) if home else 0.0, "owned": list(self.d.get("owned", []))}

    # ------------------------------------------------------------ 舒适度 ----
    def on_hour(self) -> None:
        a = self.player
        if a is None or not a.home:
            return
        # v82：在家且睡觉时，按舒适度额外回体力 / 心情
        if str(a.place) == str(a.home) and (a.action or {}).get("type") == "sleep":
            comfort = self._comfort(str(a.home))
            if comfort > 0:
                a.adjust_need("energy", comfort * 0.05)
                a.adjust_need("fun", comfort * 0.03)
