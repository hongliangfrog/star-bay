"""v20：第六回「灯塔之后」——排在第五回之后、内容合法、Boss 阶段数据可供客户端画刻度。"""


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player, sim.systems.get("invasion")


def test_w6_after_w5(sim):
    _a, inv = _setup(sim)
    ids = [w["id"] for w in inv.waves]
    assert ids.index("w6") == ids.index("w5") + 1
    assert not inv.available("w6")
    inv.d["cleared"] += ["w1", "w2", "w3", "w4", "w5"]
    assert inv.next_wave() == "w6"
    r = inv.start("w6")
    assert r["ok"] and r["boss"]["id"] == "hive"
    assert r["wave"]["bonus"]["kind"] == "kill_by"


def test_w6_content_valid(sim):
    _a, inv = _setup(sim)
    w = inv._wave("w6")
    for g in w["groups"]:
        assert g[0] in inv.monsters
    assert w["boss"] in inv.bosses
    assert w["hero"]["who"] in sim.world.agents
    assert all(isinstance(x, str) and x for x in w["rally"] + w["outro"])


def test_boss_phases_sent(sim):
    _a, inv = _setup(sim)
    r = inv.start("w1")
    ph = r["boss"].get("phases")
    assert isinstance(ph, list) and all(0.0 < float(x) < 1.0 for x in ph)
