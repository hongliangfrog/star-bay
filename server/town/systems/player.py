"""主人公（G1）：创建角色、位置上报与校验、交互执行、快进、玩家对话（选项式）、AI 主动找玩家、手机消息、日结算。

主人公就是一个 is_player=True 的 Agent。AI 居民对待他与对待其他居民完全一样。
主人公的移动在客户端计算，服务器只做速度校验与位置登记（移动权威见方案 3.1）。
"""
from __future__ import annotations

import logging
import math

from ..agents import brain
from ..agents.actions import ACTIONS
from ..agents.agent import Agent
from ..core.system import System
from ..engine import clock
from ..engine.util import clamp, dist
from ..llm.mock import address, pick

log = logging.getLogger("town.player")

MAX_SPEED = {"walk": 6.0, "run": 11.0, "drive": 30.0,     # 米 / 真实秒（校验上限，含容差）
             "bike": 10.0, "ebike": 14.0, "bus": 40.0, "taxi": 40.0,
             "parkour": 16.0, "glide": 14.0, "rush": 55.0}     # v13：跑酷 / 滑翔 / 挑战飞车
INTERACT_RANGE = 14.0
_DEBUG = __import__("os").getenv("TOWN_DEBUG") == "1"
TALK_RANGE = 8.0
FF_SPEED = 90.0            # 快进速度（游戏分钟 / 真实秒）

# 玩家对话的选项意图 → (标签, 好感变化, 熟悉度变化, 回应类别)
INTENTS = {
    "friendly": ("友好地聊聊", 3, 3, "warm"),
    "joke": ("开个玩笑", 2, 3, "joke"),
    "ask_about": ("问问TA最近怎么样", 2, 4, "share"),
    "ask_gossip": ("打听镇上的消息", 1, 2, "gossip"),
    "ask_goal": ("问问TA的梦想", 2, 4, "goal"),
    "compliment": ("夸夸TA", 3, 2, "flattered"),
    "flirt": ("暧昧地示好", 0, 2, "flirt"),
    "invite": ("约TA出去", 0, 2, "invite"),
    "help": ("问问有什么能帮忙的", 2, 3, "help"),
    "confess": ("表白", 0, 3, "confess"),
    "propose": ("求婚", 0, 3, "propose"),
    "argue": ("直接说出不满", -6, 2, "argue"),
    "bye": ("告辞", 0, 0, "bye"),
}

REPLIES = {
    "warm": {"warm": ["哈哈，跟你聊天真舒服。", "对啊，我也这么想！", "你今天心情不错嘛。"],
             "neutral": ["嗯，是啊。", "还行吧，你呢？", "嗯嗯。"],
             "cold": ["……嗯。", "我还有事。", "你有什么事吗？"]},
    "joke": {"warm": ["哈哈哈哈，你太逗了！", "噗——你怎么想到的！"], "neutral": ["呵呵，还挺有意思。", "……这个笑话有点冷。"],
             "cold": ["不好笑。", "你是不是很闲？"]},
    "flattered": {"warm": ["哎呀，被你说得都不好意思了。", "真的吗？谢谢你！"], "neutral": ["谢谢。", "过奖了。"], "cold": ["少来这套。", "你想干嘛？"]},
    "flirt": {"warm": ["……你这人真是的。", "你这么说，我会当真的哦。"], "neutral": ["啊？你说什么呢。", "别开玩笑了。"], "cold": ["请你正经一点。", "你离我远点。"]},
    "argue": {"warm": ["我没想到你会这么想……我们好好谈谈吧。", "是我哪里做得不好吗？"],
              "neutral": ["你这是什么意思？", "我不接受你这种说法。"], "cold": ["你算老几？", "要吵架是吧？来啊！"]},
    "bye": {"warm": ["好，回头见！", "下次再聊~"], "neutral": ["嗯，再见。"], "cold": ["嗯。"]},
}

SMALLTALK_SHARE = ["最近挺忙的，{work}。", "还行吧，就是{mood}。", "说实话，{goal}，不过还差得远。"]


class PlayerSystem(System):
    id, order, version = "player", 90, 1

    def __init__(self, sim):
        super().__init__(sim)
        self.player_id: str | None = None
        self.ff_until: float = 0.0
        self.ff_prev_speed: float = 1.0
        self.day_log: list = []        # 今日小结素材
        self.inbox: list = []          # 手机消息
        self.requests: dict = {}       # AI 发起的请求 id -> {...}
        self.dialogue: dict | None = None
        self.last_pos_real: float = 0.0
        sim.player_sys = self

    # ------------------------------------------------------------ 存档 ----
    def save(self):
        return {"player_id": self.player_id, "inbox": self.inbox[-100:], "day_log": self.day_log[-50:],
                "requests": {k: v for k, v in self.requests.items() if not v.get("done")}}

    def load(self, data, version):
        self.player_id = data.get("player_id")
        self.inbox = data.get("inbox", [])
        self.day_log = data.get("day_log", [])
        self.requests = data.get("requests", {})

    @property
    def player(self) -> Agent | None:
        return self.world.agents.get(self.player_id) if self.player_id else None

    # ------------------------------------------------------------ 创建角色 ----
    def create(self, msg: dict) -> dict:
        w = self.world
        if self.player is not None:
            return {"ok": True, "id": self.player_id, "existing": True}
        bgs = self.sim.content.backgrounds
        bg = bgs.get(str(msg.get("background", "graduate"))) or next(iter(bgs.values()), {})
        name = str(msg.get("name") or "林小舟").strip()[:8] or "林小舟"
        gender = "女" if msg.get("gender") == "女" else "男"
        age = int(clamp(int(msg.get("age") or 26), 18, 60))
        look = msg.get("appearance") or {}
        appearance = {"skin": look.get("skin", "#f2d2b6"), "hair": look.get("hair", "#2b1d16"),
                      "hair_style": look.get("hair_style", "short" if gender == "男" else "long"),
                      "top": look.get("top", "#4fb3bf"), "bottom": look.get("bottom", "#2f3b4a"),
                      "shoes": look.get("shoes", "#f2f2f2"), "build": look.get("build", "normal"),
                      "height": float(look.get("height", 1.0)), "accessory": look.get("accessory", "none")}
        home = bg.get("home")
        if home not in w.buildings or w.buildings[home].status != "open":
            home = self.sim.jobs.find_home(None)
        a = Agent(id="player", name=name, age=age, gender=gender, occupation="新居民",
                  backstory=bg.get("desc", "新搬来星湾镇的居民。"),
                  personality={"O": 0.6, "C": 0.6, "E": 0.6, "A": 0.6, "N": 0.4},
                  skills=dict(bg.get("skills", {})), traits=["新来的"], interests=["散步", "咖啡"],
                  appearance=appearance, home=home, is_player=True, born_day=w.day() - age * clock.DAYS_PER_YEAR,
                  arrived_day=w.day())
        b = w.buildings.get(home)
        if b:
            a.pos = list(b.door)
            a.place = home
            if b.kind == "house" and b.owner in ("gov", "ext", None):
                b.owner = a.id
        w.agents[a.id] = a
        self.player_id = a.id
        eco = self.sim.economy
        eco.transfer("ext", f"agent:{a.id}", float(bg.get("money", 1500)), "带来的积蓄")
        dep = float(bg.get("deposit", 0))
        if dep > 0:
            eco.transfer("ext", f"agent:{a.id}", dep, "带来的存款")
            eco.deposit(a, dep)
        job = bg.get("job")
        if job:
            bid, _, title = job.partition(":")
            self.sim.jobs.assign(a, bid, title)
            a.occupation = title
        # 预设人际
        for aid, (aff, fam) in (bg.get("friends") or {}).items():
            o = w.agents.get(aid)
            if not o:
                continue
            for x, y in ((a, o), (o, a)):
                rl = x.r(y.id)
                rl.affinity, rl.familiarity = float(aff), float(fam)
        # 车
        vs = self.sim.systems.get("vehicle")
        if bg.get("car") and vs:
            vs.give_car(a, bg["car"], free=True)
        # 孩子（单亲家长背景）
        if bg.get("child"):
            self._spawn_child(a, int(bg["child"].get("age", 5)))
        a.memory.add(w.t, f"我搬到了星湾镇，住在{b.name if b else '镇上'}。新的生活开始了。", 8, "event")
        w.bus.emit("player.arrived", f"{name}搬到了星湾镇", [a.id], 7, home)
        self.sim.media.create_info(f"镇上新来了一个叫{name}的人", None, [a.id], 0.3, True,
                                   seed_holders=[x.id for x in w.living() if x.home == home and x.id != a.id][:2])
        w.bus.send({"type": "agent_added", "agent": a.public(w), "appearance": a.appearance})
        hs = self.sim.systems.get("household")
        if hs:
            hs.rebuild()
        self.message(None, a, "欢迎来到星湾镇！打开手机可以查看地图、消息和日程。靠近人或物品按 E 互动。", sender_name="星湾政务")
        story = getattr(self.sim, "story", None)
        if story is not None:
            story.advance()
        return {"ok": True, "id": a.id}

    def _spawn_child(self, parent, age: int):
        w = self.world
        from ..agents.agent import Agent as A
        rng = w.rng
        g = rng.choice(["男", "女"])
        cid = w.ids.next("a")
        c = A(id=cid, name=parent.name[0] + rng.choice(["小宝", "朵朵", "乐乐", "果果", "豆豆"]), age=age, gender=g,
              occupation="幼儿园小朋友", backstory=f"{parent.name}的孩子。", home=parent.home, stage="child",
              personality={k: round(rng.uniform(0.3, 0.8), 2) for k in "OCEAN"}, romance_open=False,
              appearance={"skin": parent.appearance.get("skin"), "hair": parent.appearance.get("hair"), "hair_style": "short",
                          "top": "#f2b84a", "bottom": "#5a7fd9", "shoes": "#f0f0f0", "build": "slim", "height": 0.6},
              born_day=w.day() - age * clock.DAYS_PER_YEAR, arrived_day=w.day(), parents=[parent.id],
              interests=["玩具", "画画"])
        c.pos = list(parent.pos)
        c.place = parent.place
        w.agents[cid] = c
        parent.children.append(cid)
        c.r(parent.id).kin = "爸爸" if parent.gender == "男" else "妈妈"
        c.r(parent.id).affinity = 85
        c.r(parent.id).familiarity = 95
        parent.r(cid).kin = "儿子" if g == "男" else "女儿"
        parent.r(cid).affinity = 95
        parent.r(cid).familiarity = 95
        w.bus.send({"type": "agent_added", "agent": c.public(w), "appearance": c.appearance})

    # ------------------------------------------------------------ 位置 ----
    def update_pos(self, msg: dict, real_now: float) -> None:
        a = self.player
        if a is None:
            return
        w = self.world
        try:
            x, z = float(msg["pos"][0]), float(msg["pos"][1])
        except (KeyError, TypeError, ValueError, IndexError):
            return
        mode = str(msg.get("mode", "walk"))
        if mode not in MAX_SPEED:
            mode = "walk"
        dt = max(0.05, real_now - self.last_pos_real) if self.last_pos_real else 1.0
        self.last_pos_real = real_now
        d = math.hypot(x - a.pos[0], z - a.pos[1])
        # 1.2：自动试玩（TOWN_DEBUG=1）的瞬移不做超速校验；正常游戏照常校验
        if d > MAX_SPEED[mode] * dt * 1.6 + 3.0 and d < 900 and not (_DEBUG and msg.get("debug_tp")):
            # 超速：不接受，下发纠正
            w.bus.send({"type": "player_correct", "pos": a.pos})
            return
        prev = list(a.pos)
        a.pos = [round(x, 2), round(z, 2)]
        a.heading = float(msg.get("heading", a.heading))
        st = a.ext.setdefault("player", {})
        if mode == "drive" and st.get("mode") == "drive":
            st["driven_m"] = st.get("driven_m", 0.0) + d
        st["mode"] = mode
        st["anim"] = str(msg.get("anim", "walk" if d > 0.05 else "idle"))
        # 所在建筑：靠近门口或在户外设施范围内
        a.place = self._place_at(x, z)
        a.path = []
        a.touch()
        pg = self.sim.systems.get("progress")
        if pg is not None and mode in ("walk", "run"):
            pg.on_player_pos(a.pos)
        story = getattr(self.sim, "story", None)
        if story is not None and int(real_now * 2) % 4 == 0:
            story.check_pos()

        if dist(prev, a.pos) > 0.5 and not a.convo:
            a.action = {"type": "move", "label": "开车中" if mode == "drive" else "散步中", "anim": st["anim"], "until": w.t + 5}

    def _place_at(self, x: float, z: float) -> str | None:
        best, bd = None, 1e9
        for b in self.world.buildings.values():
            if b.status == "construction":
                continue
            inside = abs(x - b.x) <= b.w / 2 + 1 and abs(z - b.z) <= b.d / 2 + 1
            dd = dist((x, z), b.door)
            if inside or dd < 7:
                if dd < bd:
                    best, bd = b.id, dd
        return best

    # ------------------------------------------------------------ 交互 ----
    def interactions_at(self, bid: str) -> list[dict]:
        """某设施可用的交互（客户端靠近时拉取）。"""
        w = self.world
        a = self.player
        b = w.buildings.get(bid)
        if b is None or a is None:
            return []
        spec = self.sim.content.ftype(b.kind)
        out = []
        for it in spec.get("interactions", []):
            if it.get("home_only") and b.id != a.home:
                continue
            if it.get("action") in ("swim", "sunbathe") and b.id != a.home:
                continue
            act = it.get("action")
            price = 0.0
            ad = ACTIONS.get(act)
            if ad and ad.price:
                price = self.sim.economy.price(bid, ad.price)
            ok = b.is_open(w.t) or it.get("home_only") or act in ("park_here", "buy_house", "metro", "train")
            out.append({"id": it["id"], "label": it["label"], "action": act, "price": price, "open": bool(ok),
                        "minutes": (sum(ad.minutes) / 2) if ad else 0})
        # 通用：工作（在自己的工作地点）
        job = w.jobs.get(a.job) if a.job else None
        if job and job.building == bid and not any(o["action"] == "work" for o in out):
            out.insert(0, {"id": "work", "label": f"上班（{job.title}）", "action": "work", "price": 0, "open": True, "minutes": 240})
        # 自己家：家务 / 陪孩子
        if bid == a.home:
            out.append({"id": "chores", "label": "做家务", "action": "chores", "price": 0, "open": True, "minutes": 45})
            if any(w.agents.get(c) and w.agents[c].stage == "child" for c in a.children):
                out.append({"id": "play_kid", "label": "陪孩子玩", "action": "play_kid", "price": 0, "open": True, "minutes": 45})
        # v82：零工入口（§5.3）——该建筑类型有可接零工时追加“打零工”
        gs = self.sim.systems.get("gigs")
        if gs is not None and b is not None and any(b.kind in (g.get("at") or []) for g in gs.gigs):
            out.append({"id": "gig", "label": "🧰 打零工", "action": "gig", "price": 0, "open": True, "minutes": 0})
        return out

    def interact(self, msg: dict) -> dict:
        w = self.world
        a = self.player
        if a is None:
            return {"ok": False, "error": "还没有创建角色"}
        bid = str(msg.get("target", ""))
        iid = str(msg.get("interaction", ""))
        b = w.buildings.get(bid)
        if b is None:
            return {"ok": False, "error": "目标不存在"}
        if dist(a.pos, b.door) > INTERACT_RANGE + max(b.w, b.d) / 2:
            return {"ok": False, "error": "离得太远了"}
        opts = {o["id"]: o for o in self.interactions_at(bid)}
        it = opts.get(iid)
        if it is None:
            return {"ok": False, "error": "这里不能这么做"}
        if not it["open"]:
            return {"ok": False, "error": f"{b.name}现在没开门"}
        act = it["action"]
        a.place = bid
        # 特殊交互
        if act == "buy":
            return self._buy(a, b, str(msg.get("item", "")))
        if act == "apply_job":
            return self._apply_job(a, b)
        if act == "bank_deposit":
            amt = float(msg.get("amount") or max(0, a.money - 200))
            self.sim.economy.deposit(a, amt)
            return {"ok": True, "text": f"存入 {amt:.0f} 镇币", "minutes": 5}
        if act == "bank_withdraw":
            amt = float(msg.get("amount") or 500)
            self.sim.economy.withdraw(a, amt)
            return {"ok": True, "text": f"取出 {amt:.0f} 镇币", "minutes": 5}
        if act == "park_here":
            vs = self.sim.systems.get("vehicle")
            res = vs.park(a, bid, a.pos) if vs else {"ok": False}
            return {**res, "text": f"停好车了，停车费 {res.get('fee', 0):.0f}" if res.get("ok") else res.get("error", "")}
        if act == "buy_house":
            return self._buy_house(a, b)
        if act == "family":
            return {"ok": True, "open_panel": "household"}
        if act in ("metro", "train"):
            return {"ok": True, "open_panel": act}
        if act == "gig":       # v82：打开零工面板（§5.3）
            return {"ok": True, "open_panel": "gig"}
        if act == "furniture":  # v82：买家具交互→打开「我的家」面板（购买+摆放，§5.4/§5.6）
            return {"ok": True, "open_panel": "home"}
        if act == "chores":
            hs = self.sim.systems.get("household")
            if hs:
                hs.do_chore(a)
            return self._run(a, "chores", bid, "做完家务，家里干净多了。")
        if act == "play_kid":
            hs = self.sim.systems.get("household")
            names = hs.play_with_kid(a) if hs else []
            return self._run(a, "play_kid", bid, f"陪{'、'.join(names) or '孩子'}玩得很开心。")
        if act == "refuel":
            vs = self.sim.systems.get("vehicle")
            cost = vs.refuel(a) if vs else 0
            return self._run(a, "refuel", bid, f"加满了，花了 {cost:.0f} 镇币。")
        if act == "work":
            job = w.jobs.get(a.job) if a.job else None
            if not job or job.building != bid:
                return {"ok": False, "error": "你不在这里工作"}
            style = str(msg.get("style", "focus"))
            return self._work(a, job, style)
        if act not in ACTIONS:
            return {"ok": False, "error": "未知行动"}
        return self._run(a, act, bid)

    def _run(self, a, act: str, bid: str, text: str = "") -> dict:
        """执行白名单行动（走服务器结算：付费、需求、记忆），并快进到结束。"""
        w = self.world
        ad = ACTIONS[act]
        pending = {"type": act, "label": ad.label, "building": bid, "minutes": w.rng.uniform(*ad.minutes), "anim": ad.anim}
        if act == "sleep":
            wake = clock.next_time_of_day(w.t, 7.0)
            pending["minutes"] = clamp(wake - w.t, 30, 11 * 60)
        money0 = a.money
        a.path = []
        brain.begin(self.sim, a, pending)
        if a.action is None:
            return {"ok": False, "error": "没能完成（可能钱不够或没开门）"}
        cost = round(money0 - a.money, 1)
        mins = a.action["until"] - w.t
        self.fast_forward(mins)
        self.log(f"{ad.label}（{w.buildings[bid].name}）")
        self.sim.track(f"act:{act}", bid=bid)     # v11：剧情 / 任务可用 act:sleep 等作为目标
        return {"ok": True, "text": text or f"{ad.label}。" + (f"花费 {cost:.0f} 镇币。" if cost > 0 else ""),
                "minutes": round(mins), "cost": cost, "action": act}

    def _work(self, a, job, style: str) -> dict:
        w = self.world
        from ..agents.brain import shift_minutes
        left = max(30.0, shift_minutes(job) - a.work_min_today)
        mins = min(left, 240.0)
        pending = {"type": "work", "label": f"{job.title}·工作中", "building": job.building, "minutes": mins, "anim": "work", "style": style}
        brain.begin(self.sim, a, pending)
        # 工作态度的影响
        colleagues = [w.agents[j.holder] for j in w.jobs.values() if j.building == job.building and j.holder and j.holder != a.id and j.holder in w.agents]
        if style == "slack":
            a.work_min_today -= mins * 0.4
            a.adjust_need("fun", 15)
            for c in colleagues:
                c.r(a.id).familiarity = clamp(c.r(a.id).familiarity + 3, 0, 100)
                c.r(a.id).affinity = clamp(c.r(a.id).affinity + 2, -100, 100)
            note = "摸了会儿鱼，和同事聊得挺开心。"
        elif style == "social":
            for c in colleagues:
                c.r(a.id).familiarity = clamp(c.r(a.id).familiarity + 5, 0, 100)
                c.r(a.id).affinity = clamp(c.r(a.id).affinity + 3, -100, 100)
            note = "一边工作一边和同事搞好关系。"
        else:
            a.reputation = clamp(a.reputation + 0.5, 0, 100)
            if job.skill:
                a.skills[job.skill] = round(clamp(a.skills.get(job.skill, 0.2) + 0.006, 0, 1), 4)
            a.adjust_need("energy", -8)
            note = "专注工作，效率很高。"
        # 升职：出勤 + 技能 + 声望
        prog = a.ext.setdefault("player", {}).setdefault("career", {"xp": 0.0, "level": 1})
        prog["xp"] += mins / 60 * (1.5 if style == "focus" else 0.6)
        if prog["xp"] >= 30 * prog["level"]:
            prog["xp"] = 0
            prog["level"] += 1
            job.wage = round(job.wage * 1.12, 0)
            w.bus.emit("player.promoted", f"{a.name}升职了（{job.title} Lv.{prog['level']}）", [a.id], 6, job.building)
            note += f" 🎉 升职了！日薪提高到 {job.wage:.0f}。"
        self.fast_forward(mins)
        self.log(f"上班 {mins / 60:.1f} 小时")
        self.sim.track("work")
        return {"ok": True, "text": note, "minutes": round(mins)}

    def _buy(self, a, b, item: str) -> dict:
        w = self.world
        spec = self.sim.content.ftype(b.kind)
        if b.kind == "car_dealer":
            vs = self.sim.systems.get("vehicle")
            model = item or "compact"
            if vs is None or model not in self.sim.content.vehicles:
                return {"ok": False, "error": "没有这款车", "catalog": list(self.sim.content.vehicles.values())}
            if vs.car_of(a.id):
                return {"ok": False, "error": "你已经有车了"}
            car = vs.give_car(a, model)
            return {"ok": bool(car), "text": f"买下了{self.sim.content.vehicles[model]['name']}！" if car else "钱不够"}
        goods = spec.get("goods", [])
        if not item:
            return {"ok": True, "catalog": [{**self.sim.content.goods[g], "price": self._good_price(b, g)} for g in goods if g in self.sim.content.goods]}
        if item not in goods:
            return {"ok": False, "error": "这里没有卖这个"}
        price = self._good_price(b, item)
        if not self.sim.economy.purchase(a, b.id, price, f"买{self.sim.content.goods[item]['name']}"):
            return {"ok": False, "error": "钱不够"}
        self.sim.track("buy")
        inv = a.ext.setdefault("inventory", {})
        g = self.sim.content.goods[item]
        if g.get("use", {}).get("pantry"):
            a.pantry = min(10, a.pantry + int(g["use"]["pantry"]))
        else:
            inv[item] = inv.get(item, 0) + 1
        a.touch()
        return {"ok": True, "text": f"买了{g['name']}，{price:.0f} 镇币。", "minutes": 5}

    def _good_price(self, b, item: str) -> float:
        biz = self.world.businesses.get(b.id)
        base = float(self.sim.content.goods[item]["price"])
        if biz and item in biz.prices:
            base = float(biz.prices[item])
        return round(base * (1 + self.world.policy("sales_tax")), 1)

    def use_item(self, msg: dict) -> dict:
        a = self.player
        item = str(msg.get("item", ""))
        inv = a.ext.get("inventory", {}) if a else {}
        if not a or inv.get(item, 0) <= 0:
            return {"ok": False, "error": "背包里没有"}
        g = self.sim.content.goods.get(item, {})
        use = g.get("use", {})
        for k, v in (use.get("needs") or {}).items():
            a.adjust_need(k, v)
        if use.get("cure"):
            a.sick = False
        if use.get("health"):
            a.health = clamp(a.health + use["health"], 0, 100)
        inv[item] -= 1
        a.touch()
        return {"ok": True, "text": f"用了{g.get('name', item)}。"}

    def _apply_job(self, a, b) -> dict:
        w = self.world
        vac = [j for j in self.sim.jobs.vacancies() if j.building == b.id]
        if not vac:
            return {"ok": False, "error": f"{b.name}暂时不招人"}
        j = max(vac, key=lambda x: x.wage)
        if a.job:
            old = w.jobs.get(a.job)
            if old and old.building == b.id:
                return {"ok": False, "error": "你已经在这里工作了"}
        p = 0.4 + a.skill(j.skill) * 0.6 + a.reputation / 300
        owner = w.agents.get(w.businesses[b.id].owner) if b.id in w.businesses else None
        if owner:
            p += owner.r(a.id).affinity / 200
        if w.rng.random() > p:
            return {"ok": False, "error": f"面试没通过（{j.title}），可以提升{j.skill or '相关'}技能或和老板搞好关系再来。", "minutes": 30}
        if a.job:
            self.sim.jobs.quit(a, "跳槽")
        j.holder = a.id
        a.job = j.id
        a.occupation = j.title
        w.bus.emit("hired", f"{a.name}入职{b.name}，担任{j.title}", [a.id], 6, b.id)
        self.log(f"应聘成功：{b.name}{j.title}")
        return {"ok": True, "text": f"应聘成功！你现在是{b.name}的{j.title}，日薪 {j.wage:.0f}，上班时间 {j.hours[0]}:00-{j.hours[1]}:00。", "minutes": 30}

    def _buy_house(self, a, b) -> dict:
        if b.owner == a.id:
            return {"ok": False, "error": "这已经是你的房子了"}
        if b.owner in self.world.agents:
            return {"ok": False, "error": "房主不卖"}
        if any(o.home == b.id for o in self.world.living() if o.id != a.id):
            return {"ok": False, "error": "房子有人住"}
        price = float(b.ext.get("price") or (b.w * b.d * b.h * 12))    # v82：改读 b.ext.price，缺则按体积 w*d*h*12 估算（原固定 60000.0）
        eco = self.sim.economy
        down = price * 0.3
        if a.money + a.deposit < down:
            return {"ok": False, "error": f"首付需要 {down:.0f} 镇币"}
        eco.withdraw(a, max(0, price - a.money))
        pay = min(a.money, price)
        eco.transfer(f"agent:{a.id}", "gov" if b.owner == "gov" else "ext", pay, "购房")
        if pay < price:
            eco.lend(a, price - pay, "房贷")
            eco.transfer(f"agent:{a.id}", "gov" if b.owner == "gov" else "ext", price - pay, "购房（贷款部分）")
        b.owner = a.id
        a.home = b.id
        hs = self.sim.systems.get("household")
        if hs:
            h = hs.of(a.id)
            for m in (hs.members(h) if h else []):
                m.home = b.id
            if h:
                hs.memory(h, f"买下了{b.name}！")
        self.world.bus.emit("player.house", f"{a.name}买下了{b.name}", [a.id], 7, b.id)
        return {"ok": True, "text": f"恭喜！你买下了{b.name}。"}

    # ------------------------------------------------------------ 快进 ----
    def fast_forward(self, minutes: float) -> None:
        w = self.world
        if minutes <= 1:
            return
        if self.ff_until <= w.t:
            self.ff_prev_speed = w.speed
        self.ff_until = w.t + minutes
        w.speed = FF_SPEED
        w.paused = False
        w.bus.send({"type": "fast_forward", "until": self.ff_until, "minutes": minutes})

    def stop_fast_forward(self, reason: str = "") -> None:
        w = self.world
        if self.ff_until > 0:
            self.ff_until = 0.0
            w.speed = self.ff_prev_speed
            w.bus.send({"type": "fast_forward", "until": 0, "reason": reason})

    def on_step(self) -> None:
        """每个模拟子步调用（sim.advance 内）。"""
        w = self.world
        if self.ff_until and w.t >= self.ff_until:
            self.stop_fast_forward("done")
            a = self.player
            if a and a.action and a.action.get("type") not in ("move",):
                brain.finish(self.sim, a)

    # ------------------------------------------------------------ 对话 ----
    def _warmth(self, npc, a) -> str:
        rl = npc.r(a.id)
        if rl.affinity >= 20:
            return "warm"
        if rl.affinity <= -20:
            return "cold"
        return "neutral"

    def talk_open(self, target_id: str) -> dict:
        w = self.world
        a = self.player
        npc = w.agents.get(target_id)
        if a is None or npc is None or not npc.alive or npc.is_player:
            return {"ok": False, "error": "对象不存在"}
        if dist(a.pos, npc.pos) > TALK_RANGE * 2.5 and a.place != npc.place:
            return {"ok": False, "error": "离得太远了"}
        if (npc.action or {}).get("type") == "sleep":
            return {"ok": False, "error": f"{npc.name}在睡觉"}
        if npc.convo and npc.convo in w.conversations:
            self.sim.dialogue._end(w.conversations[npc.convo])
        npc.convo = "player"
        a.convo = "player"
        self.sim.track("talk_to", npc=npc.id)
        npc.heading = math.atan2(a.pos[0] - npc.pos[0], a.pos[1] - npc.pos[1])
        npc.touch()
        self.dialogue = {"npc": npc.id, "turns": 0, "t0": w.t, "topics": []}
        warm = self._warmth(npc, a)
        rl = npc.r(a.id)
        if rl.familiarity < 5:
            greet = f"你好？我是{npc.name}。你是新搬来的吧？"
        else:
            greet = pick(w.rng, {"warm": [f"{address(w, npc, a)}！正想找你呢。", "嘿，又见面了！", f"是{a.name}啊，最近怎么样？"],
                                 "neutral": [f"哦，{a.name}，你好。", "有事吗？"],
                                 "cold": ["……又是你。", "有何贵干？"]}[warm])
        # 提起上次的对话（记忆连续性）
        last = [m for m in npc.memory.about(a.id, 6) if m.kind == "dialogue" and w.t - m.t > 120]
        if last and w.rng.random() < 0.6:
            greet += f" 对了，上次你跟我说的事我还记着呢。"
        self.sim.world.paused = self.sim.cfg_pause_on_talk
        director = getattr(self.sim, "director", None)
        if director is not None and director.enabled():
            sp = director.from_agent(npc, a, "打招呼", self._service_role(npc))
            sid = director.start(sp, a, "", intent="主人公走过来，想和你说话。请你先开口打招呼（结合你们的关系、记忆和此刻在做的事）",
                                 fallback=greet, on_done=lambda rep, acts: self._say_silent(npc.id, rep))
            return {"ok": True, "npc": self._npc_card(npc), "line": "", "pending": sid, "llm": True, "options": self._options(npc)}
        self._say(npc, greet)
        return {"ok": True, "npc": self._npc_card(npc), "line": greet, "options": self._options(npc)}

    def _say_silent(self, aid: str, text: str) -> None:
        """只更新气泡（流式台词已经推送过了）。"""
        npc = self.world.agents.get(aid)
        if npc:
            npc.bubble = {"text": text, "kind": "say", "until": self.world.t + max(3, len(text) * 0.12), "emotion": npc.emotion.get("label")}
            npc.touch()

    def _npc_card(self, npc) -> dict:
        a = self.player
        rl = npc.r(a.id)
        life = getattr(self.sim, "life", None)
        mood = life.mood(npc) if life is not None else {}
        return {"id": npc.id, "name": npc.name, "tag": rl.tag, "affinity": round(rl.affinity), "trust": round(rl.trust),
                "familiarity": round(rl.familiarity), "romance": round(rl.romance), "emotion": npc.emotion.get("label"),
                "job": npc.public(self.world)["job"], "age": npc.age, "appearance": npc.appearance,
                "hearts": int(clamp(rl.affinity // 10, 0, 10)),
                "mood": {"level": mood.get("level", ""), "icon": mood.get("icon", ""),
                         "top": [m["icon"] + m["name"] for m in mood.get("moodlets", [])[:3]]} if mood else None}

    def _options(self, npc) -> list[dict]:
        a = self.player
        rl = npc.r(a.id)
        rp = a.r(npc.id)
        keys = ["friendly", "ask_about", "joke"]
        if rl.familiarity >= 8:
            keys += ["ask_gossip", "ask_goal", "compliment"]
        if rl.familiarity >= 15:
            keys += ["invite", "help"]
        can_romance = npc.romance_open and npc.stage == "adult" and abs(npc.age - a.age) <= 15 and not rl.kin
        if can_romance and rl.affinity > 15 and not rl.status:
            keys.append("flirt")
        if can_romance and rl.affinity > 35 and rl.romance > 25 and not rl.status and not a.partner:
            keys.append("confess")
        if rl.status == "dating" and rl.romance > 55 and not a.partner:
            keys.append("propose")
        if rp.affinity < -10 or rl.affinity < -10:
            keys.append("argue")
        # 待回复的委托
        extra = []
        for rid, r in self.requests.items():
            if r["from"] == npc.id and not r.get("done") and r["kind"] == "favor":
                extra.append({"id": f"favor:{rid}", "label": f"关于「{r['title']}」……", "kind": "quest"})
        inv = a.ext.get("inventory", {})
        for g, n in inv.items():
            gs = self.sim.content.goods.get(g, {})
            if n > 0 and gs.get("gift"):
                extra.append({"id": f"gift:{g}", "label": f"送TA{gs['name']}", "kind": "gift"})
                break
        keys.append("bye")
        return extra + [{"id": k, "label": INTENTS[k][0], "kind": k} for k in keys]

    def talk_choose(self, choice: str, text: str | None = None) -> dict:
        w = self.world
        a = self.player
        d = self.dialogue
        if a is None or d is None:
            return {"ok": False, "error": "没有进行中的对话"}
        npc = w.agents.get(d["npc"])
        if npc is None:
            return self.talk_close()
        d["turns"] += 1
        rl, rp = npc.r(a.id), a.r(npc.id)
        warm = self._warmth(npc, a)
        rng = w.rng
        result: dict = {}
        if choice != "bye":
            self.sim.track("talk")
        if text:
            self._say(a, text)
        if choice.startswith("gift:"):
            return self._gift(npc, choice[5:])
        if choice.startswith("favor:"):
            return self._favor_reply(npc, choice[6:])
        if choice not in INTENTS:
            choice = "friendly"
        label, d_aff, d_fam, cat = INTENTS[choice]
        life = getattr(self.sim, "life", None)
        if life is not None and choice == "compliment":
            life.add(npc, "compliment", f"{a.name}夸了我")
        said = text or ""
        if not text:
            said = self._player_line(choice, npc)
            self._say(a, said)
        # 性格与关系调制
        mult = 0.6 + npc.p("A") * 0.8
        if choice in d["topics"]:
            mult *= 0.3            # 重复同一话题收益递减
        d["topics"].append(choice)
        reply = ""
        if choice == "ask_about":
            job = w.jobs.get(npc.job) if npc.job else None
            fill = {"work": f"在{w.buildings[job.building].name}当{job.title}" if job and job.building in w.buildings else "没什么特别的",
                    "mood": {"warm": "心情不错", "neutral": "有点累", "cold": "烦心事挺多"}[warm],
                    "goal": f"我一直想{npc.goals[0]['text']}" if npc.goals else "也没什么大目标"}
            reply = pick(rng, SMALLTALK_SHARE).format(**fill)
        elif choice == "ask_gossip":
            info = self.sim.media.gossip_for(npc, a)
            if info and rl.trust > 25:
                reply = f"跟你说哦，听说{info['text']}。"
                self.sim.media.spread(info["id"], npc, a)
                result["info"] = info["text"]
                self.log(f"从{npc.name}那听说：{info['text']}")
            else:
                reply = "最近好像没什么新鲜事。" if rl.trust > 25 else "我跟你还不太熟，不好乱说。"
        elif choice == "ask_goal":
            if npc.goals:
                g = npc.goals[0]["text"]
                reply = f"说真的，我想{g}。" + ("你愿意帮我吗？" if rl.affinity > 20 else "")
                if rl.affinity > 20:
                    self._maybe_favor(npc, force=True)
            else:
                reply = "我啊，过好每一天就行了。"
        elif choice == "help":
            fv = self._maybe_favor(npc, force=True)
            reply = f"其实……{fv['text']}" if fv else "暂时不用，谢谢你！"
        elif choice == "invite":
            ok = rng.random() < 0.25 + rl.affinity / 100 + npc.p("E") * 0.2
            if ok:
                t = clock.next_time_of_day(w.t + 60, rng.choice([15.0, 19.0]))
                place = rng.choice(["cafe", "park", "restaurant"])
                for x, y in ((a, npc), (npc, a)):
                    x.commitments.append({"t": t, "place": place, "activity": {"cafe": "coffee", "park": "walk_park", "restaurant": "eat_out"}[place],
                                          "with": y.id, "what": "见面"})
                reply = f"好啊！那就{clock.full_str(t)}在{w.buildings[place].name}见。"
                result["commit"] = {"t": t, "place": place}
                self.log(f"约了{npc.name} {clock.clock_str(t)} 在{w.buildings[place].name}")
            else:
                reply = pick(rng, ["最近有点忙，改天吧。", "嗯……我考虑一下。"])
                d_aff = -1
        elif choice == "confess":
            score = rl.romance / 100 * 0.6 + rl.affinity / 100 * 0.3 + rl.trust / 100 * 0.2
            if npc.partner and npc.partner != a.id:
                score = 0
            if score > 0.45:
                reply = pick(rng, ["……其实我也喜欢你。", "你终于说出来了。"])
                for x, y in ((a, npc), (npc, a)):
                    x.r(y.id).status = "dating"
                    x.r(y.id).romance = clamp(x.r(y.id).romance + 20, 0, 100)
                w.bus.emit("dating", f"{a.name}和{npc.name}在一起了", [a.id, npc.id], 8)
                result["romance"] = "dating"
                self.log(f"和{npc.name}在一起了 💕")
            else:
                reply = pick(rng, ["对不起，我一直把你当朋友。", "谢谢你……但我还没准备好。"])
                d_aff = -3
                if getattr(self.sim, "life", None) is not None:
                    self.sim.life.add(a, "rejected")
                rp.romance = clamp(rp.romance - 10, 0, 100)
                result["romance"] = "rejected"
        elif choice == "propose":
            score = rl.romance / 100 * 0.5 + rl.affinity / 100 * 0.3 + rl.familiarity / 100 * 0.3
            if score > 0.7:
                reply = "我愿意！"
                self.sim.population.marry(a, npc)
                result["romance"] = "married"
                self.log(f"和{npc.name}结婚了 💍")
            else:
                reply = "再给我一点时间，好吗？"
                result["romance"] = "wait"
        elif choice == "argue":
            life = getattr(self.sim, "life", None)
            if life is not None:
                life.add(a, "argued", f"和{npc.name}起了争执")
            if npc.p("A") > 0.6 and rng.random() < 0.5:
                reply = "我没想到你会这么想……对不起，我们好好谈谈。"
                d_aff = 5
            else:
                reply = pick(rng, REPLIES["argue"][warm])
        elif choice == "flirt":
            accept = rl.affinity > 25 and npc.romance_open
            reply = pick(rng, REPLIES["flirt"]["warm" if accept else warm])
            if accept:
                rl.romance = clamp(rl.romance + 5, 0, 100)
                d_aff = 2
            else:
                d_aff = -2
        elif choice == "bye":
            reply = pick(rng, REPLIES["bye"][warm])
        else:
            reply = pick(rng, REPLIES.get(cat, REPLIES["warm"])[warm])
        # 结算
        rl.affinity = clamp(rl.affinity + d_aff * mult, -100, 100)
        rl.familiarity = clamp(rl.familiarity + d_fam, 0, 100)
        rp.familiarity = clamp(rp.familiarity + d_fam, 0, 100)
        rp.affinity = clamp(rp.affinity + max(0, d_aff) * 0.5, -100, 100)
        rl.last_t = w.t
        npc.adjust_need("social", 6)
        a.adjust_need("social", 8)
        from ..llm.mock import flavor
        reply = flavor(rng, npc, reply, 0.2)
        # v4：大模型驱动——按本轮系统结局，由大模型以角色口吻流式说出来
        director = getattr(self.sim, "director", None)
        if director is not None and director.enabled():
            ending = choice == "bye" or d["turns"] >= 12
            mem_imp = 3 + (4 if choice in ("confess", "propose", "argue") else 0)
            sp = director.from_agent(npc, a, said, self._service_role(npc))
            outcome = "" if (text and choice == "friendly") else f"这一轮的结局是：{reply}"
            sid = director.start(sp, a, said, intent=label, outcome=outcome, fallback=reply,
                                 on_done=lambda rep, acts: self._llm_done(npc.id, said, rep, acts, mem_imp, ending))
            out = {"ok": True, "pending": sid, "line": "", "npc": self._npc_card(npc), "options": self._options(npc),
                   "delta": round(d_aff * mult, 1), "llm": True, **result}
            if ending:
                out["closing"] = True
            return out
        self._say(npc, reply)
        npc.memory.add(w.t, f"和{a.name}聊天，TA{label}。我说：「{reply[:30]}」", 3 + (4 if choice in ("confess", "propose", "argue") else 0),
                       "dialogue", [a.id])
        if choice == "bye" or d["turns"] >= 10:
            out = self.talk_close()
            out["line"] = reply
            return out
        # LLM：异步润色这一句（若可用），结果以 dialogue_line 推送
        return {"ok": True, "line": reply, "npc": self._npc_card(npc), "options": self._options(npc),
                "delta": round(d_aff * mult, 1), **result}

    # ------------------------------------------------------------ 大模型对话（v4） ----
    def _service_role(self, npc) -> str:
        """NPC 若正在为主人公提供服务（服务流程的岗位），告诉大模型它的职责与当前步骤。"""
        svc = self.sim.systems.get("service")
        if svc is None:
            return ""
        return svc.role_hint(npc.id)

    def _llm_done(self, npc_id: str, said: str, reply: str, acts: list, mem_imp: int, ending: bool) -> None:
        w = self.world
        a = self.player
        npc = w.agents.get(npc_id)
        if a is None or npc is None:
            return
        npc.bubble = {"text": reply, "kind": "say", "until": w.t + max(3, len(reply) * 0.12), "emotion": npc.emotion.get("label")}
        npc.touch()
        npc.memory.add(w.t, f"和{a.name}聊天，TA说「{said[:24]}」，我说「{reply[:30]}」", mem_imp, "dialogue", [a.id])
        rl = npc.r(a.id)
        notes = []
        for act in acts:
            do = str(act.get("do", ""))
            if do == "affinity":
                try:
                    dv = clamp(float(act.get("delta", 0)), -4, 4)
                except (TypeError, ValueError):
                    dv = 0
                rl.affinity = clamp(rl.affinity + dv, -100, 100)
                if abs(dv) >= 1:
                    notes.append(f"好感 {'+' if dv > 0 else ''}{dv:.0f}")
            elif do == "remember":
                note = str(act.get("note", ""))[:24]
                if note:
                    rl.note = note
                    npc.memory.add(w.t, f"关于{a.name}：{note}", 5, "reflection", [a.id])
            elif do == "invite" and rl.affinity > 15:
                place = str(act.get("place", "cafe"))
                if place in w.buildings:
                    try:
                        hh = clamp(float(act.get("hour", 19)), 9, 21)
                    except (TypeError, ValueError):
                        hh = 19.0
                    t = clock.next_time_of_day(w.t + 60, hh)
                    act_id = {"cafe": "coffee", "park": "walk_park", "restaurant": "eat_out"}.get(place, "hangout")
                    for x, y in ((a, npc), (npc, a)):
                        x.commitments.append({"t": t, "place": place, "activity": act_id, "with": y.id, "what": "见面"})
                    notes.append(f"📅 {npc.name}约你 {clock.full_str(t)} 在{w.buildings[place].name}见")
                    self.log(f"{npc.name}约了我 {clock.clock_str(t)} 在{w.buildings[place].name}")
            elif do == "share_rumor" and rl.trust > 15:
                info = self.sim.media.gossip_for(npc, a)
                if info:
                    self.sim.media.spread(info["id"], npc, a)
                    notes.append(f"📌 情报：{info['text']}")
            elif do == "end":
                ending = True
        w.bus.send({"type": "talk_result", "npc": self._npc_card(npc), "notes": notes, "closing": ending})
        if ending and self.dialogue and self.dialogue.get("npc") == npc_id:
            self.talk_close()

    def _player_line(self, choice: str, npc) -> str:
        w = self.world
        addr = address(w, self.player, npc)
        lines = {
            "friendly": [f"{addr}，今天过得怎么样？", "好巧啊，在这碰到你。"],
            "ask_about": ["最近在忙什么呢？", "你最近还好吗？"],
            "joke": ["你知道为什么咖啡馆的椅子总是很累吗？因为它们一直在被坐着。", "我今天差点把钥匙锁在冰箱里。"],
            "ask_gossip": ["镇上最近有什么新鲜事吗？", "听说最近发生了点事？"],
            "ask_goal": ["你以后最想做什么？", "你有什么梦想吗？"],
            "compliment": ["你今天气色真好。", "跟你聊天很开心。"],
            "flirt": ["你笑起来真好看。", "我是不是每次都能碰巧遇见你？"],
            "invite": ["有空一起喝杯咖啡吗？", "改天一起去公园走走？"],
            "help": ["有什么我能帮你的吗？"],
            "confess": [f"{addr}，我喜欢你。"],
            "propose": ["我们结婚吧。"],
            "argue": ["我觉得你上次那样做不太对。"],
            "bye": ["我先走啦，回头见。"],
        }
        return pick(w.rng, lines.get(choice, ["嗯。"]))

    def _gift(self, npc, item: str) -> dict:
        w = self.world
        a = self.player
        inv = a.ext.get("inventory", {})
        g = self.sim.content.goods.get(item, {})
        if inv.get(item, 0) <= 0:
            return {"ok": False, "error": "背包里没有"}
        inv[item] -= 1
        rl = npc.r(a.id)
        val = float(g.get("gift", 5))
        if g.get("for_child") and npc.stage != "child":
            val *= 0.4
        if g.get("romantic"):
            rl.romance = clamp(rl.romance + (6 if rl.affinity > 10 else 0), 0, 100)
        if any(k in g.get("name", "") for k in npc.interests):
            val *= 1.5
        # v12：核心居民的个人喜好（likes / dislikes 可写物品 id 或名字关键词）
        cc = getattr(self.sim, "core_cast", None)
        taste = "normal"
        if cc and npc.id in cc.cast:
            c = cc.cast[npc.id]
            name = str(g.get("name", item))
            if any(k == item or k in name for k in c.get("likes", [])):
                val *= 2.2
                taste = "love"
            elif any(k == item or k in name for k in c.get("dislikes", [])):
                val = -abs(val) * 0.5
                taste = "hate"
        rl.affinity = clamp(rl.affinity + val, -100, 100)
        self.sim.track("gift")
        if taste == "love":
            reply = pick(w.rng, [f"天哪，{g.get('name', '')}！你怎么知道我最喜欢这个？", "这个……你真的记得我说过的话。谢谢！"])
            life = getattr(self.sim, "life", None)
            if life is not None:
                life.add(npc, "gift", f"{a.name}送了我最喜欢的东西")
            w.bus.send({"type": "words_gift", "npc": npc.id, "name": npc.name, "taste": "love"})
        elif taste == "hate":
            reply = pick(w.rng, ["呃……谢谢。不过我不太喜欢这个。", "哦……这个啊。好吧，谢谢。"])
            w.bus.send({"type": "words_gift", "npc": npc.id, "name": npc.name, "taste": "hate"})
        else:
            reply = pick(w.rng, ["哇，送我的吗？谢谢你！", "你太客气了！", "我很喜欢，谢谢~"]) if val > 5 else "哦……谢谢。"
        self._say(npc, reply)
        npc.memory.add(w.t, f"{a.name}送了我{g.get('name', item)}。", 5, "event", [a.id])
        self.log(f"送给{npc.name}{g.get('name', item)}")
        return {"ok": True, "line": reply, "npc": self._npc_card(npc), "options": self._options(npc), "delta": round(val, 1)}

    def talk_close(self) -> dict:
        w = self.world
        a = self.player
        d = self.dialogue
        self.dialogue = None
        if a is not None:
            a.convo = None
            a.touch()
        if d:
            npc = w.agents.get(d["npc"])
            if npc:
                npc.convo = None
                npc.last_talk_t = w.t
                npc.touch()
                w.bus.emit("player.talk", f"{a.name}和{npc.name}聊了一会儿", [a.id, npc.id], 3, npc.place)
        if w.paused and self.sim.cfg_pause_on_talk:
            w.paused = False
        return {"ok": True, "closed": True}

    def _say(self, agent, text: str) -> None:
        w = self.world
        agent.bubble = {"text": text, "kind": "say", "until": w.t + max(3, len(text) * 0.12), "emotion": agent.emotion.get("label")}
        agent.touch()
        other = self.player if agent.id != self.player_id else w.agents.get((self.dialogue or {}).get("npc", ""))
        w.bus.send({"type": "dialogue_line", "conv": "player", "speaker": agent.id, "listener": other.id if other else "",
                    "name": agent.name, "to_name": other.name if other else "", "text": text,
                    "emotion": agent.emotion.get("label", "平静"), "intent": "chat", "t": w.t, "time": clock.clock_str(w.t)})

    # ------------------------------------------------------------ 委托 / 请求 ----
    FAVORS = [
        {"key": "intro", "title": "帮忙引荐", "text": "你能帮我在{target}面前说说好话吗？我想认识TA。", "need": "talk", "reward": {"affinity": 10, "money": 0}},
        {"key": "deliver", "title": "帮忙带东西", "text": "能帮我带一份{good}给{target}吗？", "need": "gift", "reward": {"affinity": 8, "money": 50}},
        {"key": "visit", "title": "去看看", "text": "{target}最近好像不太开心，你能去陪TA聊聊吗？", "need": "talk", "reward": {"affinity": 8, "money": 0}},
        {"key": "buy", "title": "帮忙采购", "text": "我走不开，能帮我买一份{good}吗？钱我回头给你。", "need": "bring", "reward": {"affinity": 6, "money": 80}},
    ]

    def _maybe_favor(self, npc, force: bool = False) -> dict | None:
        w = self.world
        a = self.player
        if a is None:
            return None
        if any(r["from"] == npc.id and not r.get("done") for r in self.requests.values()):
            return None
        if not force and w.rng.random() > 0.3:
            return None
        others = [o for o in w.living() if o.id not in (npc.id, a.id) and o.stage != "child"]
        if not others:
            return None
        # 结合居民目标：想创业的找投资人，想恋爱的找心上人
        target = None
        for oid, rl in sorted(npc.rel.items(), key=lambda kv: -kv[1].romance):
            if rl.romance > 40 and oid in w.agents and oid != a.id:
                target = w.agents[oid]
                break
        if target is None and "business" in npc.ambition:
            target = w.agents.get("zheng_hai") if npc.id != "zheng_hai" else None
        if target is None:
            target = w.rng.choice(others)
        fv = w.rng.choice(self.FAVORS)
        good = w.rng.choice(["flowers", "cake", "gift_box"])
        rid = w.ids.next("q")
        text = fv["text"].format(target=target.name, good=self.sim.content.goods[good]["name"])
        req = {"id": rid, "from": npc.id, "from_name": npc.name, "kind": "favor", "key": fv["key"], "title": fv["title"],
               "text": text, "target": target.id, "target_name": target.name, "good": good, "need": fv["need"],
               "reward": fv["reward"], "t": w.t, "deadline": w.t + clock.MIN_PER_DAY * 3, "done": False, "accepted": False}
        self.requests[rid] = req
        w.bus.send({"type": "quest_update", "quest": req})
        return req

    def _favor_reply(self, npc, rid: str) -> dict:
        w = self.world
        a = self.player
        r = self.requests.get(rid)
        if r is None:
            return {"ok": False, "error": "委托不存在"}
        if not r["accepted"]:
            r["accepted"] = True
            line = "太好了，谢谢你！"
            self._say(npc, line)
            return {"ok": True, "line": line, "npc": self._npc_card(npc), "options": self._options(npc), "quest": r}
        done = self.check_favor(r)
        line = "真的吗？太感谢了！" if done else "还没办好吗？不急，有空再说。"
        self._say(npc, line)
        return {"ok": True, "line": line, "npc": self._npc_card(npc), "options": self._options(npc), "quest": r}

    def check_favor(self, r: dict) -> bool:
        """检查委托是否完成：talk=和目标聊过；gift=送过礼给目标；bring=背包有该物品（交给委托人）。"""
        w = self.world
        a = self.player
        if r.get("done") or a is None:
            return bool(r.get("done"))
        ok = False
        if r["need"] == "talk":
            ok = any(m.kind == "dialogue" and a.id in m.people and m.t > r["t"] for m in w.agents[r["target"]].memory.items) \
                if r["target"] in w.agents else False
        elif r["need"] == "gift":
            ok = any("送了我" in m.text and a.id in m.people and m.t > r["t"] for m in w.agents[r["target"]].memory.items) \
                if r["target"] in w.agents else False
        elif r["need"] == "bring":
            inv = a.ext.get("inventory", {})
            if inv.get(r["good"], 0) > 0:
                inv[r["good"]] -= 1
                ok = True
        if ok:
            self._complete_favor(r)
        return ok

    def _complete_favor(self, r: dict) -> None:
        w = self.world
        a = self.player
        npc = w.agents.get(r["from"])
        r["done"] = True
        if npc:
            npc.r(a.id).affinity = clamp(npc.r(a.id).affinity + r["reward"].get("affinity", 5), -100, 100)
            npc.r(a.id).trust = clamp(npc.r(a.id).trust + 8, 0, 100)
            if r["reward"].get("money"):
                self.sim.economy.transfer(f"agent:{npc.id}", f"agent:{a.id}", min(npc.money, r["reward"]["money"]), "委托答谢")
            npc.memory.add(w.t, f"{a.name}帮我办成了「{r['title']}」，真是个好人。", 7, "event", [a.id])
            self.sim.media.create_info(f"{a.name}帮了{npc.name}一个大忙", npc.id, [a.id, npc.id], 0.5, True, seed_holders=[npc.id])
        a.reputation = clamp(a.reputation + 2, 0, 100)
        w.bus.emit("quest.done", f"{a.name}完成了{r['from_name']}的委托：{r['title']}", [a.id, r["from"]], 5)
        w.bus.send({"type": "quest_update", "quest": r})
        self.log(f"完成委托：{r['title']}（{r['from_name']}）")

    def ai_request(self, npc, player, text: str, kind: str = "family", reward: dict | None = None) -> None:
        """AI 居民主动向玩家发起的小请求（家人陪玩、约会等），以手机消息 + 委托形式出现。"""
        w = self.world
        if any(r["from"] == npc.id and not r.get("done") and r["kind"] == kind for r in self.requests.values()):
            return
        rid = w.ids.next("q")
        req = {"id": rid, "from": npc.id, "from_name": npc.name, "kind": kind, "title": text[:14], "text": text,
               "target": npc.id, "target_name": npc.name, "need": "talk", "reward": reward or {"affinity": 5},
               "t": w.t, "deadline": w.t + 360, "done": False, "accepted": True}
        self.requests[rid] = req
        self.message(npc, player, text)
        w.bus.send({"type": "quest_update", "quest": req})

    def message(self, sender, to, text: str, sender_name: str | None = None) -> None:
        w = self.world
        if to is None or to.id != self.player_id:
            return
        m = {"id": w.ids.next("m"), "from": sender.id if sender else "system", "from_name": sender_name or (sender.name if sender else "系统"),
             "text": text, "t": w.t, "time": clock.full_str(w.t), "read": False}
        self.inbox.append(m)
        self.inbox = self.inbox[-150:]
        w.bus.send({"type": "phone_message", "message": m})

    def phone_send(self, to_id: str, text: str) -> dict:
        """玩家给 AI 发私信：AI 按关系回复（Mock），并写入记忆。"""
        w = self.world
        a = self.player
        npc = w.agents.get(to_id)
        if a is None or npc is None or npc.is_player:
            return {"ok": False}
        text = text.strip()[:120]
        self.inbox.append({"id": w.ids.next("m"), "from": a.id, "to": npc.id, "from_name": a.name, "text": text, "t": w.t,
                           "time": clock.full_str(w.t), "read": True, "mine": True})
        npc.memory.add(w.t, f"{a.name}给我发消息：「{text[:40]}」", 3, "dialogue", [a.id])
        rl = npc.r(a.id)
        rl.familiarity = clamp(rl.familiarity + 1, 0, 100)
        if (npc.action or {}).get("type") == "sleep":
            return {"ok": True, "text": "对方已经睡了，明早才会看到"}
        director = getattr(self.sim, "director", None)
        if director is not None and director.enabled():
            sp = director.from_agent(npc, a, text, "你在用手机回复对方的私信，像发微信一样简短随意。")
            director.start(sp, a, text, intent="给你发了一条手机私信", channel="phone",
                           on_done=lambda rep, acts: self.message(npc, a, rep))
            return {"ok": True}
        res = self.sim.mock.reply_player(npc, text)
        self.message(npc, a, res["utterance"])
        return {"ok": True}

    # ------------------------------------------------------------ AI 主动找玩家 ----
    def on_hour(self):
        w = self.world
        a = self.player
        if a is None:
            return
        h = clock.hour(w.t)
        # 过期委托
        for r in list(self.requests.values()):
            if not r.get("done") and w.t > r["deadline"]:
                r["done"] = True
                r["expired"] = True
                npc = w.agents.get(r["from"])
                if npc and r.get("accepted"):
                    npc.r(a.id).trust = clamp(npc.r(a.id).trust - 5, 0, 100)
                    npc.memory.add(w.t, f"{a.name}答应帮我的事没做到。", 5, "event", [a.id])
                w.bus.send({"type": "quest_update", "quest": r})
            elif not r.get("done") and r.get("accepted"):
                self.check_favor(r)
        if not (8 <= h <= 22) or self.dialogue:
            return
        # 附近的熟人主动搭话 / 附近的人发起委托
        for npc in w.living():
            if npc.is_player or npc.convo or npc.path or (npc.action or {}).get("type") in ("sleep", "work"):
                continue
            if dist(npc.pos, a.pos) > 20:
                continue
            rl = npc.r(a.id)
            p = 0.04 + max(0, rl.affinity) / 400 + npc.p("E") * 0.05
            if rl.affinity < -35:
                p += 0.05     # 对头会来挑衅
            if w.rng.random() < p:
                self._approach(npc, a)
                break
        # 朋友发消息约你
        if w.rng.random() < 0.15:
            friends = [w.agents[oid] for oid, rl in a.rel.items() if oid in w.agents and rl.affinity > 25 and not w.agents[oid].is_player]
            if friends:
                f = w.rng.choice(friends)
                txt = pick(w.rng, ["在干嘛？晚上一起吃饭吗？", "周末有空吗？一起去广场逛逛。", "我刚听说一件事，改天跟你说！",
                                   "谢谢你上次的帮忙～", "你看今天的新闻了吗？"])
                self.message(f, a, txt)
        # 记者来采访（声望高或做了大事）
        if a.reputation > 60 and w.rng.random() < 0.03:
            rep = next((w.agents[j.holder] for j in w.jobs.values() if j.building == "news" and j.holder in w.agents), None)
            if rep:
                self.message(rep, a, f"你好，我是新闻站的{rep.name}，想采访一下你最近的事，方便吗？")

    def _approach(self, npc, a) -> None:
        w = self.world
        rl = npc.r(a.id)
        if rl.affinity < -35:
            text = pick(w.rng, ["哟，这不是那谁吗？", "你还有脸出现在这？"])
        elif rl.familiarity < 5:
            text = pick(w.rng, ["你好！你是新来的吧？我是" + npc.name + "。", "嗨，第一次见，我叫" + npc.name + "。"])
        else:
            text = pick(w.rng, [f"嘿，{a.name}！", "好巧啊！", "正好碰到你，有件事想跟你说。"])
            self._maybe_favor(npc)
        npc.heading = math.atan2(a.pos[0] - npc.pos[0], a.pos[1] - npc.pos[1])
        npc.bubble = {"text": text, "kind": "say", "until": w.t + 6, "emotion": npc.emotion.get("label")}
        npc.touch()
        w.bus.send({"type": "npc_approach", "id": npc.id, "name": npc.name, "text": text})

    # ------------------------------------------------------------ 日结算 ----
    def log(self, text: str) -> None:
        self.day_log.append({"t": self.world.t, "time": clock.clock_str(self.world.t), "text": text})
        self.day_log = self.day_log[-60:]

    def on_day(self):
        w = self.world
        a = self.player
        if a is None:
            return
        day = w.day() - 1
        items = [x for x in self.day_log if clock.day_index(x["t"]) == day]
        rel = sorted(((w.agents[o].name, rl.affinity) for o, rl in a.rel.items() if o in w.agents), key=lambda x: -x[1])[:3]
        summary = {"day": day + 1, "items": items[-12:], "money": round(a.money), "deposit": round(a.deposit),
                   "happiness": round(a.happiness), "top_friends": [{"name": n, "affinity": round(v)} for n, v in rel],
                   "quests_open": sum(1 for r in self.requests.values() if not r.get("done"))}
        w.bus.send({"type": "day_summary", "summary": summary})
        # 驾驶油耗结算
        st = a.ext.get("player", {})
        vs = self.sim.systems.get("vehicle")
        if vs and st.get("driven_m", 0) > 0:
            vs.drive_cost(a, st["driven_m"])
            st["driven_m"] = 0.0

    # ------------------------------------------------------------ 视图 / 指令 ----
    def view(self, name, args):
        a = self.player
        if name == "player":
            if a is None:
                return {"player": None, "backgrounds": list(self.sim.content.backgrounds.values())}
            vs = self.sim.systems.get("vehicle")
            return {"player": {**a.detail(self.world), "inventory": a.ext.get("inventory", {}),
                               "career": a.ext.get("player", {}).get("career", {"level": 1, "xp": 0}),
                               "car": vs.car_of(a.id) if vs else None, "pantry": a.pantry},
                    "goods": self.sim.content.goods}
        if name == "phone":
            return {"inbox": self.inbox[-80:], "quests": [r for r in self.requests.values()][-40:],
                    "contacts": [{"id": o, "name": self.world.agents[o].name, "tag": rl.tag, "affinity": round(rl.affinity)}
                                 for o, rl in (a.rel.items() if a else []) if o in self.world.agents and rl.familiarity > 3]}
        if name == "interactions":
            return {"target": args.get("target"), "options": self.interactions_at(str(args.get("target", "")))}
        return None

    def command(self, client, msg: dict) -> dict | None:
        t = msg.get("type")
        if t == "player_create":
            return self.create(msg)
        if t == "interact":
            return self.interact(msg)
        if t == "talk_open":
            return self.talk_open(str(msg.get("id", "")))
        if t == "talk_choose":
            return self.talk_choose(str(msg.get("choice", "friendly")), (str(msg["text"])[:200] if msg.get("text") else None))
        if t == "talk_close":
            return self.talk_close()
        if t == "fast_forward":
            mins = float(msg.get("minutes", 60))
            if mins <= 0:
                self.stop_fast_forward("user")
            else:
                self.fast_forward(clamp(mins, 10, 12 * 60))
            return {"ok": True}
        if t == "use_item":
            return self.use_item(msg)
        if t == "phone_send":
            return self.phone_send(str(msg.get("to", "")), str(msg.get("text", "")))
        if t == "quest_accept":
            r = self.requests.get(str(msg.get("id", "")))
            if r:
                r["accepted"] = True
            return {"ok": bool(r)}
        if t == "read_messages":
            for m in self.inbox:
                m["read"] = True
            return {"ok": True}
        if t == "vehicle_park":
            vs = self.sim.systems.get("vehicle")
            a = self.player
            if not vs or not a:
                return {"ok": False}
            lot = msg.get("lot") or self._place_at(*a.pos)
            if lot and lot in self.world.buildings and self.world.buildings[lot].kind != "parking_lot" and lot != a.home:
                lot = None
            return vs.park(a, lot, msg.get("pos") or a.pos, float(msg.get("heading", 0)))
        if t == "vehicle_violation":
            vs = self.sim.systems.get("vehicle")
            a = self.player
            fine = vs.report_violation(a, str(msg.get("kind", "speeding"))) if vs and a else 0
            return {"ok": True, "fine": fine}
        if t == "household_rule":
            hs = self.sim.systems.get("household")
            return hs.set_rule(self.player, str(msg.get("rule", "")), bool(msg.get("on", True))) if hs and self.player else {"ok": False}
        if t == "control":
            # 生活模式 / 观察者模式切换：观察者模式下主人公由 AI 托管
            a = self.player
            if a:
                a.is_player = bool(msg.get("active", True))
                a.touch()
            return {"ok": True}
        return None
