"""分层决策。

L0 移动/动画：服务器给出路径与起始时间，客户端插值。
L1 效用 AI：每当手头没有行动，就对 (行动, 地点) 候选打分，按 softmax 采样。
L2 每日计划：起床时生成（LLM 或模板），作为效用加成与日程展示。
L3 重大决策：见 systems/*，通过 sim.decide_major 调 LLM 或规则。
"""
from __future__ import annotations

import logging
import math

from ..engine import clock
from ..engine.util import clamp, dist, weighted_choice
from ..engine.world import OUTDOOR_KINDS, WALK_SPEED, path_length, point_on_path
from .actions import ACTIONS, PUBLIC_ROAM_KINDS, resolve_plan_activity
from .agent import NEEDS

log = logging.getLogger("town.brain")

# 每游戏分钟的需求自然衰减
DECAY = {"hunger": 0.13, "energy": 0.085, "social": 0.085, "fun": 0.075, "hygiene": 0.055}

EMOTION_LABELS = [
    # (valence 下限, arousal 下限, 标签)
    (0.55, 0.55, "兴奋"), (0.55, 0.0, "幸福"), (0.25, 0.5, "开心"), (0.25, 0.0, "愉快"),
    (-0.1, 0.6, "紧张"), (-0.1, 0.0, "平静"), (-0.45, 0.6, "烦躁"), (-0.45, 0.0, "低落"),
    (-2, 0.6, "愤怒"), (-2, 0.0, "难过"),
]


def emotion_label(v: float, a: float) -> str:
    for lv, la, lab in EMOTION_LABELS:
        if v >= lv and a >= la:
            return lab
    return "平静"


def nudge_emotion(agent, dv: float, da: float = 0.0, label: str | None = None) -> None:
    e = agent.emotion
    e["valence"] = clamp(e.get("valence", 0) + dv, -1, 1)
    e["arousal"] = clamp(e.get("arousal", 0.4) + da, 0, 1)
    e["label"] = label or emotion_label(e["valence"], e["arousal"])
    e["t"] = 0


# ---------------------------------------------------------------- 需求 ----
def update_needs(sim, agent, dt: float) -> None:
    w = sim.world
    act = agent.action or {}
    atype = act.get("type")
    rates = ACTIONS[atype].rates if atype in ACTIONS and not agent.path else {}
    mul_decay = 0.35 if atype == "sleep" else 1.0
    for k, r in DECAY.items():
        agent.needs[k] = clamp(agent.needs[k] - r * dt * mul_decay, 0, 100)
    # 外向的人社交需求消耗更快
    agent.needs["social"] = clamp(agent.needs["social"] - dt * 0.03 * (agent.p("E") - 0.5), 0, 100)
    for k, r in rates.items():
        if k == "health":
            agent.health = clamp(agent.health + r * dt / 60, 0, 100)
        elif k in agent.needs:
            agent.needs[k] = clamp(agent.needs[k] + r * dt / 60, 0, 100)
    # 安全感：趋向基准值，受治安和天气影响
    base = 72 - w.counters.get("crime_recent", 0) * 6 + (5 if agent.home else -20)
    if w.weather.get("kind") == "storm" and agent.path:
        base -= 20
    agent.needs["safety"] += (clamp(base, 10, 95) - agent.needs["safety"]) * min(1.0, dt * 0.01)
    # 健康
    if agent.needs["hunger"] < 8 or agent.needs["energy"] < 5:
        agent.health = clamp(agent.health - 0.02 * dt, 0, 100)
    elif agent.health < 95 and not agent.sick:
        agent.health = clamp(agent.health + 0.004 * dt, 0, 100)
    if agent.sick:
        agent.health = clamp(agent.health - 0.006 * dt, 0, 100)
    # 情绪回落到由需求决定的基线
    n = agent.needs
    base_v = ((n["hunger"] + n["energy"] + n["social"] + n["fun"]) / 400 - 0.5) * 0.9 + (agent.health - 70) / 200
    base_v += (0.5 - agent.p("N")) * 0.2
    e = agent.emotion
    e["valence"] = clamp(e["valence"] + (base_v - e["valence"]) * min(1, dt * 0.004), -1, 1)
    e["arousal"] = clamp(e["arousal"] + (0.4 - e["arousal"]) * min(1, dt * 0.006), 0, 1)
    new_label = emotion_label(e["valence"], e["arousal"])
    if new_label != e.get("label"):
        e["label"] = new_label
        agent.touch()


# ---------------------------------------------------------------- 移动 ----
def travel(sim, agent, dest: str) -> float:
    """开始前往 dest（通过出行服务决定步行或开车），返回预计分钟数。"""
    w = sim.world
    if agent.place == dest and not agent.path:
        return 0.0
    trip = sim.services["mobility"].plan_trip(agent, dest)
    path = list(trip.path)
    b = w.buildings[dest]
    if b.kind in OUTDOOR_KINDS or b.kind in ("cafe", "restaurant", "bar", "community"):
        idx = sum(1 for o in w.agents.values() if o.place == dest) + hash(agent.id) % 7
        path.append(w.spot(b, idx))
    agent.path = [[round(p[0], 2), round(p[1], 2)] for p in path]
    agent.path_t0 = w.t
    agent.path_len = path_length(path)
    agent.path_speed = trip.speed
    agent.travel_mode = trip.mode
    agent.dest = dest
    agent.place = None
    if trip.mode == "drive":
        vs = sim.systems.get("vehicle")
        if vs:
            car = vs.car_of(agent.id)
            if car:
                car["parked_at"] = None
                car["driving"] = True
            agent.ext.setdefault("trip", {})["parking"] = trip.parking
            agent.ext["trip"]["meters"] = agent.path_len
    agent.touch()
    return agent.path_len / trip.speed


def update_motion(sim, agent) -> bool:
    """推进行走。返回 True 表示本步到达。"""
    if not agent.path:
        return False
    w = sim.world
    s = (w.t - agent.path_t0) * agent.path_speed
    x, z, hd = point_on_path(agent.path, s)
    agent.pos = [x, z]
    agent.heading = hd
    if s >= agent.path_len:
        agent.pos = list(agent.path[-1])
        agent.path = []
        agent.place = agent.dest
        agent.dest = None
        if agent.travel_mode == "drive":
            vs = sim.systems.get("vehicle")
            trip = agent.ext.pop("trip", {})
            if vs:
                car = vs.car_of(agent.id)
                if car:
                    car["driving"] = False
                    lot = trip.get("parking")
                    dest_b = w.buildings.get(agent.place)
                    if lot and lot in w.buildings:
                        car["parked_at"] = lot
                        lb = w.buildings[lot]
                        car["pos"] = [lb.x + w.rng.uniform(-lb.w / 3, lb.w / 3), lb.z + w.rng.uniform(-lb.d / 3, lb.d / 3)]
                        fee = vs.parking_price(lot)
                        if fee:
                            sim.economy.transfer(f"agent:{agent.id}", "gov", fee, "停车费")
                    else:
                        car["parked_at"] = agent.place
                        if dest_b:
                            car["pos"] = [dest_b.door[0] + 4, dest_b.door[1] + 4]
                    vs.drive_cost(agent, trip.get("meters", 0))
                    w.bus.send({"type": "vehicle", "car": car})
            agent.travel_mode = "walk"
        agent.touch()
        return True
    return False


# ---------------------------------------------------------------- 时间表 ----
def job_of(sim, agent):
    return sim.world.jobs.get(agent.job) if agent.job else None


def works_today(sim, agent, t: float | None = None) -> bool:
    job = job_of(sim, agent)
    if job is None:
        return False
    t = sim.world.t if t is None else t
    if job.volunteer:
        return not clock.is_weekend(t)
    wd = clock.weekday(t)
    b = sim.world.buildings.get(job.building)
    if b is None:
        return False
    office_like = job.public or b.kind in ("office", "bank", "news", "incubator", "school", "cityhall", "clinic")
    if b.kind == "police":
        return wd != (hash(agent.id) % 7)
    if office_like:
        return wd < 5
    return wd != (sum(map(ord, agent.id)) % 7)  # 服务业：每周轮休一天


def in_shift(sim, agent, t: float | None = None) -> bool:
    job = job_of(sim, agent)
    if job is None:
        return False
    t = sim.world.t if t is None else t
    h = clock.hour(t)
    o, c = job.hours
    return (o <= h < c) if o <= c else (h >= o or h < c)


def shift_minutes(job) -> float:
    o, c = job.hours
    return ((c - o) if o <= c else (24 - o + c)) * 60


def bedtime(agent) -> float:
    # 尽责性高睡得早；年轻外向的人睡得晚
    return clamp(22.0 + (0.5 - agent.p("C")) * 2.5 + (35 - agent.age) * 0.03 + agent.p("E") * 0.6, 21.0, 25.5)


def waketime(agent) -> float:
    return clamp(6.5 + (0.5 - agent.p("C")) * 2.2 + (35 - agent.age) * 0.02, 5.0, 9.5)


def is_night_for(agent, t: float) -> bool:
    h = clock.hour(t)
    bt, wt = bedtime(agent), waketime(agent)
    if bt >= 24:
        return (h >= bt - 24 and h < wt)
    return h >= bt or h < wt


# ---------------------------------------------------------------- 计划（L2） ----
def template_plan(sim, agent) -> list[dict]:
    """按作息、工作、兴趣生成一天的粗粒度日程。"""
    w = sim.world
    rng = w.rng
    day = w.day()
    plan = []
    wt = waketime(agent)
    bt = bedtime(agent)

    def add(s, e, act, place=None, note=""):
        plan.append({"start": round(s, 2), "end": round(e, 2), "activity": act,
                     "label": ACTIONS[act].label if act in ACTIONS else act, "place": place, "note": note})

    add(wt, wt + 0.5, "shower", agent.home)
    if agent.p("C") > 0.7 and rng.random() < 0.5 and agent.age < 60:
        add(wt + 0.5, wt + 1.1, "jog", "park")
    t0 = wt + 1.2
    job = job_of(sim, agent)
    if job and works_today(sim, agent):
        o, c = job.hours
        if o > t0 + 0.5:
            add(t0, o - 0.3, "cook" if agent.pantry > 0 else "coffee", None)
        act = "patrol" if w.buildings[job.building].kind == "police" and rng.random() < 0.5 else "work"
        if w.buildings[job.building].kind == "news":
            act = "interview" if rng.random() < 0.5 else "work"
        if c - o > 6:
            add(o, 12, act, job.building, job.title)
            add(12, 13, "eat_out", None, "午饭")
            add(13, c, "work", job.building, job.title)
        else:
            add(o, c, act, job.building, job.title)
        t0 = c if c > o else 24
    else:
        add(t0, t0 + 1, "cook" if agent.pantry > 0 else "coffee", None)
        t0 += 1
        # 无业或休息日：按兴趣安排
        options = _leisure_pool(agent)
        while t0 < 17:
            act = rng.choice(options)
            dur = rng.uniform(1.2, 2.5)
            add(t0, min(17, t0 + dur), act, None)
            t0 += dur
            if 11.5 < t0 < 13.5:
                add(t0, t0 + 1, "eat_out", None, "午饭")
                t0 += 1
    if t0 < 20:
        add(max(t0, 18), max(t0, 18) + 1, "eat_out" if agent.money > 150 else "cook", None, "晚饭")
        t0 = max(t0, 18) + 1
    if t0 < bt - 0.5:
        evening = ["drink", "movie", "walk_park", "relax_home", "hangout"]
        if agent.p("E") < 0.35:
            evening = ["relax_home", "read", "walk_park"]
        act = rng.choice(evening)
        add(t0, min(bt - 0.3, t0 + 2), act, None)
    add(bt, bt + 8, "sleep", agent.home)
    # 承诺
    for c in agent.commitments:
        if clock.day_index(c["t"]) == day:
            h = clock.hour(c["t"])
            add(h, h + 1.5, c.get("activity", "coffee"), c.get("place"), f"和{w.name_of(c.get('with'))}的约定")
    plan.sort(key=lambda p: p["start"])
    return plan


def _leisure_pool(agent) -> list[str]:
    pool = ["walk_park", "coffee", "hangout", "relax_home"]
    it = " ".join(agent.interests)
    if any(k in it for k in ("读书", "书", "小说", "历史", "书法")):
        pool += ["read", "read"]
    if any(k in it for k in ("健身", "跑", "散打", "瑜伽")):
        pool += ["workout", "workout"]
    if any(k in it for k in ("潮流", "探店", "购物")):
        pool += ["shopping"]
    if any(k in it for k in ("拍视频",)):
        pool += ["film", "film", "film"]
    if any(k in it for k in ("下棋", "京剧", "社区")) or agent.age > 55:
        pool += ["volunteer", "walk_park"]
    if any(k in it for k in ("编程", "独立游戏")):
        pool += ["study"]
    return pool


def plan_bonus(agent, atype: str, bid: str | None, h: float, sim=None) -> float:
    # v82：客流倍率——店铺升级后 b.ext.traffic > 1，提高该店在计划活动中的加成（§5.5-5）；
    #      sim 为末尾新增默认参，缺省时 traffic=1.0（行为与旧版一致）。
    tf = 1.0
    if sim is not None and bid:
        tb = sim.world.buildings.get(bid)
        if tb is not None:
            tf = float(tb.ext.get("traffic", 1.0) or 1.0)
    for p in agent.plan:
        s, e = p["start"], p["end"]
        hh = h if h >= s or e < 24 else h + 24
        if s <= hh < e or (e > 24 and h < e - 24 and s > h):
            if p["activity"] == atype:
                return (1.8 if (p.get("place") in (None, bid)) else 1.0) * tf
    return 0.0


# ---------------------------------------------------------------- 效用 AI（L1） ----
def _urgency(v: float) -> float:
    return 1.0 + ((100.0 - v) / 28.0) ** 2


def _need_value(agent, rates: dict, minutes: float) -> float:
    val = 0.0
    for k, r in rates.items():
        if k == "health":
            if agent.health < 80 or agent.sick:
                val += min(r * minutes / 60, 100 - agent.health) * (1 + (100 - agent.health) / 20)
            continue
        cur = agent.needs.get(k)
        if cur is None:
            continue
        gain = r * minutes / 60
        if gain >= 0:
            val += min(gain, 100 - cur) * _urgency(cur)
        else:
            val += gain * 0.4 * _urgency(cur)
    return val


def candidates(sim, agent) -> list[tuple[str, str, float]]:
    """返回 [(action, building_id, score)]。"""
    w = sim.world
    t = w.t
    h = clock.hour(t)
    out: list[tuple[str, str, float]] = []
    here = agent.place
    pos = agent.pos
    rng = w.rng
    job = job_of(sim, agent)
    night = is_night_for(agent, t)
    weather = w.weather.get("kind", "sunny")
    bad_weather = weather in ("rain", "storm", "snow")
    broke = agent.money < 25 and agent.deposit < 25

    def travel_min(bid):
        if bid == here:
            return 0.0
        b = w.buildings[bid]
        return dist(pos, (b.x, b.z)) * 1.35 / WALK_SPEED

    demand_sys = sim.systems.get("city_demand")
    for atype, ad in ACTIONS.items():
        if atype in ("talk", "attend", "vote", "build", "play_kid", "chores", "pickup_child", "refuel"):
            continue
        if ad.stages and agent.stage not in ad.stages:
            continue
        if agent.stage == "child" and atype in ("work", "drink", "bank", "patrol", "interview", "volunteer", "film"):
            continue
        if ad.hours:
            lo, hi = ad.hours
            hh = h if h >= lo else h + 24
            if not (lo <= hh < hi):
                continue
        places: list[str] = []
        if ad.kinds == ("home",):
            if agent.home:
                places = [agent.home]
        elif ad.kinds == ("job",):
            if job and works_today(sim, agent) and in_shift(sim, agent):
                places = [job.building]
        elif ad.kinds == ("any_public",):
            ok = False
            if atype == "patrol" and job and w.buildings[job.building].kind == "police" and in_shift(sim, agent) and works_today(sim, agent):
                ok = True
            if atype == "interview" and job and w.buildings[job.building].kind == "news" and in_shift(sim, agent) and works_today(sim, agent):
                ok = True
            if atype == "film" and ("拍视频" in agent.interests) and not night:
                ok = True
            if ok:
                pool = [b.id for b in w.buildings.values() if b.kind in PUBLIC_ROAM_KINDS and b.is_open(t)]
                rng.shuffle(pool)
                places = pool[:3]
        else:
            bs = [b for b in w.buildings.values() if b.kind in ad.kinds and b.is_open(t)]
            util = sim.services["utilities"]
            bs = [b for b in bs if util.available(b.id, "power") or not b.indoor]
            bs.sort(key=lambda b: dist(pos, (b.x, b.z)))
            places = [b.id for b in bs[:3]]
            # 需求信号：想做但附近没有（或太远）→ 上报城市需求
            if demand_sys is not None and not night and (not bs or dist(pos, (bs[0].x, bs[0].z)) > 260):
                want = _need_value(agent, ad.rates, sum(ad.minutes) / 2)
                if want > 60:
                    demand_sys.report_unmet(agent, atype)
        for bid in places:
            b = w.buildings[bid]
            dur = sum(ad.minutes) / 2
            tm = travel_min(bid)
            if tm > 90:
                continue
            price = sim.economy.price(bid, ad.price) if ad.price else 0.0
            if price and price > agent.money + agent.deposit:
                continue
            if b.status != "open":
                continue
            if len(sim.occupants(bid)) >= b.capacity and bid != here:
                if demand_sys is not None:
                    demand_sys.report_unmet(agent, atype)
                continue
            val = _need_value(agent, ad.rates, dur)
            # 特殊规则
            if atype == "sleep":
                if not night:
                    val *= 0.03 if agent.needs["energy"] > 12 else 0.6
                else:
                    val = val * 1.5 + 260
            elif atype == "nap":
                if night or agent.needs["energy"] > 35:
                    val *= 0.1
            elif night and atype not in ("snack", "drink"):
                val *= 0.15
            if atype == "work":
                need_min = shift_minutes(job) - agent.work_min_today
                if need_min <= 5:
                    val = 0
                else:
                    val += 180 + 180 * agent.p("C")
                    if agent.needs["hunger"] < 15 or agent.needs["energy"] < 10:
                        val *= 0.3
            if atype in ("patrol", "interview"):
                val += 160 + 100 * agent.p("C")
            if atype == "film":
                val += 60 + 90 * agent.p("E") + (30 if agent.job is None else 0)
            if atype == "cook":
                if agent.pantry <= 0:
                    continue
                val *= 1.1 + agent.p("C") * 0.3
            if atype == "groceries":
                if agent.pantry >= 3:
                    continue
                val += (3 - agent.pantry) * 20
            if atype == "snack":
                val *= 0.6
            if atype == "shower" and agent.needs["hygiene"] > 70:
                val *= 0.3
            if atype == "see_doctor":
                if not agent.sick and agent.health > 70:
                    continue
                val += 120
            if atype == "volunteer":
                if not (job and job.volunteer) and agent.p("A") < 0.6:
                    val *= 0.3
                if job and job.volunteer and in_shift(sim, agent) and not clock.is_weekend(t):
                    val += 120
            if atype == "bank":
                if not (agent.money > 1200 or (agent.money < 80 and agent.deposit > 100)):
                    continue
                val += 40
            if atype in ("study", "read"):
                val *= 0.6 + agent.p("O")
                if agent.occupation == "学生" or "knowledge" in agent.ambition:
                    val *= 1.3
            if atype in ("drink", "hangout", "movie", "coffee"):
                val *= 0.6 + agent.p("E") * 0.8
            if atype in ("walk_park", "jog", "hangout", "wander") and bad_weather:
                val *= 0.2
            if atype == "shopping":
                val *= 0.5 + agent.p("O") * 0.5 + (0.3 if agent.money > 2000 else -0.2)
            # 花费敏感度
            if price:
                frugal = 1.0 + max(0.0, (300 - agent.money) / 150)
                val -= price * 0.35 * frugal
                if broke:
                    continue
            # 计划加成
            val *= 1.0 + plan_bonus(agent, atype, bid, h, sim) * 0.6     # v82：传入 sim 以应用店铺客流倍率
            # 承诺
            for c in agent.commitments:
                if abs(c["t"] - t) < 90 and c.get("place") == bid:
                    val += 400
            # 熟人效应：有好朋友在就更想去
            if ad.social_spot:
                friends = sum(1 for o in sim.occupants(bid) if agent.r(o.id).affinity > 30)
                val *= 1 + 0.15 * min(3, friends) * (agent.needs["social"] < 60)
            # 距离/时间成本
            score = val / (dur + tm * 1.4 + 10) * 60
            if bid == here:
                score *= 1.15
            if score > 0.2:
                out.append((atype, bid, score))
    return out


def decide(sim, agent) -> None:
    """为空闲的居民选择下一件事。"""
    w = sim.world
    if agent.is_player or not agent.alive:
        return
    # 1) 到期的承诺
    for c in list(agent.commitments):
        if c["t"] - 45 <= w.t <= c["t"] + 60 and c.get("place") in w.buildings:
            if w.buildings[c["place"]].is_open(w.t) or c.get("activity") in ("walk_park", "hangout", "attend"):
                act = c.get("activity") or "coffee"
                if act not in ACTIONS:
                    act = "coffee"
                agent.commitments.remove(c)
                agent.thought = f"约了{w.name_of(c.get('with'))}，{c.get('what', '')}，得去{w.buildings[c['place']].name}。"
                start(sim, agent, act, c["place"], extra={"commit_with": c.get("with"), "event_id": c.get("event_id")})
                return
        elif w.t > c["t"] + 60:
            agent.commitments.remove(c)
            other = w.agents.get(c.get("with"))
            if other:
                agent.memory.add(w.t, f"我错过了和{other.name}的约定（{c.get('what', '')}）。", 5, "event", [other.id])
                agent.r(other.id).trust = clamp(agent.r(other.id).trust - 2, 0, 100)
    # 2) 活动/事件召集（节日、集会、选举）
    ev = sim.society.pending_gathering(agent)
    if ev:
        start(sim, agent, "attend", ev["place"], extra={"event_id": ev["id"], "label": ev["label"]})
        return
    if sim.governance.wants_to_vote(agent):
        start(sim, agent, "vote", "cityhall")
        return
    # 3) 孩子：工作日白天去幼儿园 / 学校
    if agent.stage == "child" and 2 <= agent.age <= 17 and not clock.is_weekend(w.t) and 7.5 <= clock.hour(w.t) < 15:
        kind = "kindergarten" if agent.age < 7 else "school"
        b = next((x for x in w.buildings.values() if x.kind == kind and x.is_open(w.t)), None)
        if b is not None and agent.ext.get("school_day") != w.day():
            agent.ext["school_day"] = w.day()
            start(sim, agent, "kindergarten_day" if kind == "kindergarten" else "study", b.id)
            return
        if b is None and kind == "kindergarten":
            ds = sim.systems.get("city_demand")
            if ds:
                ds.report_unmet(agent, "kindergarten_day")
    # v82：心智循环的决定优先（承诺之后、效用之前；1.5 小时内有效，§8.1）
    mn = agent.ext.pop("mind_next", None)
    if mn and w.t - mn.get("t", 0) < 90 and mn.get("activity") in ACTIONS:
        bid = mn.get("place") or _pick_place(sim, agent, mn["activity"])
        if bid:
            start(sim, agent, mn["activity"], bid,
                  extra={"mind": True, "with": mn.get("with"), "say": mn.get("say", "")})
            return
    # 4) 效用
    cands = candidates(sim, agent)
    if not cands:
        # 回家或闲逛
        target = agent.home or "plaza"
        start(sim, agent, "relax_home" if agent.home else "wander", target)
        return
    cands.sort(key=lambda c: c[2], reverse=True)
    top = cands[:4]
    temp = 0.35
    mx = top[0][2]
    weights = [math.exp((c[2] - mx) / max(0.1, mx * temp)) for c in top]
    atype, bid, _ = weighted_choice(w.rng, top, weights)
    start(sim, agent, atype, bid)


def start(sim, agent, atype: str, bid: str, extra: dict | None = None) -> None:
    w = sim.world
    ad = ACTIONS[atype]
    extra = dict(extra or {})
    mins = w.rng.uniform(*ad.minutes)
    label = extra.pop("label", None) or ad.label
    b = w.buildings.get(bid)
    if atype == "sleep":
        # 睡到起床时间
        wake = clock.next_time_of_day(w.t, waketime(agent))
        mins = clamp(wake - w.t, 30, 11 * 60)
    elif atype == "work":
        job = job_of(sim, agent)
        if job:
            left = shift_minutes(job) - agent.work_min_today
            o, c = job.hours
            end_h = c if c > o else c + 24
            h = clock.hour(w.t)
            if h < o:
                h += 24 if c < o else 0
            until_end = max(15.0, (end_h - h) * 60)
            mins = clamp(min(left, until_end, w.rng.uniform(150, 260)), 15, 300)
            label = f"{job.title}·工作中"
    elif atype == "attend":
        mins = clamp(extra.get("minutes", mins), 30, 240)
    if b and atype not in ("sleep", "work", "attend"):
        pass
    pending = {"type": atype, "label": label, "building": bid, "minutes": mins, "anim": ad.anim, **extra}
    if agent.place == bid and not agent.path:
        begin(sim, agent, pending)
    else:
        tm = travel(sim, agent, bid)
        target = w.buildings[bid].name
        agent.action = {"type": "travel", "label": f"前往{target}", "next": pending, "anim": "walk",
                        "until": w.t + tm + 1}
        agent.touch()


def begin(sim, agent, pending: dict) -> None:
    w = sim.world
    atype = pending["type"]
    ad = ACTIONS[atype]
    bid = pending["building"]
    b = w.buildings.get(bid)
    if b is None or (not b.is_open(w.t) and atype not in ("attend", "patrol", "interview", "film") and ad.kinds != ("home",)):
        agent.memory.add(w.t, f"到了{b.name if b else '目的地'}，结果没开门。", 2, "observation", place=bid)
        nudge_emotion(agent, -0.05)
        agent.action = None
        return
    if ad.price:
        price = sim.economy.price(bid, ad.price)
        if not sim.economy.purchase(agent, bid, price, ad.label):
            agent.memory.add(w.t, f"想在{b.name}{ad.label}，可钱不够了。", 4, "observation", place=bid)
            nudge_emotion(agent, -0.1)
            agent.action = None
            return
    if atype == "groceries":
        agent.pantry = min(6, agent.pantry + 4)
    elif atype == "cook":
        agent.pantry = max(0, agent.pantry - 1)
    elif atype == "bank":
        sim.economy.bank_visit(agent)
    elif atype == "see_doctor":
        sim.population.treat(agent, bid)
    elif atype == "vote":
        sim.governance.cast_vote(agent)
    agent.action = {k: v for k, v in pending.items() if k != "minutes"}
    agent.action["until"] = w.t + pending["minutes"]
    agent.action["start"] = w.t
    # 可见场所的站位
    if b and (not b.indoor or b.kind in ("cafe", "restaurant", "bar", "community")) and not agent.path:
        pass
    # v82：心智“约人”落地（§8.1）——到达时若约了人：同建筑→发起现有居民对话；否则发“手机消息”。
    #      已核：player_sys.message 只投递到玩家收件箱，对象为玩家时用它，居民则写入其记忆代表这条消息（不新增通道）。
    with_id = pending.get("with")
    if with_id:
        other = w.agents.get(str(with_id))
        if other is not None and other.alive and other is not agent:
            if agent.place == other.place:
                try:
                    sim.dialogue.try_start(agent)
                except Exception:
                    log.exception("心智约人 try_start 失败")
            else:
                line = f"我在{b.name if b else '镇上'}，过来坐坐？"
                ps = getattr(sim, "player_sys", None)
                if other.is_player and ps is not None and hasattr(ps, "message"):
                    ps.message(agent, other, line)
                else:
                    other.memory.add(w.t, f"{agent.name}发来消息：「{line}」", 3, "dialogue", [agent.id])
    agent.touch()


def finish(sim, agent) -> None:
    w = sim.world
    act = agent.action or {}
    atype = act.get("type")
    agent.action = None
    if atype not in ACTIONS:
        return
    ad = ACTIONS[atype]
    minutes = w.t - act.get("start", w.t)
    # 技能成长
    sk = ad.skill
    if sk == "job":
        job = job_of(sim, agent)
        sk = job.skill if job else None
    if sk:
        cur = agent.skills.get(sk, 0.1)
        agent.skills[sk] = round(clamp(cur + (1 - cur) * 0.0022 * minutes / 60, 0, 1), 4)
    if atype in ("work", "patrol", "interview", "volunteer"):
        agent.work_min_today += minutes
    b = w.buildings.get(act.get("building"))
    place = b.name if b else ""
    # v9：完成行动 → 情绪加成
    life = getattr(sim, "life", None)
    if life is not None:
        key = life.cfg.get("triggers", {}).get("action", {}).get(atype)
        if key and minutes >= 5:
            life.add(agent, key)
    # 记忆（低频、低重要度）
    if atype in ("movie", "shopping", "drink", "workout", "walk_park", "jog", "read", "film", "volunteer", "attend", "see_doctor"):
        agent.memory.add(w.t, f"在{place}{act.get('label', ad.label)}。", 2 if atype != "attend" else 5, "observation", place=act.get("building"))
        nudge_emotion(agent, 0.05 if atype != "see_doctor" else 0.02)
    # 社交媒体
    sim.media.maybe_post_after(agent, atype, place)
    if atype == "patrol":
        sim.society.patrol(agent, act.get("building"))
    if atype == "interview":
        sim.media.interview(agent, act.get("building"))


# ---------------------------------------------------------------- 每步 ----
NEED_STEP = 5.0     # 需求每 5 游戏分钟批量更新一次（F9：数值等价，开销降为 1/5）


def step_agent(sim, agent, dt: float) -> None:
    w = sim.world
    if not agent.alive:
        return
    if agent.is_player:
        # 主人公：需求照常（衰减放缓），移动由客户端上报；执行中的行动到时结算
        acc = agent.ext.setdefault("_need_acc", 0.0) + dt
        if acc >= NEED_STEP:
            update_needs(sim, agent, acc * 0.8)
            acc = 0.0
        agent.ext["_need_acc"] = acc
        act = agent.action
        if act and act.get("type") not in ("move", "travel") and w.t >= act.get("until", 0):
            finish(sim, agent)
        if agent.bubble and agent.bubble.get("until", 0) < w.t:
            agent.bubble = None
            agent.touch()
        return
    acc = agent.ext.get("_need_acc", 0.0) + dt
    if acc >= NEED_STEP:
        update_needs(sim, agent, acc)
        acc = 0.0
    agent.ext["_need_acc"] = acc
    if agent.bubble and agent.bubble.get("until", 0) < w.t:
        agent.bubble = None
        agent.touch()
    if agent.convo:
        return
    if agent.path:
        arrived = update_motion(sim, agent)
        if arrived:
            act = agent.action or {}
            if act.get("type") == "travel" and act.get("next"):
                begin(sim, agent, act["next"])
            else:
                agent.action = None
            sim.dialogue.on_arrive(agent)
        return
    act = agent.action
    if act:
        # 紧急中断：饿坏/困极了/生病
        urgent = (agent.needs["hunger"] < 6 and act.get("type") not in ("eat_out", "cook", "snack", "coffee", "sleep")) or \
                 (agent.needs["energy"] < 4 and act.get("type") not in ("sleep", "nap"))
        if w.t >= act.get("until", 0) or urgent:
            finish(sim, agent)
            decide(sim, agent)
        return
    # 空闲时的决策节流：失败后隔几分钟再试，避免每分钟全量枚举
    if w.t < agent.ext.get("_next_decide", 0):
        return
    decide(sim, agent)
    if agent.action is None and not agent.path:
        agent.ext["_next_decide"] = w.t + 5


def new_day(sim, agent) -> None:
    """每日 00:00 调用。"""
    agent.work_min_today = 0.0


def wake_up_plan(sim, agent) -> None:
    """起床后生成当天计划（模板，LLM 异步增强见 sim.plan_with_llm）。"""
    w = sim.world
    if agent.plan_day == w.day():
        return
    agent.plan = template_plan(sim, agent)
    agent.plan_day = w.day()
    agent.thought = sim.mock.plan_thought(agent)
    agent.memory.add(w.t, "今天的安排：" + "，".join(f"{p['start']:.0f}点{p['label']}" for p in agent.plan[:6]), 2, "plan")
    sim.request_llm_plan(agent)


def apply_llm_plan(sim, agent, data: dict) -> bool:
    """校验并应用 LLM 计划：只接受白名单行动与已存在的建筑。"""
    w = sim.world
    items = data.get("plan")
    if not isinstance(items, list) or not items:
        return False
    plan = []
    for it in items[:14]:
        if not isinstance(it, dict):
            continue
        try:
            s = float(it.get("start"))
            e = float(it.get("end"))
        except (TypeError, ValueError):
            continue
        act = resolve_plan_activity(str(it.get("activity", "")))
        if act is None or not (0 <= s < 30) or e <= s:
            continue
        place = it.get("place")
        if place not in w.buildings:
            place = None
        plan.append({"start": round(s, 2), "end": round(min(e, s + 10), 2), "activity": act,
                     "label": ACTIONS[act].label, "place": place, "note": str(it.get("note", ""))[:30]})
    if len(plan) < 3:
        return False
    plan.sort(key=lambda p: p["start"])
    agent.plan = plan
    th = data.get("thought")
    if isinstance(th, str) and th:
        agent.thought = th[:80]
    agent.touch()
    return True


def all_needs(agent) -> dict:
    return {k: agent.needs[k] for k in NEEDS}


def _pick_place(sim, agent, atype: str) -> str | None:
    """v82：心智决定没给具体地点时，从效用候选里挑同 action 的最高分建筑（§8.1）；找不到返回 None。"""
    best, top = None, None
    for c_atype, c_bid, c_score in candidates(sim, agent):
        if c_atype == atype and (top is None or c_score > top):
            best, top = c_bid, c_score
    return best
