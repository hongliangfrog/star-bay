"""原子行动白名单。

每个行动：在哪类建筑执行、持续多久、每小时对需求的影响、价格键、动画。
服务器只执行这里定义的行动；LLM 给出的计划/意图都要映射到这里，否则被拒绝。
"""
from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(frozen=True)
class ActionDef:
    type: str
    label: str
    kinds: tuple = ()            # 可执行的建筑类型；("home",) 表示自己家；("job",) 表示工作地点
    minutes: tuple = (30, 60)    # 持续时长范围（游戏分钟）
    rates: dict = field(default_factory=dict)   # 每小时需求变化
    price: str | None = None     # 商家价目表中的键
    anim: str = "idle"
    social_spot: bool = False    # 是否是容易发生交谈的场所
    hours: tuple | None = None   # 适宜时段（小时）
    skill: str | None = None     # 执行时增长的技能
    indoor_ok: bool = True
    stages: tuple = ()           # 限定人生阶段（child / adult / elder），空 = 不限
    tags: tuple = ()             # 行为标签（数据规则挂接点）


A = ActionDef
ACTIONS: dict[str, ActionDef] = {a.type: a for a in [
    A("sleep", "睡觉", ("home",), (360, 540), {"energy": 13, "hunger": 2.5, "social": 1.5, "fun": 1.0, "hygiene": 1.2}, anim="sleep"),
    A("nap", "小憩", ("home",), (40, 80), {"energy": 14, "fun": 1}, anim="sleep"),
    A("shower", "洗漱", ("home",), (15, 30), {"hygiene": 180, "energy": 3}, anim="idle"),
    A("cook", "在家做饭吃", ("home",), (35, 55), {"hunger": 95, "fun": 4}, anim="cook"),
    A("relax_home", "在家休息", ("home",), (45, 120), {"fun": 16, "energy": 3}, anim="sit"),
    A("eat_out", "吃饭", ("restaurant", "cafe"), (35, 60), {"hunger": 110, "social": 8, "fun": 8}, price="eat_out", anim="eat", social_spot=True),
    A("coffee", "喝咖啡", ("cafe",), (25, 55), {"hunger": 18, "energy": 22, "social": 16, "fun": 12}, price="coffee", anim="sit", social_spot=True),
    A("groceries", "买菜", ("supermarket", "convenience"), (15, 30), {"fun": 2}, price="groceries", anim="idle"),
    A("snack", "买零食", ("convenience", "supermarket"), (8, 15), {"hunger": 90, "fun": 6}, price="snack", anim="idle"),
    A("shopping", "逛街购物", ("boutique",), (30, 70), {"fun": 30, "social": 4}, price="shopping", anim="idle", hours=(10, 21)),
    A("work", "工作", ("job",), (120, 240), {"fun": -3, "social": 2, "energy": -1.5}, anim="work", skill="job"),
    A("patrol", "巡逻", ("any_public",), (35, 60), {"fun": -1, "safety": 5}, anim="walk", skill="sports"),
    A("interview", "采访", ("any_public",), (30, 55), {"social": 12, "fun": 4}, anim="talk", skill="investigation", social_spot=True),
    A("film", "拍视频", ("any_public",), (35, 70), {"fun": 18, "social": 8}, anim="film", skill="media", social_spot=True),
    A("walk_park", "公园散步", ("park",), (30, 70), {"fun": 18, "social": 6, "energy": -2, "safety": 4}, anim="stroll", social_spot=True, hours=(6, 21)),
    A("hangout", "在广场闲逛", ("plaza",), (25, 60), {"fun": 14, "social": 14}, anim="idle", social_spot=True, hours=(8, 22)),
    A("jog", "晨跑", ("park",), (25, 45), {"fun": 10, "energy": -8, "hygiene": -18, "health": 3}, anim="jog", hours=(5, 9), skill="sports"),
    A("workout", "健身", ("gym",), (45, 80), {"fun": 14, "energy": -8, "hygiene": -20, "health": 3}, price="workout", anim="workout", skill="sports", social_spot=True),
    A("read", "看书", ("library",), (45, 110), {"fun": 14, "social": 2}, anim="read", skill="knowledge"),
    A("study", "自习", ("library", "school"), (60, 150), {"fun": -2}, anim="read", skill="knowledge"),
    A("movie", "看演出", ("theater",), (90, 140), {"fun": 60, "social": 10}, price="movie", anim="sit", hours=(14, 23), social_spot=True),
    A("drink", "喝一杯", ("bar",), (45, 100), {"fun": 30, "social": 26, "energy": -3, "hunger": 10}, price="drink", anim="drink", hours=(17, 26), social_spot=True),
    A("see_doctor", "看病", ("clinic",), (30, 50), {"health": 40, "safety": 10}, price="see_doctor", anim="sit"),
    A("volunteer", "社区志愿服务", ("community",), (90, 180), {"social": 18, "fun": 10}, anim="work", social_spot=True, skill="teaching"),
    A("bank", "去银行办事", ("bank",), (15, 30), {}, anim="idle"),
    A("attend", "参加活动", ("event",), (60, 150), {"fun": 30, "social": 30}, anim="cheer", social_spot=True),
    A("vote", "投票", ("cityhall",), (10, 20), {"safety": 5}, anim="idle"),
    A("wander", "四处走走", ("plaza", "park"), (20, 40), {"fun": 6, "social": 4}, anim="stroll", social_spot=True),
    A("talk", "聊天", (), (5, 30), {"social": 40, "fun": 12}, anim="talk"),
    A("build", "筹建新店", ("construction",), (90, 180), {"fun": 5}, anim="work"),
]}

PUBLIC_ROAM_KINDS = ("plaza", "park", "cafe", "supermarket", "community", "restaurant", "cityhall", "school", "clinic", "gym", "bar", "theater", "boutique", "library", "convenience", "news", "bank", "incubator", "office")

# 计划中允许出现的活动名 -> 行动类型（用于把 LLM 计划映射到白名单）
PLAN_ALIASES = {
    "睡觉": "sleep", "休息": "relax_home", "午睡": "nap", "洗漱": "shower", "做饭": "cook", "吃早饭": "cook",
    "吃饭": "eat_out", "吃午饭": "eat_out", "吃晚饭": "eat_out", "喝咖啡": "coffee", "买菜": "groceries",
    "购物": "shopping", "逛街": "shopping", "工作": "work", "上班": "work", "巡逻": "patrol", "采访": "interview",
    "拍视频": "film", "散步": "walk_park", "公园": "walk_park", "广场": "hangout", "跑步": "jog", "晨跑": "jog",
    "健身": "workout", "看书": "read", "读书": "read", "学习": "study", "自习": "study", "看电影": "movie",
    "看演出": "movie", "喝酒": "drink", "酒吧": "drink", "看病": "see_doctor", "志愿": "volunteer",
    "志愿服务": "volunteer", "银行": "bank", "参加活动": "attend", "投票": "vote", "闲逛": "wander",
}


def resolve_plan_activity(text: str) -> str | None:
    if not text:
        return None
    if text in ACTIONS:
        return text
    for k, v in PLAN_ALIASES.items():
        if k in text:
            return v
    return None
