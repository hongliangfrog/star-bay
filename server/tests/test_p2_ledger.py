"""1.2 P2 社交账本：晨报、关系卡、深聊结果卡（Mock 模式，不联网）。"""
import asyncio

from conftest import make_sim  # noqa: F401
from town.engine import clock


def _player(sim):
    sim.player_sys.create({"name": "测试", "background": "graduate"})
    return sim.player_sys.player


def test_morning_paper_once_per_day_with_player_first(sim):
    p = _player(sim)
    led = sim.systems.get("ledger")
    assert led is not None
    su = sim.world.agents["su_qing"]
    sim.world.bus.emit("help", f"{p.name}帮苏晴搬了一下午的货", [p.id, su.id], 3)
    sim.world.bus.emit("misc", "镇上的路灯换成了新的", [], 6)
    sim.advance(clock.MIN_PER_DAY)                 # 跨过一个 06:00
    papers = led.d["papers"]
    assert len(papers) >= 1
    today = papers[-1]
    assert 1 <= len(today["items"]) <= 6
    assert today["items"][0]["tag"] in ("you", "promise"), today["items"]   # 有你参与的事排在前面
    n = len(papers)
    led.on_hour()                                   # 同一天不会再出一份
    assert len(led.d["papers"]) == n
    v = led.view("paper", {})
    assert v["today"]["day"] == today["day"]


def test_paper_reports_kept_and_broken_promises(sim):
    p = _player(sim)
    led = sim.systems.get("ledger")
    words = sim.systems.get("words")
    t = sim.world.t
    words.d["promises"] += [
        {"id": "pp1", "npc": "chen_mo", "by": "player", "kind": "promise", "what": "周六陪陈默去海边", "status": "broken", "t": t},
        {"id": "pp2", "npc": "su_qing", "by": "player", "kind": "promise", "what": "来试咖啡新品", "status": "kept", "t": t},
    ]
    paper = led.compose(clock.day_index(sim.world.t))
    tags = [it["tag"] for it in paper["items"]]
    assert tags.count("promise") == 2
    assert any("爽约" in it["title"] for it in paper["items"])
    again = led.compose(clock.day_index(sim.world.t))      # 同一约定不重复上报
    assert [it["tag"] for it in again["items"]].count("promise") == 0
    assert p is not None


def test_person_card_lists_memories_about_player(sim):
    p = _player(sim)
    led = sim.systems.get("ledger")
    su = sim.world.agents["su_qing"]
    su.memory.add(sim.world.t, f"{p.name}说想把外公的别墅改成图书室", 7, "dialogue", [p.id])
    card = led.view("person", {"npc": "su_qing"})
    assert card["name"] == su.name
    assert any("图书室" in m["text"] for m in card["memories"])
    people = led.view("people", {})["people"]
    assert people and all(not r["id"] == p.id for r in people)


def test_deep_result_card(sim):
    p = _player(sim)
    led = sim.systems.get("ledger")
    su = sim.world.agents["su_qing"]
    led.deep_snapshot("su_qing")
    su.r(p.id).affinity += 4
    su.memory.add(sim.world.t, f"{p.name}答应周六来试新品", 6, "dialogue", [p.id])
    r = led.deep_result("su_qing")
    assert r["affinity_delta"] == 4
    assert any("试新品" in t for t in r["new_memories"])
    assert led.deep_result("su_qing") is None       # 快照只用一次


def test_deep_chat_mock_carries_result(sim):
    p = _player(sim)
    sent = []
    orig = sim.world.bus.send
    sim.world.bus.send = lambda m: (sent.append(m), orig(m))
    d = sim.director
    su = sim.world.agents["su_qing"]
    su.pos = list(p.pos)

    async def run():
        d.deep_start(su, p, "最近店里怎么样？", via="phone")
        for _ in range(50):
            await asyncio.sleep(0.05)
            if any(m.get("type") == "talk_stream" and m.get("done") for m in sent):
                break
    asyncio.run(run())
    done = [m for m in sent if m.get("type") == "talk_stream" and m.get("done")]
    assert done and done[-1].get("result") is not None, done
    assert done[-1]["result"]["name"] == su.name


def test_rules_tier_deep_reply_uses_topic_and_memory(sim):
    p = _player(sim)
    su = sim.world.agents["su_qing"]
    su.memory.add(sim.world.t - 120, f"{p.name}答应周六来试新品", 6, "dialogue", [p.id])
    d = sim.director
    sp = d.from_agent(su, p)
    r = d._mock_deep(sp, p, "我想把外公的别墅改成图书室")
    assert "图书室" in r or "搬书" in r
    assert "试新品" in r and p.name not in r.split("——")[0][-20:]
