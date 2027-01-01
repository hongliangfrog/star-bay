"""主人公玩法、家庭、车辆、城市自运转的测试。"""
from conftest import make_sim
from town.engine import clock
from town.persistence.save import SaveManager
from town.sim import Simulation


def test_content_loaded(sim):
    c = sim.content
    assert "parking_lot" in c.facility_types
    assert "haircut" in __import__("town.agents.actions", fromlist=["ACTIONS"]).ACTIONS
    assert "parking_center" in sim.world.buildings
    # v7：都市版图（metro）最先执行，保证市民与建设系统能看到完整地图
    # v82：断言放宽为设计意图本身——metro 最先 + economy 先于 jobs（允许 obstacles 等新系统插入）
    ids = [s.id for s in sim.systems]
    assert ids[0] == "metro", f"metro 应最先：{ids[:4]}"
    assert ids.index("economy") < ids.index("jobs")


def test_player_create_and_interact(sim):
    ps = sim.player_sys
    r = ps.create({"name": "测试员", "background": "returnee"})
    assert r["ok"]
    a = ps.player
    assert a.is_player and a.home
    assert sim.systems.get("vehicle").car_of(a.id) is not None
    # 在家做饭（v7：剧情第一步把别墅给了主人公，先走到家门口）
    a.pos = list(sim.world.buildings[a.home].door)
    opts = ps.interactions_at(a.home)
    assert any(o["id"] == "cook" for o in opts)
    res = ps.interact({"target": a.home, "interaction": "cook"})
    assert res["ok"], res
    sim.advance(90)
    assert sim.economy.audit()[0]


def test_player_dialogue(sim):
    ps = sim.player_sys
    ps.create({"name": "小周", "background": "graduate"})
    a = ps.player
    npc = sim.world.agents["su_qing"]
    npc.pos = list(a.pos)
    r = ps.talk_open("su_qing")
    assert r["ok"] and r["options"]
    fam0 = npc.r(a.id).familiarity
    for _ in range(3):
        r = ps.talk_choose("friendly")
        assert r["ok"]
    assert npc.r(a.id).familiarity > fam0
    ps.talk_close()
    assert any(a.id in m.people for m in npc.memory.items)


def test_player_moves_are_validated(sim):
    ps = sim.player_sys
    ps.create({"name": "跑者"})
    a = ps.player
    x, z = a.pos
    ps.update_pos({"pos": [x + 2, z], "mode": "walk"}, 1.0)
    ps.update_pos({"pos": [x + 3, z], "mode": "walk"}, 1.2)
    assert abs(a.pos[0] - (x + 3)) < 0.01
    ps.update_pos({"pos": [x + 400, z], "mode": "walk"}, 1.4)     # 瞬移被拒
    assert abs(a.pos[0] - (x + 3)) < 0.01


def test_parking_and_fine(sim):
    ps = sim.player_sys
    ps.create({"name": "司机", "background": "returnee"})
    a = ps.player
    vs = sim.systems.get("vehicle")
    m0 = a.money
    res = vs.park(a, "parking_center", [67, -30])
    assert res["ok"] and res["fee"] > 0
    assert a.money < m0
    assert vs.car_of(a.id)["parked_at"] == "parking_center"
    assert sim.economy.audit()[0]


def test_household_and_rules(sim):
    ps = sim.player_sys
    ps.create({"name": "家长", "background": "parent"})
    hs = sim.systems.get("household")
    h = hs.of(ps.player_id)
    assert h and len(h["members"]) == 2
    assert hs.set_rule(ps.player, "kid_bedtime", True)["ok"]
    assert hs.play_with_kid(ps.player)


def test_city_runs_and_grows():
    sim = make_sim(seed=21)
    w = sim.world
    sim.advance(clock.MIN_PER_DAY * 10)
    c = w.meta["city"]
    assert c["demand"], "应生成需求表"
    assert sim.economy.audit()[0]
    # 城市有演化痕迹：新开的店、立项、科技或时间线
    assert c["timeline"] or c["projects"] or c.get("techs")


def test_market_fills_missing_supermarket():
    sim = make_sim(seed=5)
    w = sim.world
    for bid in ("supermarket", "convenience"):
        w.buildings[bid].status = "closed"
        w.businesses[bid].status = "bankrupt"
    grocery = ("supermarket", "market", "convenience", "vertical_farm")   # v8：规划院也可能建垂直农场补位
    before = {b.id for b in w.buildings.values() if b.kind in grocery}
    sim.advance(clock.MIN_PER_DAY * 15)
    after = {b.id for b in w.buildings.values() if b.kind in grocery and b.status in ("open", "construction")}
    assert after - before, "缺少食品零售时，应有新店补位"
    assert sim.economy.audit()[0]


def test_new_district_opens_when_land_runs_out():
    sim = make_sim(seed=9)
    w = sim.world
    for pl in w.plots.values():
        pl["used_by"] = "x"
    w.meta["city"]["land_shortage"] = 5
    w.gov["treasury"] += 0  # 财政充足（初始 3 万）
    growth = sim.systems.get("city_growth")
    n0 = len(w.meta["districts"])       # v7：都市版图已包含若干片区
    growth._expand()
    assert len(w.meta["districts"]) == n0 + 1
    assert any(pl.get("district") != "starbay" for pl in w.plots.values())
    # 新道路可以寻路到新地块附近
    sim.advance(clock.MIN_PER_DAY)
    assert sim.economy.audit()[0]


def test_save_roundtrip_with_player(tmp_path):
    sim = make_sim(seed=3)
    sim.player_sys.create({"name": "存档员", "background": "parent"})
    sim.advance(clock.MIN_PER_DAY * 1.2)
    sim.save_sections()
    SaveManager(tmp_path).save_current(sim.world.to_dict())
    data = SaveManager(tmp_path).load_current()
    sim2 = Simulation.from_save(sim.cfg, sim.llm, data)
    assert sim2.player_sys.player_id == "player"
    assert sim2.systems.get("vehicle").car_of("player") is not None
    assert sim2.economy.audit()[0]
    sim2.advance(clock.MIN_PER_DAY * 0.5)


def test_migrate_v1_save(tmp_path):
    sim = make_sim(seed=4)
    d = sim.world.to_dict()
    d.pop("format")
    d.pop("sections")
    for b in d["buildings"]:
        b.pop("ext")
        b.pop("district")
    sim2 = Simulation.from_save(sim.cfg, sim.llm, d)
    assert sim2.world.buildings["cafe"].district
