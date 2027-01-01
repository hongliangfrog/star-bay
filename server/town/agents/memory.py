"""记忆流：观察、对话、反思、计划。

检索评分 = 近因 × 重要度 × 相关性（加权和，参考 Generative Agents）。
重要度累计超过阈值触发反思。
"""
from __future__ import annotations

import math
from dataclasses import asdict, dataclass, field

from ..engine import clock
from ..engine.util import similarity, tokens

MAX_MEMORIES = 360
REFLECT_THRESHOLD = 45
RECENCY_DECAY_PER_HOUR = 0.985


@dataclass
class Memory:
    id: int
    t: float
    text: str
    importance: int = 3
    kind: str = "observation"      # observation / dialogue / reflection / plan / news / event
    people: list = field(default_factory=list)
    place: str | None = None
    last_access: float = 0.0
    _tok: set | None = field(default=None, repr=False, compare=False)

    @property
    def tok(self) -> set:
        if self._tok is None:
            self._tok = tokens(self.text)
        return self._tok

    def to_dict(self) -> dict:
        d = asdict(self)
        d.pop("_tok", None)
        return d

    @classmethod
    def from_dict(cls, d: dict) -> "Memory":
        return cls(
            id=d["id"], t=d["t"], text=d["text"], importance=d.get("importance", 3),
            kind=d.get("kind", "observation"), people=list(d.get("people", [])),
            place=d.get("place"), last_access=d.get("last_access", d["t"]),
        )


class MemoryStream:
    def __init__(self):
        self.items: list[Memory] = []
        self.next_id = 1
        self.reflect_acc = 0.0

    def add(self, t: float, text: str, importance: int = 3, kind: str = "observation",
            people=(), place: str | None = None) -> Memory:
        # 合并短时间内完全重复的记忆
        if self.items:
            last = self.items[-1]
            if last.text == text and t - last.t < 60:
                return last
        m = Memory(self.next_id, t, text, max(1, min(10, int(importance))), kind, list(people), place, t)
        self.next_id += 1
        self.items.append(m)
        if kind != "reflection":
            self.reflect_acc += m.importance
        if len(self.items) > MAX_MEMORIES:
            self._forget(t)
        return m

    def _forget(self, now: float) -> None:
        # 遗忘：保留反思与高重要度，去掉最不重要的旧记忆
        keep_recent = self.items[-80:]
        older = self.items[:-80]
        older.sort(key=lambda m: (m.kind == "reflection") * 5 + m.importance + self._recency(m, now) * 3)
        drop = len(self.items) - int(MAX_MEMORIES * 0.85)
        older = older[drop:]
        older.sort(key=lambda m: m.id)
        self.items = older + keep_recent

    @staticmethod
    def _recency(m: Memory, now: float) -> float:
        hours = max(0.0, (now - m.last_access) / 60.0)
        return RECENCY_DECAY_PER_HOUR ** hours

    def retrieve(self, now: float, query: str = "", people=(), k: int = 6, kinds=None) -> list[Memory]:
        if not self.items:
            return []
        q = tokens(query) if query else set()
        ppl = set(people)
        scored = []
        for m in self.items:
            if kinds and m.kind not in kinds:
                continue
            rec = self._recency(m, now)
            imp = m.importance / 10.0
            rel = similarity(q, m.tok) if q else 0.0
            if ppl and ppl.intersection(m.people):
                rel += 0.6
            scored.append((rec * 1.0 + imp * 1.0 + rel * 1.4, m))
        scored.sort(key=lambda x: x[0], reverse=True)
        out = [m for _, m in scored[:k]]
        for m in out:
            m.last_access = now
        return out

    def recent(self, n: int = 10, kinds=None) -> list[Memory]:
        items = self.items if not kinds else [m for m in self.items if m.kind in kinds]
        return items[-n:]

    def about(self, aid: str, n: int = 5) -> list[Memory]:
        return [m for m in self.items if aid in m.people][-n:]

    def should_reflect(self) -> bool:
        return self.reflect_acc >= REFLECT_THRESHOLD

    def mark_reflected(self) -> None:
        self.reflect_acc = 0.0

    def to_dict(self) -> dict:
        return {"items": [m.to_dict() for m in self.items], "next_id": self.next_id, "acc": self.reflect_acc}

    @classmethod
    def from_dict(cls, d: dict | None) -> "MemoryStream":
        ms = cls()
        if d:
            ms.items = [Memory.from_dict(x) for x in d.get("items", [])]
            ms.next_id = d.get("next_id", len(ms.items) + 1)
            ms.reflect_acc = d.get("acc", 0.0)
        return ms

    def to_view(self, n: int = 30) -> list[dict]:
        return [
            {"t": m.t, "time": clock.full_str(m.t), "text": m.text, "importance": m.importance, "kind": m.kind}
            for m in reversed(self.items[-n:])
        ]


def hours_since(now: float, t: float) -> float:
    return max(0.0, (now - t) / 60.0)


def decay(x: float, half_life_h: float, hours: float) -> float:
    return x * math.pow(0.5, hours / max(0.001, half_life_h))
