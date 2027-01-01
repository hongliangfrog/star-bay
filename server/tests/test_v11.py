"""v11：手写序章 / 核心居民 / 节奏导演 / 文风指南。"""
from town.engine import clock


def _player(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player


def test_prologue_first(sim):
    a = _player(sim)
    story = sim.systems.get("story")
    story.advance()
    st = story.state()
    assert st["chapter"].startswith("序章")
    assert a.home == "house_vacant"            # 序章给了河畔小屋
    # 第一个步骤是渡轮对白（scene），完成后目标是走到住处
    story.command(None, {"type": "story_scene_done"})
    assert story.state()["objective"]["at"] == "house_vacant"
    # 主线的别墅、动物园依赖的特性仍然开启
    feats = sim.content.world_cfg["features"]
    assert feats["villa"] and feats["zoo"] and feats["metro"]


def test_prologue_sleep_trigger(sim):
    a = _player(sim)
    story = sim.systems.get("story")
    story.advance()
    # 快进到"回家睡觉"目标
    steps = story._chapter()["steps"]
    idx = next(i for i, s in enumerate(steps) if s.get("trigger") == "act:sleep")
    story.d.update({"step": idx, "progress": 0})
    story.advance()
    sim.track("act:sleep", bid=a.home)
    assert story.d["step"] > idx


def test_core_cast_persona_and_hearts(sim):
    cc = sim.systems.get("core_cast")
    assert set(cc.cast) >= {"su_qing", "wang_jianguo", "liu_xiaoman", "lin_xiao", "zhou_yu"}
    su = sim.world.agents["su_qing"]
    p = sim.persona(su)
    assert "每天的固定习惯" in p and "咖啡馆" in p
    for h in (2, 4, 6, 8, 10):
        sc = cc.heart_script("su_qing", h)
        assert sc and sc["title"] and len(sc["lines"]) >= 2 and sc["keepsake"]


def test_core_heart_event_uses_script(sim):
    a = _player(sim)
    life = sim.systems.get("life")
    npc = sim.world.agents["wang_jianguo"]
    life._heart_event(npc, a, 2)       # mock LLM → 直接用手写骨架
    got = life.d["collect"]["hearts"][-1]
    assert got["title"] == "一包小米"
    assert any(k["name"] == "一包小米" for k in a.ext.get("keepsakes", []))


def test_rituals_run(sim):
    w = sim.world
    cc = sim.systems.get("core_cast")
    # 跳到 7:30 附近（老王喂鸽子）
    target = clock.next_time_of_day(w.t, 7.6)
    sim.advance(target - w.t)
    cc.on_hour()
    assert any(k.startswith("wang_jianguo:") for k in cc._done)


def test_director_quiet_and_surprise(sim):
    a = _player(sim)
    w = sim.world
    rd = sim.systems.get("rhythm")
    w.bus.drain()
    # 黄昏、户外、晴天 → 安静时刻
    sim.advance(clock.next_time_of_day(w.t, 17.8) - w.t)
    a.place = None
    a.action = None
    w.weather["kind"] = "sunny"
    rd.d["day"] = w.day()
    rd.d["quiet_done"] = False
    rd.on_hour()
    msgs = w.bus.drain()
    assert rd.d["quiet_done"]
    assert any(m.get("kind") == "quiet" for m in msgs)
    # 冷场 → 惊喜
    rd.d["surprise_done"] = False
    rd.d["felt"] = []
    rd.d["surprise_h"] = 0.0
    rd.on_hour()
    msgs = w.bus.drain()
    assert rd.d["surprise_done"]
    assert any(m.get("type") in ("npc_approach", "notification") for m in msgs)


def test_style_guide_injected(sim):
    s, _u = sim.prompts.render("life_writer", task="x", persona="p", relation="r", memories="m", player="p", format="{}")
    assert "文风要求" in s and "禁用" in s
