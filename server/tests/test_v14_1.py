"""v14.1：组队与 AI 同伴 / 遥测（脱敏、默认关闭）/ 多语言键齐全 / 内容校验。"""
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]


def _setup(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player, sim.systems.get("companions")


def test_invite_gate_and_join(sim):
    a, comp = _setup(sim)
    su = sim.world.agents["su_qing"]
    su.r(a.id).affinity = -20
    su.r(a.id).trust = 0
    r = comp.invite("su_qing")
    assert not r["ok"]
    su.r(a.id).affinity = 60
    su.r(a.id).trust = 40
    r = comp.invite("su_qing")
    assert r["ok"] and r["party"][0]["id"] == "su_qing"
    assert r["party"][0]["role"] == "healer"            # 咖啡馆老板 → 治疗
    assert comp.invite("su_qing")["ok"]                  # 重复邀请不报错
    assert len(comp.d["party"]) == 1


def test_party_limit(sim):
    a, comp = _setup(sim)
    for nid in ("su_qing", "wang_jianguo", "zhou_yu"):
        n = sim.world.agents[nid]
        n.r(a.id).affinity = 80
        n.r(a.id).trust = 80
    assert comp.invite("su_qing")["ok"]
    assert comp.invite("wang_jianguo")["ok"]
    assert not comp.invite("zhou_yu")["ok"]


def test_line_template_and_victory(sim):
    a, comp = _setup(sim)
    n = sim.world.agents["wang_jianguo"]
    n.r(a.id).affinity = 80
    n.r(a.id).trust = 80
    comp.invite("wang_jianguo")
    ln = comp.line("boss")
    assert ln["ok"] and ln["text"]
    aff0 = n.r(a.id).affinity
    comp.victory("测试 Boss")
    assert n.r(a.id).affinity > aff0
    assert any("测试 Boss" in m.text for m in n.memory.recent(5))


def test_words_join_party(sim):
    a, comp = _setup(sim)
    words = sim.systems.get("words")
    n = sim.world.agents["zhou_yu"]
    n.r(a.id).affinity = 70
    n.r(a.id).trust = 60
    notes = words.apply_actions("zhou_yu", "一起去秘境吧", [{"do": "join_party"}])
    assert "zhou_yu" in comp.d["party"] and notes


def test_telemetry_off_by_default_and_scrub(tmp_path):
    from town.ops.telemetry import Telemetry
    t = Telemetry()
    t.configure(tmp_path)
    assert not t.enabled
    t.event("boss_down", what="boss:x")
    assert not (tmp_path / "logs" / "telemetry.jsonl").exists()
    t.set_enabled(True)
    t.event("boss_down", what="boss:x", text="秘密聊天", api_key="sk-xxx")
    t.event("not_allowed_event", x=1)
    lines = (tmp_path / "logs" / "telemetry.jsonl").read_text(encoding="utf-8").splitlines()
    assert len(lines) == 1 and "秘密聊天" not in lines[0] and "sk-xxx" not in lines[0]
    try:
        raise ValueError("boom")
    except ValueError as e:
        t.error(e, where="test")
    assert "boom" in (tmp_path / "logs" / "errors.jsonl").read_text(encoding="utf-8")


def test_i18n_keys_match():
    zh = yaml.safe_load((ROOT / "content/i18n/zh.yaml").read_text(encoding="utf-8"))
    en = yaml.safe_load((ROOT / "content/i18n/en.yaml").read_text(encoding="utf-8"))
    assert set(zh) == set(en)
