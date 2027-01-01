"""1.2 后台大模型调用只给玩家看得见的居民（P0 实测见 docs/p0-baseline-20261029.md）。"""
from conftest import make_sim  # noqa: F401
from town.engine.util import dist


def _player(sim):
    ps = sim.systems.get("player")
    r = ps.command(None, {"type": "player_create", "name": "测试", "gender": "男", "age": 26,
                          "appearance": {}, "background": "graduate"})
    assert r and r.get("ok"), r
    return ps.player


def test_near_player_requires_player(sim):
    a = next(iter(sim.world.agents.values()))
    assert sim.near_player(a) is False          # 没有玩家：没人看得见


def test_near_player_radius(sim):
    p = _player(sim)
    others = [a for a in sim.world.agents.values() if not a.is_player]
    a = others[0]
    a.place = None
    a.pos = [p.pos[0] + 5.0, p.pos[1]]
    assert sim.near_player(a)
    a.pos = [p.pos[0] + 500.0, p.pos[1]]
    p.place = None
    assert not sim.near_player(a)
    assert sim.near_player(a, p)                # 玩家本人参与
    assert dist(a.pos, p.pos) > sim.LLM_NEAR_M


def test_mind_skips_far_residents(sim, monkeypatch):
    p = _player(sim)
    mind = sim.systems.get("mind")
    for a in sim.world.agents.values():
        if not a.is_player:
            a.place = None
            a.pos = [p.pos[0] + 1000.0, p.pos[1]]
    p.place = None
    monkeypatch.setattr(sim.llm, "available", lambda *a, **k: True)
    spawned = []
    monkeypatch.setattr(sim, "_spawn", lambda coro: (spawned.append(coro), coro.close()))
    mind.on_hour()
    assert spawned == []                        # 全在 60 米外：一次都不调用


def test_background_share_leaves_room_for_player():
    import time
    from town.config import Config
    from town.llm.gateway import LLMGateway
    cfg = Config(mock_llm=True, seed=7, autosave=False)
    cfg.llm_hourly_token_budget = 1000
    g = LLMGateway(cfg)
    g.enabled = True
    g._hour.append((time.time(), 700))          # 用掉 70%：超过后台份额 60%，没到总上限
    assert g.available() is False
    assert g.player_available() is True
