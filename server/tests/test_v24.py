"""v24：室内生活细节——新互动物件（挂钟 / 公告栏 / 厨房小家电等）、住宅不迎宾、各业态身份与闲聊。"""


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    a = ps.player
    return a, sim.systems.get("interior")


def _bid(sim, kind):
    return next((b.id for b in sim.world.buildings.values() if b.kind == kind), None)


def _go(sim, a, bid):
    b = sim.world.buildings[bid]
    a.pos = list(b.door)
    a.place = bid


def test_clock_shows_game_time(sim):
    a, it = _setup(sim)
    bid = _bid(sim, "cafe")
    _go(sim, a, bid)
    r = it.prop_use({"target": bid, "prop": "wall_clock"})
    from town.engine import clock
    assert r["ok"] and clock.clock_str(sim.world.t) in r["text"]


def test_notice_board_reads_real_events(sim):
    a, it = _setup(sim)
    bid = _bid(sim, "community")
    _go(sim, a, bid)
    sim.world.bus.emit("test", "星湾举办了第一届海鲜节", [], 7)
    r = it.prop_use({"target": bid, "prop": "notice_board"})
    assert r["ok"] and "海鲜节" in r["text"] and "📌" in r["text"]


def test_new_props_have_effects(sim):
    a, it = _setup(sim)
    bid = _bid(sim, "apartment")
    _go(sim, a, bid)
    a.needs["hunger"] = 30.0
    r = it.prop_use({"target": bid, "prop": "microwave"})
    assert r["ok"] and a.needs["hunger"] > 30.0
    for p in ("kettle", "shoe_cabinet", "nightstand", "aquarium", "fruit_bowl", "laptop"):
        assert it.prop_use({"target": bid, "prop": p})["ok"], p


def test_home_has_no_greeting_and_roles_complete(sim):
    _a, it = _setup(sim)
    info = it.info(_bid(sim, "apartment"))
    assert info["greet"] == []
    assert info["props"]["wall_clock"]["label"]
    for k in ("pharmacy", "market", "express", "ai_lab", "space_port"):
        assert it._roles(k)["staff"] != "店员", k


def test_chatter_per_kind(sim):
    _a, it = _setup(sim)
    for kind in ("milk_tea", "market", "bank", "kindergarten", "theater"):
        bid = _bid(sim, kind)
        if bid is None:
            continue
        info = it.info(bid)
        assert len(info["chatter"]) > len(it.cfg["chatter"]["default"]), kind
