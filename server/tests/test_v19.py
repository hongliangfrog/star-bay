"""v19：关卡专属目标 / 战后受损与重建 / 林晓开战动作 / 保卫战任务标记。"""


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player, sim.systems.get("invasion")


def _clear_w1(inv, bonus=0):
    r = inv.start("w1")
    sid = r["sid"]
    s = inv.sessions[sid]
    s["t0"] -= 300
    for _ in range(4):
        s["kill_window"] = []
        inv.kill(sid, "gnawer", 8)
    inv.kill(sid, "devourer", 1)
    return r, inv.finish(sid, True, 200, bonus=bonus)


def test_start_includes_bonus(sim):
    _a, inv = _setup(sim)
    r = inv.start("w1")
    assert r["ok"] and r["wave"]["bonus"]["count"] >= 1


def test_bonus_stars_only_when_reached(sim):
    _a, inv = _setup(sim)
    _r, out = _clear_w1(inv, bonus=0)
    assert out["victory"] and "bonus" not in out
    inv2 = inv
    stars0 = inv2.d["stars"]
    r = inv2.start("w1")
    need = int(r["wave"]["bonus"]["count"])
    s = inv2.sessions[r["sid"]]
    s["t0"] -= 300
    for _ in range(4):
        s["kill_window"] = []
        inv2.kill(r["sid"], "gnawer", 8)
    inv2.kill(r["sid"], "devourer", 1)
    out2 = inv2.finish(r["sid"], True, 200, bonus=need)
    assert out2["bonus"]["star"] > 0
    assert inv2.d["stars"] - stars0 >= out2["star"] + out2["bonus"]["star"]


def test_damage_and_repair(sim):
    a, inv = _setup(sim)
    m0 = a.money
    w = inv._wave("w1")
    # 保证战场范围内有候选建筑：把半径放大到覆盖全图
    w = {**w, "area": {**w["area"], "radius": 10000}}
    dmg = inv._damage_city(w)
    assert 1 <= len(dmg) <= 3
    for x in dmg:
        b = sim.world.buildings[x["id"]]
        assert b.status == "closed" and "inv_damage" in b.ext
    for _ in range(3):
        inv.on_day()
    for x in dmg:
        b = sim.world.buildings[x["id"]]
        assert b.status == "open" and "inv_damage" not in b.ext
    assert inv.d["repairs"] == []
    assert a.money == m0          # 经济守恒：重建不产生 / 消耗钱


def test_lin_xiao_start_invasion_action(sim):
    _a, inv = _setup(sim)
    words = sim.systems.get("words")
    assert {"do": "start_invasion"} in words.heuristic_actions("lin_xiao", "我准备好了！")
    assert {"do": "start_invasion"} not in words.heuristic_actions("su_qing", "我准备好了！")
    sent = []
    orig = sim.world.bus.send
    sim.world.bus.send = lambda m: (sent.append(m), orig(m))
    try:
        words.apply_actions("lin_xiao", "好，集合！", [{"do": "start_invasion"}])
        words.apply_actions("su_qing", "好", [{"do": "start_invasion"}])    # 非林晓：无效
    finally:
        sim.world.bus.send = orig
    calls = [m for m in sent if m.get("type") == "inv_call"]
    assert len(calls) == 1 and calls[0]["wave"] == "w1"


def test_lin_xiao_marker(sim):
    _a, inv = _setup(sim)
    myth = sim.systems.get("myth")
    assert inv.next_wave()
    assert myth.markers().get("lin_xiao") == "invasion"
