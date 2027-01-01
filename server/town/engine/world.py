"""世界状态：地图、道路导航、建筑、商业实体、居民、组织、政府与全局随机数。

世界是唯一真相；所有状态都能 to_dict / from_dict 往返序列化。
"""
from __future__ import annotations

import heapq
import logging
import math
import random
from dataclasses import asdict, dataclass, field
from pathlib import Path

import yaml

from . import clock
from .events import EventBus
from .util import IdGen

log = logging.getLogger("town.world")

SIDEWALK = 1.6          # 人行道距路缘
WALK_SPEED = 5.0        # 米 / 游戏分钟（风格化压缩：保证在 1× 速度下步行观感自然）
TERRACE_KINDS = {"cafe", "restaurant", "bar", "community"}
OUTDOOR_KINDS = {"plaza", "park"}
HOME_KINDS = {"apartment", "house"}

FACING_VEC = {"N": (0.0, -1.0), "S": (0.0, 1.0), "E": (1.0, 0.0), "W": (-1.0, 0.0)}


# ---------------------------------------------------------------- 建筑 ----
@dataclass
class Building:
    id: str
    name: str
    kind: str
    x: float
    z: float
    w: float
    d: float
    h: float
    facing: str = "S"
    indoor: bool = True
    capacity: int = 10
    hours: list | None = None
    owner: str | None = None      # 居民 id / "gov" / "ext"
    rent: float = 0.0
    zone: str | None = None
    status: str = "open"          # open / construction / closed
    built_day: int = 0
    ready_at: float = 0.0
    plot: str | None = None
    style: int = 0
    district: str | None = None
    ext: dict = field(default_factory=dict)

    @property
    def door(self) -> tuple[float, float]:
        fx, fz = FACING_VEC[self.facing]
        return (self.x + fx * self.w / 2, self.z + fz * self.d / 2)

    def is_open(self, t: float) -> bool:
        if self.status != "open":
            return False
        if not self.hours:
            return True
        h = clock.hour(t)
        o, c = self.hours
        if c == 24:
            c = 24.0001
        if o <= c:
            return o <= h < c
        return h >= o or h < c

    def to_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def from_dict(cls, d: dict) -> "Building":
        known = {k: v for k, v in d.items() if k in cls.__dataclass_fields__}
        return cls(**known)


# ---------------------------------------------------------------- 商业 ----
@dataclass
class Job:
    id: str
    building: str
    title: str
    wage: float
    hours: list
    skill: str | None = None
    public: bool = False
    elected: bool = False
    volunteer: bool = False
    holder: str | None = None

    def to_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def from_dict(cls, d: dict) -> "Job":
        return cls(**{k: v for k, v in d.items() if k in cls.__dataclass_fields__})


@dataclass
class Business:
    id: str                       # 与建筑 id 相同
    name: str
    owner: str = "ext"
    cash: float = 0.0
    prices: dict = field(default_factory=dict)
    base_prices: dict = field(default_factory=dict)
    cost_ratio: float = 0.4
    export_per_worker: float = 0.0
    ad_revenue: float = 0.0
    gov_subsidy: float = 0.0
    sales_today: float = 0.0
    sales_week: float = 0.0
    customers_today: int = 0
    revenue_hist: list = field(default_factory=list)
    loss_days: int = 0
    founded_day: int = 0
    status: str = "open"          # open / bankrupt

    def to_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def from_dict(cls, d: dict) -> "Business":
        return cls(**{k: v for k, v in d.items() if k in cls.__dataclass_fields__})


@dataclass
class Organization:
    id: str
    name: str
    kind: str                     # club / company / party / association
    founder: str
    purpose: str
    members: list = field(default_factory=list)
    cash: float = 0.0
    founded_day: int = 0
    meeting_weekday: int = 5
    meeting_hour: float = 15.0
    place: str = "community"
    reputation: float = 50.0
    active: bool = True

    def to_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def from_dict(cls, d: dict) -> "Organization":
        return cls(**{k: v for k, v in d.items() if k in cls.__dataclass_fields__})


# ---------------------------------------------------------------- 导航 ----
class RoadNav:
    """人行道网络上的最短路。

    每条道路两侧各有一条人行道；每个路口四角是节点，同侧相邻角点相连，
    同一路口内的四角之间有斑马线相连。建筑门口投影到面前那条路的人行道上。
    """

    def __init__(self, roads: dict):
        self.v = sorted(roads.get("vertical", []), key=lambda r: r["x"])
        self.h = sorted(roads.get("horizontal", []), key=lambda r: r["z"])
        self.nodes: list[tuple[float, float]] = []
        self.adj: dict[int, list[tuple[int, float]]] = {}
        self.corner: dict[tuple[int, int, int, int], int] = {}
        self.obstacles: list = []            # v82：客户端独有建筑矩形 [x0, z0, x1, z1]，寻路需绕开
        self._build()
        self._cache: dict[tuple, list] = {}

    def _off_v(self, i):
        return self.v[i]["width"] / 2 + SIDEWALK

    def _off_h(self, j):
        return self.h[j]["width"] / 2 + SIDEWALK

    def _add_node(self, p) -> int:
        self.nodes.append((float(p[0]), float(p[1])))
        idx = len(self.nodes) - 1
        self.adj[idx] = []
        return idx

    def _link(self, a, b):
        pa, pb = self.nodes[a], self.nodes[b]
        if self._edge_blocked(pa, pb):   # v82：路段横穿障碍建筑则不连边（不可走）
            return
        d = math.hypot(pa[0] - pb[0], pa[1] - pb[1])
        self.adj[a].append((b, d))
        self.adj[b].append((a, d))

    # v82：判断一条人行道路段是否横穿障碍物矩形；沿段采样 3 点，任一落入即视为不可走
    def _edge_blocked(self, pa, pb) -> bool:
        if not self.obstacles:
            return False
        for t in (0.25, 0.5, 0.75):
            x = pa[0] + (pb[0] - pa[0]) * t
            z = pa[1] + (pb[1] - pa[1]) * t
            for r in self.obstacles:
                if r[0] <= x <= r[2] and r[1] <= z <= r[3]:
                    return True
        return False

    def _build(self):
        self.nodes = []            # v82：invalidate 会按障碍表重建边，先清空节点/邻接/角点
        self.adj = {}
        self.corner = {}
        for i, rv in enumerate(self.v):
            for j, rh in enumerate(self.h):
                ox, oz = self._off_v(i), self._off_h(j)
                ids = {}
                for sx in (-1, 1):
                    for sz in (-1, 1):
                        n = self._add_node((rv["x"] + sx * ox, rh["z"] + sz * oz))
                        ids[(sx, sz)] = n
                        self.corner[(i, j, sx, sz)] = n
                # 路口斑马线
                self._link(ids[(-1, -1)], ids[(1, -1)])
                self._link(ids[(-1, 1)], ids[(1, 1)])
                self._link(ids[(-1, -1)], ids[(-1, 1)])
                self._link(ids[(1, -1)], ids[(1, 1)])
        # 沿人行道
        for i in range(len(self.v)):
            for j in range(len(self.h) - 1):
                for sx in (-1, 1):
                    self._link(self.corner[(i, j, sx, 1)], self.corner[(i, j + 1, sx, -1)])
        for j in range(len(self.h)):
            for i in range(len(self.v) - 1):
                for sz in (-1, 1):
                    self._link(self.corner[(i, j, 1, sz)], self.corner[(i + 1, j, -1, sz)])

    # 找到门口所面对的人行道点，以及该人行道段两端的角点
    def attach(self, door, facing) -> tuple[tuple[float, float], list[int]]:
        x, z = door
        if facing in ("N", "S"):
            sign = -1 if facing == "N" else 1
            cands = [(j, r) for j, r in enumerate(self.h) if (r["z"] - z) * sign >= -0.01]
            if not cands:
                cands = list(enumerate(self.h))
            j, r = min(cands, key=lambda c: abs(c[1]["z"] - z))
            side = -sign  # 人行道位于建筑一侧
            sz = r["z"] + side * self._off_h(j)
            # 所在的两个纵向道路之间
            xs = [rv["x"] for rv in self.v]
            i = max(0, min(len(xs) - 2, sum(1 for xv in xs if xv <= x) - 1))
            a = self.corner[(i, j, 1, side)]
            b = self.corner[(i + 1, j, -1, side)]
            px = min(max(x, self.nodes[a][0]), self.nodes[b][0])
            return (px, sz), [a, b]
        sign = -1 if facing == "W" else 1
        cands = [(i, r) for i, r in enumerate(self.v) if (r["x"] - x) * sign >= -0.01]
        if not cands:
            cands = list(enumerate(self.v))
        i, r = min(cands, key=lambda c: abs(c[1]["x"] - x))
        side = -sign
        sx = r["x"] + side * self._off_v(i)
        zs = [rh["z"] for rh in self.h]
        j = max(0, min(len(zs) - 2, sum(1 for zv in zs if zv <= z) - 1))
        a = self.corner[(i, j, side, 1)]
        b = self.corner[(i, j + 1, side, -1)]
        pz = min(max(z, self.nodes[a][1]), self.nodes[b][1])
        return (sx, pz), [a, b]

    def route(self, src_key, src_door, src_face, dst_key, dst_door, dst_face) -> list[tuple[float, float]]:
        key = (src_key, dst_key)
        if key in self._cache and src_key and dst_key:
            return list(self._cache[key])
        sp, s_ends = self.attach(src_door, src_face)
        dp, d_ends = self.attach(dst_door, dst_face)
        pts: list[tuple[float, float]]
        if sorted(s_ends) == sorted(d_ends):
            pts = [src_door, sp, dp, dst_door]
        else:
            # Dijkstra：从 sp 出发到 dp
            dist = {n: math.inf for n in self.adj}
            prev: dict[int, int | None] = {}
            pq = []
            for n in s_ends:
                d0 = math.hypot(self.nodes[n][0] - sp[0], self.nodes[n][1] - sp[1])
                dist[n] = d0
                prev[n] = None
                heapq.heappush(pq, (d0, n))
            goal = {n: math.hypot(self.nodes[n][0] - dp[0], self.nodes[n][1] - dp[1]) for n in d_ends}
            best, best_n = math.inf, None
            while pq:
                d, n = heapq.heappop(pq)
                if d > dist[n]:
                    continue
                if d >= best:
                    break
                if n in goal and d + goal[n] < best:
                    best, best_n = d + goal[n], n
                for m, w in self.adj[n]:
                    nd = d + w
                    if nd < dist[m]:
                        dist[m] = nd
                        prev[m] = n
                        heapq.heappush(pq, (nd, m))
            chain = []
            n = best_n
            while n is not None:
                chain.append(self.nodes[n])
                n = prev.get(n)
            chain.reverse()
            pts = [src_door, sp, *chain, dp, dst_door]
        # 去重
        out: list[tuple[float, float]] = []
        for p in pts:
            p = (round(p[0], 2), round(p[1], 2))
            if not out or math.hypot(out[-1][0] - p[0], out[-1][1] - p[1]) > 0.05:
                out.append(p)
        if src_key and dst_key:
            self._cache[key] = list(out)
        return out

    def invalidate(self):
        self._build()              # v82：按当前 obstacles 重算可走路段，再清路径缓存
        self._cache.clear()


def path_length(path) -> float:
    return sum(math.hypot(path[i + 1][0] - path[i][0], path[i + 1][1] - path[i][1]) for i in range(len(path) - 1))


def point_on_path(path, s: float) -> tuple[float, float, float]:
    """沿路径走 s 米后的坐标与朝向（弧度）。"""
    if not path:
        return (0.0, 0.0, 0.0)
    if len(path) == 1:
        return (path[0][0], path[0][1], 0.0)
    for i in range(len(path) - 1):
        a, b = path[i], path[i + 1]
        seg = math.hypot(b[0] - a[0], b[1] - a[1])
        if s <= seg or i == len(path) - 2:
            k = 0.0 if seg <= 1e-6 else min(1.0, max(0.0, s / seg))
            return (a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, math.atan2(b[0] - a[0], b[1] - a[1]))
        s -= seg
    return (path[-1][0], path[-1][1], 0.0)


# ---------------------------------------------------------------- 世界 ----
class World:
    VERSION = 1

    def __init__(self, content_dir: Path, seed: int | None = None):
        self.content_dir = Path(content_dir)
        self.seed = seed if seed is not None else random.randrange(1 << 30)
        self.rng = random.Random(self.seed)
        self.ids = IdGen()
        self.t: float = clock.at(0, 6.0)   # 第 1 天 06:00 开局
        self.speed: float = 1.0
        self.paused: bool = False
        self.bus = EventBus(self)

        self.map: dict = {}
        self.nav: RoadNav | None = None
        self.buildings: dict[str, Building] = {}
        self.plots: dict[str, dict] = {}
        self.blueprints: dict = {}
        self.businesses: dict[str, Business] = {}
        self.jobs: dict[str, Job] = {}
        self.agents: dict = {}               # id -> Agent
        self.departed: dict = {}             # 迁出/去世的居民 id -> 简要信息
        self.orgs: dict[str, Organization] = {}

        # 政府
        self.gov: dict = {
            "treasury": 0.0, "mayor": None,
            "policies": {}, "policy_history": [], "proposals": [],
            "elections": [], "campaign": None, "next_election_day": 28,
        }
        self.ext_balance: float = 0.0       # 外部世界账户（可为负），用于守恒对账
        self.money_total: float = 0.0       # 期望的总量（恒定）

        self.weather: dict = {"kind": "sunny", "temp": 18.0, "wind": 0.2, "cloud": 0.2}
        self.effects: list[dict] = []        # 进行中的随机事件效果
        self.infos: dict[str, dict] = {}     # 信息 / 谣言
        self.posts: list[dict] = []          # 镇圈
        self.news: list[dict] = []           # 新闻
        self.chronicle: list[dict] = []      # 日报
        self.history: list[dict] = []        # 大事记
        self.stats: list[dict] = []          # 每日统计
        self.festivals: list[dict] = []      # 节日表
        self.trends: dict[str, dict] = {}    # 流行语/潮流
        self.counters: dict = {}             # 当日计数（犯罪、交易额等）
        self.conversations: dict = {}        # 进行中的对话（运行时，不存档）
        self.districts: list = []
        self.sections: dict = {}             # 各系统的私有存档段（System.save / load）
        self.meta: dict = {"created_day": 0, "llm_tokens_today": 0}

    # ------------------------------------------------------ 加载地图 ----
    def load_map(self) -> None:
        path = self.content_dir / "town.yaml"
        with open(path, encoding="utf-8") as f:
            self.map = yaml.safe_load(f)
        self.nav = RoadNav(self.map["roads"])
        self.blueprints = self.map.get("blueprints", {})
        if not self.buildings:
            for i, b in enumerate(self.map.get("buildings", [])):
                bd = Building(
                    id=b["id"], name=b["name"], kind=b["kind"], x=b["x"], z=b["z"],
                    w=b["w"], d=b["d"], h=b.get("h", 8), facing=b.get("facing", "S"),
                    indoor=b.get("indoor", True), capacity=b.get("capacity", 10),
                    hours=b.get("hours"), owner=b.get("owner", "ext"), rent=b.get("rent", 0.0),
                    style=i % 5,
                )
                bd.zone = self.zone_of(bd.x, bd.z)
                self.buildings[bd.id] = bd
            for p in self.map.get("plots", []):
                self.plots[p["id"]] = {**p, "used_by": None, "district": "starbay"}
        self.districts = self.meta.setdefault("districts", [
            {"id": "starbay", "name": self.map.get("name", "星湾镇"), "rect": [-200, -200, 200, 200], "day": 0}])
        # 运行中新开辟的片区道路（存档在 meta.extra_roads）
        extra = self.meta.get("extra_roads", {"vertical": [], "horizontal": []})
        if extra["vertical"] or extra["horizontal"]:
            roads = {"vertical": self.map["roads"]["vertical"] + extra["vertical"],
                     "horizontal": self.map["roads"]["horizontal"] + extra["horizontal"]}
            self.nav = RoadNav(roads)
        for b in self.buildings.values():
            if b.district is None:
                b.district = self.district_of(b.x, b.z)

    def district_of(self, x, z) -> str:
        for d in reversed(self.meta.get("districts", [])):
            x0, z0, x1, z1 = d["rect"]
            if x0 <= x <= x1 and z0 <= z <= z1:
                return d["id"]
        return "starbay"

    def all_roads(self) -> dict:
        extra = self.meta.get("extra_roads", {"vertical": [], "horizontal": []})
        return {"vertical": self.map["roads"]["vertical"] + extra["vertical"],
                "horizontal": self.map["roads"]["horizontal"] + extra["horizontal"]}

    def add_facility(self, spec: dict, content) -> Building:
        """按设施实例规格（含 type）创建建筑，供 world.yaml 的 extra_facilities、项目库、创业使用。"""
        ft = content.ftype(spec["type"]) if content else {}
        bid = spec.get("id") or self.ids.next("b")
        b = Building(
            id=bid, name=spec.get("name") or ft.get("name", spec["type"]), kind=spec["type"],
            x=float(spec["x"]), z=float(spec["z"]), w=float(spec.get("w", 20)), d=float(spec.get("d", 14)),
            h=float(spec.get("h", ft.get("h", 8))), facing=spec.get("facing", "S"),
            indoor=bool(ft.get("indoor", True)), capacity=int(spec.get("capacity", ft.get("capacity", 10))),
            hours=spec.get("hours", ft.get("hours")), owner=spec.get("owner", "ext"),
            rent=float(spec.get("rent", ft.get("rent", 0.0))), status=spec.get("status", "open"),
            built_day=int(spec.get("built_day", 0)), ready_at=float(spec.get("ready_at", 0.0)),
            plot=spec.get("plot"), style=int(spec.get("style", len(self.buildings) % 5)),
        )
        b.zone = self.zone_of(b.x, b.z)
        b.district = self.district_of(b.x, b.z)
        self.buildings[bid] = b
        return b

    def zone_of(self, x, z) -> str | None:
        for zn in self.map.get("zones", []):
            x0, z0, x1, z1 = zn["rect"]
            if x0 <= x <= x1 and z0 <= z <= z1:
                return zn["id"]
        return None

    # ------------------------------------------------------ 位置与路径 ----
    def spot(self, b: Building, idx: int) -> tuple[float, float]:
        """建筑内/外的站位（用于可见场所的角色摆放）。"""
        r = random.Random(hash((b.id, idx)) & 0xFFFFFFFF)
        if b.kind in OUTDOOR_KINDS:
            return (b.x + (r.random() - 0.5) * b.w * 0.7, b.z + (r.random() - 0.5) * b.d * 0.7)
        fx, fz = FACING_VEC[b.facing]
        dx, dz = b.door
        # 门前露台
        lateral = ((idx % 6) - 2.5) * 2.2
        depth = 2.2 + (idx // 6) * 1.8
        if b.facing in ("N", "S"):
            return (dx + lateral, dz + fz * depth)
        return (dx + fx * depth, dz + lateral)

    def route(self, src: str | None, src_pos, dst: str) -> list[tuple[float, float]]:
        db = self.buildings[dst]
        if src and src in self.buildings:
            sb = self.buildings[src]
            path = self.nav.route(src, sb.door, sb.facing, dst, db.door, db.facing)
            if sb.kind in OUTDOOR_KINDS or sb.kind in TERRACE_KINDS:
                path = [tuple(src_pos)] + path
        else:
            # 从任意点出发：找最近的建筑门口作为起点近似
            path = [tuple(src_pos)] + self.nav.route(None, tuple(src_pos), self._nearest_face(src_pos), dst, db.door, db.facing)[1:]
        return path

    def _nearest_face(self, p) -> str:
        # 离哪条路近就朝哪条路
        best, face = math.inf, "S"
        for r in self.map["roads"]["horizontal"]:
            d = abs(r["z"] - p[1])
            if d < best:
                best, face = d, ("S" if r["z"] > p[1] else "N")
        for r in self.map["roads"]["vertical"]:
            d = abs(r["x"] - p[0])
            if d < best:
                best, face = d, ("E" if r["x"] > p[0] else "W")
        return face

    # ------------------------------------------------------ 查询 ----
    def living(self):
        return [a for a in self.agents.values() if a.alive]

    def adults(self):
        return [a for a in self.agents.values() if a.alive and a.stage != "child"]

    def buildings_of_kind(self, *kinds, open_only=False) -> list[Building]:
        out = [b for b in self.buildings.values() if b.kind in kinds and b.status == "open"]
        if open_only:
            out = [b for b in out if b.is_open(self.t)]
        return out

    def occupants(self, bid: str) -> list:
        return [a for a in self.agents.values() if a.alive and a.place == bid and not a.path]

    def name_of(self, aid: str | None) -> str:
        if not aid:
            return "无"
        if aid in self.agents:
            return self.agents[aid].name
        if aid in self.departed:
            return self.departed[aid].get("name", aid)
        if aid == "gov":
            return "镇政府"
        if aid == "ext":
            return "外部资本"
        return aid

    def day(self) -> int:
        return clock.day_index(self.t)

    def policy(self, key: str, default=0.0):
        return self.gov["policies"].get(key, default)

    def effect_active(self, kind: str) -> dict | None:
        for e in self.effects:
            if e.get("kind") == kind and e.get("until", 0) > self.t:
                return e
        return None

    # ------------------------------------------------------ 序列化 ----
    def to_dict(self) -> dict:
        return {
            "version": self.VERSION,
            "format": 2,
            "seed": self.seed,
            "rng": _rng_state_to_list(self.rng.getstate()),
            "ids": self.ids.counters,
            "t": self.t,
            "speed": self.speed,
            "buildings": [b.to_dict() for b in self.buildings.values()],
            "plots": self.plots,
            "businesses": [b.to_dict() for b in self.businesses.values()],
            "jobs": [j.to_dict() for j in self.jobs.values()],
            "agents": [a.to_dict() for a in self.agents.values()],
            "departed": self.departed,
            "orgs": [o.to_dict() for o in self.orgs.values()],
            "gov": self.gov,
            "ext_balance": self.ext_balance,
            "money_total": self.money_total,
            "weather": self.weather,
            "effects": self.effects,
            "infos": self.infos,
            "posts": self.posts[-300:],
            "news": self.news[-100:],
            "chronicle": self.chronicle[-120:],
            "history": self.history,
            "stats": self.stats,
            "festivals": self.festivals,
            "trends": self.trends,
            "counters": self.counters,
            "events": self.bus.to_list(),
            "meta": self.meta,
            "sections": self.sections,
        }

    @classmethod
    def from_dict(cls, d: dict, content_dir: Path) -> "World":
        from ..agents.agent import Agent

        w = cls(content_dir, seed=d.get("seed"))
        if d.get("rng"):
            w.rng.setstate(_rng_state_from_list(d["rng"]))
        w.ids = IdGen(d.get("ids"))
        w.t = float(d["t"])
        w.speed = float(d.get("speed", 1.0))
        for b in d.get("buildings", []):
            bd = Building.from_dict(b)
            w.buildings[bd.id] = bd
        w.load_map()
        w.plots = d.get("plots", w.plots)
        w.businesses = {b["id"]: Business.from_dict(b) for b in d.get("businesses", [])}
        w.jobs = {j["id"]: Job.from_dict(j) for j in d.get("jobs", [])}
        for a in d.get("agents", []):
            ag = Agent.from_dict(a)
            w.agents[ag.id] = ag
        w.departed = d.get("departed", {})
        w.orgs = {o["id"]: Organization.from_dict(o) for o in d.get("orgs", [])}
        w.gov = d.get("gov", w.gov)
        w.ext_balance = float(d.get("ext_balance", 0.0))
        w.money_total = float(d.get("money_total", 0.0))
        w.weather = d.get("weather", w.weather)
        w.effects = d.get("effects", [])
        w.infos = d.get("infos", {})
        w.posts = d.get("posts", [])
        w.news = d.get("news", [])
        w.chronicle = d.get("chronicle", [])
        w.history = d.get("history", [])
        w.stats = d.get("stats", [])
        w.festivals = d.get("festivals", [])
        w.trends = d.get("trends", {})
        w.counters = d.get("counters", {})
        w.bus.load_list(d.get("events", []))
        w.meta = d.get("meta", w.meta)
        w.sections = d.get("sections", {})
        w.load_map()   # 用存档的 meta 重建片区与道路
        return w


def _rng_state_to_list(state):
    v, inner, g = state
    return [v, list(inner), g]


def _rng_state_from_list(lst):
    v, inner, g = lst
    return (v, tuple(inner), g)
