"""社会：集会/活动、节日、组织社团、治安、文化流行。"""
from __future__ import annotations

import logging

from ..engine import clock
from ..engine.util import clamp
from ..engine.world import Organization

log = logging.getLogger("town.society")

FESTIVALS = [
    # (季节, 当季第几天(0 起), 名称, 地点, 开始小时, 时长分钟)
    (0, 6, "春日花市", "park", 10.0, 300),
    (1, 13, "夏夜音乐节", "plaza", 18.5, 240),
    (2, 20, "丰收美食节", "plaza", 11.0, 300),
    (3, 26, "冬至灯会", "plaza", 17.5, 240),
]

ORG_TEMPLATES = [
    # (兴趣关键词, 组织名, 宗旨, 场所, 类型)
    (("下棋", "书法", "京剧", "历史"), "星湾棋社", "以棋会友，传承传统", "community", "club"),
    (("读书", "科幻小说", "推理小说", "小说"), "周末读书会", "每周共读一本书", "library", "club"),
    (("健身", "跑步", "散打", "瑜伽", "晨跑"), "星湾跑团", "一起跑步，一起健康", "park", "club"),
    (("编程", "独立游戏"), "小镇极客社", "用技术改变小镇", "incubator", "club"),
    (("咖啡", "烘焙", "美食", "探店"), "星湾吃货联盟", "吃遍小镇每一家店", "cafe", "club"),
    (("画画", "摄影", "音乐", "拍视频"), "小镇文艺青年会", "让小镇更有艺术气息", "community", "club"),
    (("园艺", "猫", "钓鱼"), "邻里互助会", "邻里之间互帮互助", "community", "association"),
]

TREND_POOL = ["绝绝子", "打工人", "内卷", "躺平", "星湾之光", "搞钱", "氛围感", "松弛感", "citywalk", "精神状态良好"]


class Society:
    def __init__(self, sim):
        self.sim = sim
        self.world = sim.world

    def setup(self) -> None:
        w = self.world
        if not w.festivals:
            for s, d, name, place, h, mins in FESTIVALS:
                w.festivals.append({"season": s, "day": d, "name": name, "place": place, "hour": h, "minutes": mins, "custom": False})
        w.meta.setdefault("gatherings", [])

    # ------------------------------------------------------------ 集会 ----
    def schedule_gathering(self, kind: str, label: str, place: str, t: float, minutes: float,
                           hosts=(), text: str = "", invite_all: bool = True, members: list | None = None) -> dict:
        w = self.world
        g = {"id": w.ids.next("g"), "kind": kind, "label": label, "place": place, "t": t, "minutes": minutes,
             "hosts": list(hosts), "text": text or label, "invite_all": invite_all, "members": members or [],
             "attendees": [], "announced": False, "done": False}
        w.meta["gatherings"].append(g)
        w.meta["gatherings"] = [x for x in w.meta["gatherings"] if not x["done"] or w.t - x["t"] < 1440][-40:]
        w.bus.emit("gathering_scheduled", f"{clock.full_str(t)} 在{w.buildings[place].name if place in w.buildings else place}举行：{label}",
                   list(hosts), 4 if kind not in ("festival", "rally", "wedding") else 6, place)
        return g

    def pending_gathering(self, agent) -> dict | None:
        w = self.world
        for g in w.meta.get("gatherings", []):
            if g["done"] or agent.id in g["attendees"]:
                continue
            if not (g["t"] - 30 <= w.t <= g["t"] + g["minutes"] * 0.6):
                continue
            if not g["invite_all"] and agent.id not in g["members"] and agent.id not in g["hosts"]:
                continue
            if agent.stage == "child" and g["kind"] not in ("festival", "wedding"):
                continue
            # 参加意愿
            host_aff = max((agent.r(h).affinity for h in g["hosts"] if h != agent.id), default=0)
            p = {"festival": 0.75, "wedding": 0.3 + host_aff / 100, "rally": 0.35, "meeting": 0.2,
                 "org": 0.7, "event": 0.5}.get(g["kind"], 0.4)
            p += agent.p("E") * 0.2 + (1.0 if agent.id in g["hosts"] else 0)
            if agent.id in g["members"]:
                p += 0.4
            if g["kind"] in ("rally", "meeting") and "politics" in agent.ambition:
                p += 0.3
            from ..agents.brain import in_shift, works_today
            if works_today(self.sim, agent) and in_shift(self.sim, agent) and agent.id not in g["hosts"]:
                p *= 0.15
            if (agent.action or {}).get("type") == "sleep":
                continue
            # 每人每个活动只判定一次
            decided = g.setdefault("decided", {})
            if agent.id in decided:
                if decided[agent.id]:
                    g["attendees"].append(agent.id)
                    return {"id": g["id"], "place": g["place"], "label": g["label"], "minutes": g["minutes"]}
                continue
            yes = w.rng.random() < clamp(p, 0, 0.98)
            decided[agent.id] = yes
            if yes:
                g["attendees"].append(agent.id)
                return {"id": g["id"], "place": g["place"], "label": g["label"], "minutes": g["minutes"]}
        return None

    def hourly(self) -> None:
        w = self.world
        for g in w.meta.get("gatherings", []):
            if g["done"]:
                continue
            if not g["announced"] and w.t >= g["t"]:
                g["announced"] = True
                w.bus.emit("gathering", f"{g['text']}开始了", g["hosts"], 6 if g["kind"] in ("festival", "wedding", "rally") else 4, g["place"])
            if w.t >= g["t"] + g["minutes"]:
                g["done"] = True
                self._finish_gathering(g)
        # 节日
        day_in_season = clock.day_index(w.t) % clock.DAYS_PER_SEASON
        s = clock.season(w.t)
        for f in w.festivals:
            if f["season"] == s and f["day"] == day_in_season:
                key = f"fest_{w.day()}_{f['name']}"
                if key not in w.meta and clock.hour(w.t) >= 7:
                    w.meta[key] = True
                    self.schedule_gathering("festival", f["name"], f["place"], clock.at(w.day(), f["hour"]), f["minutes"],
                                            text=f"{f['name']}在{w.buildings[f['place']].name}举行")
        # 组织例会
        wd = clock.weekday(w.t)
        h = clock.hour(w.t)
        for o in w.orgs.values():
            if not o.active or o.meeting_weekday != wd:
                continue
            key = f"org_{o.id}_{w.day()}"
            if key not in w.meta and h >= o.meeting_hour - 3:
                w.meta[key] = True
                self.schedule_gathering("org", f"{o.name}活动", o.place, clock.at(w.day(), o.meeting_hour), 90,
                                        hosts=[o.founder] if o.founder in w.agents else [], invite_all=False, members=list(o.members),
                                        text=f"{o.name}在{w.buildings[o.place].name}举行例行活动")
        # 清理 meta 中的旧 key
        if len(w.meta) > 400:
            for k in [k for k in w.meta if k.startswith(("fest_", "org_"))][:200]:
                w.meta.pop(k, None)

    def _finish_gathering(self, g) -> None:
        w = self.world
        att = [w.agents[a] for a in g["attendees"] if a in w.agents]
        # 参与者互相熟悉
        for i, a in enumerate(att):
            for b in att[i + 1:]:
                for x, y in ((a, b), (b, a)):
                    rl = x.r(y.id)
                    rl.familiarity = clamp(rl.familiarity + 2.5, 0, 100)
                    rl.affinity = clamp(rl.affinity + 1.0, -100, 100)
            a.memory.add(w.t, f"参加了{g['label']}，现场有{len(att)}个人。", 5 if g["kind"] in ("festival", "wedding") else 4,
                         "event", [x.id for x in att if x.id != a.id][:5], g["place"])
        if g["kind"] == "festival":
            w.bus.emit("festival", f"{g['label']}圆满结束，{len(att)}位居民参加", g["hosts"], 6, g["place"], title=g["label"])
            for a in att:
                a.adjust_need("fun", 30)
                a.adjust_need("social", 25)
        elif g["kind"] == "rally":
            for c in g["hosts"]:
                ca = w.agents.get(c)
                if not ca:
                    continue
                ca.reputation = clamp(ca.reputation + len(att) * 0.3, 0, 100)
                for a in att:
                    if a.id != c:
                        a.r(c).familiarity = clamp(a.r(c).familiarity + 3, 0, 100)
                        a.r(c).affinity = clamp(a.r(c).affinity + (ca.skills.get("speech", 0.3) - 0.35) * 8, -100, 100)
        elif g["kind"] == "org":
            o = next((o for o in w.orgs.values() if o.name + "活动" == g["label"]), None)
            if o:
                o.reputation = clamp(o.reputation + len(att) * 0.5 - 1, 0, 100)
                if len(att) <= 1:
                    o.meta_misses = getattr(o, "meta_misses", 0) + 1

    # ------------------------------------------------------------ 组织 ----
    def daily(self) -> None:
        w = self.world
        rng = w.rng
        # 创立组织：有共同兴趣的人群 + 外向发起人
        if len([o for o in w.orgs.values() if o.active]) < 2 + len(w.living()) // 6:
            for kw, name, purpose, place, kind in ORG_TEMPLATES:
                if any(o.name == name and o.active for o in w.orgs.values()):
                    continue
                fans = [a for a in w.adults() if any(any(k in i for k in kw) for i in a.interests)]
                if len(fans) < 2:
                    continue
                founder = max(fans, key=lambda a: a.p("E") + a.p("O") * 0.5 + rng.random() * 0.3)
                if rng.random() < 0.08 + founder.p("E") * 0.08:
                    self.found_org(founder, name, purpose, place, kind, fans)
                    break
        # 招新 / 退出 / 解散
        for o in w.orgs.values():
            if not o.active:
                continue
            o.members = [m for m in o.members if m in w.agents]
            if len(o.members) < 2 and w.day() - o.founded_day > 7:
                o.active = False
                w.bus.emit("org_dissolved", f"{o.name}因成员太少解散了", [o.founder], 5)
                for m in o.members:
                    if o.id in w.agents[m].orgs:
                        w.agents[m].orgs.remove(o.id)
                continue
            for a in w.adults():
                if a.id in o.members:
                    continue
                friends_in = sum(1 for m in o.members if a.r(m).affinity > 25)
                if friends_in and rng.random() < 0.02 * friends_in + 0.01:
                    o.members.append(a.id)
                    a.orgs.append(o.id)
                    a.memory.add(w.t, f"我加入了{o.name}。", 5, "event", o.members[:3])
                    w.bus.emit("org_join", f"{a.name}加入了{o.name}", [a.id], 3)
        # 流行语：外向网红发明、传播
        self._trends()

    def found_org(self, founder, name, purpose, place, kind, fans=()) -> Organization:
        w = self.world
        oid = w.ids.next("o")
        o = Organization(id=oid, name=name, kind=kind, founder=founder.id, purpose=purpose, members=[founder.id],
                         founded_day=w.day(), meeting_weekday=w.rng.choice([2, 4, 5, 6]),
                         meeting_hour=w.rng.choice([15.0, 16.0, 19.0]), place=place if place in w.buildings else "community")
        w.orgs[oid] = o
        founder.orgs.append(oid)
        for f in fans:
            if f.id != founder.id and founder.r(f.id).affinity > 5 and w.rng.random() < 0.6:
                o.members.append(f.id)
                f.orgs.append(oid)
                f.memory.add(w.t, f"{founder.name}邀请我加入了{name}。", 5, "event", [founder.id])
        founder.memory.add(w.t, f"我发起成立了{name}：{purpose}。", 8, "event", o.members[1:4])
        w.bus.emit("org", f"{founder.name}发起成立「{name}」（{purpose}），首批成员 {len(o.members)} 人",
                   o.members[:4], 7, o.place, title=name)
        w.history.append({"t": w.t, "day": w.day(), "text": f"{name}成立"})
        return o

    def _trends(self) -> None:
        w = self.world
        rng = w.rng
        for k, tr in list(w.trends.items()):
            tr["heat"] *= 0.85
            if tr["heat"] < 0.5:
                w.trends.pop(k)
        influencers = [a for a in w.living() if a.followers > 600]
        if influencers and rng.random() < 0.2:
            a = rng.choice(influencers)
            word = rng.choice([x for x in TREND_POOL if x not in w.trends] or TREND_POOL)
            w.trends[word] = {"word": word, "origin": a.id, "heat": 3.0 + a.followers / 500, "day": w.day()}
            w.bus.emit("trend", f"「{word}」在镇圈流行起来，最早由{a.name}带火", [a.id], 4)
            if word not in a.catchphrases:
                a.catchphrases = (a.catchphrases + [word + "！"])[-4:]
        # 流行语被年轻人学去当口头禅
        for word, tr in w.trends.items():
            for a in w.living():
                if a.age < 35 and rng.random() < 0.02 * tr["heat"] and not any(word in c for c in a.catchphrases):
                    a.catchphrases = (a.catchphrases + [word + "。"])[-4:]

    # ------------------------------------------------------------ 治安 ----
    def patrol(self, officer, bid) -> None:
        w = self.world
        w.counters["patrols"] = w.counters.get("patrols", 0) + 1
        for o in w.occupants(bid) if bid else []:
            if o.id != officer.id:
                o.needs["safety"] = clamp(o.needs["safety"] + 8, 0, 100)
                o.r(officer.id).familiarity = clamp(o.r(officer.id).familiarity + 1, 0, 100)

    def crime_check(self) -> None:
        """每小时：贫困与不满可能导致轻微犯罪（偷窃），警察巡逻降低概率、提高破案率。"""
        w = self.world
        rng = w.rng
        h = clock.hour(w.t)
        cops = [w.agents[j.holder] for j in w.jobs.values() if w.buildings.get(j.building) and w.buildings[j.building].kind == "police"
                and j.holder in w.agents]
        on_duty = [c for c in cops if (c.action or {}).get("type") in ("patrol", "work")]
        for a in w.adults():
            if a.is_player or a.convo:
                continue
            desperate = a.money + a.deposit < 30 and a.needs["hunger"] < 25
            p = 0.0
            if desperate:
                p = 0.02 * (1 - a.p("C")) * (1 - a.p("A") * 0.6)
            if p <= 0 or rng.random() > p:
                continue
            # 偷超市/便利店
            targets = [b for b in ("supermarket", "convenience") if b in w.businesses and w.businesses[b].status == "open"]
            if not targets:
                continue
            tgt = rng.choice(targets)
            amt = round(rng.uniform(20, 80), 0)
            if not self.sim.economy.transfer(f"biz:{tgt}", f"agent:{a.id}", amt, "偷窃"):
                continue
            a.needs["hunger"] = clamp(a.needs["hunger"] + 40, 0, 100)
            w.counters["crime"] = w.counters.get("crime", 0) + 1
            w.counters["crime_recent"] = w.counters.get("crime_recent", 0) + 1
            caught = rng.random() < 0.3 + 0.25 * len(on_duty) + (0.1 if 8 <= h <= 20 else 0)
            bname = w.buildings[tgt].name
            if caught:
                self.sim.economy.transfer(f"agent:{a.id}", f"biz:{tgt}", min(amt, a.money), "退赃")
                a.reputation = clamp(a.reputation - 15, 0, 100)
                cop = on_duty[0] if on_duty else (cops[0] if cops else None)
                a.memory.add(w.t, f"我在{bname}偷东西被抓了，太丢人了。", 9, "event", [cop.id] if cop else [], tgt)
                if cop:
                    cop.memory.add(w.t, f"抓到{a.name}在{bname}偷窃。", 7, "event", [a.id], tgt)
                    cop.reputation = clamp(cop.reputation + 2, 0, 100)
                    a.r(cop.id).affinity = clamp(a.r(cop.id).affinity - 10, -100, 100)
                w.bus.emit("crime", f"{a.name}在{bname}偷窃被{cop.name if cop else '店员'}当场抓获", [a.id] + ([cop.id] if cop else []), 7, tgt,
                           title=f"{bname}发生盗窃案，嫌疑人已被抓获")
                self.sim.media.create_info(f"{a.name}在{bname}偷东西被抓了", cop.id if cop else None, [a.id], -0.7, True,
                                           seed_holders=[cop.id] if cop else [])
            else:
                a.memory.add(w.t, f"我实在太饿了，在{bname}拿了东西没付钱……", 7, "event", place=tgt)
                w.bus.emit("crime", f"{bname}发生一起盗窃，嫌疑人在逃", [], 6, tgt, title=f"{bname}失窃，警方正在调查")
                self.sim.media.create_info(f"{bname}被偷了，还没抓到人", None, [], -0.5, True)
            from ..agents.brain import nudge_emotion
            nudge_emotion(a, -0.3, 0.4)

    def daily_reset(self) -> None:
        w = self.world
        w.counters["crime_recent"] = max(0, w.counters.get("crime_recent", 0) - 1)
