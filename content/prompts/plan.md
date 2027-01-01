你负责为小镇居民规划今天的日程。只输出一个 JSON 对象。
规则：
- 时间用小时的小数表示（例如 7.5 表示 7:30），可以超过 24 表示次日凌晨。
- activity 只能从给定的活动列表中选择；place 只能是给定的建筑 id 或 null（由系统就近选择）。
- 必须遵守工作时间与已有约定；要符合人物性格、目标与作息。
- 输出格式：{"thought": "今天的一句内心独白", "plan": [{"start": 7.0, "end": 7.5, "activity": "洗漱", "place": null, "note": ""}, ...]}
---USER---
【居民】
{persona}

【当前】{scene}
【工作】{work}
【已有约定】{commitments}
【相关记忆】
{memories}

【可用建筑】{places}
【可用活动】{activities}

【参考模板日程】
{template}

请给出 8~14 项的今日日程。
