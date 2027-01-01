"""读取项目根目录的 settings.json（Anthropic 协议的大模型配置）。

settings.json 结构（与 Claude Code 的配置兼容）：
  {"env": {"ANTHROPIC_BASE_URL": "...", "ANTHROPIC_AUTH_TOKEN": "...", "ANTHROPIC_MODEL": "...",
           "ANTHROPIC_DEFAULT_HAIKU_MODEL": "...", "ANTHROPIC_DEFAULT_SONNET_MODEL": "...", "API_TIMEOUT_MS": 3000000}}
安全：只在内存里保存 key，日志只打印 base_url 与模型名。
"""
from __future__ import annotations

import json
import logging
from pathlib import Path

log = logging.getLogger("town.config")


def apply_settings_json(cfg, path: Path) -> bool:
    """把 settings.json 里的 Anthropic 配置写入 cfg；成功返回 True。"""
    if not path.exists():
        return False
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as e:  # 格式错误不影响启动
        log.warning("settings.json 解析失败：%s", e)
        return False
    env = data.get("env") or {}
    key = env.get("ANTHROPIC_AUTH_TOKEN") or env.get("ANTHROPIC_API_KEY")
    if not key:
        return False
    model = env.get("ANTHROPIC_MODEL") or "claude-3-5-haiku-latest"
    cfg.llm_provider = "anthropic"
    cfg.llm_api_key = str(key)
    cfg.llm_base_url = env.get("ANTHROPIC_BASE_URL") or "https://api.anthropic.com"
    cfg.model_small = env.get("ANTHROPIC_DEFAULT_HAIKU_MODEL") or model
    cfg.model_large = env.get("ANTHROPIC_DEFAULT_SONNET_MODEL") or model
    try:
        ms = float(env.get("API_TIMEOUT_MS") or 45000)
        cfg.llm_timeout = max(10.0, min(60.0, ms / 1000.0))
    except (TypeError, ValueError):
        pass
    log.info("从 settings.json 读取大模型配置：%s  模型=%s", cfg.llm_base_url, model)
    return True
