"""LLM 预算按现实计（升级报告 04 G2）：游戏日推进不清零；小时上限用尽转 Mock；用量日志不含内容。"""
from __future__ import annotations

import datetime
import json
import time
from types import SimpleNamespace

from town.llm.gateway import LLMGateway


def _gw(daily=1000, hourly=300):
    cfg = SimpleNamespace(mock_llm=True, llm_api_key="", llm_concurrency=2, llm_daily_token_budget=daily,
                          llm_hourly_token_budget=hourly, llm_max_speed=10, model_small="s", model_large="l")
    g = LLMGateway(cfg)
    g.enabled = True  # 不建真实客户端，只测预算记账
    return g


def test_game_day_does_not_reset_budget():
    g = _gw(daily=1000, hourly=0)
    g._record(10, 999)
    assert g.player_available()
    g._record(10, 5)
    assert not g.player_available()
    g.new_day(2)
    g.new_day(3)
    assert not g.player_available(), "游戏日推进不能清零预算"


def test_real_date_change_resets_daily():
    g = _gw(daily=100, hourly=0)
    g._record(10, 200)
    assert not g.available()
    g._real_day = datetime.date.today() - datetime.timedelta(days=1)
    assert g.available()
    assert g.tokens_today == 0


def test_hourly_window_blocks_then_recovers():
    g = _gw(daily=10_000, hourly=300)
    g._record(10, 310)
    assert not g.available()
    assert g.status()["tokens_hour"] == 310
    # 一小时以前的用量滚出窗口
    g._hour[0] = (time.time() - 3700, g._hour[0][1])
    assert g.available()
    assert g.tokens_hour() == 0


def test_usage_log_has_no_content(tmp_path):
    g = _gw()
    g.usage_log = tmp_path / "llm_usage.jsonl"
    g._record(123, 42, "stream", estimated=True)
    row = json.loads(g.usage_log.read_text(encoding="utf-8").strip())
    # 1.2：加了 src（调用来源 模块:函数，用于按系统归因），仍然不含提示词 / 回复 / 密钥
    assert set(row) == {"ts", "kind", "tokens", "ms", "estimated", "src"}
    assert row["src"] == "?" or ":" in row["src"]
    assert row["tokens"] == 42 and row["kind"] == "stream" and row["estimated"] is True
