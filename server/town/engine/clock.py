"""游戏时间。

时间单位：游戏分钟（float），0 = 第 1 天 00:00。
一年 = 4 季 × 28 天 = 112 天；一周 7 天，第 1 天是周一。
"""
from __future__ import annotations

MIN_PER_HOUR = 60
MIN_PER_DAY = 24 * 60
DAYS_PER_SEASON = 28
DAYS_PER_YEAR = DAYS_PER_SEASON * 4

WEEKDAYS = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
SEASONS = ["春", "夏", "秋", "冬"]
SEASON_KEYS = ["spring", "summer", "autumn", "winter"]


def day_index(t: float) -> int:
    """从 0 开始的天序号。"""
    return int(t // MIN_PER_DAY)


def day_number(t: float) -> int:
    """从 1 开始的天数（第 N 天）。"""
    return day_index(t) + 1


def minute_of_day(t: float) -> float:
    return t % MIN_PER_DAY


def hour(t: float) -> float:
    return minute_of_day(t) / MIN_PER_HOUR


def weekday(t: float) -> int:
    return day_index(t) % 7


def is_weekend(t: float) -> bool:
    return weekday(t) >= 5


def season(t: float) -> int:
    return (day_index(t) % DAYS_PER_YEAR) // DAYS_PER_SEASON


def year(t: float) -> int:
    return day_index(t) // DAYS_PER_YEAR + 1


def day_start(t: float) -> float:
    return day_index(t) * MIN_PER_DAY


def at(day_idx: int, h: float) -> float:
    return day_idx * MIN_PER_DAY + h * MIN_PER_HOUR


def next_time_of_day(t: float, h: float) -> float:
    """t 之后（含当天）最近的 h 点。"""
    cand = at(day_index(t), h)
    return cand if cand > t else cand + MIN_PER_DAY


def clock_str(t: float) -> str:
    m = int(minute_of_day(t))
    return f"{m // 60:02d}:{m % 60:02d}"


def date_str(t: float) -> str:
    return f"第{year(t)}年{SEASONS[season(t)]} 第{day_number(t)}天 {WEEKDAYS[weekday(t)]}"


def full_str(t: float) -> str:
    return f"{date_str(t)} {clock_str(t)}"


def part_of_day(t: float) -> str:
    h = hour(t)
    if h < 5:
        return "深夜"
    if h < 8:
        return "清晨"
    if h < 11:
        return "上午"
    if h < 13:
        return "中午"
    if h < 17:
        return "下午"
    if h < 19:
        return "傍晚"
    return "晚上"
