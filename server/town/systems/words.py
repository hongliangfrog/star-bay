"""话语即行动（v12，Words Matter）：让玩家说的每一句话都有真实的后果。

1. 请求（favor）：自由对话里提出请求（陪我去海边 / 帮我办聚会 / 送我点东西 / 帮忙），
   大模型按人设与关系判断答应与否；答应 → 写入双方承诺，到点 NPC 真的去做
2. 心结（heart quest）：核心居民每天一个具体的小烦恼（大模型生成，模板兜底）；
   对话里大模型给出"被打动程度"（moved 0~30 / 轮），累计到 100 即解决 → 好感 + 记忆 + 奖励
3. 传话（tell）：值得转告的话进入第三人的记忆；推送 words_relay（客户端画消息光弧）；
   第三人下次见到主人公会提起
4. 承诺（promise）：NPC 答应 / 主人公答应的事到期检查：兑现 → 好感 +；爽约 → 好感 −，并在下次见面时提起
5. 记得你（recall）：打招呼时挑 1 条最重要的相关记忆，要求 NPC 自然地提起；推送 recall 事件
6. 喜好（likes / dislikes）：送礼按喜好结算倍率（content/agents/core/*.yaml）

安全：所有大模型动作走白名单与数值上限；地点必须存在；不涉及金钱转移（奖励只有好感 / 物品 / 记忆 / 情绪）。
没有大模型时：用关键词启发式判定请求与打动程度，保证核心循环在 mock 模式下也能玩。
"""
from __future__ import annotations

import logging
import re

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.words")

WORDS_ACTIONS = """- {"do": "favor", "kind": "accompany|party|gift|help", "place": "地点 id", "hour": 9~22, "accept": true/false}：对方向你提出请求时，按你的性格和你们的关系决定答不答应（关系一般时可以拒绝或讨价还价）；答应了就一定要做到
- {"do": "moved", "score": 0~30}：如果你有【心结】，对方这句话有多打动你、有多帮到你（空话 0~5，真诚具体的关心 10~20，真正解决问题 25~30）
- {"do": "tell", "to": "居民 id", "gist": "不超过20字"}：对方说的事如果你觉得值得告诉某位熟人（好消息、八卦、托你带的话），就转告 TA
- {"do": "promise", "what": "不超过16字", "hour": 9~22, "place": "地点 id"}：对方答应了你一件事（比如"明天来帮我"），记下这个约定
- {"do": "challenge"}：如果你有【可以托付的事】，并且对方愿意帮忙，就正式拜托 TA（会弹出挑战）
- {"do": "join_party"}：对方邀请你一起去山海界降妖时，如果你愿意（取决于你的性格、胆量和你们的关系），就加入 TA 的队伍
- {"do": "start_invasion"}：（只有镇长林晓可用）对方说准备好迎战外星入侵时，下令集合守备队、开始下一潮保卫战"""

# 心结模板（大模型不可用时）：按居民定制，{player} 为主人公名
QUEST_POOL = {
    "su_qing": [
        {"title": "新甜点没人捧场", "need": "想听听真实意见，或者有人愿意尝一口", "hint": "去咖啡馆点单，或者真诚地夸夸她的手艺"},
        {"title": "和舅舅闹别扭", "need": "想找人说说心里话，又怕被说幼稚", "hint": "耐心听她说，站在她这边想想"},
    ],
    "wang_jianguo": [
        {"title": "老花镜找不到了", "need": "看不清棋盘，心里发闷", "hint": "陪他聊聊，或者帮他想想放在哪儿了"},
        {"title": "想念老朋友", "need": "想有人听他讲讲从前的事", "hint": "问问他过去的星湾是什么样"},
    ],
    "liu_xiaoman": [
        {"title": "画被人笑话了", "need": "需要一点鼓励，让她相信自己", "hint": "具体地夸她的画，告诉她慢慢来"},
        {"title": "复学的钱还差一点", "need": "心里焦虑，想知道自己该不该继续", "hint": "帮她理一理，或者陪她想想办法"},
    ],
    "lin_xiao": [
        {"title": "预算会开砸了", "need": "被议员质疑，想听一句公道话", "hint": "问问她到底遇到了什么，给她一点支持"},
        {"title": "太久没休息了", "need": "累，但放不下工作", "hint": "劝她休息一下，约她去走走"},
    ],
    "zhou_yu": [
        {"title": "病人不听医嘱", "need": "无力感，想被理解", "hint": "听她说，肯定她的坚持"},
        {"title": "午饭又忘了吃", "need": "身体有点撑不住", "hint": "提醒她吃饭，或者给她带点吃的"},
    ],
}

FAVOR_WORDS = {
    "accompany": ("陪我", "一起去", "一起走", "陪你", "约你", "去看", "散步", "看日落", "看海"),
    "party": ("聚会", "派对", "生日会", "办个", "庆祝"),
    "gift": ("送我", "给我", "借我"),
    "help": ("帮我", "帮忙", "能不能", "可以帮", "麻烦你"),
}
WARM_WORDS = ("谢谢", "辛苦", "别担心", "我陪你", "我相信", "你很好", "很厉害", "慢慢来", "我在", "理解", "支持",
              "喜欢", "好吃", "好看", "加油", "没关系", "一起", "我帮你", "放心")
PLACE_WORDS = {"海边": "park", "公园": "park", "广场": "plaza", "咖啡": "cafe", "饭馆": "restaurant", "餐厅": "restaurant",
               "酒吧": "bar", "图书馆": "library", "健身": "gym", "社区": "community"}


class WordsSystem(System):
    id, order, version = "words", 95, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.d = {"quests": {}, "promises": [], "relays": 0, "recalled": {}, "quest_day": -1, "solved": 0}
        sim.words = self
        self._hook()

    def save(self):
        return self.d

    def load(self, data, version):
        self.d.update(data or {})

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def _cast(self) -> dict:
        cc = getattr(self.sim, "core_cast", None)
        return cc.cast if cc else {}

    # ================================================================ 钩子 ====
    def _hook(self) -> None:
        """包装：对话提示词（加心结 / 记忆 / 喜好 / 可转告的人）、可用动作、对话结果处理。"""
        from ..agents import dialogue_llm as dl

        if WORDS_ACTIONS not in dl.TALK_ACTIONS:
            dl.TALK_ACTIONS = dl.TALK_ACTIONS + "\n" + WORDS_ACTIONS
        director = getattr(self.sim, "director", None)
        if director is not None:
            orig_from = director.from_agent
            orig_start = director.start

            def from_agent(npc, player, query: str = "", role: str = "") -> dict:
                sp = orig_from(npc, player, query, role)
                extra = self.prompt_extra(npc, player)
                if extra:
                    sp["extra"] = (sp.get("extra", "") + "\n" + extra).strip()
                return sp

            def start(sp, player, text, intent="聊天", outcome="", actions=None, extra="", on_done=None, fallback="", channel="talk"):
                acts = actions if actions is not None else dl.TALK_ACTIONS
                return orig_start(sp, player, text, intent, outcome, acts, extra, on_done, fallback, channel)

            director.from_agent = from_agent
            director.start = start

    def install_player_hooks(self) -> None:
        ps = self.sim.player_sys
        if ps is None or getattr(ps, "_words_hooked", False):
            return
        ps._words_hooked = True
        orig_done = ps._llm_done

        def _llm_done(npc_id, said, reply, acts, mem_imp, ending):
            extra_notes = self.apply_actions(npc_id, said, acts)
            orig_done(npc_id, said, reply, acts, mem_imp, ending)
            if extra_notes:
                self.world.bus.send({"type": "words_result", "npc": npc_id, "notes": extra_notes})

        ps._llm_done = _llm_done
        # mock 模式（无大模型）：包装对话选择，自由输入时用启发式生成动作
        orig_choose = ps.talk_choose

        def talk_choose(choice: str, text: str | None = None) -> dict:
            npc_id = (ps.dialogue or {}).get("npc")
            out = orig_choose(choice, text)
            try:
                if text and npc_id and not out.get("llm"):
                    notes = self.apply_actions(npc_id, text, self.heuristic_actions(npc_id, text))
                    if notes:
                        out.setdefault("notes", []).extend(notes)
                        self.world.bus.send({"type": "words_result", "npc": npc_id, "notes": notes})
            except Exception:
                log.exception("words mock")
            return out

        ps.talk_choose = talk_choose

    def setup(self) -> None:
        self.install_player_hooks()

    def on_load(self) -> None:
        self.install_player_hooks()

    # ================================================================ 提示词 ====
    def prompt_extra(self, npc, player) -> str:
        w = self.world
        out = []
        q = self.d["quests"].get(npc.id)
        if q and not q.get("solved"):
            out.append(f"【你今天的心结】{q['title']}：{q['need']}。（不要直接说出来，除非对方问起或者聊到；"
                       f"对方的话如果打动了你、帮到了你，用 moved 动作打分。当前被打动程度 {int(q['progress'])}/100）")
        # 记得你：最重要的一条相关记忆
        mems = sorted(npc.memory.about(player.id, 12), key=lambda m: -m.importance) if hasattr(npc.memory, "about") else []
        mems = [m for m in mems if w.t - m.t > 60]
        if mems:
            m = mems[0]
            out.append(f"【你特别记得】{m.text}（找一个自然的时机提起它，让对方感到你记得）")
        # 爽约 / 兑现
        for p in self.d["promises"]:
            if p.get("npc") == npc.id and p.get("status") in ("broken", "kept") and not p.get("mentioned"):
                out.append(f"【你们的约定】{p['what']}——对方{'没有来，你有点失落' if p['status'] == 'broken' else '说到做到，你很开心'}，"
                           f"这次见面提一句")
                p["mentioned"] = True
                break
        # 喜好
        c = self._cast().get(npc.id, {})
        if c.get("likes"):
            out.append(f"【你喜欢】{'、'.join(c['likes'][:5])}；【你不喜欢】{'、'.join(c.get('dislikes', [])[:3])}")
        # 可以转告的熟人
        friends = self._friends(npc, 4)
        if friends:
            out.append("【你常联系的熟人（tell 动作可用的 id）】" + "；".join(f"{f.name}={f.id}" for f in friends))
        # v13：你手上有一个可以托付给对方的冒险挑战
        adv = getattr(self.sim, "adventure", None)
        if adv is not None:
            mine = [c for c in adv.defs.values() if c.get("giver") == npc.id and adv._unlocked(c)]
            if mine:
                c = mine[0]
                out.append(f"【你可以托付的事】「{c['title']}」（{str(c.get('lines', {}).get('intro', ''))[:40]}）。"
                           f"对方问有没有需要帮忙、或聊到相关话题时，可以用 {{\"do\": \"challenge\"}} 动作正式拜托 TA")
        # v19：林晓是守备队长——下一潮保卫战
        inv = getattr(self.sim, "invasion", None)
        if inv is not None and npc.id == "lin_xiao" and inv.next_wave():
            nw = inv._wave(inv.next_wave()) or {}
            out.append(f"【守备队】外星虚噬族随时可能来袭，下一潮是「{nw.get('title', '无尽模式')}」。"
                       f"对方说准备好了，就用 {{\"do\": \"start_invasion\"}} 下令开始")
        places = [bid for bid in ("park", "plaza", "cafe", "restaurant", "bar", "library", "community") if bid in w.buildings]
        out.append("【可用地点 id】" + "、".join(f"{w.buildings[b].name}={b}" for b in places))
        return "\n".join(out)

    def _friends(self, npc, n: int) -> list:
        w = self.world
        cand = []
        for oid, rl in npc.rel.items():
            o = w.agents.get(oid)
            if o is None or o.is_player or not o.alive:
                continue
            cand.append((rl.affinity + rl.familiarity * 0.5, o))
        cand.sort(key=lambda x: -x[0])
        return [o for _, o in cand[:n]]

    # ================================================================ 动作 ====
    def apply_actions(self, npc_id: str, said: str, acts: list) -> list:
        w = self.world
        a = self.player
        npc = w.agents.get(npc_id)
        if a is None or npc is None:
            return []
        notes = []
        for act in acts or []:
            if not isinstance(act, dict):
                continue
            do = str(act.get("do", ""))
            try:
                if do == "favor":
                    notes += self._favor(npc, a, act, said)
                elif do == "moved":
                    notes += self._moved(npc, a, act)
                elif do == "tell":
                    notes += self._tell(npc, a, act, said)
                elif do == "promise":
                    notes += self._promise(npc, a, act, by="player")
                elif do == "join_party":
                    comp = getattr(self.sim, "companions", None)
                    if comp:
                        r = comp.invite(npc.id)
                        notes.append(("⚔ " + r.get("text", "")) if r.get("ok") else ("🙅 " + r.get("error", "")))
                elif do == "start_invasion":
                    inv = getattr(self.sim, "invasion", None)
                    if inv and npc.id == "lin_xiao" and inv.next_wave():
                        self.world.bus.send({"type": "inv_call", "wave": inv.next_wave(), "npc": npc.id, "name": npc.name})
                        notes.append("🛸 林晓：守备队集合！")
                elif do == "challenge":
                    adv = getattr(self.sim, "adventure", None)
                    cid = next((k for k, c in (adv.defs.items() if adv else []) if c.get("giver") == npc.id and adv._unlocked(c)), None)
                    if adv and cid:
                        adv.offer(cid)
                        notes.append(f"🏃 {npc.name}有件事想拜托你：{adv.defs[cid]['title']}")
            except Exception:
                log.exception("words action %s", do)
        return notes

    def _place(self, act: dict, said: str = "") -> str:
        w = self.world
        p = str(act.get("place", ""))
        if p in w.buildings:
            return p
        for k, v in PLACE_WORDS.items():
            if k in said and v in w.buildings:
                return v
        return "plaza" if "plaza" in w.buildings else next(iter(w.buildings))

    @staticmethod
    def _hour(act: dict, default: float = 18.0) -> float:
        try:
            return clamp(float(act.get("hour", default)), 9, 22)
        except (TypeError, ValueError):
            return default

    def _favor(self, npc, a, act: dict, said: str) -> list:
        w = self.world
        rl = npc.r(a.id)
        kind = str(act.get("kind", "accompany"))
        if kind not in ("accompany", "party", "gift", "help"):
            kind = "help"
        accept = bool(act.get("accept", False))
        # 硬门槛：关系太差时即使大模型答应也不执行
        need = {"accompany": 10, "party": 30, "gift": 20, "help": 5}[kind]
        if rl.affinity < need:
            accept = False
        if not accept:
            npc.memory.add(w.t, f"{a.name}请我{self._kind_label(kind)}，我没答应", 4, "dialogue", [a.id])
            w.bus.send({"type": "words_favor", "npc": npc.id, "name": npc.name, "kind": kind, "accept": False})
            return [f"🙅 {npc.name}婉拒了"]
        place = self._place(act, said)
        hh = self._hour(act)
        t = clock.next_time_of_day(w.t + 45, hh)
        what = {"accompany": "一起走走", "party": "办个小聚会", "gift": "带份礼物", "help": "来帮忙"}[kind]
        pid = f"pr{self.d.get('seq', 0)}"
        self.d["seq"] = self.d.get("seq", 0) + 1
        self.d["promises"].append({"id": pid, "npc": npc.id, "by": "npc", "kind": kind, "what": f"{npc.name}答应{what}",
                                   "place": place, "t": t, "status": "open"})
        kind_b = w.buildings[place].kind
        activity = {"cafe": "coffee", "park": "walk_park", "restaurant": "eat_out", "plaza": "hangout"}.get(kind_b, "hangout")
        if activity == "hangout" and kind_b != "plaza":
            place = "plaza" if "plaza" in w.buildings else place
        for x, y in ((a, npc), (npc, a)):
            x.commitments.append({"t": t, "place": place, "activity": activity, "with": y.id, "what": what})
        npc.memory.add(w.t, f"答应了{a.name}：{clock.full_str(t)} 在{w.buildings[place].name}{what}", 7, "dialogue", [a.id])
        rl.affinity = clamp(rl.affinity + 2, -100, 100)
        if kind == "party":
            soc = getattr(self.sim, "society", None)
            if soc is not None and hasattr(soc, "schedule_gathering"):
                try:
                    soc.schedule_gathering("party", f"{npc.name}的小聚会", place, t, 120, text=f"{npc.name}在{w.buildings[place].name}办了个小聚会")
                except Exception:
                    log.debug("schedule_gathering 失败")
        w.bus.send({"type": "words_favor", "npc": npc.id, "name": npc.name, "kind": kind, "accept": True,
                    "place": place, "place_name": w.buildings[place].name, "time": clock.full_str(t)})
        self.sim.track("favor")
        return [f"🤝 {npc.name}答应了：{clock.clock_str(t)} 在{w.buildings[place].name}{what}"]

    @staticmethod
    def _kind_label(kind: str) -> str:
        return {"accompany": "陪我", "party": "办聚会", "gift": "送东西", "help": "帮忙"}.get(kind, "帮忙")

    def _moved(self, npc, a, act: dict) -> list:
        w = self.world
        q = self.d["quests"].get(npc.id)
        if not q or q.get("solved"):
            return []
        try:
            s = clamp(float(act.get("score", 0)), 0, 30)
        except (TypeError, ValueError):
            s = 0
        if s <= 0:
            return []
        # 默契连击：本次对话里连续打动 → 倍率
        combo = int(q.get("combo", 0)) + 1 if s >= 8 else 0
        q["combo"] = combo
        mult = 1.0 + min(combo - 1, 3) * 0.25 if combo > 1 else 1.0
        gain = s * mult
        q["progress"] = clamp(float(q["progress"]) + gain, 0, 100)
        w.bus.send({"type": "words_moved", "npc": npc.id, "name": npc.name, "gain": round(gain), "progress": round(q["progress"]),
                    "combo": combo, "title": q["title"]})
        notes = [f"💗 心意 +{gain:.0f}（{int(q['progress'])}/100）" + (f"  默契 ×{combo}" if combo > 1 else "")]
        if q["progress"] >= 100:
            notes += self._solve(npc, a, q)
        return notes

    def _solve(self, npc, a, q: dict) -> list:
        w = self.world
        q["solved"] = True
        self.d["solved"] += 1
        rl = npc.r(a.id)
        rl.affinity = clamp(rl.affinity + 8, -100, 100)
        rl.trust = clamp(rl.trust + 6, 0, 100)
        npc.memory.add(w.t, f"{a.name}帮我解开了心结「{q['title']}」，我很感激", 9, "event", [a.id])
        a.memory.add(w.t, f"帮{npc.name}解开了心结「{q['title']}」", 7, "event", [npc.id])
        life = self.sim.systems.get("life")
        if life:
            life.add(a, "deep_talk", f"帮{npc.name}解开心结")
            life.add(npc, "deep_talk", f"{a.name}懂我")
        # 口碑：好消息自动传给 NPC 的一位好友
        fr = self._friends(npc, 1)
        if fr:
            self._relay(npc, fr[0], a, f"{a.name}帮了我一个大忙")
        w.bus.send({"type": "words_solved", "npc": npc.id, "name": npc.name, "title": q["title"]})
        # 1.2（计划 4.4 世界标记 + 统一事件日志）：心结解开写成世界标记（剧情 / 冒险线以后可读），并作为事件进晨报
        flags = w.meta.setdefault("flags", {})
        flags[f"heart:{npc.id}"] = int(flags.get(f"heart:{npc.id}", 0)) + 1
        w.bus.emit("heart_solved", f"{a.name}帮{npc.name}解开了心结「{q['title']}」", [a.id, npc.id], 7)
        self.sim.track("heart_quest")
        if self.sim.player_sys:
            self.sim.player_sys.log(f"帮{npc.name}解开了心结「{q['title']}」")
        return [f"✨ 心结解开：{q['title']}（好感 +8，信任 +6）"]

    def _tell(self, npc, a, act: dict, said: str) -> list:
        w = self.world
        to = w.agents.get(str(act.get("to", "")))
        if to is None or to.is_player or to.id == npc.id or not to.alive:
            return []
        gist = str(act.get("gist", "") or said)[:24]
        if not gist:
            return []
        self._relay(npc, to, a, gist)
        return [f"💬 {npc.name}会把这事告诉{to.name}"]

    def _relay(self, src, dst, player, gist: str) -> None:
        w = self.world
        dst.memory.add(w.t, f"听{src.name}说，{player.name}：{gist}", 6, "gossip", [player.id, src.id])
        self.d["relays"] += 1
        w.bus.send({"type": "words_relay", "from": src.id, "to": dst.id, "from_name": src.name, "to_name": dst.name, "gist": gist})

    def _promise(self, npc, a, act: dict, by: str) -> list:
        w = self.world
        what = str(act.get("what", ""))[:20]
        if not what:
            return []
        place = self._place(act)
        t = clock.next_time_of_day(w.t + 60, self._hour(act))
        self.d["seq"] = self.d.get("seq", 0) + 1
        self.d["promises"].append({"id": f"pp{self.d['seq']}", "npc": npc.id, "by": by, "kind": "promise",
                                   "what": f"你答应{npc.name}：{what}", "place": place, "t": t, "status": "open"})
        npc.memory.add(w.t, f"{a.name}答应我：{what}", 6, "dialogue", [a.id])
        return [f"📌 约定：{clock.full_str(t)} {what}"]

    # ================================================================ 启发式（mock） ====
    def heuristic_actions(self, npc_id: str, text: str) -> list:
        w = self.world
        a = self.player
        npc = w.agents.get(npc_id)
        if npc is None or a is None or not text:
            return []
        acts = []
        for kind, kws in FAVOR_WORDS.items():
            if any(k in text for k in kws):
                rl = npc.r(a.id)
                accept = rl.affinity + npc.p("A") * 30 > 25
                m = re.search(r"(\d{1,2})\s*点", text)
                hh = int(m.group(1)) if m else 18
                if m and hh < 12 and any(k in text for k in ("下午", "晚上", "傍晚", "今晚")):
                    hh += 12
                acts.append({"do": "favor", "kind": kind, "accept": accept, "hour": hh})
                break
        if npc_id == "lin_xiao" and any(k in text for k in ("准备好了", "开始保卫战", "出发", "保卫星湾", "我来守")):
            acts.append({"do": "start_invasion"})
        if any(k in text for k in ("一起去秘境", "陪我去秘境", "组队", "同行", "一起冒险")):
            acts.append({"do": "join_party"})
        elif any(k in text for k in ("需要帮忙", "帮你", "有什么事", "委托", "挑战", "冒险")):
            acts.append({"do": "challenge"})
        warm = sum(1 for k in WARM_WORDS if k in text)
        q = self.d["quests"].get(npc_id)
        if q and not q.get("solved"):
            hit = sum(1 for ch in re.findall(r"[\u4e00-\u9fff]{2}", q["need"] + q["title"]) if ch in text)
            score = min(30, warm * 6 + hit * 5 + min(len(text), 40) // 8)
            if score > 0:
                acts.append({"do": "moved", "score": score})
        return acts

    # ================================================================ 每日 / 每小时 ====
    def on_hour(self) -> None:
        w = self.world
        a = self.player
        if a is None:
            return
        day = w.day()
        if self.d["quest_day"] != day and clock.hour(w.t) >= 6:
            self.d["quest_day"] = day
            self._new_quests()
        self._check_promises(a)

    def _new_quests(self) -> None:
        w = self.world
        sim = self.sim
        self.d["quests"] = {}
        for nid in self._cast():
            npc = w.agents.get(nid)
            if npc is None or not npc.alive:
                continue
            pool = QUEST_POOL.get(nid) or [{"title": "有点心事", "need": "想找人聊聊", "hint": "陪 TA 说说话"}]
            base = pool[(w.day() + hash(nid)) % len(pool)]
            self.d["quests"][nid] = {**base, "progress": 0.0, "solved": False, "combo": 0}
            if sim.director.enabled() and sim.llm.available(w.speed):
                sim._spawn(self._gen_quest(npc))
        w.bus.send({"type": "words_quests", "quests": self.quests_view()})

    async def _gen_quest(self, npc) -> None:
        sim = self.sim
        mems = "\n".join(f"- {m.text}" for m in npc.memory.recent(8)) if hasattr(npc.memory, "recent") else "- 无"
        sys, user = sim.prompts.render(
            "life_writer", task=f"根据{npc.name}的人设和最近的经历，写出 TA 今天心里的一个具体的小烦恼（不是大事，是生活里真实的小事），"
                                "以及别人怎样才能帮到 TA。",
            persona=sim.persona(npc), relation="", memories=mems, player="",
            format='{"title": "8字内", "need": "TA 需要什么（20字内）", "hint": "给玩家的提示（20字内）"}')
        d = await sim.llm.chat_json(sys, user, "small", 300, 0.9,
                                    validate=lambda x: all(isinstance(x.get(k), str) and x.get(k) for k in ("title", "need", "hint")))
        q = self.d["quests"].get(npc.id)
        if d and q and q.get("progress", 0) == 0:
            q.update({"title": d["title"][:10], "need": d["need"][:24], "hint": d["hint"][:24]})
            self.world.bus.send({"type": "words_quests", "quests": self.quests_view()})

    def _check_promises(self, a) -> None:
        w = self.world
        for p in self.d["promises"]:
            if p["status"] != "open" or w.t < p["t"] + 30:
                continue
            npc = w.agents.get(p["npc"])
            if npc is None:
                p["status"] = "void"
                continue
            b = w.buildings.get(p["place"])
            player_there = b is not None and (a.place == b.id or (a.pos and self._near(a.pos, b.door, 25)))
            rl = npc.r(a.id)
            if player_there:
                p["status"] = "kept"
                self.sim.track("promise_kept", 1, npc=npc.id)   # 1.2：主线目标「兑现一个约定」
                rl.affinity = clamp(rl.affinity + 5, -100, 100)
                rl.trust = clamp(rl.trust + 4, 0, 100)
                npc.memory.add(w.t, f"和{a.name}的约定兑现了：{p['what']}", 7, "event", [a.id])
                life = self.sim.systems.get("life")
                if life:
                    life.add(a, "good_chat", p["what"][:12])
                w.bus.send({"type": "words_promise", "npc": npc.id, "name": npc.name, "status": "kept", "what": p["what"]})
            else:
                p["status"] = "broken"
                rl.affinity = clamp(rl.affinity - 4, -100, 100)
                rl.trust = clamp(rl.trust - 5, 0, 100)
                npc.memory.add(w.t, f"{a.name}没有来赴约（{p['what']}），我有点失落", 7, "event", [a.id])
                w.bus.send({"type": "words_promise", "npc": npc.id, "name": npc.name, "status": "broken", "what": p["what"]})
        self.d["promises"] = [p for p in self.d["promises"] if p["status"] == "open" or w.t - p["t"] < 3 * 1440][-40:]

    @staticmethod
    def _near(p, q, r: float) -> bool:
        return (p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 < r * r

    # ================================================================ 视图 ====
    def quests_view(self) -> list:
        w = self.world
        out = []
        for nid, q in self.d["quests"].items():
            npc = w.agents.get(nid)
            if npc:
                out.append({"npc": nid, "name": npc.name, "title": q["title"], "hint": q["hint"],
                            "progress": round(q["progress"]), "solved": bool(q.get("solved"))})
        return out

    def view(self, name, args):
        if name == "quests":
            return {"quests": self.quests_view()}
        if name == "promises":
            return {"promises": [{**p, "time": clock.full_str(p["t"])} for p in self.d["promises"] if p["status"] == "open"]}
        if name == "quest":
            q = self.d["quests"].get(str(args.get("npc", "")))
            return {"quest": {k: q[k] for k in ("title", "hint", "progress", "solved")} if q else None}
        return None
