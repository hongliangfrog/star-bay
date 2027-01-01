"""场所服务流程（v4）：点餐、购物、上课、健身、看病、办事……每个场所都有完整的服务流程。

数据：content/services/base.yaml（流程）+ menus.yaml（菜单）。
一次服务 = ServiceSession：{service, bid, step, cart, staff, discount, lecture, quiz ...}
岗位：优先由"在这栋楼上班且此刻在岗"的真实居民担任（大模型按人设说话，会记住你），否则由值班 NPC 担任。
钱：所有付款走 economy.purchase（玩家 → 商家，含消费税与进货成本）或 economy.transfer，货币守恒。
协议：service_list / service_start / service_step / service_talk / service_cancel；推送 service_state。
"""
from __future__ import annotations

import logging

from ..agents.agent import NEEDS
from ..core.system import System
from ..engine import clock
from ..engine.util import clamp, dist

log = logging.getLogger("town.service")

STAFF_NAMES = ["小周", "阿敏", "小林", "婷婷", "老陈", "阿杰", "小雨", "大刘", "晓晓", "阿华"]

LECTURES = {
    "小镇历史": {"title": "星湾镇的由来", "points": ["星湾镇因河湾处的星形沙洲得名，最早是渔民的渡口。",
                                               "老街上的石拱桥建于小镇初创时期，至今仍在使用。",
                                               "钟楼是全镇的地标，每到整点会敲响。",
                                               "随着大桥建成，南岸片区逐渐发展起来。"], "summary": "了解家乡，才能更好地建设家乡。"},
    "生活经济学": {"title": "一杯咖啡的价格", "points": ["价格由成本、供需和竞争共同决定。", "店铺的收入要支付工资、房租和进货。",
                                                  "消费税会流入镇财政，用于修路和公共服务。", "储蓄和合理消费一样重要。"],
              "summary": "每一次消费都在推动小镇的经济循环。"},
    "自然科学": {"title": "河流与天气", "points": ["水在阳光下蒸发形成云，遇冷凝结成雨。", "河流从高处流向低处，塑造了河谷与沙洲。",
                                            "植物通过光合作用把阳光变成能量。", "季节变化来自地球公转和地轴倾斜。"], "summary": "自然界处处都有规律。"},
    "诗词鉴赏": {"title": "山水诗里的意境", "points": ["\"明月松间照，清泉石上流\"写出了动静相宜的山居之美。",
                                             "古人常借景抒情，把心情寄托在山水里。", "诗词讲究平仄和对仗，读起来有音乐感。",
                                             "好的诗句往往用最简单的字写出最深的情。"], "summary": "读诗，是和古人隔空对话。"},
    "编程入门": {"title": "让电脑听懂你", "points": ["程序就是一步一步的指令。", "变量像盒子，用来存放数据。",
                                            "循环让电脑重复做同一件事。", "条件判断让程序做出选择。"], "summary": "编程是一种把想法变成现实的能力。"},
    "心理学常识": {"title": "情绪从哪里来", "points": ["情绪是大脑对环境的快速反应。", "说出自己的感受能让情绪平复下来。",
                                              "倾听别人时，先理解再回应。", "规律作息和运动能改善心情。"], "summary": "照顾好情绪，是照顾好自己的开始。"},
}

QUIZ_BANK = {
    "小镇历史": [{"q": "星湾镇的名字来自什么？", "options": ["星形沙洲", "一颗流星", "一位名人", "一座山"], "answer": 0},
             {"q": "全镇最有名的地标是？", "options": ["加油站", "钟楼", "超市", "停车场"], "answer": 1},
             {"q": "老街上连接两岸的古老建筑是？", "options": ["斜拉桥", "隧道", "石拱桥", "渡轮"], "answer": 2}],
    "生活经济学": [{"q": "消费税最终流向哪里？", "options": ["店主口袋", "镇财政", "银行", "消失了"], "answer": 1},
              {"q": "价格主要由什么决定？", "options": ["心情", "天气", "成本与供需", "店名"], "answer": 2},
              {"q": "店铺收入需要支付？", "options": ["工资和进货", "只交税", "什么都不用", "只付房租"], "answer": 0}],
    "自然科学": [{"q": "雨是怎么形成的？", "options": ["水蒸气凝结", "风吹来的", "从河里跳出来", "云自己造的"], "answer": 0},
             {"q": "植物把阳光变成能量叫？", "options": ["呼吸作用", "光合作用", "蒸腾作用", "发酵"], "answer": 1},
             {"q": "季节变化的原因是？", "options": ["月亮", "地轴倾斜与公转", "云层厚度", "海洋"], "answer": 1}],
    "诗词鉴赏": [{"q": "\"明月松间照\"的下一句是？", "options": ["清泉石上流", "春风又绿江南岸", "低头思故乡", "白日依山尽"], "answer": 0},
             {"q": "古人写山水常常是为了？", "options": ["记录地图", "借景抒情", "卖画", "考试"], "answer": 1},
             {"q": "诗词讲究的声调规律叫？", "options": ["韵脚", "平仄", "节拍", "音阶"], "answer": 1}],
    "编程入门": [{"q": "用来存放数据的叫？", "options": ["循环", "变量", "函数名", "注释"], "answer": 1},
             {"q": "让电脑重复做事用？", "options": ["循环", "变量", "条件", "注释"], "answer": 0},
             {"q": "if 语句的作用是？", "options": ["重复", "存储", "判断选择", "输出"], "answer": 2}],
    "心理学常识": [{"q": "缓解情绪的好办法是？", "options": ["憋着", "说出感受", "熬夜", "发火"], "answer": 1},
              {"q": "倾听别人时应该先？", "options": ["打断", "理解", "反驳", "玩手机"], "answer": 1},
              {"q": "哪项能改善心情？", "options": ["规律运动", "不吃饭", "熬夜", "独处一周"], "answer": 0}],
}


class ServiceSystem(System):
    id, order, version = "service", 95, 1
    requires = ("player",)

    def __init__(self, sim):
        super().__init__(sim)
        self.session: dict | None = None
        self._seq = 0

    # ------------------------------------------------------------ 查询 ----
    @property
    def player(self):
        ps = self.sim.player_sys
        return ps.player if ps else None

    def services_for(self, kind: str) -> list[dict]:
        return [s for s in self.sim.content.services.values() if kind in s.get("facilities", [])]

    def role_hint(self, npc_id: str) -> str:
        s = self.session
        if not s or s["staff"].get("id") != npc_id:
            return ""
        svc = self.sim.content.services[s["service"]]
        st = svc["steps"][s["step"]] if s["step"] < len(svc["steps"]) else {}
        b = self.world.buildings.get(s["bid"])
        menu = self._menu_text(s)
        return (f"你正在{b.name if b else ''}当班，是这里的{svc.get('role', '店员')}，正在为主人公提供「{svc['label']}」服务，"
                f"当前环节：{st.get('label', '')}。" + (f"可选项目：{menu}" if menu else ""))

    def _menu_text(self, s: dict) -> str:
        items = self._catalog(s)
        return "；".join(f"{it['id']}={it['name']}{int(it['price'])}元{('(' + it['tag'] + ')') if it.get('tag') else ''}" for it in items[:14])

    # ------------------------------------------------------------ 菜单 ----
    def _catalog(self, s: dict, step: dict | None = None) -> list[dict]:
        c = self.sim.content
        svc = c.services[s["service"]]
        if step is None:
            step = next((x for x in svc["steps"] if x.get("ui") == "menu"), None)
        if step is None:
            return []
        cat = step.get("catalog")
        tax = 1 + self.world.policy("sales_tax")
        b = self.world.buildings.get(s["bid"])
        if cat == "goods":
            out = []
            spec = c.ftype(b.kind) if b else {}
            ps = self.sim.player_sys
            for g in spec.get("goods", []):
                if g in c.goods:
                    out.append({**{k: v for k, v in c.goods[g].items() if not k.startswith("_")}, "price": ps._good_price(b, g), "src": "goods"})
            for i in c.item_shops.get(b.kind if b else "", []):
                it = c.items.get(i)
                if it and it.get("price", 0) > 0:
                    out.append({"id": i, "name": it["name"], "icon": it.get("icon", "📦"), "price": round(float(it["price"]) * tax, 1),
                                "desc": it.get("desc", ""), "src": "item"})
            return out
        menu = c.menus.get(cat, {})
        return [{**it, "price": round(float(it.get("price", 0)) * tax, 1)} for it in menu.get("items", [])]

    # ------------------------------------------------------------ 岗位 ----
    def _pick_staff(self, bid: str, role: str) -> dict:
        w = self.world
        best = None
        for a in w.living():
            if a.is_player or a.place != bid or a.path or a.convo:
                continue
            job = w.jobs.get(a.job) if a.job else None
            if not job or job.building != bid or (a.action or {}).get("type") == "sleep":
                continue
            score = 2 if role and role in job.title else 1
            if best is None or score > best[0]:
                best = (score, a)
        if best:
            a = best[1]
            return {"id": a.id, "name": a.name, "virtual": False, "title": w.jobs[a.job].title}
        self._seq += 1
        return {"id": f"v:{bid}:{self._seq}", "name": w.rng.choice(STAFF_NAMES), "virtual": True, "title": role}

    # ------------------------------------------------------------ 流程 ----
    def start(self, bid: str, sid: str) -> dict:
        w = self.world
        a = self.player
        b = w.buildings.get(bid)
        svc = self.sim.content.services.get(sid)
        if a is None or b is None or svc is None:
            return {"ok": False, "error": "这里没有这项服务"}
        if b.kind not in svc.get("facilities", []):
            return {"ok": False, "error": "这里没有这项服务"}
        if dist(a.pos, b.door) > 40 + max(b.w, b.d) / 2:
            return {"ok": False, "error": "离得太远了"}
        if not b.is_open(w.t):
            return {"ok": False, "error": f"{b.name}现在没开门"}
        hrs = svc.get("hours")
        if hrs:
            h = clock.hour(w.t)
            h2 = h + 24 if h < hrs[0] and hrs[1] > 24 else h
            if not (hrs[0] <= h2 < hrs[1]):
                return {"ok": False, "error": f"「{svc['label']}」的时间是 {hrs[0]}:00-{hrs[1] % 24}:00"}
        if svc.get("job_only"):
            job = w.jobs.get(a.job) if a.job else None
            if not job or job.building != bid:
                return {"ok": False, "error": "你不在这里工作"}
        if self.session:
            self.cancel()
        a.place = bid
        self.session = {"service": sid, "bid": bid, "step": 0, "cart": {}, "discount": 0.0, "paid": 0.0,
                        "staff": self._pick_staff(bid, svc.get("role", "")), "t0": w.t, "log": [],
                        "lecture": None, "quiz": None, "subject": ""}
        return {"ok": True, **self._enter_step()}

    def cancel(self) -> dict:
        s = self.session
        self.session = None
        if s:
            ps = self.sim.player_sys
            if ps:
                ps.stop_fast_forward("service")
        return {"ok": True, "cancelled": True}

    def _step(self) -> dict | None:
        s = self.session
        if not s:
            return None
        steps = self.sim.content.services[s["service"]]["steps"]
        return steps[s["step"]] if s["step"] < len(steps) else None

    def state(self, extra: dict | None = None) -> dict:
        s = self.session
        if not s:
            return {"active": False}
        svc = self.sim.content.services[s["service"]]
        st = self._step() or {}
        b = self.world.buildings.get(s["bid"])
        out = {"active": True, "service": s["service"], "label": svc["label"], "icon": svc.get("icon", ""),
               "building": s["bid"], "building_name": b.name if b else "", "role": svc.get("role", ""),
               "staff": s["staff"], "steps": [{"id": x["id"], "label": x.get("label", x["id"]), "ui": x.get("ui")} for x in svc["steps"]],
               "step": s["step"], "ui": st.get("ui", "info"), "step_label": st.get("label", ""), "text": st.get("text", ""),
               "minutes": st.get("minutes", 0), "anim": st.get("anim", "idle"), "cart": self._cart_view(),
               "total": self._total(), "discount": s["discount"], "money": round(self.player.money, 1) if self.player else 0}
        if st.get("ui") == "menu":
            out["catalog"] = self._catalog(s, st)
            out["multi"] = bool(st.get("multi"))
            out["min_items"] = int(st.get("min_items", 0))
            out["max_items"] = int(st.get("max_items", 99))
        if st.get("ui") == "lecture":
            out["lecture"] = s["lecture"]
        if st.get("ui") == "quiz":
            q = s["quiz"]
            out["quiz"] = [{"q": x["q"], "options": x["options"]} for x in q] if q else None
        if extra:
            out.update(extra)
        return out

    def _push(self, extra: dict | None = None) -> None:
        self.world.bus.send({"type": "service_state", **self.state(extra)})

    def _cart_view(self) -> list[dict]:
        s = self.session
        return [{"id": k, "name": v["name"], "icon": v.get("icon", ""), "qty": v["qty"], "price": v["price"]} for k, v in s["cart"].items()]

    def _total(self) -> float:
        s = self.session
        if not s:
            return 0.0
        svc = self.sim.content.services[s["service"]]
        tot = sum(v["price"] * v["qty"] for v in s["cart"].values() if v.get("kind") != "service")
        if tot <= 0 and svc.get("price_key"):
            tot = self.sim.economy.price(s["bid"], svc["price_key"]) or 30.0
        return round(tot * (1 - s["discount"]), 1)

    def _enter_step(self, extra: dict | None = None) -> dict:
        """进入当前步骤：需要异步内容（讲义 / 题目 / 推荐）时先返回 loading，内容就绪后推送 service_state。"""
        s = self.session
        st = self._step()
        if st is None:
            return self._finish()
        ui = st.get("ui")
        a = self.player
        if st.get("anim"):
            a.action = {"type": "service", "label": st.get("label", ""), "anim": st["anim"], "building": s["bid"],
                        "until": self.world.t + max(5, float(st.get("minutes", 5))), "start": self.world.t}
            a.touch()
        if ui == "lecture" and s["lecture"] is None:
            self._gen_lecture(st)
            return self.state({"loading": True, **(extra or {})})
        if ui == "quiz" and s["quiz"] is None:
            self._gen_quiz(st)
            return self.state({"loading": True, **(extra or {})})
        if ui == "menu" and st.get("staff_line") == "recommend":
            if self.sim.director.enabled():
                self.talk("", intent="顾客刚坐下 / 走到柜台前在看菜单。请热情地打个招呼，并结合时间和顾客推荐 1~2 样（用 recommend 动作）")
            else:
                items = self._catalog(s, st)
                extra = {**(extra or {}), "staff_line": self._mock_staff_line(s),
                         "recommend": [it["id"] for it in items if it.get("tag")][:1]}
        return self.state(extra)

    def advance(self, msg: dict) -> dict:
        s = self.session
        a = self.player
        st = self._step()
        if s is None or st is None or a is None:
            return {"ok": False, "error": "没有进行中的服务"}
        ui = st.get("ui")
        res_text = ""
        if ui == "menu":
            r = self._apply_menu(st, msg.get("items") or {})
            if not r.get("ok"):
                return r
            res_text = r.get("text", "")
        elif ui == "pay":
            r = self._pay(st)
            if not r.get("ok"):
                return {**r, **self.state()}
            res_text = r.get("text", "")
        elif ui == "timer":
            res_text = self._timer(st)
        elif ui == "lecture":
            mins = float(st.get("minutes", 30))
            self._effects({"fun": 6})
            self._skill({"knowledge": 0.006 * mins / 30})
            for it in s["cart"].values():
                self._skill(it.get("skill") or {})
            self.sim.player_sys.fast_forward(mins)
            res_text = "收获满满。"
        elif ui == "quiz":
            res_text = self._grade(st, msg.get("answers") or [])
        elif ui == "rhythm":
            try:
                score = clamp(float(msg.get("score", 0.6)), 0.0, 1.0)
            except (TypeError, ValueError):
                score = 0.6
            res_text = self._rhythm(st, score)
        s["log"].append(f"{st.get('label', '')}：{res_text}" if res_text else st.get("label", ""))
        s["step"] += 1
        # 阶段切换时清空该阶段的临时内容
        nxt = self._step()
        if nxt is not None and nxt.get("ui") == "quiz" and s["quiz"] is None:
            pass
        return {"ok": True, **self._enter_step({"result": res_text})}

    # ------------------------------------------------------------ 步骤实现 ----
    def _apply_menu(self, st: dict, picks: dict) -> dict:
        s = self.session
        a = self.player
        cat = {it["id"]: it for it in self._catalog(s, st)}
        chosen = {}
        for k, q in (picks.items() if isinstance(picks, dict) else []):
            try:
                q = int(q)
            except (TypeError, ValueError):
                continue
            if k in cat and q > 0:
                chosen[k] = min(q, 9)
        # 顾客在对话中让服务员加的单
        for k, v in s["cart"].items():
            if k not in chosen and k in cat:
                chosen[k] = v["qty"]
        n = sum(chosen.values())
        if n < int(st.get("min_items", 0)):
            return {"ok": False, "error": "请至少选择一项"}
        if len(chosen) > int(st.get("max_items", 99)):
            return {"ok": False, "error": f"最多选 {st.get('max_items')} 项"}
        s["cart"] = {k: {**cat[k], "qty": q} for k, q in chosen.items()}
        texts = []
        # 办事类项目：立即执行
        for k, it in list(s["cart"].items()):
            if it.get("kind") != "service":
                continue
            texts.append(self._service_item(it))
        if st.get("catalog") == "books" and s["cart"]:
            s["subject"] = next(iter(s["cart"].values())).get("topic", "")
        names = "、".join(f"{v['name']}×{v['qty']}" for v in s["cart"].values() if v.get("kind") != "service")
        return {"ok": True, "text": "；".join(texts) or (f"已选：{names}" if names else "")}

    def _service_item(self, it: dict) -> str:
        a = self.player
        eco = self.sim.economy
        act = it.get("action")
        price = float(it.get("price", 0))
        if price > 0:
            if not eco.transfer(f"agent:{a.id}", "gov", price, it["name"]):
                return f"{it['name']}：钱不够"
        if act == "bank_deposit":
            amt = max(0.0, a.money - 200)
            eco.deposit(a, amt)
            return f"存入 {amt:.0f} 镇币（存款 {a.deposit:.0f}）"
        if act == "bank_withdraw":
            eco.withdraw(a, 500)
            return f"取出现金（现金 {a.money:.0f}）"
        if act == "vote":
            self.sim.governance.cast_vote(a)
            return "投下了宝贵的一票"
        if it.get("card"):
            inv = self.sim.systems.get("inventory")
            if inv:
                inv.card_add(a, float(it["card"]))
            return f"交通卡充值 {it['card']} 元"
        self._effects(it.get("effects") or {})
        if it.get("reputation"):
            a.reputation = clamp(a.reputation + float(it["reputation"]), 0, 100)
        return f"办好了：{it['name']}"

    def _pay(self, st: dict) -> dict:
        s = self.session
        a = self.player
        w = self.world
        total = self._total() - s["paid"]
        label = self.sim.content.services[s["service"]]["label"]
        if total > 0:
            biz = w.businesses.get(s["bid"])
            ok = self.sim.economy.purchase(a, s["bid"], total, label) if biz else \
                self.sim.economy.transfer(f"agent:{a.id}", "gov", total, label)
            if not ok:
                return {"ok": False, "error": f"钱不够（需要 {total:.0f} 镇币）"}
            s["paid"] += total
        if st.get("to_inventory"):
            self._to_inventory()
        disc = f"（打了 {s['discount'] * 100:.0f}% 折扣）" if s["discount"] else ""
        return {"ok": True, "text": f"付款 {total:.0f} 镇币{disc}" if total > 0 else "无需付款"}

    def _to_inventory(self) -> None:
        a = self.player
        c = self.sim.content
        inv = a.ext.setdefault("inventory", {})
        invs = self.sim.systems.get("inventory")
        for k, it in self.session["cart"].items():
            gid = it.get("item") or k
            q = int(it["qty"])
            g = c.goods.get(gid)
            if g and (g.get("use") or {}).get("pantry"):
                a.pantry = min(10, a.pantry + int(g["use"]["pantry"]) * q)
            elif gid in c.items and invs:
                invs.add(a, gid, q)
            else:
                inv[gid] = inv.get(gid, 0) + q
        a.touch()

    def _effects(self, eff: dict, scale: float = 1.0) -> None:
        a = self.player
        for k, v in (eff or {}).items():
            try:
                v = float(v) * scale
            except (TypeError, ValueError):
                continue
            if k in NEEDS:
                a.adjust_need(k, v)
            elif k == "health":
                a.health = clamp(a.health + v, 0, 100)
        a.touch()

    def _skill(self, sk: dict, scale: float = 1.0) -> None:
        a = self.player
        for k, v in (sk or {}).items():
            if k == "job":
                job = self.world.jobs.get(a.job) if a.job else None
                k = job.skill if job and job.skill else None
                if not k:
                    continue
            a.skills[k] = round(clamp(a.skills.get(k, 0.2) + float(v) * scale, 0, 1), 4)

    def _timer(self, st: dict) -> str:
        s = self.session
        a = self.player
        mins = float(st.get("minutes", 10))
        self._effects(st.get("effects") or {})
        if st.get("effects_from") == "cart":
            for it in s["cart"].values():
                self._effects(it.get("effects") or {}, min(3, it["qty"]))
                self._skill(it.get("skill") or {})
        if st.get("cure"):
            a.sick = False
        if st.get("work_minutes"):
            a.work_min_today += float(st["work_minutes"])
        self.sim.player_sys.fast_forward(mins)
        return st.get("done_text", "")

    def _rhythm(self, st: dict, score: float) -> str:
        s = self.session
        mins = float(st.get("minutes", 30))
        k = 0.5 + score
        self._effects(st.get("effects") or {}, 1.0)
        if st.get("effects_from") == "cart":
            for it in s["cart"].values():
                self._effects(it.get("effects") or {}, k)
                self._skill(it.get("skill") or {}, k)
                if it.get("build"):
                    ap = self.player.appearance
                    if score > 0.7 and ap.get("build") == "slim":
                        ap["build"] = "normal"
        sk = st.get("skill")
        if sk:
            self._skill({sk: 0.01 * k})
        if st.get("skill") == "job":
            self.player.work_min_today += mins * (0.6 + 0.6 * score)
        self.sim.player_sys.fast_forward(mins)
        grade = "完美" if score > 0.85 else "不错" if score > 0.6 else "还行" if score > 0.35 else "有点吃力"
        return f"完成度 {score * 100:.0f}%（{grade}）"

    def _grade(self, st: dict, answers: list) -> str:
        s = self.session
        q = s["quiz"] or []
        right = 0
        for i, x in enumerate(q):
            try:
                if i < len(answers) and int(answers[i]) == int(x["answer"]):
                    right += 1
            except (TypeError, ValueError):
                pass
        self._skill({st.get("skill", "knowledge"): 0.008 * right + 0.002})
        if q and right == len(q):
            self.sim.track("quiz_perfect")
        a = self.player
        a.adjust_need("fun", 4 * right - 2)
        if right == len(q) and q:
            a.reputation = clamp(a.reputation + 0.5, 0, 100)
        answers_text = "；".join(f"{i + 1}.{x['options'][int(x['answer'])]}" for i, x in enumerate(q))
        return f"答对 {right}/{len(q)} 题。正确答案：{answers_text}"

    # ------------------------------------------------------------ 大模型内容 ----
    def _gen_lecture(self, st: dict) -> None:
        s = self.session
        w = self.world
        a = self.player
        svc = self.sim.content.services[s["service"]]
        b = w.buildings.get(s["bid"])
        if st.get("genre"):
            s["subject"] = st["genre"]
            task = f"为剧院写一出 3 分钟的{st['genre']}，讲星湾镇里发生的温暖或有趣的小故事，4~6 句台词。"
            fb = {"title": "河边的约定", "points": ["老渔夫：这条河，我守了四十年。", "少年：爷爷，大桥修好了，您还摆渡吗？",
                                                 "老渔夫：船会老，可两岸的人总要见面。", "少年：那我来接您的班！", "（钟楼敲响，灯光渐暗）"],
                  "summary": "掌声雷动。"}
        elif st.get("from_cart"):
            topic = s["subject"] or "星湾镇的故事"
            task = f"为一本书写阅读摘要，主题：{topic}。写 4~5 个要点，每点一两句话，像在读书时记下的精华。"
            fb = {"title": topic, "points": [f"这本书讲的是{topic}。", "作者用生动的例子把道理讲清楚了。", "读完让人想马上试试看。",
                                            "书里有一句话：\"慢慢来，比较快。\""], "summary": "合上书，心里很踏实。"}
        else:
            subj = w.rng.choice(st.get("subject_pool") or ["小镇历史"])
            s["subject"] = subj
            task = f"你是{svc.get('role', '老师')}，为一节{subj}课写讲义：一个吸引人的标题，4~5 个知识点（每点一两句话，通俗有趣），一句总结。"
            fb = LECTURES.get(subj, LECTURES["小镇历史"])
        staff = s["staff"]["name"]

        async def run():
            d = await self.sim.director.content(b.name if b else "", svc.get("role", ""), staff, a, task,
                                                '{"title": "标题", "points": ["要点1", "要点2", "..."], "summary": "一句话总结"}',
                                                lambda x: isinstance(x.get("points"), list) and len(x["points"]) >= 2)
            if self.session is not s:
                return
            lec = fb
            if d:
                lec = {"title": str(d.get("title", fb["title"]))[:30],
                       "points": [str(p)[:80] for p in d["points"][:6]], "summary": str(d.get("summary", ""))[:60]}
            s["lecture"] = {**lec, "teacher": staff, "subject": s["subject"]}
            self._push()

        self.sim._spawn(run())

    def _gen_quiz(self, st: dict) -> None:
        s = self.session
        a = self.player
        n = int(st.get("questions", 3))
        subj = s["subject"] or "小镇历史"
        fb = QUIZ_BANK.get(subj, QUIZ_BANK["小镇历史"])[:n]
        lec = s.get("lecture") or {}

        def ok(d):
            qs = d.get("questions")
            if not isinstance(qs, list) or not qs:
                return False
            for x in qs:
                if not (isinstance(x, dict) and isinstance(x.get("options"), list) and len(x["options"]) == 4
                        and isinstance(x.get("answer"), int) and 0 <= x["answer"] < 4):
                    return False
            return True

        async def run():
            d = await self.sim.director.content("课堂", "老师", s["staff"]["name"], a,
                                                f"根据这节{subj}课的讲义出 {n} 道单选题（每题 4 个选项，answer 为正确选项下标 0~3），难度适中：\n"
                                                + "\n".join(lec.get("points", [])),
                                                '{"questions": [{"q": "题目", "options": ["A", "B", "C", "D"], "answer": 0}]}', ok)
            if self.session is not s:
                return
            s["quiz"] = [{"q": str(x["q"])[:60], "options": [str(o)[:24] for o in x["options"]], "answer": int(x["answer"])}
                         for x in (d["questions"][:n] if d else fb)]
            self._push()

        self.sim._spawn(run())

    # ------------------------------------------------------------ 与岗位对话 ----
    def talk(self, text: str, intent: str = "") -> dict:
        s = self.session
        a = self.player
        if not s or a is None:
            return {"ok": False, "error": "没有进行中的服务"}
        w = self.world
        director = self.sim.director
        staff = s["staff"]
        b = w.buildings.get(s["bid"])
        svc = self.sim.content.services[s["service"]]
        npc = w.agents.get(staff["id"]) if not staff.get("virtual") else None
        role = self.role_hint(staff["id"]) or f"你是{b.name if b else ''}的{svc.get('role', '店员')}，正在接待顾客。"
        if npc is not None:
            sp = director.from_agent(npc, a, text, role)
        else:
            sp = director.virtual(staff["id"], staff["name"], svc.get("role", "店员"), b.name if b else "店里")
            sp["role"] = role
        menu = self._menu_text(s)
        extra = f"【菜单 / 项目（id=名称价格）】{menu}\n【顾客订单】{'、'.join(v['name'] + '×' + str(v['qty']) for v in s['cart'].values()) or '还没点'}"
        if text:
            a.bubble = {"text": text, "kind": "say", "until": w.t + 4, "emotion": a.emotion.get("label")}
            a.touch()
        from ..agents.dialogue_llm import STAFF_ACTIONS

        fallback = self._mock_staff_line(s)
        if director.enabled():
            director.start(sp, a, text, intent=intent or "顾客在和你说话", actions=STAFF_ACTIONS, extra=extra,
                           fallback=fallback, channel="service",
                           on_done=lambda rep, acts: self._staff_done(s, npc, text, rep, acts))
        else:
            self._staff_done(s, npc, text, fallback, self._mock_staff_acts(s, text))
            w.bus.send({"type": "talk_stream", "sid": "mock", "channel": "service", "speaker": staff["id"],
                        "name": staff["name"], "text": fallback, "done": True})
        return {"ok": True}

    def _mock_staff_line(self, s: dict) -> str:
        items = self._catalog(s)
        rec = next((it for it in items if it.get("tag")), items[0] if items else None)
        if rec:
            return f"欢迎光临！今天推荐我们的{rec['name']}，{rec.get('tag') or '很受欢迎'}哦～"
        return "欢迎光临！有什么需要随时叫我。"

    def _mock_staff_acts(self, s: dict, text: str) -> list:
        acts = []
        for it in self._catalog(s):
            if text and it["name"] in text:
                acts.append({"do": "add_order", "item": it["id"], "qty": 1})
        return acts

    def _staff_done(self, s: dict, npc, said: str, reply: str, acts: list) -> None:
        if self.session is not s:
            return
        w = self.world
        a = self.player
        cat = {it["id"]: it for it in self._catalog(s)}
        notes, rec = [], []
        for act in acts:
            do = str(act.get("do", ""))
            if do == "add_order":
                k = str(act.get("item", ""))
                if k in cat:
                    try:
                        q = int(act.get("qty", 1))
                    except (TypeError, ValueError):
                        q = 1
                    cur = s["cart"].get(k, {**cat[k], "qty": 0})
                    cur["qty"] = int(clamp(cur["qty"] + max(1, q), 1, 9))
                    s["cart"][k] = cur
                    notes.append(f"🧾 已加入：{cat[k]['name']}")
            elif do == "recommend":
                k = str(act.get("item", ""))
                if k in cat:
                    rec.append(k)
            elif do == "discount" and npc is not None and npc.r(a.id).affinity > 20:
                try:
                    pct = clamp(float(act.get("pct", 5)), 0, 15) / 100
                except (TypeError, ValueError):
                    pct = 0.05
                if pct > s["discount"]:
                    s["discount"] = pct
                    notes.append(f"🏷 {npc.name}给你打了 {pct * 100:.0f}% 折扣")
            elif do == "affinity" and npc is not None:
                try:
                    dv = clamp(float(act.get("delta", 0)), -3, 3)
                except (TypeError, ValueError):
                    dv = 0
                npc.r(a.id).affinity = clamp(npc.r(a.id).affinity + dv, -100, 100)
        if not rec:
            rec = [it["id"] for it in cat.values() if it.get("tag")][:1]
        if npc is not None:
            npc.bubble = {"text": reply, "kind": "say", "until": w.t + max(3, len(reply) * 0.12), "emotion": npc.emotion.get("label")}
            npc.memory.add(w.t, f"{a.name}来{w.buildings[s['bid']].name}，我接待了TA。TA说「{said[:20]}」", 3, "dialogue", [a.id])
            rl = npc.r(a.id)
            rl.familiarity = clamp(rl.familiarity + 2, 0, 100)
            npc.touch()
        self._push({"staff_line": reply, "notes": notes, "recommend": rec})

    # ------------------------------------------------------------ 结束 ----
    def _finish(self) -> dict:
        s = self.session
        a = self.player
        w = self.world
        svc = self.sim.content.services[s["service"]]
        b = w.buildings.get(s["bid"])
        self.session = None
        items = "、".join(v["name"] for v in s["cart"].values())
        summary = f"在{b.name if b else ''}{svc['label']}" + (f"（{items}）" if items else "")
        a.memory.add(w.t, summary + "。", 3, "event", place=s["bid"])
        a.action = None
        a.touch()
        ps = self.sim.player_sys
        if ps:
            ps.log(summary)
        w.bus.emit("player.service", f"{a.name}{summary}", [a.id], 2, s["bid"])
        self.sim.track(f"service:{s['service']}")
        if s["service"] == "office_shift":
            self.sim.track("work")
        if s["paid"] > 0:
            self.sim.track("buy")
        return {"active": False, "done": True, "summary": summary, "log": s["log"], "spent": round(s["paid"], 1),
                "service": s["service"], "building": s["bid"]}

    # ------------------------------------------------------------ 协议 ----
    def view(self, name, args):
        if name == "list":
            b = self.world.buildings.get(str(args.get("target", "")))
            if b is None:
                return {"services": []}
            a = self.player
            job = self.world.jobs.get(a.job) if a and a.job else None
            out = []
            for s in self.services_for(b.kind):
                if s.get("job_only") and not (job and job.building == b.id):
                    continue
                out.append({"id": s["id"], "label": s["label"], "icon": s.get("icon", ""), "role": s.get("role", ""),
                            "stations": s.get("stations", []), "steps": [x.get("label", x["id"]) for x in s["steps"]],
                            "open": b.is_open(self.world.t)})
            return {"services": out, "target": b.id}
        if name == "state":
            return self.state()
        return None

    def command(self, client, msg):
        t = msg.get("type")
        if t == "service_start":
            return self.start(str(msg.get("target", "")), str(msg.get("service", "")))
        if t == "service_step":
            return self.advance(msg)
        if t == "service_talk":
            return self.talk(str(msg.get("text", ""))[:200])
        if t == "service_cancel":
            return self.cancel()
        return None
