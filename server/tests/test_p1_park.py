"""1.2 冒险线停放（doc/产品收敛与升级计划_20261029.md 第 4.1 节）：
- 社交版配置下不加载 adventure_systems，主线不接 2056 章节；
- 冒险系统的存档段在社交版里存读档往返后原样保留，打开开关后能读回（停放可逆）。"""
from town.config import CONTENT_DIR, Config
from town.llm.gateway import LLMGateway
from town.persistence.save import SaveManager
from town.sim import Simulation

ADV = {"adventure", "invasion", "saga"}   # myth 保留：它提供任务日志 myth_journal


def _sim(monkeypatch, feats: str) -> Simulation:
    monkeypatch.setenv("TOWN_FEATURES", feats)
    cfg = Config(mock_llm=True, seed=7, autosave=False, content_dir=CONTENT_DIR)
    return Simulation.new(cfg, LLMGateway(cfg))


def _ids(sim) -> set:
    return {s.id for s in sim.systems}


def test_social_build_parks_adventure(monkeypatch):
    sim = _sim(monkeypatch, "adventure=0,saga_2056=0")
    assert not (ADV & _ids(sim)), _ids(sim) & ADV
    # 社交核心与第三章依赖的建设系统都还在
    for sid in ("player", "myth", "words", "mind", "deep_talk", "media", "story", "construction", "companions"):
        assert sid in _ids(sim), sid
    story = sim.systems.get("story")
    chapters = [c.get("id") for c in story.data.get("chapters", [])]
    assert chapters[-1] == "ch_library" and "ch5" not in chapters, chapters   # 2056 的章节没有接上
    sim.advance(3 * 60)          # 跑 3 个游戏小时，不能因为缺系统报错


def test_adventure_sections_survive_social_save(monkeypatch, tmp_path):
    full = _sim(monkeypatch, "adventure=1,saga_2056=1")
    assert ADV <= _ids(full)
    full.save_sections()
    before = {k: full.world.sections[k] for k in ADV if k in full.world.sections}
    assert before, "冒险系统应写出存档段"
    sm = SaveManager(tmp_path)
    sm.save_current(full.world.to_dict())
    # 社交版读档 → 再存档：冒险段不能丢
    monkeypatch.setenv("TOWN_FEATURES", "adventure=0,saga_2056=0")
    social = Simulation.from_save(full.cfg, full.llm, sm.load_current())
    assert not (ADV & _ids(social))
    social.save_sections()
    sm.save_current(social.world.to_dict())
    # 打开开关读回
    monkeypatch.setenv("TOWN_FEATURES", "adventure=1,saga_2056=1")
    back = Simulation.from_save(full.cfg, full.llm, sm.load_current())
    assert ADV <= _ids(back)
    for k, sec in before.items():
        assert back.world.sections.get(k, {}).get("v") == sec["v"], k


def test_myth_story_silent_when_parked(monkeypatch):
    sim = _sim(monkeypatch, "adventure=0,saga_2056=0")
    sim.player_sys.create({"name": "测试", "background": "graduate"})
    myth = sim.systems.get("myth")
    assert myth.parked
    sent = []
    orig = sim.world.bus.send
    sim.world.bus.send = lambda m: (sent.append(m), orig(m))
    sim.advance(24 * 60)
    assert not [m for m in sent if m.get("type") == "myth_event" or (m.get("type") == "notification" and m.get("kind") == "myth")]
    cats = {i["cat"] for i in myth.journal()["items"]}
    assert "主线" not in cats and "师门" not in cats
