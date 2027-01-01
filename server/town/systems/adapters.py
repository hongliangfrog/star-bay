"""把已有的社会系统接入系统注册表（v2.0 F1）。内部实现不动，只做调度包装。"""
from __future__ import annotations

from ..core.system import System
from ..engine import clock


class EconomySystem(System):
    id, order = "economy", 10

    def on_day(self):
        self.sim.economy.daily()

    def view(self, name, args):
        return self.sim.stats.view() if name == "stats" else None


class JobsSystem(System):
    id, order, requires = "jobs", 20, ("economy",)

    def on_day(self):
        self.sim.jobs.daily()


class PopulationSystem(System):
    id, order = "population", 30

    def on_day(self):
        self.sim.population.daily()


class SocietySystem(System):
    id, order = "society", 40

    def on_hour(self):
        self.sim.society.hourly()
        self.sim.society.crime_check()

    def on_day(self):
        self.sim.society.daily()
        self.sim.society.daily_reset()


class GovernanceSystem(System):
    id, order = "governance", 50

    def on_hour(self):
        self.sim.governance.hourly()

    def on_day(self):
        self.sim.governance.daily()

    def view(self, name, args):
        return self.sim.governance.view() if name == "gov" else None


class MediaSystem(System):
    id, order = "media", 60

    def on_hour(self):
        self.sim.media.hourly()
        if int(clock.hour(self.world.t)) == 18:
            self.sim.media.daily_news()


class EventsSystem(System):
    id, order = "events", 70

    def on_hour(self):
        ev = self.sim.events
        ev.hourly()
        ev.restore_tick()
        if int(clock.hour(self.world.t)) % 3 == 0:
            ev.update_weather()
        self.sim.services["utilities"].tick()

    def on_day(self):
        self.sim.events.daily()
