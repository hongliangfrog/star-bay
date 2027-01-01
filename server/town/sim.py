"""模拟调度：把世界、智能体与各社会系统串起来，按游戏时间推进。"""
from __future__ import annotations

import asyncio
import glob
import hmac
import logging
from pathlib import Path

import yaml

from .agents import brain
from .agents.agent import Agent
from .agents.dialogue import DialogueSystem
from .content import Content
from .core.system import Registry, load_class
from .engine import clock
from .engine.util import clamp, dist
from .engine.world import World
from .llm.gateway import LLMGateway
from .llm.mock import MockLLM, address
from .llm.prompts import Prompts
from .systems.chronicle import Chronicle
from .systems.economy import Economy
from .systems.events import RandomEvents
from .systems.governance import Governance
from .systems.jobs import Jobs
from .systems.media import Media
from .systems.population import Population
from .systems.society import Society
from .services import build_services
from .systems.stats import Stats

log = logging.getLogger("town.sim")

MAX_SUBSTEP = 1.0   # 游戏分钟


class Simulation:
    def __init__(self, cfg, world: World, llm: LLMGateway):
        self.cfg = cfg
        self.world = world
        self.llm = llm
        self.prompts = Prompts(cfg.content_dir)
        self.mock = MockLLM(world)
        from .agents.dialogue_llm import DialogueDirector

        self.director = DialogueDirector(self)
        self.economy = Economy(self)
        self.jobs = Jobs(self)
        self.governance = Governance(self)
        self.media = Media(self)
        self.population = Population(self)
        self.society = Society(self)
        self.events = RandomEvents(self)
        self.chronicle = Chronicle(self)
        self.stats = Stats(self)
        self.dialogue = DialogueSystem(self)
        self.cfg_max_agents = 120
        self.citizens = None                 # v7：普通市民系统（citizens.py 注册时替换）
        self.cfg_pause_on_talk = True
        self.track = lambda *a, **k: None     # 成长系统加载后替换
        self.tasks: set[asyncio.Task] = set()
        self._last_hour = int(world.t // 60)
        self._last_day = clock.day_index(world.t)
        self.on_new_day = None   # 回调：app 用于每日存档
        self.player_sys = None
        # v2.0 框架：内容、服务、系统注册表
        self.content = Content(cfg.content_dir)
        self.services = build_services(self, self.content.world_cfg.get("services"))
        self.systems = Registry()
        # 1.2：冒险线停放——features.adventure=false 时不加载 adventure_systems 里的系统。
        # 它们的存档段原样留在 world.sections 里（save_sections 只覆盖已加载系统），打开开关后照常读回。
        wc = self.content.world_cfg
        parked = set() if (wc.get("features") or {}).get("adventure", True) else set(wc.get("adventure_systems") or [])
        for path in wc.get("systems", []):
            if path in parked:
                continue
            self.systems.add(load_class(path)(self))
        self.systems.check()
        world.bus.subscribe(self._dispatch_event)
        self._occ: dict[str, list] = {}
        self._occ_t = -1.0

    def _dispatch_event(self, ev) -> None:
        for s in self.systems:
            if ev.type in s.events:
                try:
                    s.on_event(ev)
                except Exception:
                    log.exception("系统 %s 处理事件 %s 失败", s.id, ev.type)

    def occupants(self, bid: str) -> list:
        """建筑 → 在场居民索引（每游戏分钟重建一次，替代全量扫描）。"""
        w = self.world
        if self._occ_t != w.t:
            occ: dict[str, list] = {}
            for a in w.agents.values():
                if a.alive and a.place and not a.path:
                    occ.setdefault(a.place, []).append(a)
            self._occ = occ
            self._occ_t = w.t
        return self._occ.get(bid, [])

    def _load_extra_facilities(self) -> None:
        w = self.world
        for spec in self.content.world_cfg.get("extra_facilities", []):
            if spec["id"] in w.buildings:
                continue
            b = w.add_facility(spec, self.content)
            biz = spec.get("business")
            if biz:
                from .engine.world import Business
                w.businesses[b.id] = Business(id=b.id, name=b.name, owner=b.owner or "ext", cash=float(biz.get("cash", 2000)),
                                              prices=dict(biz.get("prices", {})), base_prices=dict(biz.get("prices", {})),
                                              cost_ratio=float(biz.get("cost_ratio", 0.4)))
                for j in biz.get("jobs", []):
                    for _ in range(int(j.get("count", 1))):
                        self.jobs._add_job(b.id, j)

    def save_sections(self) -> None:
        w = self.world
        for s in self.systems:
            w.sections[s.id] = {"v": s.version, "data": s.save()}

    def load_sections(self) -> None:
        w = self.world
        for s in self.systems:
            sec = w.sections.get(s.id)
            if sec:
                try:
                    s.load(sec.get("data", {}), int(sec.get("v", 1)))
                except Exception:
                    log.exception("系统 %s 读档失败（使用默认值）", s.id)
            s.on_load()

    # ================================================================ 建世界 ====
    @classmethod
    def new(cls, cfg, llm) -> "Simulation":
        w = World(cfg.content_dir, cfg.seed)
        w.speed = cfg.start_speed
        w.load_map()
        sim = cls(cfg, w, llm)
        sim.jobs.setup()
        sim._load_extra_facilities()
        sim._load_residents()
        sim.economy.setup()
        sim.governance.setup()
        sim.society.setup()
        sim.events.update_weather()
        w.meta["created_day"] = 0
        sim.systems.call("setup")
        w.money_total = sim.economy.measure()
        w.bus.emit("genesis", f"{w.map.get('name', '小镇')}迎来了新的一天，{len(w.agents)}位居民开始了他们的生活", [], 8)
        w.history.append({"t": w.t, "day": 0, "text": "小镇诞生"})
        ok, diff = sim.economy.audit()
        log.info("新世界已创建：%d 位居民，%d 座建筑，货币总量 %.0f，种子 %d", len(w.agents), len(w.buildings), w.money_total, w.seed)
        return sim

    @classmethod
    def from_save(cls, cfg, llm, data: dict) -> "Simulation":
        from .persistence.migrations import migrate
        data = migrate(data)
        w = World.from_dict(data, cfg.content_dir)
        sim = cls(cfg, w, llm)
        sim._load_extra_facilities()
        sim.governance.setup()
        sim.society.setup()
        sim.load_sections()
        ok, diff = sim.economy.audit()
        log.info("读档完成：%s，%d 位居民（对账%s）", clock.full_str(w.t), len(w.living()), "正常" if ok else f"差额 {diff}")
        return sim

    def _load_residents(self) -> None:
        w = self.world
        files = sorted(glob.glob(str(Path(self.cfg.content_dir) / "agents" / "*.yaml")))
        relations = []
        for fp in files:
            with open(fp, encoding="utf-8") as f:
                doc = yaml.safe_load(f) or {}
            for r in doc.get("residents", []):
                self._add_resident(r)
            relations += doc.get("relations", [])
        for rel in relations:
            a, b = w.agents.get(rel["a"]), w.agents.get(rel["b"])
            if not a or not b:
                continue
            # kin_a：在 a 眼中 b 是谁；kin_b：在 b 眼中 a 是谁
            for x, y, key, kin_key, note_key in ((a, b, "a2b", "kin_a", "note_a"), (b, a, "b2a", "kin_b", "note_b")):
                vals = rel.get(key) or [0, 30, 10, 0]
                rl = x.r(y.id)
                rl.affinity, rl.trust, rl.familiarity, rl.romance = map(float, vals)
                if rel.get(kin_key):
                    rl.kin = rel[kin_key]
                if rel.get(note_key):
                    rl.note = rel[note_key]

    def _add_resident(self, r: dict) -> Agent:
        w = self.world
        a = Agent(
            id=r["id"], name=r["name"], age=int(r["age"]), gender=r.get("gender", "男"),
            occupation=r.get("occupation", ""), backstory=r.get("backstory", ""),
            personality={k: float(v) for k, v in (r.get("personality") or {}).items()},
            values=list(r.get("values", [])), skills={k: float(v) for k, v in (r.get("skills") or {}).items()},
            traits=list(r.get("traits", [])), speech=r.get("speech", ""), catchphrases=list(r.get("catchphrases", [])),
            interests=list(r.get("interests", [])), appearance=dict(r.get("appearance", {})),
            stance=float(r.get("stance", 0.0)), ambition=dict(r.get("ambition", {})),
            goals=[dict(g) for g in r.get("goals", [])], followers=int(r.get("followers", 0)),
            born_day=-int(r["age"]) * clock.DAYS_PER_YEAR,
        )
        a.stage = "elder" if a.age >= 65 else ("child" if a.age < 18 else "adult")
        a.money = float(r.get("money", 1000))
        a.deposit = float(r.get("deposit", 0))
        home = r.get("home")
        if home not in w.buildings:
            home = self.jobs.find_home(a)
        a.home = home
        if home and w.buildings[home].kind == "house":
            w.buildings[home].owner = a.id
        b = w.buildings.get(home)
        if b:
            a.pos = list(b.door)
            a.place = home
        # 需求的初始值略有差异
        for k in a.needs:
            a.needs[k] = clamp(60 + w.rng.random() * 30, 0, 100)
        w.agents[a.id] = a
        job = r.get("job")
        if job:
            bid, _, title = job.partition(":")
            self.jobs.assign(a, bid, title)
        a.memory.add(w.t, a.backstory, 6, "reflection")
        for g in a.goals:
            a.memory.add(w.t, f"我的目标：{g['text']}", 6, "reflection")
        return a

    # ================================================================ 推进 ====
    def advance(self, game_minutes: float) -> None:
        w = self.world
        remaining = game_minutes
        while remaining > 1e-6:
            dt = min(MAX_SUBSTEP, remaining)
            remaining -= dt
            w.t += dt
            self._step(dt)
            hr = int(w.t // 60)
            if hr != self._last_hour:
                self._last_hour = hr
                self._hourly()
            d = clock.day_index(w.t)
            if d != self._last_day:
                prev = self._last_day
                self._last_day = d
                self._daily(prev)

    def _step(self, dt: float) -> None:
        w = self.world
        day = w.day()
        h = clock.hour(w.t)
        for a in list(w.agents.values()):
            if not a.alive:
                continue
            brain.step_agent(self, a, dt)
            if a.plan_day != day and h >= 4 and (a.action or {}).get("type") != "sleep" and not a.is_player:
                brain.wake_up_plan(self, a)
        self.dialogue.tick()
        if self.player_sys is not None:
            self.player_sys.on_step()

    def _hourly(self) -> None:
        w = self.world
        self.systems.call("on_hour")
        for a in w.living():
            if a.memory.should_reflect() and (a.action or {}).get("type") != "sleep":
                self.reflect(a)
            if a.bubble is None and not a.convo and w.rng.random() < 0.12:
                self._think_bubble(a)
        self._maybe_major_decisions()

    def _daily(self, prev_day: int) -> None:
        w = self.world
        self.llm.new_day(w.day())
        self.systems.call("on_day")
        for a in w.agents.values():
            brain.new_day(self, a)
        st = self.stats.snapshot(prev_day)
        self.chronicle.daily(prev_day, st)
        ok, diff = self.economy.audit()
        log.info("—— %s ——  人口 %d  幸福度 %.0f  失业率 %.0f%%  GDP %.0f  财政 %.0f  对账%s",
                 clock.date_str(w.t), st["population"], st["happiness"], st["unemployment"] * 100, st["gdp"],
                 st["treasury"], "正常" if ok else f"异常 {diff:+.2f}")
        if self.on_new_day:
            try:
                self.on_new_day(prev_day)
            except Exception:
                log.exception("每日回调失败")

    # ================================================================ 心智 ====
    def _think_bubble(self, a) -> None:
        w = self.world
        act = (a.action or {}).get("type")
        if act == "sleep":
            a.bubble = {"text": "Zzz", "kind": "sleep", "until": w.t + 30}
        else:
            low = min(("hunger", "energy", "social", "fun"), key=lambda k: a.needs[k])
            if a.needs[low] < 30:
                a.bubble = {"text": {"hunger": "好饿…", "energy": "好困…", "social": "想找人聊聊", "fun": "好无聊"}[low],
                            "kind": "think", "until": w.t + 8}
            elif a.thought:
                a.bubble = {"text": a.thought[:24], "kind": "think", "until": w.t + 8}
            else:
                return
        a.touch()

    def reflect(self, a) -> None:
        w = self.world
        a.memory.mark_reflected()
        insights = self.mock.reflect(a)
        for s in insights:
            a.memory.add(w.t, s, 7, "reflection")
        if insights:
            a.thought = insights[0][:80]
            a.touch()
        if self.llm.available(w.speed):
            self._spawn(self._llm_reflect(a))

    def _maybe_major_decisions(self) -> None:
        """L3：低频重大决策（规则版）。LLM 可用时由 LLM 选择，规则兜底。"""
        w = self.world
        rng = w.rng
        for a in w.adults():
            if a.is_player or w.t - a.last_major_t < clock.MIN_PER_DAY * 2:
                continue
            if rng.random() > 0.02:
                continue
            a.last_major_t = w.t
            # 不满意工作 → 辞职
            job = w.jobs.get(a.job) if a.job else None
            if job and not job.elected and job.title != "老板" and not job.volunteer:
                sat = a.happiness + a.skill(job.skill) * 20 - (a.skill(job.skill) < 0.3) * 10
                if sat < 30 and a.deposit + a.money > 1500 and rng.random() < 0.4:
                    self.jobs.quit(a, "对工作不满意，主动辞职")
                    w.bus.emit("quit", f"{a.name}辞去了{w.buildings[job.building].name}的工作", [a.id], 6)
                    continue
            # 贫困 → 申请贷款
            if a.money + a.deposit < 60 and a.loan < 2000:
                if self.economy.lend(a, 800, "应急周转"):
                    a.memory.add(w.t, "手头太紧，去银行贷了一笔款。", 6, "event", place="bank")
                    continue
            # 政治野心 → 提案
            if a.ambition.get("politics", 0) + a.ambition.get("justice", 0) > 0.8 and rng.random() < 0.3:
                if not any(p["status"] == "voting" for p in w.gov["proposals"]):
                    self.governance.propose(a)

    # ================================================================ LLM ====
    def _spawn(self, coro) -> None:
        t = asyncio.ensure_future(coro)
        self.tasks.add(t)
        t.add_done_callback(self.tasks.discard)

    def persona(self, a) -> str:
        w = self.world
        job = w.jobs.get(a.job) if a.job else None
        p = a.personality
        big5 = f"开放{p.get('O', .5):.1f} 尽责{p.get('C', .5):.1f} 外向{p.get('E', .5):.1f} 宜人{p.get('A', .5):.1f} 神经质{p.get('N', .5):.1f}"
        goals = "；".join(g["text"] for g in a.goals[:3]) or "无"
        return (f"{a.name}，{a.age}岁，{a.gender}，{job.title if job else a.occupation or '待业'}。\n"
                f"人物小传：{a.backstory}\n性格：{'、'.join(a.traits)}（{big5}）\n价值观：{'、'.join(a.values)}\n"
                f"兴趣：{'、'.join(a.interests)}\n说话风格：{a.speech}\n口头禅：{' / '.join(a.catchphrases)}\n目标：{goals}")

    def rel_desc(self, a, b) -> str:
        rl = a.r(b.id)
        return (f"{a.name}眼中的{b.name}：{rl.tag}，好感{rl.affinity:.0f}/100，信任{rl.trust:.0f}/100，"
                f"熟悉{rl.familiarity:.0f}/100" + (f"，爱慕{rl.romance:.0f}/100" if rl.romance > 10 else "")
                + (f"，印象：{rl.note}" if rl.note else "") + f"；称呼对方为「{address(self.world, a, b)}」")

    def scene(self, a) -> str:
        w = self.world
        b = w.buildings.get(a.place) if a.place else None
        wk = {"sunny": "晴", "cloudy": "多云", "rain": "雨", "storm": "暴雨", "snow": "雪", "fog": "雾"}.get(w.weather.get("kind"), "晴")
        return f"{clock.full_str(w.t)}（{clock.part_of_day(w.t)}），天气{wk} {w.weather.get('temp', 18):.0f}℃，地点：{b.name if b else '街上'}"

    STEP_HINT = {
        "greet": {"open": "打招呼", "reply": "回应招呼"},
        "small": {"open": "聊聊天气、场所或工作等日常话题", "reply": "自然接话"},
        "goal": {"open": "聊起自己的目标「{goal}」", "reply": "对对方的目标表态"},
        "interest": {"open": "聊起自己的爱好「{interest}」", "reply": "回应对方的爱好话题"},
        "gossip": {"open": "把听说的消息告诉对方：「{info_text}」", "reply": "对这条消息做出反应（{known_hint}）"},
        "invite": {"open": "邀请对方{when}去{place_name}{act_label}", "reply": "{accept_hint}"},
        "compliment": {"open": "含蓄地夸奖对方，表达好感", "reply": "回应对方的夸奖"},
        "confess": {"open": "鼓起勇气向对方告白", "reply": "{accept_hint}（对告白）"},
        "propose": {"open": "向恋人求婚", "reply": "{accept_hint}（对求婚）"},
        "comfort": {"open": "注意到对方情绪低落，关心安慰", "reply": "回应对方的关心"},
        "argue": {"open": "表达不满，引发争执", "reply": "反驳对方", "soft": "缓和气氛，打个圆场"},
        "politics": {"open": "聊聊镇上的政治（镇长{mayor}、政策「{policy}」）", "reply": "表达你的真实立场（{stance_key}）"},
        "business": {"open": "聊投资或创业机会", "reply": "{interest_hint}"},
        "news": {"open": "聊今天的新闻「{headline}」", "reply": "发表看法"},
        "farewell": {"open": "结束话题，道别", "reply": "道别"},
    }

    def _step_hint(self, st: dict) -> str:
        tmpl = self.STEP_HINT.get(st["kind"], {}).get(st["role"], "自然说一句")
        kw = dict(st)
        kw["known_hint"] = "你已经听说过" if st.get("known") else "你第一次听说"
        kw["accept_hint"] = "接受" if st.get("accepted") else "婉拒"
        kw["interest_hint"] = "表示有兴趣，想深入谈" if st.get("interested") else "表示谨慎，暂不考虑"
        try:
            return tmpl.format(**kw)
        except (KeyError, IndexError):
            return tmpl

    # 1.2：后台大模型调用只给玩家看得见的居民（doc/产品收敛与升级计划 5.2）。
    # P0 实测：不加限制时一小时约 170 万 token，其中居民之间闲聊 39%、心智 22%，玩家深聊只占 3%。
    LLM_NEAR_M = 30.0

    def near_player(self, *agents, radius: float | None = None) -> bool:
        """有玩家且任一居民就是玩家、和玩家在同一建筑、或在 radius 米内。没有玩家时返回 False。"""
        ps = self.player_sys
        p = ps.player if ps else None
        if p is None:
            return False
        r = self.LLM_NEAR_M if radius is None else radius
        for a in agents:
            if a is None:
                continue
            if a.is_player or (a.place and a.place == p.place) or dist(a.pos, p.pos) <= r:
                return True
        return False

    async def llm_line(self, conv, idx: int) -> dict | None:
        w = self.world
        st = conv.steps[idx]
        sp = w.agents.get(conv.a if st["speaker"] == "a" else conv.b)
        ls = w.agents.get(conv.b if st["speaker"] == "a" else conv.a)
        if sp is None or ls is None:
            return None
        mems = sp.memory.retrieve(w.t, query=f"{ls.name} {st['kind']}", people=[ls.id], k=5)
        history = "\n".join(f"{ln['name']}：{ln['text']}" for ln in conv.lines[-8:]) or "（对话刚开始）"
        sys, user = self.prompts.render(
            "dialogue", persona=self.persona(sp), listener=f"{ls.name}，{ls.age}岁，{ls.occupation}。{'、'.join(ls.traits)}",
            relation=self.rel_desc(sp, ls), memories="\n".join(f"- {m.text}" for m in mems) or "- 无",
            scene=self.scene(sp), emotion=sp.emotion.get("label", "平静"), history=history,
            intent=self._step_hint(st), turn=idx + 1, max_turns=len(conv.steps), name=sp.name,
        )
        return await self.llm.chat_json(sys, user, "small", 300, 0.9,
                                        validate=lambda d: isinstance(d.get("utterance"), str) and 0 < len(d["utterance"]) <= 200)

    def request_llm_plan(self, a) -> None:
        if not self.llm.available(self.world.speed):
            return
        self._spawn(self._llm_plan(a))

    async def _llm_plan(self, a) -> None:
        w = self.world
        mems = a.memory.retrieve(w.t, query="今天 计划 约定 目标", k=6)
        job = w.jobs.get(a.job) if a.job else None
        places = "、".join(f"{b.id}({b.name})" for b in w.buildings.values() if b.status == "open")
        from .agents.actions import PLAN_ALIASES
        sys, user = self.prompts.render(
            "plan", persona=self.persona(a), scene=self.scene(a),
            work=f"{job.title}，{w.buildings[job.building].name}，{job.hours[0]}点-{job.hours[1]}点，今天{'上班' if brain.works_today(self, a) else '休息'}" if job else "无工作",
            commitments="；".join(f"{clock.full_str(c['t'])} 在{w.buildings[c['place']].name}和{w.name_of(c.get('with'))}{c.get('what', '')}" for c in a.commitments) or "无",
            memories="\n".join(f"- {m.text}" for m in mems) or "- 无", places=places,
            activities="、".join(sorted(set(PLAN_ALIASES.keys()))), template="\n".join(f"{p['start']:.1f}-{p['end']:.1f} {p['label']}" for p in a.plan),
        )
        data = await self.llm.chat_json(sys, user, "small", 700, 0.8, validate=lambda d: isinstance(d.get("plan"), list))
        if data and a.alive:
            brain.apply_llm_plan(self, a, data)

    async def _llm_reflect(self, a) -> None:
        w = self.world
        mems = a.memory.recent(25)
        sys, user = self.prompts.render("reflect", persona=self.persona(a),
                                        memories="\n".join(f"- [{clock.full_str(m.t)}] {m.text}" for m in mems))
        data = await self.llm.chat_json(sys, user, "large", 500, 0.7,
                                        validate=lambda d: isinstance(d.get("insights"), list))
        if not data or not a.alive:
            return
        for s in data["insights"][:3]:
            if isinstance(s, str) and s.strip():
                a.memory.add(w.t, s.strip()[:120], 8, "reflection")
        th = data.get("thought")
        if isinstance(th, str) and th:
            a.thought = th[:80]
            a.touch()
        # 可选：更新目标
        ng = data.get("new_goal")
        if isinstance(ng, str) and 2 < len(ng) < 40 and not any(g["text"] == ng for g in a.goals):
            a.goals = (a.goals + [{"text": ng, "kind": "personal"}])[-4:]

    def request_llm_speech(self, a, platform) -> None:
        if self.llm.available(self.world.speed):
            self._spawn(self._llm_speech(a, platform))

    async def _llm_speech(self, a, platform) -> None:
        w = self.world
        sys, user = self.prompts.render("speech", persona=self.persona(a), platform="；".join(p["title"] for p in platform),
                                        scene=self.scene(a), mayor=w.name_of(w.gov.get("mayor")))
        data = await self.llm.chat_json(sys, user, "large", 500, 0.9, validate=lambda d: isinstance(d.get("speech"), str))
        camp = w.gov.get("campaign")
        if data and camp and a.id in camp["speeches"]:
            camp["speeches"][a.id] = data["speech"][:400]

    def request_llm_news(self, rep, item, events) -> None:
        if self.llm.available(self.world.speed):
            self._spawn(self._llm_news(rep, item, events))

    async def _llm_news(self, rep, item, events) -> None:
        sys, user = self.prompts.render("news", persona=self.persona(rep), events="\n".join(f"- {e.text}" for e in events))
        data = await self.llm.chat_json(sys, user, "large", 700, 0.8,
                                        validate=lambda d: isinstance(d.get("title"), str) and isinstance(d.get("body"), str))
        if data:
            item["title"] = data["title"][:40]
            item["body"] = data["body"][:800]
            self.world.bus.send({"type": "news_update", "news": item})

    def request_llm_report(self, item, events) -> None:
        if self.llm.available(self.world.speed):
            self._spawn(self._llm_report(item, events))

    async def _llm_report(self, item, events) -> None:
        st = item.get("stats", {})
        sys, user = self.prompts.render("report", day=item["day"], events="\n".join(f"- {e.text}" for e in events) or "- 平静的一天",
                                        stats=f"人口{st.get('population')}，幸福度{st.get('happiness')}，失业率{st.get('unemployment', 0) * 100:.0f}%，GDP {st.get('gdp')}")
        data = await self.llm.chat_json(sys, user, "large", 800, 0.8, validate=lambda d: isinstance(d.get("body"), str))
        if data:
            item["body"] = data["body"][:1200]
            if isinstance(data.get("title"), str):
                item["title"] = data["title"][:40]
            self.world.bus.send({"type": "chronicle_update", "item": item})

    # ================================================================ 玩家 ====
    async def player_say(self, agent_id: str, text: str, player_name: str) -> None:
        w = self.world
        info = self.dialogue.player_say(agent_id, text, player_name)
        if info is None:
            return
        a = info["agent"]
        res = None
        if self.llm.available(w.speed):
            mems = a.memory.retrieve(w.t, query=text, k=6)
            sys, user = self.prompts.render("player", persona=self.persona(a), scene=self.scene(a),
                                            emotion=a.emotion.get("label", "平静"), memories="\n".join(f"- {m.text}" for m in mems),
                                            player=player_name, text=text)
            res = await self.llm.chat_json(sys, user, "small", 300, 0.9,
                                           validate=lambda d: isinstance(d.get("utterance"), str))
        if not res:
            res = self.mock.reply_player(a, text)
        reply = str(res["utterance"])[:200]
        a.bubble = {"text": reply, "kind": "say", "until": w.t + max(4, len(reply) * 0.12), "emotion": res.get("emotion", "平静")}
        a.memory.add(w.t, f"我回答{player_name}：「{reply[:50]}」", 3, "dialogue", ["player"])
        a.touch()
        w.bus.send({"type": "dialogue_line", "conv": "player", "speaker": a.id, "listener": "player", "name": a.name,
                    "to_name": player_name, "text": reply, "emotion": res.get("emotion", "平静"), "intent": "chat",
                    "t": w.t, "time": clock.clock_str(w.t)})

    # ================================================================ 上帝模式 ====
    def god(self, msg: dict) -> dict:
        w = self.world
        act = msg.get("action")
        if act == "trigger_event":
            ok = self.events.trigger(str(msg.get("id", "")))
            return {"ok": ok}
        if act == "random_event":
            ev = self.events.trigger_random()
            return {"ok": ev is not None}
        if act == "add_agent":
            a = self.population.spawn_migrant(name=(msg.get("name") or None), occupation=(msg.get("occupation") or None))
            return {"ok": a is not None, "id": a.id if a else None}
        if act == "remove_agent":
            a = w.agents.get(msg.get("id"))
            if not a or a.is_player:          # 1.2：主人公不能被观察台移出
                return {"ok": False}
            self.population.leave(a, "被神秘力量送离小镇")
            return {"ok": True}
        if act == "set_policy":
            return {"ok": self.governance.god_set(str(msg.get("key")), float(msg.get("value", 0)))}
        if act == "set_weather":
            kind = msg.get("kind")
            if kind not in ("sunny", "cloudy", "rain", "storm", "snow", "fog"):
                return {"ok": False}
            self.events.set_weather(kind, float(msg.get("hours", 6)))
            return {"ok": True}
        if act == "give_money":
            a = w.agents.get(msg.get("id"))
            amt = float(msg.get("amount", 0))
            if not a or not (0 < amt <= 100000):
                return {"ok": False}
            self.economy.transfer("ext", f"agent:{a.id}", amt, "天降横财")
            a.memory.add(w.t, f"我莫名其妙收到了 {amt:,.0f} 镇币！", 8, "event")
            w.bus.emit("god", f"{a.name}意外获得 {amt:,.0f} 镇币", [a.id], 6)
            return {"ok": True}
        if act == "oracle":
            a = w.agents.get(msg.get("id"))
            text = str(msg.get("text", "")).strip()[:120]
            if not a or not text:
                return {"ok": False}
            a.memory.add(w.t, f"我突然有了一个强烈的念头：{text}", 9, "reflection")
            a.thought = text
            if msg.get("as_goal"):
                a.goals.insert(0, {"text": text, "kind": "oracle"})
            a.touch()
            w.bus.emit("oracle", f"{a.name}心中涌起一个念头：{text}", [a.id], 5)
            return {"ok": True}
        if act == "director":
            self.events.director_enabled = bool(msg.get("enabled", True))
            return {"ok": True, "enabled": self.events.director_enabled}
        if act == "startup":
            a = w.agents.get(msg.get("id"))
            if not a:
                return {"ok": False}
            plot = next((pid for pid, pl in w.plots.items() if not pl.get("used_by")), None)
            if plot is None:
                return {"ok": False, "error": "没有空地了"}
            self.economy.transfer("ext", f"agent:{a.id}", 6000, "神秘投资")
            b = self.jobs.found(a, msg.get("blueprint", "startup"), plot)
            return {"ok": b is not None}
        if act == "festival":
            name = str(msg.get("name", "")).strip()[:12] or "欢乐节"
            place = msg.get("place") if msg.get("place") in w.buildings else "plaza"
            self.society.schedule_gathering("festival", name, place, w.t + 60, 180, text=f"{name}在{w.buildings[place].name}举行")
            return {"ok": True}
        return {"ok": False, "error": "未知指令"}

    def check_token(self, msg: dict) -> bool:
        if not self.cfg.token:
            return True
        tok = str(msg.get("token", ""))
        return hmac.compare_digest(tok.encode(), self.cfg.token.encode())

    # ================================================================ 视图 ====
    def relation_graph(self) -> dict:
        w = self.world
        nodes = [{"id": a.id, "name": a.name, "color": (a.appearance or {}).get("top", "#888"),
                  "job": a.public(w)["job"], "happiness": round(a.happiness)} for a in w.living()]
        edges = []
        ids = [a.id for a in w.living()]
        for i, x in enumerate(ids):
            for y in ids[i + 1:]:
                ra = w.agents[x].rel.get(y)
                rb = w.agents[y].rel.get(x)
                if not ra and not rb:
                    continue
                fam = max(ra.familiarity if ra else 0, rb.familiarity if rb else 0)
                if fam < 10 and not ((ra and ra.kin) or (rb and rb.kin)):
                    continue
                aff = ((ra.affinity if ra else 0) + (rb.affinity if rb else 0)) / 2
                tag = (ra.tag if ra else rb.tag)
                edges.append({"a": x, "b": y, "affinity": round(aff), "familiarity": round(fam), "tag": tag,
                              "romance": round(max(ra.romance if ra else 0, rb.romance if rb else 0))})
        return {"nodes": nodes, "edges": edges}

    def map_data(self) -> dict:
        w = self.world
        return {
            "name": w.map.get("name", "小镇"), "size": w.map.get("size", 400),
            "roads": w.all_roads(), "zones": w.map.get("zones", []),
            "districts": w.meta.get("districts", []),
            "buildings": [b.to_dict() for b in w.buildings.values()],
            "plots": list(w.plots.values()),
            "facility_types": self.content.public_types(),
        }

    def hello(self) -> dict:
        w = self.world
        return {
            "type": "hello", "version": 1, "server": "digital-town", "map": self.map_data(),
            "agents": [{**a.public(w), "appearance": a.appearance, "gender": a.gender} for a in w.living()],
            "time": self.time_info(), "weather": w.weather,
            "events": [e.to_dict() for e in list(w.bus.recent)[-80:]],
            "posts": self.media.feed(40), "news": w.news[-15:][::-1],
            "chronicle": w.chronicle[-1] if w.chronicle else None,
            "gov": {"mayor": w.gov.get("mayor"), "mayor_name": w.name_of(w.gov.get("mayor")),
                    "treasury": round(w.gov["treasury"]), "approval": w.gov.get("approval", 50)},
            "stats": w.stats[-1] if w.stats else None, "llm": self.llm.status(),
            "catalog": self.events.catalog(), "auth_required": bool(self.cfg.token),
            "director": self.events.director_enabled,
            "protocol": 2, "systems": [s.id for s in self.systems],
            "player": self.player_sys.player_id if self.player_sys else None,
            "cars": list(self.systems.get("vehicle").cars.values()) if self.systems.get("vehicle") else [],
            "vehicles": self.content.vehicles,
            "city": {"level": self.world.meta.get("city", {}).get("level", 1),
                     "era": (self.systems.get("evolution").view("era", {}) if self.systems.get("evolution") else None)},
        }

    def time_info(self) -> dict:
        w = self.world
        return {"t": round(w.t, 3), "clock": clock.clock_str(w.t), "date": clock.date_str(w.t), "day": clock.day_number(w.t),
                "hour": round(clock.hour(w.t), 3), "season": clock.season(w.t), "season_name": clock.SEASONS[clock.season(w.t)],
                "weekday": clock.weekday(w.t), "speed": w.speed, "paused": w.paused}

    async def shutdown(self) -> None:
        for t in list(self.tasks):
            t.cancel()
        if self.tasks:
            await asyncio.gather(*self.tasks, return_exceptions=True)
