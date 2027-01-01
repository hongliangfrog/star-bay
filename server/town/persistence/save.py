"""存档：JSON 快照，原子写入（临时文件 + os.replace），支持读档与分叉。

目录结构：
  data/current.json        最新快照（自动存档）
  data/snapshots/day_XXXX.json  每日快照（保留最近 N 份）
  data/slots/<name>.json   手动存档 / 分叉
"""
from __future__ import annotations

import gzip
import json
import logging
import os
import re
import tempfile
import time
from pathlib import Path

log = logging.getLogger("town.save")

KEEP_DAILY = 14
_slot_re = re.compile(r"^[\w\-\u4e00-\u9fff]{1,40}$")


class SaveManager:
    def __init__(self, data_dir: Path):
        self.dir = Path(data_dir)
        self.snap_dir = self.dir / "snapshots"
        self.slot_dir = self.dir / "slots"

    def _ensure(self):
        self.dir.mkdir(parents=True, exist_ok=True)
        self.snap_dir.mkdir(exist_ok=True)
        self.slot_dir.mkdir(exist_ok=True)

    @staticmethod
    def _write_atomic(path: Path, data: dict, compress: bool = False) -> None:
        raw = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        if compress:
            raw = gzip.compress(raw, compresslevel=5)
        fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=".tmp_", suffix=path.suffix)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(raw)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, path)
        except Exception:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise

    @staticmethod
    def _read(path: Path) -> dict:
        raw = path.read_bytes()
        if raw[:2] == b"\x1f\x8b":
            raw = gzip.decompress(raw)
        return json.loads(raw.decode("utf-8"))

    def save_current(self, world_dict: dict) -> Path:
        self._ensure()
        p = self.dir / "current.json"
        world_dict = {**world_dict, "saved_at": time.time()}
        self._write_atomic(p, world_dict)
        return p

    def save_daily(self, world_dict: dict, day: int) -> Path:
        self._ensure()
        p = self.snap_dir / f"day_{day:04d}.json.gz"
        self._write_atomic(p, {**world_dict, "saved_at": time.time()}, compress=True)
        snaps = sorted(self.snap_dir.glob("day_*.json.gz"))
        for old in snaps[:-KEEP_DAILY]:
            try:
                old.unlink()
            except OSError:
                pass
        return p

    def save_slot(self, world_dict: dict, name: str) -> Path:
        if not _slot_re.match(name):
            raise ValueError("存档名只能包含中英文、数字、下划线和短横线（≤40 字）")
        self._ensure()
        p = self.slot_dir / f"{name}.json.gz"
        self._write_atomic(p, {**world_dict, "saved_at": time.time(), "slot": name}, compress=True)
        return p

    def load_current(self) -> dict | None:
        p = self.dir / "current.json"
        if not p.exists():
            return None
        try:
            return self._read(p)
        except Exception:
            log.exception("读取存档失败：%s，尝试最近的每日快照", p)
            snaps = sorted(self.snap_dir.glob("day_*.json.gz"))
            for s in reversed(snaps):
                try:
                    return self._read(s)
                except Exception:
                    continue
        return None

    def load(self, name: str) -> dict | None:
        """name 可以是槽位名，或 'day_0003' 形式的每日快照。"""
        if not _slot_re.match(name):
            return None
        for p in (self.slot_dir / f"{name}.json.gz", self.snap_dir / f"{name}.json.gz"):
            if p.exists():
                return self._read(p)
        return None

    def list(self) -> list[dict]:
        out = []
        for d, kind in ((self.slot_dir, "slot"), (self.snap_dir, "daily")):
            if not d.exists():
                continue
            for p in sorted(d.glob("*.json.gz")):
                st = p.stat()
                out.append({"name": p.name.replace(".json.gz", ""), "kind": kind, "size": st.st_size, "mtime": st.st_mtime})
        return out
