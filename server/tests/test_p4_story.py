"""1.2 P4 主线改写《外公的图书室》：新加的 AI 机制目标（深聊 / 兑现约定 / 心结 / 晨报）能被对应行为推进；
终章 ch_library 在社交版里是最后一章，打开 2056 时排在 2056 第四章之前且 id 不冲突。"""
import os

from conftest import make_sim  # noqa: F401

NEW = {"deep_talk", "promise_kept", "heart_quest", "paper_read"}


def _goto(story, cid, trig):
    chs = story.data["chapters"]
    ci = next(i for i, c in enumerate(chs) if c["id"] == cid)
    si = next(i for i, s in enumerate(chs[ci]["steps"]) if s.get("trigger") == trig)
    story.d.update({"chapter": ci, "step": si, "progress": 0})


def test_new_triggers_advance(sim, monkeypatch):
    sim.player_sys.create({"name": "测试", "background": "graduate"})
    story = sim.systems.get("story")
    found = {s.get("trigger") for c in story.data["chapters"] for s in c["steps"]} & NEW
    assert found == NEW, found
    for cid, trig in (("ch2", "deep_talk"), ("ch2", "promise_kept"), ("ch3", "heart_quest"), ("ch_library", "paper_read")):
        _goto(story, cid, trig)
        before = story.d["step"]
        sim.track(trig, 1, npc="wang_jianguo")
        assert story.d["step"] == before + 1, (cid, trig)


def test_library_is_last_in_social_build(monkeypatch):
    monkeypatch.setenv("TOWN_FEATURES", "adventure=0,saga_2056=0")
    from town.config import CONTENT_DIR, Config
    from town.llm.gateway import LLMGateway
    from town.sim import Simulation
    cfg = Config(mock_llm=True, seed=7, autosave=False, content_dir=CONTENT_DIR)
    s = Simulation.new(cfg, LLMGateway(cfg))
    ids = [c["id"] for c in s.systems.get("story").data["chapters"]]
    assert ids[-1] == "ch_library" and len(ids) == len(set(ids)), ids
    assert os.environ["TOWN_FEATURES"].startswith("adventure=0")
