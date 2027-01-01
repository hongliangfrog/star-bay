"""星湾保卫战（v17）：外星入侵关卡、寻宝、武器与载具解锁、星核进阶、战报与剧情。

协议（客户端 → 服务器）
  inv_state                         → 已通关潮次、解锁、升级、星核、纪录、下一潮
  inv_start {wave, stars}           → 开始一潮：返回关卡规格（刷怪组 / Boss / 宝箱位置 / 武器库 / 载具 / 动员台词 / 难度倍率）
  inv_kill {sid, mon, n}            → 击杀校验（批量，每秒上限 / 怪物在本潮名单 / Boss 最短时长）→ 星核
  inv_chest {sid, i}                → 开宝箱（每个只能开一次、需要在关卡内）→ 星核 / 弹药 / 修理 / 传说改装
  inv_finish {sid, victory, time, saved, best_combo}  → 战报：评级、奖励、解锁、居民记忆与传话
  inv_upgrade {key}                 → 用星核升级（无金钱）
防作弊：击杀速率、Boss 最短时长、会话 1 小时有效、宝箱索引校验。经济守恒：只产出星核（非货币）/ 经验 / 声望 / 改装。
"""
from __future__ import annotations

import logging
import math
import random
import time
from pathlib import Path

import yaml

from ..core.system import System
from ..engine.util import clamp

log = logging.getLogger("town.invasion")

LEGEND_UPGRADES = {"pierce", "chain", "vehicle_dmg", "rifle_rate", "rifle_dmg"}


class InvasionSystem(System):
    id, order, version = "invasion", 90, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        d = Path(sim.content.dir) / "invasion"

        def ld(n):
            p = d / n
            return yaml.safe_load(p.read_text(encoding="utf-8")) if p.exists() else {}

        mon = ld("monsters.yaml")
        self.monsters: dict = mon.get("monsters", {})
        self.bosses: dict = mon.get("bosses", {})
        wv = ld("waves.yaml")
        self.waves: list = wv.get("waves", [])
        self.endless: dict = wv.get("endless", {})
        ars = ld("arsenal.yaml")
        self.weapons: dict = ars.get("weapons", {})
        self.vehicles: dict = ars.get("vehicles", {})
        self.upgrades: dict = ars.get("upgrades", {})
        self.d = {"cleared": [], "best": {}, "unlocks": ["rifle", "buggy"], "upg": {}, "stars": 0, "endless_best": 0, "runs": 0,
                  "parts": 0}
        self.sessions: dict[str, dict] = {}
        self.rng = random.Random((getattr(sim.cfg, "seed", None) or 0) + 1717)
        sim.invasion = self

    def save(self):
        return self.d

    def load(self, data, version):
        self.d.update(data or {})
        if "buggy" not in self.d["unlocks"]:          # v22：老存档补发突击赛车
            self.d["unlocks"].append("buggy")
        self.d.setdefault("parts", 0)

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 规格 ----
    def _wave(self, wid: str) -> dict | None:
        if wid == "endless":
            n = int(self.d.get("endless_best", 0)) + 1
            base = self.waves[0] if self.waves else {}
            pool = self.endless.get("pool", ["gnawer"])
            groups = [[self.rng.choice(pool), 8 + n * 2, i * 20] for i in range(3 + n // 2)]
            return {**base, "id": "endless", "title": f"无尽 · 第 {n} 潮", "groups": groups,
                    "boss": self.rng.choice(self.endless.get("bosses", ["devourer"])), "chests": 8,
                    "_scale": 1.0 + self.endless.get("scale_per_wave", 0.15) * n, "time": 600, "grades": [300, 420, 540]}
        return next((w for w in self.waves if w["id"] == wid), None)

    def next_wave(self) -> str | None:
        for w in self.waves:
            if w["id"] not in self.d["cleared"]:
                return w["id"]
        return "endless" if "endless" in self.d["unlocks"] else None

    def available(self, wid: str) -> bool:
        if wid == "endless":
            return "endless" in self.d["unlocks"]
        for w in self.waves:
            if w["id"] == wid:
                return True
            if w["id"] not in self.d["cleared"]:
                return False
        return False

    def upg_level(self, key: str) -> int:
        return int(self.d["upg"].get(key, 0))

    def mult(self, key: str) -> float:
        u = self.upgrades.get(key, {})
        return 1.0 + float(u.get("per", 0)) * self.upg_level(key)

    def _fmt(self, s: str) -> str:
        a = self.player
        return str(s).replace("{player}", a.name if a else "你")

    # ------------------------------------------------------------ 开始 ----
    def start(self, wid: str, stars: int = 1) -> dict:
        a = self.player
        if a is None:
            return {"ok": False, "error": "没有主人公"}
        wid = wid or self.next_wave() or ""
        if not self.available(wid):
            return {"ok": False, "error": "先守住前面的防线"}
        w = self._wave(wid)
        if not w:
            return {"ok": False, "error": "没有这一潮"}
        stars = int(clamp(int(stars or 1), 1, 5))
        scale = float(w.get("_scale", 1.0)) * (1.0 + (stars - 1) * 0.25)
        sid = f"inv{int(time.time() * 1000) % 100_000_000}"
        cx, cz = w["area"]["center"]
        rad = float(w["area"]["radius"])
        chests = []
        n = int(w.get("chests", 6))
        for i in range(n + 1):
            ang = self.rng.uniform(0, math.tau)
            r = self.rng.uniform(rad * 0.3, rad * 1.1)
            kind = "legend" if i == n else self.rng.choice(["star", "star", "ammo", "repair", "star"])
            chests.append({"i": i, "pos": [round(cx + math.cos(ang) * r, 1), round(cz + math.sin(ang) * r, 1)], "kind": kind})
        allowed = {}
        for g in w.get("groups", []):
            allowed[g[0]] = allowed.get(g[0], 0) + int(g[1])
        self.sessions[sid] = {"t0": time.monotonic(), "wave": wid, "stars": stars, "scale": scale, "allowed": allowed, "killed": {},
                              "boss": w.get("boss"), "boss_dead": False, "chests": {c["i"]: c for c in chests}, "opened": [],
                              "star_earned": 0, "kill_window": []}
        self.d["runs"] += 1
        self.sim.track("invasion_start")
        # 天气：入侵时变成暴风雨（气氛）
        try:
            self.sim.events.set_weather("storm", 1.0)
        except Exception:
            pass
        mons = {k: {**v, "hp": v["hp"] * scale, "dmg": v["dmg"] * (0.8 + scale * 0.2)} for k, v in self.monsters.items()}
        boss = None
        if w.get("boss") and w["boss"] in self.bosses:
            b = self.bosses[w["boss"]]
            boss = {**b, "id": w["boss"], "hp": b["hp"] * scale, "dmg": b["dmg"] * (0.8 + scale * 0.2)}
        hero = w.get("hero") or {}
        out = {"ok": True, "sid": sid, "wave": {"id": wid, "title": w["title"], "area": w["area"], "groups": w["groups"], "time": w.get("time", 600),
                                                "bonus": w.get("bonus"),
                                                "grades": w.get("grades", [300, 420, 540]), "weapons": w.get("weapons", ["rifle"]),
                                                "vehicles": [v for v in w.get("vehicles", []) if v in self.d["unlocks"] or v in w.get("vehicles", [])]},
               "monsters": mons, "boss": boss, "chests": chests, "stars": stars, "scale": round(scale, 2),
               "rally": [self._fmt(x) for x in w.get("rally", [])],
               "hero": {"who": hero.get("who"), "line": self._fmt(hero.get("line", ""))},
               "arsenal": self._arsenal(), "state": self.state()}
        self._llm_rally(sid, w)
        return out

    def _arsenal(self) -> dict:
        ws = {}
        for k, v in self.weapons.items():
            m = self.mult(f"{k}_dmg")
            ws[k] = {**v, "dmg": round(float(v["dmg"]) * m, 1),
                     "rate": round(float(v.get("rate", 1)) * (self.mult("rifle_rate") if k == "rifle" else 1.0), 2),
                     "pierce": self.upg_level("pierce") > 0 and k == "rifle", "chain": self.upg_level("chain") * 0.1}
        vs = {}
        for k, v in self.vehicles.items():
            vs[k] = {**v, "hp": round(float(v["hp"]) * self.mult("vehicle_armor")), "dmg_mult": round(self.mult("vehicle_dmg"), 2),
                     "unlocked": k in self.d["unlocks"]}
        return {"weapons": ws, "vehicles": vs, "pilot_hp": round(100 * self.mult("pilot_hp")), "pilot_speed": round(self.mult("pilot_speed"), 2)}

    def _llm_rally(self, sid: str, w: dict) -> None:
        sim = self.sim
        lin = self.world.agents.get("lin_xiao")
        if lin is None or not sim.director.enabled() or not sim.llm.player_available():
            return
        a = self.player

        async def run():
            sys, user = sim.prompts.render(
                "life_writer", task=f"外星怪兽（虚噬族）正在入侵星湾镇，这是「{w['title']}」。你是镇长兼守备队长，在广场上做一段 3 句的战前动员，"
                                    f"要有画面感、有力量、有星湾的人情味，最后一句对主人公说。",
                persona=sim.persona(lin), relation=sim.rel_desc(lin, a) if a else "", memories="- 无", player=a.name if a else "",
                format='{"lines": ["林晓：……", "林晓：……", "林晓：……"]}')
            d = await sim.llm.chat_json(sys, user, "small", 300, 0.85, priority=True,
                                        validate=lambda x: isinstance(x.get("lines"), list) and len(x["lines"]) >= 2)
            if d and sid in self.sessions:
                self.world.bus.send({"type": "inv_rally", "sid": sid, "lines": [str(x)[:60] for x in d["lines"][:4]]})

        sim._spawn(run())

    # ------------------------------------------------------------ 击杀 / 宝箱 ----
    def _sess(self, sid: str) -> dict | None:
        s = self.sessions.get(sid)
        if s and time.monotonic() - s["t0"] > 3600:
            self.sessions.pop(sid, None)
            return None
        return s

    def kill(self, sid: str, mon: str, n: int = 1) -> dict:
        s = self._sess(sid)
        if s is None:
            return {"ok": False, "error": "会话无效"}
        n = max(1, int(n or 1))          # 先不截断：超大批量要被下面的速率校验拒绝，而不是悄悄截成 20
        now = time.monotonic()
        if mon == s["boss"]:
            b = self.bosses.get(mon, {})
            if now - s["t0"] < float(b.get("min_kill_s", 20)):
                return {"ok": False, "error": "Boss 击杀过快"}
            s["boss_dead"] = True
            gain = int(b.get("star", 50) * (1 + (s["stars"] - 1) * 0.3))
            s["star_earned"] += gain
            self.sim.track(f"inv_boss:{mon}")
            return {"ok": True, "star": gain, "boss": True}
        m = self.monsters.get(mon)
        if m is None:
            return {"ok": False, "error": "未知怪物"}
        # 本潮名单外的怪：只允许 Boss 召唤物（gnawer / wasp）且本潮有 Boss 时才接受（原先名单外 cap = 6 可被刷）
        if mon not in s["allowed"] and not (s.get("boss") and mon in ("gnawer", "wasp")):
            return {"ok": False, "error": "不在本潮"}
        s["kill_window"] = [t for t in s["kill_window"] if now - t < 1.0]
        if len(s["kill_window"]) + n > 25:           # 爆炸可以一次炸死一群，但每秒不超过 25 只
            return {"ok": False, "error": "击杀过快"}
        cap = int(s["allowed"].get(mon, 0) * 1.5) + 6   # 允许一定的额外刷新（无尽 / 分裂）
        if s["killed"].get(mon, 0) + n > cap:
            return {"ok": False, "error": "超出本潮数量"}
        s["kill_window"].extend([now] * n)
        s["killed"][mon] = s["killed"].get(mon, 0) + n
        gain = int(m.get("star", 1)) * n
        s["star_earned"] += gain
        pg = self.sim.systems.get("progress")
        if pg:
            pg.add_xp(int(m.get("xp", 2)) * n, f"击退{m['name']}")
        return {"ok": True, "star": gain}

    def chest(self, sid: str, i: int) -> dict:
        s = self._sess(sid)
        if s is None:
            return {"ok": False}
        i = int(i)
        c = s["chests"].get(i)
        if c is None or i in s["opened"]:
            return {"ok": False, "error": "箱子已经空了"}
        s["opened"].append(i)
        kind = c["kind"]
        out = {"ok": True, "kind": kind}
        if kind == "star":
            g = self.rng.randint(8, 20) * s["stars"]
            s["star_earned"] += g
            out["star"] = g
        elif kind == "ammo":
            out["ammo"] = True
        elif kind == "repair":
            out["repair"] = 0.5
        elif kind == "legend":
            w = self._wave(s["wave"]) or {}
            lg = w.get("legend") or {"upgrade": "rifle_dmg", "name": "星海碎片"}
            key = lg["upgrade"]
            u = self.upgrades.get(key, {})
            if self.upg_level(key) < int(u.get("max", 5)):
                self.d["upg"][key] = self.upg_level(key) + 1
                out["upgrade"] = {"key": key, "name": lg["name"], "level": self.d["upg"][key]}
            else:
                g = 60 * s["stars"]
                s["star_earned"] += g
                out["star"] = g
            out["arsenal"] = self._arsenal()
        return out

    # ------------------------------------------------------------ 结算 ----
    def finish(self, sid: str, victory: bool, used: float, saved: int = 0, best_combo: int = 0, bonus: int = 0) -> dict:
        s = self.sessions.pop(sid, None)
        a = self.player
        if s is None or a is None:
            return {"ok": False, "error": "会话无效"}
        w = self._wave(s["wave"]) or {}
        real = time.monotonic() - s["t0"]
        try:
            used = max(float(used), min(real, float(used) + 5.0))
        except (TypeError, ValueError):
            used = real
        if w.get("boss") and not s["boss_dead"]:
            victory = False
        self.d["stars"] += s["star_earned"]
        out = {"ok": True, "victory": bool(victory), "wave": s["wave"], "title": w.get("title", ""), "used": round(used, 1),
               "star": s["star_earned"], "kills": sum(s["killed"].values()), "saved": int(saved), "combo": int(best_combo), "unlocked": []}
        w_ = self.world
        if not victory:
            out["grade"] = "F"
            out["lines"] = ["林晓：撤！先撤回灯塔……我们还会回来的。"]
            return out
        gs = w.get("grades", [300, 420, 540])
        grade = "S" if used <= gs[0] else "A" if used <= gs[1] else "B" if used <= gs[2] else "C"
        if s["stars"] >= 4 and grade in ("A", "B"):
            grade = {"A": "S", "B": "A"}[grade]
        out["grade"] = grade
        first = s["wave"] not in self.d["cleared"]
        if s["wave"] == "endless":
            self.d["endless_best"] = int(self.d.get("endless_best", 0)) + 1
        elif first:
            self.d["cleared"].append(s["wave"])
        best = self.d["best"].get(s["wave"])
        if best is None or used < float(best.get("time", 1e9)):
            self.d["best"][s["wave"]] = {"time": round(used, 1), "grade": grade, "stars": s["stars"]}
            out["record"] = True
        for u in (w.get("unlock") or []) if first else []:
            if u not in self.d["unlocks"]:
                self.d["unlocks"].append(u)
                out["unlocked"].append(u)
        if first and "shotgun" not in self.d["unlocks"] and s["wave"] == "w1":
            self.d["unlocks"].append("shotgun")
        pg = self.sim.systems.get("progress")
        xp = int({"S": 400, "A": 300, "B": 220, "C": 150}[grade] * (1.0 if first else 0.4))
        if pg:
            pg.add_xp(xp, f"保卫战：{w.get('title', '')}")
        out["xp"] = xp
        # 居民记忆 + 传话：你在保卫战里的表现成为全城话题
        hero = (w.get("hero") or {}).get("who")
        words = getattr(self.sim, "words", None)
        for nid in ("lin_xiao", hero):
            n = w_.agents.get(nid or "")
            if n:
                n.memory.add(w_.t, f"{a.name}在「{w.get('title', '')}」中守住了星湾（{grade} 级）", 8, "event", [a.id])
                rl = n.r(a.id)
                rl.affinity = clamp(rl.affinity + 6, -100, 100)
                rl.trust = clamp(rl.trust + 6, 0, 100)
                if words is not None and grade in ("S", "A"):
                    fr = words._friends(n, 1)
                    if fr:
                        words._relay(n, fr[0], a, f"一个人扛住了{w.get('title', '入侵')}")
        life = self.sim.systems.get("life")
        if life:
            life.add(a, "achievement", w.get("title", "保卫战"))
        self.sim.track(f"invasion_clear:{s['wave']}")
        if self.sim.player_sys:
            self.sim.player_sys.log(f"守住了「{w.get('title', '')}」（{grade} 级，{used:.0f} 秒）")
        out["lines"] = [self._fmt(x) for x in w.get("outro", [])]
        # v19：关卡专属目标
        bn = w.get("bonus")
        if bn and int(bonus or 0) >= int(bn.get("count", 1)):
            g = int(bn.get("star", 50)) * s["stars"]
            self.d["stars"] += g
            out["bonus"] = {"text": bn["text"], "star": g}
        # v19：战后受损 → 居民重建
        if s["wave"] != "endless":
            out["damaged"] = self._damage_city(w)
        out["state"] = self.state()
        return out

    # ------------------------------------------------------------ v19：战后受损与重建 ----
    def _damage_city(self, w: dict) -> list:
        """在战场附近选 1~3 栋营业中的建筑标记受损：暂停营业、客户端显示冒烟 / 焦黑；每天居民推进修复，3 天后恢复。"""
        wd = self.world
        cx, cz = w["area"]["center"]
        rad = float(w["area"]["radius"]) * 1.4
        cands = [b for b in wd.buildings.values() if b.status == "open" and b.kind not in ("park", "plaza", "house", "villa", "apartment")
                 and (b.x - cx) ** 2 + (b.z - cz) ** 2 < rad * rad]
        self.rng.shuffle(cands)
        out = []
        for b in cands[: self.rng.randint(1, 3)]:
            b.ext["inv_damage"] = {"day": wd.day(), "days": 3, "progress": 0.0}
            b.status = "closed"
            wd.bus.send({"type": "building", "building": b.to_dict()})
            out.append({"id": b.id, "name": b.name})
        if out:
            self.d.setdefault("repairs", []).extend([x["id"] for x in out])
            names = "、".join(x["name"] for x in out)
            wd.bus.emit("invasion", f"{names}在保卫战中受损，居民们自发组织了重建", [], 6)
        return out

    def on_day(self) -> None:
        wd = self.world
        left = []
        for bid in self.d.get("repairs", []):
            b = wd.buildings.get(bid)
            dm = b.ext.get("inv_damage") if b else None
            if not dm:
                continue
            # 按整数天计数，避免 1/3 累加的浮点误差（0.999 永远到不了 1.0）
            dm["done_days"] = int(dm.get("done_days", 0)) + 1
            need = max(1, int(dm.get("days", 3)))
            dm["progress"] = round(min(1.0, dm["done_days"] / need), 3)
            if dm["done_days"] >= need:
                b.ext.pop("inv_damage", None)
                b.status = "open"
                for nid in ("lin_xiao", "wang_jianguo", "su_qing"):
                    n = wd.agents.get(nid)
                    if n:
                        n.memory.add(wd.t, f"保卫战后，大家一起把{b.name}修好了", 5, "event")
                wd.bus.emit("invasion", f"{b.name}重建完成，重新开张了！", [], 5)
            else:
                left.append(bid)
            wd.bus.send({"type": "building", "building": b.to_dict()})
        self.d["repairs"] = left

    def upgrade(self, key: str) -> dict:
        u = self.upgrades.get(key)
        if u is None:
            return {"ok": False, "error": "没有这项升级"}
        lv = self.upg_level(key)
        if lv >= int(u.get("max", 5)):
            return {"ok": False, "error": "已经满级"}
        cost = int(u.get("base", 20)) * (lv + 1)
        if self.d["stars"] < cost:
            return {"ok": False, "error": f"星核不足（需要 {cost}）"}
        self.d["stars"] -= cost
        self.d["upg"][key] = lv + 1
        return {"ok": True, "key": key, "level": lv + 1, "state": self.state(), "arsenal": self._arsenal()}

    # ------------------------------------------------------------ 视图 ----
    def state(self) -> dict:
        ups = []
        for k, u in self.upgrades.items():
            lv = self.upg_level(k)
            ups.append({"key": k, "name": u["name"], "level": lv, "max": int(u.get("max", 5)),
                        "cost": int(u.get("base", 20)) * (lv + 1) if lv < int(u.get("max", 5)) else None})
        waves = [{"id": w["id"], "title": w["title"], "cleared": w["id"] in self.d["cleared"], "open": self.available(w["id"]),
                  "best": self.d["best"].get(w["id"])} for w in self.waves]
        if "endless" in self.d["unlocks"]:
            waves.append({"id": "endless", "title": f"无尽模式（最佳 {self.d.get('endless_best', 0)} 潮）", "cleared": False, "open": True,
                          "best": self.d["best"].get("endless")})
        return {"stars": self.d["stars"], "unlocks": self.d["unlocks"], "upgrades": ups, "waves": waves, "next": self.next_wave()}

    def command(self, client, msg):
        t = msg.get("type")
        if t == "inv_state":
            return {"ok": True, **self.state()}
        if t == "inv_start":
            return self.start(str(msg.get("wave", "")), int(msg.get("stars", 1) or 1))
        if t == "inv_kill":
            return self.kill(str(msg.get("sid", "")), str(msg.get("mon", "")), int(msg.get("n", 1) or 1))
        if t == "inv_chest":
            return self.chest(str(msg.get("sid", "")), int(msg.get("i", -1)))
        if t == "inv_finish":
            return self.finish(str(msg.get("sid", "")), bool(msg.get("victory", False)), msg.get("time", 0),
                               int(msg.get("saved", 0) or 0), int(msg.get("best_combo", 0) or 0), int(msg.get("bonus", 0) or 0))
        if t == "inv_upgrade":
            return self.upgrade(str(msg.get("key", "")))
        if t == "inv_part":
            return self.part(str(msg.get("sid", "")), str(msg.get("mon", "")))
        if t == "inv_feed":
            return self.feed(str(msg.get("sid", "")), str(msg.get("kind", "")), str(msg.get("text", "")), msg.get("npc"))
        return None

    # ------------------------------------------------------------ v22：部位破坏 / 战场播报 ----
    def part(self, sid: str, mon: str) -> dict:
        """撞断尾巴 → 升级素材（换算成星核 + 累计素材数）。每潮上限 = 本潮小怪总数 / 4 + 3，防刷。"""
        s = self._sess(sid)
        if s is None or mon not in s["allowed"]:
            return {"ok": False, "error": "会话无效"}
        cap = sum(s["allowed"].values()) // 4 + 3
        if s.get("parts", 0) >= cap:
            return {"ok": False, "error": "素材已达上限"}
        s["parts"] = s.get("parts", 0) + 1
        gain = 5 * s["stars"]
        s["star_earned"] += gain
        self.d["parts"] = int(self.d.get("parts", 0)) + 1
        return {"ok": True, "star": gain, "parts": self.d["parts"]}

    def feed(self, sid: str, kind: str, text: str, npc=None) -> dict:
        """战场动态 → 全城事件流（镇圈 / 新闻 / 编年史都能看到）。每会话每 3 秒最多 1 条。"""
        s = self._sess(sid)
        if s is None:
            return {"ok": False}
        now = time.monotonic()
        if now - s.get("feed_t", 0.0) < 3.0:
            return {"ok": False, "error": "过快"}
        s["feed_t"] = now
        kind = kind if kind in ("aggro", "panic", "hunt", "blood_moon", "stun", "part") else "aggro"
        text = str(text).strip()[:80]
        if not text:
            return {"ok": False}
        w = self.world
        actors = [npc] if isinstance(npc, str) and npc in w.agents else []
        imp = 6 if kind in ("blood_moon",) else 4
        w.bus.emit("invasion_feed", text, actors, imp, kind=kind)
        for a in actors:
            n = w.agents[a]
            n.memory.add(w.t, text, 5 if kind in ("panic", "hunt") else 4, "event")
            if kind == "panic":
                n.emotion["valence"] = clamp(n.emotion.get("valence", 0) - 0.2, -1, 1)
        return {"ok": True}

    def view(self, name, args):
        if name == "state":
            return self.state()
        return None
