"""普通市民（v7，方案 A）：约 900 位由规则驱动的市民，与 AI 核心居民共同组成千人都市。

每位市民：{id, name, age, g, home, job, wage, money, happy, stance, look}
- 住房：住进 ext.units > 0 的住宅楼（没房 = 无家可归，推动开发商建房）
- 就业：在 ext.cit_jobs > 0 的建筑工作（企业岗位工资来自外部，公共岗位来自财政）
- 每日资金流：工资 → 所得税 → 房租（付给业主）→ 本地消费（进入商家流水）→ 失业救济 / 养老金
- 迁徙：城市吸引力高且有房源时迁入，长期失业且不开心时迁出
- 投票：参与所有议案表决；签名请愿、众筹（construction 系统调用）
- 升格：主人公与路人交谈时，一位市民升格为 AI 核心居民（资金通过 transfer 转移，守恒）
账户：economy 的 "cit:<id>"；总资金计入 economy.measure()，对账守恒。
"""
from __future__ import annotations

import logging

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.citizens")

TARGET_POP = 1000
SURN = "王李张刘陈杨黄赵吴周徐孙马朱胡郭何林罗高郑梁谢宋唐许韩冯邓曹彭曾萧田董潘袁蔡蒋余于杜叶程魏苏吕丁任沈姚卢姜崔钟谭陆汪范金石廖贾夏韦付方白邹孟熊秦邱江尹薛闫段雷侯龙史陶黎贺顾毛郝龚邵万钱严覃武戴莫孔向汤"
GIV_M = ["伟", "强", "磊", "军", "洋", "勇", "杰", "涛", "明", "超", "浩", "鹏", "宇", "晨", "博", "文", "斌", "凯", "旭", "峰", "志远", "子轩", "俊杰", "浩然", "一鸣", "建华", "国庆", "海涛"]
GIV_F = ["芳", "娜", "敏", "静", "丽", "艳", "婷", "雪", "琳", "欣", "悦", "佳", "颖", "倩", "萍", "玲", "晓雯", "思琪", "雨桐", "梓涵", "诗涵", "可馨", "美玲", "秀英", "春梅"]
SKIN = ["#f5d6bf", "#eac3a2", "#d9a883", "#f2d2b6", "#c99a76"]
HAIR = ["#1a1410", "#3a2616", "#6b4a2b", "#2b1d16", "#8a8a8a"]
TOPS = ["#e0574f", "#4f7fe0", "#3fae7a", "#f0b43c", "#8a5fd0", "#f2f2f2", "#2c3440", "#d9774a", "#5fb8d6", "#c94f86"]
BOTTOMS = ["#2a3140", "#3b4c6b", "#5a4a3a", "#1f1f24", "#6b6f78"]
OCC = {"office": "白领", "incubator": "创业者", "bank": "银行职员", "news": "编辑", "train_station": "铁路职工", "zoo": "饲养员",
       "school": "教师", "clinic": "护士", "hospital": "护士", "cityhall": "公务员", "police": "辅警", "library": "馆员"}


class CitizenSystem(System):
    id, order, version = "citizens", 60, 1

    def __init__(self, sim):
        super().__init__(sim)
        self.cit: dict[str, dict] = {}
        self._seq = 0
        self.stats: dict = {}
        sim.citizens = self

    # ------------------------------------------------------------ 存档 ----
    def save(self):
        return {"cit": self.cit, "seq": self._seq, "stats": self.stats}

    def load(self, data, version):
        self.cit = dict(data.get("cit", {}))
        self._seq = int(data.get("seq", len(self.cit)))
        self.stats = dict(data.get("stats", {}))

    # ------------------------------------------------------------ 账户（economy 调用） ----
    def get_money(self, cid: str) -> float:
        return float(self.cit[cid]["money"])

    def add_money(self, cid: str, v: float) -> None:
        self.cit[cid]["money"] = round(float(self.cit[cid]["money"]) + v, 2)

    def total_money(self) -> float:
        return sum(float(c["money"]) for c in self.cit.values())

    def count(self) -> int:
        return len(self.cit)

    # ------------------------------------------------------------ 生成 ----
    def _new(self, age: int | None = None) -> dict:
        w = self.world
        rng = w.rng
        self._seq += 1
        g = rng.choice(["男", "女"])
        if age is None:
            r = rng.random()
            age = rng.randint(3, 17) if r < 0.16 else (rng.randint(65, 88) if r > 0.88 else rng.randint(18, 64))
        cid = f"c{self._seq}"
        c = {"id": cid, "name": rng.choice(SURN) + rng.choice(GIV_M if g == "男" else GIV_F), "age": age, "g": g,
             "home": None, "job": None, "wage": 0.0, "money": 0.0, "happy": round(rng.uniform(50, 75), 1),
             "stance": round(rng.uniform(-0.7, 0.7), 2), "idle": 0, "born": w.day(),
             "look": {"skin": rng.choice(SKIN), "hair": rng.choice(HAIR), "top": rng.choice(TOPS), "bottom": rng.choice(BOTTOMS),
                      "hair_style": rng.choice(["short", "long", "ponytail", "bun", "short", "bald"] if g == "男" else ["long", "ponytail", "bun", "short"]),
                      "build": rng.choice(["slim", "normal", "normal", "stout"]), "shoes": "#1a1a1a",
                      "height": round(rng.uniform(0.55, 0.72), 2) if age < 12 else round(rng.uniform(0.92, 1.06), 2),
                      "accessory": rng.choice(["none", "none", "glasses", "backpack", "cap"])}}
        self.cit[cid] = c
        return c

    def setup(self):
        w = self.world
        n = TARGET_POP - len(w.living())
        eco = self.sim.economy
        for _ in range(max(0, n)):
            c = self._new()
            eco.transfer("ext", f"cit:{c['id']}", round(w.rng.uniform(600, 4000), -1), "市民积蓄")
        self._rehouse()
        self._rehire()
        self._snapshot()
        log.info("市民已生成：%d 位（总人口 %d）", len(self.cit), self.total())

    def on_load(self):
        if not self.cit:
            self.setup()

    def total(self) -> int:
        return len(self.world.living()) + len(self.cit)

    # ------------------------------------------------------------ 住房 / 就业 ----
    def _housing(self) -> dict[str, int]:
        return {b.id: int(b.ext.get("units", 0)) for b in self.world.buildings.values()
                if b.status == "open" and int(b.ext.get("units", 0)) > 0}

    def _rehouse(self) -> None:
        cap = self._housing()
        used: dict[str, int] = {}
        for c in self.cit.values():
            h = c.get("home")
            if h in cap and used.get(h, 0) < cap[h]:
                used[h] = used.get(h, 0) + 1
            else:
                c["home"] = None
        free = [(bid, n - used.get(bid, 0)) for bid, n in cap.items() if n - used.get(bid, 0) > 0]
        for c in self.cit.values():
            if c["home"] or not free:
                continue
            bid, left = free[0]
            c["home"] = bid
            if left <= 1:
                free.pop(0)
            else:
                free[0] = (bid, left - 1)

    def _job_slots(self) -> dict[str, int]:
        w = self.world
        out = {}
        for b in w.buildings.values():
            if b.status != "open":
                continue
            n = int(b.ext.get("cit_jobs", 0))
            if n <= 0 and (b.id in w.businesses or b.owner == "gov") and b.kind not in ("apartment", "house", "villa", "park", "plaza",
                                                                                       "parking_lot", "bus_stop", "metro_station", "pocket_park"):
                n = 12 if b.id in w.businesses else 8
            if n > 0:
                out[b.id] = n
        return out

    def _rehire(self) -> None:
        w = self.world
        slots = self._job_slots()
        used: dict[str, int] = {}
        for c in self.cit.values():
            j = c.get("job")
            if j in slots and used.get(j, 0) < slots[j] and 18 <= c["age"] < 65:
                used[j] = used.get(j, 0) + 1
            else:
                c["job"] = None
        free = [bid for bid, n in slots.items() for _ in range(n - used.get(bid, 0))]
        w.rng.shuffle(free)
        for c in self.cit.values():
            if c["job"] or not free or not (18 <= c["age"] < 65):
                continue
            if w.rng.random() < 0.08:        # 少量自由职业 / 待业
                continue
            bid = free.pop()
            b = w.buildings[bid]
            c["job"] = bid
            base = 160 if b.kind in ("office", "bank", "incubator") else (130 if b.owner == "gov" else 115)
            c["wage"] = round(base * w.rng.uniform(0.85, 1.25), 0)
            c["idle"] = 0

    # ------------------------------------------------------------ 每日 ----
    def on_day(self):
        w = self.world
        eco = self.sim.economy
        rng = w.rng
        pol = w.gov["policies"]
        tax = float(pol.get("income_tax", 0.1))
        benefit = float(pol.get("unemployment_benefit", 45)) * 0.5
        biz = [x for x in w.businesses.values() if x.status == "open" and w.buildings.get(x.id) and w.buildings[x.id].status == "open"]
        paid = spent = 0.0
        for c in list(self.cit.values()):
            acc = f"cit:{c['id']}"
            c["age_days"] = c.get("age_days", 0) + 1
            if c["age_days"] % clock.DAYS_PER_YEAR == 0:
                c["age"] += 1
            # 工资
            if c["job"] and c["job"] in w.buildings:
                b = w.buildings[c["job"]]
                src = "gov" if b.owner == "gov" else "ext"
                if eco.transfer(src, acc, c["wage"], "工资", allow_negative=(src == "ext")):
                    paid += c["wage"]
                    eco.transfer(acc, "gov", round(c["wage"] * tax, 2), "所得税")
            elif c["age"] >= 65:
                eco.transfer("gov", acc, 40, "养老金")
            elif c["age"] >= 18:
                c["idle"] += 1
                if w.gov["treasury"] > 5000:
                    eco.transfer("gov", acc, benefit, "失业救济")
            # 房租
            if c["home"] and c["home"] in w.buildings and c["age"] >= 18:
                hb = w.buildings[c["home"]]
                rent = float(hb.ext.get("cit_rent", 7)) * float(pol.get("rent_multiplier", 1.0))
                dst = "gov" if hb.owner == "gov" else (f"agent:{hb.owner}" if hb.owner in w.agents else "ext")
                eco.transfer(acc, dst, round(rent, 2), "房租")
            # 本地消费
            if biz and c["age"] >= 12:
                budget = min(float(c["money"]) * 0.08, 45.0 if c["job"] else 18.0)
                if budget > 1:
                    x = rng.choice(biz)
                    if eco.transfer(acc, f"biz:{x.id}", round(budget, 2), "日常消费"):
                        eco.transfer(f"biz:{x.id}", "ext", round(budget * x.cost_ratio, 2), "进货成本", allow_negative=True)
                        x.sales_today += budget
                        x.customers_today += 1
                        w.counters["consumption"] = w.counters.get("consumption", 0.0) + budget
                        spent += budget
            # 幸福度
            target = 55 + (12 if c["job"] else (-4 if c["age"] >= 65 else -14)) + (6 if c["home"] else -30) \
                + min(10, float(c["money"]) / 800) + (w.stats[-1].get("happiness", 55) - 55) * 0.2 if w.stats else 0
            c["happy"] = round(clamp(c["happy"] * 0.8 + target * 0.2, 0, 100), 1)
        w.counters["wages"] = w.counters.get("wages", 0.0) + paid
        self._migrate()
        if clock.weekday(w.t) in (0, 3):
            self._rehouse()
            self._rehire()
        self._snapshot(paid, spent)

    def _migrate(self) -> None:
        w = self.world
        rng = w.rng
        eco = self.sim.economy
        # 迁出：长期失业且不开心
        leave = [c for c in self.cit.values() if c["idle"] > 14 and c["happy"] < 35 and rng.random() < 0.15]
        for c in leave[:8]:
            self.remove(c["id"], "ext", "迁出带走")
        # 迁入：有房源且城市吸引力正常
        cap = sum(self._housing().values())
        housed = sum(1 for c in self.cit.values() if c["home"])
        att = float(w.meta.get("attractiveness", 0.3))
        room = cap - housed
        if room > 0 and att > -0.3:
            n = min(room, int(rng.uniform(2, 8) * (1 + max(0.0, att))))
            for _ in range(n):
                c = self._new(rng.randint(20, 45))
                eco.transfer("ext", f"cit:{c['id']}", round(rng.uniform(1500, 5000), -1), "迁入积蓄")
            if n:
                self._rehouse()
                self._rehire()
                if n >= 5:
                    w.bus.emit("migration.wave", f"本周又有 {n} 位新市民搬进了星湾", [], 3)

    def remove(self, cid: str, dst: str, memo: str) -> None:
        c = self.cit.get(cid)
        if c is None:
            return
        m = float(c["money"])
        if m > 0:
            self.sim.economy.transfer(f"cit:{cid}", dst, m, memo)
        elif m < 0:
            self.sim.economy.transfer("ext", f"cit:{cid}", -m, "清零", allow_negative=True)
        del self.cit[cid]

    def _snapshot(self, paid: float = 0.0, spent: float = 0.0) -> None:
        cs = list(self.cit.values())
        adults = [c for c in cs if 18 <= c["age"] < 65]
        self.stats = {"count": len(cs), "total": self.total(), "homeless": sum(1 for c in cs if not c["home"]),
                      "unemployed": sum(1 for c in adults if not c["job"]), "adults": len(adults),
                      "unemployment": round(sum(1 for c in adults if not c["job"]) / max(1, len(adults)), 3),
                      "happiness": round(sum(c["happy"] for c in cs) / max(1, len(cs)), 1),
                      "wealth": round(self.total_money() / max(1, len(cs)), 1), "wages": round(paid), "spent": round(spent),
                      "housing_cap": sum(self._housing().values())}

    # ------------------------------------------------------------ 投票 / 签名 / 众筹 ----
    def vote(self, prop: dict) -> tuple[int, int]:
        rng = self.world.rng
        yes = no = 0
        lean = float(prop.get("lean", 0) or 0)
        for c in self.cit.values():
            if c["age"] < 18:
                continue
            s = lean * c["stance"] + (0.3 if prop.get("project") or prop.get("petition") or prop.get("district") else 0.0)
            s += (c["happy"] - 50) / 200 if prop.get("param") else 0.0
            if prop.get("param") in ("min_wage", "unemployment_benefit") and not c["job"]:
                s += 0.5
            s += rng.gauss(0, 0.35)
            if s >= 0:
                yes += 1
            else:
                no += 1
        return yes, no

    def sign(self, n: int) -> int:
        adults = sum(1 for c in self.cit.values() if c["age"] >= 18)
        return min(adults, n)

    def crowdfund(self, amount: float, memo: str) -> float:
        """有积蓄的市民为公共项目捐款（cit → gov），返回实际筹得金额。"""
        eco = self.sim.economy
        rng = self.world.rng
        got = 0.0
        donors = [c for c in self.cit.values() if float(c["money"]) > 1500 and c["age"] >= 18]
        rng.shuffle(donors)
        for c in donors:
            if got >= amount:
                break
            give = round(min(float(c["money"]) * rng.uniform(0.05, 0.15), amount - got, 400), 0)
            if give >= 1 and eco.transfer(f"cit:{c['id']}", "gov", give, memo):
                got += give
        return got

    # ------------------------------------------------------------ 升格 ----
    def promote(self, msg: dict) -> dict:
        """路人 → AI 核心居民。"""
        w = self.world
        ps = self.sim.player_sys
        a0 = ps.player if ps else None
        if a0 is None:
            return {"ok": False, "error": "还没有角色"}
        cands = [c for c in self.cit.values() if 18 <= c["age"] < 70]
        if not cands:
            return {"ok": False, "error": "没有人"}
        c = w.rng.choice(cands)
        look = msg.get("look") if isinstance(msg.get("look"), dict) else c["look"]
        try:
            x, z = float(msg["pos"][0]), float(msg["pos"][1])
        except (KeyError, TypeError, ValueError, IndexError):
            x, z = a0.pos
        from ..agents.agent import Agent
        from .population import TRAIT_POOL
        rng = w.rng
        aid = w.ids.next("a")
        job_b = w.buildings.get(c["job"]) if c["job"] else None
        occ = OCC.get(job_b.kind, "职员") if job_b else ("退休老人" if c["age"] >= 65 else "自由职业")
        a = Agent(id=aid, name=c["name"], age=c["age"], gender=c["g"], occupation=occ,
                  backstory=f"土生土长的星湾人，住在{w.buildings[c['home']].name if c['home'] in w.buildings else '镇上'}，"
                            f"{'在' + job_b.name + '上班' if job_b else '日子过得平平淡淡'}。",
                  personality={k: round(rng.uniform(0.25, 0.85), 2) for k in "OCEAN"}, traits=rng.sample(TRAIT_POOL, 2),
                  values=rng.sample(["自由", "家庭", "财富", "友情", "成长", "健康", "公平"], 2),
                  interests=rng.sample(["咖啡", "散步", "电影", "美食", "钓鱼", "篮球", "看书", "旅行", "摄影"], 3),
                  speech=rng.choice(["说话直来直去", "说话温和", "说话很快", "爱开玩笑"]), catchphrases=[rng.choice(["真的假的？", "那可不。", "哈哈，有意思。"])],
                  appearance=dict(look), stance=c["stance"], home=c["home"], born_day=w.day() - c["age"] * clock.DAYS_PER_YEAR,
                  arrived_day=w.day(), money=0.0,
                  goals=[{"text": rng.choice(["多存点钱", "交几个新朋友", "换份更好的工作", "去外面的世界看看"]), "kind": "growth"}])
        a.stage = "elder" if a.age >= 65 else "adult"
        a.pos = [round(x, 2), round(z, 2)]
        w.agents[aid] = a
        self.remove(c["id"], f"agent:{aid}", "身份升格")
        a.memory.add(w.t, a.backstory, 6, "reflection")
        w.bus.send({"type": "agent_added", "agent": a.public(w), "appearance": a.appearance})
        return {"ok": True, "id": aid, "name": a.name}

    # ------------------------------------------------------------ 协议 ----
    def view(self, name, args):
        if name == "stats":
            return self.stats
        return None

    def command(self, client, msg):
        if msg.get("type") == "citizen_promote":
            return self.promote(msg)
        return None
