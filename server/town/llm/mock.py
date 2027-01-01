"""Mock 文本生成：无 API Key 时根据人设、关系、情绪与话题模板生成中文内容。

目标不是"像模板"，而是让小镇在零成本下依然有来有回、前后一致：
  - 称呼随关系变化（舅舅 / 王老师 / 林镇长 / 小满）
  - 口头禅按性格概率插入
  - 好感度决定回应的冷暖
  - 八卦、邀约、表白、争吵、投资等话题会产生结构化结果（信息传播、承诺、关系变化）
"""
from __future__ import annotations

import random

from ..engine import clock

# ------------------------------------------------------------------ 工具 ----


def pick(rng: random.Random, items):
    return items[rng.randrange(len(items))] if items else ""


TITLE_BY_JOB = {"镇长": "镇长", "医生": "医生", "警察": "警官", "记者": "记者", "银行经理": "经理", "教师": "老师", "老板": "老板"}


def address(world, speaker, listener) -> str:
    """speaker 如何称呼 listener。"""
    if listener is None:
        return "你"
    rl = speaker.rel.get(listener.id)
    if rl and rl.kin:
        return rl.kin
    if rl and rl.status in ("dating", "married"):
        return pick(world.rng, ["亲爱的", listener.name[-1] * 2 if len(listener.name) == 2 else listener.name[1:]])
    if listener.name == "孙警官":
        return "孙警官"
    if listener.id == "wang_jianguo" or (listener.age >= 55 and listener.occupation in ("社区志愿者", "教师", "退休")):
        return f"{listener.name[0]}老师"
    job = world.jobs.get(listener.job) if listener.job else None
    title = TITLE_BY_JOB.get(job.title if job else "", "")
    fam = rl.familiarity if rl else 0
    if title and (fam < 60 or speaker.age < listener.age):
        return f"{listener.name[0]}{title}"
    if speaker.age - listener.age >= 15:
        return f"小{listener.name[-1]}"
    if listener.age - speaker.age >= 15:
        return f"{listener.name[0]}{'叔' if listener.gender == '男' else '姐'}"
    if fam >= 40 and len(listener.name) >= 3:
        return listener.name[1:]
    return listener.name


def flavor(rng, agent, line: str, p: float = 0.22) -> str:
    """按性格给台词加上口头禅。"""
    if agent.catchphrases and rng.random() < p:
        cp = pick(rng, agent.catchphrases)
        if cp.endswith(("，", "——", "…")):
            return cp + line
        return (cp + line) if rng.random() < 0.5 else (line + cp)
    return line


def _time_phrase(t: float, target: float) -> str:
    dd = clock.day_index(target) - clock.day_index(t)
    day = "今天" if dd == 0 else "明天" if dd == 1 else "后天" if dd == 2 else f"{clock.WEEKDAYS[clock.weekday(target)]}"
    h = int(clock.hour(target))
    part = "早上" if h < 9 else "上午" if h < 12 else "中午" if h < 14 else "下午" if h < 18 else "晚上"
    hh = h if h <= 12 else h - 12
    return f"{day}{part}{hh}点"


WEATHER_TALK = {
    "sunny": ["今天天气真好，太阳暖洋洋的。", "这么好的天，不出来走走可惜了。", "阳光真不错，心情都好了。"],
    "cloudy": ["今天阴沉沉的，感觉要下雨。", "天有点闷，不知道会不会变天。"],
    "rain": ["这雨下得，出门都得小心。", "又下雨了，你带伞了吗？", "雨天就适合找个地方坐着发呆。"],
    "storm": ["外面风雨好大，今天最好别乱跑。", "这暴雨也太吓人了。"],
    "snow": ["下雪了！好久没见这么大的雪。", "雪天路滑，走路慢点。"],
    "fog": ["雾好大，对面都看不清。", "今天的雾跟仙境似的。"],
}

SEASON_TALK = [
    ["春天到了，公园的花都开了。", "开春了，整个人都有劲儿了。"],
    ["天越来越热了，晚上出来吹吹风最舒服。", "夏天就该喝冰咖啡。"],
    ["秋天了，梧桐叶都黄了。", "秋高气爽，最适合散步。"],
    ["入冬了，大家都穿得鼓鼓的。", "冬天就想窝着，哪儿也不想去。"],
]

PLACE_TALK = {
    "cafe": ["这里的咖啡还是那么香。", "每次来这儿都能碰到熟人。", "苏晴家的拿铁是镇上最好的。"],
    "restaurant": ["这家的红烧肉绝了。", "老街饭馆的味道一直没变。"],
    "park": ["公园空气真好。", "走一圈下来整个人都放松了。", "你看那边的湖，真安静。"],
    "plaza": ["广场今天人不少。", "广场那块大屏又换广告了。"],
    "bar": ["来，喝一杯，今天辛苦了。", "晚上来这儿坐坐，挺解压的。"],
    "gym": ["今天练得有点猛。", "坚持健身还真有用。"],
    "library": ["图书馆最近进了不少新书。", "这里安静，适合想事情。"],
    "community": ["社区中心最近活动挺多。", "这里的老人们真热闹。"],
    "office": ["今天又是改不完的需求。", "项目赶进度，脑子都要炸了。"],
    "clinic": ["最近看病的人不少。", "身体是本钱啊。"],
    "cityhall": ["市政厅今天挺忙。", "最近镇上的事儿真多。"],
    "supermarket": ["菜价好像又涨了。", "今天的水果挺新鲜。"],
}

WORK_TALK = {
    "程序员": ["最近在赶一个新版本，天天加班。", "代码写多了，感觉自己也快成机器人了。"],
    "镇长": ["镇上的预算真是捉襟见肘。", "最近在考虑几个新的发展规划。"],
    "记者": ["我最近在跟一条线索，挺有意思的。", "新闻站那边最近选题有点荒。"],
    "医生": ["最近换季，感冒的人特别多。", "诊所的设备真该更新了。"],
    "警察": ["今天巡逻一切正常。", "最近得多注意治安。"],
    "银行经理": ["最近贷款申请多了不少。", "利率要是再调一调就好了。"],
    "老板": ["店里今天生意还行。", "最近在琢磨上点新品。"],
    "店员": ["便利店的夜班有点熬人。", "今天来了好多买泡面的。"],
    "社区志愿者": ["今天陪几个老伙计下了盘棋。", "社区里的孩子们越来越皮了。"],
    "自媒体博主": ["我今天又拍了一条，数据还不错！", "流量这东西，真是说来就来说走就走。"],
}

GREET = {
    "stranger": ["你好，我好像没见过你？我是{me}。", "你好！我叫{me}，你是新来的吗？", "打扰一下，我是{me}，住在这附近。"],
    "warm": ["{addr}！好巧啊。", "哟，{addr}，又碰到你啦。", "{addr}，最近怎么样？", "嘿，{addr}！"],
    "neutral": ["{addr}，你好。", "哦，{addr}。", "{addr}也在这儿啊。"],
    "cold": ["……{addr}。", "哼，是你啊。", "{addr}，真巧。"],
    "morning": ["{addr}，早啊！", "早上好，{addr}。"],
    "night": ["{addr}，这么晚还没回去？", "{addr}，晚上好。"],
}

GREET_REPLY = {
    "stranger": ["你好你好，我是{me}，以后多关照。", "你好，我叫{me}。", "幸会，我是{me}。"],
    "warm": ["{addr}！正想着你呢。", "是啊，好巧！", "还不错，你呢？", "{addr}，好久不见！"],
    "neutral": ["嗯，你好。", "你好，{addr}。", "嗯，路过。"],
    "cold": ["……有事吗？", "嗯。", "我还有事。"],
}

FAREWELL = {
    "warm": ["那我先走啦，回头见！", "改天再聊！", "拜拜，注意身体哦。", "跟你聊天真开心，下次见。"],
    "neutral": ["那我先忙了。", "回见。", "嗯，先这样吧。"],
    "cold": ["我走了。", "就这样吧。", "……告辞。"],
}

FAREWELL_REPLY = {
    "warm": ["嗯嗯，回头见！", "好，下次请你喝咖啡。", "拜拜~"],
    "neutral": ["好，回见。", "嗯，再见。"],
    "cold": ["……", "嗯。"],
}

SMALL_REPLY = {
    "warm": ["是啊是啊，我也这么觉得。", "哈哈，说得太对了。", "可不是嘛。", "对，我今天也有这种感觉。"],
    "neutral": ["嗯，确实。", "还好吧。", "嗯。"],
    "cold": ["是吗，没注意。", "随便吧。", "我不这么觉得。"],
}

GOAL_SHARE = ["其实我一直想{goal}。", "说真的，我最近满脑子都是：{goal}。", "我有个想法——{goal}，你觉得靠谱吗？"]
GOAL_REPLY = {
    "warm": ["我觉得你一定行！需要帮忙就说。", "这想法很好啊，加油！", "我支持你，慢慢来。"],
    "neutral": ["嗯，听起来不容易。", "那得好好规划一下。"],
    "cold": ["说得容易。", "你确定？别到时候后悔。"],
}

INTEREST_SHARE = ["最近迷上了{it}，一有空就想弄。", "你平时喜欢{it}吗？我最近特别着迷。", "我跟你说，{it}真的很有意思。"]
INTEREST_REPLY = {
    "same": ["真的？我也喜欢{it}！下次一起啊。", "天哪，同好！{it}我也超爱。"],
    "warm": ["听你说得我都想试试了。", "挺好的，有个爱好真不错。"],
    "neutral": ["哦，是吗。", "我对这个不太懂。"],
    "cold": ["没兴趣。", "你开心就好。"],
}

GOSSIP_OPEN = ["跟你说个事，听说{info}。", "你知道吗？{info}。", "我也是听别人说的——{info}。", "悄悄告诉你，{info}，别往外传啊。"]
GOSSIP_REPLY = {
    "new_pos": ["真的假的？那太好了！", "哇，这可是好消息。", "没想到啊！"],
    "new_neg": ["真的假的？这也太……", "天哪，怎么会这样？", "唉，这事儿闹的。"],
    "known": ["这事我早听说了。", "嗯，我也听说了，不过细节不太一样。"],
    "doubt": ["你从哪儿听来的？靠谱吗？", "我不太信，得核实一下。"],
}

INVITE_OPEN = ["{when}一起去{place}{act}怎么样？", "要不{when}我们去{place}{act}？", "{when}有空吗？去{place}{act}吧。"]
INVITE_ACCEPT = ["好啊！就这么定了。", "行，{when}见！", "没问题，我一定到。"]
INVITE_DECLINE = ["那个时间我可能有事，下次吧。", "我最近挺忙的，改天吧。", "嗯……我考虑一下。"]

CONFESS_OPEN = ["{addr}，其实……我喜欢你很久了。", "有件事憋在心里很久了——我喜欢你，{addr}。", "我知道这很突然，但我想和你在一起。"]
CONFESS_ACCEPT = ["……其实，我也是。", "你终于说出来了，我等了好久。", "嗯，我们试试吧。"]
CONFESS_DECLINE = ["对不起……我一直把你当朋友。", "谢谢你，但我现在还没准备好。", "我们还是做朋友吧，好吗？"]

PROPOSE_OPEN = ["{addr}，我们结婚吧。", "我想和你过一辈子，你愿意嫁给我吗？", "我们在一起这么久了，要不……把事情定下来？"]
PROPOSE_ACCEPT = ["我愿意！", "……嗯！我愿意。", "你怎么现在才说！我愿意！"]
PROPOSE_DECLINE = ["再给我一点时间，好吗？", "我还没想好……"]

COMPLIMENT = ["你今天看起来气色真好。", "跟你聊天总是很开心。", "你真的很特别，{addr}。", "我挺喜欢跟你待在一起的。"]
COMPLIMENT_REPLY = {"warm": ["哎呀，你嘴真甜。", "……谢谢，我也是。", "真的吗？那我可当真了。"], "neutral": ["谢谢。", "你过奖了。"], "cold": ["哦。", "你想说什么？"]}

COMFORT_OPEN = ["你看起来心情不太好，怎么了？", "{addr}，最近是不是遇到什么事了？", "别太难过了，有我呢。"]
COMFORT_REPLY = ["唉，最近事情有点多……谢谢你关心。", "没什么，就是有点累。", "你这么一说，我好多了。"]

ARGUE_OPEN = {
    "politics": ["我就不明白，镇上凭什么{policy_opinion}？", "你们这些人支持的政策，把小镇搞成什么样了？", "说到底，还是有人只顾自己的利益。"],
    "personal": ["上次那件事，你是不是该给我个解释？", "你别以为我不知道你背后说了什么。", "我真看不惯你这副样子。"],
    "journalist": ["你那篇报道根本就是断章取义！", "你们记者就是唯恐天下不乱。"],
}
ARGUE_REPLY = ["你说话注意点！", "我没什么好解释的。", "这不是你想的那样。", "你这是无理取闹。", "好啊，那我们就把话说清楚！"]
ARGUE_SOFT = ["好了好了，我们都冷静一下。", "可能是我误会了，我道歉。", "算了，不说这个了。"]

POLITICS_OPEN = ["这次选举你打算投谁？", "你觉得{mayor}这个镇长当得怎么样？", "最近那个{policy}，你怎么看？", "镇上的事情，我觉得该变一变了。"]
POLITICS_REPLY = {
    "support": ["我觉得挺好，至少在做事。", "我支持，镇上确实需要这个。", "{mayor}还是有两把刷子的。"],
    "oppose": ["我不太赞同，步子迈太大了。", "说得好听，老百姓得到什么了？", "我觉得该换个人试试。"],
    "neutral": ["我不太关心这些。", "谁当都一样吧。", "再看看吧。"],
}

BUSINESS_OPEN = ["我最近在看一些投资机会，你那个项目进展如何？", "如果有好项目，资金方面我们可以谈谈。", "我想自己出来干，就是启动资金不够。", "你觉得镇上现在开个什么店最好？"]
BUSINESS_REPLY = {
    "interested": ["可以详细聊聊，回报率是多少？", "我有兴趣，找个时间去银行细谈。", "听起来可行，我可以帮你算算账。"],
    "cautious": ["风险有点大，我再考虑考虑。", "市场不太好，现在不是时候。"],
}

NEWS_OPEN = ["你看了今天的新闻吗？{headline}", "新闻站说{headline}，你怎么看？", "镇圈上都在传：{headline}"]
NEWS_REPLY = ["看了，挺让人意外的。", "媒体的话听一半就行。", "这事儿我觉得没那么简单。", "嗯，大家都在讨论。"]

PLAYER_REPLY = {
    "greet": ["你好呀！你是新来的吗？", "你好，我是{me}，有什么事吗？", "嗨！欢迎来星湾镇。"],
    "ask_name": ["我叫{me}，{job}。", "我是{me}，在镇上{job}。"],
    "ask_feel": ["我现在{mood}，{reason}。", "说实话，{mood}吧，{reason}。"],
    "ask_goal": ["我最大的心愿是{goal}。", "我一直想{goal}，希望能做到。"],
    "ask_town": ["星湾镇挺好的，就是{complaint}。", "小镇越来越热闹了，不过{complaint}。"],
    "ask_person": ["{person}？{opinion}", "你说{person}啊，{opinion}"],
    "default": ["嗯……你说得有道理。", "这个我得想想。", "哈哈，你这人真有意思。", "是吗？我还不知道呢。", "我不太懂你的意思，能再说说吗？"],
    "bye": ["好的，回头见！", "拜拜，常来玩！"],
}

REFLECT_PERSON = {
    "pos": ["{p}是个值得信赖的人，和{p}在一起很舒服。", "我和{p}越来越熟了，{p}{trait}，我挺欣赏的。", "{p}最近帮了我不少，我应该多关心{p}。"],
    "neg": ["{p}好像总是跟我过不去，我得离{p}远点。", "我对{p}有点失望。", "和{p}说话总是让我不舒服。"],
    "romance": ["我好像越来越在意{p}了……", "每次见到{p}，心跳都会加快。"],
}
REFLECT_SELF = {
    "good": ["最近的日子过得挺充实，我应该继续保持。", "我觉得自己在慢慢变好。", "小镇的生活比我想象的更有意思。"],
    "bad": ["最近总觉得很累，是不是该调整一下生活节奏？", "日子过得有点乱，我需要好好想想接下来要做什么。", "我好像有点迷失了。"],
    "goal": ["离「{goal}」还有很长的路，但我不会放弃。", "我得为「{goal}」做点实际的事情了。", "「{goal}」——也许是时候行动了。"],
    "money": ["钱越来越紧，得想办法开源节流。", "存款在慢慢变多，心里踏实了一些。"],
}

POST_TEMPLATES = {
    "coffee": ["在{place}来了杯咖啡，续命成功☕", "{place}的新品不错，推荐！", "周末的下午就该这样度过。"],
    "film": ["家人们！今天在{place}拍到了超美的画面！", "探店{place}，这波必须安利！", "星湾镇真是宝藏小镇，{place}绝了！"],
    "workout": ["今日打卡✅ 汗水不会骗人。", "健身第{n}天，坚持就是胜利！"],
    "park": ["{place}的晚霞太美了🌇", "在{place}散步，脑子终于清醒了。"],
    "work": ["又是忙碌的一天，打工人加油！", "加班中……求安慰。", "今天工作很顺利，开心。"],
    "mood_good": ["今天心情很好！", "生活偶尔也会给你小惊喜。", "感恩身边的每一个人。"],
    "mood_bad": ["有点累，想静静。", "今天不太顺……", "为什么事情总是不按计划来？"],
    "event": ["{event}！大家怎么看？", "刚听说{event}，震惊。", "关于{event}，我有话要说。"],
    "business": ["{place}今天有优惠活动，欢迎大家来玩！", "感谢大家对{place}的支持！新品上线啦～"],
    "politics": ["小镇的未来需要每个人的参与，记得投票！", "我觉得镇上的{policy}该好好讨论一下。", "支持{cand}！"],
    "festival": ["{fest}太热闹了！🎉", "今年的{fest}比去年还精彩！"],
    "love": ["遇见你，是这个季节最美的事。💕", "有人陪着的感觉真好。"],
}

COMMENTS = {
    "pos": ["哈哈哈太真实了", "赞！", "羡慕了", "下次带我一个！", "说得好👍", "支持！", "太可爱了"],
    "neu": ["路过", "嗯嗯", "有点意思", "真的假的？", "坐等后续"],
    "neg": ["又来博眼球了", "不敢苟同", "理性看待", "别带节奏"],
}

NEWS_TITLES = {
    "startup": "创业热潮：{a}创办「{b}」",
    "business_closed": "{b}宣布停业，员工何去何从？",
    "election": "选举结果揭晓：{a}当选星湾镇镇长",
    "policy": "新政出台：{b}",
    "marriage": "喜讯：{a}与{b}喜结连理",
    "birth": "新生命降临星湾：{a}家添丁",
    "crime": "警方通报：{b}",
    "migration": "新面孔：{a}搬到了星湾镇",
    "fired": "{a}失业，小镇就业形势引关注",
    "hired": "{a}入职{b}",
    "random": "{b}",
    "festival": "{b}圆满举办，居民热情高涨",
    "org": "新社团成立：{b}",
    "dating": "小镇恋情曝光？{a}与{b}走得很近",
    "construction": "新建筑落成：{b}",
    "departure": "{a}离开了星湾镇",
    "death": "讣告：{a}辞世",
    "default": "{b}",
}


class MockLLM:
    """所有 Mock 生成都集中在这里，只依赖 world.rng，结果可复现。"""

    def __init__(self, world):
        self.world = world

    @property
    def rng(self):
        return self.world.rng

    def warmth(self, a, b) -> str:
        rl = a.rel.get(b.id)
        if rl is None or (rl.familiarity < 8 and not rl.kin):
            return "stranger"
        if rl.affinity >= 20:
            return "warm"
        if rl.affinity <= -20:
            return "cold"
        return "neutral"

    # ------------------------------------------------------------ 对话 ----
    def line(self, ctx: dict) -> dict:
        """根据对话上下文生成一句台词：{utterance, intent, emotion, end_conversation}"""
        w = self.world
        rng = self.rng
        sp, ls = ctx["speaker"], ctx["listener"]
        step = ctx["step"]
        warm = self.warmth(sp, ls)
        warm3 = "neutral" if warm == "stranger" else warm
        addr = address(w, sp, ls)
        fill = {"addr": addr, "me": sp.name}
        kind, role = step["kind"], step["role"]
        emo = "平静"
        intent = "chat"
        text = ""

        if kind == "greet":
            if role == "open":
                h = clock.hour(w.t)
                pool = GREET["stranger"] if warm == "stranger" else (
                    GREET["morning"] if h < 10 and warm != "cold" and rng.random() < 0.5 else
                    GREET["night"] if h >= 21 and warm != "cold" and rng.random() < 0.5 else GREET[warm])
                text = pick(rng, pool).format(**fill)
                emo = "开心" if warm == "warm" else "冷淡" if warm == "cold" else "平静"
            else:
                text = pick(rng, GREET_REPLY[warm]).format(**fill)
                emo = "开心" if warm == "warm" else "冷淡" if warm == "cold" else "平静"
            intent = "greet"
        elif kind == "small":
            if role == "open":
                opts = []
                opts += WEATHER_TALK.get(w.weather.get("kind", "sunny"), [])
                opts += SEASON_TALK[clock.season(w.t)]
                b = w.buildings.get(sp.place) if sp.place else None
                if b:
                    opts += PLACE_TALK.get(b.kind, [])
                job = w.jobs.get(sp.job) if sp.job else None
                title = job.title if job else sp.occupation
                opts += WORK_TALK.get(title, [])
                text = pick(rng, opts)
            else:
                text = pick(rng, SMALL_REPLY[warm3])
                if warm3 == "warm" and rng.random() < 0.4:
                    job = w.jobs.get(sp.job) if sp.job else None
                    extra = WORK_TALK.get(job.title if job else sp.occupation, [])
                    if extra:
                        text += pick(rng, extra)
            emo = "轻松"
        elif kind == "goal":
            if role == "open":
                goal = step.get("goal") or "过好每一天"
                text = pick(rng, GOAL_SHARE).format(goal=_goal_phrase(goal))
                intent, emo = "share", "期待"
            else:
                text = pick(rng, GOAL_REPLY[warm3])
                intent, emo = "support" if warm3 == "warm" else "chat", "温暖" if warm3 == "warm" else "平静"
        elif kind == "interest":
            it = step.get("interest", "看书")
            if role == "open":
                text = pick(rng, INTEREST_SHARE).format(it=it)
                intent, emo = "share", "兴奋"
            else:
                key = "same" if it in ls_interests(sp) else warm3
                text = pick(rng, INTEREST_REPLY[key]).format(it=it)
                emo = "兴奋" if key == "same" else "平静"
        elif kind == "gossip":
            info = step.get("info_text", "")
            if role == "open":
                text = pick(rng, GOSSIP_OPEN).format(info=info)
                intent, emo = "gossip", "兴奋"
            else:
                known = step.get("known", False)
                if known:
                    key = "known"
                elif ls.p("A") < 0.4 and rng.random() < 0.4:
                    key = "doubt"
                else:
                    key = "new_pos" if step.get("valence", 0) >= 0 else "new_neg"
                text = pick(rng, GOSSIP_REPLY[key])
                emo = {"known": "平静", "doubt": "怀疑", "new_pos": "惊喜", "new_neg": "震惊"}[key]
                intent = "react"
        elif kind == "invite":
            f2 = {"when": step.get("when", "改天"), "place": step.get("place_name", "咖啡馆"), "act": step.get("act_label", "坐坐")}
            if role == "open":
                text = pick(rng, INVITE_OPEN).format(**f2)
                intent, emo = "invite", "期待"
            else:
                if step.get("accepted"):
                    text = pick(rng, INVITE_ACCEPT).format(**f2)
                    intent, emo = "accept", "开心"
                else:
                    text = pick(rng, INVITE_DECLINE)
                    intent, emo = "decline", "为难"
        elif kind == "compliment":
            if role == "open":
                text = pick(rng, COMPLIMENT).format(**fill)
                intent, emo = "flirt", "害羞"
            else:
                text = pick(rng, COMPLIMENT_REPLY[warm3])
                emo = "害羞" if warm3 == "warm" else "平静"
        elif kind == "confess":
            if role == "open":
                text = pick(rng, CONFESS_OPEN).format(**fill)
                intent, emo = "confess", "紧张"
            else:
                ok = step.get("accepted")
                text = pick(rng, CONFESS_ACCEPT if ok else CONFESS_DECLINE)
                intent, emo = ("accept", "幸福") if ok else ("decline", "抱歉")
        elif kind == "propose":
            if role == "open":
                text = pick(rng, PROPOSE_OPEN).format(**fill)
                intent, emo = "propose", "紧张"
            else:
                ok = step.get("accepted")
                text = pick(rng, PROPOSE_ACCEPT if ok else PROPOSE_DECLINE)
                intent, emo = ("accept", "幸福") if ok else ("decline", "犹豫")
        elif kind == "comfort":
            if role == "open":
                text = pick(rng, COMFORT_OPEN).format(**fill)
                intent, emo = "comfort", "关切"
            else:
                text = pick(rng, COMFORT_REPLY)
                intent, emo = "thank", "感动"
        elif kind == "argue":
            if role == "open":
                sub = step.get("sub", "personal")
                text = pick(rng, ARGUE_OPEN[sub]).format(policy_opinion=step.get("policy_opinion", "这么折腾"))
                intent, emo = "argue", "生气"
            elif role == "reply":
                text = pick(rng, ARGUE_REPLY)
                intent, emo = "argue", "恼火"
            else:
                text = pick(rng, ARGUE_SOFT)
                intent, emo = "reconcile", "无奈"
        elif kind == "politics":
            if role == "open":
                text = pick(rng, POLITICS_OPEN).format(mayor=step.get("mayor", "镇长"), policy=step.get("policy", "新政策"))
                intent, emo = "discuss", "认真"
            else:
                text = pick(rng, POLITICS_REPLY[step.get("stance_key", "neutral")]).format(mayor=step.get("mayor", "镇长"))
                intent = "opinion"
                emo = "认真"
        elif kind == "business":
            if role == "open":
                text = pick(rng, BUSINESS_OPEN)
                intent, emo = "business", "认真"
            else:
                text = pick(rng, BUSINESS_REPLY["interested" if step.get("interested") else "cautious"])
                intent, emo = ("deal", "兴奋") if step.get("interested") else ("hesitate", "谨慎")
        elif kind == "news":
            if role == "open":
                text = pick(rng, NEWS_OPEN).format(headline=step.get("headline", "镇上又有新鲜事了"))
                intent = "discuss"
            else:
                text = pick(rng, NEWS_REPLY)
            emo = "好奇"
        elif kind == "farewell":
            text = pick(rng, (FAREWELL if role == "open" else FAREWELL_REPLY)[warm3])
            intent = "bye"
            emo = "开心" if warm3 == "warm" else "平静"
        else:
            text = pick(rng, SMALL_REPLY[warm3])

        if kind not in ("confess", "propose", "argue") and rng.random() < 0.9:
            text = flavor(rng, sp, text)
        return {"utterance": text, "intent": intent, "emotion": emo, "end_conversation": kind == "farewell" and role != "open"}

    # ------------------------------------------------------------ 玩家对话 ----
    def reply_player(self, agent, text: str) -> dict:
        w, rng = self.world, self.rng
        job = w.jobs.get(agent.job) if agent.job else None
        jobname = f"在{w.buildings[job.building].name}当{job.title}" if job and job.building in w.buildings else f"是{agent.occupation or '普通居民'}"
        t = text
        if any(k in t for k in ("再见", "拜拜", "走了")):
            key = "bye"
        elif any(k in t for k in ("你好", "嗨", "hello", "Hi", "hi")):
            key = "greet"
        elif any(k in t for k in ("名字", "叫什么", "是谁", "做什么", "工作")):
            key = "ask_name"
        elif any(k in t for k in ("心情", "开心", "怎么样", "还好吗", "感觉")):
            key = "ask_feel"
        elif any(k in t for k in ("梦想", "目标", "想做", "心愿", "打算")):
            key = "ask_goal"
        elif any(k in t for k in ("小镇", "镇上", "星湾", "镇长", "选举")):
            key = "ask_town"
        else:
            key = "default"
            for other in w.agents.values():
                if other.id != agent.id and other.alive and other.name in t:
                    key = "ask_person"
                    break
        fill = {"me": agent.name, "job": jobname}
        if key == "ask_feel":
            v = agent.emotion.get("valence", 0)
            fill["mood"] = "挺开心的" if v > 0.3 else "有点低落" if v < -0.2 else "还行"
            low = min(agent.needs, key=lambda k: agent.needs[k])
            fill["reason"] = {"hunger": "就是有点饿", "energy": "就是有点累", "social": "就是好久没跟人好好聊天了",
                              "fun": "就是有点无聊", "hygiene": "想回去洗个澡", "safety": "最近心里不太踏实"}[low]
        if key == "ask_goal":
            fill["goal"] = _goal_phrase(agent.goals[0]["text"]) if agent.goals else "过好每一天"
        if key == "ask_town":
            st = w.stats[-1] if w.stats else {}
            fill["complaint"] = pick(rng, ["工作机会还不够多" if st.get("unemployment", 0) > 0.1 else "房租有点贵",
                                           "大家都太忙了", "晚上有点冷清", "新闻站的消息真真假假的"])
        if key == "ask_person":
            other = next(o for o in w.agents.values() if o.id != agent.id and o.alive and o.name in t)
            rl = agent.rel.get(other.id)
            fill["person"] = other.name
            if rl is None or rl.familiarity < 8:
                fill["opinion"] = "不太熟，只是见过几面。"
            elif rl.affinity > 40:
                fill["opinion"] = f"人很好！{rl.note or ''}"
            elif rl.affinity < -20:
                fill["opinion"] = f"别提了……{rl.note or ''}"
            else:
                fill["opinion"] = f"还行吧。{rl.note or ''}"
        out = pick(rng, PLAYER_REPLY[key]).format(**fill)
        return {"utterance": flavor(rng, agent, out, 0.3), "intent": "chat", "emotion": agent.emotion.get("label", "平静"),
                "end_conversation": key == "bye"}

    # ------------------------------------------------------------ 反思 ----
    def reflect(self, agent) -> list[str]:
        w, rng = self.world, self.rng
        out = []
        recent = agent.memory.recent(40)
        counts: dict[str, int] = {}
        for m in recent:
            for p in m.people:
                if p != agent.id and p in w.agents:
                    counts[p] = counts.get(p, 0) + 1
        if counts:
            pid = max(counts, key=counts.get)
            rl = agent.r(pid)
            p = w.agents[pid]
            if rl.romance > 45 and agent.romance_open:
                pool = REFLECT_PERSON["romance"]
            elif rl.affinity >= 10:
                pool = REFLECT_PERSON["pos"]
            else:
                pool = REFLECT_PERSON["neg"]
            trait = pick(rng, p.traits) if p.traits else "挺有意思"
            out.append(pick(rng, pool).format(p=p.name, trait=trait))
        v = agent.emotion.get("valence", 0)
        out.append(pick(rng, REFLECT_SELF["good" if v >= 0 else "bad"]))
        if agent.goals and rng.random() < 0.7:
            out.append(pick(rng, REFLECT_SELF["goal"]).format(goal=agent.goals[0]["text"]))
        if rng.random() < 0.3:
            out.append(pick(rng, REFLECT_SELF["money"][0 if agent.money + agent.deposit < 800 else 1:]))
        return out[:3]

    # ------------------------------------------------------------ 帖子 ----
    def post(self, agent, kind: str, **kw) -> str:
        pool = POST_TEMPLATES.get(kind) or POST_TEMPLATES["mood_good"]
        kw.setdefault("n", self.rng.randint(3, 120))
        kw.setdefault("place", "小镇")
        kw.setdefault("policy", "政策")
        kw.setdefault("cand", "候选人")
        kw.setdefault("fest", "节日")
        kw.setdefault("event", "镇上的新鲜事")
        return flavor(self.rng, agent, pick(self.rng, pool).format(**kw), 0.15)

    def comment(self, sentiment: str) -> str:
        return pick(self.rng, COMMENTS.get(sentiment, COMMENTS["neu"]))

    # ------------------------------------------------------------ 新闻 ----
    def news(self, reporter, events: list) -> dict:
        rng = self.rng
        ev = events[0]
        a = self.world.name_of(ev.actors[0]) if ev.actors else "居民"
        b = ev.data.get("title") or ev.text
        if ev.type in ("marriage", "dating") and len(ev.actors) > 1:
            b = self.world.name_of(ev.actors[1])
        tmpl = NEWS_TITLES.get(ev.type, NEWS_TITLES["default"])
        title = tmpl.format(a=a, b=b)[:40]
        lead = f"本报讯（记者 {reporter.name}）{clock.date_str(ev.t)}，{ev.text}。"
        body = [lead]
        comments = [
            "不少居民对此表示关注。", "这一消息在镇圈上引发热议。", "记者将持续跟进。",
            "有居民认为这将深刻影响小镇的未来。", "也有人对此持保留态度。",
        ]
        body.append(pick(rng, comments))
        for e in events[1:3]:
            body.append(f"另据了解，{e.text}。")
        if reporter.p("A") < 0.4 and rng.random() < 0.5:
            body.append(pick(rng, ["这背后是否另有隐情，值得每一位居民深思。", "镇政府对此尚未作出正式回应。"]))
        return {"title": title, "body": "".join(body)}

    def daily_report(self, day: int, events: list, stats: dict) -> dict:
        w = self.world
        head = events[0].text if events else "平静的一天，小镇一切如常"
        lines = [f"【头条】{head}。"]
        for e in events[1:5]:
            lines.append(f"· {e.text}。")
        wk = {"sunny": "晴朗", "cloudy": "多云", "rain": "有雨", "storm": "暴雨", "snow": "下雪", "fog": "大雾"}.get(w.weather.get("kind"), "晴")
        lines.append(f"【天气】今日{wk}，气温约 {w.weather.get('temp', 18):.0f}℃。")
        if stats:
            lines.append(
                f"【民生】人口 {stats.get('population', 0)}，平均幸福度 {stats.get('happiness', 0):.0f}，"
                f"失业率 {stats.get('unemployment', 0) * 100:.0f}%，当日 GDP {stats.get('gdp', 0):,.0f} 镇币。")
        hot = sorted(w.posts[-40:], key=lambda p: p.get("likes", 0), reverse=True)[:1]
        if hot:
            lines.append(f"【镇圈热议】{hot[0]['author_name']}：「{hot[0]['text'][:30]}」获 {hot[0].get('likes', 0)} 个赞。")
        return {"title": f"星湾日报 · 第{day + 1}天", "body": "\n".join(lines)}

    def speech(self, cand, platform: list[str]) -> str:
        rng = self.rng
        open_ = pick(rng, ["各位街坊邻居，", "亲爱的星湾镇居民们，", "大家好，"])
        mid = "我承诺：" + "；".join(platform) + "。"
        close = pick(rng, ["请把你们宝贵的一票投给我！", "让我们一起让星湾更好！", "星湾的未来，由我们共同决定！"])
        return flavor(rng, cand, open_ + mid + close, 0.4)

    def plan_thought(self, agent) -> str:
        rng = self.rng
        if agent.goals and rng.random() < 0.6:
            return f"今天也要为「{agent.goals[0]['text']}」努力。"
        return pick(rng, ["新的一天，按部就班吧。", "今天要好好照顾自己。", "希望今天能遇到点有意思的事。", "今天得早点把事情做完。"])


def ls_interests(agent) -> list:
    return agent.interests or []


def _goal_phrase(goal: str) -> str:
    return goal.rstrip("。")
