"""市政服务。

DefaultUtilities：默认一切可用；支持按片区 / 设施强制停供（由随机事件或以后的管网模型调用）。
"""
from __future__ import annotations


class DefaultUtilities:
    KINDS = ("power", "water", "net")

    def __init__(self, sim):
        self.sim = sim

    def _outages(self) -> list:
        return self.sim.world.meta.setdefault("outages", [])

    def available(self, facility_id: str, kind: str = "power") -> bool:
        w = self.sim.world
        b = w.buildings.get(facility_id)
        district = getattr(b, "district", None) if b else None
        for o in self._outages():
            if o["until"] <= w.t or o["kind"] != kind:
                continue
            if o.get("facility") == facility_id or (district and o.get("district") == district) or o.get("all"):
                return False
        return True

    def force_outage(self, kind: str, minutes: float, facility: str | None = None, district: str | None = None,
                     all_: bool = False) -> None:
        w = self.sim.world
        self._outages().append({"kind": kind, "until": w.t + minutes, "facility": facility,
                                "district": district, "all": all_})
        name = {"power": "停电", "water": "停水", "net": "断网"}.get(kind, kind)
        target = w.buildings[facility].name if facility in w.buildings else (district or "全镇")
        w.bus.emit("utility.outage", f"{target}{name}", [], 5, facility, kind=kind, minutes=minutes)

    def tick(self) -> None:
        w = self.sim.world
        w.meta["outages"] = [o for o in self._outages() if o["until"] > w.t]
