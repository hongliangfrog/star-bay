import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
# 1.2：world.yaml 默认停放冒险线（features.adventure=false）。整套测试默认打开冒险线，
# 让停放的代码继续被测试覆盖（不腐化）；社交版配置由 test_p1_park.py 显式切回。
import os  # noqa: E402
os.environ.setdefault("TOWN_FEATURES", "adventure=1,saga_2056=1")

from town.config import CONTENT_DIR, Config  # noqa: E402
from town.llm.gateway import LLMGateway  # noqa: E402
from town.sim import Simulation  # noqa: E402


def make_sim(seed: int = 7) -> Simulation:
    cfg = Config(mock_llm=True, seed=seed, autosave=False, content_dir=CONTENT_DIR)
    return Simulation.new(cfg, LLMGateway(cfg))


@pytest.fixture
def sim():
    return make_sim()
