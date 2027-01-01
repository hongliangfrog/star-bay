"""事件总线：世界里的一切变化都以事件形式发出，供推送、编年史、统计与记忆使用。"""
from __future__ import annotations

import logging
from collections import deque
from dataclasses import asdict, dataclass, field
from typing import Callable

from . import clock

log = logging.getLogger("town.events")


@dataclass
class Event:
    id: str
    t: float
    type: str
    text: str
    actors: list[str] = field(default_factory=list)
    importance: int = 3  # 1~10
    place: str | None = None
    data: dict = field(default_factory=dict)

    def to_dict(self) -> dict:
        d = asdict(self)
        d["time"] = clock.full_str(self.t)
        return d

    @classmethod
    def from_dict(cls, d: dict) -> "Event":
        return cls(
            id=d["id"], t=d["t"], type=d["type"], text=d["text"],
            actors=list(d.get("actors", [])), importance=int(d.get("importance", 3)),
            place=d.get("place"), data=dict(d.get("data", {})),
        )


class EventBus:
    """同步事件总线。listener(event) 在 emit 时立即调用；outbox 由网络层按帧取走。"""

    def __init__(self, world, maxlen: int = 400):
        self.world = world
        self.recent: deque[Event] = deque(maxlen=maxlen)
        self.listeners: list[Callable[[Event], None]] = []
        self.outbox: list[dict] = []

    def subscribe(self, fn: Callable[[Event], None]) -> None:
        self.listeners.append(fn)

    def emit(self, type: str, text: str, actors=(), importance: int = 3,
             place: str | None = None, **data) -> Event:
        ev = Event(
            id=self.world.ids.next("e"), t=self.world.t, type=type, text=text,
            actors=[a for a in actors if a], importance=max(1, min(10, int(importance))),
            place=place, data=data,
        )
        self.recent.append(ev)
        self.outbox.append({"type": "event", "event": ev.to_dict()})
        if ev.importance >= 5:
            log.info("[%s] %s", clock.full_str(ev.t), text)
        else:
            log.debug("[%s] %s", clock.full_str(ev.t), text)
        for fn in self.listeners:
            try:
                fn(ev)
            except Exception:  # 单个订阅者出错不能拖垮世界
                log.exception("事件订阅者处理失败: %s", type)
        return ev

    def send(self, msg: dict) -> None:
        """非事件类的推送消息（对话台词、帖子、新闻等）。"""
        self.outbox.append(msg)

    def drain(self) -> list[dict]:
        out, self.outbox = self.outbox, []
        return out

    def to_list(self) -> list[dict]:
        return [e.to_dict() for e in self.recent]

    def load_list(self, items: list[dict]) -> None:
        self.recent.clear()
        for d in items or []:
            self.recent.append(Event.from_dict(d))
