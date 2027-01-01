"""v12：话语即行动（请求 / 心结 / 传话 / 承诺 / 喜好）。mock 大模型下走启发式。"""
from town.engine import clock


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    a = ps.player
    words = sim.systems.get("words")
    words.install_player_hooks()
    sim.advance(clock.next_time_of_day(sim.world.t, 8.0) - sim.world.t)
    words.on_hour()
    return a, words


def test_quests_generated(sim):
    a, words = _setup(sim)
    qs = words.quests_view()
    assert {q["npc"] for q in qs} >= {"su_qing", "wang_jianguo", "liu_xiaoman"}
    assert all(q["title"] and q["hint"] for q in qs)


def test_favor_accept_creates_commitment(sim):
    a, words = _setup(sim)
    npc = sim.world.agents["su_qing"]
    npc.r(a.id).affinity = 40
    notes = words.apply_actions("su_qing", "今晚陪我去海边看日落吧", [{"do": "favor", "kind": "accompany", "accept": True, "hour": 19}])
    assert any("答应" in n for n in notes)
    assert any(c.get("with") == a.id for c in npc.commitments)
    assert words.d["promises"][-1]["status"] == "open"


def test_favor_gate_low_affinity(sim):
    a, words = _setup(sim)
    npc = sim.world.agents["lin_xiao"]
    npc.r(a.id).affinity = -10
    notes = words.apply_actions("lin_xiao", "帮我办个聚会", [{"do": "favor", "kind": "party", "accept": True}])
    assert any("婉拒" in n for n in notes)
    assert not any(c.get("with") == a.id for c in npc.commitments)


def test_heart_quest_solve_with_combo(sim):
    a, words = _setup(sim)
    npc = sim.world.agents["liu_xiaoman"]
    before = npc.r(a.id).affinity
    for _ in range(5):
        words.apply_actions("liu_xiaoman", "", [{"do": "moved", "score": 25}])
    q = words.d["quests"]["liu_xiaoman"]
    assert q["solved"] and q["progress"] >= 100
    assert npc.r(a.id).affinity >= before + 8
    assert words.d["relays"] >= 1           # 好消息被传出去了


def test_heuristic_mock_moves(sim):
    a, words = _setup(sim)
    acts = words.heuristic_actions("liu_xiaoman", "别担心，你的画很好看，慢慢来，我相信你")
    assert any(x["do"] == "moved" and x["score"] > 0 for x in acts)
    acts = words.heuristic_actions("su_qing", "明天下午3点陪我去公园散步好吗")
    fav = [x for x in acts if x["do"] == "favor"]
    assert fav and fav[0]["kind"] == "accompany" and fav[0]["hour"] == 15


def test_relay_to_friend_memory(sim):
    a, words = _setup(sim)
    words.apply_actions("su_qing", "我升职了", [{"do": "tell", "to": "wang_jianguo", "gist": "升职了"}])
    wang = sim.world.agents["wang_jianguo"]
    assert any("升职了" in m.text for m in wang.memory.recent(5))


def test_promise_broken_and_kept(sim):
    a, words = _setup(sim)
    w = sim.world
    npc = w.agents["zhou_yu"]
    npc.r(a.id).affinity = 30
    words.apply_actions("zhou_yu", "", [{"do": "favor", "kind": "accompany", "accept": True, "place": "park", "hour": 18}])
    p = words.d["promises"][-1]
    # 爽约：玩家不在公园
    a.place = "cafe"
    a.pos = list(w.buildings["cafe"].door)
    w.t = p["t"] + 45
    t0 = npc.r(a.id).trust
    words._check_promises(a)
    assert p["status"] == "broken" and npc.r(a.id).trust < t0
    # 下次见面时提示词里会提起
    assert "没有来" in words.prompt_extra(npc, a)


def test_gift_likes(sim):
    a, words = _setup(sim)
    ps = sim.player_sys
    npc = sim.world.agents["su_qing"]
    a.ext.setdefault("inventory", {})["coffee_beans"] = 1
    a.ext["inventory"]["medicine"] = 1
    r0 = npc.r(a.id).affinity
    ps._gift(npc, "coffee_beans")
    r1 = npc.r(a.id).affinity
    ps._gift(npc, "medicine")
    r2 = npc.r(a.id).affinity
    assert r1 - r0 >= 10 and r2 <= r1


def test_prompt_extra_has_quest_and_places(sim):
    a, words = _setup(sim)
    npc = sim.world.agents["wang_jianguo"]
    ex = words.prompt_extra(npc, a)
    assert "心结" in ex and "可用地点" in ex and "喜欢" in ex
