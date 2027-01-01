"""大模型代理（v11，v10 遗留）：轻量 HTTP 服务，可独立部署。

作用
- 真实 API 密钥只存在代理进程里；游戏服务器 / 单机版只拿"代理令牌"（LLM_PROXY_TOKEN）
- 按令牌限流（每分钟请求数）+ 按日计量（token 预算），超额返回 429
- 对外暴露 OpenAI 兼容接口：POST /v1/chat/completions（非流式与 SSE 流式都支持），GET /v1/usage、/healthz
- 上游：OpenAI 兼容服务（UPSTREAM_BASE_URL + UPSTREAM_API_KEY），或 Anthropic（UPSTREAM_PROVIDER=anthropic）

运行
  UPSTREAM_BASE_URL=https://api.openai.com/v1 UPSTREAM_API_KEY=sk-... \
  PROXY_TOKENS="alice:200000,bob:100000" python -m town.llm.proxy --port 8790
  游戏服务器：LLM_PROXY_URL=http://proxy-host:8790 LLM_PROXY_TOKEN=alice python -m town

安全
- 令牌校验：Authorization: Bearer <token>；PROXY_TOKENS 为空时拒绝所有请求（除非 PROXY_ALLOW_ANON=1）
- 只转发 chat/completions；请求体大小上限 256KB；max_tokens 上限 PROXY_MAX_TOKENS（默认 2048）
- 默认只监听 127.0.0.1；公网部署请放在 HTTPS 反向代理之后
- 日志不打印密钥与消息内容
依赖：仅标准库（asyncio + http 解析），上游请求用 urllib 在线程池执行，零新增依赖。
"""
from __future__ import annotations

import argparse
import asyncio
import json
import logging
import os
import time
import urllib.error
import urllib.request
from collections import defaultdict, deque
from dataclasses import dataclass, field

log = logging.getLogger("town.llm.proxy")

MAX_BODY = 256 * 1024


@dataclass
class Account:
    token: str
    daily_budget: int
    used_today: int = 0
    day: int = -1
    calls: int = 0
    window: deque = field(default_factory=deque)     # 最近 60 秒的请求时间戳


class Proxy:
    def __init__(self):
        self.upstream = (os.getenv("UPSTREAM_BASE_URL") or "https://api.openai.com/v1").rstrip("/")
        self.upstream_key = os.getenv("UPSTREAM_API_KEY") or ""
        self.provider = (os.getenv("UPSTREAM_PROVIDER") or "openai").lower()
        self.rpm = int(os.getenv("PROXY_RPM", "60"))
        self.max_tokens = int(os.getenv("PROXY_MAX_TOKENS", "2048"))
        self.allow_anon = os.getenv("PROXY_ALLOW_ANON") == "1"
        self.accounts: dict[str, Account] = {}
        for part in (os.getenv("PROXY_TOKENS") or "").split(","):
            if ":" in part:
                t, b = part.split(":", 1)
                self.accounts[t.strip()] = Account(t.strip(), int(b))
        self.totals = defaultdict(int)

    # ------------------------------------------------------------ 鉴权 / 限流 / 计量 ----
    def account(self, auth: str) -> Account | None:
        tok = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
        acc = self.accounts.get(tok)
        if acc is None and self.allow_anon:
            acc = self.accounts.setdefault(tok or "anonymous", Account(tok or "anonymous", int(os.getenv("PROXY_ANON_BUDGET", "50000"))))
        return acc

    def check(self, acc: Account) -> str | None:
        now = time.time()
        day = int(now // 86400)
        if acc.day != day:
            acc.day, acc.used_today = day, 0
        while acc.window and now - acc.window[0] > 60:
            acc.window.popleft()
        if len(acc.window) >= self.rpm:
            return "rate_limited"
        if acc.used_today >= acc.daily_budget:
            return "budget_exceeded"
        acc.window.append(now)
        return None

    def meter(self, acc: Account, usage: dict | None, fallback_chars: int = 0) -> None:
        n = 0
        if usage:
            n = int(usage.get("total_tokens") or (usage.get("prompt_tokens", 0) + usage.get("completion_tokens", 0))
                    or (usage.get("input_tokens", 0) + usage.get("output_tokens", 0)))
        if n <= 0:
            n = max(1, fallback_chars // 2)
        acc.used_today += n
        acc.calls += 1
        self.totals["tokens"] += n
        self.totals["calls"] += 1

    # ------------------------------------------------------------ 上游 ----
    def _sanitize(self, body: dict) -> dict:
        body = {k: v for k, v in body.items() if k in ("model", "messages", "temperature", "max_tokens", "stream",
                                                         "response_format", "top_p", "stop")}
        body["max_tokens"] = min(int(body.get("max_tokens") or self.max_tokens), self.max_tokens)
        return body

    def _to_anthropic(self, body: dict) -> dict:
        sys_txt = "\n".join(m["content"] for m in body["messages"] if m.get("role") == "system" and isinstance(m.get("content"), str))
        msgs = [{"role": m["role"], "content": m["content"]} for m in body["messages"] if m.get("role") in ("user", "assistant")]
        out = {"model": body.get("model"), "max_tokens": body["max_tokens"], "messages": msgs, "stream": bool(body.get("stream"))}
        if sys_txt:
            out["system"] = sys_txt
        if "temperature" in body:
            out["temperature"] = body["temperature"]
        return out

    def _request(self, body: dict) -> urllib.request.Request:
        if self.provider == "anthropic":
            url = self.upstream.removesuffix("/v1") + "/v1/messages"
            data = json.dumps(self._to_anthropic(body)).encode()
            headers = {"content-type": "application/json", "x-api-key": self.upstream_key, "anthropic-version": "2023-06-01"}
        else:
            url = self.upstream + "/chat/completions"
            data = json.dumps(body).encode()
            headers = {"content-type": "application/json", "authorization": f"Bearer {self.upstream_key}"}
        return urllib.request.Request(url, data=data, headers=headers, method="POST")

    def call(self, body: dict) -> tuple[int, dict]:
        """非流式：返回 OpenAI 格式的响应体。"""
        try:
            with urllib.request.urlopen(self._request(body), timeout=90) as r:
                d = json.loads(r.read())
        except urllib.error.HTTPError as e:
            return e.code, {"error": {"message": f"upstream {e.code}", "type": "upstream_error"}}
        except Exception as e:     # 网络错误
            return 502, {"error": {"message": f"upstream unreachable: {type(e).__name__}", "type": "upstream_error"}}
        if self.provider == "anthropic":
            text = "".join(c.get("text", "") for c in d.get("content", []) if c.get("type") == "text")
            u = d.get("usage", {})
            d = {"id": d.get("id", ""), "object": "chat.completion", "model": d.get("model", body.get("model")),
                 "choices": [{"index": 0, "message": {"role": "assistant", "content": text}, "finish_reason": "stop"}],
                 "usage": {"prompt_tokens": u.get("input_tokens", 0), "completion_tokens": u.get("output_tokens", 0),
                           "total_tokens": u.get("input_tokens", 0) + u.get("output_tokens", 0)}}
        return 200, d

    def stream_lines(self, body: dict):
        """流式：逐行产出 OpenAI SSE（data: {...}）。Anthropic 上游转换为 OpenAI 增量格式。"""
        r = urllib.request.urlopen(self._request(body), timeout=90)
        try:
            for raw in r:
                line = raw.decode("utf-8", "replace").strip()
                if not line.startswith("data:"):
                    continue
                payload = line[5:].strip()
                if self.provider != "anthropic":
                    yield payload
                    continue
                try:
                    ev = json.loads(payload)
                except json.JSONDecodeError:
                    continue
                if ev.get("type") == "content_block_delta":
                    txt = ev.get("delta", {}).get("text", "")
                    yield json.dumps({"object": "chat.completion.chunk", "choices": [{"index": 0, "delta": {"content": txt}}]})
                elif ev.get("type") == "message_delta":
                    u = ev.get("usage", {})
                    yield json.dumps({"object": "chat.completion.chunk", "choices": [], "usage": {"completion_tokens": u.get("output_tokens", 0),
                                                                                                "total_tokens": u.get("output_tokens", 0)}})
                elif ev.get("type") == "message_stop":
                    yield "[DONE]"
        finally:
            r.close()


# ================================================================ HTTP ====
async def _read_request(reader: asyncio.StreamReader):
    head = await reader.readuntil(b"\r\n\r\n")
    lines = head.decode("latin-1").split("\r\n")
    method, path, _ = lines[0].split(" ", 2)
    headers = {}
    for ln in lines[1:]:
        if ":" in ln:
            k, v = ln.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    n = int(headers.get("content-length", "0") or 0)
    if n > MAX_BODY:
        raise ValueError("body too large")
    body = await reader.readexactly(n) if n else b""
    return method, path.split("?", 1)[0], headers, body


def _resp(status: int, obj, ctype="application/json") -> bytes:
    data = obj if isinstance(obj, bytes) else json.dumps(obj, ensure_ascii=False).encode()
    reason = {200: "OK", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 413: "Too Large",
              429: "Too Many Requests", 502: "Bad Gateway"}.get(status, "OK")
    return (f"HTTP/1.1 {status} {reason}\r\ncontent-type: {ctype}\r\ncontent-length: {len(data)}\r\nconnection: close\r\n\r\n").encode() + data


async def handle(px: Proxy, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        try:
            method, path, headers, raw = await _read_request(reader)
        except ValueError:
            writer.write(_resp(413, {"error": {"message": "body too large"}}))
            return
        if path == "/healthz":
            writer.write(_resp(200, {"ok": True, "calls": px.totals["calls"], "tokens": px.totals["tokens"]}))
            return
        acc = px.account(headers.get("authorization", ""))
        if acc is None:
            writer.write(_resp(401, {"error": {"message": "invalid proxy token", "type": "auth_error"}}))
            return
        if path == "/v1/usage" and method == "GET":
            writer.write(_resp(200, {"used_today": acc.used_today, "daily_budget": acc.daily_budget, "calls": acc.calls}))
            return
        if path != "/v1/chat/completions" or method != "POST":
            writer.write(_resp(404, {"error": {"message": "not found"}}))
            return
        err = px.check(acc)
        if err:
            writer.write(_resp(429, {"error": {"message": err, "type": err}}))
            return
        try:
            body = px._sanitize(json.loads(raw or b"{}"))
            assert isinstance(body.get("messages"), list) and body["messages"]
        except Exception:
            writer.write(_resp(400, {"error": {"message": "invalid request"}}))
            return
        loop = asyncio.get_running_loop()
        if not body.get("stream"):
            status, d = await loop.run_in_executor(None, px.call, body)
            if status == 200:
                px.meter(acc, d.get("usage"), len(json.dumps(body["messages"])))
            writer.write(_resp(status, d))
            return
        # 流式：SSE
        writer.write(b"HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\ncache-control: no-cache\r\nconnection: close\r\n\r\n")
        q: asyncio.Queue = asyncio.Queue()
        chars = [0]
        usage: dict = {}

        def pump():
            try:
                for p in px.stream_lines(body):
                    loop.call_soon_threadsafe(q.put_nowait, p)
            except Exception as e:
                loop.call_soon_threadsafe(q.put_nowait, json.dumps({"error": {"message": type(e).__name__}}))
            finally:
                loop.call_soon_threadsafe(q.put_nowait, None)

        loop.run_in_executor(None, pump)
        while True:
            p = await q.get()
            if p is None:
                break
            chars[0] += len(p)
            if p != "[DONE]":
                try:
                    u = json.loads(p).get("usage")
                    if u:
                        usage = u
                except json.JSONDecodeError:
                    pass
            writer.write(f"data: {p}\n\n".encode())
            await writer.drain()
        px.meter(acc, usage, chars[0] + len(json.dumps(body["messages"])))
    except (asyncio.IncompleteReadError, ConnectionError):
        pass
    finally:
        try:
            await writer.drain()
            writer.close()
        except Exception:
            pass


async def serve(host: str, port: int) -> None:
    px = Proxy()
    if not px.upstream_key:
        log.warning("未设置 UPSTREAM_API_KEY：上游请求将失败")
    if not px.accounts and not px.allow_anon:
        log.warning("未配置 PROXY_TOKENS，且未允许匿名：所有请求都会被拒绝")
    srv = await asyncio.start_server(lambda r, w: handle(px, r, w), host, port)
    log.info("LLM 代理监听 %s:%d → %s（%s），%d 个令牌，限流 %d 次/分", host, port, px.upstream, px.provider, len(px.accounts), px.rpm)
    async with srv:
        await srv.serve_forever()


def main() -> None:
    ap = argparse.ArgumentParser(description="星湾 · 大模型代理")
    ap.add_argument("--host", default=os.getenv("PROXY_HOST", "127.0.0.1"))
    ap.add_argument("--port", type=int, default=int(os.getenv("PROXY_PORT", "8790")))
    a = ap.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    asyncio.run(serve(a.host, a.port))


if __name__ == "__main__":
    main()
