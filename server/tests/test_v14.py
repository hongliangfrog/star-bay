"""v14：山海录（剧情推进 / 门派 / 击杀校验 / 掉落 / 死亡灵蕴 / 标记 / 日志）+ 表情与附近频道。"""
from town.engine import clock


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    myth = sim.systems.get("myth")
    return ps.player, myth


def _night(sim):
    w = sim.world
    sim.advance(clock.next_time_of_day(w.t, 21.0) - w.t)


def test_loaded(sim):
    _a, myth = _setup(sim)
    assert myth._chapters() and "fox_king" in myth.bosses and "hearth" in myth.sects
    assert myth.items.get("wood_staff")


def test_realm_night_gate(sim):
    _a, myth = _setup(sim)
    w = sim.world
    sim.advance(clock.next_time_of_day(w.t, 12.0) - w.t)
    assert not myth.enter(True)["ok"]
    _night(sim)
    assert myth.enter(True)["ok"]


def test_prologue_to_ch1_and_sect(sim):
    a, myth = _setup(sim)
    _night(sim)
    myth.scene_done()                      # 序章对白 → 目标
    assert myth.d["stage"] == "objective"
    myth.enter(True)                       # 进入山海界 → 序章完成
    assert myth.d["chapter"] == 1 and "守灯人" in myth.d["titles"]
    myth.scene_done()                      # 第一章对白 → 击败狐王
    assert myth.objective()["trigger"] == "defeat:fox_king"
    r = myth.kill("fox_king", 30.0)
    assert r["ok"] and r["loot"]
    assert myth.d["stage"] == "end_scene"
    myth.scene_done()                      # 结章 → 门派抉择
    assert myth.d["stage"] == "sect"
    out = myth.choose_sect("hearth")
    assert out["ok"] and myth.d["sect"] == "hearth"
    assert myth.d["awaken"].get("su_qing", 0) >= 40
    assert "前世" in sim.persona(sim.world.agents["su_qing"])


def test_kill_validation(sim):
    _a, myth = _setup(sim)
    assert not myth.kill("stone_imp", 0)["ok"]        # 不在山海界
    _night(sim)
    myth.enter(True)
    assert not myth.kill("fox_king", 3.0)["ok"]       # Boss 战斗时长异常
    n_ok = sum(1 for _ in range(10) if myth.kill("stone_imp", 0)["ok"])
    assert n_ok == 6                                   # 10 秒内最多 6 只


def test_death_and_recover(sim):
    _a, myth = _setup(sim)
    myth.d["lingyun"] = 100
    r = myth.death([1, 2, 3])
    assert r["lost"] == 50 and myth.d["dropped"]["amount"] == 50
    assert myth.recover()["ok"] and myth.d["lingyun"] == 100


def test_markers_and_journal(sim):
    _a, myth = _setup(sim)
    mk = myth.markers()
    assert "wang_jianguo" in mk and mk["wang_jianguo"] == "main"
    j = myth.journal()
    assert any(it["cat"] == "主线" for it in j["items"])


def test_emote_and_nearby(sim):
    a, _myth = _setup(sim)
    em = sim.systems.get("social_emote")
    npc = sim.world.agents["su_qing"]
    npc.place = a.place
    npc.pos = [a.pos[0] + 1, a.pos[1]]
    aff0 = npc.r(a.id).affinity
    r = em.emote("bow", "su_qing")
    assert r["ok"] and "su_qing" in r["targets"]
    assert npc.r(a.id).affinity >= aff0
    r2 = em.emote("bow", "su_qing")                   # 30 秒冷却：不再加好感
    assert npc.r(a.id).affinity <= aff0 + 2.0
    s = em.say("今天天气真好")
    assert s["ok"] and "su_qing" in s["heard"]
