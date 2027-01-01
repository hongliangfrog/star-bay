"""遥测与错误日志（v14.1）。

- **错误日志**（始终开启，本地）：data/logs/errors.jsonl —— 时间、位置（系统 / 指令）、异常类型、消息、堆栈、游戏时间
- **遥测**（默认关闭，玩家在设置里开启后才记录；只写本地，不上传）：data/logs/telemetry.jsonl
  会话开始 / 结束、关键玩法事件（任务完成、Boss 击败、死亡、挑战评级）、每分钟客户端性能（帧率 / 1% 低帧 / 内存）
- 隐私：不记录聊天内容、不记录 API 密钥、不记录玩家输入的自由文本；只有事件名和数值
- 文件大小上限 5MB，超出后轮转为 .1
客户端通过 telemetry_opt {on} / telemetry_event {name, data} / telemetry_perf {...} 上报。
"""
from __future__ import annotations

import json
import logging
import os
import threading
import time
import traceback
from pathlib import Path

log = logging.getLogger("town.telemetry")

MAX_BYTES = 5 * 1024 * 1024
ALLOWED_EVENTS = {"session_start", "session_end", "quest_done", "boss_down", "death", "challenge", "level_up", "realm_enter",
                  "realm_leave", "setting", "perf", "crash_client", "tutorial_step"}
SENSITIVE_KEYS = {"text", "message", "token", "key", "api_key", "password", "said"}


class Telemetry:
    def __init__(self):
        self.dir: Path | None = None
        self.enabled = False
        self._lock = threading.Lock()

    def configure(self, data_dir: Path, enabled: bool | None = None) -> None:
        self.dir = Path(data_dir) / "logs"
        self.dir.mkdir(parents=True, exist_ok=True)
        if enabled is None:
            enabled = (self.dir / "telemetry_on").exists()
        self.enabled = bool(enabled)

    def set_enabled(self, on: bool) -> None:
        self.enabled = bool(on)
        if self.dir is None:
            return
        flag = self.dir / "telemetry_on"
        if on:
            flag.write_text("1", encoding="utf-8")
        elif flag.exists():
            flag.unlink()

    def _write(self, name: str, rec: dict) -> None:
        if self.dir is None:
            return
        p = self.dir / name
        line = json.dumps(rec, ensure_ascii=False, default=str) + "\n"
        with self._lock:
            try:
                if p.exists() and p.stat().st_size > MAX_BYTES:
                    os.replace(p, p.with_suffix(p.suffix + ".1"))
                with open(p, "a", encoding="utf-8") as f:
                    f.write(line)
            except OSError:
                log.debug("遥测写入失败", exc_info=True)

    @staticmethod
    def _scrub(d: dict) -> dict:
        out = {}
        for k, v in (d or {}).items():
            if str(k).lower() in SENSITIVE_KEYS:
                continue
            if isinstance(v, (int, float, bool)) or v is None:
                out[k] = v
            elif isinstance(v, str):
                out[k] = v[:60]
            elif isinstance(v, dict):
                out[k] = Telemetry._scrub(v)
        return out

    def event(self, name: str, **data) -> None:
        if not self.enabled or name not in ALLOWED_EVENTS:
            return
        self._write("telemetry.jsonl", {"t": round(time.time(), 3), "ev": name, **self._scrub(data)})

    def error(self, exc: BaseException, where: str = "", **ctx) -> None:
        self._write("errors.jsonl", {"t": round(time.time(), 3), "where": where[:80], "type": type(exc).__name__,
                                     "msg": str(exc)[:300], "stack": traceback.format_exc()[-2000:], **self._scrub(ctx)})

    def export(self) -> dict:
        if self.dir is None:
            return {"events": 0, "errors": 0}
        def n(name):
            p = self.dir / name
            return sum(1 for _ in open(p, encoding="utf-8")) if p.exists() else 0
        return {"enabled": self.enabled, "events": n("telemetry.jsonl"), "errors": n("errors.jsonl"), "dir": str(self.dir)}

    def clear(self) -> None:
        if self.dir is None:
            return
        for name in ("telemetry.jsonl", "telemetry.jsonl.1"):
            p = self.dir / name
            if p.exists():
                p.unlink()


TELEMETRY = Telemetry()
