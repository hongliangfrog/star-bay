import json

from conftest import make_sim
from town.engine import clock
from town.persistence.save import SaveManager
from town.sim import Simulation


def test_clock():
    assert clock.day_number(0) == 1
    assert clock.weekday(clock.at(5, 10)) == 5 and clock.is_weekend(clock.at(5, 10))
    assert clock.clock_str(clock.at(2, 7.5)) == "07:30"
    assert clock.season(clock.at(28, 0)) == 1
    assert clock.next_time_of_day(clock.at(0, 9), 8) == clock.at(1, 8)


def test_world_boot(sim):
    w = sim.world
    assert len(w.agents) == 10
    assert w.gov["mayor"] == "lin_xiao"
    assert w.agents["su_qing"].r("wang_jianguo").kin == "舅舅"
    assert w.agents["wang_jianguo"].r("su_qing").kin == "外甥女"
    ok, diff = sim.economy.audit()
    assert ok, diff


def test_routes_all_buildings(sim):
    w = sim.world
    ids = list(w.buildings)
    for a in ids:
        for b in ids[::3]:
            if a == b:
                continue
            p = w.route(a, w.buildings[a].door, b)
            assert len(p) >= 2
            assert p[-1] == tuple(round(v, 2) for v in w.buildings[b].door)


def test_three_days_mock_runs_and_conserves_money():
    sim = make_sim(seed=11)
    w = sim.world
    sim.advance(clock.MIN_PER_DAY * 3)
    assert clock.day_index(w.t) == 3
    assert len(w.chronicle) == 3, "每天应有日报"
    assert len(w.stats) == 3
    ok, diff = sim.economy.audit()
    assert ok, f"经济对账失败 {diff}"
    talks = [e for e in w.bus.recent if e.type == "talk"]
    assert talks, "三天内应该发生对话"
    # 居民在移动/做事
    assert any(a.memory.items for a in w.agents.values())
    for a in w.living():
        for k, v in a.needs.items():
            assert 0 <= v <= 100, (a.name, k, v)


def test_save_roundtrip(tmp_path):
    sim = make_sim(seed=5)
    sim.advance(clock.MIN_PER_DAY * 1.3)
    sim.save_sections()          # 与 app.save 一致：先写入各系统存档段（市民资金在 citizens 段）
    d = sim.world.to_dict()
    sm = SaveManager(tmp_path)
    sm.save_current(d)
    data = sm.load_current()
    sim2 = Simulation.from_save(sim.cfg, sim.llm, data)
    assert abs(sim2.world.t - sim.world.t) < 1e-6
    assert set(sim2.world.agents) == set(sim.world.agents)
    ok, diff = sim2.economy.audit()
    assert ok, diff
    # 序列化结果稳定
    assert json.dumps(sim2.world.to_dict()["agents"], sort_keys=True, ensure_ascii=False) == \
        json.dumps(d["agents"], sort_keys=True, ensure_ascii=False)
    # 读档后继续运行不报错
    sim2.advance(clock.MIN_PER_DAY * 0.8)
    assert sim2.economy.audit()[0]


def test_dialogue_settlement(sim):
    w = sim.world
    a, b = w.agents["su_qing"], w.agents["wu_di"]
    b.pos = list(a.pos)
    b.place = a.place
    fam0 = a.r(b.id).familiarity
    conv = sim.dialogue.start(a, b)
    for _ in range(400):
        sim.advance(1)
        if conv.id not in w.conversations:
            break
    assert conv.ended
    assert len(conv.lines) >= 4
    assert a.r(b.id).familiarity > fam0
    assert any(m.kind == "dialogue" and b.id in m.people for m in a.memory.items)


def test_god_commands(sim):
    w = sim.world
    n = len(w.living())
    assert sim.god({"action": "add_agent"})["ok"]
    assert len(w.living()) == n + 1
    assert sim.god({"action": "set_policy", "key": "income_tax", "value": 0.2})["ok"]
    assert abs(w.policy("income_tax") - 0.2) < 1e-9
    assert sim.god({"action": "trigger_event", "id": "storm"})["ok"]
    assert w.weather["kind"] == "storm"
    assert sim.economy.audit()[0]
