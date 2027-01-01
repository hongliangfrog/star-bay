"""经济系统：所有资金流动都走 transfer()，定期对账保证守恒。

账户：
  居民现金 agent.money / 存款 agent.deposit / 贷款 agent.loan（负债，不计入资产）
  商家现金 business.cash
  镇财政 gov.treasury
  组织资金 org.cash
  外部世界 world.ext_balance —— 小镇与外界的一切往来（进货成本、出口收入、迁入者带来的钱）

守恒式：Σ居民现金 + Σ存款 + Σ商家 + 财政 + Σ组织 + 外部 - Σ贷款 + 银行准备金 = money_total（恒定）
银行把存款作为负债、贷款作为资产，由银行商家账户吸收利差。
"""
from __future__ import annotations

import logging

from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.economy")

DEFAULT_POLICIES = {
    "income_tax": 0.10,        # 工资所得税
    "sales_tax": 0.05,         # 消费税
    "min_wage": 100.0,         # 最低日薪
    "rent_multiplier": 1.0,    # 公租房租金系数
    "unemployment_benefit": 45.0,  # 失业救济（日）
    "startup_subsidy": 1500.0, # 创业补贴
    "deposit_rate": 0.0006,    # 存款日利率
    "loan_rate": 0.0012,       # 贷款日利率
    "public_wage_multiplier": 1.0,
    "night_noise_ban": 0.0,    # 夜间噪音管制（1=开启，酒吧提前打烊）
    "park_fund": 0.0,          # 公园建设基金（日拨款）
}

POLICY_META = {
    "income_tax": ("所得税率", 0.0, 0.35, "%"),
    "sales_tax": ("消费税率", 0.0, 0.2, "%"),
    "min_wage": ("最低日薪", 60.0, 220.0, "镇币"),
    "rent_multiplier": ("公租房租金系数", 0.5, 1.8, "倍"),
    "unemployment_benefit": ("失业救济", 0.0, 120.0, "镇币/天"),
    "startup_subsidy": ("创业补贴", 0.0, 5000.0, "镇币"),
    "deposit_rate": ("存款日利率", 0.0, 0.003, "%"),
    "loan_rate": ("贷款日利率", 0.0003, 0.005, "%"),
    "public_wage_multiplier": ("公职工资系数", 0.6, 1.6, "倍"),
    "night_noise_ban": ("夜间噪音管制", 0.0, 1.0, "开关"),
    "park_fund": ("公园建设基金", 0.0, 400.0, "镇币/天"),
}


class Economy:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    # ------------------------------------------------------------ 初始化 ----
    def setup(self) -> None:
        w = self.world
        for k, v in DEFAULT_POLICIES.items():
            w.gov["policies"].setdefault(k, v)
        w.gov["treasury"] = w.gov.get("treasury") or 30000.0
        w.money_total = self.measure()
        w.ext_balance = 0.0
        w.money_total = self.measure()

    # ------------------------------------------------------------ 账户 ----
    def _get(self, acc: str) -> float:
        w = self.world
        kind, _, key = acc.partition(":")
        if kind == "agent":
            return w.agents[key].money
        if kind == "biz":
            return w.businesses[key].cash
        if kind == "gov":
            return w.gov["treasury"]
        if kind == "org":
            return w.orgs[key].cash
        if kind == "ext":
            return w.ext_balance
        if kind == "cit":
            return self.sim.citizens.get_money(key)
        raise KeyError(acc)

    def _add(self, acc: str, v: float) -> None:
        w = self.world
        kind, _, key = acc.partition(":")
        if kind == "agent":
            w.agents[key].money += v
            w.agents[key].touch()
        elif kind == "biz":
            w.businesses[key].cash += v
        elif kind == "gov":
            w.gov["treasury"] += v
        elif kind == "org":
            w.orgs[key].cash += v
        elif kind == "ext":
            w.ext_balance += v
        elif kind == "cit":
            self.sim.citizens.add_money(key, v)
        else:
            raise KeyError(acc)

    def transfer(self, src: str, dst: str, amount: float, memo: str = "", allow_negative: bool = False) -> bool:
        """唯一的转账入口。src 余额不足且不允许透支时失败。外部账户可透支。"""
        amount = round(float(amount), 2)
        if amount <= 0:
            return amount == 0
        if not allow_negative and not src.startswith("ext") and self._get(src) < amount - 1e-6:
            return False
        self._add(src, -amount)
        self._add(dst, amount)
        c = self.world.counters
        c["tx_count"] = c.get("tx_count", 0) + 1
        c["tx_volume"] = c.get("tx_volume", 0.0) + amount
        return True

    def owner_account(self, bid: str) -> str:
        return f"biz:{bid}"

    def measure(self) -> float:
        """货币总量：现金 + 存款 + 商家 + 财政 + 组织 + 外部。

        存款只是居民现金换了个口袋；贷款是银行现金转给居民、同时记一笔负债（不改变货币量）。
        """
        w = self.world
        tot = sum(a.money + a.deposit for a in w.agents.values())
        tot += sum(b.cash for b in w.businesses.values())
        tot += w.gov["treasury"]
        tot += sum(o.cash for o in w.orgs.values())
        tot += w.ext_balance
        cs = getattr(self.sim, "citizens", None)
        if cs is not None:
            tot += cs.total_money()
        return round(tot, 2)

    def audit(self) -> tuple[bool, float]:
        w = self.world
        cur = self.measure()
        diff = round(cur - w.money_total, 2)
        ok = abs(diff) < 0.5
        if not ok:
            log.error("经济对账失败：差额 %.2f", diff)
        return ok, diff

    # ------------------------------------------------------------ 价格 ----
    def price(self, bid: str, key: str | None) -> float:
        if not key:
            return 0.0
        b = self.world.businesses.get(bid)
        if b is None:
            return 0.0
        p = b.prices.get(key)
        if p is None:
            return 0.0
        return round(p * (1 + self.world.policy("sales_tax")), 1)

    def purchase(self, agent, bid: str, price: float, label: str) -> bool:
        w = self.world
        if price <= 0:
            return True
        if agent.money < price and agent.deposit >= price - agent.money:
            self.withdraw(agent, price - agent.money + 20)
        biz = w.businesses.get(bid)
        if biz is None or biz.status != "open" or agent.money < price:
            return False
        tax = round(price - price / (1 + w.policy("sales_tax")), 2)
        net = round(price - tax, 2)
        if not self.transfer(f"agent:{agent.id}", f"biz:{bid}", net, label):
            return False
        if tax > 0:
            self.transfer(f"agent:{agent.id}", "gov", tax, "消费税", allow_negative=True)
        # 进货成本流向外部
        cost = round(net * biz.cost_ratio, 2)
        self.transfer(f"biz:{bid}", "ext", cost, "进货成本", allow_negative=True)
        biz.sales_today += net
        biz.customers_today += 1
        c = w.counters
        c["consumption"] = c.get("consumption", 0.0) + price
        return True

    # ------------------------------------------------------------ 银行 ----
    def deposit(self, agent, amount: float) -> None:
        amount = round(min(amount, agent.money), 2)
        if amount <= 0:
            return
        agent.money -= amount
        agent.deposit += amount
        agent.touch()

    def withdraw(self, agent, amount: float) -> None:
        amount = round(min(amount, agent.deposit), 2)
        if amount <= 0:
            return
        agent.deposit -= amount
        agent.money += amount

    def bank_visit(self, agent) -> None:
        w = self.world
        if agent.money > 1200:
            self.deposit(agent, agent.money - 600)
            agent.memory.add(w.t, "去银行存了一笔钱。", 2, "observation", place="bank")
        elif agent.money < 80 and agent.deposit > 100:
            self.withdraw(agent, min(agent.deposit, 400))
            agent.memory.add(w.t, "去银行取了点钱。", 2, "observation", place="bank")

    def lend(self, agent, amount: float, purpose: str) -> bool:
        """银行放贷：银行现金 → 居民现金，居民负债增加。"""
        w = self.world
        bank = w.businesses.get("bank")
        if bank is None or bank.cash < amount:
            return False
        if not self.transfer("biz:bank", f"agent:{agent.id}", amount, f"贷款：{purpose}"):
            return False
        agent.loan += amount
        w.bus.emit("loan", f"{agent.name}从星湾银行贷款 {amount:,.0f} 镇币用于{purpose}", [agent.id, self._bank_manager()], 5, "bank",
                   amount=amount)
        return True

    def repay(self, agent, amount: float) -> None:
        w = self.world
        amount = round(min(amount, agent.loan, agent.money), 2)
        if amount <= 0:
            return
        if self.transfer(f"agent:{agent.id}", "biz:bank", amount, "还贷"):
            agent.loan = round(agent.loan - amount, 2)
            if agent.loan <= 0.01:
                agent.loan = 0.0
                w.bus.emit("loan_repaid", f"{agent.name}还清了银行贷款", [agent.id], 3, "bank")

    def _bank_manager(self):
        for j in self.world.jobs.values():
            if j.building == "bank" and j.title == "银行经理":
                return j.holder
        return None

    # ------------------------------------------------------------ 投资 ----
    def investment_interest(self, investor, founder) -> bool:
        return ("wealth" in investor.ambition or "business" in investor.ambition) and investor.deposit > 5000 \
            and founder.skills.get("programming", 0) + founder.skills.get("business", 0) + founder.skills.get("management", 0) > 0.8

    def propose_investment(self, a, b) -> None:
        """谈生意谈成：投资人给创业者一笔种子资金，记为双方记忆，由 jobs 系统触发创业。"""
        w = self.world
        investor, founder = (a, b) if a.deposit > b.deposit else (b, a)
        if any(g.get("investor") for g in founder.goals) or founder.id in w.meta.get("funded", []):
            return
        if not self.investment_interest(investor, founder):
            return
        amt = round(min(investor.deposit * 0.12, 8000), -2)
        if amt < 1000:
            return
        self.withdraw(investor, amt)
        if not self.transfer(f"agent:{investor.id}", f"agent:{founder.id}", amt, "天使投资"):
            return
        investor.memory.add(w.t, f"我给{founder.name}投资了 {amt:,.0f} 镇币，希望能有回报。", 7, "event", [founder.id])
        founder.memory.add(w.t, f"{investor.name}给了我 {amt:,.0f} 镇币的投资！创业有希望了。", 8, "event", [investor.id])
        investor.r(founder.id).trust = clamp(investor.r(founder.id).trust + 10, 0, 100)
        founder.r(investor.id).affinity = clamp(founder.r(investor.id).affinity + 12, -100, 100)
        founder.goals.insert(0, {"text": "用投资把创业项目做起来", "kind": "business", "investor": investor.id})
        w.meta.setdefault("funded", []).append(founder.id)
        w.bus.emit("investment", f"{investor.name}向{founder.name}投资 {amt:,.0f} 镇币", [investor.id, founder.id], 7, amount=amt)

    # ------------------------------------------------------------ 每日结算 ----
    def daily(self) -> None:
        """每日 00:00 前后调用：发工资、收房租、利息、补贴、商家结算。"""
        w = self.world
        pol = w.gov["policies"]
        wage_total = 0.0
        # 1) 工资（按昨天实际出勤比例）
        for job in w.jobs.values():
            if not job.holder or job.holder not in w.agents:
                continue
            ag = w.agents[job.holder]
            if not ag.alive:
                continue
            if job.volunteer:
                continue
            from ..agents.brain import shift_minutes
            need = shift_minutes(job)
            worked = min(1.0, ag.work_min_today / max(1.0, need * 0.85))
            if worked < 0.05:
                ag.work_attendance = ag.work_attendance * 0.8
                continue
            ag.work_attendance = ag.work_attendance * 0.8 + worked * 0.2
            wage = max(job.wage, pol["min_wage"]) if not job.public else job.wage * pol["public_wage_multiplier"]
            if job.title == "老板":
                continue  # 老板拿利润
            wage = round(wage * worked, 2)
            src = "gov" if job.public else f"biz:{job.building}"
            if not self.transfer(src, f"agent:{ag.id}", wage, "工资"):
                # 商家发不出工资
                if not job.public:
                    w.businesses[job.building].loss_days += 1
                    ag.memory.add(w.t, f"{w.buildings[job.building].name}没发出工资。", 6, "event", place=job.building)
                continue
            tax = round(wage * pol["income_tax"], 2)
            self.transfer(f"agent:{ag.id}", "gov", tax, "所得税")
            wage_total += wage
        w.counters["wages"] = wage_total
        # 2) 商家其他收入：出口（科技公司）、广告（新闻站）、补贴（诊所）
        for biz in w.businesses.values():
            if biz.status != "open":
                continue
            workers = sum(1 for j in w.jobs.values() if j.building == biz.id and j.holder and w.agents.get(j.holder) and w.agents[j.holder].work_min_today > 60)
            if biz.export_per_worker:
                amt = biz.export_per_worker * workers * (0.8 + w.rng.random() * 0.4)
                self.transfer("ext", f"biz:{biz.id}", amt, "出口收入")
                biz.sales_today += amt
            if biz.ad_revenue:
                reach = sum(1 for n in w.news if w.t - n["t"] < 1440)
                amt = biz.ad_revenue * (0.6 + 0.2 * reach)
                self.transfer("ext", f"biz:{biz.id}", amt, "广告收入")
                biz.sales_today += amt
            if biz.gov_subsidy:
                self.transfer("gov", f"biz:{biz.id}", biz.gov_subsidy, "公共医疗补贴")
            # 固定成本（水电、维护）
            upkeep = 25 + 0.02 * max(0.0, biz.cash) ** 0.5 * 10
            self.transfer(f"biz:{biz.id}", "ext", upkeep, "运营成本", allow_negative=True)
        # 3) 房租（周一收一周）
        if clock.weekday(w.t) == 0:
            for ag in w.living():
                b = w.buildings.get(ag.home)
                if not b or b.rent <= 0 or b.owner in (ag.id,):
                    continue
                rent = round(b.rent * pol["rent_multiplier"] * ag.rent_share, 2)
                if ag.money < rent:
                    self.withdraw(ag, rent - ag.money + 10)
                dst = "gov" if b.owner == "gov" else (f"agent:{b.owner}" if b.owner in w.agents else "ext")
                if not self.transfer(f"agent:{ag.id}", dst, rent, "房租"):
                    ag.memory.add(w.t, "这周的房租交不起了……", 7, "event")
                    ag.needs["safety"] = clamp(ag.needs["safety"] - 25, 0, 100)
                    w.counters["rent_default"] = w.counters.get("rent_default", 0) + 1
        # 4) 失业救济
        for ag in w.adults():
            if ag.job is None and ag.age < 65 and ag.occupation not in ("学生", "退休") and ag.followers < 800:
                ag.unemployed_days += 1
                self.transfer("gov", f"agent:{ag.id}", pol["unemployment_benefit"], "失业救济")
            elif ag.job is None and ag.followers >= 800:
                # 自媒体：广告分成（外部）
                amt = ag.followers * 0.06 * (0.5 + w.rng.random())
                self.transfer("ext", f"agent:{ag.id}", amt, "广告分成")
            else:
                ag.unemployed_days = 0
        # 5) 利息
        interest_total = 0.0
        for ag in w.agents.values():
            if ag.deposit > 0:
                it = round(ag.deposit * pol["deposit_rate"], 2)
                if self.transfer("biz:bank", f"agent:{ag.id}", it, "存款利息", allow_negative=True):
                    # 利息以现金入账，随后存回
                    ag.money -= it
                    ag.deposit += it
                    interest_total += it
            if ag.loan > 0:
                it = round(ag.loan * pol["loan_rate"], 2)
                if ag.money >= it:
                    self.transfer(f"agent:{ag.id}", "biz:bank", it, "贷款利息")
                else:
                    ag.loan += it  # 利滚利：只增加负债，不产生货币
                # 每周尝试还本
                if clock.weekday(w.t) == 0 and ag.money > 800:
                    self.repay(ag, min(ag.loan, ag.money * 0.3))
        # 6) 财政日常支出（公园基金 → 外部承包商）
        if pol.get("park_fund", 0) > 0:
            self.transfer("gov", "ext", pol["park_fund"], "公园建设", allow_negative=False)
            w.meta["park_level"] = w.meta.get("park_level", 0.0) + pol["park_fund"] / 4000
        # 7) 老板利润分配
        for biz in w.businesses.values():
            if biz.status != "open":
                continue
            biz.revenue_hist.append(round(biz.sales_today, 1))
            biz.revenue_hist = biz.revenue_hist[-28:]
            profit_pool = biz.cash - self._reserve_need(biz)
            owner = biz.owner
            if owner in w.agents and w.agents[owner].alive and profit_pool > 200:
                take = round(profit_pool * 0.35, 2)
                self.transfer(f"biz:{biz.id}", f"agent:{owner}", take, "经营分红")
                tax = round(take * pol["income_tax"], 2)
                self.transfer(f"agent:{owner}", "gov", tax, "所得税")
            elif owner == "ext" and profit_pool > 3000:
                self.transfer(f"biz:{biz.id}", "ext", round(profit_pool * 0.2, 2), "外部股东分红")
            if biz.cash < 0:
                biz.loss_days += 1
            else:
                biz.loss_days = max(0, biz.loss_days - 1)
            biz.sales_week = sum(biz.revenue_hist[-7:])
            biz.sales_today = 0.0
            biz.customers_today = 0
        # 8) 居民存钱习惯
        for ag in w.living():
            if ag.money > 2500 and ag.p("C") > 0.5:
                self.deposit(ag, ag.money - 1500)
        # 9) 动态定价（每周）
        if clock.weekday(w.t) == 0:
            self.reprice()

    def _reserve_need(self, biz) -> float:
        w = self.world
        wages = sum(max(j.wage, w.policy("min_wage")) for j in w.jobs.values() if j.building == biz.id and j.holder)
        return wages * 7 + 800

    def reprice(self) -> None:
        w = self.world
        for biz in w.businesses.values():
            if not biz.prices or biz.status != "open":
                continue
            wk = biz.revenue_hist[-7:]
            if len(wk) < 5:
                continue
            avg = sum(wk) / len(wk)
            for k, p in list(biz.prices.items()):
                base = biz.base_prices.get(k, p)
                if avg < 60:
                    np_ = p * 0.95
                elif avg > 400:
                    np_ = p * 1.04
                else:
                    np_ = p
                biz.prices[k] = round(clamp(np_, base * 0.7, base * 1.6), 1)

    # ------------------------------------------------------------ 指标 ----
    def gini(self) -> float:
        vals = sorted(max(0.0, a.money + a.deposit - a.loan) for a in self.world.adults())
        n = len(vals)
        if n == 0 or sum(vals) == 0:
            return 0.0
        cum = 0.0
        for i, v in enumerate(vals, 1):
            cum += i * v
        return round((2 * cum) / (n * sum(vals)) - (n + 1) / n, 3)

    def price_index(self) -> float:
        tot, base = 0.0, 0.0
        for biz in self.world.businesses.values():
            for k, p in biz.prices.items():
                tot += p
                base += biz.base_prices.get(k, p)
        return round(tot / base * 100, 1) if base else 100.0
