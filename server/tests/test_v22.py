"""v22：突击赛车解锁 / 部位素材（防刷上限）/ 战场播报进入全城事件流 / 同伴勇气。"""


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player, sim.systems.get("invasion")


def test_buggy_unlocked_and_in_first_wave(sim):
    _a, inv = _setup(sim)
    r = inv.start("w1")
    assert "buggy" in r["wave"]["vehicles"]
    assert r["arsenal"]["vehicles"]["buggy"]["unlocked"]


def test_part_drop_capped(sim):
    _a, inv = _setup(sim)
    r = inv.start("w1")
    sid = r["sid"]
    cap = sum(inv.sessions[sid]["allowed"].values()) // 4 + 3
    got = [inv.part(sid, "gnawer")["ok"] for _ in range(cap + 5)]
    assert sum(got) == cap
    assert not inv.part(sid, "void_king")["ok"]        # 不在本潮
    assert inv.d["parts"] == cap


def test_feed_goes_to_event_stream_and_memory(sim):
    _a, inv = _setup(sim)
    r = inv.start("w1")
    npc = next(a for a in sim.world.living() if not a.is_player)
    n0 = len(npc.memory.items)
    assert inv.feed(r["sid"], "panic", f"{npc.name}惊慌大喊", npc.id)["ok"]
    assert not inv.feed(r["sid"], "panic", "太快了", npc.id)["ok"]       # 3 秒节流
    assert any(e.type == "invasion_feed" for e in sim.world.bus.recent)
    assert len(npc.memory.items) > n0


def test_companion_courage_from_personality(sim):
    a, _inv = _setup(sim)
    comp = sim.systems.get("companions")
    npc = next(n for n in sim.world.living() if not n.is_player)
    comp.d["party"] = [npc.id]
    v = comp.party_view()
    assert 0.0 <= v[0]["courage"] <= 1.0
    npc.personality["N"] = 1.0
    npc.personality["E"] = 0.0
    npc.personality["C"] = 0.0
    assert comp.party_view()[0]["courage"] < 0.5


def test_old_save_gets_buggy(sim):
    _a, inv = _setup(sim)
    inv.load({"cleared": [], "unlocks": ["rifle"]}, 1)
    assert "buggy" in inv.d["unlocks"] and inv.d["parts"] == 0
