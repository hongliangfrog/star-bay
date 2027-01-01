"""通用工具。"""
from __future__ import annotations

import math
import random
import re


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else hi if v > hi else v


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def dist(a, b) -> float:
    return math.hypot(a[0] - b[0], a[1] - b[1])


def weighted_choice(rng: random.Random, items, weights):
    total = sum(max(0.0, w) for w in weights)
    if total <= 0:
        return rng.choice(items)
    r = rng.random() * total
    acc = 0.0
    for it, w in zip(items, weights):
        acc += max(0.0, w)
        if r <= acc:
            return it
    return items[-1]


_word_re = re.compile(r"[A-Za-z0-9]+|[\u4e00-\u9fff]")


def tokens(text: str) -> set[str]:
    """中英混合的轻量分词：英文单词 + 中文二元组。用于记忆检索的相关性打分。"""
    parts = _word_re.findall(text.lower())
    out: set[str] = set()
    prev_cjk = None
    for p in parts:
        if len(p) == 1 and "\u4e00" <= p <= "\u9fff":
            out.add(p)
            if prev_cjk:
                out.add(prev_cjk + p)
            prev_cjk = p
        else:
            out.add(p)
            prev_cjk = None
    return out


def similarity(a: set[str], b: set[str]) -> float:
    if not a or not b:
        return 0.0
    inter = len(a & b)
    return inter / math.sqrt(len(a) * len(b))


def fmt_money(v: float) -> str:
    return f"{v:,.0f} 镇币"


class IdGen:
    """可序列化的自增 ID。"""

    def __init__(self, counters: dict | None = None):
        self.counters: dict[str, int] = dict(counters or {})

    def next(self, prefix: str) -> str:
        n = self.counters.get(prefix, 0) + 1
        self.counters[prefix] = n
        return f"{prefix}{n}"
