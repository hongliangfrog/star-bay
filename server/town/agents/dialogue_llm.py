"""大模型驱动的对话导演（v4）：人设 + 身份职责 + 情境 + 关系 + 记忆 + 可用动作 → 流式回复。

- 真实居民（Agent）与虚拟岗位 NPC（值班店员、出租车司机等）使用同一套接口（Speaker 字典）。
- 回复逐段以 talk_stream 消息推送（text 为累计可见文本），结束时回调 on_done(reply, actions)。
- 大模型只能"提出"动作（<<ACT>> JSON），由调用方校验后执行；不可用 / 超时 / 出错时回落到 Mock。
"""
from __future__ import annotations

import asyncio
import json
import logging
import re

from ..engine import clock
from ..llm.safety import SAFETY

log = logging.getLogger("town.dialogue_llm")

ACT_MARK = "<<ACT>>"
_quote = re.compile(r'^[\s"“「『]+|[\s"”」』]+$')

TALK_ACTIONS = """- {"do": "affinity", "delta": -4~4}：你对这次交流的感受（喜欢就加，被冒犯就减）
- {"do": "remember", "note": "不超过20字"}：记下对方给你的印象或约定
- {"do": "invite", "place": "cafe|park|restaurant", "hour": 15~21}：你主动约对方（关系要足够好）
- {"do": "share_rumor"}：把你听说的一条小镇消息告诉对方（关系要足够好）
- {"do": "end"}：你想结束这次谈话"""

STAFF_ACTIONS = """- {"do": "recommend", "item": "菜单里的 id"}：向顾客推荐一样东西
- {"do": "add_order", "item": "菜单里的 id", "qty": 1}：顾客明确说要点某样东西时，帮他加进订单
- {"do": "discount", "pct": 5~15}：给熟客打折（关系要好）
- {"do": "affinity", "delta": -3~3}：你对这位顾客的感受
- {"do": "end"}：服务结束"""


class DialogueDirector:
    def __init__(self, sim):
        self.sim = sim
        self.hist: dict[str, list] = {}       # speaker id -> 最近对话轮次（messages 格式）
        self._seq = 0
        self.deep_hist: dict[str, dict] = {}   # v82：深聊历史 key -> {"msgs": [...], "summary": ""}（§7.1-2）
        self._deep_cancel: set[str] = set()    # v82：深聊停止标志，存 sid（§7.1-2 停止生成）

    # ------------------------------------------------------------ 可用性 ----
    def enabled(self) -> bool:
        return self.sim.llm.player_available()

    # ------------------------------------------------------------ Speaker ----
    def from_agent(self, npc, player, query: str = "", role: str = "") -> dict:
        sim, w = self.sim, self.sim.world
        mems = npc.memory.retrieve(w.t, query=f"{player.name} {query}", people=[player.id], k=6)
        job = w.jobs.get(npc.job) if npc.job else None
        on_duty = job and job.building == npc.place and npc.place in w.buildings
        if not role:
            role = (f"你正在{w.buildings[job.building].name}上班，是这里的{job.title}，对方是来这里的人。"
                    if on_duty else "你现在不在工作，只是以个人身份聊天。")
        last = [m for m in npc.memory.about(player.id, 12) if m.kind == "dialogue"][-3:]
        extra = ("【上次聊天的片段】\n" + "\n".join(f"- {m.text}" for m in last)) if last else ""
        story = getattr(sim, "story", None)
        hint = story.hint_for(npc.id) if story is not None else ""
        if hint:
            extra = (extra + "\n" + hint).strip()
        life = getattr(sim, "life", None)
        if life is not None:
            mt = life.mood_text(npc)
            if mt:
                extra = (extra + "\n" + mt + "——说话时自然地流露这种心情").strip()
        return {"id": npc.id, "name": npc.name, "persona": sim.persona(npc), "role": role,
                "relation": sim.rel_desc(npc, player), "emotion": npc.emotion.get("label", "平静"),
                "memories": "\n".join(f"- {m.text}" for m in mems) or "- 还没有什么特别的记忆",
                "scene": sim.scene(npc), "extra": extra, "agent": npc}

    def virtual(self, sid: str, name: str, role: str, place_name: str, style: str = "热情、专业、有点小幽默") -> dict:
        w = self.sim.world
        return {"id": sid, "name": name,
                "persona": f"{name}，星湾镇{place_name}的{role}。说话风格：{style}。熟悉店里的一切，喜欢和客人聊小镇的新鲜事。",
                "role": f"你正在{place_name}当班，是{role}，对方是客人。", "relation": "对方是客人，你们不太熟。",
                "emotion": "愉快", "memories": "- 今天店里人不少", "extra": "",
                "scene": f"{clock.full_str(w.t)}，{place_name}", "agent": None}

    # ------------------------------------------------------------ 开始 ----
    def start(self, sp: dict, player, text: str, intent: str = "聊天", outcome: str = "",
              actions: str = TALK_ACTIONS, extra: str = "", on_done=None, fallback: str = "",
              channel: str = "talk") -> str:
        self._seq += 1
        sid = f"s{self._seq}"
        self.sim._spawn(self._run(sid, sp, player, text, intent, outcome, actions, extra, on_done, fallback, channel))
        return sid

    async def _run(self, sid, sp, player, text, intent, outcome, actions, extra, on_done, fallback, channel):
        sim, w = self.sim, self.sim.world
        text, _suspicious = SAFETY.clean_input(text)
        sys, user = sim.prompts.render(
            "talk_llm", player=player.name, persona=sp["persona"], role=sp["role"], scene=sp["scene"],
            emotion=sp["emotion"], relation=sp["relation"], memories=sp["memories"],
            extra="\n".join(x for x in (sp.get("extra", ""), extra) if x), intent=intent, text=text or "（对方没说话，只是看着你）",
            outcome=(f"【系统结果】{outcome}（请用你自己的话、符合人设地表达同样的意思）" if outcome else ""),
            actions=actions,
        )
        hist = self.hist.setdefault(sp["id"], [])
        messages = hist[-8:] + [{"role": "user", "content": user}]
        full = ""
        sent = ""

        async def consume():
            nonlocal full, sent
            async for piece in sim.llm.chat_stream(sys, messages, "large", 400, 0.8):
                full += piece
                vis = full.split(ACT_MARK)[0]
                # 截住可能正在输出的标记
                cut = vis.rfind("<")
                if cut >= 0 and cut > len(vis) - 8:
                    vis = vis[:cut]
                vis = self.tidy(vis, sp["name"])        # v79：流式也走同一套清洗（不再闪出 ** / 名字前缀 / 换行）
                if len(vis) > len(sent):
                    sent = vis
                    w.bus.send({"type": "talk_stream", "sid": sid, "channel": channel, "speaker": sp["id"],
                                "name": sp["name"], "text": sent})

        try:
            await asyncio.wait_for(consume(), timeout=max(15.0, sim.cfg.llm_timeout))
        except asyncio.TimeoutError:
            log.warning("对话流式超时（%s）", sp["name"])
        except Exception:
            log.exception("对话流式出错")
        reply, acts = self.parse(full, sp["name"])
        if reply:
            reply = SAFETY.clean_output(reply, fallback)
        if not reply:
            reply = fallback or self._mock(sp, player, text)
            acts = []
            sim.llm.fallbacks += 1
        # 记录多轮上下文（只保存精简版，控制 token）
        # v79：历史里放"原话"而不是带整段背景的 user 提示（之前存的是精简文本，但当前轮发的是完整模板——
        # 模型看到的历史格式和当前轮不一致，容易忘记上一句说了什么）
        hist.append({"role": "user", "content": f"【对方说】{(text or '（没说话）')[:120]}"})
        hist.append({"role": "assistant", "content": reply})
        if len(hist) > 16:
            del hist[:len(hist) - 16]
        try:
            if on_done:
                on_done(reply, acts)
        finally:
            w.bus.send({"type": "talk_stream", "sid": sid, "channel": channel, "speaker": sp["id"], "name": sp["name"],
                        "text": reply, "done": True, "actions": [a.get("do") for a in acts if isinstance(a, dict)]})

    @staticmethod
    def tidy(text: str, name: str = "", limit: int = 120) -> str:
        """v79：把模型输出整理成"一个人说的一段话"——去 markdown / 思考残留 / 角色名前缀 / 动作旁白 / 多余空白，
        按句号截断到 limit 字以内（不在半句话处截断）。流式显示与最终文本共用，保证两者一致。
        v82：字数上限改读参数 limit（默认 120，快聊行为不变，§7.3）。"""
        t = text or ""
        t = re.sub(r"<think>.*?(</think>|$)", "", t, flags=re.S)                    # 思考残留（部分网关会混进正文）
        t = re.sub(r"```.*?(```|$)", "", t, flags=re.S)                             # 代码块
        t = re.sub(r"[*_`#>]+", "", t)                                               # markdown 记号
        t = re.sub(r"^\s*[-•·]\s*", "", t, flags=re.M)                               # 列表符号
        if name:
            t = re.sub(rf"^\s*{re.escape(name)}\s*[：:]\s*", "", t)                  # "苏晴：……"
        t = re.sub(r"^\s*[\u4e00-\u9fa5A-Za-z]{1,6}\s*[：:]\s*(?=\S)", "", t) if re.match(r"^\s*[\u4e00-\u9fa5A-Za-z]{1,6}\s*[：:]", t) else t
        t = re.sub(r"[（(][^）)]{0,24}[）)]", "", t)                                 # （笑着说）(点头) 动作旁白
        t = re.sub(r"(?<=[。！？!?~…，,；;])\s*[\r\n]+\s*", "", t)               # 句末换行直接拼接
        t = re.sub(r"\s*[\r\n]+\s*", "，", t)                                     # 其余换行 → 逗号（不再粘成一串）
        t = re.sub(r"\s{2,}", " ", t).strip()
        t = _quote.sub("", t)
        if len(t) > limit:
            cut = max(t.rfind(p, 0, limit) for p in "。！？!?~…")
            t = t[:cut + 1] if cut >= 30 else t[:limit - 2] + "…"
        return t

    @staticmethod
    def parse(full: str, name: str = "") -> tuple[str, list]:
        if not full:
            return "", []
        body, _, act = full.partition(ACT_MARK)
        reply = DialogueDirector.tidy(body, name)
        acts: list = []
        if act.strip():
            s = act.strip()
            i, j = s.find("["), s.rfind("]")
            try:
                v = json.loads(s[i:j + 1]) if i >= 0 and j > i else json.loads(s)
                acts = v if isinstance(v, list) else [v]
            except (json.JSONDecodeError, ValueError):
                acts = []
        return reply, [a for a in acts if isinstance(a, dict)][:4]

    def _mock(self, sp, player, text) -> str:
        npc = sp.get("agent")
        if npc is not None:
            return str(self.sim.mock.reply_player(npc, text or "你好").get("utterance", "嗯嗯。"))[:120]
        w = self.sim.world
        return w.rng.choice(["好嘞，马上就来！", "您看看还需要点什么？", "今天人有点多，您稍等一下哈。", "欢迎常来！",
                             "这个很多客人都说不错。", "哈哈，您真会聊天。"])

    # 1.2：规则档（没有大模型）的深聊回复。以前只回一句通用快聊（试玩：问图书室，苏晴答「挺开心的吧，就是有点无聊」）。
    # 现在：基础回应 + 按话题接一句 + 提起一件 TA 记得的、和你有关的事（「记得你」在规则档也成立）。
    TOPICS = (
        (("图书", "书房", "读书", "书"), ["图书室？好主意。镇上的孩子周末除了广场就没地方去。", "要是真开起来，我可以帮忙搬书。"]),
        (("外公", "林老"), ["你外公啊……镇上好多人都受过他照顾。", "他以前常说，城市是大家一起建起来的。"]),
        (("工作", "上班", "钱", "零工"), ["日子嘛，先把手头的事做好。镇上缺人的地方其实不少。", "要找活儿的话，餐馆和咖啡馆常常缺人送外卖。"]),
        (("喜欢", "表白", "暗恋", "恋爱"), ["这种事啊……还是得自己去说，别人替不了。", "嘘，小声点，这镇子上传话可快了。"]),
        (("累", "难过", "烦", "压力"), ["别一个人扛着，有空来坐坐，聊聊就好多了。", "我懂。慢慢来，日子总会好起来的。"]),
        (("海", "海边", "海湾"), ["傍晚的海边最好看，你一定要去看看。", "海湾那边啊……老人们说以前夜里会有光。"]),
    )

    def _mock_deep(self, sp, player, text: str) -> str:
        npc = sp.get("agent")
        if npc is None:
            return self._mock(sp, player, text)
        w = self.sim.world
        parts = [self._mock(sp, player, text)]
        t = text or ""
        for keys, lines in self.TOPICS:
            if any(k in t for k in keys):
                parts.append(w.rng.choice(lines))
                break
        mems = [m for m in npc.memory.items if player is not None and player.id in m.people and m.importance >= 5
                and w.t - m.t > 30]
        if mems:
            m = max(mems, key=lambda x: (x.importance, x.t))
            gist = m.text.replace(player.name, "你")[:40]
            parts.append(f"对了，{gist}——这件事我一直记着呢。")
        return "\n\n".join(parts)

    # ------------------------------------------------------------ 一次性 JSON 生成 ----
    async def content(self, place: str, role: str, staff: str, player, task: str, fmt: str, validate,
                      tier: str = "small", max_tokens: int = 700) -> dict | None:
        """场所内容（讲义、题目、推荐语、剧情）：返回 dict 或 None（调用方用题库兜底）。"""
        sim = self.sim
        if not self.enabled():
            return None
        sys, user = sim.prompts.render("staff_content", place=place, role=role, staff=staff, scene=sim.scene(player),
                                       player=f"{player.name}，{player.age}岁", task=task, format=fmt)
        return await sim.llm.chat_json(sys, user, tier, max_tokens, 0.8, validate=validate, priority=True)

    # ============================================================ v82：深聊（§7.1-2）====
    #   不改 start/tidy/parse。深聊走长回复 + 保留段落 + 独立历史 deep_hist + 停止标志。
    def deep_start(self, npc, player, text: str, via: str = "") -> str:
        """v82：开始一轮深聊，返回 sid。npc 可为真实 Agent 或已构造的 Speaker dict（虚拟 NPC 用
        director.virtual() 产物，§7.2）。历史按 key（Agent.id 或 Speaker["id"]）存 self.deep_hist。"""
        sim = self.sim
        if isinstance(npc, dict):
            sp, key = npc, str(npc.get("id", ""))
        else:
            sp, key = self.from_agent(npc, player), npc.id
        self._seq += 1
        sid = f"d{self._seq}"
        self.deep_hist.setdefault(key, {"msgs": [], "summary": ""})
        led = getattr(sim, "ledger", None)          # 1.2：深聊结果卡——开始前拍快照
        if led is not None:
            led.deep_snapshot(key)
        sim._spawn(self._deep_run(sid, sp, key, player, text or "", via))
        return sid

    def deep_stop(self, sid: str) -> None:
        """v82：请求停止某个深聊生成——置取消标志，_deep_run 消费循环检测到即 break，以已生成文本收尾。"""
        if sid:
            self._deep_cancel.add(sid)

    def _news_of(self) -> str:
        """v82：小镇近况——w.news 最近 3 条标题（§7.1-2 {news}）。"""
        w = self.sim.world
        titles = [str(n.get("title", "")) for n in w.news[-3:] if isinstance(n, dict) and n.get("title")]
        return "\n".join(f"- {t}" for t in titles) if titles else "- 最近没什么大事"

    def _life_of(self, npc) -> str:
        """v82：{life}——工作 / 家庭（household 系统）/ 今天做过的事 / 当前想法（§7.1-2）。npc 为 None（虚拟 NPC）时给简版。"""
        if npc is None:
            return "- 正在当班，今天店里人来人往"
        sim, w = self.sim, self.sim.world
        parts: list[str] = []
        job = w.jobs.get(npc.job) if getattr(npc, "job", None) else None
        if job is not None:
            b = w.buildings.get(job.building) if getattr(job, "building", None) else None
            parts.append(f"工作：{b.name}的{job.title}" if b is not None else f"工作：{getattr(job, 'title', '')}")
        hs = sim.systems.get("household")
        if hs is not None:
            h = hs.of(npc.id)
            if h:
                fam = [m.name for m in hs.members(h) if getattr(m, "id", "") != npc.id]
                home = w.buildings.get(h.get("home")) if h.get("home") else None
                if fam:
                    parts.append(f"家人：{'、'.join(fam[:6])}" + (f"（住在{home.name}）" if home is not None else ""))
        try:
            todays = [m.text for m in npc.memory.retrieve(w.t, query="今天", k=4)]
        except Exception:
            todays = []
        if todays:
            parts.append("今天：" + "；".join(str(x)[:40] for x in todays[:4]))
        th = str(getattr(npc, "thought", "") or "")
        if th:
            parts.append(f"此刻在想：{th}")
        return "\n".join(f"- {p}" for p in parts) if parts else "- （最近没什么特别的）"

    async def _deep_run(self, sid, sp, key, player, text, via=""):
        """v82：深聊主流程——渲染 deep_talk、流式（大模型 1200 tokens）、每 40ms 或每 +12 字推 talk_stream
        channel=deep，结束推 done；动作复用 player_sys._llm_done（§7.1-2）。全程判空、异常回落 mock。"""
        sim, w = self.sim, self.sim.world
        text, _susp = SAFETY.clean_input(text)
        npc = sp.get("agent")
        scene = "在手机上聊天" if via == "phone" else sp.get("scene", "")
        rec = self.deep_hist.setdefault(key, {"msgs": [], "summary": ""})
        sys_p, user_p = sim.prompts.render(
            "deep_talk", name=sp.get("name", ""), player=player.name, persona=sp.get("persona", ""),
            life=self._life_of(npc), relation=sp.get("relation", ""), memories=sp.get("memories", ""),
            summary=rec.get("summary", "") or "（还没有更早的聊天）", news=self._news_of(), scene=scene,
            emotion=sp.get("emotion", "平静"), text=text or "（对方没说话，只是看着你）", actions=TALK_ACTIONS)
        messages = rec["msgs"][-30:] + [{"role": "user", "content": user_p}]
        full = ""
        sent = ""
        reply = ""
        acts: list = []
        last_t = 0.0
        loop = asyncio.get_running_loop()

        async def consume():
            nonlocal full, sent, last_t
            async for piece in sim.llm.chat_stream(sys_p, messages, "large", 1200, 0.85):
                if sid in self._deep_cancel:        # v82：用户点了停止
                    break
                full += piece
                vis = full.split(ACT_MARK)[0]
                cut = vis.rfind("<")
                if cut >= 0 and cut > len(vis) - 8:
                    vis = vis[:cut]
                vis = self.tidy_long(vis, sp.get("name", ""))
                now = loop.time()
                if len(vis) > len(sent) and (len(vis) - len(sent) >= 12 or (now - last_t) * 1000 >= 40):
                    sent = vis
                    last_t = now
                    w.bus.send({"type": "talk_stream", "sid": sid, "channel": "deep", "speaker": key,
                                "name": sp.get("name", ""), "text": sent})

        try:
            try:
                await asyncio.wait_for(consume(), timeout=max(15.0, sim.cfg.llm_timeout))
            except asyncio.TimeoutError:
                log.warning("深聊流式超时（%s）", sp.get("name", ""))
            except Exception:
                log.exception("深聊流式出错")
            body, _, act = full.partition(ACT_MARK)
            reply = self.tidy_long(body, sp.get("name", ""))
            if reply:
                # v82：clean_output 末尾截断 180 字，逐段过滤以保留多段落长回复（敏感词屏蔽 + 出戏检测）
                reply = "\n\n".join(SAFETY.clean_output(p, "") for p in reply.split("\n\n") if p.strip())
            if not reply:
                reply = self._mock_deep(sp, player, text)
                sim.llm.fallbacks += 1
            acts = []
            s = act.strip()
            if s:
                i, j = s.find("["), s.rfind("]")
                try:
                    v = json.loads(s[i:j + 1]) if i >= 0 and j > i else json.loads(s)
                    a_list = v if isinstance(v, list) else [v]
                    acts = [x for x in a_list if isinstance(x, dict)][:4]
                except (json.JSONDecodeError, ValueError):
                    acts = []
            # 记录历史（原文，控制长度），并按需摘要
            hist = rec["msgs"]
            hist.append({"role": "user", "content": f"【对方说】{(text or '（没说话）')[:120]}"})
            hist.append({"role": "assistant", "content": reply})
            if len(hist) > 60:
                del hist[:len(hist) - 60]
            rec["msgs"] = hist
            self.summarize_if_needed(key)
            # 动作：复用快聊 _llm_done（内部对 player/npc 判空，虚拟 NPC 自动跳过）
            try:
                ps = getattr(sim, "player_sys", None)
                if ps is not None and hasattr(ps, "_llm_done"):
                    ps._llm_done(key, text, reply, acts, 4, False)
            except Exception:
                log.exception("深聊动作执行出错")
        finally:
            self._deep_cancel.discard(sid)
            result = None
            led = getattr(sim, "ledger", None)      # 1.2：深聊结果卡——和开始前的快照对比
            if led is not None:
                try:
                    result = led.deep_result(key)
                except Exception:
                    log.exception("深聊结果卡生成失败")
            if reply and key in w.agents:              # 1.2：主线目标「和某人深聊一次」
                sim.track("deep_talk", 1, npc=key)
            w.bus.send({"type": "talk_stream", "sid": sid, "channel": "deep", "speaker": key,
                        "name": sp.get("name", ""), "text": reply if reply else (sent or ""),
                        "done": True, "result": result,
                        "actions": [a.get("do") for a in acts if isinstance(a, dict)] if acts else []})

    @staticmethod
    def tidy_long(text: str, name: str = "") -> str:
        """v82：长回复整理——去 think / markdown / 名字前缀 / 动作旁白，保留段落（空行分隔），
        段内软换行拼接，上限 800 字按句号截断（§7.1-2；与快聊 tidy 的 120 字/去换行不同）。"""
        t = text or ""
        t = re.sub(r"<think>.*?(</think>|$)", "", t, flags=re.S)
        t = re.sub(r"```.*?(```|$)", "", t, flags=re.S)
        t = re.sub(r"[*_`#>]+", "", t)
        t = re.sub(r"^\s*[-•·]\s*", "", t, flags=re.M)
        if name:
            t = re.sub(rf"^\s*{re.escape(name)}\s*[：:]\s*", "", t)
        t = re.sub(r"[（(][^）)]{0,24}[）)]", "", t)
        paras = re.split(r"\n\s*\n", t)
        clean: list[str] = []
        for p in paras:
            p = re.sub(r"\s*\n\s*", "", p)                # 段内软换行直接拼接
            p = re.sub(r"\s{2,}", " ", p).strip()
            p = _quote.sub("", p)
            if p:
                clean.append(p)
        t = "\n\n".join(clean)
        if len(t) > 800:
            cut = max(t.rfind(ch, 0, 800) for ch in "。！？!?~…")
            t = t[:cut + 1].rstrip() if cut >= 300 else t[:798].rstrip() + "…"
        return t

    def summarize_if_needed(self, sid_key: str) -> None:
        """v82：历史 > 40 条时，把最早 20 条用 small 模型压成 ≤200 字摘要，合并进 rec['summary']，
        并保留最近 ≤60 条原文（§7.1-2）。异步（sim._spawn），模型不可用则跳过（原文仍截断保留）。"""
        rec = self.deep_hist.get(sid_key)
        if not rec:
            return
        msgs = rec.get("msgs", [])
        if len(msgs) <= 40:
            return
        old = msgs[:20]
        rest = msgs[20:]
        rec["msgs"] = rest[-60:]
        self.sim._spawn(self._do_summarize(sid_key, old, rec.get("summary", "")))

    async def _do_summarize(self, sid_key: str, old: list, prev: str) -> None:
        """v82：调用 small 模型生成/更新深聊摘要（chat_json 返回 {"summary": "..."}）。"""
        sim = self.sim
        if not self.enabled():
            return
        npc = sim.world.agents.get(sid_key)
        who = npc.name if npc is not None else "TA"
        lines = "\n".join(f"{'对方' if m.get('role') == 'user' else who}：{str(m.get('content', ''))[:80]}"
                          for m in old if isinstance(m, dict))
        if not lines.strip():
            return
        sys_p = "把以下聊天压缩成不超过200字的中文摘要，只保留聊过的话题、达成的结论、涉及的人物与约定，不要评价、不加标题。"
        user_p = f"已有摘要：{prev or '（无）'}\n新增聊天：\n{lines}\n请输出 JSON：{{\"summary\": \"...\"}}"
        data = await sim.llm.chat_json(sys_p, user_p, "small", 300, 0.6,
                                       validate=lambda d: isinstance(d.get("summary"), str))
        if isinstance(data, dict):
            rec = self.deep_hist.get(sid_key)
            if rec is not None:
                rec["summary"] = str(data.get("summary", ""))[:200]
