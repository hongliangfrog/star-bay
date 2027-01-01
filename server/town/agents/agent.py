"""智能体数据模型（方案 6.1）。"""
from __future__ import annotations

from dataclasses import asdict, dataclass, field

from ..engine import clock
from ..engine.util import clamp
from .memory import MemoryStream

NEEDS = ("hunger", "energy", "social", "fun", "hygiene", "safety")
NEED_LABELS = {"hunger": "饱腹", "energy": "精力", "social": "社交", "fun": "娱乐", "hygiene": "卫生", "safety": "安全感"}
BIG5 = ("O", "C", "E", "A", "N")

REL_TAGS = ["陌生人", "点头之交", "熟人", "朋友", "挚友"]


@dataclass
class Relationship:
    affinity: float = 0.0       # 好感 -100~100
    trust: float = 30.0         # 信任 0~100
    familiarity: float = 0.0    # 熟悉度 0~100
    romance: float = 0.0        # 爱慕 0~100
    kin: str | None = None      # 亲属关系描述：舅舅 / 外甥女 / 配偶 / 子女…
    status: str | None = None   # dating / married / rival / ex
    last_t: float = -1.0
    talks: int = 0
    note: str = ""              # 对对方的一句话印象

    @property
    def tag(self) -> str:
        if self.status == "married":
            return "配偶"
        if self.status == "dating":
            return "恋人"
        if self.kin:
            return self.kin
        if self.status == "rival" or self.affinity <= -35:
            return "对头"
        if self.status == "ex":
            return "前任"
        f, a = self.familiarity, self.affinity
        if f < 8:
            return "陌生人"
        if a >= 65 and f >= 55:
            return "挚友"
        if a >= 35 and f >= 30:
            return "朋友"
        if f >= 20:
            return "熟人"
        return "点头之交"

    def to_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def from_dict(cls, d: dict) -> "Relationship":
        return cls(**{k: v for k, v in d.items() if k in cls.__dataclass_fields__})


@dataclass
class Agent:
    id: str
    name: str
    age: int
    gender: str
    occupation: str = ""
    backstory: str = ""
    personality: dict = field(default_factory=lambda: {k: 0.5 for k in BIG5})
    values: list = field(default_factory=list)
    skills: dict = field(default_factory=dict)
    traits: list = field(default_factory=list)
    speech: str = ""                        # 说话风格
    catchphrases: list = field(default_factory=list)
    interests: list = field(default_factory=list)
    appearance: dict = field(default_factory=dict)
    romance_open: bool = True
    stance: float = 0.0                     # 政治立场 -1（重视福利/公平）~ 1（重视市场/自由）
    ambition: dict = field(default_factory=dict)   # 行为倾向：politics / business / fame / family…

    # 状态
    pos: list = field(default_factory=lambda: [0.0, 0.0])
    heading: float = 0.0
    place: str | None = None                # 当前所在建筑（行走中为 None）
    path: list = field(default_factory=list)
    path_t0: float = 0.0
    path_len: float = 0.0
    dest: str | None = None
    action: dict | None = None              # {type, label, until, building, ...}
    needs: dict = field(default_factory=lambda: {k: 75.0 for k in NEEDS})
    emotion: dict = field(default_factory=lambda: {"valence": 0.2, "arousal": 0.4, "label": "平静"})
    health: float = 90.0
    money: float = 0.0
    deposit: float = 0.0
    loan: float = 0.0
    pantry: int = 3                         # 家中食材份数
    sick: bool = False

    # 社会
    job: str | None = None
    home: str | None = None
    rent_share: float = 1.0
    orgs: list = field(default_factory=list)
    rel: dict = field(default_factory=dict)  # aid -> Relationship
    reputation: float = 50.0
    followers: int = 0
    partner: str | None = None
    parents: list = field(default_factory=list)
    children: list = field(default_factory=list)
    work_min_today: float = 0.0
    work_attendance: float = 1.0            # 近期出勤率（指数平均）
    unemployed_days: int = 0
    unhappy_days: int = 0
    happiness: float = 60.0

    # 心智
    memory: MemoryStream = field(default_factory=MemoryStream)
    goals: list = field(default_factory=list)       # [{text, kind, progress}]
    plan: list = field(default_factory=list)        # [{start, end, activity, place, note, done}]
    plan_day: int = -1
    commitments: list = field(default_factory=list) # [{t, activity, place, with, what}]
    beliefs: dict = field(default_factory=dict)     # aid -> 看法
    knows: list = field(default_factory=list)       # 信息 id
    thought: str = ""
    last_talk_t: float = -9999.0
    last_post_t: float = -9999.0
    last_major_t: float = -9999.0
    convo: str | None = None
    bubble: dict | None = None                      # {text, kind, until}
    vote_for: str | None = None

    # 生命周期
    born_day: int = 0
    stage: str = "adult"
    alive: bool = True
    arrived_day: int = 0
    is_player: bool = False
    rev: int = 0                                     # 公共状态版本号（增量推送）

    # 出行
    travel_mode: str = "walk"                        # walk / drive
    path_speed: float = 5.0                          # 当前路径的移动速度（米 / 游戏分钟）

    # 扩展数据段（v2.0 2.5）：键 = 系统 id，值 = 该系统挂在居民身上的数据
    ext: dict = field(default_factory=dict)

    # ------------------------------------------------ 便利方法 ----
    def r(self, other: str) -> Relationship:
        rl = self.rel.get(other)
        if rl is None:
            rl = Relationship()
            self.rel[other] = rl
        return rl

    def p(self, trait: str) -> float:
        return float(self.personality.get(trait, 0.5))

    def skill(self, name: str | None) -> float:
        if not name:
            return 0.5
        return float(self.skills.get(name, 0.2))

    def touch(self) -> None:
        self.rev += 1

    def adjust_need(self, k: str, delta: float) -> None:
        self.needs[k] = clamp(self.needs[k] + delta, 0.0, 100.0)

    def mood_score(self) -> float:
        """0~100 的综合幸福感估计。"""
        n = self.needs
        base = (n["hunger"] * 0.18 + n["energy"] * 0.16 + n["social"] * 0.18 + n["fun"] * 0.16
                + n["hygiene"] * 0.1 + n["safety"] * 0.12) / 0.9
        v = self.emotion.get("valence", 0.0) * 25
        money_ok = 8 if self.money + self.deposit > 500 else (-10 if self.money + self.deposit < 60 else 0)
        job_ok = -8 if (self.job is None and self.stage == "adult" and self.age < 65 and self.occupation != "学生") else 0
        return clamp(base * 0.7 + 18 + v + money_ok + job_ok + (self.health - 80) * 0.2, 0, 100)

    def is_busy(self) -> bool:
        return bool(self.convo) or bool(self.path) or (self.action or {}).get("type") in ("sleep", "work_focus")

    def age_years_on(self, t: float) -> int:
        return self.age

    # ------------------------------------------------ 序列化 ----
    def to_dict(self) -> dict:
        d = {k: getattr(self, k) for k in self.__dataclass_fields__ if k not in ("memory", "rel")}
        d["memory"] = self.memory.to_dict()
        d["rel"] = {k: v.to_dict() for k, v in self.rel.items()}
        d["convo"] = None
        return d

    @classmethod
    def from_dict(cls, d: dict) -> "Agent":
        data = {k: v for k, v in d.items() if k in cls.__dataclass_fields__ and k not in ("memory", "rel")}
        a = cls(**data)
        a.memory = MemoryStream.from_dict(d.get("memory"))
        a.rel = {k: Relationship.from_dict(v) for k, v in (d.get("rel") or {}).items()}
        a.convo = None
        return a

    # 发给客户端的公共状态（高频）
    def public(self, world) -> dict:
        act = self.action or {}
        b = world.buildings.get(self.place) if self.place else None
        visible = self.is_player or bool(self.path) or (b is not None and (not b.indoor or b.kind in ("cafe", "restaurant", "bar", "community", "plaza", "park")))
        job = world.jobs.get(self.job) if self.job else None
        return {
            "id": self.id,
            "name": self.name,
            "pos": [round(self.pos[0], 2), round(self.pos[1], 2)],
            "heading": round(self.heading, 3),
            "place": self.place,
            "path": self.path if self.path else None,
            "path_t0": self.path_t0,
            "speed": self.path_speed if self.path else world_walk_speed(),
            "mode": self.travel_mode if self.path else ("drive" if self.ext.get("player", {}).get("mode") == "drive" else "walk"),
            "is_player": self.is_player,
            "visible": visible,
            "action": act.get("type"),
            "label": act.get("label", ""),
            "anim": act.get("anim", "idle") if not self.path else "walk",
            "emotion": self.emotion.get("label", "平静"),
            "valence": round(self.emotion.get("valence", 0.0), 2),
            "bubble": self.bubble,
            "thought": self.thought,
            "why": self.ext.get("why", ""),   # v82：心智循环的"原因"（§8.2，随高频状态下发）
            "convo": self.convo,
            "job": job.title if job else (self.occupation if self.occupation in ("学生", "退休") else "待业"),
            "stage": self.stage,
            "age": self.age,
            "alive": self.alive,
            "money": round(self.money),
            "happiness": round(self.happiness),
            "rev": self.rev,
        }

    # 详情面板（按需）
    def detail(self, world) -> dict:
        job = world.jobs.get(self.job) if self.job else None
        rels = []
        for oid, rl in self.rel.items():
            if oid not in world.agents or not world.agents[oid].alive:
                continue
            if rl.familiarity < 3 and not rl.kin:
                continue
            rels.append({
                "id": oid, "name": world.agents[oid].name, "tag": rl.tag,
                "affinity": round(rl.affinity), "trust": round(rl.trust),
                "familiarity": round(rl.familiarity), "romance": round(rl.romance), "note": rl.note,
            })
        rels.sort(key=lambda x: (x["familiarity"] + abs(x["affinity"])), reverse=True)
        return {
            "id": self.id, "name": self.name, "age": self.age, "gender": self.gender,
            "occupation": job.title if job else self.occupation,
            "workplace": world.buildings[job.building].name if job and job.building in world.buildings else None,
            "home": world.buildings[self.home].name if self.home in world.buildings else "无固定住所",
            "backstory": self.backstory, "personality": self.personality, "values": self.values,
            "skills": {k: round(v, 2) for k, v in self.skills.items()}, "traits": self.traits,
            "interests": self.interests, "appearance": self.appearance,
            "needs": {k: round(v, 1) for k, v in self.needs.items()},
            "emotion": self.emotion, "health": round(self.health, 1), "sick": self.sick,
            "money": round(self.money, 1), "deposit": round(self.deposit, 1), "loan": round(self.loan, 1),
            "reputation": round(self.reputation, 1), "followers": self.followers,
            "happiness": round(self.happiness, 1),
            "partner": world.name_of(self.partner) if self.partner else None,
            "orgs": [world.orgs[o].name for o in self.orgs if o in world.orgs],
            "goals": self.goals, "thought": self.thought,
            "why": self.ext.get("why", ""),   # v82：详情面板"🎯 原因"（§8.2；agent_detail 走 detail 而非 public）
            "plan": self.plan, "commitments": [
                {**c, "time": clock.full_str(c["t"]), "with_name": world.name_of(c.get("with"))} for c in self.commitments
            ],
            "memories": self.memory.to_view(40),
            "relationships": rels[:30],
            "beliefs": {world.name_of(k): v for k, v in self.beliefs.items()},
            "stance": self.stance, "stage": self.stage, "alive": self.alive,
            "action": (self.action or {}).get("label", ""),
            "place": world.buildings[self.place].name if self.place in world.buildings else "路上",
        }


def world_walk_speed() -> float:
    from ..engine.world import WALK_SPEED
    return WALK_SPEED
