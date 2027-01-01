"""剧情引擎（v7）：数据驱动、可扩展、可替换。

剧情文件：content/story/<id>.yaml；world.yaml 的 story: <id> 指定当前使用的剧情（换文件 = 换剧情）。
结构：{id, title, cast: {角色键: {name, agent?, look?}}, chapters: [{id, title, hints: {agent_id: 文本}, steps: [...]}]}
步骤类型：
  message   {from, text}                      手机消息
  scene     {lines: [{who, text}], title?}     电影化对白（who: narrator / player / 角色键 / 居民 id）
  objective {text, trigger, count?, at?}       目标（复用成长系统触发器；at 限定建筑 / 片区）
            额外触发器：goto(到达 at)、enter(进入 at)、talk_to(和 who 说话)、petition、donate、build_done、ride、prop:<家具>
  choice    {text, options: [{label, set?, goto?}]}  分支：set 写入 flag，goto 跳到本章的步骤 id
  reward    {xp?, money?, item?}
  give      {house?, car?, item?}              赠送房产（住进去并成为业主）/ 车辆 / 物品
  wait      {minutes}                          等待游戏时间
  任何步骤可带 if: flag / unless: flag / id: 步骤名
AI 结合：章节 hints 注入对应居民的大模型提示词（role_hint），居民会以自己的方式谈论剧情。
"""
from __future__ import annotations

import logging

import yaml

from ..core.system import System
from ..engine.util import dist

log = logging.getLogger("town.story")


class StorySystem(System):
    id, order, version = "story", 97, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.data: dict = {}
        self.d: dict = {"story": None, "chapter": 0, "step": 0, "flags": {}, "progress": 0, "done": False, "wait_until": 0.0,
                        "scene_open": False, "log": []}
        self._load_story()
        sim.story = self

    # ------------------------------------------------------------ 加载 ----
    def _load_story(self) -> None:
        sid = self.sim.content.world_cfg.get("story", "starbay_main")
        p = self.sim.content.dir / "story" / f"{sid}.yaml"
        if p.exists():
            self.data = yaml.safe_load(p.read_text(encoding="utf-8")) or {}
        self.data.setdefault("id", sid)
        # v58：《星湾 2056》第 4~26 章追加在主线之后（剧情 id 不变 → 旧存档继续往下走）
        feats0 = self.sim.content.world_cfg.get("features") or {}
        sp = self.sim.content.dir / "story" / "starbay_2056.yaml"
        if sid == "starbay_main" and feats0.get("saga_2056", True) and sp.exists():
            ext = yaml.safe_load(sp.read_text(encoding="utf-8")) or {}
            self.data["chapters"] = list(self.data.get("chapters", [])) + list(ext.get("chapters", []))
            self.data["cast"] = {**(ext.get("cast") or {}), **(self.data.get("cast") or {})}
            self.data["title"] = ext.get("title", self.data.get("title"))
        # v11：手写序章（features.intro）插在主线之前；cast 合并（主线优先）
        feats = self.sim.content.world_cfg.get("features") or {}
        pp = self.sim.content.dir / "story" / "prologue.yaml"
        if feats.get("intro", True) and pp.exists():
            pro = yaml.safe_load(pp.read_text(encoding="utf-8")) or {}
            self.data["chapters"] = list(pro.get("chapters", [])) + list(self.data.get("chapters", []))
            self.data["cast"] = {**(pro.get("cast") or {}), **(self.data.get("cast") or {})}

    def save(self):
        return self.d

    def on_load(self):
        # 旧存档里已有主人公、但还没开始剧情：自动开始
        if self.player is not None and not self.d.get("story"):
            self.advance()

    def load(self, data, version):
        self.d.update(data or {})
        # v11：旧存档没有序章。已开始主线的存档，把章节序号顺延（跳过序章），避免错位
        n_pro = sum(1 for c in self._chapters() if str(c.get("id", "")) == "ch0")
        if n_pro and not self.d.get("v11_prologue"):
            if self.d.get("story") and (self.d.get("chapter", 0) > 0 or self.d.get("step", 0) > 0 or self.d.get("done")):
                self.d["chapter"] = int(self.d.get("chapter", 0)) + n_pro
        self.d["v11_prologue"] = True
        # v58：已通关旧三章的存档 → 解除完结，继续《星湾 2056》新章节
        if self.d.get("done") and int(self.d.get("chapter", 0)) < len(self._chapters()):
            self.d["done"] = False
            self.d["step"] = 0
            self.d["progress"] = 0
        if self.d.get("story") not in (None, self.data.get("id")):
            # 换了剧情文件：从头开始
            self.d.update({"story": self.data.get("id"), "chapter": 0, "step": 0, "flags": {}, "progress": 0, "done": False})

    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    # ------------------------------------------------------------ 当前步骤 ----
    def _chapters(self) -> list:
        return self.data.get("chapters", [])

    def _chapter(self) -> dict | None:
        ch = self._chapters()
        return ch[self.d["chapter"]] if self.d["chapter"] < len(ch) else None

    def _step(self) -> dict | None:
        ch = self._chapter()
        if ch is None:
            return None
        steps = ch.get("steps", [])
        return steps[self.d["step"]] if self.d["step"] < len(steps) else None

    def _cond(self, st: dict) -> bool:
        f = self.d["flags"]
        if st.get("if") and not f.get(st["if"]):
            return False
        if st.get("unless") and f.get(st["unless"]):
            return False
        return True

    def _name(self, who: str) -> str:
        cast = self.data.get("cast", {})
        if who == "narrator":
            return ""
        if who == "player":
            return self.player.name if self.player else "我"
        if who in cast:
            c = cast[who]
            ag = self.world.agents.get(c.get("agent", ""))
            return ag.name if ag else c.get("name", who)
        return self.world.name_of(who) if who in self.world.agents else who

    def _fmt(self, text: str) -> str:
        a = self.player
        return str(text).replace("{player}", a.name if a else "你")

    # ------------------------------------------------------------ 推进 ----
    def advance(self) -> None:
        """执行当前步骤；即时步骤直接完成并继续，直到遇到需要等待的步骤。"""
        a = self.player
        if a is None or self.d["done"]:
            return
        self.d["story"] = self.data.get("id")
        for _ in range(40):
            ch = self._chapter()
            if ch is None:
                self.d["done"] = True
                self._push({"kind": "end", "title": self.data.get("title", "")})
                self.sim.player_sys.log(f"剧情《{self.data.get('title', '')}》完结")
                return
            st = self._step()
            if st is None:
                self.d["chapter"] += 1
                self.d["step"] = 0
                self.d["progress"] = 0
                nxt = self._chapter()
                self._push({"kind": "chapter_done", "title": ch.get("title", "")})
                if nxt:
                    self._push({"kind": "chapter", "title": nxt.get("title", ""), "index": self.d["chapter"] + 1})
                continue
            if not self._cond(st):
                self.d["step"] += 1
                continue
            t = st.get("type", "objective")
            if t == "message":
                ps = self.sim.player_sys
                who = st.get("from", "narrator")
                ag = self.world.agents.get(self.data.get("cast", {}).get(who, {}).get("agent", who))
                ps.message(ag, a, self._fmt(st["text"]), sender_name=None if ag else self._name(who) or "未知号码")
                self.d["step"] += 1
                continue
            if t == "reward":
                pg = self.sim.systems.get("progress")
                if pg:
                    pg._reward({"xp": st.get("xp", 0), "money": st.get("money", 0)}, "剧情奖励")
                if st.get("item"):
                    inv = self.sim.systems.get("inventory")
                    if inv:
                        inv.add(a, st["item"])
                self.d["step"] += 1
                continue
            if t == "give":
                self._give(st)
                self.d["step"] += 1
                continue
            if t == "flag":
                # v57：直接写入剧情标记（线索 / 结局倾向），供后续 if / unless / 辩论证据使用
                for fl in ([st["set"]] if isinstance(st.get("set"), str) else list(st.get("set") or [])):
                    self.d["flags"][str(fl)] = True
                self.d["step"] += 1
                continue
            if t == "title":
                # v58：章节内的大标题卡（不等待）
                self._push({"kind": "chapter", "title": self._fmt(st.get("text", "")), "index": self.d["chapter"] + 1})
                self.d["step"] += 1
                continue
            if t == "wait":
                if not self.d.get("wait_until"):
                    self.d["wait_until"] = self.world.t + float(st.get("minutes", 60))
                if self.world.t >= self.d["wait_until"]:
                    self.d["wait_until"] = 0.0
                    self.d["step"] += 1
                    continue
                self._push_state()
                return
            if t == "scene":
                if not self.d.get("scene_open"):
                    self.d["scene_open"] = True
                    self._push({"kind": "scene", "title": st.get("title", ch.get("title", "")),
                                "lines": [{"who": self._name(x.get("who", "narrator")), "role": x.get("who", "narrator"), "text": self._fmt(x["text"])}
                                          for x in st.get("lines", [])]})
                self._push_state()
                return
            if t == "choice":
                self._push({"kind": "choice", "text": self._fmt(st.get("text", "")),
                            "options": [{"i": i, "label": o["label"]} for i, o in enumerate(st.get("options", []))]})
                self._push_state()
                return
            # objective
            self._push_state()
            return

    def _goto(self, sid: str) -> None:
        ch = self._chapter()
        for i, s in enumerate((ch or {}).get("steps", [])):
            if s.get("id") == sid:
                self.d["step"] = i
                return
        self.d["step"] += 1

    def _give(self, st: dict) -> None:
        w = self.world
        a = self.player
        h = st.get("house")
        if h and h in w.buildings:
            b = w.buildings[h]
            b.owner = a.id
            a.home = h
            hs = self.sim.systems.get("household")
            if hs:
                grp = hs.of(a.id)
                for m in (hs.members(grp) if grp else []):
                    m.home = h
            w.bus.send({"type": "building", "building": b.to_dict()})
            self.sim.player_sys.log(f"获得房产：{b.name}")
        if st.get("car"):
            vs = self.sim.systems.get("vehicle")
            if vs and not vs.car_of(a.id):
                car = vs.give_car(a, st["car"], st.get("color"), free=True)
                if car and h and h in w.buildings:
                    b = w.buildings[h]
                    car["pos"] = [b.door[0] + 6, b.door[1] + 4]
                    car["parked_at"] = h
                    w.bus.send({"type": "vehicle", "car": car})
        if st.get("item"):
            inv = self.sim.systems.get("inventory")
            if inv:
                inv.add(a, st["item"])

    # ------------------------------------------------------------ 触发 ----
    def on_track(self, trigger: str, n: float, ctx: dict) -> None:
        st = self._step()
        if st is None or st.get("type", "objective") != "objective" or self.d["done"]:
            return
        want = str(st.get("trigger", ""))
        from .progress import _match

        ok = _match(want, trigger) if want not in ("goto", "enter", "talk_to") else trigger == want
        if not ok:
            return
        at = st.get("at")
        if at and trigger in ("enter", "talk_to"):
            if trigger == "enter" and ctx.get("bid") != at:
                return
        if trigger == "talk_to":
            cast = self.data.get("cast", {})
            target = cast.get(st.get("who", ""), {}).get("agent", st.get("who"))
            if ctx.get("npc") != target:
                return
        self.d["progress"] += n
        if self.d["progress"] >= float(st.get("count", 1)):
            self._complete_objective(st)
        else:
            self._push_state()

    def _complete_objective(self, st: dict) -> None:
        self.d["progress"] = 0
        self.d["step"] += 1
        self._push({"kind": "objective_done", "text": self._fmt(st.get("text", ""))})
        self.advance()

    def on_hour(self):
        a = self.player
        if a is None:
            return
        st = self._step()
        if st and st.get("type") == "wait":
            self.advance()
        # goto 目标：到达地点附近
        if st and st.get("type", "objective") == "objective" and st.get("trigger") == "goto":
            self._check_goto(st)

    def check_pos(self) -> None:
        st = self._step()
        if st and st.get("type", "objective") == "objective" and st.get("trigger") == "goto":
            self._check_goto(st)

    def _check_goto(self, st: dict) -> None:
        a = self.player
        b = self.world.buildings.get(st.get("at", ""))
        if a and b and (dist(a.pos, b.door) < 18 or a.place == b.id):
            self._complete_objective(st)

    # ------------------------------------------------------------ 推送 ----
    def _push(self, ev: dict) -> None:
        self.d["log"].append({"t": self.world.t, **{k: v for k, v in ev.items() if k in ("kind", "title", "text")}})
        self.d["log"] = self.d["log"][-50:]
        self.world.bus.send({"type": "story_event", **ev})

    def state(self) -> dict:
        ch = self._chapter()
        st = self._step()
        obj = None
        if st and st.get("type", "objective") == "objective":
            b = self.world.buildings.get(st.get("at", ""))
            obj = {"text": self._fmt(st.get("text", "")), "progress": round(self.d["progress"]), "count": int(st.get("count", 1)),
                   "trigger": str(st.get("trigger", "")), "piece": st.get("piece"),      # v45：客户端剧情导演据此布置关卡
                   "flags": dict(self.d.get("flags", {})),
                   "at": st.get("at"), "pos": list(b.door) if b else None, "place": b.name if b else ""}
            # 1.2：「找某人聊聊」也给目标人物（试玩：只有建筑目标有金色光柱，新玩家不知道王建国在哪）
            if st.get("trigger") == "talk_to" and not b:
                cast = self.data.get("cast", {})
                nid = cast.get(st.get("who", ""), {}).get("agent", st.get("who"))
                ag = self.world.agents.get(nid) if nid else None
                if ag is not None:
                    obj.update({"npc": ag.id, "pos": list(ag.pos), "place": ag.name})
        elif st and st.get("type") == "wait":
            obj = {"text": self._fmt(st.get("text", "等待一段时间……")), "progress": 0, "count": 1}
        return {"story": self.data.get("title", ""), "chapter": ch.get("title", "") if ch else "", "index": self.d["chapter"] + 1,
                "total": len(self._chapters()), "objective": obj, "done": self.d["done"]}

    def _push_state(self) -> None:
        self.world.bus.send({"type": "story_state", **self.state()})

    # ------------------------------------------------------------ AI 提示 ----
    def hint_for(self, agent_id: str) -> str:
        ch = self._chapter()
        if not ch:
            return ""
        h = (ch.get("hints") or {}).get(agent_id)
        return f"【当前剧情背景】{self._fmt(h)}" if h else ""

    # ------------------------------------------------------------ 协议 ----
    def view(self, name, args):
        if name == "state":
            return self.state()
        return None

    def command(self, client, msg):
        t = msg.get("type")
        if t == "story_start":
            self.advance()
            return {"ok": True, **self.state()}
        if t == "debug_track":
            # 1.2 自动试玩（tools/playtest.sh）：UI 还走不通的目标直接记一次触发。只在 TOWN_DEBUG=1 时可用。
            import os
            if os.getenv("TOWN_DEBUG") != "1":
                return {"ok": False, "error": "debug 未开启"}
            self.sim.track(str(msg.get("trigger", "")), 1, **(msg.get("ctx") or {}))
            return {"ok": True, **self.state()}
        if t == "story_scene_done":
            st = self._step()
            if st and st.get("type") == "scene":
                self.d["scene_open"] = False
                self.d["step"] += 1
                self.advance()
            return {"ok": True}
        if t == "story_choose":
            st = self._step()
            if not st or st.get("type") != "choice":
                return {"ok": False}
            try:
                o = st["options"][int(msg.get("i", 0))]
            except (IndexError, ValueError, TypeError, KeyError):
                return {"ok": False}
            if o.get("set"):
                self.d["flags"][o["set"]] = True
            self.sim.player_sys.log(f"剧情抉择：{o['label']}")
            if o.get("goto"):
                self._goto(o["goto"])
            else:
                self.d["step"] += 1
            self.advance()
            return {"ok": True}
        return None
