"""临时诊断脚本（验证完删除）：比较 v11 系统开 / 关时，补位测试在多个种子下的通过情况。"""
import sys
sys.path.insert(0, "tests"); sys.path.insert(0, ".")
from pathlib import Path
import conftest
conftest.CONTENT_DIR = Path(sys.argv[1])
from town.engine import clock

res = []
for seed in (3, 5, 6, 8, 11):
    sim = conftest.make_sim(seed=seed)
    w = sim.world
    for bid in ("supermarket", "convenience"):
        w.buildings[bid].status = "closed"
        w.businesses[bid].status = "bankrupt"
    grocery = ("supermarket", "market", "convenience", "vertical_farm")
    before = {b.id for b in w.buildings.values() if b.kind in grocery}
    sim.advance(clock.MIN_PER_DAY * 15)
    after = {b.id for b in w.buildings.values() if b.kind in grocery and b.status in ("open", "construction")}
    res.append((seed, bool(after - before)))
print(sys.argv[2], res)
