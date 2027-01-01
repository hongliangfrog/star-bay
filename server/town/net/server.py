"""WebSocket 服务：首次连接发全量快照（hello），之后按固定频率推送增量。

协议详见 protocol/protocol.md。
"""
from __future__ import annotations

import asyncio
import json
import logging
import time

import websockets
from websockets.exceptions import ConnectionClosed

log = logging.getLogger("town.net")

MAX_MSG = 64 * 1024
PUSH_HZ = 5
RATE_LIMIT = 30     # 每客户端每秒最多指令数


class Client:
    def __init__(self, ws):
        self.ws = ws
        self.revs: dict[str, int] = {}
        self.selected: str | None = None
        self.bucket = RATE_LIMIT
        self.player_name = "旅人"


class TownServer:
    def __init__(self, app):
        self.app = app
        self.clients: set[Client] = set()
        self._server = None

    @property
    def sim(self):
        return self.app.sim

    async def start(self, host: str, port: int) -> None:
        self._server = await websockets.serve(self._handler, host, port, max_size=MAX_MSG, ping_interval=20, ping_timeout=20)
        log.info("WebSocket 服务已启动：ws://%s:%d", host, port)

    async def stop(self) -> None:
        if self._server is not None:
            self._server.close()
            await self._server.wait_closed()

    # ------------------------------------------------------------ 连接 ----
    async def _handler(self, ws):
        c = Client(ws)
        self.clients.add(c)
        peer = getattr(ws, "remote_address", None)
        log.info("客户端已连接：%s（当前 %d 个）", peer, len(self.clients))
        try:
            await self._send(c, self.sim.hello())
            for a in self.sim.world.living():
                c.revs[a.id] = a.rev
            async for raw in ws:
                if isinstance(raw, bytes):
                    continue
                try:
                    msg = json.loads(raw)
                except json.JSONDecodeError:
                    await self._send(c, {"type": "error", "error": "消息不是合法 JSON"})
                    continue
                if not isinstance(msg, dict):
                    continue
                if c.bucket <= 0:
                    await self._send(c, {"type": "error", "error": "指令过于频繁"})
                    continue
                c.bucket -= 1
                try:
                    await self._handle(c, msg)
                except Exception as e:
                    log.exception("处理指令失败：%s", msg.get("type"))
                    try:
                        from ..ops.telemetry import TELEMETRY
                        TELEMETRY.error(e, where=f"cmd:{msg.get('type')}", game_t=self.sim.world.t)
                    except Exception:
                        pass
                    await self._send(c, {"type": "error", "error": "服务器处理指令出错", "req": msg.get("req")})
        except ConnectionClosed:
            pass
        finally:
            self.clients.discard(c)
            log.info("客户端断开：%s（剩余 %d 个）", peer, len(self.clients))

    async def _send(self, c: Client, msg: dict) -> None:
        try:
            await c.ws.send(json.dumps(msg, ensure_ascii=False, separators=(",", ":")))
        except ConnectionClosed:
            self.clients.discard(c)

    # ------------------------------------------------------------ 指令 ----
    async def _handle(self, c: Client, msg: dict) -> None:
        sim = self.sim
        w = sim.world
        t = msg.get("type")
        req = msg.get("req")

        def reply(payload: dict):
            payload.setdefault("req", req)
            return self._send(c, payload)

        if t == "ping":
            await reply({"type": "pong"})
        elif t == "set_speed":
            try:
                v = float(msg.get("speed", 1))
            except (TypeError, ValueError):
                return
            w.speed = max(0.1, min(120.0, v))
            w.paused = False
            await self.broadcast({"type": "time", "time": sim.time_info()})
        elif t == "pause":
            w.paused = bool(msg.get("paused", not w.paused))
            await self.broadcast({"type": "time", "time": sim.time_info()})
        elif t == "select_agent":
            c.selected = msg.get("id") if msg.get("id") in w.agents else None
        elif t == "get_agent_detail":
            a = w.agents.get(msg.get("id"))
            if a:
                await reply({"type": "agent_detail", "agent": a.detail(w)})
            else:
                await reply({"type": "error", "error": "居民不存在"})
        elif t == "get_stats":
            await reply({"type": "stats_view", "data": sim.stats.view()})
        elif t == "get_graph":
            await reply({"type": "graph", "data": sim.relation_graph()})
        elif t == "get_gov":
            await reply({"type": "gov_view", "data": sim.governance.view()})
        elif t == "get_chronicle":
            await reply({"type": "chronicle_view", "data": sim.chronicle.view()})
        elif t == "get_feed":
            await reply({"type": "feed", "posts": sim.media.feed(80), "news": w.news[-30:][::-1]})
        elif t == "get_view":
            # v2.0 F1：任何系统的视图查询
            sys = sim.systems.get(str(msg.get("system", "")))
            data = sys.view(str(msg.get("name", "")), msg.get("args") or {}) if sys else None
            await reply({"type": "view", "system": msg.get("system"), "name": msg.get("name"), "data": data})
        elif t == "player_pos":
            sim.player_sys.update_pos(msg, time.monotonic()) if sim.player_sys else None
        elif t == "vote":
            a = sim.player_sys.player if sim.player_sys else None
            if a is None:
                return
            pid = msg.get("proposal")
            if pid:
                for p in w.gov["proposals"]:
                    if p["id"] == pid and p["status"] == "voting":
                        p["player_vote"] = "yes" if msg.get("yes") else "no"
                await reply({"type": "result", "ok": True, "text": "已投票"})
            elif msg.get("candidate"):
                a.ext["vote_choice"] = str(msg["candidate"])
                sim.governance.cast_vote(a)
                await reply({"type": "result", "ok": True, "text": "已投出选票"})
            elif msg.get("run"):
                w.meta["player_running"] = a.id
                await reply({"type": "result", "ok": True, "text": "已报名参加下一届镇长竞选"})
        elif t in ("player_create", "interact", "talk_open", "talk_choose", "talk_close", "fast_forward", "use_item",
                   "phone_send", "quest_accept", "read_messages", "vehicle_park", "vehicle_violation", "household_rule",
                   "control", "set_life_goal", "buy_car"):
            res = None
            for s in sim.systems:
                res = s.command(c, msg)
                if res is not None:
                    break
            await reply({"type": "result", "cmd": t, **(res or {"ok": False, "error": "未处理"})})
        elif t == "get_orgs":
            await reply({"type": "orgs", "orgs": [{**o.to_dict(), "member_names": [w.name_of(m) for m in o.members],
                                                   "founder_name": w.name_of(o.founder)} for o in w.orgs.values()]})
        elif t == "player_say":
            if not sim.check_token(msg):
                await reply({"type": "error", "error": "口令错误"})
                return
            text = str(msg.get("text", "")).strip()
            if not text:
                return
            name = str(msg.get("name") or c.player_name)[:12]
            c.player_name = name
            asyncio.ensure_future(sim.player_say(str(msg.get("id")), text[:200], name))
        elif t == "god":
            if not sim.check_token(msg):
                await reply({"type": "error", "error": "口令错误，上帝模式不可用"})
                return
            res = sim.god(msg)
            await reply({"type": "god_result", "action": msg.get("action"), **res})
        elif t == "save":
            if not sim.check_token(msg):
                await reply({"type": "error", "error": "口令错误"})
                return
            name = str(msg.get("name") or "").strip()
            try:
                path = self.app.save(name or None)
                await reply({"type": "saved", "name": name or "current", "path": str(path)})
            except ValueError as e:
                await reply({"type": "error", "error": str(e)})
        elif t == "list_saves":
            await reply({"type": "saves", "saves": self.app.saves.list()})
        elif t == "load":
            if not sim.check_token(msg):
                await reply({"type": "error", "error": "口令错误"})
                return
            ok = await self.app.load(str(msg.get("name", "")))
            if not ok:
                await reply({"type": "error", "error": "存档不存在或损坏"})
        else:
            # v14.1：遥测（玩家开启后才记录，只写本地）
            if t in ("telemetry_opt", "telemetry_event", "telemetry_state", "telemetry_clear"):
                from ..ops.telemetry import TELEMETRY
                if t == "telemetry_opt":
                    TELEMETRY.set_enabled(bool(msg.get("on", False)))
                elif t == "telemetry_event":
                    TELEMETRY.event(str(msg.get("name", "")), **(msg.get("data") or {}))
                elif t == "telemetry_clear":
                    TELEMETRY.clear()
                await reply({"type": "result", "cmd": t, "ok": True, **TELEMETRY.export()})
                return
            # v4：其余指令交给各系统（service / inventory / transit ...）
            res = None
            for s in sim.systems:
                res = s.command(c, msg)
                if res is not None:
                    break
            if res is not None:
                await reply({"type": "result", "cmd": t, **res})
            else:
                await reply({"type": "error", "error": f"未知消息类型：{t}"})

    # ------------------------------------------------------------ 推送 ----
    async def broadcast(self, msg: dict) -> None:
        if not self.clients:
            return
        data = json.dumps(msg, ensure_ascii=False, separators=(",", ":"))
        await asyncio.gather(*(self._raw(c, data) for c in list(self.clients)), return_exceptions=True)

    async def _raw(self, c: Client, data: str) -> None:
        try:
            await c.ws.send(data)
        except ConnectionClosed:
            self.clients.discard(c)

    async def push_loop(self) -> None:
        """固定频率推送：时间 + 居民增量 + 事件等队列消息。"""
        interval = 1.0 / PUSH_HZ
        while True:
            await asyncio.sleep(interval)
            try:
                await self._push_once()
            except Exception:
                log.exception("推送失败")

    async def _push_once(self) -> None:
        sim = self.sim
        w = sim.world
        queued = w.bus.drain()
        for c in list(self.clients):
            c.bucket = min(RATE_LIMIT, c.bucket + RATE_LIMIT / PUSH_HZ)
        if not self.clients:
            return
        living = w.living()
        # 每个客户端的增量各不相同（取决于它已知的版本号）
        for c in list(self.clients):
            changed = []
            for a in living:
                if c.revs.get(a.id) != a.rev:
                    changed.append(a.public(w))
                    c.revs[a.id] = a.rev
            tick = {"type": "tick", "time": sim.time_info(), "agents": changed}
            if w.weather:
                tick["weather"] = w.weather
            await self._send(c, tick)
            if queued:
                await self._send(c, {"type": "batch", "messages": queued})
