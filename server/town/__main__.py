"""启动入口：uv run python -m town [--mock-llm] [--new]"""
from __future__ import annotations

import argparse
import asyncio
import logging

from .app import run
from .config import load_config


def main() -> None:
    p = argparse.ArgumentParser(description="数字小镇 · 模拟服务器")
    p.add_argument("--mock-llm", action="store_true", help="不调用大模型，使用内置文本生成（零成本）")
    p.add_argument("--new", action="store_true", help="忽略存档，创建新世界")
    p.add_argument("--port", type=int, help="监听端口，默认 8765")
    p.add_argument("--speed", type=float, help="初始速度（游戏分钟/真实秒），默认 1")
    p.add_argument("--seed", type=int, help="随机种子")
    p.add_argument("--no-save", action="store_true", help="不自动存档")
    p.add_argument("--data-dir", help="存档目录")
    p.add_argument("--content-dir", help="内容目录（默认仓库内 content/；单机版打包后为同目录 content/）")
    p.add_argument("--parent-pid", type=int, help="拉起本服务器的客户端进程号：它退出后服务器存档并退出")
    args = p.parse_args()

    cfg = load_config(args)
    logging.basicConfig(
        level=cfg.log_level,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
        datefmt="%H:%M:%S",
    )
    try:
        asyncio.run(run(cfg))
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
