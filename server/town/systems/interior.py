"""室内交互（v6）：家具微交互、室内 NPC 对话（大模型扮演）、迎宾 / 闲聊文案。

数据：content/interior/props.yaml。
- interior_info：迎宾语、闲聊、NPC 身份、可交互家具表（客户端进门时拉取）
- prop_use：家具交互结算（需求 / 技能 / 小游戏胜负 / 文字反馈），计入成长系统（prop:<家具>）
- npc_talk：室内装饰 NPC 对话。NPC id 固定为 npc:<建筑>:<序号>，同一 NPC 会记住本局对话（DialogueDirector.hist）
"""
from __future__ import annotations

from ..agents.agent import NEEDS
from ..core.system import System
from ..engine.util import clamp, dist

NPC_NAMES = ["小周", "阿敏", "小林", "婷婷", "老陈", "阿杰", "小雨", "大刘", "晓晓", "阿华", "小美", "老王", "阿强", "丽丽", "小胖", "欣欣"]
PERSONAS = ["热情健谈，爱开玩笑", "认真细致，说话温和", "有点害羞，但很真诚", "爽朗直率，嗓门大", "文艺范儿，喜欢聊书和电影",
            "精打细算，对价格门儿清", "刚毕业不久，对什么都好奇", "老街坊，知道镇上所有八卦"]
MOCK = {"staff": ["您好，有什么需要吗？", "这个很多人都说好。", "有事随时叫我～"], "guest": ["你也常来这儿吗？", "这里挺不错的。", "哈哈，你好！"],
        "student": ["你是新同学吗？", "今天作业好多……"], "kid": ["叔叔 / 阿姨好！", "你要和我一起玩吗？"],
        "patient": ["唉，有点不舒服。", "排了好久了。"], "worker": ["忙着呢～", "你好。"]}


class InteriorSystem(System):
    id, order, version = "interior", 99, 1
    requires = ("player",)

    @property
    def cfg(self) -> dict:
        return self.sim.content.interior or {}

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def _here(self, bid: str) -> bool:
        a = self.player
        b = self.world.buildings.get(bid)
        return bool(a and b and (a.place == bid or dist(a.pos, b.door) < 30 + max(b.w, b.d) / 2))

    # ------------------------------------------------------------ 信息 ----
    def info(self, bid: str) -> dict:
        b = self.world.buildings.get(bid)
        kind = b.kind if b else ""
        greet = self.cfg.get("greet", {})
        chat = self.cfg.get("chatter", {})
        props = {k: {"label": v.get("label", k), "seat": bool(v.get("seat")), "toggle": v.get("toggle"), "game": v.get("game"),
                     "anim": v.get("anim", "idle")} for k, v in self.cfg.get("props", {}).items()}
        # v24：同一业态的员工 / 顾客身份更细（咖啡师、厨师……），供客户端显示"和XX聊聊"
        return {"greet": greet[kind] if kind in greet else greet.get("default", ["欢迎光临！"]),
                "chatter": chat.get(kind, []) + chat.get("default", []), "props": props,
                "roles": self._roles(kind)}

    def _roles(self, kind: str) -> dict:
        r = self.cfg.get("roles", {})
        staff = r.get("staff", {})
        return {"staff": staff.get(kind, staff.get("default", "店员")), **{k: v for k, v in r.items() if k != "staff"}}

    # ------------------------------------------------------------ 家具 ----
    def prop_use(self, msg: dict) -> dict:
        a = self.player
        w = self.world
        bid = str(msg.get("target", ""))
        fk = str(msg.get("prop", ""))
        spec = self.cfg.get("props", {}).get(fk)
        if a is None or spec is None:
            return {"ok": False, "error": "这个东西没什么可做的"}
        if not self._here(bid):
            return {"ok": False, "error": "你不在这里"}
        rng = w.rng
        lines = spec.get("lines") or []
        text = rng.choice(lines).replace("{name}", a.name) if lines else spec.get("label", "")
        # 效果
        for k, v in (spec.get("effects") or {}).items():
            if k in NEEDS:
                a.adjust_need(k, float(v))
            elif k == "health":
                a.health = clamp(a.health + float(v), 0, 100)
        for k, v in (spec.get("skill") or {}).items():
            a.skills[k] = round(clamp(a.skills.get(k, 0.2) + float(v), 0, 1), 4)
        extra: dict = {}
        game = spec.get("game")
        if game in ("chess", "pingpong"):
            sk = "logic" if game == "chess" else "sports"
            p = 0.35 + a.skills.get(sk, 0.2) * 0.6
            win = rng.random() < p
            opp = rng.choice(NPC_NAMES)
            what = "下棋" if game == "chess" else "打乒乓"
            text = f"和{opp}{what}，" + ("你赢了！🎉" if win else "惜败，下次再来。")
            extra["win"] = win
            if win:
                self.sim.track(f"win:{game}")
        elif game == "piano":
            extra["melody"] = [rng.choice([0, 2, 4, 5, 7, 9, 11, 12]) for _ in range(12)]
            if a.skills.get("art", 0.2) > 0.5:
                text = "你流畅地弹完一整首曲子，旁边有人鼓起了掌。"
        if spec.get("balance"):
            text = f"余额：现金 {a.money:.0f}，存款 {a.deposit:.0f}，交通卡 {float(a.ext.get('card_balance', 0)):.0f}"
        # v24：挂钟 → 当前时间；公告栏 → 镇上最近的真实事件（来自世界事件流，不是写死的文案）
        if spec.get("clock"):
            from ..engine import clock as _clk
            text = f"墙上的挂钟指向 {_clk.clock_str(w.t)}（{_clk.date_str(w.t)}）"
        if spec.get("board"):
            text = self.board_text(bid)
        mins = float(spec.get("minutes", 0))
        if mins > 0:
            a.action = {"type": "prop", "label": spec.get("label", ""), "anim": spec.get("anim", "idle"), "building": bid,
                        "until": w.t + mins, "start": w.t}
            self.sim.player_sys.fast_forward(mins)
        a.touch()
        self.sim.track(f"prop:{fk}")
        return {"ok": True, "text": text, "anim": spec.get("anim", "idle"), "minutes": mins, **extra}

    # ------------------------------------------------------------ v24：公告栏 ----
    BOARD_SKIP = ("move", "talk", "tick", "player.pos")

    def board_text(self, bid: str) -> str:
        """公告栏：最近 5 条重要的镇上事件（重要度 ≥ 4），按建筑类型加一条应景的告示。"""
        w = self.world
        b = w.buildings.get(bid)
        evs = [e for e in list(w.bus.recent)[::-1] if e.importance >= 4 and not e.type.startswith(self.BOARD_SKIP)][:5]
        lines = [f"· {e.text[:40]}" for e in evs]
        extra = {"school": "本周五家长会，请准时参加。", "clinic": "流感季，请佩戴口罩、勤洗手。", "hospital": "探视时间 15:00—20:00。",
                 "police": "寻物启事：一只橘猫走失于中心公园附近。", "cityhall": "市民议事会每周三晚举行，欢迎参加。",
                 "community": "本周六上午社区义诊，免费量血压。", "office": "本月团建投票截止周五。", "express": "双休日快递暂停派送。",
                 "library": "新书上架：《星湾地方志》。", "fire_station": "消防安全宣传月，免费检查燃气灶。", "bank": "警惕电信诈骗，不要泄露验证码。"}
        if b is not None and b.kind in extra:
            lines.insert(0, f"📌 {extra[b.kind]}")
        if not lines:
            return "公告栏上贴着几张褪色的告示，最近镇上挺平静。"
        return "公告栏：\n" + "\n".join(lines)

    # ------------------------------------------------------------ NPC 对话 ----
    def npc_talk(self, msg: dict) -> dict:
        a = self.player
        w = self.world
        bid = str(msg.get("target", ""))
        b = w.buildings.get(bid)
        if a is None or b is None:
            return {"ok": False, "error": "对方不在"}
        try:
            idx = int(msg.get("npc", 0))
        except (TypeError, ValueError):
            idx = 0
        role_key = str(msg.get("role", "guest"))
        text = str(msg.get("text", ""))[:200]
        roles = self._roles(b.kind)
        role = roles.get(role_key, "顾客")
        seed = abs(hash((bid, idx))) % 10000
        name = NPC_NAMES[seed % len(NPC_NAMES)]
        persona = PERSONAS[(seed // 7) % len(PERSONAS)]
        sid = f"npc:{bid}:{idx}"
        director = self.sim.director
        self.sim.track("npc_talk")
        if role_key in ("staff",):
            self.sim.track(f"staff_talk:{b.kind}")
        if director.enabled():
            sp = director.virtual(sid, name, role, b.name, persona)
            if role_key != "staff":
                sp["role"] = f"你是在{b.name}里的一位{role}，正在做自己的事，对方是陌生人（也许会成为朋友）。"
            director.start(sp, a, text, intent="对方走过来跟你说话" if not text else "对方在跟你聊天", channel="npc",
                           fallback=w.rng.choice(MOCK.get(role_key, MOCK["guest"])))
            return {"ok": True, "name": name, "role": role, "id": sid, "llm": True}
        line = w.rng.choice(MOCK.get(role_key, MOCK["guest"]))
        w.bus.send({"type": "talk_stream", "sid": "mock", "channel": "npc", "speaker": sid, "name": name, "text": line, "done": True})
        return {"ok": True, "name": name, "role": role, "id": sid, "llm": False}

    # ------------------------------------------------------------ 协议 ----
    def view(self, name, args):
        if name == "info":
            return self.info(str(args.get("target", "")))
        return None

    def command(self, client, msg):
        t = msg.get("type")
        if t == "prop_use":
            return self.prop_use(msg)
        if t == "npc_talk":
            return self.npc_talk(msg)
        return None
