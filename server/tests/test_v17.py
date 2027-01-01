"""v17：星湾保卫战（开始 / 击杀校验 / 宝箱 / 结算 / 解锁 / 进阶）。"""
import time


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player, sim.systems.get("invasion")


def test_start_first_wave(sim):
    _a, inv = _setup(sim)
    r = inv.start("")
    assert r["ok"] and r["wave"]["id"] == "w1"
    assert r["boss"]["id"] == "devourer" and r["monsters"]["gnawer"]["hp"] > 0
    assert len(r["chests"]) == 7 and r["chests"][-1]["kind"] == "legend"
    assert not inv.start("w3")["ok"]              # 不能跳关


def test_kill_validation(sim):
    _a, inv = _setup(sim)
    r = inv.start("w1")
    sid = r["sid"]
    assert inv.kill(sid, "gnawer", 5)["ok"]
    assert not inv.kill(sid, "gnawer", 25)["ok"]  # 每秒上限
    assert not inv.kill(sid, "crab", 1)["ok"]     # 不在本潮
    assert not inv.kill(sid, "devourer", 1)["ok"]  # Boss 过快


def test_full_clear_unlocks_tank(sim):
    a, inv = _setup(sim)
    r = inv.start("w1")
    sid = r["sid"]
    s = inv.sessions[sid]
    s["t0"] -= 200
    for _ in range(4):
        s["kill_window"] = []
        inv.kill(sid, "gnawer", 8)
    assert inv.kill(sid, "devourer", 1)["ok"]
    got = inv.chest(sid, len(r["chests"]) - 1)
    assert got["ok"] and ("upgrade" in got or "star" in got)
    assert not inv.chest(sid, len(r["chests"]) - 1)["ok"]   # 不能重复开
    out = inv.finish(sid, True, 200)
    assert out["victory"] and out["grade"] in ("S", "A", "B", "C")
    assert "tank" in inv.d["unlocks"] and "w1" in inv.d["cleared"]
    assert inv.d["stars"] > 0
    lin = sim.world.agents["lin_xiao"]
    assert any("星坠星湾" in m.text for m in lin.memory.recent(5))
    assert inv.next_wave() == "w2"


def test_no_boss_no_victory(sim):
    _a, inv = _setup(sim)
    r = inv.start("w1")
    out = inv.finish(r["sid"], True, 100)
    assert not out["victory"] and out["grade"] == "F"


def test_upgrade_costs_stars(sim):
    _a, inv = _setup(sim)
    assert not inv.upgrade("rifle_dmg")["ok"]
    inv.d["stars"] = 100
    r = inv.upgrade("rifle_dmg")
    assert r["ok"] and inv.d["stars"] == 80 and r["arsenal"]["weapons"]["rifle"]["dmg"] > 12


def test_no_money_produced(sim):
    # 保卫战只产出星核 / 经验；升级经验触发的"升级补贴"是财政 → 玩家的转账（守恒），不算印钞
    a, inv = _setup(sim)
    total0 = sim.economy.measure()
    r = inv.start("w1")
    inv.sessions[r["sid"]]["t0"] -= 300
    inv.kill(r["sid"], "gnawer", 10)
    inv.kill(r["sid"], "devourer", 1)
    inv.finish(r["sid"], True, 300)
    assert abs(sim.economy.measure() - total0) < 0.5
    assert sim.economy.audit()[0]
