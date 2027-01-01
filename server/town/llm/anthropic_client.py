"""Anthropic Messages 协议客户端（httpx，支持 SSE 流式）。

兼容官方接口与提供 Anthropic 协议的网关（如阿里云百炼 /apps/anthropic）。
"""
from __future__ import annotations

import json
import logging

try:  # openai 3.x 依赖的是 httpx2（与 httpx API 相同）
    import httpx2 as httpx
except ImportError:  # pragma: no cover
    import httpx  # type: ignore

log = logging.getLogger("town.llm")


class AnthropicClient:
    def __init__(self, base_url: str | None, api_key: str, timeout: float):
        base = (base_url or "https://api.anthropic.com").rstrip("/")
        self.url = base + ("/messages" if base.endswith("/v1") else "/v1/messages")
        self._headers = {
            "x-api-key": api_key,
            "authorization": f"Bearer {api_key}",
            "anthropic-version": "2023-06-01",
            "content-type": "application/json",
        }
        self._http = httpx.AsyncClient(timeout=httpx.Timeout(timeout, connect=10.0))

    @staticmethod
    def _body(model: str, system: str, messages: list, max_tokens: int, temperature: float, stream: bool = False) -> dict:
        b = {"model": model, "max_tokens": int(max_tokens), "messages": messages, "temperature": float(temperature)}
        if system:
            b["system"] = system
        if stream:
            b["stream"] = True
        return b

    async def create(self, model: str, system: str, messages: list, max_tokens: int = 800,
                     temperature: float = 0.8) -> tuple[str, int]:
        """一次性补全：返回 (文本, 消耗 token)。"""
        r = await self._http.post(self.url, headers=self._headers,
                                  json=self._body(model, system, messages, max_tokens, temperature))
        if r.status_code >= 400:
            raise RuntimeError(f"HTTP {r.status_code}: {r.text[:200]}")
        d = r.json()
        text = "".join(c.get("text", "") for c in d.get("content", []) if c.get("type") == "text")
        u = d.get("usage") or {}
        return text, int(u.get("input_tokens", 0) or 0) + int(u.get("output_tokens", 0) or 0)

    async def stream(self, model: str, system: str, messages: list, max_tokens: int = 600,
                     temperature: float = 0.8, usage: dict | None = None):
        """流式补全：逐段产出文本增量；usage 字典会被写入 tokens。"""
        body = self._body(model, system, messages, max_tokens, temperature, stream=True)
        async with self._http.stream("POST", self.url, headers=self._headers, json=body) as r:
            if r.status_code >= 400:
                raw = await r.aread()
                raise RuntimeError(f"HTTP {r.status_code}: {raw[:200]!r}")
            async for line in r.aiter_lines():
                if not line or not line.startswith("data:"):
                    continue
                data = line[5:].strip()
                if not data or data == "[DONE]":
                    continue
                try:
                    ev = json.loads(data)
                except json.JSONDecodeError:
                    continue
                t = ev.get("type")
                if t == "content_block_delta":
                    d = ev.get("delta") or {}
                    if d.get("type") == "text_delta" and d.get("text"):
                        yield d["text"]
                elif t == "message_start" and usage is not None:
                    u = (ev.get("message") or {}).get("usage") or {}
                    usage["tokens"] = usage.get("tokens", 0) + int(u.get("input_tokens", 0) or 0)
                elif t == "message_delta" and usage is not None:
                    u = ev.get("usage") or {}
                    usage["tokens"] = usage.get("tokens", 0) + int(u.get("output_tokens", 0) or 0)
                elif t == "error":
                    raise RuntimeError(str(ev.get("error")))

    async def close(self) -> None:
        await self._http.aclose()
