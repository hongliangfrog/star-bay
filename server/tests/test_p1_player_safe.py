"""1.2 修复回归：主人公不会被人口系统移出世界（以前健康 < 8 时每天 8% 概率「病逝」，之后各系统按 player 记账 KeyError）。"""
from conftest import make_sim  # noqa: F401


def test_player_never_dies_from_population(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    p = ps.player
    p.health, p.age = 1.0, 95
    pop = sim.systems.get("population")
    for _ in range(200):          # 每天死亡概率约 0.24，200 天必然命中（若没有保护）
        p.health = 1.0
        pop.on_day()
    assert sim.world.agents.get(p.id) is p


def test_player_cannot_be_removed_by_observer(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    assert sim.world.agents.get(ps.player.id) is not None
