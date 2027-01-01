"""v21：微型虚拟社会（交易所 / 反叛 / 冲击实验 / 观众 / 导出）。"""
from town.engine import clock


def _sb(sim):
    sb = sim.systems.get("sandbox")
    if not sb.d["stocks"]:
        sb._list()
    return sb


def _to_hour(sim, h):
    w = sim.world
    sim.advance(clock.next_time_of_day(w.t, h) - w.t)


def test_listing_and_wallet(sim):
    sb = _sb(sim)
    assert 1 <= len(sb.d["stocks"]) <= 12
    for sym, s in sb.d["stocks"].items():
        assert sum(sb.d["shares"][sym].values()) == 1000
        assert s["price"] > 0
    aid = next(iter(sim.world.agents))
    assert sb.wallet(aid) == sb.wallet(aid) and sb.wallet(aid).startswith("0x") and len(sb.wallet(aid)) == 42


def test_trading_conserves_money(sim):
    sb = _sb(sim)
    _to_hour(sim, 9.0)
    total0 = sim.economy.measure()
    sb.shock("mania")
    for _ in range(6):
        sb.on_hour()
    assert sb.d["trades"], "狂热下应有成交"
    assert abs(sim.economy.measure() - total0) < 0.5
    for sym in sb.d["stocks"]:
        assert sum(sb.d["shares"][sym].values()) == 1000
        assert all(q > 0 for q in sb.d["shares"][sym].values())


def test_experiment_closes_with_conclusion(sim):
    sb = _sb(sim)
    _to_hour(sim, 9.0)
    sym = next(iter(sb.d["stocks"]))
    r = sb.shock("rumor_bad", sym)
    assert r["ok"] and r["exp"]["status"] == "running"
    sim.advance(clock.MIN_PER_DAY + 120)
    e = sb.d["exps"][0]
    assert e["status"] == "done" and e["conclusion"] and "delta" in e
    assert sim.economy.audit()[0]


def test_viewer_tip_does_not_create_money(sim):
    sb = _sb(sim)
    total0 = sim.economy.measure()
    v = sb.join("测试观众")["viewer"]
    npc = next(a for a in sim.world.living() if not a.is_player)
    f0 = npc.followers
    assert sb.tip(v, npc.id, 100)["ok"]
    assert npc.followers > f0
    assert sb.d["aud"][v]["pts"] == 400
    assert not sb.tip(v, npc.id, 10000)["ok"]
    assert abs(sim.economy.measure() - total0) < 0.01


def test_vote_executes_winner(sim):
    sb = _sb(sim)
    sb._vote_tick()
    v = sb.d["vote"]
    vid = sb.join("投票者")["viewer"]
    assert sb.vote(vid, 1, 50)["ok"]
    n_exp = len(sb.d["exps"])
    sim.world.t = v["due"] + 1
    sb._vote_tick()
    assert sb.d["vote_log"][-1]["winner"] == 1
    assert len(sb.d["exps"]) == n_exp + 1 and sb.d["exps"][-1]["by"] == "vote"


def test_paid_shock_requires_points(sim):
    sb = _sb(sim)
    r = sb.command(None, {"type": "sb_shock", "kind": "panic", "viewer": "nobody"})
    assert not r["ok"]
    vid = sb.join("x")["viewer"]
    r = sb.command(None, {"type": "sb_shock", "kind": "panic", "viewer": vid})
    assert r["ok"] and sb.d["aud"][vid]["pts"] == 500 - 150


def test_movement_triggers_under_unrest(sim):
    sb = _sb(sim)
    for a in sim.world.living():
        a.happiness = 10.0
        a.emotion["valence"] = -0.8
    sb.d["peak"] = sb.index() * 3          # 模拟深度回撤
    total0 = sim.economy.measure()
    sb._metrics()
    sb._movement()
    assert sb.d["move"] is not None and sb.d["move"]["kind"] in ("strike", "protest")
    assert abs(sim.economy.measure() - total0) < 0.5      # 安抚补贴是财政转移，守恒


def test_export_is_anonymous(sim):
    sb = _sb(sim)
    _to_hour(sim, 9.0)
    sb.shock("panic")
    for _ in range(3):
        sb.on_hour()
    d = sb.export()["data"]
    assert d["disclaimer"]
    names = {a.name for a in sim.world.agents.values()}
    blob = str(d["trades"]) + str(d["traders"]) + str([e["first"] for e in d["experiments"]])
    assert not any(n in blob for n in names if len(n) >= 2)
    assert all(t["id"].startswith("u_") for t in d["traders"])


def test_player_trade(sim):
    sim.player_sys.create({"name": "测试", "background": "graduate"})
    sb = _sb(sim)
    a = sim.player_sys.player
    sim.economy.transfer("ext", f"agent:{a.id}", 5000, "测试资金")
    total0 = sim.economy.measure()
    sym = next(iter(sb.d["stocks"]))
    assert sb.player_trade("buy", sym, 5)["ok"]
    assert sb.holding(sym, a.id) == 5
    assert sb.player_trade("sell", sym, 5)["ok"]
    assert sb.holding(sym, a.id) == 0
    assert abs(sim.economy.measure() - total0) < 0.01
