"""城市元素盘点（只读数据 / 代码，不启动游戏）：python3 tools/city_audit.py
输出：设施类型定义 vs 实际放置（town.yaml + world.yaml + city/metro.yaml）、各类街道元素在代码里是否存在。"""
import json
import re
from collections import Counter
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
C = ROOT / "content"


def types_in(path: Path) -> Counter:
    d = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
    s = json.dumps(d, ensure_ascii=False)
    return Counter(re.findall(r'"(?:type|kind)": "([a-z_]+)"', s))


defined = {}
for f in (C / "facilities").glob("*.yaml"):
    for x in (yaml.safe_load(f.read_text(encoding="utf-8")) or {}).get("facilities", []):
        defined[x["id"]] = x.get("name", x["id"])
placed = Counter()
for f in [C / "town.yaml", C / "world.yaml"] + list((C / "city").glob("*.yaml")):
    placed.update({k: v for k, v in types_in(f).items() if k in defined})
print(f"设施类型定义 {len(defined)} 种，地图上放置 {len(placed)} 种")
print("已放置：", "、".join(f"{defined[k]}×{v}" for k, v in placed.most_common()))
print("定义了但没放：", "、".join(defined[k] for k in defined if k not in placed))

# 代码里的街道元素关键词
src = ""
for p in list((ROOT / "client" / "scripts").rglob("*.gd")) + list((ROOT / "server" / "town").rglob("*.py")):
    src += p.read_text(encoding="utf-8", errors="ignore")
CHECK = {
    "交通": ["红绿灯|traffic_light|phase\\(", "斑马线|crosswalk|zebra", "公交|bus_stop", "出租车|taxi", "地铁|metro", "火车|rail", "共享单车|bike_rent",
           "加油|gas_station|refuel", "充电桩|charger", "停车场|parking", "高架|overpass|viaduct", "隧道|tunnel", "人行天桥|footbridge", "收费站|toll",
           "救护车|ambulance", "警车|police_car|patrol", "消防车|fire_truck", "垃圾车|garbage_truck", "校车|school_bus", "外卖|rider|delivery", "无人机|drone"],
    "街道设施": ["消防栓|hydrant", "自动售货机|vending", "报刊亭|kiosk", "电话亭|phone", "垃圾桶|bin", "长椅|bench", "路灯|lamp", "路牌|street_sign|signpost",
              "邮筒|mailbox", "公厕|toilet|restroom", "快递柜|parcel_locker", "ATM|atm", "广告牌|billboard", "井盖|manhole", "电线杆|utility_pole|pole",
              "花箱|planter", "雕塑|statue|sculpture", "喷泉|fountain"],
    "公共服务": ["医院|hospital", "警察局|police", "消防站|fire_station", "学校|school", "幼儿园|kindergarten", "大学|university", "图书馆|library",
              "邮局|post_office", "法院|court_house|courthouse", "养老院|nursing", "社区中心|community", "市政厅|cityhall", "银行|bank"],
    "商业娱乐": ["商场|mall", "电影院|cinema", "酒店|hotel", "体育场|stadium", "游泳馆|pool|swim", "菜市场|market", "夜市|night_market|vendor",
              "游乐园|fun_park|ferris", "动物园|zoo", "博物馆|museum", "美术馆|gallery", "剧场|theater", "健身房|gym", "宠物店|pet_shop", "洗车|car_wash"],
    "产业基建": ["工厂|factory", "仓库|warehouse", "港口|harbor|port", "机场|airport", "电站|power_plant|fusion", "水塔|water_tower", "工地|construction|scaffold",
              "塔吊|crane", "农田|farm"],
    "人文事件": ["婚礼|wedding", "葬礼|funeral|memorial", "寺庙|temple", "教堂|church", "节庆|festival", "集市|market", "游行|parade", "马拉松|marathon",
              "演唱会|concert", "选举|election"],
}
for cat, items in CHECK.items():
    have, miss = [], []
    for it in items:
        (have if re.search(it, src) else miss).append(it.split("|")[0])
    print(f"\n【{cat}】有：{'、'.join(have)}\n         缺：{'、'.join(miss) or '—'}")
