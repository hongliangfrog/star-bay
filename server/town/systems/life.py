"""生活深度（v9，对标模拟人生 / 星露谷 / 动森）：
- 情绪加成 Moodlet：带时限的情绪加成，叠加出心情档位；影响工作效率、NPC 对话态度（写入 AI 提示词）
- 技能等级 1~10：技能值 0~1 → 等级，升级提示
- 心形等级：每 10 好感一颗心；2/4/6/8/10 心触发大模型生成的心动事件（私人剧情 + 纪念品 + 重要记忆）
- 生日：每位居民有生日；主人公生日好友送祝福与礼物
- 来信：好感高的居民偶尔写信（大模型），可能附礼物
- 图鉴：鱼 / 地标 / 美食 / 心动事件
- 每日回顾：昨天做了什么、心情曲线、新朋友、开销、成就，并附一句温暖总结
所有钱不变动（礼物是物品，不涉及货币），不影响经济守恒。
"""
from __future__ import annotations

import logging
import math

import yaml

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.life")


def _mk(sim):
    return sim.systems.get("life")


class LifeSystem(System):
    id, order, version = "life", 99, 1
    requires = ("player", "progress")

    def __init__(self, sim):
        super().__init__(sim)
        p = sim.content.dir / "life" / "moodlets.yaml"
        self.cfg: dict = yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}
        self.d: dict = self._blank()
        sim.life = self
        self._wrap_track()

    @staticmethod
    def _blank() -> dict:
        return {"collect": {"fish": [], "landmarks": [], "food": [], "hearts": []}, "hearts": {}, "skill_lv": {},
                "mood_hist": [], "day_stats": {"spent": 0.0, "friends": [], "achievements": [], "moodlets": []},
                "recap_day": -1, "letters_day": -1, "birthdays_done": {}}

    def save(self):
        return self.d

    def load(self, data, version):
        self.d = {**self._blank(), **(data or {})}

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 钩子：包装成长系统的 track ----
    def _wrap_track(self) -> None:
        orig = self.sim.track

        def track(trigger: str, n: float = 1, **ctx):
            inner = self.sim.systems.get("progress")
            (inner.track if inner else orig)(trigger, n, **ctx)
            try:
                self.on_track(trigger, ctx)
            except Exception:
                log.exception("生活系统触发失败")

        self.sim.track = track

    def on_track(self, trigger: str, ctx: dict) -> None:
        a = self.player
        if a is None:
            return
        tr = self.cfg.get("triggers", {})
        head = trigger.partition(":")[0]
        key = tr.get("track", {}).get(trigger) or tr.get("track", {}).get(head)
        if head == "service":
            key = tr.get("service", {}).get(trigger.partition(":")[2]) or key
        if key:
            self.add(a, key)
        if head == "service":
            self._collect_food(a)
        self._check_skills(a)

    # ------------------------------------------------------------ 情绪加成 ----
    def add(self, agent, key: str, note: str = "") -> None:
        spec = self.cfg.get("moodlets", {}).get(key)
        if spec is None or agent is None:
            return
        w = self.world
        ms = agent.ext.setdefault("moodlets", [])
        same = [m for m in ms if m["k"] == key]
        if len(same) >= int(spec.get("stack", 1)):
            same[0]["until"] = w.t + float(spec["minutes"])       # 刷新时长
        else:
            ms.append({"k": key, "until": w.t + float(spec["minutes"]), "note": note})
        agent.ext["moodlets"] = ms[-12:]
        # 心情影响情绪效价（AI 居民的对话与行为会读取）
        agent.emotion["valence"] = clamp(float(agent.emotion.get("valence", 0)) + float(spec["power"]) / 120.0, -1, 1)
        agent.touch()
        if agent.is_player:
            self.d["day_stats"].setdefault("moodlets", []).append(spec["name"])
            self.d["day_stats"]["moodlets"] = self.d["day_stats"]["moodlets"][-30:]
            w.bus.send({"type": "life_event", "kind": "moodlet", "key": key, "icon": spec.get("icon", ""), "name": spec["name"],
                        "power": spec["power"], "text": spec.get("text", "")})

    def active(self, agent) -> list[dict]:
        w = self.world
        ms = [m for m in agent.ext.get("moodlets", []) if m["until"] > w.t]
        agent.ext["moodlets"] = ms
        out = []
        for m in ms:
            spec = self.cfg.get("moodlets", {}).get(m["k"], {})
            if spec:
                out.append({"k": m["k"], "icon": spec.get("icon", ""), "name": spec["name"], "power": spec["power"],
                            "text": m.get("note") or spec.get("text", ""), "left": round(m["until"] - w.t)})
        return out

    def mood(self, agent) -> dict:
        act = self.active(agent)
        total = sum(float(m["power"]) for m in act)
        lv = next((x for x in self.cfg.get("levels", []) if total >= float(x["min"])), {"name": "平常", "icon": "🙂", "color": "#9fc6e0"})
        return {"score": round(total), "level": lv["name"], "icon": lv["icon"], "color": lv["color"], "moodlets": act}

    def mood_text(self, agent) -> str:
        """供大模型提示词使用：此刻的情绪来源。"""
        m = self.mood(agent)
        if not m["moodlets"]:
            return ""
        return f"【你此刻的心情】{m['level']}（" + "、".join(f"{x['name']}" for x in m["moodlets"][:4]) + "）"

    def _needs_moodlets(self, a) -> None:
        n = a.needs
        for k, key, th in (("hunger", "hungry", 25), ("energy", "tired", 20), ("social", "lonely", 20), ("hygiene", "dirty", 25)):
            if n.get(k, 100) < th:
                self.add(a, key)
        if a.money < 50:
            self.add(a, "broke")
        wk = str(self.world.weather.get("kind", ""))
        if wk in ("rain", "storm") and a.ext.get("held") != "umbrella" and not a.place:
            self.add(a, "wet")
        home = self.world.buildings.get(a.home)
        if home is not None and home.kind == "villa" and a.place == home.id:
            self.add(a, "luxury_home")

    # ------------------------------------------------------------ 技能等级 ----
    @staticmethod
    def level_of(v: float) -> int:
        return int(clamp(1 + (float(v) - 0.1) / 0.09, 1, 10))

    def skills(self, agent) -> list[dict]:
        names = self.cfg.get("skills", {})
        out = []
        for k, v in sorted(agent.skills.items(), key=lambda kv: -kv[1]):
            lv = self.level_of(v)
            base = 0.1 + (lv - 1) * 0.09
            out.append({"id": k, "name": names.get(k, k), "level": lv, "progress": round(clamp((float(v) - base) / 0.09, 0, 1), 2)})
        return out

    def _check_skills(self, a) -> None:
        lv = self.d["skill_lv"]
        for k, v in a.skills.items():
            new = self.level_of(v)
            old = int(lv.get(k, new))
            if new > old:
                name = self.cfg.get("skills", {}).get(k, k)
                self.add(a, "level_up", f"{name}升到了 {new} 级")
                self.world.bus.send({"type": "life_event", "kind": "skill", "skill": k, "name": name, "level": new,
                                     "text": f"{name}提升到 {new} 级！"})
                self.sim.player_sys.log(f"{name}升到 {new} 级")
            lv[k] = new

    # ------------------------------------------------------------ 心形 / 心动事件 ----
    def hearts_of(self, npc, a) -> int:
        return int(clamp(npc.r(a.id).affinity // 10, 0, 10))

    def _check_hearts(self) -> None:
        a = self.player
        w = self.world
        if a is None:
            return
        marks = [int(x) for x in self.cfg.get("heart_events", [2, 4, 6, 8, 10])]
        for oid in list(a.rel.keys()):
            npc = w.agents.get(oid)
            if npc is None or npc.is_player or not npc.alive:
                continue
            # 1.2 试玩修复：要真的认识（聊过天）而且人在你身边才触发——以前刘小满开局好感 29，第 1 天早上 8 点
            # 没见过面就弹「你看到了……我在画你」，主角当时在河畔小屋，对白莫名其妙
            rl = npc.r(a.id)
            if rl.talks < 1 and rl.familiarity < 8:
                continue
            if not sim_near(self.sim, npc, a):
                continue
            h = self.hearts_of(npc, a)
            done = int(self.d["hearts"].get(oid, 0))
            nxt = next((m for m in marks if done < m <= h), None)
            if nxt is not None:
                self.d["hearts"][oid] = nxt
                self._heart_event(npc, a, nxt)
                return      # 每小时最多一个心动事件

    def _heart_event(self, npc, a, hearts: int) -> None:
        w = self.world
        sim = self.sim
        fb_lines = {
            2: [f"{npc.name}：嘿，{a.name}，这个给你——我自己做的小东西，别嫌弃哈。"],
            4: [f"{npc.name}：其实我挺少跟人说这些……我小时候最想当的是{npc.interests[0] if npc.interests else '画家'}。", f"{npc.name}：跟你聊天，我总是很放松。"],
            6: [f"{npc.name}：还记得我们第一次见面吗？那时候我可没想到会和你这么聊得来。"],
            8: [f"{npc.name}：如果哪天你遇到难处，一定要告诉我。我会一直在。"],
            10: [f"{npc.name}：{a.name}，谢谢你出现在我的生活里。"],
        }

        def finish(title: str, lines: list, keepsake: str) -> None:
            lines = [ln.split("：", 1)[1] if ln.startswith("旁白：") else ln for ln in lines]
            self.d["collect"]["hearts"].append({"npc": npc.id, "name": npc.name, "hearts": hearts, "title": title, "day": w.day() + 1})
            self.add(a, "heart_event", f"和{npc.name}的{title}")
            self.add(npc, "heart_event", f"和{a.name}的{title}")
            npc.memory.add(w.t, f"和{a.name}之间发生了难忘的事：{title}", 9, "event", [a.id])
            a.memory.add(w.t, f"和{npc.name}：{title}", 9, "event", [npc.id])
            inv = sim.systems.get("inventory")
            if inv and keepsake:
                a.ext.setdefault("keepsakes", []).append({"from": npc.name, "name": keepsake, "day": w.day() + 1})
            w.bus.send({"type": "story_event", "kind": "scene", "title": f"💗 {npc.name} · {hearts} 心事件「{title}」",
                        "lines": [{"who": ln.split("：", 1)[0] if "：" in ln else "", "role": "npc" if "：" in ln else "narrator",
                                   "text": ln.split("：", 1)[1] if "：" in ln else ln} for ln in lines]
                        + ([{"who": "", "role": "narrator", "text": f"获得纪念品：{keepsake}"}] if keepsake else []),
                        "local": True})
            sim.player_sys.log(f"{npc.name} {hearts} 心事件：{title}")

        # v11：核心居民使用手写剧情骨架（标题 / 台词 / 纪念品固定），大模型只润色台词
        cc = getattr(sim, "core_cast", None)
        script = cc.heart_script(npc.id, hearts) if cc else None
        if script:
            s_lines = [str(x) for x in script["lines"]]
            s_title = str(script.get("title", "心动时刻"))
            s_keep = str(script.get("keepsake", "手写卡片"))
            if sim.director.enabled():
                async def polish():
                    sys, user = sim.prompts.render(
                        "life_writer", task=f"润色下面这段{npc.name}和主人公的「{hearts} 颗心」剧情台词：保持每一句的意思、顺序、句数与说话人不变，"
                                            f"只让语气更贴合人物、更自然，可以自然地提到你们共同的记忆。每句不超过 60 字。\n"
                                            + "\n".join(s_lines),
                        persona=sim.persona(npc), relation=sim.rel_desc(npc, a),
                        memories="\n".join(f"- {m.text}" for m in npc.memory.about(a.id, 6)) or "- 无", player=a.name,
                        format='{"lines": ["角色名：台词" 或 "旁白：句子"]}')
                    d = await sim.llm.chat_json(sys, user, "large", 600, 0.7, priority=True,
                                                validate=lambda x: isinstance(x.get("lines"), list) and len(x["lines"]) == len(s_lines))
                    finish(s_title, [str(x)[:80] for x in d["lines"]] if d else s_lines, s_keep)
                sim._spawn(polish())
            else:
                finish(s_title, s_lines, s_keep)
            return

        if sim.director.enabled():
            async def run():
                mems = npc.memory.about(a.id, 8)
                sys, user = sim.prompts.render(
                    "life_writer", task=f"写一段{npc.name}和主人公之间的「{hearts} 颗心」好感事件（10 颗心为满）。心数越高越亲密、越真挚。"
                                        f"写 3~5 句台词或旁白，并给一件有意义的纪念品。",
                    persona=sim.persona(npc), relation=sim.rel_desc(npc, a), memories="\n".join(f"- {m.text}" for m in mems) or "- 无",
                    player=a.name,
                    format='{"title": "事件标题（8 字内）", "lines": ["角色名：台词" 或 "旁白句子"], "keepsake": "纪念品（8 字内）"}')
                d = await sim.llm.chat_json(sys, user, "large", 600, 0.9, priority=True,
                                            validate=lambda x: isinstance(x.get("lines"), list) and x["lines"])
                if d:
                    finish(str(d.get("title", "心动时刻"))[:10], [str(x)[:80] for x in d["lines"][:6]], str(d.get("keepsake", ""))[:10])
                else:
                    finish("心动时刻", fb_lines.get(hearts, fb_lines[2]), "手写卡片")
            sim._spawn(run())
        else:
            finish("心动时刻", fb_lines.get(hearts, fb_lines[2]), "手写卡片")

    # ------------------------------------------------------------ 生日 ----
    def birthday_of(self, agent) -> int:
        """生日：一年中的第几天（稳定地由 id 推导）。"""
        return abs(hash(agent.id)) % clock.DAYS_PER_YEAR if not agent.ext.get("birthday") else int(agent.ext["birthday"])

    def _birthdays(self) -> None:
        w = self.world
        a = self.player
        doy = w.day() % clock.DAYS_PER_YEAR
        key = str(w.day())
        if self.d["birthdays_done"].get(key):
            return
        self.d["birthdays_done"] = {key: True}
        ps = self.sim.player_sys
        for ag in w.living():
            if self.birthday_of(ag) != doy:
                continue
            self.add(ag, "birthday")
            if ag.is_player:
                friends = [w.agents[o] for o, rl in ag.rel.items() if o in w.agents and w.agents[o].r(ag.id).affinity > 30][:4]
                for f in friends:
                    ps.message(f, ag, w.rng.choice(["生日快乐！🎂 今天要开开心心的！", "祝你生日快乐，晚上一起吃蛋糕吧！", "生日快乐～给你准备了一份小礼物！"]))
                    ag.ext.setdefault("inventory", {})["cake"] = ag.ext.get("inventory", {}).get("cake", 0) + 1
                w.bus.send({"type": "life_event", "kind": "birthday", "text": f"今天是你的生日！{len(friends)} 位朋友送来了祝福"})
            elif a is not None and ag.r(a.id).affinity > 25:
                ps.message(ag, a, w.rng.choice(["今天是我生日～", "嘿，今天我过生日，有空来找我玩呀！"]))
                w.bus.send({"type": "life_event", "kind": "npc_birthday", "npc": ag.id, "text": f"今天是{ag.name}的生日，送份礼物吧！"})

    # ------------------------------------------------------------ 来信 ----
    def _letter(self) -> None:
        w = self.world
        a = self.player
        if a is None or self.d["letters_day"] == w.day() or w.rng.random() > 0.35:
            return
        cands = [w.agents[o] for o, rl in a.rel.items() if o in w.agents and not w.agents[o].is_player and w.agents[o].r(a.id).affinity > 35]
        if not cands:
            return
        self.d["letters_day"] = w.day()
        npc = w.rng.choice(cands)
        sim = self.sim
        ps = sim.player_sys

        def deliver(text: str, gift: str) -> None:
            ps.message(npc, a, "💌 " + text)
            self.add(a, "letter", f"{npc.name}的来信")
            if gift and gift in sim.content.goods:
                inv = a.ext.setdefault("inventory", {})
                inv[gift] = inv.get(gift, 0) + 1
            w.bus.send({"type": "life_event", "kind": "letter", "npc": npc.id, "name": npc.name, "text": f"{npc.name}给你写了一封信",
                        "gift": sim.content.goods.get(gift, {}).get("name", "") if gift else ""})

        if sim.director.enabled():
            async def run():
                sys, user = sim.prompts.render(
                    "life_writer", task=f"以{npc.name}的口吻给主人公写一封简短的信（手机私信），60~120 字，聊聊最近的生活和对主人公的心意。",
                    persona=sim.persona(npc), relation=sim.rel_desc(npc, a),
                    memories="\n".join(f"- {m.text}" for m in npc.memory.about(a.id, 6)) or "- 无", player=a.name,
                    format='{"text": "信的内容", "gift": "cake|flowers|gift_box|snack|无"}')
                d = await sim.llm.chat_json(sys, user, "small", 400, 0.9, validate=lambda x: isinstance(x.get("text"), str))
                deliver(str(d["text"])[:200] if d else "最近好吗？突然想起你，就写几句话。有空一起喝咖啡呀。",
                        str(d.get("gift", "")) if d else "snack")
            sim._spawn(run())
        else:
            deliver("最近好吗？突然想起你，就写几句话。有空一起喝咖啡呀。", "snack")

    # ------------------------------------------------------------ 图鉴 ----
    def _collect_food(self, a) -> None:
        svc = self.sim.systems.get("service")
        s = svc.session if svc else None
        foods = set(self.cfg.get("collections", {}).get("food", []))
        items = [v["name"] for v in (s or {}).get("cart", {}).values()] if s else []
        for n in items:
            if n in foods and n not in self.d["collect"]["food"]:
                self.d["collect"]["food"].append(n)
                self.world.bus.send({"type": "life_event", "kind": "collect", "cat": "美食", "name": n, "text": f"图鉴新增美食：{n}"})

    def collect(self, cat: str, name: str) -> None:
        lst = self.d["collect"].setdefault(cat, [])
        if name and name not in lst:
            lst.append(name)
            self.world.bus.send({"type": "life_event", "kind": "collect", "cat": {"fish": "鱼类", "landmarks": "地标"}.get(cat, cat),
                                 "name": name, "text": f"图鉴新增：{name}"})

    # ------------------------------------------------------------ 每日回顾 ----
    def _recap(self) -> None:
        w = self.world
        a = self.player
        ps = self.sim.player_sys
        if a is None or ps is None or self.d["recap_day"] == w.day():
            return
        self.d["recap_day"] = w.day()
        day = w.day() - 1
        items = [x["text"] for x in ps.day_log if clock.day_index(x["t"]) == day][-10:]
        ds = self.d["day_stats"]
        hist = [h for h in self.d["mood_hist"] if h["day"] == day]
        recap = {"day": day + 1, "items": items, "mood": [h["score"] for h in hist], "friends": ds.get("friends", [])[-5:],
                 "moodlets": list(dict.fromkeys(ds.get("moodlets", [])))[-8:], "achievements": ds.get("achievements", [])[-5:],
                 "money": round(a.money + a.deposit), "summary": ""}
        self.d["day_stats"] = {"spent": 0.0, "friends": [], "achievements": [], "moodlets": []}
        fallback = ("昨天是充实的一天。" if len(items) >= 4 else "昨天过得平平淡淡，也挺好。") + "新的一天，星湾在等你。"

        def send(summary: str) -> None:
            recap["summary"] = summary
            w.bus.send({"type": "life_event", "kind": "recap", "recap": recap})

        if self.sim.director.enabled() and items:
            async def run():
                sys, user = self.sim.prompts.render(
                    "life_writer", task="根据主人公昨天做过的事，写一句温暖、有画面感的每日总结（30~50 字），像朋友在给你写日记。",
                    persona=f"{a.name}，星湾镇居民", relation="主人公本人", memories="\n".join(f"- {x}" for x in items), player=a.name,
                    format='{"summary": "一句总结"}')
                d = await self.sim.llm.chat_json(sys, user, "small", 200, 0.9, validate=lambda x: isinstance(x.get("summary"), str))
                send(str(d["summary"])[:80] if d else fallback)
            self.sim._spawn(run())
        else:
            send(fallback)

    # ------------------------------------------------------------ 生命周期 ----
    def on_hour(self):
        a = self.player
        w = self.world
        if a is None:
            return
        self._needs_moodlets(a)
        self._check_skills(a)
        self._check_hearts()
        m = self.mood(a)
        self.d["mood_hist"].append({"day": w.day(), "h": int(clock.hour(w.t)), "score": m["score"]})
        self.d["mood_hist"] = self.d["mood_hist"][-72:]
        h = clock.hour(w.t)
        if 6 <= h < 7:
            self._recap()
            self._birthdays()
        if 12 <= h < 13:
            self._letter()
        # AI 居民：少量随机情绪加成（按当前行动）
        tr = self.cfg.get("triggers", {}).get("action", {})
        for ag in w.living():
            if ag.is_player:
                continue
            act = (ag.action or {}).get("type")
            if act in tr and w.rng.random() < 0.3:
                self.add(ag, tr[act])

    def on_event(self, ev):
        a = self.player
        if a is None:
            return
        if ev.type == "player.achievement":
            self.add(a, "achievement")
            self.d["day_stats"].setdefault("achievements", []).append(ev.text[-20:])
        elif ev.type == "player.promoted":
            self.add(a, "promoted")
        elif ev.type == "traffic.fine" and a.id in ev.actors:
            self.add(a, "fined")
        elif ev.type == "city.era":
            for ag in self.world.living():
                self.add(ag, "new_era")

    events = ("player.achievement", "player.promoted", "traffic.fine", "city.era")

    # ------------------------------------------------------------ 视图 ----
    def view(self, name, args):
        a = self.player
        if a is None:
            return None
        if name == "mood":
            return self.mood(a)
        if name == "profile":
            w = self.world
            hearts = []
            for oid, rl in a.rel.items():
                npc = w.agents.get(oid)
                if npc and not npc.is_player and rl.familiarity > 3:
                    hearts.append({"id": oid, "name": npc.name, "hearts": self.hearts_of(npc, a), "tag": npc.r(a.id).tag,
                                   "birthday": clock.date_str(self.birthday_of(npc) * clock.MIN_PER_DAY)})
            hearts.sort(key=lambda x: -x["hearts"])
            col = self.cfg.get("collections", {})
            return {"mood": self.mood(a), "skills": self.skills(a), "hearts": hearts[:20],
                    "collect": {k: {"got": v, "all": col.get(k, [])} for k, v in self.d["collect"].items()},
                    "keepsakes": a.ext.get("keepsakes", [])[-20:], "mood_hist": self.d["mood_hist"][-24:],
                    "birthday": clock.date_str(self.birthday_of(a) * clock.MIN_PER_DAY)}
        if name == "overlay":
            return self.overlay(str(args.get("mode", "happiness")))
        return None

    # ------------------------------------------------------------ 城市信息视图 ----
    def overlay(self, mode: str) -> dict:
        """按建筑给出 0~1 的数值（客户端着色）+ 服务覆盖圆。"""
        w = self.world
        cs = self.sim.citizens
        out = {}
        circles = []
        blds = [b for b in w.buildings.values() if b.status in ("open", "construction")]
        if mode == "happiness":
            per: dict[str, list] = {}
            for ag in w.living():
                if ag.home:
                    per.setdefault(ag.home, []).append(ag.happiness / 100)
            if cs:
                for c in cs.cit.values():
                    if c.get("home"):
                        per.setdefault(c["home"], []).append(float(c["happy"]) / 100)
            for bid, v in per.items():
                out[bid] = round(sum(v) / len(v), 3)
        elif mode == "land":
            for b in blds:
                near = sum(1 for o in blds if abs(o.x - b.x) + abs(o.z - b.z) < 120 and o.id != b.id)
                shops = sum(1 for o in blds if o.id in w.businesses and abs(o.x - b.x) + abs(o.z - b.z) < 150)
                out[b.id] = round(clamp(near / 30 + shops / 15 + (b.h / 150), 0, 1), 3)
        elif mode == "service":
            rad = {"school": 220, "hospital": 400, "clinic": 220, "park": 250, "pocket_park": 150, "bus_stop": 150, "metro_station": 300,
                   "police": 300, "fire_station": 350, "library": 200, "sky_garden": 300, "kindergarten": 200}
            for b in blds:
                if b.kind in rad and b.status == "open":
                    circles.append({"x": b.x, "z": b.z, "r": rad[b.kind], "kind": b.kind})
        elif mode == "construction":
            for b in blds:
                if b.status == "construction":
                    out[b.id] = 1.0
                elif b.ext.get("by_ai"):
                    out[b.id] = 0.6
        elif mode == "density":
            per2: dict[str, int] = {}
            for ag in w.living():
                if ag.home:
                    per2[ag.home] = per2.get(ag.home, 0) + 1
            if cs:
                for c in cs.cit.values():
                    if c.get("home"):
                        per2[c["home"]] = per2.get(c["home"], 0) + 1
            mx = max(per2.values()) if per2 else 1
            out = {k: round(v / mx, 3) for k, v in per2.items()}
        return {"mode": mode, "values": out, "circles": circles}

    def command(self, client, msg):
        t = msg.get("type")
        if t == "photo_taken":
            a = self.player
            if a:
                self.add(a, "photo")
                self.sim.track("photo")
            return {"ok": True}
        return None


def sim_near(sim, npc, a, radius: float = 40.0) -> bool:
    """心动事件只在两人碰面时发生：同一建筑，或 40 米内。"""
    if npc.place and npc.place == a.place:
        return True
    try:
        return math.dist(npc.pos, a.pos) <= radius
    except (TypeError, ValueError):
        return False
