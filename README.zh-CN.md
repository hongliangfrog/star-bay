<div align="center">

# 星湾镇（Star Bay）

**单机 AI 居民社交生活模拟游戏**  
居民记得你说过的话 · 话会传开 · 每天 6 点收到《星湾晨报》 · 云端 / 本机 Ollama / 纯规则三档自动切换

<p>
  <a href="https://github.com/hongliangfrog/star-bay/releases/tag/v1.2.0"><img src="https://img.shields.io/badge/Release-v1.2.0%20Linux-2563eb?style=flat-square&logo=linux&logoColor=white" alt="Release v1.2.0" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-10b981?style=flat-square" alt="License MIT" /></a>
  <img src="https://img.shields.io/badge/Engine-Godot%204.7-478CBF?style=flat-square&logo=godotengine&logoColor=white" alt="Godot 4.7" />
  <img src="https://img.shields.io/badge/Server-Python-3776AB?style=flat-square&logo=python&logoColor=white" alt="Python" />
  <img src="https://img.shields.io/badge/AI-Ollama%20%7C%20OpenAI%20%7C%20Rules-0f172a?style=flat-square" alt="AI Support" />
</p>

<p>
  <a href="README.md">English</a> ·
  <a href="https://github.com/hongliangfrog/star-bay/releases/tag/v1.2.0">下载 Linux 版</a> ·
  <a href="#2-玩家能玩到什么社交版">玩法介绍</a> ·
  <a href="#3-ai-模型三档自动选择">AI 配置</a>
</p>

<table align="center">
  <tr>
    <td align="center"><img src="docs/assets/starbay-day.png" width="420" alt="星湾镇阳光白天实景" /></td>
    <td align="center"><img src="docs/assets/starbay-sunset.png" width="420" alt="星湾镇黄昏晚霞全景" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>阳光白天与剧情对话</b><br/>明亮清晨的中心广场与 NPC 互动</sub></td>
    <td align="center"><sub><b>黄昏晚霞与灯火</b><br/>星湾大桥、远山与渐亮的万家灯火</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/assets/starbay-people.png" width="420" alt="星湾镇 AI 居民关系与记忆" /></td>
    <td align="center"><img src="docs/assets/starbay-paper.png" width="420" alt="星湾镇《星湾晨报》" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>AI 智能体与关系卡</b><br/>记忆、心结、好感度与一键深聊</sub></td>
    <td align="center"><sub><b>AI 社会与《星湾晨报》</b><br/>每天 6 点汇总真实事件、约定与街谈巷议</sub></td>
  </tr>
</table>

</div>

---

单机「AI 居民社交生活模拟」：Godot 4.7 客户端 + Python 模拟服务器。你搬进外公留下的海边小城，城里的居民记得你说过的话、答应过的事，话还会传开；小城底下藏着「星核」的秘密，把外星入侵、山海异兽和 2056 的机器人连在一起。

> **开源协议**：[MIT License](LICENSE) · **当前版本**：1.2.0 社交版（Godot 4.7 客户端 + Python 模拟服务器）。
> - 内容和流程已完整可玩，支持云端 OpenAI/Anthropic 兼容 API、本机 Ollama（如 `qwen3.5:2b`）和纯规则兜底三档自动切换。
> - 性能提示：当前版本仍在持续优化帧率与卡顿问题，欢迎 PR 与 Issue。

## 1. 这一版是什么

**两层结构：社交是主干，冒险是枝叶。** 1.2 只打磨社交主干；冒险线（2056 主线关卡 / 星湾保卫战 / 山海录 / 跑酷与载具）代码、资源、存档全部保留，默认停放。

- 停放开关：`content/world.yaml` 的 `features.adventure: true` 即恢复全部冒险内容（另有 `features.saga_2056`）。停放期间冒险系统的存档段原样保留，打开后能读回（`server/tests/test_p1_park.py`）。
- 冒险线回归顺序（D8）：2056 主线关卡 → 保卫战 → 山海录 → 街头运动与载具，每条回归时必须同时接上「社交 → 冒险」和「冒险 → 社交」。

## 2. 玩家能玩到什么（社交版）

| 内容 | 说明 | 代码 / 数据 |
|---|---|---|
| 主线《外公的图书室》 | 序章《初到星湾》+ 第一章一封来信 + 第二章外公的老友（要深聊一次、兑现一个约定）+ 第三章一起建一座城（要解开一位居民的心结）+ 终章（读晨报、回书房，留下星核钩子） | `content/story/prologue.yaml`、`starbay_main.yaml` |
| 《星湾晨报》 | 每天 6 点送到手机；昨天真实发生的事，你参与的排前面；约定兑现 / 爽约、你和谁成了朋友会上报；「街谈巷议」是关于你的传闻 | `server/town/systems/ledger.py` |
| 关系卡 | 手机「关系」：每位居民的关系、好感、TA 记得的和你有关的事、当前心结与进度、已解锁的秘密，一键深聊 | 同上 |
| 约定与邀约 | 每天 1~2 位认识你的居民主动约你（苏晴约试桂花拿铁、王建国约下棋……）；答应了 TA 会按时去，你到了好感 +5 并上晨报，没去算爽约 | `systems/invites.py`、`content/life/invites.yaml` |
| TA 的秘密 | 第一次成为「朋友」「挚友」时居民告诉你一个秘密（10 人 × 2 条，几条是星核线索），写进双方记忆，深聊时会接着聊 | `content/life/secrets.yaml` |
| 深聊 | 和居民长聊；结束后显示「这次聊天的结果」（好感变化、TA 记住的事、新约定、心结进展） | `agents/dialogue_llm.py`、`client/scripts/ui/deep_chat.gd` |
| 心结 / 传话 / 记得你 | v12 起的「话语即行动」：每位核心居民一个烦恼，真诚的话能打动 TA；你说的话会被转告给第三人；见面时 TA 会提起旧事 | `systems/words.py` |
| 居民心智 | 头顶 💭 想法，只给你附近的人生成 | `systems/mind.py` |
| 人生经营 | M：钱包 / 零工 / 我的家（买家具摆放）/ 我的店（开店分红） | `client/scripts/ui/life_panels_v82.gd` |
| 日常 | 咖啡馆点单、坐公交 / 地铁 / 出租车、自行车、睡觉、拍照发星湾圈、节庆、猫、观星、钢琴等 | `client/scripts/world/`、`interior/` |

## 3. AI 模型（三档，自动选择）

| 档位 | 怎么用 | 实测 |
|---|---|---|
| A 云端 | 复制 `server/server.env.example` 为 `server/.env`，填任一 OpenAI / Anthropic 兼容接口 | 百炼 qwen3.8-flash：评测 28/30 |
| B 本机 | 装 Ollama 并 `ollama pull qwen3.5:2b`，没有 A 配置时自动发现（`LLM_AUTO_LOCAL=0` 关闭） | GTX 1060 上 33 token/s、首字约 0.25 s，和游戏同跑不掉帧；评测 28/30；纯 CPU 只有 2.6 token/s，不可用 |
| C 规则 | 什么都不装 | 居民用模板说话；深聊会接住话题并提起 TA 记得的事；记忆、约定、晨报照常工作 |

- 游戏连上服务器后左下角提示当前档位。本机推理模型必须关「思考」：`LLM_REASONING_EFFORT=none`（自动发现时已设）。
- 花费控制：每小时 / 每日 token 上限（`LLM_HOURLY_TOKEN_BUDGET` 默认 20 万）；后台调用（居民闲聊、心智、计划）最多用 60%，剩下留给你的对话；居民闲聊只在你 30 米内才用模型，心智只想 60 米内的人、按现实时间限流（`content/tuning.yaml` 的 `mind` 段）。
- 用量日志只记 token、耗时和调用来源，不记内容：`<data_dir>/logs/llm_usage.jsonl`，`python3 tools/llm_cost.py <日志>` 按来源汇总。改限流前一小时约 170 万 token、7 分钟撞上限；改后估算 30–50 万 token/小时（推算，未长时间实测）。详见 `docs/p0-baseline-20261029.md`。
- 评测：`tools/ai_eval.py`（30 条：不出戏、记得事实、注入抵抗等），结果在 `docs/ai_eval/`。

## 4. 按键（社交版）

F1 随时查看（社交版只列有效的键；冒险键在停放时不响应）。

| 键 | 作用 |
|---|---|
| WASD / Shift / Space / 右键拖动 | 移动 / 跑 / 跳 / 转视角 |
| E | 对话 / 进门 / 坐下 / 使用家具 / 点单；对话面板里「💬 深聊」 |
| P | 手机：晨报 / 关系 / 约定 / 消息 / 目标 / 地图 |
| M | 人生经营：钱包 / 零工 / 我的家 / 我的店 |
| J / B / T / I | 出行面板 / 上下自行车 / 快进 1 小时 / 背包 |
| F12 / Z / Esc | 照片模式 / 探索手册 / 暂停菜单（存档、设置、操作说明） |

## 5. 运行与打包

```bash
./start.sh            # 开发机启动（客户端 ServerLauncher 自动拉起本地服务器）
./start.sh --safe     # 安全模式：低画质 + 关装饰系统
cd server && .venv/bin/python -m town --mock-llm   # 单独起服务器（规则档）
```

- 环境：Godot 4.7.2（`GODOT` 环境变量，默认 `$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64`）、Python 3.12（`server/.venv`）、Blender 5.2.2（只在重新生成模型时需要）。
- 打包：`/data/tmp/pyi-venv/bin/python tools/package.py` → `dist/starbay/`；导出版默认安全模式，`启动.sh` 只起客户端（由客户端拉起服务器、退出时一起退出），附 `server.env.example` 和 README.txt。环境准备见 `docs/release-standalone-20261029.md`，发布说明见 `docs/release-1.2.md`。
- **注意**：现有的 `dist/starbay-1.2.0-linux-x86_64.tar.gz` 是 2026-10-31 上午第一轮试玩修复后打的，**不含**之后的第二轮修复（公交车碰撞、自动补碰撞、门口通道、文字压缩等），发给别人前要重新打包。

## 6. 测试与自动试玩

```bash
cd server && .venv/bin/python -m pytest -q       # 服务器单测（140 个）
bash tools/check_scripts.sh                      # 无界面编译检查所有 GDScript
python3 tools/validate_content.py                # content/ 数据校验
python3 tools/story_audit.py                     # 剧情数据检查
tools/smoke.sh social | adventure                # 冒烟：社交套（默认）/ 冒险套（确认停放的代码没坏）
tools/playtest.sh <输出目录> [mock|local]        # 自动试玩：新玩家从首启走到终章 + 第二天晨报 / 邀约，逐步截图
PLAYTEST_ARGS=--playtest-walk  tools/playtest.sh <目录>   # 每栋楼从门前 10 m 物理走到门口
PLAYTEST_ARGS=--playtest-audit tools/playtest.sh <目录>   # 穿模扫描：看得见却能穿过去的东西
PLAYTEST_ARGS=--playtest-ui    tools/playtest.sh <目录>   # 界面巡检：每个面板 / 页签截图，查文字被压没、出屏、字叠字
PLAYTEST_ARGS=--playtest-flows tools/playtest.sh <目录>   # 真实流程：咖啡馆点单、坐公交上下车、站在公交路线上、回家睡觉
```

- 自动试玩需要显卡和显示器（`DISPLAY=:1`），跑前用 `/data/workspace/ai_lm/system/lock.sh gpu` 拿锁；凌晨 02:00–06:00 不跑。
- 自动试玩只在 `TOWN_DEBUG=1`（`playtest.sh` 自动设置）时允许跳过还没自动化的界面步骤和瞬移，正常游戏不受影响。
- `CB_TRACE=1` 打印每个网络回调的标签，用来追偶发的「Lambda capture was freed」。

**最近一次完整回归（2026-10-31，提交 `3931b75`）**

| 项 | 结果 |
|---|---|
| pytest | 140 过（`test_market_fills_missing_supermarket` 整套跑时偶发失败，1.0 起就有，单独跑必过） |
| 剧情自动试玩 | 主线从序章走到终章，0 脚本错误、0 服务器报错；失败项是自动驾驶本身（王建国在楼里时脚本在门外搭话；第二天快进被事件打断，没走到邀约那步） |
| 走路测试 | 61 栋楼 59 栋能走到门口（家居馆、学校门口各有一处挡路，未修） |
| 穿模扫描 | 「看得见却能穿过」从 1100+ 处降到 22–33 处，剩下的是摩天轮、电视塔、拱桥的大件和人物 |
| 界面巡检 | 29 个面板 / 页签，1 处问题（对话面板底部出屏，已改未验证，见下） |
| 真实流程 | 点单、公交上下车、睡觉 11/11 通过 |
| 冒烟 | 社交套通过；冒险套这一轮因超时没跑完（之前几轮都通过） |

**未提交、未验证的改动**（编译通过，还没跑试玩确认）：`client/scripts/ui/dialogue_ui.gd`（对话面板高度随内容）、`client/scripts/world/character.gd`（镜头近时气泡按距离缩小）、`client/scripts/debug/playtest.gd`（自动驾驶进楼找人、第二天快进重试、门口判定放宽到 3 m）。

## 7. 1.2 期间修掉的玩家可见问题

- **碰撞**：人能穿过公交车（加碰撞，夜里停运时关掉）；全城约 700 处树干、柱子、摊位能直接穿过（世界建好后自动补碰撞，矮的长椅 / 灌木不补，门前通道不补）；城市元素不再摆在楼门口挡路；下车不会落进车厢。
- **界面**：首启须知被切在左上角；建角页发型 / 配饰空白、起点卡重叠且描述看不见、「开始生活」被挤出屏幕；对话选项叠在一起；全局「自动换行 / 省略号文字被压成 0 宽高」（`client/scripts/ui/label_fix.gd`）；室内名字和对话气泡太大糊住画面；主角头顶飘着大笑脸；深聊窗口好感数字不一致；今日小结空行；旁白字幕露出 `[/color]`；章节结算卡改为显示社交进度。
- **消息与节奏**：晨报 / 邀约 / 秘密的提示从未送达客户端（消息没转发）；开局弹「未知消息类型」；快进时心情提示每秒刷一条；第 1 天弹「迈入新纪元」；社交版不再出现城市纪元条和山海录午夜剧情；心动事件要求真的见过面、人在身边；邀约每天都有、不悄悄扣好感；「找某人」的目标光柱跟着人走。
- **逻辑**：主人公闲置挨饿后会被人口系统「病逝」移出世界（偶发测试失败的根因）。
- **AI**：后台调用就近与限流、预算给玩家对话留 40%；规则档深聊不再答非所问；本机模型「思考」导致正文为空。

## 8. 已知问题（离用户版还差什么）

1. **卡顿（致命）**：GTX 1060、中画质，机器空闲时约 16.5 fps，机器有别的负载时 4–10 fps，自动试玩中 7–50 fps 波动；目标是安全模式 ≥ 30 fps。主要开销在约 130 个在播骨骼动画、200 多个非静态碰撞体、约 100 个点光源和 1.5 万个网格（`docs/perf-g2-20261029.md`、`docs/p0-baseline-20261029.md`）。小改动（删无用骨骼模拟器、灯光淡出）效果在测量噪声内；要靠静态合批、远处人物换简模。**需要一个机器空闲的时段专门测和改。**
2. **没有真人玩过**：所有验证都是自动试玩 + 截图目检。手感、节奏、好不好玩、「它记得我」的时刻是否成立，需要你亲自玩 30 分钟，再找 2 位朋友试玩。
3. **还没覆盖的流程**：开店、布置家具、请愿捐款、翻书架、坐地铁 / 火车的界面没有自动走过；服务、商店等面板可能还有同类文字显示问题。
4. **小问题**：家居馆、学校门口各有一处挡路；摩天轮 / 电视塔 / 拱桥部分结构能穿过；第三章进行到一半的旧存档会多做一个目标；本机 2B 模型偶尔搞混角色；偶发一条「Lambda capture was freed」报错（重跑不复现）；只有 Linux 包。

## 9. 目录与文档

| 目录 | 说明 |
|---|---|
| `client/` | Godot 4.7 工程（scripts / scenes / shaders / assets）；`scripts/debug/` 是冒烟、自动试玩、穿模扫描等工具 |
| `server/` | Python 模拟服务器（`town/` 仿真、经济、LLM 网关；`tests/` pytest，`tests/ai_eval/` 评测用例） |
| `content/` | 数据与配置（world.yaml 系统与开关、tuning.yaml、story、agents、life、prompts 等） |
| `tools/` | 检查、冒烟、试玩、打包、Blender 生成（`tools/README.md`） |
| `doc/` | 设计与迭代记录（`产品收敛与升级计划_20261029.md`、`设计一页纸_1.2.md`、`迭代_vXX.md`） |
| `docs/` | 实测与发布：`p0-baseline-20261029.md`、`perf-g2-20261029.md`、`release-1.2.md`、`ai_eval/` |

存档：客户端 `user://`（Linux 为 `~/.local/share/godot/app_userdata/数字小镇/`）；服务器 `server/data/current.json`（打包版在 `saves/`），旧档缺字段读档时自动补齐。

资源生成（Blender）：`bash tools/build_assets.sh`；v82 人物与 60 种城市元素见 `tools/blender/char_v82.py`、`city_v82.py`（命令在 `RELEASE_1.0.md`）。
