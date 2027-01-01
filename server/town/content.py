"""内容加载（v2.0 F3/F4）：设施类型、行动、物品、车辆、项目库、城市等级、科技树、片区模板、世界配置。

所有"世界里有什么"都来自 content/ 下的 YAML。新增设施 / 行动 / 项目只写数据，不改代码。
加载时做引用校验，错误信息指出文件与字段。
"""
from __future__ import annotations

import glob
import logging
import os
from pathlib import Path

import yaml

from .agents import actions as actions_mod
from .agents.actions import ACTIONS, ActionDef

log = logging.getLogger("town.content")

CATEGORIES = {"housing", "retail", "food", "service", "office", "finance", "public", "safety", "health",
              "education", "culture", "green", "transport", "utility", "media", "tourism"}


class ContentError(Exception):
    pass


def _load_yaml(path: Path):
    with open(path, encoding="utf-8") as f:
        return yaml.safe_load(f) or {}


def _load_dir(d: Path, key: str | None = None) -> dict:
    """读取目录下全部 yaml：每个文件可以是单个条目（含 id）或 {key: [条目...]}。"""
    out: dict = {}
    if not d.exists():
        return out
    for fp in sorted(glob.glob(str(d / "*.yaml"))):
        doc = _load_yaml(Path(fp))
        items = doc.get(key) if key and isinstance(doc, dict) and key in doc else ([doc] if "id" in doc else [])
        for it in items or []:
            if "id" not in it:
                raise ContentError(f"{fp}: 条目缺少 id")
            it["_file"] = Path(fp).name
            out[str(it["id"])] = it
    return out


class Content:
    def __init__(self, content_dir: Path):
        self.dir = Path(content_dir)
        self.world_cfg: dict = {}
        self.facility_types: dict[str, dict] = {}
        self.goods: dict[str, dict] = {}
        self.vehicles: dict[str, dict] = {}
        self.projects: dict[str, dict] = {}
        self.city_levels: list[dict] = []
        self.techs: dict[str, dict] = {}
        self.district_templates: dict[str, dict] = {}
        self.backgrounds: dict[str, dict] = {}
        self.load()

    def load(self) -> None:
        p = self.dir / "world.yaml"
        self.world_cfg = _load_yaml(p) if p.exists() else {}
        # 1.2：环境变量覆盖特性开关 TOWN_FEATURES="adventure=1,saga_2056=1"（冒险套冒烟用；客户端对应 --features=）
        ov = os.getenv("TOWN_FEATURES", "")
        if ov:
            feats = self.world_cfg.setdefault("features", {}) or {}
            self.world_cfg["features"] = feats
            for kv in ov.split(","):
                k, _, v = kv.partition("=")
                if k.strip():
                    feats[k.strip()] = v.strip().lower() in ("1", "true", "yes", "on")
        self.facility_types = _load_dir(self.dir / "facilities", "facilities")
        self._load_actions()
        self.goods = _load_dir(self.dir / "goods", "goods")
        self.vehicles = _load_dir(self.dir / "vehicles", "vehicles")
        self.projects = _load_dir(self.dir / "projects", "projects")
        self.techs = _load_dir(self.dir / "city", "techs")
        self.district_templates = _load_dir(self.dir / "city", "district_templates")
        self.backgrounds = _load_dir(self.dir / "player", "backgrounds")
        lv = self.dir / "city" / "levels.yaml"
        self.city_levels = (_load_yaml(lv).get("levels", []) if lv.exists() else [])
        # v4：服务流程 / 菜单 / 物品工具 / 交通
        self.services = _load_dir(self.dir / "services", "services")
        self.menus = _load_dir(self.dir / "services", "menus")
        self.items = _load_dir(self.dir / "items", "items")
        self.item_shops: dict = {}
        self.item_buyers: dict = {}
        for fp in sorted(glob.glob(str(self.dir / "items" / "*.yaml"))):
            doc = _load_yaml(Path(fp))
            for k, v in (doc.get("shops") or {}).items():
                self.item_shops.setdefault(k, []).extend(v)
            for k, v in (doc.get("buyers") or {}).items():
                self.item_buyers.setdefault(k, []).extend(v)
        tp = self.dir / "transit" / "lines.yaml"
        self.transit = _load_yaml(tp) if tp.exists() else {}
        ip = self.dir / "interior" / "props.yaml"
        self.interior = _load_yaml(ip) if ip.exists() else {}
        pp = self.dir / "progress" / "base.yaml"
        self.progress = _load_yaml(pp) if pp.exists() else {}
        self.validate()
        log.info("内容已加载：设施类型 %d，行动 %d，物品 %d，车型 %d，项目 %d，科技 %d",
                 len(self.facility_types), len(ACTIONS), len(self.goods), len(self.vehicles), len(self.projects), len(self.techs))

    def _load_actions(self) -> None:
        d = self.dir / "actions"
        if not d.exists():
            return
        for fp in sorted(glob.glob(str(d / "*.yaml"))):
            doc = _load_yaml(Path(fp))
            for a in doc.get("actions", []):
                ACTIONS[a["id"]] = ActionDef(
                    type=a["id"], label=a.get("label", a["id"]), kinds=tuple(a.get("kinds", ())),
                    minutes=tuple(a.get("minutes", (30, 60))), rates=dict(a.get("rates", {})),
                    price=a.get("price"), anim=a.get("anim", "idle"), social_spot=bool(a.get("social_spot", False)),
                    hours=tuple(a["hours"]) if a.get("hours") else None, skill=a.get("skill"),
                    stages=tuple(a.get("stages", ())), tags=tuple(a.get("tags", ())),
                )
            # 给已有行动追加可执行的设施类型
            for aid, kinds in (doc.get("extend_kinds") or {}).items():
                ad = ACTIONS.get(aid)
                if ad is None:
                    raise ContentError(f"{Path(fp).name}: extend_kinds 引用了不存在的行动 {aid}")
                ACTIONS[aid] = ActionDef(**{**ad.__dict__, "kinds": tuple(dict.fromkeys(ad.kinds + tuple(kinds)))})
            for k, v in (doc.get("plan_aliases") or {}).items():
                actions_mod.PLAN_ALIASES[k] = v

    def validate(self) -> None:
        errs = []
        for fid, f in self.facility_types.items():
            if f.get("category") not in CATEGORIES:
                errs.append(f"{f['_file']}: 设施 {fid} 的 category「{f.get('category')}」无效")
            for it in f.get("interactions", []):
                act = it.get("action")
                if act and act not in ACTIONS and act not in SPECIAL_INTERACTIONS:
                    errs.append(f"{f['_file']}: 设施 {fid} 的交互引用了不存在的行动 {act}")
            for g in f.get("goods", []):
                if g not in self.goods:
                    errs.append(f"{f['_file']}: 设施 {fid} 出售不存在的物品 {g}")
        for pid, p in self.projects.items():
            if p.get("facility") not in self.facility_types:
                errs.append(f"{p['_file']}: 项目 {pid} 引用了不存在的设施类型 {p.get('facility')}")
        for tid, t in self.techs.items():
            for f in t.get("unlock", {}).get("facilities", []):
                if f not in self.facility_types:
                    errs.append(f"{t['_file']}: 科技 {tid} 解锁了不存在的设施类型 {f}")
        for sid, s in getattr(self, "services", {}).items():
            for st in s.get("steps", []):
                cat = st.get("catalog")
                if cat and cat != "goods" and cat not in self.menus:
                    errs.append(f"{s['_file']}: 服务 {sid} 的步骤 {st.get('id')} 引用了不存在的菜单 {cat}")
        if errs:
            raise ContentError("内容校验失败：\n  " + "\n  ".join(errs))

    # ---------------------------------------------------------------- 查询 ----
    def ftype(self, kind: str) -> dict:
        return self.facility_types.get(kind, {})

    def category(self, kind: str) -> str:
        return self.ftype(kind).get("category", "service")

    def public_types(self) -> dict:
        """发给客户端的设施类型描述（外观 / 类别 / 图标）。"""
        return {k: {"name": v.get("name", k), "category": v.get("category"), "appearance": v.get("appearance", {}),
                    "indoor": v.get("indoor", True),
                    "services": [{"id": s["id"], "label": s.get("label", s["id"]), "icon": s.get("icon", ""),
                                  "stations": s.get("stations", []), "role": s.get("role", "")}
                                 for s in getattr(self, "services", {}).values() if k in s.get("facilities", [])]}
                for k, v in self.facility_types.items()}


# 不对应行动、由 player 系统特殊处理的交互
SPECIAL_INTERACTIONS = {"buy", "apply_job", "bank_deposit", "bank_withdraw", "help_shop", "buy_house", "family", "park_here",
                        "metro", "train",
                        "furniture"}   # v82：买家具→打开「我的家」面板（player.py L326 特殊处理）
