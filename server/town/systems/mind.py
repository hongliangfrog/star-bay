"""v82 居民心智循环（R7，设计 §8.1）。

每游戏小时挑若干"离玩家近 + 很久没被深思"的成年居民，用大模型替他们决定接下来 1~3 小时
做什么，结果写进 `agent.thought` / `agent.ext["why"]` / `agent.ext["mind_next"]`；真正的
执行优先在 `brain.decide()`（见 G3）。大模型不可用 / 关闭 / 超预算时整轮跳过，绝不崩。

- 配置来自 `content/tuning.yaml` 的 `mind` 段（服务器不加载该文件，这里显式读取；缺失用默认）。
- 预算 `self.d["calls_today"]`，`on_day` 清零；`self.d["last_think"]` 记每人上次深思时间。
"""
from __future__ import annotations

import logging
import time

import yaml

from ..agents import brain
from ..agents.actions import ACTIONS
from ..agents.agent import NEED_LABELS
from ..core.system import System
from ..engine.util import dist

log = logging.getLogger("town.mind")

_DEFAULT_PER_HOUR = 3       # v82：tuning 缺失时每轮深思人数
_DEFAULT_DAILY_MAX = 200    # v82：tuning 缺失时每日大模型调用上限
# v82：与 candidates 一致，这些是内部/移动类行动，不进心智菜单
_INTERNAL_ACTS = ("talk", "attend", "vote", "build", "play_kid", "chores", "pickup_child", "refuel")
_CHILD_BANNED = ("work", "drink", "bank", "patrol", "interview", "volunteer", "film")


class MindSystem(System):
    id, order, version = "mind", 70, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        # v82：存档段。calls_today=今日预算用量，last_think=id->上次深思的游戏分钟
        self.d = {"calls_today": 0, "last_think": {}}
        self.cfg = self._load_cfg()

    # ------------------------------------------------------------ 配置 ----
    def _load_cfg(self) -> dict:
        """v82：读 content/tuning.yaml 的 mind 段；文件缺失 / 解析失败 / 字段缺失均回落默认。"""
        p = self.sim.content.dir / "tuning.yaml"
        data: dict = {}
        try:
            if p.exists():
                data = yaml.safe_load(p.read_text(encoding="utf-8")) or {}
        except Exception:
            log.exception("tuning.yaml 读取失败，用默认心智配置")
        m = (data or {}).get("mind") or {}
        return {
            "per_hour": max(1, int(m.get("per_hour", _DEFAULT_PER_HOUR))),
            "daily_max": max(0, int(m.get("daily_max", _DEFAULT_DAILY_MAX))),
            "enabled": bool(m.get("enabled", True)),
            # 1.2：只想玩家附近的居民（米），并按现实时间限流（游戏 1 小时 = 现实 1 分钟，按游戏小时算会放大 60 倍）
            "radius": float(m.get("radius", 60.0)),
            "real_per_hour": max(0, int(m.get("real_per_hour", 60))),
        }

    # ------------------------------------------------------------ 存档 ----
    def save(self) -> dict:
        return self.d

    def load(self, data: dict, version: int) -> None:
        self.d.update(data or {})
        # v82：兼容旧存档 / 缺字段
        self.d.setdefault("calls_today", 0)
        self.d.setdefault("last_think", {})
        if not isinstance(self.d.get("last_think"), dict):
            self.d["last_think"] = {}

    # ------------------------------------------------------------ 生命周期 ----
    def on_day(self) -> None:
        self.d["calls_today"] = 0     # v82：预算按天清零（§8.1）

    def on_hour(self) -> None:
        sim, w = self.sim, self.world
        if not self.cfg["enabled"]:
            return
        if not sim.llm.available(w.speed):     # v82：大模型不可用 / 超速 / 超预算 → 整轮跳过（§8.1-1）
            return
        remain = self.cfg["daily_max"] - self.d["calls_today"]
        if remain <= 0:
            return
        player = sim.player_sys.player if sim.player_sys else None
        ppos = player.pos if player is not None else None
        if ppos is None:                       # 1.2：没有玩家就没人看得见想法，不调用
            return
        now = time.time()
        self._real = [t for t in getattr(self, "_real", []) if now - t < 3600.0]
        real_left = self.cfg["real_per_hour"] - len(self._real)
        if real_left <= 0:
            return
        # v82：选人（§8.1-2）——活着的成年居民，按"离玩家近 + 很久没被深思"排序取前 N
        scored: list = []
        for a in w.agents.values():
            if a.is_player or not a.alive or a.stage == "child":
                continue
            last = self.d["last_think"].get(a.id)
            gap = (w.t - float(last)) if last is not None else 1e12      # 从没想过 → 极大
            d = dist(a.pos, ppos)
            if d > self.cfg["radius"] and not (a.place and a.place == player.place):
                continue
            # 归一打分：距离越近越好（+），越想不起来越该深思（-）；取分低者优先
            score = d / 400.0 - min(gap, 720.0) / 120.0
            scored.append((score, a))
        scored.sort(key=lambda x: x[0])
        n = min(self.cfg["per_hour"], remain, real_left)
        for _score, a in scored[:n]:
            self.d["last_think"][a.id] = w.t        # v82：先记时间戳，避免同轮重复挑
            self.d["calls_today"] += 1
            self._real.append(now)
            sim._spawn(self._think(a))               # v82：fire-and-forget（§8.1-3）

    # ------------------------------------------------------------ 思考 ----
    async def _think(self, a) -> None:
        """v82：为单个居民生成一次心智决定；全程判空、异常吞掉，绝不冒泡。"""
        sim, w = self.sim, self.world
        if a.is_player or not a.alive:
            return
        try:
            sys_p, user_p = sim.prompts.render(
                "mind", name=a.name, persona=sim.persona(a), scene=sim.scene(a),
                needs=self._fmt_needs(a), money=int(round(a.money)), deposit=int(round(a.deposit)),
                people=self._fmt_people(a), memories=self._fmt_memories(a),
                actions=self._fmt_actions(a), places=self._fmt_places(a))
            data = await sim.llm.chat_json(
                sys_p, user_p, "small", 300, 0.8,
                validate=lambda d: isinstance(d.get("activity"), str))
        except Exception:
            log.exception("心智思考出错：%s", a.name)
            return
        if not isinstance(data, dict):
            return
        self._apply(a, data)

    def _apply(self, a, data: dict) -> None:
        """v82：校验大模型输出并落库（§8.1）——非法 activity 丢弃；非法 place 交回 brain。"""
        w = self.world
        activity = data.get("activity")
        if not isinstance(activity, str) or activity not in ACTIONS:      # 白名单：activity 必须是真实行动
            return
        thought = str(data.get("thought", "")).strip()[:40]
        why = str(data.get("why", "")).strip()[:40]
        # v82：place 校验——必须是真实建筑且其类型命中 ACTIONS[activity].kinds；否则交回 brain 选
        place = self._check_place(a, activity, data.get("place"))
        # v82：with 校验——只能是真实在世居民 id，否则 None
        other_id = str(data.get("with")) if data.get("with") else ""
        wid = other_id if (other_id and other_id in w.agents and w.agents[other_id].alive) else None
        a.thought = thought if thought else a.thought                     # 有想法才覆盖，避免清空成空串
        a.ext["why"] = why
        # v82：主动找主人公（§8.1）——approach_player 为 true 且玩家在场则直接走过去搭话，say 作开场白；
        #      搭话本身就是本轮行动，故不再写 mind_next（避免又去干无关的事）。
        if data.get("approach_player") and self._approach_player(a, str(data.get("say", "")).strip()[:40]):
            a.touch()
            return
        a.ext["mind_next"] = {
            "activity": activity, "place": place, "with": wid,
            "say": str(data.get("say", "")).strip()[:40],
            "approach_player": bool(data.get("approach_player")),          # v82：G4 消费
            "t": w.t,
        }
        a.touch()

    def _approach_player(self, a, say: str) -> bool:
        """v82：调用现有 `player_sys._approach(居民, 玩家)` 让居民主动走向主人公；成功返回 True。
        _approach 不接受 say 参数（内部自选开场白），故用 say 覆盖其 bubble 文本。"""
        ps = getattr(self.sim, "player_sys", None)
        player = ps.player if ps is not None else None
        if ps is None or player is None or not hasattr(ps, "_approach"):
            return False
        try:
            ps._approach(a, player)
            if say and isinstance(a.bubble, dict):        # v82：把大模型给的 say 作为开场白
                a.bubble["text"] = say
            return True
        except Exception:
            log.exception("_approach 失败：%s", a.name)
            return False

    def _check_place(self, a, activity: str, raw) -> str | None:
        """v82：建筑存在 + 类型匹配才保留；home/job 类（无固定建筑 kind）或非法 → None，交给 brain。"""
        if not raw:
            return None
        b = self.world.buildings.get(str(raw))
        if b is None:
            return None
        kinds = ACTIONS[activity].kinds or ()
        if "home" in kinds or "job" in kinds:          # 由 brain 按 a.home / 工作地点解析
            return None
        if b.kind not in kinds:                        # 类型不符 → 交回 brain 选
            return None
        return b.id

    # ------------------------------------------------------------ 提示词上下文 ----
    def _fmt_needs(self, a) -> str:
        nd = brain.all_needs(a)
        return "、".join(f"{NEED_LABELS.get(k, k)}{int(round(nd[k]))}" for k in nd) or "（无）"

    def _fmt_people(self, a) -> str:
        """v82：关系最好的 6 人 `id（名字，关系）`。"""
        w = self.world
        rows: list = []
        for oid, rl in a.rel.items():
            other = w.agents.get(oid)
            if other is None or not other.alive:
                continue
            rows.append((rl.familiarity + abs(rl.affinity), oid, other.name, rl.tag))
        rows.sort(key=lambda x: x[0], reverse=True)
        out = [f"- {oid}（{name}，{tag or '认识'}）" for _s, oid, name, tag in rows[:6]]
        return "\n".join(out) if out else "（暂时没认识的人）"

    def _fmt_memories(self, a) -> str:
        """v82：最近记忆文本若干条（取不到就用人设小传兜底）。"""
        try:
            items = a.memory.recent(8)
        except Exception:
            items = []
        lines = [f"- {m.text}" for m in items if getattr(m, "text", "")]
        return "\n".join(lines) if lines else f"- {a.backstory}" if getattr(a, "backstory", "") else "（没什么特别的记忆）"

    def _fmt_actions(self, a) -> str:
        """v82：该居民人生阶段可做的行动 type 列表（与 candidates 的阶段过滤一致）。"""
        out: list = []
        for atype, ad in ACTIONS.items():
            if atype in _INTERNAL_ACTS:
                continue
            if ad.stages and a.stage not in ad.stages:
                continue
            if a.stage == "child" and atype in _CHILD_BANNED:
                continue
            out.append(f"- {atype}（{ad.label}）")
        return "\n".join(out) if out else "（没什么可做的）"

    def _fmt_places(self, a) -> str:
        """v82：开门营业的建筑 `id（名字）`，最多 40 个，近的优先。"""
        w = self.world
        t = w.t
        near: list = []
        for b in w.buildings.values():
            try:
                if not b.is_open(t):
                    continue
            except Exception:
                continue
            near.append((dist(a.pos, (b.x, b.z)), b.id, b.name))
        near.sort(key=lambda x: x[0])
        out = [f"- {bid}（{name}）" for _d, bid, name in near[:40]]
        return "\n".join(out) if out else "（没有开门的地方）"
