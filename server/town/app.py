"""应用入口：加载/新建世界 → Tick 循环 + WebSocket 服务 + 自动存档；退出时存档。"""
from __future__ import annotations

from pathlib import Path

import asyncio
import logging
import os
import signal
import time

from .engine import clock
from .llm.gateway import LLMGateway
from .net.server import TownServer
from .persistence.save import SaveManager
from .sim import Simulation

log = logging.getLogger("town.app")

TICK_HZ = 20
MAX_CATCHUP = 30.0     # 单帧最多推进的游戏分钟（防止卡顿后跳变过大）
AUTOSAVE_REAL_SEC = 120


class App:
    def __init__(self, cfg):
        self.cfg = cfg
        # v14.1：错误日志（本地，始终开启）+ 遥测（玩家开启后才记录）
        try:
            from .ops.telemetry import TELEMETRY
            TELEMETRY.configure(cfg.data_dir)
        except Exception:
            pass
        self.llm = LLMGateway(cfg)
        if self.llm.enabled:
            # 用量日志（不含内容）：<data_dir>/logs/llm_usage.jsonl，tools/llm_cost.py 读它算每小时花费
            log_dir = Path(cfg.data_dir) / "logs"
            log_dir.mkdir(parents=True, exist_ok=True)
            self.llm.usage_log = log_dir / "llm_usage.jsonl"
        self.saves = SaveManager(cfg.data_dir)
        self.sim: Simulation | None = None
        self.server = TownServer(self)
        self._stop = asyncio.Event()
        self._last_save = time.monotonic()

    # ------------------------------------------------------------ 世界 ----
    def boot_world(self) -> None:
        data = None if self.cfg.new_world else self.saves.load_current()
        if data:
            try:
                self.sim = Simulation.from_save(self.cfg, self.llm, data)
            except Exception:
                log.exception("存档无法加载，创建新世界")
                self.sim = None
        if self.sim is None:
            self.sim = Simulation.new(self.cfg, self.llm)
        self.sim.on_new_day = self._on_new_day

    def _on_new_day(self, prev_day: int) -> None:
        if self.cfg.autosave:
            try:
                self.sim.save_sections()
                d = self.sim.world.to_dict()
                self.saves.save_daily(d, prev_day + 1)
                self.saves.save_current(d)
                self._last_save = time.monotonic()
            except Exception:
                log.exception("每日存档失败")

    def save(self, name: str | None = None):
        self.sim.save_sections()
        d = self.sim.world.to_dict()
        if name:
            return self.saves.save_slot(d, name)
        p = self.saves.save_current(d)
        self._last_save = time.monotonic()
        return p

    async def load(self, name: str) -> bool:
        data = self.saves.load(name)
        if not data:
            return False
        old = self.sim
        try:
            sim = Simulation.from_save(self.cfg, self.llm, data)
        except Exception:
            log.exception("读档失败：%s", name)
            return False
        await old.shutdown()
        sim.on_new_day = self._on_new_day
        self.sim = sim
        log.info("已切换到存档：%s", name)
        # 让所有客户端重新同步
        for c in list(self.server.clients):
            c.revs.clear()
            await self.server._send(c, sim.hello())
            for a in sim.world.living():
                c.revs[a.id] = a.rev
        return True

    # ------------------------------------------------------------ 循环 ----
    async def tick_loop(self) -> None:
        interval = 1.0 / TICK_HZ
        last = time.monotonic()
        slow_warn = 0.0
        while not self._stop.is_set():
            await asyncio.sleep(interval)
            now = time.monotonic()
            real_dt = now - last
            last = now
            sim = self.sim
            w = sim.world
            if w.paused:
                continue
            game_dt = min(MAX_CATCHUP, real_dt * w.speed)
            t0 = time.perf_counter()
            try:
                sim.advance(game_dt)
            except Exception:
                log.exception("模拟推进出错（%s）", clock.full_str(w.t))
            cost = time.perf_counter() - t0
            if cost > interval * 2 and now - slow_warn > 30:
                slow_warn = now
                log.warning("Tick 耗时 %.0f ms（速度 ×%g），可考虑降低速度", cost * 1000, w.speed)
            if self.cfg.autosave and now - self._last_save > AUTOSAVE_REAL_SEC:
                self._last_save = now
                try:
                    sim.save_sections()
                    self.saves.save_current(w.to_dict())
                except Exception:
                    log.exception("自动存档失败")

    async def _watch_parent(self, pid: int) -> None:
        """单机版：客户端（拉起本服务器的进程）被强退 / 崩溃时，服务器正常存档后退出，不留后台进程。"""
        while not self._stop.is_set():
            await asyncio.sleep(2.0)
            if not process_alive(pid):
                log.info("客户端进程 %d 已退出，服务器随之关闭", pid)
                self._stop.set()
                return

    async def run(self) -> None:
        self.boot_world()
        loop = asyncio.get_running_loop()
        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                loop.add_signal_handler(sig, self._stop.set)
            except (NotImplementedError, RuntimeError):
                pass
        await self.server.start(self.cfg.host, self.cfg.port)
        log.info("小镇开始运转：%s，速度 ×%g（%s）", clock.full_str(self.sim.world.t), self.sim.world.speed,
                 "LLM" if self.llm.enabled else "Mock 模式")
        tasks = [asyncio.create_task(self.tick_loop()), asyncio.create_task(self.server.push_loop())]
        if self.cfg.parent_pid:
            tasks.append(asyncio.create_task(self._watch_parent(self.cfg.parent_pid)))
        await self._stop.wait()
        log.info("正在关闭……")
        for t in tasks:
            t.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
        await self.server.stop()
        await self.sim.shutdown()
        if self.cfg.autosave:
            try:
                p = self.save()
                log.info("已存档：%s", p)
            except Exception:
                log.exception("退出存档失败")
        await self.llm.close()


def process_alive(pid: int) -> bool:
    """进程是否还在。Windows 上不能用 os.kill(pid, 0)（会直接结束目标进程），改用 OpenProcess。"""
    if os.name == "nt":
        import ctypes

        k32 = ctypes.windll.kernel32  # type: ignore[attr-defined]
        h = k32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not h:
            return False
        code = ctypes.c_ulong()
        ok = k32.GetExitCodeProcess(h, ctypes.byref(code))
        k32.CloseHandle(h)
        return bool(ok) and code.value == 259  # STILL_ACTIVE
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


async def run(cfg) -> None:
    await App(cfg).run()
