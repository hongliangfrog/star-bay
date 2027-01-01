"""人口：恋爱关系演化、结婚、生育、成长衰老、疾病、迁入迁出、死亡。"""
from __future__ import annotations

import logging

from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.population")

SURNAMES = list("张李王刘陈杨黄赵吴周徐孙马朱胡郭何林罗高郑梁谢宋唐许韩冯邓曹彭曾萧田董潘袁蔡蒋余于杜叶程魏苏吕丁任沈姚卢姜崔钟谭陆汪范金石廖贾夏韦付方白邹孟熊秦邱江尹薛闫段雷侯龙史陶黎贺顾毛郝龚邵万钱严覃武戴莫孔向汤")
GIVEN_M = ["浩", "宇", "轩", "然", "泽", "博", "文", "杰", "涛", "明", "磊", "强", "鹏", "辰", "航", "晨阳", "子墨", "一凡", "思远", "嘉豪", "俊杰", "天佑", "志强", "建华"]
GIVEN_F = ["婷", "欣", "怡", "悦", "琳", "雪", "静", "佳", "诗涵", "梓萱", "雨桐", "可馨", "思琪", "晓雯", "若曦", "嘉怡", "婉清", "芷若", "安然", "一诺"]
MIGRANT_JOBS = [
    ("设计师", {"design": 0.7, "programming": 0.3}, ["画画", "潮流", "摄影"], {"business": 0.5, "fame": 0.4}),
    ("厨师", {"cooking": 0.8}, ["美食", "烘焙"], {"business": 0.7}),
    ("教师", {"teaching": 0.75, "writing": 0.5}, ["读书", "历史"], {"knowledge": 0.7}),
    ("工程师", {"programming": 0.75}, ["编程", "科幻小说", "独立游戏"], {"business": 0.5, "knowledge": 0.5}),
    ("护士", {"medicine": 0.65}, ["瑜伽", "园艺"], {"family": 0.6}),
    ("健身教练", {"sports": 0.8}, ["健身", "跑步"], {"fame": 0.4}),
    ("自由职业者", {"writing": 0.6, "media": 0.5}, ["咖啡", "旅行", "摄影"], {"fame": 0.5}),
    ("店员", {"business": 0.3}, ["音乐", "猫"], {"family": 0.5}),
]
TRAIT_POOL = ["乐观", "认真", "幽默", "害羞", "热心", "急躁", "细心", "倔强", "温和", "健谈", "务实", "浪漫", "好奇", "独立"]
COLORS = ["#e07a5f", "#3d405b", "#81b29a", "#f2cc8f", "#6d597a", "#b56576", "#457b9d", "#2a9d8f", "#e9c46a", "#264653", "#8ecae6", "#ffb703", "#adc178", "#9c89b8"]
HAIR = ["#1b1b1b", "#2b1d16", "#4a2c1d", "#6b3b1f", "#8d5b3a", "#c9a14a", "#3a2a20"]
SKIN = ["#f5d9c2", "#f2d2b6", "#ecc9ab", "#e7c3a3", "#dcb28f", "#c99a76"]


class Population:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    # ------------------------------------------------------------ 医疗 ----
    def treat(self, agent, bid) -> None:
        w = self.world
        docs = [w.agents[j.holder] for j in w.jobs.values() if j.building == bid and j.title == "医生" and j.holder in w.agents]
        on_duty = [d for d in docs if d.place == bid]
        skill = max((d.skills.get("medicine", 0.5) for d in on_duty), default=0.35)
        if agent.sick and w.rng.random() < 0.5 + skill * 0.5:
            agent.sick = False
            agent.memory.add(w.t, "看完医生，病好多了。", 4, "event", [d.id for d in on_duty[:1]], bid)
            for d in on_duty[:1]:
                agent.r(d.id).affinity = clamp(agent.r(d.id).affinity + 6, -100, 100)
                agent.r(d.id).trust = clamp(agent.r(d.id).trust + 5, 0, 100)
                d.memory.add(w.t, f"给{agent.name}看了病。", 3, "event", [agent.id], bid)
                d.reputation = clamp(d.reputation + 0.6, 0, 100)
        agent.health = clamp(agent.health + 15 + skill * 15, 0, 100)
        agent.touch()

    # ------------------------------------------------------------ 每日 ----
    def daily(self) -> None:
        w = self.world
        rng = w.rng
        day = w.day()
        flu = w.effect_active("epidemic")
        for a in list(w.living()):
            # 疾病
            p_sick = 0.006 + (0.05 if flu else 0) + max(0, (60 - a.health)) / 800 + (0.01 if clock.season(w.t) == 3 else 0)
            if not a.sick and rng.random() < p_sick:
                a.sick = True
                a.memory.add(w.t, "感觉身体不太舒服，好像生病了。", 5, "event")
                w.bus.emit("sick", f"{a.name}生病了", [a.id], 3)
                self.sim.media.create_info(f"{a.name}生病了", None, [a.id], -0.2, True)
            # 成长与衰老：每年（112 天）长一岁
            if (day - a.born_day) % clock.DAYS_PER_YEAR == 0 and day > a.born_day and day != a.arrived_day:
                a.age += 1
                if a.stage == "child" and a.age >= 18:
                    a.stage = "adult"
                    a.occupation = "待业"
                    w.bus.emit("grow_up", f"{a.name}成年了", [a.id], 6)
                elif a.stage == "adult" and a.age >= 65:
                    a.stage = "elder"
                    if a.job and not w.jobs[a.job].elected:
                        self.sim.jobs.quit(a, "到龄退休")
                    a.occupation = "退休"
                    w.bus.emit("retire", f"{a.name}退休了", [a.id], 5)
            # 死亡（高龄或健康极差）
            p_die = 0.0
            if a.age > 75:
                p_die += (a.age - 75) * 0.0008
            if a.health < 8:
                p_die += 0.08
            # 1.2 修复：主人公不会被人口系统「病逝」移出世界（以前闲置几天没钱挨饿、健康 < 8 时每天 8% 概率，
            # 之后 w.agents 里没有 player，各系统按 player 记账会 KeyError；test_venture_flow 偶发失败的根因）
            if rng.random() < p_die and not a.is_player:
                self.die(a, "病逝" if a.health < 8 else "寿终正寝")
                continue
            # 幸福度与迁出
            a.happiness = a.happiness * 0.7 + a.mood_score() * 0.3
            if a.happiness < 28:
                a.unhappy_days += 1
            else:
                a.unhappy_days = max(0, a.unhappy_days - 1)
            if a.unhappy_days > 10 and not a.partner and not a.children and rng.random() < 0.25 and not a.is_player:
                self.leave(a, "对小镇生活失去信心")
        self._romance_daily()
        self._births()
        self._immigration()

    # ------------------------------------------------------------ 婚恋 ----
    def _romance_daily(self) -> None:
        w = self.world
        for a in w.adults():
            for oid, rl in a.rel.items():
                o = w.agents.get(oid)
                if o is None or not o.alive or o.stage == "child":
                    continue
                if not a.romance_open or not o.romance_open or rl.kin or abs(a.age - o.age) > 15:
                    continue
                if a.partner and a.partner != oid:
                    rl.romance = clamp(rl.romance - 0.8, 0, 100)
                    continue
                # 熟悉 + 好感 → 爱慕缓慢增长
                if rl.familiarity > 30 and rl.affinity > 35 and a.gender != o.gender:
                    rl.romance = clamp(rl.romance + 0.35 + (rl.affinity - 35) / 100, 0, 100)
                elif rl.affinity < 10:
                    rl.romance = clamp(rl.romance - 0.6, 0, 100)
                # 分手
                if rl.status == "dating" and (rl.affinity < 0 or rl.romance < 25) and w.rng.random() < 0.3:
                    self.break_up(a, o)

    def break_up(self, a, b) -> None:
        w = self.world
        for x, y in ((a, b), (b, a)):
            rl = x.r(y.id)
            rl.status = "ex"
            rl.romance = clamp(rl.romance - 30, 0, 100)
            x.memory.add(w.t, f"我和{y.name}分手了。", 8, "event", [y.id])
            from ..agents.brain import nudge_emotion
            nudge_emotion(x, -0.5, 0.2, "难过")
        w.bus.emit("breakup", f"{a.name}和{b.name}分手了", [a.id, b.id], 7)
        self.sim.media.create_info(f"{a.name}和{b.name}分手了", None, [a.id, b.id], -0.4, True, seed_holders=[a.id, b.id])

    def marry(self, a, b) -> None:
        w = self.world
        for x, y in ((a, b), (b, a)):
            rl = x.r(y.id)
            rl.status = "married"
            rl.romance = clamp(rl.romance + 10, 0, 100)
            x.partner = y.id
            x.memory.add(w.t, f"我和{y.name}结婚了！", 10, "event", [y.id])
            from ..agents.brain import nudge_emotion
            nudge_emotion(x, 0.7, 0.5, "幸福")
        # 搬到一起：优先住独栋/较好的住所
        home = a.home if w.buildings.get(a.home) and w.buildings[a.home].kind == "house" else b.home or a.home
        for x in (a, b):
            x.home = home
            x.rent_share = 0.5
        w.bus.emit("marriage", f"{a.name}与{b.name}喜结连理", [a.id, b.id], 9, title=b.name)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{a.name}与{b.name}结婚"})
        self.sim.society.schedule_gathering("wedding", f"{a.name}和{b.name}的婚礼", "park",
                                            clock.next_time_of_day(w.t + clock.MIN_PER_DAY, 15.0), 150,
                                            hosts=[a.id, b.id], text=f"{a.name}和{b.name}在中央公园举办婚礼")

    def _births(self) -> None:
        w = self.world
        for a in w.adults():
            if a.gender != "女" or not a.partner or a.age > 42:
                continue
            p = w.agents.get(a.partner)
            if p is None or not p.alive:
                continue
            if any(w.agents.get(c) and w.agents[c].age < 2 for c in a.children):
                continue
            if w.rng.random() < 0.006 * (1 + a.r(p.id).romance / 100):
                self.birth(a, p)

    def birth(self, mother, father) -> None:
        w = self.world
        from ..agents.agent import Agent
        rng = w.rng
        gender = rng.choice(["男", "女"])
        surname = father.name[0]
        given = rng.choice(GIVEN_M if gender == "男" else GIVEN_F)
        name = surname + given
        aid = w.ids.next("a")
        pers = {k: round(clamp((mother.p(k) + father.p(k)) / 2 + rng.gauss(0, 0.15), 0.05, 0.95), 2) for k in "OCEAN"}
        baby = Agent(id=aid, name=name, age=0, gender=gender, occupation="婴儿", backstory=f"{father.name}和{mother.name}的孩子，生于星湾镇。",
                     personality=pers, values=[], skills={}, traits=[rng.choice(TRAIT_POOL)], interests=[],
                     appearance=self._child_appearance(mother, father), romance_open=False,
                     stance=(mother.stance + father.stance) / 2, home=mother.home, born_day=w.day(), arrived_day=w.day(),
                     stage="child", parents=[mother.id, father.id])
        baby.pos = list(mother.pos)
        baby.place = mother.place
        w.agents[aid] = baby
        for par in (mother, father):
            par.children.append(aid)
            baby.r(par.id).kin = "父亲" if par.gender == "男" else "母亲"
            baby.r(par.id).affinity = 90
            baby.r(par.id).familiarity = 90
            par.r(aid).kin = "儿子" if gender == "男" else "女儿"
            par.r(aid).affinity = 95
            par.r(aid).familiarity = 80
            par.memory.add(w.t, f"我们的孩子{name}出生了！", 10, "event", [aid])
            from ..agents.brain import nudge_emotion
            nudge_emotion(par, 0.7, 0.5, "幸福")
        w.bus.emit("birth", f"{father.name}和{mother.name}的孩子{name}出生了", [mother.id, father.id, aid], 9)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{name}出生"})
        w.bus.send({"type": "agent_added", "agent": baby.public(w), "appearance": baby.appearance})

    def _child_appearance(self, m, f) -> dict:
        rng = self.world.rng
        pa = m.appearance or {}
        pb = f.appearance or {}
        return {"skin": rng.choice([pa.get("skin", "#f2d2b6"), pb.get("skin", "#f2d2b6")]),
                "hair": rng.choice([pa.get("hair", "#2b1d16"), pb.get("hair", "#2b1d16")]),
                "hair_style": "short", "top": rng.choice(COLORS), "bottom": rng.choice(COLORS), "shoes": "#f0f0f0",
                "build": "slim", "height": 0.55, "accessory": "none"}

    # ------------------------------------------------------------ 迁移 ----
    def attractiveness(self) -> float:
        w = self.world
        st = w.stats[-1] if w.stats else {}
        vac = len(self.sim.jobs.vacancies())
        cap, used = self.sim.jobs.housing_capacity()
        score = (st.get("happiness", 55) - 50) / 30 + min(vac, 5) * 0.12 - st.get("unemployment", 0) * 2
        score += 0.3 if cap - used > 1 else -0.8
        score += w.meta.get("park_level", 0) * 0.1
        score += sum(1 for b in w.buildings.values() if b.built_day > 0 and b.status == "open") * 0.05
        return round(score, 2)

    def _immigration(self) -> None:
        w = self.world
        if len(w.living()) >= self.sim.cfg_max_agents:
            return
        att = self.attractiveness()
        w.meta["attractiveness"] = att
        cap, used = self.sim.jobs.housing_capacity()
        if cap - used <= 0:
            return
        p = 0.06 + max(0.0, att) * 0.12
        if w.rng.random() < p:
            self.spawn_migrant()

    def spawn_migrant(self, name: str | None = None, occupation: str | None = None) -> object | None:
        w = self.world
        from ..agents.agent import Agent
        rng = w.rng
        home = self.sim.jobs.find_home(None)
        if home is None:
            return None
        gender = rng.choice(["男", "女"])
        if name is None:
            used = {a.name for a in w.agents.values()}
            for _ in range(20):
                name = rng.choice(SURNAMES) + rng.choice(GIVEN_M if gender == "男" else GIVEN_F)
                if name not in used:
                    break
        occ, skills, interests, amb = rng.choice(MIGRANT_JOBS)
        if occupation:
            occ = occupation
        age = rng.randint(22, 45)
        pers = {k: round(rng.uniform(0.2, 0.85), 2) for k in "OCEAN"}
        traits = rng.sample(TRAIT_POOL, 2)
        aid = w.ids.next("a")
        money = round(rng.uniform(800, 3000), -1)
        deposit = round(rng.uniform(2000, 12000), -2)
        a = Agent(id=aid, name=name, age=age, gender=gender, occupation=occ,
                  backstory=f"从外地搬来星湾镇的{occ}，听说这里{rng.choice(['机会多', '生活节奏慢', '人情味浓', '房租便宜', '环境好'])}，想在这里重新开始。",
                  personality=pers, values=rng.sample(["自由", "家庭", "财富", "友情", "成长", "健康", "公平"], 3),
                  skills={k: round(v * rng.uniform(0.8, 1.1), 2) for k, v in skills.items()}, traits=traits,
                  interests=rng.sample(interests, min(2, len(interests))) + [rng.choice(["咖啡", "散步", "电影", "美食"])],
                  speech=rng.choice(["说话直来直去", "说话温和", "说话带点外地口音", "说话很快"]),
                  catchphrases=[rng.choice(["没问题！", "有意思。", "慢慢来嘛。", "真的吗？"])],
                  appearance={"skin": rng.choice(SKIN), "hair": rng.choice(HAIR),
                              "hair_style": rng.choice(["short", "long", "ponytail", "bun", "short"]),
                              "top": rng.choice(COLORS), "bottom": rng.choice(COLORS), "shoes": rng.choice(["#1c1c1c", "#f2f2f2", "#8a5a3c"]),
                              "build": rng.choice(["slim", "normal", "normal", "stout"]), "height": round(rng.uniform(0.94, 1.05), 2),
                              "accessory": rng.choice(["none", "none", "glasses", "backpack", "cap"])},
                  stance=round(rng.uniform(-0.6, 0.7), 2), ambition=dict(amb),
                  goals=[{"text": rng.choice(["在星湾镇找到一份好工作", "交到几个真心朋友", "攒钱买房", "开一家自己的小店"]), "kind": "growth"}],
                  money=0.0, deposit=0.0, home=home, born_day=w.day() - age * clock.DAYS_PER_YEAR, arrived_day=w.day())
        # 迁入者带来的钱来自外部
        w.agents[aid] = a
        self.sim.economy.transfer("ext", f"agent:{aid}", money, "迁入带来的积蓄")
        a.deposit = 0.0
        self.sim.economy.transfer("ext", f"agent:{aid}", deposit, "迁入带来的存款")
        self.sim.economy.deposit(a, deposit)
        b = w.buildings[home]
        a.pos = list(b.door)
        a.place = home
        a.memory.add(w.t, f"我搬到了星湾镇，住进了{b.name}。一切都是新的开始。", 8, "event", place=home)
        w.bus.emit("migration", f"{name}（{age}岁，{occ}）搬到了星湾镇", [aid], 7, home, title=name)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{name}迁入"})
        w.bus.send({"type": "agent_added", "agent": a.public(w), "appearance": a.appearance})
        self.sim.media.create_info(f"镇上新来了一个叫{name}的{occ}", None, [aid], 0.3, True)
        return a

    def leave(self, a, reason: str) -> None:
        w = self.world
        # 带走现金与存款（流向外部）
        eco = self.sim.economy
        eco.withdraw(a, a.deposit)
        if a.loan > 0:
            eco.repay(a, a.loan)
        eco.transfer(f"agent:{a.id}", "ext", a.money, "迁出带走")
        self._vacate(a)
        a.alive = False
        w.departed[a.id] = {"name": a.name, "reason": reason, "day": w.day()}
        w.bus.emit("departure", f"{a.name}离开了星湾镇（{reason}）", [a.id], 8, title=a.name)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{a.name}迁出"})
        w.bus.send({"type": "agent_removed", "id": a.id})
        self._remove(a)

    def die(self, a, reason: str) -> None:
        w = self.world
        eco = self.sim.economy
        eco.withdraw(a, a.deposit)
        heirs = [w.agents[x] for x in ([a.partner] if a.partner else []) + a.children if x in w.agents and w.agents[x].alive]
        if heirs and a.money > 0:
            share = round(a.money / len(heirs), 2)
            for h in heirs:
                eco.transfer(f"agent:{a.id}", f"agent:{h.id}", min(share, a.money), "遗产")
        if a.money > 0:
            eco.transfer(f"agent:{a.id}", "gov", a.money, "无人继承的遗产")
        self._vacate(a)
        a.alive = False
        w.departed[a.id] = {"name": a.name, "reason": reason, "day": w.day()}
        for o in w.living():
            rl = o.rel.get(a.id)
            if rl and (rl.affinity > 30 or rl.kin):
                o.memory.add(w.t, f"{a.name}去世了……", 9, "event", [a.id])
                from ..agents.brain import nudge_emotion
                nudge_emotion(o, -0.5, 0.1, "难过")
            if o.partner == a.id:
                o.partner = None
                o.rent_share = 1.0
        w.bus.emit("death", f"{a.name}{reason}，享年{a.age}岁", [a.id], 9, title=a.name)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{a.name}去世"})
        w.bus.send({"type": "agent_removed", "id": a.id})
        self._remove(a)

    def _vacate(self, a) -> None:
        w = self.world
        if a.job:
            self.sim.jobs.quit(a)
        if a.convo and a.convo in w.conversations:
            self.sim.dialogue._end(w.conversations[a.convo])
        for biz in w.businesses.values():
            if biz.owner == a.id:
                biz.owner = "ext"
        for b in w.buildings.values():
            if b.owner == a.id:
                b.owner = "ext"
        for o in w.orgs.values():
            if a.id in o.members:
                o.members.remove(a.id)

    def _remove(self, a) -> None:
        w = self.world
        # 余额应为 0（已转出）；为保持守恒，残余转给外部
        if abs(a.money) > 0.001 or abs(a.deposit) > 0.001:
            w.ext_balance += a.money + a.deposit
            a.money = 0.0
            a.deposit = 0.0
        w.agents.pop(a.id, None)
        for o in w.agents.values():
            o.rel.pop(a.id, None)
