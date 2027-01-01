"""微型虚拟社会沙盘（v21）：星湾交易所 · 冲突与反叛 · 突发事件实验 · 观众经济 · 数据导出。

设计原则
- 经济守恒：股票成交 = 居民之间（或与外部做市商 ext）的 economy.transfer；股份是独立账本，不是货币。
- 行为来自人格：交易风格由 Big5 推出（C 价值派 / O 动量派 / N 恐慌派 / E 从众派），情绪沿社交网络传染。
- 观众点数独立于镇币：打赏 / 投票 / 付费冲击不会向小镇经济注入一分钱。
- 每次冲击都是一次实验：前测 → 24 小时后测 → 差值 + 结论 + "谁先行动"的人格画像。

协议（客户端 → 服务器）
  sb_state                          → overview 视图
  sb_join {name, receipt?}          → 观众入场（演示点数；receipt 预留给真实支付校验）
  sb_tip {viewer, agent, points}    → 打赏居民（涨粉 / 心情 / 记忆，不给镇币）
  sb_vote {viewer, option, points}  → 剧情投票（每 6 小时结算一次）
  sb_shock {kind, target?, viewer?, token?} → 注入冲击（观众花点数；带上帝口令免费）
  sb_trade {side, sym, qty}         → 主人公与做市商交易
  sb_export {write?}                → 匿名化数据包（可写入 data/exports/）
推送：sb_news {text, kind}
"""
from __future__ import annotations

import hashlib
import json
import logging
import random
from pathlib import Path

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.sandbox")

SHARES = 1000
N_LISTED = 12
LIMIT = 0.20                 # 涨跌停（相对当日开盘）
TRADE_HOURS = (8, 20)
VOTE_EVERY_H = 6
EXP_HOURS = 24
VIEWER_START_PTS = 500
DISCLAIMER = "本数据由星湾多智能体模拟生成，均为合成数据，不含任何真实个人信息，不构成投资建议。"

SHOCKS = {
    "rumor_good": {"label": "利好谣言", "cost": 80, "needs_target": True},
    "rumor_bad": {"label": "利空谣言", "cost": 80, "needs_target": True},
    "panic": {"label": "全城恐慌", "cost": 150, "needs_target": False},
    "mania": {"label": "投机狂热", "cost": 150, "needs_target": False},
    "stimulus": {"label": "财政刺激（每人发补贴）", "cost": 200, "needs_target": False},
    "rate_hike": {"label": "央行加息", "cost": 120, "needs_target": False},
    "blackout": {"label": "片区停电", "cost": 120, "needs_target": False},
}


def gini(xs: list) -> float:
    xs = sorted(max(0.0, float(x)) for x in xs)
    n = len(xs)
    s = sum(xs)
    if n < 2 or s <= 0:
        return 0.0
    cum = sum((i + 1) * x for i, x in enumerate(xs))
    return round((2 * cum) / (n * s) - (n + 1) / n, 4)


class SandboxSystem(System):
    id, order, version = "sandbox", 95, 1

    def __init__(self, sim):
        super().__init__(sim)
        self.rng = random.Random((getattr(sim.cfg, "seed", None) or 0) + 2121)
        self.d: dict = self._blank()
        sim.sandbox = self

    @staticmethod
    def _blank() -> dict:
        return {"stocks": {}, "shares": {}, "heat": {}, "mood_bias": 0.0, "base_cap": 0.0, "peak": 0.0,
                "series": [], "trades": [], "flow": {}, "pv": {}, "pnl": {},
                "move": None, "moves_log": [], "move_cd": 0.0,
                "exps": [], "vote": None, "vote_log": [], "aud": {}, "aud_seq": 0, "tips": {}, "vol_hour": 0.0}

    # ------------------------------------------------------------ 存档 ----
    def save(self):
        return self.d

    def load(self, data, version):
        base = self._blank()
        base.update(data or {})
        self.d = base

    def setup(self):
        self._list()

    # ------------------------------------------------------------ 工具 ----
    @property
    def eco(self):
        return self.sim.economy

    def wallet(self, aid: str) -> str:
        seed = getattr(self.sim.cfg, "seed", None) or 0
        return "0x" + hashlib.sha256(f"starbay:{seed}:{aid}".encode()).hexdigest()[:40]

    def anon(self, aid: str) -> str:
        return "u_" + hashlib.sha256(f"anon:{aid}".encode()).hexdigest()[:10]

    def _news(self, text: str, kind: str = "info", imp: int = 5, actors=()) -> None:
        w = self.world
        w.bus.send({"type": "sb_news", "text": text, "kind": kind})
        w.bus.emit("sandbox", text, list(actors), imp)

    def traders(self) -> list:
        return [a for a in self.world.living() if not a.is_player and a.stage == "adult"]

    def style(self, a) -> str:
        tr = {"value": a.p("C"), "momentum": a.p("O"), "panic": a.p("N"), "herd": a.p("E")}
        return max(tr, key=tr.get)

    def holding(self, sym: str, holder: str) -> int:
        return int(self.d["shares"].get(sym, {}).get(holder, 0))

    def _move_shares(self, sym: str, src: str, dst: str, q: int) -> None:
        book = self.d["shares"].setdefault(sym, {})
        book[src] = int(book.get(src, 0)) - q
        if book[src] <= 0:
            book.pop(src, None)
        book[dst] = int(book.get(dst, 0)) + q

    def _acc(self, holder: str) -> str:
        return "ext" if holder == "mm" else f"agent:{holder}"

    def fundamental(self, bid: str) -> float:
        b = self.world.businesses.get(bid)
        if b is None:
            return 1.0
        return round(max(1.0, (float(b.sales_week) * 4.0 + max(0.0, float(b.cash)) * 0.25) / SHARES), 2)

    def index(self) -> float:
        cap = sum(float(s["price"]) * SHARES for s in self.d["stocks"].values())
        if self.d["base_cap"] <= 0:
            return 1000.0
        return round(cap / self.d["base_cap"] * 1000.0, 1)

    def holdings_value(self, aid: str) -> float:
        return sum(self.holding(sym, aid) * float(s["price"]) for sym, s in self.d["stocks"].items())

    # ------------------------------------------------------------ 上市 / 退市 ----
    def _list(self) -> None:
        w = self.world
        st = self.d["stocks"]
        # 退市：停业 / 破产
        for sym in list(st):
            b = w.businesses.get(st[sym]["bid"])
            if b is None or b.status != "open":
                for holder, q in (self.d["shares"].get(sym) or {}).items():
                    a = w.agents.get(holder)
                    if a and q > 0:
                        a.memory.add(w.t, f"我持有的{st[sym]['name']}退市了，{q} 股化为乌有", 7, "event")
                        a.emotion["valence"] = clamp(a.emotion.get("valence", 0) - 0.3, -1, 1)
                self._news(f"📉 {st[sym]['name']}退市", "bad", 6)
                # 退市不让指数断崖：按当前指数水平从基期市值里扣掉
                if self.d["base_cap"] > 0:
                    ratio = self.index() / 1000.0
                    self.d["base_cap"] = max(1.0, self.d["base_cap"] - float(st[sym]["price"]) * SHARES / max(0.01, ratio))
                st.pop(sym)
                self.d["shares"].pop(sym, None)
        cands = [b for b in w.businesses.values() if b.status == "open" and b.id not in {s["bid"] for s in st.values()}]
        cands.sort(key=lambda b: -(float(b.sales_week) + max(0.0, float(b.cash)) * 0.1))
        for b in cands[: max(0, N_LISTED - len(st))]:
            sym = b.id.upper()[:6]
            while sym in st:
                sym += "X"
            px = self.fundamental(b.id)
            st[sym] = {"bid": b.id, "name": b.name, "price": px, "open": px, "prev": px, "hist": [px]}
            owner_q = 300 if b.owner in w.agents else 0
            self.d["shares"][sym] = {"mm": SHARES - owner_q}
            if owner_q:
                self.d["shares"][sym][b.owner] = owner_q
            if self.d["base_cap"] > 0:
                # 新上市不改变指数水平：基期市值按当前"指数 / 1000"折算后加入
                cur_cap = sum(float(x["price"]) * SHARES for k, x in st.items() if k != sym)
                ratio = cur_cap / self.d["base_cap"] if cur_cap > 0 else 1.0
                self.d["base_cap"] += px * SHARES / max(0.01, ratio)
        if self.d["base_cap"] <= 0 and st:
            self.d["base_cap"] = sum(float(s["price"]) * SHARES for s in st.values())

    # ------------------------------------------------------------ 每小时 ----
    def on_hour(self) -> None:
        w = self.world
        if not self.d["stocks"]:
            self._list()
        h = clock.hour(w.t)
        self.d["vol_hour"] = 0.0
        if TRADE_HOURS[0] <= h < TRADE_HOURS[1] and self.d["stocks"]:
            self._contagion()
            self._auction()
        # 热度 / 情绪偏置衰减
        for k in list(self.d["heat"]):
            self.d["heat"][k] = round(self.d["heat"][k] * 0.85, 4)
            if abs(self.d["heat"][k]) < 0.005:
                self.d["heat"].pop(k)
        self.d["mood_bias"] = round(self.d["mood_bias"] * 0.85, 4)
        self._metrics()
        self._movement()
        self._experiments()
        self._vote_tick()

    # ------------------------------------------------------------ 情绪传染 ----
    def _contagion(self) -> None:
        """从众：外向的人向熟人的情绪靠拢（每小时一小步）。"""
        w = self.world
        for a in self.traders():
            fr = [w.agents[o] for o, rl in a.rel.items() if o in w.agents and w.agents[o].alive and rl.familiarity > 20][:6]
            if not fr:
                continue
            avg = sum(f.emotion.get("valence", 0) for f in fr) / len(fr)
            k = 0.04 * a.p("E")
            a.emotion["valence"] = round(clamp(a.emotion.get("valence", 0) + (avg - a.emotion.get("valence", 0)) * k, -1, 1), 4)

    # ------------------------------------------------------------ 下单 + 撮合 ----
    def _signal(self, a, sym: str, s: dict) -> float:
        px = float(s["price"])
        fund = self.fundamental(s["bid"])
        val = (fund - px) / px
        mom = (px - float(s["prev"])) / max(0.01, float(s["prev"]))
        v = a.emotion.get("valence", 0.0)
        sig = (val * a.p("C") * 0.8 + mom * a.p("O") * 3.0 + min(0.0, v) * a.p("N") * 0.5
               + v * a.p("E") * 0.15 + self.d["heat"].get(sym, 0.0) + self.d["mood_bias"])
        return sig + self.rng.gauss(0, 0.03)

    def _auction(self) -> None:
        w = self.world
        syms = list(self.d["stocks"])
        orders: dict = {sym: {"b": [], "s": []} for sym in syms}
        for a in self.traders():
            if self.rng.random() > 0.3:
                continue
            own = [sym for sym in syms if self.holding(sym, a.id) > 0]
            sym = self.rng.choice(own) if own and self.rng.random() < 0.5 else self.rng.choice(syms)
            s = self.d["stocks"][sym]
            sig = self._signal(a, sym, s)
            px = float(s["price"])
            if sig > 0.05 and a.money > px * 2:
                q = int(min(20, a.money * 0.1 / px))
                if q > 0:
                    orders[sym]["b"].append((round(px * (1 + min(sig, 0.1)), 2), a.id, q))
            elif sig < -0.05 and self.holding(sym, a.id) > 0:
                hq = self.holding(sym, a.id)
                q = max(1, int(hq * min(0.6, 0.2 + a.p("N") * 0.4)))
                orders[sym]["s"].append((round(px * (1 + max(sig, -0.1)), 2), a.id, q))
        for sym in syms:
            s = self.d["stocks"][sym]
            fund = self.fundamental(s["bid"])
            px = float(s["price"])
            # 做市商：锚点 = 现价向基本面靠拢（每小时最多 5%），双边 ±3% 挂单 → 价格缓慢回归基本面
            anchor = px + clamp(fund - px, -0.05 * px, 0.05 * px)
            orders[sym]["b"].append((round(anchor * 0.97, 2), "mm", 30))
            mmq = self.holding(sym, "mm")
            if mmq > 0:
                orders[sym]["s"].append((round(anchor * 1.03, 2), "mm", min(30, mmq)))
            self._match(sym, orders[sym]["b"], orders[sym]["s"])

    def _match(self, sym: str, buys: list, sells: list) -> None:
        w = self.world
        s = self.d["stocks"][sym]
        lo, hi = float(s["open"]) * (1 - LIMIT), float(s["open"]) * (1 + LIMIT)
        buys = sorted(buys, key=lambda o: -o[0])
        sells = sorted(sells, key=lambda o: o[0])
        bi = si = 0
        buys = [list(o) for o in buys]
        sells = [list(o) for o in sells]
        last = None
        while bi < len(buys) and si < len(sells) and buys[bi][0] >= sells[si][0]:
            b, sl = buys[bi], sells[si]
            if b[1] == sl[1]:
                si += 1
                continue
            q = min(b[2], sl[2], self.holding(sym, sl[1]))
            if q <= 0:
                si += 1
                continue
            px = round(clamp((b[0] + sl[0]) / 2.0, lo, hi), 2)
            amt = round(px * q, 2)
            if not self.eco.transfer(self._acc(b[1]), self._acc(sl[1]), amt, f"买入{s['name']}"):
                bi += 1
                continue
            self._move_shares(sym, sl[1], b[1], q)
            last = px
            self.d["vol_hour"] += amt
            for who, sign in ((b[1], 1), (sl[1], -1)):
                if who != "mm":
                    self.d["flow"][who] = round(float(self.d["flow"].get(who, 0.0)) + sign * amt, 2)
            self.d["trades"].append({"t": round(w.t, 1), "sym": sym, "px": px, "q": q, "b": b[1], "s": sl[1]})
            self._exp_first(sl[1], "sell")
            self._exp_first(b[1], "buy")
            b[2] -= q
            sl[2] -= q
            if b[2] <= 0:
                bi += 1
            if sl[2] <= 0:
                si += 1
        self.d["trades"] = self.d["trades"][-400:]
        if last is not None:
            s["prev"] = s["price"]
            s["price"] = last
        s["hist"] = (s["hist"] + [s["price"]])[-120:]

    # ------------------------------------------------------------ 指标 ----
    def metrics_now(self) -> dict:
        w = self.world
        ags = [a for a in w.living() if not a.is_player]
        wealth = [a.money + a.deposit + self.holdings_value(a.id) for a in ags]
        cs = getattr(self.sim, "citizens", None)
        if cs is not None and getattr(cs, "cit", None):
            wealth += [float(c["money"]) for c in cs.cit.values()]
        adults = [a for a in ags if a.stage == "adult" and a.age < 65 and a.occupation != "学生"]
        unemp = (sum(1 for a in adults if a.job is None) / len(adults)) if adults else 0.0
        hap = (sum(float(a.happiness) for a in ags) / len(ags)) if ags else 60.0
        mood = (sum(a.emotion.get("valence", 0) for a in ags) / len(ags)) if ags else 0.0
        neg = (sum(1 for a in ags if a.emotion.get("valence", 0) < -0.2) / len(ags)) if ags else 0.0
        idx = self.index()
        self.d["peak"] = max(float(self.d["peak"]), idx)
        dd = max(0.0, 1.0 - idx / max(1.0, float(self.d["peak"])))
        g = gini(wealth)
        unrest = clamp(0.3 * max(0.0, (60 - hap) / 40) + 0.25 * max(0.0, (g - 0.3) / 0.4) + 0.4 * unemp
                       + 0.2 * neg + 0.9 * dd, 0.0, 1.0)
        return {"t": round(w.t, 1), "index": idx, "vol": round(float(self.d["vol_hour"]), 1), "gini": g,
                "unemp": round(unemp, 3), "hap": round(hap, 1), "mood": round(mood, 3), "unrest": round(unrest, 3)}

    def _metrics(self) -> None:
        self.d["series"] = (self.d["series"] + [self.metrics_now()])[-24 * 14:]

    def _avg(self, rows: list) -> dict:
        if not rows:
            return {}
        keys = ("index", "vol", "gini", "unemp", "hap", "mood", "unrest")
        return {k: round(sum(float(r[k]) for r in rows) / len(rows), 4) for k in keys}

    # ------------------------------------------------------------ 冲突与反叛 ----
    def _movement(self) -> None:
        w = self.world
        cur = self.d["series"][-1] if self.d["series"] else None
        if cur is None:
            return
        mv = self.d["move"]
        mayor = w.gov.get("mayor")
        if mv:
            if cur["unrest"] < 0.4 or w.t - mv["t0"] > clock.MIN_PER_DAY * 2:
                mv["end"] = round(w.t, 1)
                self.d["moves_log"] = (self.d["moves_log"] + [mv])[-20:]
                self.d["move"] = None
                self.d["move_cd"] = w.t + clock.MIN_PER_DAY
                self._news(f"🕊 {mv['title']}平息了", "info", 5, [mv["leader"]])
            return
        if cur["unrest"] < 0.55 or w.t < float(self.d["move_cd"]):
            return
        cands = [a for a in self.traders()]
        if not cands:
            return
        leader = max(cands, key=lambda a: (1 - float(a.happiness) / 100) + a.p("E") * 0.3 + (1 - a.p("A")) * 0.3)
        job = w.jobs.get(leader.job) if leader.job else None
        bld = w.buildings.get(job.building) if job else None
        if bld is not None and bld.status == "open" and bld.kind not in ("cityhall", "police", "hospital", "clinic"):
            kind, title = "strike", f"{bld.name}罢工"
            bld.status = "closed"
            w.meta.setdefault("temp_closed", {})[bld.id] = w.t + 360
            w.bus.send({"type": "building", "building": bld.to_dict()})
        else:
            kind, title = "protest", "市政厅前抗议"
            place = "cityhall" if "cityhall" in w.buildings else "plaza"
            soc = getattr(self.sim, "society", None)
            if soc is not None:
                soc.schedule_gathering("rally", title, place, w.t + 30, 120, hosts=[leader.id], text=f"{leader.name}带头{title}")
        sup = [o for o in cands if o.id != leader.id and float(o.happiness) < 60 and o.r(leader.id).familiarity > 10][:12]
        for o in sup:
            rl = o.r(leader.id)
            rl.affinity = clamp(rl.affinity + 5, -100, 100)
            if mayor and mayor in w.agents and mayor != o.id:
                rm = o.r(mayor)
                rm.affinity = clamp(rm.affinity - 5, -100, 100)
            o.memory.add(w.t, f"我支持{leader.name}发起的{title}", 6, "event", [leader.id])
        leader.memory.add(w.t, f"我站出来发起了{title}，{len(sup)} 个人跟着我", 8, "event")
        mv = {"kind": kind, "title": title, "leader": leader.id, "leader_name": leader.name, "t0": round(w.t, 1),
              "size": len(sup) + 1, "unrest": cur["unrest"], "appeased": 0.0}
        # 政府安抚（财政 → 参与者，守恒）
        if w.gov.get("treasury", 0) > 5000 and sup:
            per = 50.0
            paid = 0.0
            for o in [leader] + sup:
                if self.eco.transfer("gov", f"agent:{o.id}", per, "安抚补贴"):
                    paid += per
            mv["appeased"] = paid
        self.d["move"] = mv
        self._news(f"✊ {leader.name}发起{title}（{mv['size']} 人参与，不安指数 {cur['unrest']:.2f}）", "bad", 7, [leader.id])

    # ------------------------------------------------------------ 冲击实验 ----
    def shock(self, kind: str, target: str = "", by: str = "god") -> dict:
        w = self.world
        if kind not in SHOCKS:
            return {"ok": False, "error": "未知冲击"}
        st = self.d["stocks"]
        if SHOCKS[kind]["needs_target"]:
            if target not in st:
                target = self.rng.choice(list(st)) if st else ""
            if not target:
                return {"ok": False, "error": "没有上市公司"}
        label = SHOCKS[kind]["label"] + (f" · {st[target]['name']}" if target in st else "")
        media = getattr(self.sim, "media", None)
        holders = [a.id for a in self.rng.sample(self.traders(), min(5, len(self.traders())))]
        if kind in ("rumor_good", "rumor_bad"):
            sign = 1 if kind == "rumor_good" else -1
            self.d["heat"][target] = round(self.d["heat"].get(target, 0.0) + 0.25 * sign, 4)
            txt = f"听说{st[target]['name']}{'要拿到一大笔订单' if sign > 0 else '账上出了大窟窿'}"
            if media is not None:
                media.create_info(txt, None, [], 0.6 * sign, False, seed_holders=holders)
        elif kind == "panic":
            self.d["mood_bias"] -= 0.2
            for a in self.traders():
                if self.rng.random() < 0.4:
                    a.emotion["valence"] = clamp(a.emotion.get("valence", 0) - 0.25, -1, 1)
        elif kind == "mania":
            self.d["mood_bias"] += 0.2
        elif kind == "stimulus":
            ts = self.traders()
            budget = float(w.gov.get("treasury", 0)) * 0.3
            per = min(100.0, budget / max(1, len(ts)))
            if per >= 1:
                for a in ts:
                    self.eco.transfer("gov", f"agent:{a.id}", round(per, 2), "财政刺激")
            self.d["mood_bias"] += 0.05
        elif kind == "rate_hike":
            gv = getattr(self.sim, "governance", None)
            if gv is not None:
                gv.god_set("loan_rate", float(w.policy("loan_rate", 0.0012)) * 1.5)
                gv.god_set("deposit_rate", float(w.policy("deposit_rate", 0.0006)) * 1.5)
            self.d["mood_bias"] -= 0.1
        elif kind == "blackout":
            opens = [b for b in w.buildings.values() if b.status == "open" and b.id in w.businesses]
            for b in self.rng.sample(opens, min(3, len(opens))):
                b.status = "closed"
                w.meta.setdefault("temp_closed", {})[b.id] = w.t + 240
                w.bus.send({"type": "building", "building": b.to_dict()})
        pre = self._avg(self.d["series"][-6:]) or self._avg([self.metrics_now()])
        exp = {"id": f"x{len(self.d['exps']) + 1}", "kind": kind, "label": label, "target": target, "by": by,
               "t0": round(w.t, 1), "due": round(w.t + EXP_HOURS * 60, 1), "pre": pre, "post": None,
               "first": [], "first_side": "buy" if kind in ("rumor_good", "mania", "stimulus") else "sell",
               "status": "running", "conclusion": ""}
        self.d["exps"] = (self.d["exps"] + [exp])[-40:]
        self._news(f"⚡ 突发：{label}（实验 {exp['id']} 开始记录）", "shock", 7)
        return {"ok": True, "exp": exp}

    def _exp_first(self, who: str, side: str) -> None:
        if who == "mm":
            return
        for e in self.d["exps"]:
            if e["status"] == "running" and e["first_side"] == side and len(e["first"]) < 5 and who not in e["first"]:
                e["first"].append(who)

    def _experiments(self) -> None:
        w = self.world
        for e in self.d["exps"]:
            if e["status"] != "running" or w.t < float(e["due"]):
                continue
            post = self._avg(self.d["series"][-6:])
            pre = e["pre"] or {}
            delta = {k: round(float(post.get(k, 0)) - float(pre.get(k, 0)), 4) for k in post}
            e["post"], e["delta"], e["status"] = post, delta, "done"
            firsts = [w.agents[x] for x in e["first"] if x in w.agents]
            pop = self.traders()
            trait = "N" if e["first_side"] == "sell" else "O"
            fm = (sum(a.p(trait) for a in firsts) / len(firsts)) if firsts else None
            pm = (sum(a.p(trait) for a in pop) / len(pop)) if pop else 0.5
            e["first_trait"] = {"trait": trait, "first": round(fm, 3) if fm is not None else None, "all": round(pm, 3)}
            ip = float(pre.get("index", 0)) or 1.0
            txt = (f"「{e['label']}」后 24 小时：指数 {delta.get('index', 0) / ip:+.1%}，"
                   f"成交额 {delta.get('vol', 0):+.0f}，不安指数 {delta.get('unrest', 0):+.2f}，情绪 {delta.get('mood', 0):+.2f}。")
            if fm is not None:
                name = {"N": "神经质", "O": "开放性"}[trait]
                txt += f"最先{'抛售' if trait == 'N' else '买入'}的 {len(firsts)} 人平均{name} {fm:.2f}（全体 {pm:.2f}）"
                if fm > pm + 0.05:
                    txt += "——行为明显由高" + name + "个体带动。"
                else:
                    txt += "——先行者的人格与全体差别不大。"
            e["conclusion"] = txt
            self._news(f"🧪 实验 {e['id']} 结论：{txt}", "exp", 6)

    # ------------------------------------------------------------ 剧情投票 ----
    def _new_vote(self) -> None:
        w = self.world
        kinds = self.rng.sample(list(SHOCKS), 3)
        opts = []
        for k in kinds:
            tgt = self.rng.choice(list(self.d["stocks"])) if SHOCKS[k]["needs_target"] and self.d["stocks"] else ""
            opts.append({"kind": k, "target": tgt,
                         "label": SHOCKS[k]["label"] + (f" · {self.d['stocks'][tgt]['name']}" if tgt else "")})
        self.d["vote"] = {"id": f"v{len(self.d['vote_log']) + 1}", "options": opts, "tally": [0, 0, 0],
                          "due": round(w.t + VOTE_EVERY_H * 60, 1)}

    def _vote_tick(self) -> None:
        w = self.world
        v = self.d["vote"]
        if v is None:
            self._new_vote()
            return
        if w.t < float(v["due"]):
            return
        res = {"id": v["id"], "options": v["options"], "tally": v["tally"], "winner": None}
        if max(v["tally"]) > 0:
            i = max(range(3), key=lambda k: v["tally"][k])
            o = v["options"][i]
            res["winner"] = i
            self._news(f"🗳 观众投票结果：{o['label']}（{v['tally'][i]} 票）", "vote", 6)
            self.shock(o["kind"], o["target"], by="vote")
        self.d["vote_log"] = (self.d["vote_log"] + [res])[-20:]
        self._new_vote()

    # ------------------------------------------------------------ 观众 ----
    def join(self, name: str, receipt: str = "") -> dict:
        # receipt：预留给真实支付（门票）校验；当前为演示点数
        self.d["aud_seq"] += 1
        vid = f"viewer{self.d['aud_seq']}"
        self.d["aud"][vid] = {"name": (name or "观众")[:16], "pts": VIEWER_START_PTS, "spent": 0}
        return {"ok": True, "viewer": vid, "pts": VIEWER_START_PTS}

    def _spend(self, vid: str, pts: int) -> str | None:
        v = self.d["aud"].get(vid)
        if v is None:
            return "请先入场"
        if pts <= 0 or v["pts"] < pts:
            return "点数不足"
        v["pts"] -= pts
        v["spent"] += pts
        return None

    def tip(self, vid: str, aid: str, pts: int) -> dict:
        w = self.world
        a = w.agents.get(aid)
        if a is None or not a.alive or a.is_player:
            return {"ok": False, "error": "找不到这位居民"}
        err = self._spend(vid, int(pts))
        if err:
            return {"ok": False, "error": err}
        a.followers += int(pts) // 10 + 1
        a.emotion["valence"] = clamp(a.emotion.get("valence", 0) + min(0.3, pts / 500), -1, 1)
        a.memory.add(w.t, "好像有很多看不见的人在为我加油", 5, "event")
        a.touch()
        self.d["tips"][aid] = int(self.d["tips"].get(aid, 0)) + int(pts)
        name = self.d["aud"][vid]["name"]
        self._news(f"🎁 {name} 打赏了 {a.name} {pts} 点", "tip", 3, [a.id])
        return {"ok": True, "pts": self.d["aud"][vid]["pts"]}

    def vote(self, vid: str, opt: int, pts: int) -> dict:
        v = self.d["vote"]
        if v is None or not (0 <= int(opt) < len(v["options"])):
            return {"ok": False, "error": "当前没有投票"}
        err = self._spend(vid, int(pts))
        if err:
            return {"ok": False, "error": err}
        v["tally"][int(opt)] += int(pts)
        return {"ok": True, "tally": v["tally"], "pts": self.d["aud"][vid]["pts"]}

    # ------------------------------------------------------------ 主人公交易 ----
    def player_trade(self, side: str, sym: str, qty: int) -> dict:
        ps = self.sim.player_sys
        a = ps.player if ps else None
        s = self.d["stocks"].get(sym)
        qty = int(clamp(int(qty or 0), 1, 500))
        if a is None or s is None:
            return {"ok": False, "error": "无法交易"}
        px = float(s["price"])
        if side == "buy":
            q = min(qty, self.holding(sym, "mm"))
            amt = round(px * 1.01 * q, 2)
            if q <= 0 or not self.eco.transfer(f"agent:{a.id}", "ext", amt, f"买入{s['name']}"):
                return {"ok": False, "error": "现金或可买股份不足"}
            self._move_shares(sym, "mm", a.id, q)
        else:
            q = min(qty, self.holding(sym, a.id))
            if q <= 0:
                return {"ok": False, "error": "没有持仓"}
            amt = round(px * 0.99 * q, 2)
            self.eco.transfer("ext", f"agent:{a.id}", amt, f"卖出{s['name']}")
            self._move_shares(sym, a.id, "mm", q)
        return {"ok": True, "q": q, "amount": amt, "holding": self.holding(sym, a.id)}

    # ------------------------------------------------------------ 每日 ----
    def on_day(self) -> None:
        w = self.world
        mayor = w.gov.get("mayor")
        pnl = {}
        for a in self.traders():
            v = self.holdings_value(a.id)
            if a.id in self.d["pv"] or a.id in self.d["flow"]:
                # 盈亏 = 持仓市值变化 - 当天净买入（买入花的钱不算亏）
                p = round(v - float(self.d["pv"].get(a.id, 0.0)) - float(self.d["flow"].get(a.id, 0.0)), 2)
                if abs(p) > 0.5:
                    pnl[a.id] = p
            self.d["pv"][a.id] = round(v, 2)
        self.d["pnl"] = pnl
        self.d["flow"] = {}
        if pnl:
            ranked = sorted(pnl.items(), key=lambda kv: kv[1])
            loser_id, lv = ranked[0]
            winner_id, wv = ranked[-1]
            if lv < -200:
                la = w.agents[loser_id]
                la.memory.add(w.t, f"昨天在交易所亏了 {-lv:,.0f} 镇币", 6, "event")
                la.emotion["valence"] = clamp(la.emotion.get("valence", 0) - 0.2, -1, 1)
                if wv > 200 and winner_id in la.rel:
                    rl = la.r(winner_id)
                    rl.affinity = clamp(rl.affinity - 3, -100, 100)      # 眼红
            if wv > 200:
                w.agents[winner_id].memory.add(w.t, f"昨天在交易所赚了 {wv:,.0f} 镇币", 5, "event")
        # 指数单日大跌 → 迁怒镇长
        ser = self.d["series"]
        if len(ser) >= 25 and mayor in w.agents:
            chg = (ser[-1]["index"] - ser[-25]["index"]) / max(1.0, ser[-25]["index"])
            if chg < -0.08:
                for a in self.traders():
                    if a.id != mayor:
                        rm = a.r(mayor)
                        rm.affinity = clamp(rm.affinity - 2, -100, 100)
                self._news(f"📉 星湾指数单日下跌 {chg:.1%}，市民对镇长颇有微词", "bad", 6, [mayor])
        for s in self.d["stocks"].values():
            s["open"] = s["price"]
        self._list()

    # ------------------------------------------------------------ 视图 / 导出 ----
    def overview(self) -> dict:
        w = self.world
        stocks = []
        for sym, s in self.d["stocks"].items():
            op = float(s["open"]) or 1.0
            owner = w.businesses[s["bid"]].owner if s["bid"] in w.businesses else "ext"
            stocks.append({"sym": sym, "name": s["name"], "price": s["price"], "chg": round((float(s["price"]) - op) / op, 4),
                           "fund": self.fundamental(s["bid"]), "owner": w.name_of(owner), "spark": s["hist"][-24:],
                           "mm": self.holding(sym, "mm")})
        pnl = sorted(self.d["pnl"].items(), key=lambda kv: -kv[1])
        board = lambda items: [{"id": k, "name": w.name_of(k), "pnl": v, "wallet": self.wallet(k)[:10] + "…"} for k, v in items]
        return {"index": self.index(), "series": self.d["series"][-72:], "stocks": stocks,
                "now": self.d["series"][-1] if self.d["series"] else self.metrics_now(),
                "move": self.d["move"], "moves": self.d["moves_log"][-5:][::-1],
                "vote": self.d["vote"], "votes": self.d["vote_log"][-3:][::-1],
                "exps": self.d["exps"][-8:][::-1], "shocks": [{"kind": k, **v} for k, v in SHOCKS.items()],
                "winners": board(pnl[:5]), "losers": board(pnl[::-1][:5]),
                "tips": [{"id": k, "name": w.name_of(k), "pts": v} for k, v in sorted(self.d["tips"].items(), key=lambda kv: -kv[1])[:5]],
                "viewers": len(self.d["aud"]), "trades": [{**t, "b": w.name_of(t["b"]) if t["b"] != "mm" else "做市商",
                                                           "s": w.name_of(t["s"]) if t["s"] != "mm" else "做市商"}
                                                          for t in self.d["trades"][-12:][::-1]]}

    def agent_view(self, aid: str) -> dict | None:
        a = self.world.agents.get(aid)
        if a is None:
            return None
        return {"id": aid, "wallet": self.wallet(aid), "style": self.style(a),
                "holdings": {sym: self.holding(sym, aid) for sym in self.d["stocks"] if self.holding(sym, aid) > 0},
                "value": round(self.holdings_value(aid), 2), "pnl": self.d["pnl"].get(aid, 0.0), "tips": self.d["tips"].get(aid, 0)}

    def export(self, write: bool = False) -> dict:
        w = self.world
        an = lambda x: "market_maker" if x == "mm" else self.anon(x)
        data = {"disclaimer": DISCLAIMER, "seed": getattr(self.sim.cfg, "seed", None), "day": w.day(),
                "series": self.d["series"],
                "trades": [{**t, "b": an(t["b"]), "s": an(t["s"])} for t in self.d["trades"]],
                "stocks": {sym: {"name": s["name"], "hist": s["hist"]} for sym, s in self.d["stocks"].items()},
                "experiments": [{k: v for k, v in e.items() if k != "first"} | {"first": [an(x) for x in e["first"]]}
                                for e in self.d["exps"]],
                "movements": [{k: v for k, v in m.items() if k not in ("leader", "leader_name")} for m in self.d["moves_log"]],
                "traders": [{"id": an(a.id), "style": self.style(a), **{k: round(a.p(k), 3) for k in "OCEAN"},
                             "wealth": round(a.money + a.deposit + self.holdings_value(a.id), 1)} for a in self.traders()]}
        out = {"ok": True, "data": data}
        if write:
            p = Path(self.sim.cfg.data_dir) / "exports" / f"sandbox_day{w.day():04d}.json"
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
            out["path"] = str(p)
            out.pop("data")
        return out

    def view(self, name, args):
        if name == "overview":
            return self.overview()
        if name == "agent":
            return self.agent_view(str((args or {}).get("id", "")))
        return None

    def command(self, client, msg):
        t = msg.get("type")
        if t == "sb_state":
            return {"ok": True, "data": self.overview()}
        if t == "sb_join":
            return self.join(str(msg.get("name", "")), str(msg.get("receipt", "")))
        if t == "sb_tip":
            return self.tip(str(msg.get("viewer", "")), str(msg.get("agent", "")), int(msg.get("points", 0) or 0))
        if t == "sb_vote":
            return self.vote(str(msg.get("viewer", "")), int(msg.get("option", -1)), int(msg.get("points", 0) or 0))
        if t == "sb_shock":
            kind = str(msg.get("kind", ""))
            if kind not in SHOCKS:
                return {"ok": False, "error": "未知冲击"}
            # 只有配置了口令、且口令正确时才算上帝（未配置口令时 check_token 恒真，不能据此免费）
            god = bool(self.sim.cfg.token) and bool(msg.get("token")) and self.sim.check_token(msg)
            vid = str(msg.get("viewer", ""))
            if not god:
                err = self._spend(vid, int(SHOCKS[kind]["cost"]))
                if err:
                    return {"ok": False, "error": err}
            out = self.shock(kind, str(msg.get("target", "")), "god" if god else vid)
            if vid in self.d["aud"]:
                out["pts"] = self.d["aud"][vid]["pts"]
            return out
        if t == "sb_trade":
            return self.player_trade(str(msg.get("side", "buy")), str(msg.get("sym", "")), int(msg.get("qty", 1) or 1))
        if t == "sb_export":
            return self.export(bool(msg.get("write", False)))
        return None
