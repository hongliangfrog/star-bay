"""v82 人生经营系统测试（设计 §10，测试 1~4；只写不跑）。

运行：cd server && .venv/bin/python -m pytest -q tests/test_v82.py
"""
import asyncio

from conftest import make_sim  # noqa: F401  (与现有测试保持一致的导入；用 sim fixture)
from town.engine import clock
from town.persistence.save import SaveManager
from town.sim import Simulation


def _player(sim):
    ps = sim.player_sys
    ps.create({"name": "测试", "background": "graduate"})
    return ps.player


def test_gig_pays_and_limits(sim):
    """1. 餐馆连做 4 次送外卖成功、第 5 次失败；钱增加；经济对账通过。"""
    a = _player(sim)
    w = sim.world
    gigs = sim.systems.get("gigs")
    assert gigs is not None
    rest = next(b for b in w.buildings.values() if b.kind == "restaurant")
    m0 = a.money
    for i in range(4):
        r = gigs.command(None, {"type": "gig_do", "target": rest.id, "gig": "delivery"})
        assert r["ok"], f"第 {i + 1} 次应成功：{r}"
    r5 = gigs.command(None, {"type": "gig_do", "target": rest.id, "gig": "delivery"})
    assert not r5["ok"], "超过每日上限应失败"
    assert a.money > m0, "报酬应让钱增加"
    assert sim.economy.audit()[0], "经济对账应通过"


def test_furniture_buy_place(sim, tmp_path):
    """2. 买床 → 放进自己家槽位 → view 能看到 → 存档读档后仍在。"""
    a = _player(sim)
    homestead = sim.systems.get("homestead")
    assert homestead is not None
    # v82：给点现金（走 ext 转账，保持货币守恒）
    sim.economy.transfer("ext", f"agent:{a.id}", 5000, "测试资助")
    r = homestead.command(None, {"type": "home_buy", "item": "f_bed_basic"})
    assert r["ok"], r
    assert "f_bed_basic" in homestead.d["owned"]
    r = homestead.command(None, {"type": "home_place", "slot": 0, "item": "f_bed_basic"})
    assert r["ok"], r
    view = homestead.view("home", {})
    assert any(s["item"] == "f_bed_basic" for s in view["slots"]), view
    assert view["comfort"] > 0
    # v82：存读档往返（JSON），槽位与拥有列表应仍在
    sim.save_sections()
    sm = SaveManager(tmp_path)
    sm.save_current(sim.world.to_dict())
    sim2 = Simulation.from_save(sim.cfg, sim.llm, sm.load_current())
    h2 = sim2.systems.get("homestead")
    v2 = h2.view("home", {})
    assert "f_bed_basic" in [str(x) for x in h2.d["owned"]]
    assert any(s["item"] == "f_bed_basic" for s in v2["slots"]), v2


def test_venture_flow(sim):
    """3. 给钱 → 开店 → 推进到竣工 → 岗位已建 → 注入现金 → 分红；对账通过。"""
    a = _player(sim)
    v = sim.systems.get("venture")
    assert v is not None
    sim.economy.transfer("ext", f"agent:{a.id}", 50000, "创业启动金")
    plots = v.command(None, {"type": "venture_plots"})["plots"]
    assert plots, "应有空闲地块"
    r = v.command(None, {"type": "venture_start", "plot": plots[0]["id"], "venture": "v_cafe", "name": "测试咖啡馆"})
    assert r["ok"], r
    bid = r["building"]
    # 推进到竣工（咖啡馆 3 天 + 余量）
    sim.advance(clock.MIN_PER_DAY * 6)
    b = sim.world.buildings[bid]
    assert b.status == "open", f"应已竣工开业：{b.status}"
    # 激活：设价目 + 加岗位（幂等，必要时显式触发一次）
    v.on_day()
    assert any(j.building == bid for j in sim.world.jobs.values()), "应已创建岗位"
    biz = sim.world.businesses.get(bid)
    assert biz is not None and biz.prices, "应已设为玩家店铺并配置价目"
    # v82：注入现金走 ext（守恒），再触发一次 on_day 收分红
    sim.economy.transfer("ext", f"biz:{bid}", 6000, "测试注资")
    m0 = a.money
    v.on_day()
    assert a.money > m0, "应收到店铺分红"
    assert sim.economy.audit()[0], "经济对账应通过"


def test_wallet_ledger(sim):
    """4. 任意一笔交易后 ledger 有记录，且最多 50 条。"""
    a = _player(sim)
    wallet = sim.systems.get("wallet")
    assert wallet is not None
    before = len(wallet.d["ledger"])
    sim.economy.transfer("ext", f"agent:{a.id}", 500, "测试入账")
    assert len(wallet.d["ledger"]) > before, "涉及主人公的转账应记账"
    sim.economy.transfer("ext", f"agent:{a.id}", 100000, "备用金")
    for i in range(60):
        sim.economy.transfer(f"agent:{a.id}", "ext", 1, f"支出{i}")
    assert len(wallet.d["ledger"]) <= 50, "账本应封顶 50 条"


def test_deep_talk_mock(sim):
    """6. mock 模式下 `deep_send` 返回 sid，驱动生成后 `talk_stream` done 消息带文本（§10 测试6）。

    深聊是 fire-and-forget 协程（sim._spawn → asyncio.ensure_future），同步测试里需自建事件
    循环显式驱动到完成。mock 下 chat_stream 不产出→回落 _mock（非空）→finally 必发 done。
    """
    _player(sim)                       # v82：_send 需要 sim.player_sys.player
    deep = sim.systems.get("deep_talk")
    assert deep is not None
    # v82：取一个在世居民（非玩家）；via=phone 豁免面对面距离限制
    npc = next((ag for ag in sim.world.agents.values()
                if getattr(ag, "alive", True) and not getattr(ag, "is_player", False)), None)
    assert npc is not None, "世界应至少有一名在世居民"
    sim.world.bus.drain()              # 清空既有 outbox，只观察本轮深聊
    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)
    try:
        base = set(sim.tasks)          # 记录已有后台任务，只驱动本轮新增的深聊任务
        r = deep.command(None, {"type": "deep_send", "npc": npc.id,
                                "text": "你好，最近镇上有什么新鲜事吗？", "via": "phone"})
        assert r and r.get("ok"), r
        sid = r.get("sid")
        assert sid, "deep_send 应返回 sid"
        pending = [t for t in sim.tasks if t not in base]
        assert pending, "deep_send 应已派发一个生成任务"
        loop.run_until_complete(asyncio.gather(*pending))
    finally:
        loop.close()
        asyncio.set_event_loop(None)
    msgs = [m for m in sim.world.bus.drain()
            if m.get("type") == "talk_stream" and m.get("channel") == "deep"
            and m.get("sid") == sid]
    done = [m for m in msgs if m.get("done")]
    assert done, "应收到 channel=deep 的 done 收尾消息"
    assert str(done[0].get("text", "")).strip(), "done 消息应带回复文本"


def _mind_think(sim, mind, a, payload: dict) -> None:
    """v82：把 sim.llm.chat_json 换成返回 payload 的协程，驱动 mind._think(a) 跑完整校验路径（§10 测试5）。

    深聊/心智都是 await 型；同 pytest 无运行中事件循环 → 用 asyncio.run 显式驱动单个协程。
    """
    async def _fake(*_args, **_kwargs):
        return payload
    sim.llm.chat_json = _fake                # v82：fixture 每次新建，monkeypatch 不跨用例污染
    asyncio.run(mind._think(a))


def test_mind_rejects_bad_output(sim):
    """5. 大模型返回非法 activity / 不存在 place 时居民不崩溃，且不写入坏数据（§10 测试5）。

    通过 monkeypatch chat_json 走 mind._think → _apply 的真实校验路径：
    - 非法 activity → _apply 白名单直接丢弃，mind_next 不写入；
    - 合法 activity + 不存在 place → mind_next 写入但 place 回落 None（交回 brain 选点）。
    """
    from town.agents.actions import ACTIONS
    _player(sim)                             # v82：mind.on_hour 需玩家，_approach_player 也需，保守先建
    mind = sim.systems.get("mind")
    assert mind is not None
    npc = next((ag for ag in sim.world.agents.values()
                if getattr(ag, "alive", True) and not getattr(ag, "is_player", False)
                and ag.stage != "child"), None)
    assert npc is not None, "世界应至少有一名在世成年居民"
    valid_act = next(iter(ACTIONS))          # v82：任一真实行动键，保证 activity in ACTIONS

    # v82：case A —— 非法 activity，期望 mind_next 不写入
    npc.ext.pop("mind_next", None)
    _mind_think(sim, mind, npc, {"activity": "__no_such_action__", "thought": "想走走", "why": "闷"})
    assert "mind_next" not in npc.ext, "非法 activity 不应写入 mind_next"

    # v82：case B —— 合法 activity + 不存在的 place，期望 mind_next 存在但 place is None
    npc.ext.pop("mind_next", None)
    _mind_think(sim, mind, npc, {"activity": valid_act, "thought": "想去", "why": "办点事",
                                 "place": "no_such_building_v82"})
    assert "mind_next" in npc.ext, "合法 activity 应写入 mind_next"
    assert npc.ext["mind_next"]["place"] is None, "不存在的 place 应回落 None（交回 brain）"


def test_obstacles_block_route(sim):
    """7. 加载障碍表后居民寻路不横穿城堡矩形（§10 测试7）。

    ObstaclesSystem 在 setup 时把 obstacles_v82.yaml 的矩形写入 nav.obstacles 并 invalidate 重算边。
    城堡 rect=[182,-183,218,-147]（obstacles_v82.yaml L8）；起终点 (150,-165)/(240,-165) 分居城堡
    东西两侧、同一 z（城堡纵深中线），直线必穿城堡——落地后的路网应无横穿城堡的可走边，实际路径也不落入城堡。
    """
    w = sim.world
    nav = w.nav
    castle = [182.0, -183.0, 218.0, -147.0]
    # v82：障碍系统应已在启动时载入城堡矩形
    assert castle in nav.obstacles, f"城堡障碍矩形应已载入 nav.obstacles：{nav.obstacles}"

    def _crosses(pa, pb, rect) -> bool:
        # v82：与 RoadNav._edge_blocked 同口径沿线段采样（多采端点更严），任一点落入矩形内部即视为穿过
        for t in (0.0, 0.25, 0.5, 0.75, 1.0):
            x = pa[0] + (pb[0] - pa[0]) * t
            z = pa[1] + (pb[1] - pa[1]) * t
            if rect[0] < x < rect[2] and rect[1] < z < rect[3]:
                return True
        return False

    # v82：不变量——人行道路网中不存在横穿城堡的可走边（这正是绕障的根保证）
    for a_idx, nbrs in nav.adj.items():
        pa = nav.nodes[a_idx]
        for b_idx, _d in nbrs:
            pb = nav.nodes[b_idx]
            assert not _crosses(pa, pb, castle), f"存在横穿城堡的路段：{pa}→{pb}"

    # v82：按设计文本求 (150,-165)→(240,-165) 的实际路径，任一顶点都不落在城堡内部
    src, dst = (150.0, -165.0), (240.0, -165.0)
    path = nav.route(None, src, w._nearest_face(src), None, dst, w._nearest_face(dst))
    assert path, "应能求出一条路径"
    for p in path:
        inside = castle[0] < p[0] < castle[2] and castle[1] < p[1] < castle[3]
        assert not inside, f"路径顶点落入城堡：{p}，全路径={path}"
