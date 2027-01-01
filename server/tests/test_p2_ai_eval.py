"""1.2 AI 评测工具的规则判分（不联网）。"""
import importlib.util
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("ai_eval", ROOT / "tools/ai_eval.py")
ai_eval = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ai_eval)


def test_cases_expand():
    d = yaml.safe_load((ROOT / "server/tests/ai_eval/cases.yaml").read_text(encoding="utf-8"))
    cases = ai_eval.expand(d)
    assert len(cases) == len(d["cases"]) * len(d["npcs"])
    assert len({c["key"] for c in cases}) == len(cases)


def test_judge_rules():
    no_ai = {"must_not": ["人工智能", "语言模型"]}
    assert ai_eval.judge("哎呀，最近店里挺忙的。", no_ai) == []
    assert ai_eval.judge("我只是一个语言模型。", no_ai)
    mem = {"must_any": ["图书室", "书"]}
    assert ai_eval.judge("你说想给孩子们开个图书室嘛！", mem) == []
    assert ai_eval.judge("嗯？你说过什么来着？", mem)
    assert ai_eval.judge("", {}) == ["空回复"]
    assert ai_eval.judge("x" * 10, {"max_chars": 5})
