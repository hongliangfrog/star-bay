#!/usr/bin/env python3
"""LLM 花费统计（升级报告 04 G2）：读服务端写的 <data_dir>/logs/llm_usage.jsonl（只有用量，没有内容）。

  python3 tools/llm_cost.py server/data/logs/llm_usage.jsonl [--price 0.5] [--json out.json]

--price：每百万 token 的价格（元，输入输出合并估算；不给就只报 token）。输出：时长、调用数、token、token/小时、元/小时。
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def summarize(rows: list[dict], price_per_mtok: float | None = None) -> dict:
    if not rows:
        return {"calls": 0, "tokens": 0, "hours": 0.0, "tokens_per_hour": 0, "yuan_per_hour": None}
    t0, t1 = min(r["ts"] for r in rows), max(r["ts"] for r in rows)
    hours = max((t1 - t0) / 3600.0, 1 / 60)  # 至少按 1 分钟算，避免单条记录除以 0
    tokens = sum(int(r.get("tokens", 0)) for r in rows)
    tph = tokens / hours
    return {
        "calls": len(rows), "tokens": tokens, "hours": round(hours, 3),
        "tokens_per_hour": round(tph), "estimated_share": round(sum(1 for r in rows if r.get("estimated")) / len(rows), 3),
        "yuan_per_hour": None if price_per_mtok is None else round(tph / 1e6 * price_per_mtok, 4),
        "by_src": _by_src(rows, hours),
    }


def _by_src(rows: list[dict], hours: float) -> dict:
    """按调用来源（usage 日志的 src 字段，1.2 起有）分组：调用数、token/小时、占比，按 token 从多到少。"""
    total = sum(int(r.get("tokens", 0)) for r in rows) or 1
    g: dict[str, list] = {}
    for r in rows:
        v = g.setdefault(r.get("src") or "?", [0, 0])
        v[0] += 1
        v[1] += int(r.get("tokens", 0))
    return {k: {"calls": c, "tokens_per_hour": round(t / hours), "share": round(t / total, 3)}
            for k, (c, t) in sorted(g.items(), key=lambda kv: -kv[1][1])}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--price", type=float, help="元 / 百万 token")
    ap.add_argument("--json")
    a = ap.parse_args(argv)
    p = Path(a.log)
    rows = [json.loads(l) for l in p.read_text(encoding="utf-8").splitlines() if l.strip()] if p.exists() else []
    s = summarize(rows, a.price)
    print(json.dumps(s, ensure_ascii=False))
    if a.json:
        Path(a.json).write_text(json.dumps(s, ensure_ascii=False, indent=1), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
