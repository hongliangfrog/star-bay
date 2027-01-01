"""物品与工具（v4）：背包、快捷栏、手持物品、工具使用（钓鱼 / 拍照 / 球类 / 写生 / 维修 / 雨伞）、出售、交通卡。

背包存在 agent.ext["inventory"]（与原 goods 背包共用，数量表）；工具耐久在 agent.ext["durability"]。
快捷栏：agent.ext["hotbar"] = [item_id, ...]（6 格）；手持：agent.ext["held"]。
"""
from __future__ import annotations

import math

from ..agents.agent import NEEDS
from ..core.system import System
from ..engine import clock
from ..engine.util import clamp, dist

HOTBAR = 6
FISH = [("鲫鱼", 0.35, 1), ("鲤鱼", 0.25, 1), ("草鱼", 0.18, 1), ("鲈鱼", 0.12, 2), ("银鳞星湾鱼", 0.04, 4), ("旧靴子", 0.06, 0)]


class InventorySystem(System):
    id, order, version = "inventory", 96, 1
    requires = ("player",)

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def setup(self):
        pass

    def on_load(self):
        pass

    # ------------------------------------------------------------ 背包 ----
    def inv(self, a) -> dict:
        inv = a.ext.setdefault("inventory", {})
        if not a.ext.get("_starter"):
            a.ext["_starter"] = True
            for iid, it in self.sim.content.items.items():
                if it.get("starter"):
                    inv[iid] = max(1, inv.get(iid, 0))
                    if it.get("balance"):
                        a.ext["card_balance"] = float(it["balance"])
            a.ext["hotbar"] = ["phone", "transit_card"] + [None] * (HOTBAR - 2)
        return inv

    def add(self, a, iid: str, qty: int = 1) -> None:
        inv = self.inv(a)
        inv[iid] = inv.get(iid, 0) + qty
        it = self.sim.content.items.get(iid, {})
        if it.get("durability"):
            a.ext.setdefault("durability", {}).setdefault(iid, float(it["durability"]))
        hb = a.ext.setdefault("hotbar", [None] * HOTBAR)
        if it.get("kind") == "tool" and iid not in hb and None in hb:
            hb[hb.index(None)] = iid
        a.touch()

    def remove(self, a, iid: str, qty: int = 1) -> bool:
        inv = self.inv(a)
        if inv.get(iid, 0) < qty:
            return False
        inv[iid] -= qty
        if inv[iid] <= 0:
            inv.pop(iid, None)
            hb = a.ext.get("hotbar", [])
            for i, x in enumerate(hb):
                if x == iid:
                    hb[i] = None
            if a.ext.get("held") == iid:
                a.ext["held"] = None
        a.touch()
        return True

    def card_add(self, a, amount: float) -> None:
        self.inv(a)
        a.ext["card_balance"] = round(float(a.ext.get("card_balance", 0)) + amount, 1)

    def card_pay(self, a, amount: float, to: str, memo: str) -> bool:
        """交通卡扣费：卡内余额是玩家预付给镇政府的钱，扣费不再发生转账；余额不足时直接用现金。"""
        bal = float(a.ext.get("card_balance", 0))
        if bal >= amount:
            a.ext["card_balance"] = round(bal - amount, 1)
            return True
        return self.sim.economy.transfer(f"agent:{a.id}", to, amount, memo)

    def view_data(self, a) -> dict:
        c = self.sim.content
        inv = self.inv(a)
        items = []
        for iid, n in inv.items():
            if n <= 0:
                continue
            it = c.items.get(iid) or c.goods.get(iid) or {"name": iid, "icon": "📦"}
            items.append({"id": iid, "name": it.get("name", iid), "icon": it.get("icon", "📦"), "qty": n,
                          "kind": it.get("kind", "goods" if iid in c.goods else "consumable"), "desc": it.get("desc", ""),
                          "usable": bool(it.get("use")) or bool((c.goods.get(iid) or {}).get("use")),
                          "durability": round(a.ext.get("durability", {}).get(iid, 0)) if it.get("durability") else None,
                          "max_durability": it.get("durability"), "sell": it.get("sell", 0), "hold": it.get("hold")})
        return {"items": items, "hotbar": a.ext.get("hotbar", [None] * HOTBAR), "held": a.ext.get("held"),
                "card_balance": round(float(a.ext.get("card_balance", 0)), 1), "money": round(a.money, 1)}

    # ------------------------------------------------------------ 使用 ----
    def _where_ok(self, a, where: str) -> tuple[bool, str]:
        w = self.world
        x, z = a.pos
        if where in ("any", "", None):
            return True, ""
        place = w.buildings.get(a.place) if a.place else None
        if where == "water":
            # 河（z≈222±30）或公园里的湖 / 西郊湖
            near_river = abs(z - 222.0) < 34.0
            near_lake = math.hypot(x + 250.0, z - 60.0) < 70.0
            if near_river or near_lake or (place and place.kind in ("park",)):
                return True, ""
            return False, "这里没有水，去河边或湖边试试"
        if where == "court":
            if place and place.kind in ("sports_court", "park", "school", "pocket_park", "plaza"):
                return True, ""
            return False, "去球场、公园或学校操场玩吧"
        if where in ("outdoor", "park"):
            if place is None or not place.indoor or place.kind in ("park", "plaza", "pocket_park"):
                return True, ""
            return False, "到户外去吧"
        return True, ""

    def use(self, msg: dict) -> dict:
        a = self.player
        if a is None:
            return {"ok": False, "error": "还没有角色"}
        iid = str(msg.get("item", ""))
        c = self.sim.content
        inv = self.inv(a)
        if inv.get(iid, 0) <= 0:
            return {"ok": False, "error": "背包里没有"}
        it = c.items.get(iid)
        if it is None:
            # 旧的 goods（零食、药……）交给 player 系统
            return self.sim.player_sys.use_item(msg)
        if iid == "phone":
            return {"ok": True, "open_panel": "phone"}
        use = it.get("use")
        if not use:
            if it.get("pantry"):
                a.pantry = min(10, a.pantry + int(it["pantry"]))
                self.remove(a, iid)
                return {"ok": True, "text": f"把{it['name']}放进了家里的冰箱。"}
            return {"ok": False, "error": f"{it['name']}不能直接使用"}
        ok, why = self._where_ok(a, use.get("where", "any"))
        if not ok:
            return {"ok": False, "error": why}
        w = self.world
        if use.get("toggle"):
            on = a.ext.get("held") != iid
            a.ext["held"] = iid if on else None
            a.touch()
            return {"ok": True, "text": f"{'撑开' if on else '收起'}了{it['name']}", "held": a.ext["held"], "hold": it.get("hold") if on else None}
        # 耐久
        if it.get("durability"):
            dur = a.ext.setdefault("durability", {})
            dur[iid] = dur.get(iid, float(it["durability"])) - 1
            if dur[iid] <= 0:
                self.remove(a, iid)
                dur.pop(iid, None)
        mins = float(use.get("minutes", 10))
        for k, v in (use.get("effects") or {}).items():
            if k in NEEDS:
                a.adjust_need(k, float(v))
            elif k == "health":
                a.health = clamp(a.health + float(v), 0, 100)
        for k, v in (use.get("skill") or {}).items():
            a.skills[k] = round(clamp(a.skills.get(k, 0.2) + float(v), 0, 1), 4)
        a.action = {"type": "use_item", "label": f"使用{it['name']}", "anim": use.get("anim", "idle"), "building": a.place,
                    "until": w.t + mins, "start": w.t, "item": iid}
        a.ext["held"] = iid
        a.touch()
        text = f"用{it['name']}玩了一会儿。"
        extra: dict = {}
        if use.get("fish"):
            text, extra = self._fish(a)
        elif use.get("photo"):
            text, extra = self._photo(a)
        elif use.get("artwork"):
            q = clamp(a.skills.get("art", 0.2) + w.rng.uniform(-0.1, 0.2), 0, 1)
            self.add(a, "artwork")
            text = f"完成了一幅{'佳作' if q > 0.6 else '写生'}，放进了背包。"
        elif use.get("gig"):
            pay = round(float(use["gig"]) * (0.6 + a.skills.get("craft", 0.2)), 0)
            # 维修零工：由镇政府社区服务预算支付（守恒）
            if self.sim.economy.transfer("gov", f"agent:{a.id}", pay, "维修零工"):
                text = f"帮邻居修好了东西，赚了 {pay:.0f} 镇币。"
            else:
                text = "帮邻居修好了东西，对方连声道谢。"
        if use.get("social"):
            near = [o for o in w.living() if not o.is_player and dist(o.pos, a.pos) < 20 and not o.convo][:3]
            for o in near:
                for x, y in ((a, o), (o, a)):
                    x.r(y.id).familiarity = clamp(x.r(y.id).familiarity + 3, 0, 100)
                    x.r(y.id).affinity = clamp(x.r(y.id).affinity + 2, -100, 100)
            if near:
                text += f" {'、'.join(o.name for o in near)}也加入了。"
        self.sim.player_sys.fast_forward(mins)
        self.sim.player_sys.log(text)
        self.sim.track(f"item:{iid}")
        if extra.get("catch") and "fish" in self.inv(a):
            self.sim.track("fish")
        if extra.get("landmark"):
            self.sim.track("photo_landmark")
        return {"ok": True, "text": text, "minutes": mins, "anim": use.get("anim"), "hold": it.get("hold"), **extra}

    def _fish(self, a) -> tuple[str, dict]:
        w = self.world
        luck = 0.25 + a.skills.get("fishing", 0.2) * 0.5 + (0.1 if w.weather.get("kind") in ("cloudy", "rain") else 0)
        a.skills["fishing"] = round(clamp(a.skills.get("fishing", 0.2) + 0.01, 0, 1), 4)
        if w.rng.random() > luck + 0.25:
            return "等了半天，鱼一直没咬钩……", {"catch": None}
        r = w.rng.random()
        acc = 0.0
        for name, p, n in FISH:
            acc += p
            if r <= acc:
                life = getattr(self.sim, "life", None)
                if life is not None:
                    life.collect("fish", name)
                if n:
                    self.add(a, "fish", n)
                    return f"钓到了一条{name}！（鲜鱼 ×{n}）", {"catch": name}
                return f"钓上来一只{name}，哭笑不得。", {"catch": name}
        return "鱼跑了。", {"catch": None}

    def _photo(self, a) -> tuple[str, dict]:
        w = self.world
        x, z = a.pos
        spots = [("钟楼", (-6, -76)), ("星湾大桥", (0, 222)), ("摩天轮", (150, 150)), ("城门", (0, -178)), ("灯塔", (260, 240))]
        near = next((n for n, p in spots if math.hypot(x - p[0], z - p[1]) < 70), None)
        album = a.ext.setdefault("album", [])
        subj = near or (w.buildings[a.place].name if a.place in w.buildings else "街景")
        album.append({"t": w.t, "time": clock.full_str(w.t), "subject": subj, "weather": w.weather.get("kind")})
        a.ext["album"] = album[-60:]
        self.add(a, "photo")
        life = getattr(self.sim, "life", None)
        if near and life is not None:
            life.collect("landmarks", near)
        if near and not any(p.get("subject") == near for p in album[:-1]):
            a.reputation = clamp(a.reputation + 1, 0, 100)
            self.sim.media.create_info(f"{a.name}拍了一张很美的{near}照片", a.id, [a.id], 0.4, True, seed_holders=[])
            return f"📸 拍到了{near}！新地标收集 +1", {"photo": subj, "landmark": near}
        return f"📸 拍了一张{subj}的照片。", {"photo": subj}

    def sell(self, msg: dict) -> dict:
        a = self.player
        iid = str(msg.get("item", ""))
        b = self.world.buildings.get(a.place) if a and a.place else None
        c = self.sim.content
        if a is None or b is None:
            return {"ok": False, "error": "要到店里才能卖"}
        if iid not in c.item_buyers.get(b.kind, []):
            return {"ok": False, "error": f"{b.name}不收这个"}
        it = c.items.get(iid, {})
        n = int(self.inv(a).get(iid, 0))
        if n <= 0:
            return {"ok": False, "error": "背包里没有"}
        price = float(it.get("sell", 0))
        if iid == "artwork":
            price *= 0.6 + a.skills.get("art", 0.2)
        total = round(price * n, 1)
        src = f"biz:{b.id}" if b.id in self.world.businesses else "gov"
        if not self.sim.economy.transfer(src, f"agent:{a.id}", total, f"收购{it.get('name', iid)}"):
            return {"ok": False, "error": "店里现在没钱收"}
        self.remove(a, iid, n)
        return {"ok": True, "text": f"卖掉了 {n} 件{it.get('name', iid)}，得到 {total:.0f} 镇币。"}

    # ------------------------------------------------------------ 协议 ----
    def view(self, name, args):
        a = self.player
        if name == "bag" and a is not None:
            return self.view_data(a)
        return None

    def command(self, client, msg):
        t = msg.get("type")
        a = self.player
        if t == "item_use":
            return self.use(msg)
        if t == "item_sell":
            return self.sell(msg)
        if t == "hotbar_set" and a is not None:
            try:
                i = int(msg.get("slot", 0))
            except (TypeError, ValueError):
                return {"ok": False}
            hb = a.ext.setdefault("hotbar", [None] * HOTBAR)
            iid = msg.get("item")
            if 0 <= i < HOTBAR:
                hb[i] = iid if iid in self.inv(a) else None
            return {"ok": True, **self.view_data(a)}
        if t == "enter_building" and a is not None:
            self.sim.track("enter", bid=str(msg.get("target", "")))
            return {"ok": True}
        if t == "item_hold" and a is not None:
            iid = msg.get("item")
            a.ext["held"] = iid if iid and iid in self.inv(a) else None
            a.touch()
            it = self.sim.content.items.get(str(iid), {})
            return {"ok": True, "held": a.ext["held"], "hold": it.get("hold")}
        return None
