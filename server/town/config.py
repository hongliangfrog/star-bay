"""运行配置：环境变量 + 命令行参数。"""
from __future__ import annotations

import logging
import os
from dataclasses import dataclass
from pathlib import Path

from dotenv import load_dotenv

SERVER_ROOT = Path(__file__).resolve().parent.parent
PROJECT_ROOT = SERVER_ROOT.parent
CONTENT_DIR = PROJECT_ROOT / "content"
DATA_DIR = SERVER_ROOT / "data"

log = logging.getLogger("town.config")


@dataclass
class Config:
    host: str = "127.0.0.1"
    port: int = 8765
    token: str | None = None
    mock_llm: bool = True
    llm_provider: str = "openai"      # openai | anthropic
    llm_base_url: str | None = None
    llm_api_key: str | None = None
    model_small: str = "gpt-4o-mini"
    model_large: str = "gpt-4o"
    llm_concurrency: int = 3
    llm_daily_token_budget: int = 1_500_000
    # 每小时上限（3600 s 滚动窗口）：0 = 不限。默认 200k token/小时，挡住加速模拟或循环调用把一天的额度一小时花光
    llm_hourly_token_budget: int = 200_000
    llm_timeout: float = 45.0
    llm_local: bool = False           # 1.2：当前是自动探测到的本机模型（档位 B）
    llm_reasoning_effort: str = ""    # 1.2：本地推理模型关思考用（LLM_REASONING_EFFORT=none）
    llm_max_speed: float = 10.0
    start_speed: float = 1.0
    seed: int | None = None
    new_world: bool = False
    autosave: bool = True
    data_dir: Path = DATA_DIR
    content_dir: Path = CONTENT_DIR
    log_level: str = "INFO"
    parent_pid: int | None = None  # 由客户端拉起时传入：客户端进程没了就自己退出（存档后）


def _int(name: str, default: int) -> int:
    try:
        return int(os.getenv(name, default))
    except ValueError:
        return default


def _float(name: str, default: float) -> float:
    try:
        return float(os.getenv(name, default))
    except ValueError:
        return default


LOCAL_PREFERRED = ("qwen3.5:2b", "qwen3.5:4b", "oda-qwen35-4b", "qwen2.5:3b", "qwen2.5:1.5b")


def detect_local_model(want: str = "") -> str:
    """本机 Ollama 里可用的对话模型名；没有 Ollama / 没有合适模型返回空串。"""
    import json as _json
    import urllib.request
    try:
        with urllib.request.urlopen("http://127.0.0.1:11434/api/tags", timeout=0.8) as r:
            names = [str(m.get("name", "")) for m in (_json.loads(r.read()).get("models") or [])]
    except Exception:
        return ""
    if want:
        return want if want in names else ""
    for n in LOCAL_PREFERRED:
        for cand in (n, f"{n}:latest"):
            if cand in names:
                return cand
    return ""


def load_config(args=None) -> Config:
    load_dotenv(SERVER_ROOT / ".env")
    cfg = Config()
    cfg.host = os.getenv("TOWN_HOST", cfg.host) or cfg.host
    cfg.port = _int("TOWN_PORT", cfg.port)
    cfg.token = os.getenv("TOWN_TOKEN") or None
    cfg.llm_base_url = os.getenv("LLM_BASE_URL") or None
    cfg.llm_api_key = os.getenv("LLM_API_KEY") or None
    cfg.model_small = os.getenv("LLM_MODEL_SMALL") or cfg.model_small
    cfg.model_large = os.getenv("LLM_MODEL_LARGE") or cfg.model_large
    cfg.llm_concurrency = max(1, _int("LLM_CONCURRENCY", cfg.llm_concurrency))
    cfg.llm_daily_token_budget = _int("LLM_DAILY_TOKEN_BUDGET", cfg.llm_daily_token_budget)
    cfg.llm_hourly_token_budget = _int("LLM_HOURLY_TOKEN_BUDGET", cfg.llm_hourly_token_budget)
    cfg.llm_max_speed = _float("LLM_MAX_SPEED", cfg.llm_max_speed)
    cfg.llm_reasoning_effort = os.getenv("LLM_REASONING_EFFORT", "").strip()
    cfg.llm_provider = (os.getenv("LLM_PROVIDER") or cfg.llm_provider).lower()
    # v11：大模型代理（town.llm.proxy）。客户端 / 单机版只持有代理令牌，永远拿不到真实 API 密钥。
    proxy = os.getenv("LLM_PROXY_URL")
    if proxy:
        cfg.llm_provider = "openai"
        cfg.llm_base_url = proxy.rstrip("/") + "/v1"
        cfg.llm_api_key = os.getenv("LLM_PROXY_TOKEN") or "anonymous"
    # 未配置环境变量时，读取项目根目录 settings.json（Anthropic 协议）
    if not cfg.llm_api_key:
        from .llm.settings_loader import apply_settings_json

        apply_settings_json(cfg, Path(os.getenv("LLM_SETTINGS_JSON") or PROJECT_ROOT / "settings.json"))
    # 1.2 档位 B（计划 §5.1 / D3）：没有云端配置时，探测本机 Ollama，有推荐模型就用它（GPU 上约 33 token/s）。
    # LLM_AUTO_LOCAL=0 关闭；LLM_LOCAL_MODEL 指定模型；只连 127.0.0.1、超时 0.8 秒，失败就是档位 C（Mock）。
    if not cfg.llm_api_key and not (args is not None and getattr(args, "mock_llm", False)) \
            and os.getenv("LLM_AUTO_LOCAL", "1") not in ("0", "false", "no"):
        m = detect_local_model(os.getenv("LLM_LOCAL_MODEL", ""))
        if m:
            cfg.llm_provider, cfg.llm_base_url, cfg.llm_api_key = "openai", "http://127.0.0.1:11434/v1", "ollama"
            cfg.model_small = cfg.model_large = m
            cfg.llm_reasoning_effort = cfg.llm_reasoning_effort or "none"
            cfg.llm_local = True
            # 本机模型一次只能高效处理一两个请求：并发压到 2、超时放宽，排不上的后台调用自动走模板
            cfg.llm_concurrency = min(int(cfg.llm_concurrency or 2), 2)
            cfg.llm_timeout = max(float(cfg.llm_timeout), 60.0)
    cfg.mock_llm = not cfg.llm_api_key

    if args is not None:
        if getattr(args, "mock_llm", False):
            cfg.mock_llm = True
        if getattr(args, "new", False):
            cfg.new_world = True
        if getattr(args, "port", None):
            cfg.port = args.port
        if getattr(args, "speed", None):
            cfg.start_speed = args.speed
        if getattr(args, "seed", None) is not None:
            cfg.seed = args.seed
        if getattr(args, "no_save", False):
            cfg.autosave = False
        if getattr(args, "parent_pid", None):
            cfg.parent_pid = int(args.parent_pid)
        if getattr(args, "data_dir", None):
            cfg.data_dir = Path(args.data_dir)
        if getattr(args, "content_dir", None):
            cfg.content_dir = Path(args.content_dir)

    if cfg.host not in ("127.0.0.1", "localhost", "::1"):
        log.warning("服务器监听在 %s，将对网络开放。上帝模式等指令建议设置 TOWN_TOKEN。", cfg.host)
    return cfg
