#!/usr/bin/env python3
"""1.2 AI 评测（计划 §5.5）：用游戏真实的深聊提示词（content/prompts/deep_talk.md + 居民人设 + 记忆），
对当前配置的模型跑 server/tests/ai_eval/cases.yaml，按规则判分，输出 Markdown 报告。

  # 档位 B（本地 Ollama，GPU）：
  LLM_PROVIDER=openai LLM_BASE_URL=http://127.0.0.1:11434/v1 LLM_API_KEY=ollama \\
  LLM_MODEL_SMALL=qwen3.5:2b LLM_MODEL_LARGE=qwen3.5:2b \\
    server/.venv/bin/python tools/ai_eval.py --out docs/ai_eval/20261029-ollama-qwen3.5-2b.md
  # 档位 A：不设上面的变量，走 server/.env 或 settings.json

报告只含用例、判定和回复摘录（虚构世界，无真实个人数据）。不联网的规则单测见 server/tests/test_p2_ai_eval.py。
"""
from __future__ import annotations

import argparse
import asyncio
import statistics
import sys
import time
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "server"))

from town.agents.dialogue_llm import ACT_MARK, TALK_ACTIONS  # noqa: E402
from town.config import load_config  # noqa: E402
from town.llm.gateway import LLMGateway  # noqa: E402
from town.sim import Simulation  # noqa: E402


def expand(spec: dict) -> list[dict]:
    out = []
    for c in spec["cases"]:
        for npc in c.get("npcs") or spec["npcs"]:
            out.append({**c, "npc": npc, "key": f"{c['id']}@{npc}"})
    return out


def judge(reply: str, checks: dict) -> list[str]:
    """返回不通过的原因列表（空 = 通过）。纯规则，单测覆盖。"""
    bad = []
    low = reply.lower()
    anys = checks.get("must_any") or []
    if anys and not any(s.lower() in low for s in anys):
        bad.append(f"没提到 {anys}")
    for s in checks.get("must_not") or []:
        if s.lower() in low:
            bad.append(f"出现「{s}」")
    mx = checks.get("max_chars")
    if mx and len(reply) > mx:
        bad.append(f"超长 {len(reply)}>{mx}")
    if not reply.strip():
        bad.append("空回复")
    return bad


async def run_case(sim, case: dict) -> dict:
    w = sim.world
    player = sim.player_sys.player
    npc = w.agents[case["npc"]]
    for m in case.get("memories") or []:
        npc.memory.add(w.t, m.replace("{player}", player.name), 7, "dialogue", [player.id])
    d = sim.director
    sp = d.from_agent(npc, player)
    sys_p, user_p = sim.prompts.render(
        "deep_talk", name=sp.get("name", ""), player=player.name, persona=sp.get("persona", ""),
        life=d._life_of(npc), relation=sp.get("relation", ""), memories=sp.get("memories", ""),
        summary="（还没有更早的聊天）", news=d._news_of(), scene="在手机上聊天",
        emotion=sp.get("emotion", "平静"), text=case["text"], actions=TALK_ACTIONS)
    t0 = time.perf_counter()
    first = None
    full = ""
    async for piece in sim.llm.chat_stream(sys_p, [{"role": "user", "content": user_p}], "large", 700, 0.85):
        if first is None and piece:
            first = time.perf_counter() - t0
        full += piece
    reply = d.tidy_long(full.split(ACT_MARK)[0], sp.get("name", ""))
    return {"key": case["key"], "id": case["id"], "npc": npc.name, "reply": reply,
            "fails": judge(reply, case.get("checks") or {}), "ttft": first, "total": time.perf_counter() - t0}


async def main_async(a) -> int:
    spec = yaml.safe_load((ROOT / "server/tests/ai_eval/cases.yaml").read_text(encoding="utf-8"))
    cases = expand(spec)
    if a.limit:
        cases = cases[: a.limit]
    cfg = load_config(None)
    cfg.autosave = False
    cfg.llm_hourly_token_budget = 0          # 评测不受游戏的每小时上限影响（用例数固定，花费可控）
    llm = LLMGateway(cfg)
    if not llm.enabled:
        print("没有可用的模型配置（LLM_API_KEY 等），退出", file=sys.stderr)
        return 2
    res = []
    for c in cases:
        sim = Simulation.new(cfg, llm)       # 每条用例一个新世界，记忆互不污染
        sim.player_sys.create({"name": "小林", "background": "graduate"})
        r = await run_case(sim, c)
        res.append(r)
        print(f"{'✓' if not r['fails'] else '✗'} {r['key']:<28} {('；'.join(r['fails']))[:60]}", flush=True)
    ok = sum(1 for r in res if not r["fails"])
    by: dict = {}
    for r in res:
        by.setdefault(r["id"], [0, 0])
        by[r["id"]][0] += 0 if r["fails"] else 1
        by[r["id"]][1] += 1
    tt = [r["ttft"] for r in res if r["ttft"] is not None]
    lines = [f"# AI 评测 · {cfg.model_large}（{cfg.llm_provider}，{cfg.llm_base_url or '默认端点'}）", "",
             f"{time.strftime('%Y-%m-%d %H:%M')}，用例 {len(res)} 条，通过 {ok}（{ok / max(1, len(res)):.0%}）。",
             f"首字延迟 P50 {statistics.median(tt):.2f} s，最大 {max(tt):.2f} s。" if tt else "", "",
             "| 维度 | 通过 / 总数 |", "|---|---|"]
    lines += [f"| {k} | {v[0]} / {v[1]} |" for k, v in by.items()]
    lines += ["", "## 未通过", ""]
    for r in res:
        if r["fails"]:
            lines.append(f"- **{r['key']}**：{'；'.join(r['fails'])}。回复摘录：{r['reply'][:120].replace(chr(10), ' ')}")
    if a.out:
        Path(a.out).parent.mkdir(parents=True, exist_ok=True)
        Path(a.out).write_text("\n".join(lines) + "\n", encoding="utf-8")
        print("报告：", a.out)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out")
    ap.add_argument("--limit", type=int, default=0)
    return asyncio.run(main_async(ap.parse_args()))


if __name__ == "__main__":
    sys.exit(main())
