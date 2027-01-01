"""LLM 网关：OpenAI / Anthropic 两种协议、并发限流、每日 Token 预算熔断、超时与 JSON 校验降级、流式输出。

所有 chat_json 调用都返回 dict 或 None；None 表示调用方应降级到 Mock。
chat_stream 逐段产出文本；失败时静默结束（调用方检查是否拿到了内容）。
"""
from __future__ import annotations

import asyncio
import collections
import datetime
import json
import logging
import re
import sys
import time
from pathlib import Path

log = logging.getLogger("town.llm")

_fence = re.compile(r"^```(?:json)?\s*|\s*```$", re.MULTILINE)


def parse_json(text: str):
    if not text:
        return None
    s = _fence.sub("", text.strip())
    try:
        return json.loads(s)
    except json.JSONDecodeError:
        pass
    # 截取第一个 { 到最后一个 }
    i, j = s.find("{"), s.rfind("}")
    if i >= 0 and j > i:
        try:
            return json.loads(s[i:j + 1])
        except json.JSONDecodeError:
            return None
    return None


def _caller() -> str:
    """调用来源（第一个不在 town.llm 包里的 town 模块:函数），只用于用量归因，不含任何内容。
    协程 await 链在执行时是连着的栈帧，所以从这里往回找就能找到发起调用的系统。"""
    f = sys._getframe(2)
    while f is not None:
        mod = f.f_globals.get("__name__", "")
        if mod.startswith("town.") and not mod.startswith("town.llm"):
            return f"{mod[5:]}:{f.f_code.co_name}"
        f = f.f_back
    return "?"


class LLMGateway:
    def __init__(self, cfg):
        self.cfg = cfg
        self.provider = getattr(cfg, "llm_provider", "openai")
        self.enabled = not cfg.mock_llm and bool(cfg.llm_api_key)
        self.sem = asyncio.Semaphore(cfg.llm_concurrency)
        self.player_sem = asyncio.Semaphore(2)    # 玩家对话独立通道，不被居民后台任务挤占
        self.tokens_today = 0
        self.day = -1
        # 预算按「现实」计：日预算在本地日期变化时清零（以前按游戏日清零，加速时一个现实日能重置好几次，挡不住花费）；
        # 小时预算是 3600 s 滚动窗口。两者任一用尽 → 转 Mock（零成本），首次只记一条警告。
        self._real_day = datetime.date.today()
        self._hour: collections.deque = collections.deque()   # (时间戳, token)
        self._warned = False
        self.tokens_total = 0
        self.usage_log: Path | None = None
        self.calls = 0
        self.failures = 0
        self.fallbacks = 0
        self.latency_ms = 0.0
        self.first_token_ms = 0.0
        self.stream_calls = 0
        self._client = None
        self._anthropic = None
        if self.enabled:
            try:
                if self.provider == "anthropic":
                    from .anthropic_client import AnthropicClient

                    self._anthropic = AnthropicClient(cfg.llm_base_url, cfg.llm_api_key, cfg.llm_timeout)
                else:
                    from openai import AsyncOpenAI

                    self._client = AsyncOpenAI(api_key=cfg.llm_api_key, base_url=cfg.llm_base_url or None, timeout=cfg.llm_timeout)
                log.info("LLM 已启用（%s）：%s  小模型=%s  大模型=%s", self.provider, cfg.llm_base_url or "默认",
                         cfg.model_small, cfg.model_large)
            except Exception:
                log.exception("初始化 LLM 客户端失败，改用 Mock")
                self.enabled = False
        else:
            log.info("LLM 未启用：使用内置 Mock 生成（零成本）")

    def new_day(self, day: int) -> None:
        """游戏日推进：只记下游戏日，不再清零预算（预算按现实日期 / 滚动小时计，见 _budget_ok）。"""
        self.day = day

    def tokens_hour(self, now: float | None = None) -> int:
        now = time.time() if now is None else now
        while self._hour and now - self._hour[0][0] > 3600:
            self._hour.popleft()
        return sum(t for _, t in self._hour)

    # 1.2：后台调用（居民闲聊、心智、计划、心结……）最多用到预算的这个比例，剩下的留给玩家对话。
    # P0 实测：不留余量时后台 7 分钟就把每小时上限用完，玩家深聊也跟着转 Mock。
    BACKGROUND_SHARE = 0.6

    def _extra(self) -> dict:
        """1.2：本地档位（Ollama 的 qwen3.5 等推理模型）默认先「思考」，max_tokens 会被思考吃光、正文为空。
        配 LLM_REASONING_EFFORT=none 关掉（与 hearthd 的做法相同）；未配置时不传，云端接口不受影响。"""
        eff = getattr(self.cfg, "llm_reasoning_effort", "") or ""
        return {"reasoning_effort": eff} if eff else {}

    def _budget_ok(self, now: float | None = None, share: float = 1.0) -> bool:
        today = datetime.date.today()
        if today != self._real_day:
            self._real_day = today
            self.tokens_today = 0
            self._warned = False
        hourly = int(getattr(self.cfg, "llm_hourly_token_budget", 0) or 0)
        ok = self.tokens_today < self.cfg.llm_daily_token_budget * share and (hourly <= 0 or self.tokens_hour(now) < hourly * share)
        if not ok and share < 1.0:
            return False                     # 后台份额用完：静默降级，玩家对话照常
        if not ok and not self._warned:
            self._warned = True
            log.warning("LLM 预算用尽（今天 %d / %d，近 1 小时 %d / %s），转 Mock", self.tokens_today,
                        self.cfg.llm_daily_token_budget, self.tokens_hour(now), hourly or "不限")
        return ok

    def available(self, speed: float = 1.0) -> bool:
        return self.enabled and speed <= self.cfg.llm_max_speed and self._budget_ok(share=self.BACKGROUND_SHARE)

    def player_available(self) -> bool:
        """玩家对话：不受模拟速度限制，只受预算限制。"""
        return self.enabled and self._budget_ok()

    def status(self) -> dict:
        from .safety import SAFETY

        total = self.calls + self.failures
        return {
            "enabled": self.enabled, "provider": self.provider, "tokens_today": self.tokens_today,
            # 1.2：模型档位 A 云端 / B 本机 / C 规则（客户端据此提示玩家当前 AI 来源）
            "tier": ("B" if getattr(self.cfg, "llm_local", False) else "A") if self.enabled else "C",
            "model": self.cfg.model_large if self.enabled else "",
            "budget": self.cfg.llm_daily_token_budget, "calls": self.calls,
            "tokens_hour": self.tokens_hour(), "hourly_budget": int(getattr(self.cfg, "llm_hourly_token_budget", 0) or 0),
            "tokens_total": self.tokens_total,
            "failures": self.failures, "latency_ms": round(self.latency_ms),
            "first_token_ms": round(self.first_token_ms), "stream_calls": self.stream_calls,
            "fallbacks": self.fallbacks, "success_rate": round(self.calls / total, 3) if total else 1.0,
            "model_small": self.cfg.model_small, "model_large": self.cfg.model_large, **SAFETY.status(),
        }

    def _model(self, tier: str) -> str:
        return self.cfg.model_large if tier == "large" else self.cfg.model_small

    def _record(self, dt_ms: float, tokens: int, kind: str = "json", estimated: bool = False) -> None:
        self.calls += 1
        self.latency_ms = dt_ms if self.latency_ms == 0 else self.latency_ms * 0.8 + dt_ms * 0.2
        self.tokens_today += tokens
        self.tokens_total += tokens
        self._hour.append((time.time(), tokens))
        if self.usage_log is not None:
            # 只记用量（时间、种类、token、耗时），不记提示词、回复和密钥；tools/llm_cost.py 据此算每小时花费
            try:
                with self.usage_log.open("a", encoding="utf-8") as f:
                    f.write(json.dumps({"ts": round(time.time(), 1), "kind": kind, "tokens": int(tokens),
                                        "ms": round(dt_ms), "estimated": estimated, "src": _caller()}) + "\n")
            except OSError:
                pass

    async def _complete(self, system: str, messages: list, tier: str, max_tokens: int, temperature: float,
                        json_mode: bool) -> str:
        model = self._model(tier)
        if self._anthropic is not None:
            t0 = time.perf_counter()
            text, tok = await self._anthropic.create(model, system, messages, max_tokens, temperature)
            self._record((time.perf_counter() - t0) * 1000, tok)
            return text
        msgs = ([{"role": "system", "content": system}] if system else []) + messages
        kw = {"response_format": {"type": "json_object"}} if json_mode else {}
        kw.update(self._extra())
        t0 = time.perf_counter()
        resp = await self._client.chat.completions.create(model=model, messages=msgs, max_tokens=max_tokens,
                                                          temperature=temperature, **kw)
        self._record((time.perf_counter() - t0) * 1000, int(resp.usage.total_tokens or 0) if resp.usage else 0)
        return resp.choices[0].message.content if resp.choices else ""

    async def chat_json(self, system: str, user: str, tier: str = "small", max_tokens: int = 800,
                        temperature: float = 0.9, validate=None, priority: bool = False,
                        history: list | None = None) -> dict | None:
        if not self.enabled or (self._client is None and self._anthropic is None):
            return None
        if not self._budget_ok():
            return None
        messages = list(history or []) + [{"role": "user", "content": user}]
        sem = self.player_sem if priority else self.sem
        for attempt in range(2):
            try:
                async with sem:
                    text = await asyncio.wait_for(
                        self._complete(system, messages, tier, max_tokens, temperature, True),
                        timeout=self.cfg.llm_timeout)
                data = parse_json(text or "")
                if isinstance(data, dict) and (validate is None or validate(data)):
                    return data
                log.debug("LLM 输出校验失败（第 %d 次）：%s", attempt + 1, (text or "")[:200])
                messages.append({"role": "assistant", "content": text or "{}"})
                messages.append({"role": "user", "content": "输出不符合要求。请只输出一个合法 JSON 对象，严格遵守字段格式。"})
            except asyncio.TimeoutError:
                log.warning("LLM 超时（%s）", self._model(tier))
                break
            except Exception as e:  # 网络、鉴权、限流等
                log.warning("LLM 调用失败：%s", e)
                break
        self.failures += 1
        return None

    async def chat_stream(self, system: str, messages: list, tier: str = "large", max_tokens: int = 600,
                          temperature: float = 0.85):
        """流式对话（玩家通道）。逐段 yield 文本；不可用或出错时直接结束。"""
        if not self.player_available():
            return
        async with self.player_sem:
            t0 = time.perf_counter()
            self.stream_calls += 1
            first = True
            try:
                if self._anthropic is not None:
                    usage: dict = {}
                    async for piece in self._anthropic.stream(self._model(tier), system, messages, max_tokens,
                                                              temperature, usage):
                        if first:
                            first = False
                            ft = (time.perf_counter() - t0) * 1000
                            self.first_token_ms = ft if self.first_token_ms == 0 else self.first_token_ms * 0.8 + ft * 0.2
                        yield piece
                    self._record((time.perf_counter() - t0) * 1000, int(usage.get("tokens", 0)), "stream")
                else:
                    msgs = [{"role": "system", "content": system}] + messages
                    stream = await self._client.chat.completions.create(model=self._model(tier), messages=msgs,
                                                                        max_tokens=max_tokens, temperature=temperature,
                                                                        stream=True, **self._extra())
                    n = 0
                    async for ch in stream:
                        if ch.choices and ch.choices[0].delta and ch.choices[0].delta.content:
                            n += 1
                            yield ch.choices[0].delta.content
                    self._record((time.perf_counter() - t0) * 1000, n * 2, "stream", estimated=True)
            except Exception as e:
                self.failures += 1
                log.warning("LLM 流式调用失败：%s", e)

    async def close(self):
        for c in (self._client, self._anthropic):
            if c is not None:
                try:
                    await c.close()
                except Exception:
                    pass
