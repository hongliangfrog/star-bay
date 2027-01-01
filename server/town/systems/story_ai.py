"""剧情 AI（v51 / v56 / v57）：给客户端剧情关卡提供"AI 味"的内容。大模型不可用时走模板，保证剧情不卡。

协议（客户端 → 服务器，request；结果以 push 返回，type = story_ai）：
  story_review   {shop, stars: {taste, service, vibe, robot}, text}
                 → 老板 / 居民对测评的回复 + 热度（views / likes）
  story_sim      {policy: {robots, privacy, jobs, green}（各 0~100）, chapter}
                 → 沙盘推演：若干年后的城市指标 + 3 条"新闻"
  story_debate   {topic, side, args: [选项文本...]}
                 → 评委点评 + 胜负判定（分数）
纯表现层数值：不改经济、不给金钱。
"""
from __future__ import annotations

import logging
import random

from ..core.system import System

log = logging.getLogger("town.story_ai")

REVIEW_REPLY = {
    "high": ["老板激动得给你鞠了一躬：「谢谢！明天第一杯我请！」", "评论区炸了，大家都在问地址", "店员把你的评测打印出来贴在了门口"],
    "mid": ["老板回复：「谢谢建议，我们会继续努力～」", "有人留言：「中肯！」", "店里的机器人给你点了个赞"],
    "low": ["老板有点委屈，但认真回复了每一条意见", "评论区吵起来了：有人说你太苛刻", "店员说下周要改菜单"],
}
NEWS = {
    "robots_hi": "机器人服务覆盖全城，市民满意度 {v}%，但也有人怀念「人的温度」",
    "robots_lo": "星湾放缓机器人部署，部分岗位回归人工，效率下降 {v}%",
    "privacy_hi": "《星湾数据守则》生效：所有 AI 必须在屏幕上显示「我在看」",
    "privacy_lo": "全城数据互通，出行时间缩短 {v}%，隐私投诉创新高",
    "jobs_hi": "「人机搭档」计划：每台机器人配一位人类伙伴，失业率降到 {v}%",
    "jobs_lo": "自动化工厂扩张，城市 GDP +{v}%，就业中心排起长队",
    "green_hi": "星湾成为零碳城市，海湾里又见到了鲸鱼",
    "green_lo": "新建数据中心让夜空变亮了，萤火虫少了",
}


class StoryAISystem(System):
    id, order, version = "story_ai", 99, 1

    def __init__(self, sim):
        super().__init__(sim)
        self.rng = random.Random(2056)

    def save(self):
        return {}

    def load(self, data, version):
        pass

    # ------------------------------------------------------------ 推送 ----
    def _push(self, kind: str, data: dict) -> None:
        self.world.bus.send({"type": "story_ai", "kind": kind, **data})

    def _llm_ok(self) -> bool:
        llm = getattr(self.sim, "llm", None)
        return bool(llm and getattr(llm, "enabled", False) and llm.available(self.world.speed))

    # ------------------------------------------------------------ 测评 ----
    def review(self, msg: dict) -> dict:
        stars = msg.get("stars") or {}
        vals = [max(1, min(5, int(v))) for v in stars.values() if str(v).lstrip("-").isdigit()] or [3]
        avg = sum(vals) / len(vals)
        tier = "high" if avg >= 4.2 else ("mid" if avg >= 3 else "low")
        views = int(200 + avg * avg * 180 + self.rng.randint(0, 400))
        base = {"shop": str(msg.get("shop", ""))[:30], "avg": round(avg, 1), "views": views, "likes": int(views * (0.08 + avg * 0.02)),
                "reply": self.rng.choice(REVIEW_REPLY[tier]), "tier": tier}
        self._push("review", base)
        if self._llm_ok():
            self.sim._spawn(self._llm_review(base, str(msg.get("text", ""))[:200]))
        return {"ok": True}

    async def _llm_review(self, base: dict, text: str) -> None:
        sys = "你是 2056 年海滨城市星湾的店铺老板，刚看到一位顾客的探店测评。用一句中文口语化回复（30 字以内），符合评分的情绪。输出 JSON：{\"reply\": \"...\"}"
        user = f"店铺：{base['shop']}；平均评分：{base['avg']} / 5；测评原文：{text or '（无文字）'}"
        try:
            d = await self.sim.llm.chat_json(sys, user, "small", 120, 0.9, validate=lambda d: isinstance(d.get("reply"), str))
        except Exception:
            log.exception("review llm")
            d = None
        if d:
            self._push("review_llm", {"shop": base["shop"], "reply": d["reply"][:60]})

    # ------------------------------------------------------------ 推演 ----
    def simulate(self, msg: dict) -> dict:
        pol = msg.get("policy") or {}

        def g(k):
            try:
                return max(0, min(100, int(pol.get(k, 50))))
            except (TypeError, ValueError):
                return 50

        r, pv, jb, gr = g("robots"), g("privacy"), g("jobs"), g("green")
        # 简单的"社会模型"：互相牵制，没有完美答案
        efficiency = 40 + r * 0.45 - pv * 0.15 + (100 - gr) * 0.1
        happiness = 50 + jb * 0.25 + pv * 0.15 + gr * 0.15 - abs(r - 60) * 0.25
        trust = 45 + pv * 0.35 + jb * 0.15 - max(0, r - 70) * 0.4
        ecology = 30 + gr * 0.6 - r * 0.1
        economy = 45 + r * 0.3 + (100 - gr) * 0.12 - jb * 0.08
        m = {k: int(max(0, min(100, v))) for k, v in
             {"效率": efficiency, "幸福": happiness, "信任": trust, "生态": ecology, "经济": economy}.items()}
        news = [
            NEWS["robots_hi" if r >= 55 else "robots_lo"].format(v=int(60 + r * 0.3 if r >= 55 else 20 - r * 0.2)),
            NEWS["privacy_hi" if pv >= 55 else "privacy_lo"].format(v=int(10 + (100 - pv) * 0.3)),
            NEWS["jobs_hi" if jb >= 55 else "jobs_lo"].format(v=int(max(1, 12 - jb * 0.1)) if jb >= 55 else int(r * 0.2 + 5)),
            NEWS["green_hi" if gr >= 55 else "green_lo"],
        ]
        self.rng.shuffle(news)
        score = int(sum(m.values()) / len(m))
        # 结局倾向（写入剧情 flag 由剧情 YAML 的 choice 负责；这里只给建议标签）
        lean = "harmony" if min(m.values()) >= 45 else ("tech" if m["效率"] >= 70 else ("human" if m["信任"] >= 65 else "split"))
        out = {"metrics": m, "news": news[:3], "score": score, "lean": lean}
        self._push("sim", out)
        if self._llm_ok():
            self.sim._spawn(self._llm_sim(out, {"机器人": r, "隐私": pv, "就业": jb, "绿色": gr}))
        return {"ok": True}

    async def _llm_sim(self, out: dict, pol: dict) -> None:
        sys = ("你是 2056 年星湾城的城市推演 AI「深湾」。根据议会给出的政策倾向（0~100）和推演指标，"
               "写一段 60 字以内、带画面感的「十年后的星湾」中文描述。输出 JSON：{\"future\": \"...\"}")
        user = f"政策：{pol}；指标：{out['metrics']}"
        try:
            d = await self.sim.llm.chat_json(sys, user, "small", 200, 0.9, validate=lambda d: isinstance(d.get("future"), str))
        except Exception:
            log.exception("sim llm")
            d = None
        if d:
            self._push("sim_llm", {"future": d["future"][:120]})

    # ------------------------------------------------------------ 辩论 ----
    def debate(self, msg: dict) -> dict:
        args = [str(a)[:80] for a in (msg.get("args") or [])][:6]
        quality = msg.get("quality") or []
        try:
            q = [max(0, min(3, int(x))) for x in quality]
        except (TypeError, ValueError):
            q = []
        score = int(sum(q) / max(1, len(q)) * 33) if q else 50
        verdict = "说服" if score >= 70 else ("僵持" if score >= 45 else "被驳倒")
        judge = {"说服": "台下响起了掌声，连反对派也在点头。", "僵持": "双方各有道理，议会决定再听听市民的声音。",
                 "被驳倒": "对手抓住了你论证里的漏洞，场面一度尴尬。"}[verdict]
        out = {"topic": str(msg.get("topic", ""))[:40], "score": score, "verdict": verdict, "judge": judge}
        self._push("debate", out)
        if self._llm_ok() and args:
            self.sim._spawn(self._llm_debate(out, args))
        return {"ok": True}

    async def _llm_debate(self, out: dict, args: list) -> None:
        sys = "你是 2056 年星湾城市议会的主持人，点评一位市民在辩论中的发言。一句中文（40 字以内），客观、有温度。输出 JSON：{\"comment\": \"...\"}"
        user = f"辩题：{out['topic']}；发言要点：{'；'.join(args)}；结果：{out['verdict']}"
        try:
            d = await self.sim.llm.chat_json(sys, user, "small", 150, 0.8, validate=lambda d: isinstance(d.get("comment"), str))
        except Exception:
            log.exception("debate llm")
            d = None
        if d:
            self._push("debate_llm", {"comment": d["comment"][:80]})

    # ------------------------------------------------------------ 协议 ----
    def command(self, client, msg):
        t = msg.get("type")
        if t == "story_review":
            return self.review(msg)
        if t == "story_sim":
            return self.simulate(msg)
        if t == "story_debate":
            return self.debate(msg)
        return None
