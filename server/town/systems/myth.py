"""山海录（v14）：神话主线 / 门派 / 觉醒度 / 声望 / 称号 / 品质掉落 / 灵蕴与死亡掉落 / 师门日常。

战斗在客户端本地结算（单机动作游戏式）；服务器负责：
- 敌人 / Boss 规格下发（content/myth/enemies.yaml）
- 击败 / 死亡事件的合理性校验（等级、时间间隔、Boss 需在场地内）与奖励：灵蕴（经验）/ 装备 / 声望，**不产出金钱**
- 剧情推进、门派抉择、觉醒度（写入 AI 居民提示词：前世身份的只言片语）
- 任务标记（给客户端画 ❗ / ❓）与任务日志

协议（客户端 → 服务器）
  myth_state                              → 章节 / 目标 / 门派 / 装备 / 背包 / 声望 / 称号 / 觉醒度 / 灵蕴
  myth_enemies                            → 敌人与 Boss 规格 + 门派法术
  myth_enter {realm: true|false}          → 进出山海界（夜间开放）；进入会推进序章
  myth_kill {enemy, boss?, dur}           → 击败：灵蕴 + 掉落 + 剧情
  myth_death {pos}                        → 死亡：一半灵蕴留在原地（可捡回）
  myth_recover                            → 捡回灵蕴
  myth_scene_done                         → 开场 / 结章对白看完
  myth_choose_sect {sect}                 → 拜师
  myth_choose_end {choice}                → 终章抉择
  myth_equip {item}                       → 装备
  myth_markers                            → 各居民头顶标记（main / sect / adventure / turnin）
  myth_journal                            → 任务日志
"""
from __future__ import annotations

import logging
import time
from pathlib import Path

import yaml

from ..core.system import System
from ..engine import clock
from ..engine.util import clamp

log = logging.getLogger("town.myth")

REP_TIERS = [(0, "冷淡"), (300, "友善"), (900, "尊敬"), (2100, "崇敬"), (4200, "崇拜")]
FACTIONS = {"town": "星湾镇民", "realm": "山海界"}
PAST = {"su_qing": "灶神娘娘的侍火童子", "wang_jianguo": "老龙王座下的镇海文书", "liu_xiaoman": "画中仙",
        "lin_xiao": "一方城隍", "zhou_yu": "药王谷弟子"}
AWAKEN_HINTS = [
    (20, "偶尔会说出一两句自己也不明白的话，像是很久以前的记忆"),
    (50, "隐约想起了前世的片段，会不自觉地提到山海界、灯、封印这些词"),
    (90, "已经完全想起了前世身份，说话时会自然地把今生和前世交织在一起"),
]


def _load(p: Path) -> dict:
    if not p.exists():
        return {}
    return yaml.safe_load(p.read_text(encoding="utf-8")) or {}


class MythSystem(System):
    id, order, version = "myth", 93, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        d = Path(sim.content.dir) / "myth"
        self.story = _load(d / "story.yaml")
        # 1.2：冒险线停放时只保留任务日志（myth_journal 汇总心结 / 生活目标），山海录自己的剧情、提示、标记都不出现
        # （试玩：午夜自动弹「月圆之夜 · 喷泉浮起金色符文」，社交版里来得莫名其妙）
        self.parked = not bool((sim.content.world_cfg.get("features") or {}).get("adventure", True))
        self.sects = {s["id"]: s for s in _load(d / "sects.yaml").get("sects", [])}
        en = _load(d / "enemies.yaml")
        self.enemies = {e["id"]: e for e in en.get("enemies", [])}
        self.bosses = {b["id"]: b for b in en.get("bosses", [])}
        lo = _load(d / "loot.yaml")
        self.items = {i["id"]: i for i in lo.get("items", [])}
        self.qualities = lo.get("qualities", {})
        self.d = self._blank()
        self._last_kill = 0.0
        self._kills_window: list = []
        sim.myth = self
        self._wrap_persona()

    @staticmethod
    def _blank() -> dict:
        return {"chapter": 0, "stage": "scene", "sect": None, "awaken": {}, "rep": {"town": 0, "realm": 0, "sect": 0},
                "titles": [], "title": "", "bag": ["wood_staff", "gourd_basic"],
                "equip": {"staff": "wood_staff", "charm": None, "gourd": "gourd_basic"},
                "lingyun": 0, "dropped": None, "in_realm": False, "kills": {}, "ending": None,
                "sect_daily": {"day": -1, "target": None, "need": 0, "got": 0, "done": False}}

    def save(self):
        return self.d

    def load(self, data, version):
        self.d = {**self._blank(), **(data or {})}

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def _chapters(self) -> list:
        return self.story.get("chapters", [])

    def _ch(self) -> dict | None:
        chs = self._chapters()
        return chs[self.d["chapter"]] if self.d["chapter"] < len(chs) else None

    # ================================================================ 人设：前世觉醒 ====
    def _wrap_persona(self) -> None:
        orig = self.sim.persona

        def persona(a) -> str:
            base = orig(a)
            lv = float(self.d["awaken"].get(a.id, 0))
            if a.id not in PAST or lv < 20:
                return base
            hint = [h for t, h in AWAKEN_HINTS if lv >= t][-1]
            extra = f"\n【山海界前世】你的前世是{PAST[a.id]}（觉醒度 {int(lv)}/100）：{hint}。"
            sect = self.sects.get(self.d.get("sect") or "")
            if sect and sect.get("master") == a.id:
                extra += f"主人公已拜你为师（{sect['name']}），你是 TA 的师父，会关心 TA 的修行。"
            return base + extra

        self.sim.persona = persona

    # ================================================================ 声望 / 称号 ====
    def rep_tier(self, v: float) -> str:
        name = REP_TIERS[0][1]
        for t, n in REP_TIERS:
            if v >= t:
                name = n
        return name

    def add_rep(self, faction: str, n: float) -> None:
        self.d["rep"][faction] = self.d["rep"].get(faction, 0) + n
        self.world.bus.send({"type": "myth_event", "kind": "rep", "faction": faction,
                             "name": FACTIONS.get(faction, (self.sects.get(self.d.get("sect") or "") or {}).get("name", "门派")),
                             "delta": n, "value": self.d["rep"][faction], "tier": self.rep_tier(self.d["rep"][faction])})

    def add_title(self, t: str) -> None:
        if t and t not in self.d["titles"]:
            self.d["titles"].append(t)
            self.d["title"] = t
            self.world.bus.send({"type": "myth_event", "kind": "title", "title": t})

    def give_item(self, iid: str) -> dict | None:
        it = self.items.get(iid)
        if not it:
            return None
        self.d["bag"].append(iid)
        q = self.qualities.get(it["quality"], {})
        info = {"id": iid, "name": it["name"], "quality": it["quality"], "q_name": q.get("name", ""), "color": q.get("color", "#ffffff"),
                "slot": it["slot"], "stats": it.get("stats", {}), "desc": it.get("desc", "")}
        self.world.bus.send({"type": "myth_event", "kind": "loot", "item": info})
        return info

    # ================================================================ 剧情推进 ====
    def _push_stage(self) -> None:
        if self.parked:
            return
        ch = self._ch()
        if ch is None:
            return
        w = self.world
        if self.d["stage"] == "scene":
            lines = [{"who": self._who(x["who"]), "role": "narrator" if x["who"] == "narrator" else "npc", "text": self._fmt(x["text"])}
                     for x in ch.get("scene", [])]
            if ch.get("narrator_in"):     # v15 章回体：说书人开场
                lines.insert(0, {"who": "说书人", "role": "narrator", "text": self._fmt(ch["narrator_in"])})
            w.bus.send({"type": "myth_event", "kind": "scene", "title": ch["title"], "lines": lines, "chapter": self.d["chapter"]})
        elif self.d["stage"] == "end_scene":
            lines = [{"who": self._who(x["who"]), "role": "narrator" if x["who"] == "narrator" else "npc", "text": self._fmt(x["text"])}
                     for x in ch.get("end_scene", [])]
            if ch.get("narrator_out"):    # v15 章回体：且听下回分解
                lines.append({"who": "说书人", "role": "narrator", "text": self._fmt(ch["narrator_out"])})
            w.bus.send({"type": "myth_event", "kind": "scene", "title": ch["title"] + " · 终", "lines": lines, "chapter": self.d["chapter"]})
        elif self.d["stage"] == "choice":
            w.bus.send({"type": "myth_event", "kind": "choice", "title": ch["title"],
                        "options": [{"id": o["id"], "label": o["label"]} for o in ch.get("choice", [])]})
        w.bus.send({"type": "myth_state", **self.state()})

    def _who(self, who: str) -> str:
        if who == "narrator":
            return ""
        a = self.world.agents.get(who)
        return a.name if a else who

    def _fmt(self, t: str) -> str:
        a = self.player
        return str(t).replace("{player}", a.name if a else "你")

    def objective(self) -> dict | None:
        ch = self._ch()
        if ch is None:
            return None
        if self.d["stage"] == "objective":
            return {"text": ch["objective"]["text"], "trigger": ch["objective"]["trigger"]}
        if self.d["stage"] == "sect":
            return {"text": "选择一个门派，拜师学艺（去找苏晴 / 王建国 / 周雨）", "trigger": "choose_sect"}
        if self.d["stage"] in ("scene", "end_scene"):
            return {"text": "看看发生了什么", "trigger": "scene"}
        if self.d["stage"] == "choice":
            return {"text": "做出你的选择", "trigger": "choice"}
        return None

    def _trigger(self, trig: str) -> None:
        ch = self._ch()
        if ch is None or self.d["stage"] != "objective":
            return
        if ch["objective"]["trigger"] == trig:
            if ch.get("end_scene"):
                self.d["stage"] = "end_scene"
            else:
                self._complete_chapter()
                return
            self._push_stage()

    def _complete_chapter(self) -> None:
        ch = self._ch()
        if ch is None:
            return
        w = self.world
        rw = ch.get("reward", {})
        pg = self.sim.systems.get("progress")
        if pg and rw.get("xp"):
            pg.add_xp(int(rw["xp"]), ch["title"])
        if rw.get("title"):
            self.add_title(rw["title"])
        for iid in rw.get("loot", []):
            if iid not in self.d["bag"]:
                self.give_item(iid)
        for aid, n in (ch.get("awaken") or {}).items():
            self.d["awaken"][aid] = clamp(float(self.d["awaken"].get(aid, 0)) + float(n), 0, 100)
            ag = w.agents.get(aid)
            a = self.player
            if ag and a:
                ag.memory.add(w.t, f"和{a.name}一起经历了「{ch['title']}」，我好像想起了很久以前的事", 8, "event", [a.id])
        for f, n in (ch.get("rep") or {}).items():
            self.add_rep(f, n)
        w.bus.send({"type": "myth_event", "kind": "chapter_done", "title": ch["title"]})
        if self.sim.player_sys:
            self.sim.player_sys.log(f"《山海录》{ch['title']} 完成")
        if ch.get("unlock_sect") and not self.d["sect"]:
            self.d["chapter"] += 1
            self.d["stage"] = "sect"
            w.bus.send({"type": "myth_state", **self.state()})
            return
        self.d["chapter"] += 1
        self.d["stage"] = "scene"
        nxt = self._ch()
        if nxt:
            w.bus.send({"type": "myth_event", "kind": "chapter", "title": nxt["title"], "line": nxt.get("open_line", "")})
        w.bus.send({"type": "myth_state", **self.state()})

    # ================================================================ 战斗事件 ====
    def _check_kill(self, lvl: int, boss: bool) -> bool:
        """频率限制：10 秒内最多 6 只小妖（群战）；Boss 不受限（另有战斗时长校验）。"""
        now = time.monotonic()
        self._kills_window = [t for t in self._kills_window if now - t < 10.0]
        if not boss and len(self._kills_window) >= 6:
            return False
        self._kills_window.append(now)
        self._last_kill = now
        return True

    def kill(self, eid: str, dur: float) -> dict:
        a = self.player
        if a is None:
            return {"ok": False}
        spec = self.enemies.get(eid) or self.bosses.get(eid)
        if spec is None:
            return {"ok": False, "error": "未知敌人"}
        boss = eid in self.bosses
        if not self.d["in_realm"]:
            return {"ok": False, "error": "不在山海界"}
        if boss and float(dur or 0) < 15.0:
            return {"ok": False, "error": "战斗时间异常"}
        if not self._check_kill(int(spec["level"]), boss):
            return {"ok": False, "error": "太快了"}
        w = self.world
        self.d["kills"][eid] = self.d["kills"].get(eid, 0) + 1
        ly = int(spec.get("xp", 10))
        self.d["lingyun"] += ly
        pg = self.sim.systems.get("progress")
        if pg:
            pg.add_xp(ly, f"降妖：{spec['name']}")
        loot = []
        for dr in spec.get("drops", []):
            if w.rng.random() < float(dr.get("chance", 0)) and (boss or dr["item"] not in self.d["bag"] or w.rng.random() < 0.3):
                info = self.give_item(dr["item"])
                if info:
                    loot.append(info)
        self.add_rep("realm", 40 if boss else 5)
        # 师门日常
        sd = self.d["sect_daily"]
        if sd.get("target") == eid and not sd.get("done"):
            sd["got"] += 1
            if sd["got"] >= sd["need"]:
                sd["done"] = True
                self.add_rep("sect", 120)
                if pg:
                    pg.add_xp(60, "师门任务")
                w.bus.send({"type": "myth_event", "kind": "sect_daily_done", "text": "师门任务完成（门派声望 +120）"})
        if boss:
            w.bus.send({"type": "myth_event", "kind": "boss_down", "name": spec["name"], "epithet": spec.get("epithet", "")})
            self.sim.track(f"boss:{eid}")
        self._trigger(f"defeat:{eid}")
        return {"ok": True, "lingyun": ly, "loot": loot, "total": self.d["lingyun"]}

    def death(self, pos) -> dict:
        lost = self.d["lingyun"] // 2
        self.d["lingyun"] -= lost
        try:
            p = [float(pos[0]), float(pos[1]), float(pos[2])]
        except (TypeError, ValueError, IndexError):
            p = [0.0, 0.0, 0.0]
        self.d["dropped"] = {"amount": lost, "pos": p} if lost > 0 else None
        return {"ok": True, "lost": lost, "dropped": self.d["dropped"]}

    def recover(self) -> dict:
        dr = self.d.get("dropped")
        if not dr:
            return {"ok": False}
        self.d["lingyun"] += int(dr["amount"])
        self.d["dropped"] = None
        return {"ok": True, "amount": dr["amount"], "total": self.d["lingyun"]}

    # ================================================================ 进出 / 选择 ====
    def realm_open(self) -> bool:
        h = clock.hour(self.world.t)
        return h >= 20.0 or h < 5.0

    def enter(self, on: bool) -> dict:
        if on and not self.realm_open():
            return {"ok": False, "error": "裂隙只在夜里（20:00 ~ 05:00）打开"}
        self.d["in_realm"] = bool(on)
        if on:
            self._trigger("enter_realm")
        return {"ok": True, "in_realm": self.d["in_realm"]}

    def scene_done(self) -> dict:
        ch = self._ch()
        if ch is None:
            return {"ok": False}
        if self.d["stage"] == "scene":
            self.d["stage"] = "choice" if ch.get("choice") else "objective"
            self._push_stage()
        elif self.d["stage"] == "end_scene":
            self._complete_chapter()
            if self.d["stage"] == "scene":
                self._push_stage()
        return {"ok": True, **self.state()}

    def choose_sect(self, sid: str) -> dict:
        s = self.sects.get(sid)
        if s is None or self.d["stage"] != "sect":
            return {"ok": False, "error": "现在不能拜师"}
        self.d["sect"] = sid
        self.d["rep"]["sect"] = 300
        w = self.world
        m = w.agents.get(s["master"])
        a = self.player
        if m and a:
            m.r(a.id).affinity = clamp(m.r(a.id).affinity + 10, -100, 100)
            m.memory.add(w.t, f"{a.name}拜我为师，入了{s['name']}", 9, "event", [a.id])
            m.bubble = {"text": s.get("greet", "")[:40], "kind": "say", "until": w.t + 10, "emotion": "开心"}
            m.touch()
        self.add_title(f"{s['name']}弟子")
        w.bus.send({"type": "myth_event", "kind": "sect", "sect": sid, "name": s["name"], "master": m.name if m else "",
                    "greet": s.get("greet", ""), "spell": s.get("spell", {})})
        self.d["stage"] = "scene"
        self._push_stage()
        return {"ok": True, **self.state()}

    def choose_end(self, cid: str) -> dict:
        ch = self._ch()
        if ch is None or self.d["stage"] != "choice":
            return {"ok": False}
        opt = next((o for o in ch.get("choice", []) if o["id"] == cid), None)
        if opt is None:
            return {"ok": False}
        self.d["ending"] = cid
        self.world.bus.send({"type": "myth_event", "kind": "ending", "choice": cid, "text": opt["ending"]})
        self._complete_chapter()
        return {"ok": True, **self.state()}

    def equip(self, iid: str) -> dict:
        it = self.items.get(iid)
        if it is None or iid not in self.d["bag"]:
            return {"ok": False, "error": "没有这件装备"}
        self.d["equip"][it["slot"]] = iid
        return {"ok": True, "stats": self.stats()}

    def stats(self) -> dict:
        s = {"atk": 0.0, "hp": 0.0, "poise_dmg": 0.0, "stamina": 0.0, "heal": 0.0, "fire": 0.0}
        for iid in self.d["equip"].values():
            it = self.items.get(iid or "")
            if it:
                for k, v in it.get("stats", {}).items():
                    s[k] = s.get(k, 0.0) + float(v)
        pg = self.sim.systems.get("progress")
        lvl = pg.d["level"] if pg else 1
        s["level"] = lvl
        s["hp_max"] = 100 + lvl * 8 + s["hp"]
        s["stamina_max"] = 100 + s["stamina"]
        return s

    # ================================================================ 每日 ====
    def on_hour(self) -> None:
        a = self.player
        if a is None or self.parked:
            return
        w = self.world
        day = w.day()
        sd = self.d["sect_daily"]
        if self.d.get("sect") and sd.get("day") != day:
            pool = [e for e in self.enemies.values() if e["kind"] == "minion"]
            if pool:
                e = pool[day % len(pool)]
                self.d["sect_daily"] = {"day": day, "target": e["id"], "name": e["name"], "need": 5, "got": 0, "done": False}
        # 月圆提示（第一次）
        h = clock.hour(w.t)
        if 20 <= h < 21 and self.d["chapter"] == 0 and self.d["stage"] in ("scene", "objective"):
            if self.d["stage"] == "scene":
                self._push_stage()
            w.bus.send({"type": "notification", "kind": "myth", "text": "🌕 今晚的月亮格外圆。广场那边……好像有光。"})

    # ================================================================ 标记 / 日志 ====
    def markers(self) -> dict:
        """居民头顶标记：main 金❗ / turnin 金❓ / sect 蓝❗ / adventure 橙❗。"""
        out: dict = {}
        ch = None if self.parked else self._ch()
        if ch is not None:
            first = next((x["who"] for x in ch.get("scene", []) if x["who"] != "narrator"), None)
            if self.d["stage"] == "scene" and first:
                out[first] = "main"
            if self.d["stage"] == "sect":
                for s in self.sects.values():
                    out[s["master"]] = "main"
            if self.d["stage"] == "end_scene" and first:
                out[first] = "turnin"
        sect = self.sects.get(self.d.get("sect") or "")
        if sect and self.d["sect_daily"].get("done") is False and self.d["sect_daily"].get("target"):
            out.setdefault(sect["master"], "sect")
        adv = getattr(self.sim, "adventure", None)
        if adv is not None:
            for c in adv.defs.values():
                g = c.get("giver")
                if g and c["id"] not in adv.d.get("done", {}):
                    out.setdefault(g, "adventure")
        # v19：星湾保卫战——林晓头顶粉色 ❗（下一潮可以开始）
        inv = getattr(self.sim, "invasion", None)
        if inv is not None and inv.next_wave() and "lin_xiao" in self.world.agents:
            out["lin_xiao"] = "invasion"
        words = getattr(self.sim, "words", None)
        if words is not None:
            for nid, q in words.d.get("quests", {}).items():
                if not q.get("solved"):
                    out.setdefault(nid, "heart")
        # v16：群像支线（可接 → side；需要交付 → turnin 覆盖）
        saga = getattr(self.sim, "saga", None)
        if saga is not None:
            for nid, k in saga.markers().items():
                if k == "turnin" or nid not in out:
                    out[nid] = k
        return out

    def journal(self) -> dict:
        items = []
        ch = None if self.parked else self._ch()
        obj = None if self.parked else self.objective()
        if ch and obj:
            items.append({"cat": "主线", "title": f"《山海录》{ch['title']}", "text": obj["text"], "color": "#f5cf6b"})
        sd = self.d["sect_daily"]
        if self.d.get("sect") and sd.get("target"):
            items.append({"cat": "师门", "title": f"{self.sects[self.d['sect']]['name']} · 日常降妖",
                          "text": f"在山海界击败{sd.get('name', '')} {sd['got']}/{sd['need']}" + ("（已完成）" if sd.get("done") else ""),
                          "color": "#5fb8d6"})
        adv = getattr(self.sim, "adventure", None)
        if adv is not None:
            for c in adv.available():
                if not c.get("done"):
                    items.append({"cat": "冒险", "title": c["title"], "text": f"委托人：{c['giver_name']}", "color": "#ef8e3c"})
        words = getattr(self.sim, "words", None)
        if words is not None:
            for q in words.quests_view():
                if not q["solved"]:
                    items.append({"cat": "心结", "title": f"{q['name']}：{q['title']}", "text": f"{q['hint']}（{q['progress']}%）",
                                  "color": "#f28fb0"})
        story = getattr(self.sim, "story", None)
        if story is not None:
            st = story.state()
            if st.get("objective"):
                items.append({"cat": "生活", "title": st.get("chapter", ""), "text": st["objective"].get("text", ""), "color": "#8fdcc0"})
        return {"items": items}

    # ================================================================ 状态 ====
    def state(self) -> dict:
        ch = self._ch()
        return {"chapter": ch["title"] if ch else "", "index": self.d["chapter"], "stage": self.d["stage"], "objective": self.objective(),
                "sect": self.d.get("sect"), "sect_name": (self.sects.get(self.d.get("sect") or "") or {}).get("name", ""),
                "title": self.d["title"], "titles": self.d["titles"], "lingyun": self.d["lingyun"], "dropped": self.d.get("dropped"),
                "rep": {k: {"value": v, "tier": self.rep_tier(v)} for k, v in self.d["rep"].items()},
                "awaken": {k: int(v) for k, v in self.d["awaken"].items()}, "equip": self.d["equip"],
                "bag": [self._item_info(i) for i in dict.fromkeys(self.d["bag"])], "stats": self.stats(),
                "realm_open": self.realm_open(), "in_realm": self.d["in_realm"], "ending": self.d.get("ending"),
                "sect_daily": self.d["sect_daily"]}

    def _item_info(self, iid: str) -> dict:
        it = self.items.get(iid, {})
        q = self.qualities.get(it.get("quality", "common"), {})
        return {"id": iid, "name": it.get("name", iid), "slot": it.get("slot", ""), "quality": it.get("quality", "common"),
                "color": q.get("color", "#ffffff"), "stats": it.get("stats", {}), "desc": it.get("desc", "")}

    # ================================================================ 协议 ====
    def command(self, client, msg):
        t = msg.get("type")
        if t == "myth_state":
            return {"ok": True, **self.state()}
        if t == "myth_enemies":
            sect = self.sects.get(self.d.get("sect") or "")
            return {"ok": True, "enemies": self.enemies, "bosses": self.bosses, "spell": sect.get("spell") if sect else None,
                    "passive": sect.get("passive") if sect else None, "stats": self.stats(), "qualities": self.qualities}
        if t == "myth_enter":
            return self.enter(bool(msg.get("realm", True)))
        if t == "myth_kill":
            return self.kill(str(msg.get("enemy", "")), float(msg.get("dur", 0) or 0))
        if t == "myth_death":
            return self.death(msg.get("pos"))
        if t == "myth_recover":
            return self.recover()
        if t == "myth_scene_done":
            return self.scene_done()
        if t == "myth_choose_sect":
            return self.choose_sect(str(msg.get("sect", "")))
        if t == "myth_choose_end":
            return self.choose_end(str(msg.get("choice", "")))
        if t == "myth_equip":
            return self.equip(str(msg.get("item", "")))
        if t == "myth_markers":
            return {"ok": True, "markers": self.markers()}
        if t == "myth_journal":
            return {"ok": True, **self.journal()}
        if t == "myth_start":
            if self.d["chapter"] == 0 and self.d["stage"] == "scene":
                self._push_stage()
            return {"ok": True, **self.state()}
        return None

    def view(self, name, args):
        if name == "state":
            return self.state()
        if name == "markers":
            return {"markers": self.markers()}
        if name == "journal":
            return self.journal()
        return None
