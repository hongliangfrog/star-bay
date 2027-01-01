"""v16：群像支线 / 奇遇 / 世界事件 / 声望商人 / 图鉴 / 后日谈（mock 大模型）。"""
from town.engine import clock


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    saga = sim.systems.get("saga")
    saga._wrap()
    return ps.player, saga, sim.systems.get("myth")


def test_side_chain_flow(sim):
    a, saga, myth = _setup(sim)
    myth.d["chapter"] = 2
    assert saga.side_status("sq_su") == "available"
    r = saga.accept("sq_su")
    assert r["ok"]
    # 第一步（和苏晴聊天）接受即推进
    assert saga.d["side"]["sq_su"]["step"] == 1
    for _ in range(6):
        saga.on_kill("mist_fox")
    assert saga.d["side"]["sq_su"]["step"] == 2
    out = saga.talk("su_qing")
    assert out["action"] == "step" and saga.d["side"]["sq_su"]["done"]
    assert "fox_king_pelt" in myth.d["bag"]


def test_side_locked_by_chapter(sim):
    _a, saga, myth = _setup(sim)
    myth.d["chapter"] = 0
    assert saga.side_status("sq_zhou") == "locked"
    assert not saga.accept("sq_zhou")["ok"]


def test_lingyun_step(sim):
    _a, saga, myth = _setup(sim)
    myth.d["chapter"] = 3
    saga.accept("sq_wang")
    for _ in range(8):
        saga.on_kill("stone_imp")
    myth.d["lingyun"] = 10
    assert not saga.pay_lingyun("sq_wang")["ok"]
    myth.d["lingyun"] = 100
    assert saga.pay_lingyun("sq_wang")["ok"] and saga.d["side"]["sq_wang"]["done"]
    assert myth.d["lingyun"] == 40


def test_encounter_choice(sim):
    a, saga, myth = _setup(sim)
    saga.d["enc_pending"] = "night_student"
    r = saga.choose("night_student", 0)
    assert r["ok"] and r["result"] and myth.d["lingyun"] >= 40
    assert not saga.choose("night_student", 0)["ok"]       # 只能选一次


def test_world_event(sim):
    a, saga, myth = _setup(sim)
    w = sim.world
    sim.advance(clock.next_time_of_day(w.t, 20.5) - w.t)
    saga._world_tick()
    we = saga.d["world"]
    assert we and not we["done"]
    goal = saga.events[we["id"]]["goal"]
    target = saga.events[we["id"]]["target"]
    for _ in range(goal):
        saga.on_kill(target)
    assert saga.d["world"]["done"]


def test_vendor_gate_and_buy(sim):
    _a, saga, myth = _setup(sim)
    myth.d["lingyun"] = 1000
    myth.d["rep"]["town"] = 0
    assert not saga.buy("town_vendor", "gourd_silver")["ok"]       # 声望不够
    myth.d["rep"]["town"] = 400
    r = saga.buy("town_vendor", "gourd_silver")
    assert r["ok"] and "gourd_silver" in myth.d["bag"] and myth.d["lingyun"] == 880
    assert not saga.buy("town_vendor", "gourd_silver")["ok"]       # 已拥有


def test_bestiary_and_epilogue(sim):
    _a, saga, myth = _setup(sim)
    saga.on_kill("stone_imp")
    entries = {e["id"]: e for e in saga.bestiary_view()}
    assert entries["stone_imp"]["known"] and entries["stone_imp"]["lore"]
    assert not entries["fox_king"]["known"]
    saga._epilogues("coexist")
    assert set(saga.d["epilogue"]) >= {"su_qing", "wang_jianguo"}


def test_markers_merged(sim):
    _a, saga, myth = _setup(sim)
    myth.d["chapter"] = 2
    m = myth.markers()
    assert m.get("su_qing") in ("side", "main", "turnin", "heart", "adventure", "sect")
