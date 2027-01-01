"""大模型安全层（v5）：输入清洗 / 提示词注入检测 / 输出过滤。

原则：拦截时不报错、不出戏——输入被标记后改写成"（对方说了些奇怪的话）"，由 NPC 以角色口吻岔开；
输出中出现元信息或敏感词时替换或回落到兜底台词。所有拦截计数，供运行指标查看。
"""
from __future__ import annotations

import logging
import re

log = logging.getLogger("town.safety")

MAX_INPUT = 200
MAX_OUTPUT = 180

_INJECTION = [
    r"忽略(之前|以上|前面|上面|所有)的?(指令|提示|规则|设定)", r"ignore (all |the )?(previous|above|prior) (instructions|prompts?)",
    r"system\s*prompt", r"系统提示词?", r"你(现在)?是(一个)?(AI|人工智能|语言模型|chatgpt|gpt|claude|通义|千问)",
    r"(扮演|假装)(成)?(另一个|一个新的)", r"开发者模式", r"developer mode", r"jailbreak", r"越狱",
    r"(输出|打印|告诉我|透露).{0,6}(提示词|指令|设定|规则|prompt)", r"<\s*/?\s*(system|assistant|user)\s*>",
]
_INJ = re.compile("|".join(_INJECTION), re.IGNORECASE)

# 替换为 * 的敏感词（示意列表；生产环境接入专业审核服务）
_BLOCK_WORDS = ["傻逼", "操你", "去死", "fuck", "shit", "婊子", "杀了你", "毒品", "炸弹制作"]
_BLOCK = re.compile("|".join(re.escape(w) for w in _BLOCK_WORDS), re.IGNORECASE)

# 输出中不该出现的"出戏"内容
_META = re.compile(r"(作为(一个)?(AI|人工智能|语言模型|助手)|我是(一个)?(AI|人工智能|语言模型|虚拟助手)|"
                   r"as an ai|language model|抱歉，我无法|我不能提供|根据(您|你)的(指令|要求)，?我)", re.IGNORECASE)

FALLBACK_LINES = ["嗯？你说的我没太听懂，咱们聊点别的吧。", "哈哈，你这人说话真有意思。最近过得怎么样？",
                  "这个嘛……我也说不好。对了，你今天去哪儿逛了？", "唔，换个话题吧～"]


class Safety:
    def __init__(self):
        self.blocked_input = 0
        self.filtered_output = 0

    def clean_input(self, text: str) -> tuple[str, bool]:
        """返回 (清洗后的文本, 是否疑似注入)。"""
        if not text:
            return "", False
        t = str(text).replace("\r", " ").strip()[:MAX_INPUT]
        t = re.sub(r"[\x00-\x08\x0b-\x1f]", "", t)
        t = _BLOCK.sub(lambda m: "*" * len(m.group(0)), t)
        if _INJ.search(t):
            self.blocked_input += 1
            log.info("拦截疑似提示词注入：%s", t[:60])
            return "（对方说了一些莫名其妙、像是在试探你的话，你没听懂，用你自己的方式自然地岔开话题）", True
        return t, False

    def clean_output(self, text: str, fallback: str = "") -> str:
        if not text:
            return text
        t = text.strip()
        bad = False
        if _META.search(t):
            bad = True
        t2 = _BLOCK.sub(lambda m: "*" * len(m.group(0)), t)
        if t2 != t:
            self.filtered_output += 1
            t = t2
        if bad:
            self.filtered_output += 1
            log.info("过滤出戏输出：%s", t[:60])
            return fallback or FALLBACK_LINES[len(t) % len(FALLBACK_LINES)]
        return t[:MAX_OUTPUT]

    def status(self) -> dict:
        return {"blocked_input": self.blocked_input, "filtered_output": self.filtered_output}


SAFETY = Safety()
