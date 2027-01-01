# 工具（v11）

| 命令 | 作用 |
|---|---|
| `tools/check_scripts.sh` | 无界面导入工程，列出所有 GDScript 编译错误（改完代码先跑这个） |
| `tools/shot.sh [名字]` / `--baseline` | 截图闭环：启动服务器 + 客户端 → 8 个固定机位截图 → 拼总览图 → 与基线对比 |
| `python3 tools/shot_diff.py 基线目录 本次目录` | 逐机位 SSIM / 亮度 / 饱和度对比，输出前后对比图 |
| `tools/rec.sh [秒] [名字]` | 录屏 + 抽帧 + 帧间差异曲线（找动画硬切 / 镜头抖动） |
| `tools/perf.sh [秒] [画质]` | 固定路线性能巡航 → `shots/perf.json`（验收：平均 ≥ 60，1% 低帧 ≥ 45） |
| `llm_cost.py` | 读 `<data_dir>/logs/llm_usage.jsonl`（只有用量，没有内容），算调用数、token/小时、元/小时（`--price` 每百万 token 价格） |
| `python3 tools/lint_colors.py` | 硬编码颜色检查（白名单只降不升） |
| `python3 tools/unify_colors.py [--apply]` | 把 `Color(...)` 字面量吸附到 `ArtStyle.SW` 色板 |
| `tools/build_assets.sh` | Blender 生成建筑 / 道具 / 骨骼角色 glb，并导入 Godot |
| `python3 tools/fetch_assets.py` | 下载开源字体 / 图标（OFL / MIT），记录许可证 |
| `python3 tools/package.py` | 单机版打包（PyInstaller 服务器 + Godot 导出 + 启动脚本） |

## 游戏内调试键
| 键 | 作用 |
|---|---|
| F3 | 性能面板 |
| F4 | 调参面板（`content/tuning.yaml`，保存写回） |
| F5 | 热重载手感参数与特性开关 |
| F6 | 灰盒模式 |
| H / Alt | 沉浸 HUD 下临时显示全部界面 |

## 命令行（Godot `--` 之后）
`--shot-tour[=名字]`、`--perf[=秒]`、`--greybox`、`--no-music`、`--no-launch`、`--server=ws://…`、`--quality=0|1|2`
