"""v13：冒险挑战（接受 / 结算 / 评级 / 解锁 / 口碑 / 防作弊）。"""
import time


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player, sim.systems.get("adventure")


def test_defs_loaded(sim):
    _a, adv = _setup(sim)
    assert {"cake_rush", "rooftop_stars", "sky_rush", "time_capsule", "cat_chase"} <= set(adv.defs)
    lst = adv.available()
    assert lst and all(x["giver_name"] for x in lst)


def test_accept_and_grade_unlock(sim):
    a, adv = _setup(sim)
    r = adv.accept("cake_rush")
    assert r["ok"] and r["spec"]["target"] == "wang_jianguo" and r["spec"]["points"]
    adv._active["cake_rush"]["t0"] = time.monotonic() - 45
    su = sim.world.agents["su_qing"]
    aff0 = su.r(a.id).affinity
    out = adv.finish("cake_rush", 45, True)
    assert out["grade"] in ("S", "A") and "wall_jump" in out["unlocked"] and "slide" in out["abilities"]
    assert su.r(a.id).affinity > aff0
    assert any("蛋糕" in m.text for m in su.memory.recent(5))
    assert adv.d["records"]["cake_rush"]["time"] >= 45


def test_fail_and_retry_limit(sim):
    _a, adv = _setup(sim)
    for _ in range(3):
        assert adv.accept("cat_chase")["ok"]
        out = adv.finish("cat_chase", 5, False)
        assert out["grade"] == "F"
    assert not adv.accept("cat_chase")["ok"]          # 每天最多 3 次


def test_anticheat_min_time(sim):
    a, adv = _setup(sim)
    adv.accept("rooftop_stars")
    out = adv.finish("rooftop_stars", 0.5, True)       # 报 0.5 秒，但真实时间几乎为 0
    assert out["used"] >= 0.5


def test_finish_without_accept_rejected(sim):
    _a, adv = _setup(sim)
    assert not adv.finish("sky_rush", 30, True)["ok"]


def test_parkour_modes_accepted(sim):
    a, _adv = _setup(sim)
    ps = sim.player_sys
    x, z = a.pos
    ps.update_pos({"pos": [x + 12, z], "mode": "parkour"}, 100.0)
    ps.update_pos({"pos": [x + 24, z], "mode": "parkour"}, 101.0)
    assert abs(a.pos[0] - (x + 24)) < 0.1
