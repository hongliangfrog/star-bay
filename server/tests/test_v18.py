"""v18：全城狂飙解锁门槛 / 冒险列表过滤。"""


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player, sim.systems.get("adventure"), sim.systems.get("invasion")


def test_tank_rush_locked_until_w1(sim):
    _a, adv, inv = _setup(sim)
    assert "tank_rush" in adv.defs
    assert all(x["id"] != "tank_rush" for x in adv.available())
    assert not adv.accept("tank_rush")["ok"]
    inv.d["cleared"].append("w1")
    assert any(x["id"] == "tank_rush" for x in adv.available())
    r = adv.accept("tank_rush")
    assert r["ok"] and r["spec"]["type"] == "tank_rush" and len(r["spec"]["points"]) == 10


def test_words_does_not_offer_locked_challenge(sim):
    a, adv, _inv = _setup(sim)
    words = sim.systems.get("words")
    npc = sim.world.agents["sun_jingguan"]
    ex = words.prompt_extra(npc, a)
    assert "全城狂飙" not in ex
