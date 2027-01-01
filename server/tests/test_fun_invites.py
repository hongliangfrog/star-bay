"""1.2 趣味：居民邀约 + 关系里程碑秘密（Mock，不联网）。"""
from conftest import make_sim  # noqa: F401
from town.engine import clock


def _setup(sim):
    sim.player_sys.create({"name": "测试", "background": "graduate"})
    p = sim.player_sys.player
    for nid in ("su_qing", "wang_jianguo"):
        r = sim.world.agents[nid].r(p.id)
        r.familiarity, r.affinity = 20, 20
    return p, sim.systems.get("invites")


def test_morning_invites_and_accept_becomes_promise(sim):
    p, inv = _setup(sim)
    assert inv is not None and inv.pool and inv.secrets
    sim.advance(120)                                     # 过 07:00
    pend = inv.view("pending", {})["pending"]
    assert 1 <= len(pend) <= 2
    first = pend[0]
    assert first["npc"] in inv.pool and first["t"] > sim.world.t
    r = inv.command(None, {"type": "invite_answer", "id": first["id"], "yes": True})
    assert r["ok"], r
    words = sim.systems.get("words")
    pr = [x for x in words.d["promises"] if x.get("kind") == "invite"]
    assert pr and pr[-1]["status"] == "open" and pr[-1]["place"] == first["place"]
    npc = sim.world.agents[first["npc"]]
    assert any(c.get("with") == p.id for c in npc.commitments)
    # 到点玩家在场 → 兑现
    sim.world.t = pr[-1]["t"] + 35
    p.place = first["place"]
    words._check_promises(p)
    assert pr[-1]["status"] == "kept"


def test_decline_and_one_invite_per_day(sim):
    p, inv = _setup(sim)
    sim.advance(120)
    n = len(inv.d["pending"])
    inv.on_hour()                                        # 同一天不再发
    assert len(inv.d["pending"]) == n
    iid = inv.d["pending"][0]["id"]
    npc = sim.world.agents[inv.d["pending"][0]["npc"]]
    a0 = npc.r(p.id).affinity
    assert inv.answer(iid, False)["ok"]
    assert npc.r(p.id).affinity == a0 - 1
    assert not inv.answer(iid, True)["ok"]              # 已处理过


def test_strangers_do_not_invite(sim):
    sim.player_sys.create({"name": "测试", "background": "graduate"})
    p = sim.player_sys.player
    for a in sim.world.agents.values():
        if not a.is_player:
            r = a.r(p.id)
            r.familiarity, r.affinity = 0, 0
    inv = sim.systems.get("invites")
    sim.world.t = clock.at(clock.day_index(sim.world.t), 7.5)
    inv.on_hour()
    assert inv.d["pending"] == []


def test_secret_unlocks_once_at_friend(sim):
    p, inv = _setup(sim)
    su = sim.world.agents["su_qing"]
    r = su.r(p.id)
    r.familiarity, r.affinity = 40, 40                  # 朋友
    assert r.tag == "朋友"
    inv.on_hour()
    got = inv.secrets_of("su_qing")
    assert [g["tier"] for g in got] == ["朋友"]
    assert any("房租" in m.text for m in p.memory.items)
    inv.on_hour()
    assert len(inv.secrets_of("su_qing")) == 1          # 不重复解锁
    card = sim.systems.get("ledger").view("person", {"npc": "su_qing"})
    assert card["secrets"] and "房租" in card["secrets"][0]["text"]
    led = sim.systems.get("ledger")
    assert any(e["type"] == "bond" and e["mine"] for e in led.d["log"])   # 会进晨报
    assert clock.day_index(sim.world.t) >= 0
