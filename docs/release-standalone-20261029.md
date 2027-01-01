# 星湾单机测试版（Linux x86_64）发布说明 · 2026-10-29

## 怎么打包

```bash
# 一次性准备
#   Godot 4.7.2 导出模板：只需要 linux_{debug,release}.x86_64（+ windows_*_x86_64.exe 备用），
#   放在 ~/.local/share/godot/export_templates/4.7.2.stable/（本机是指向 /data/family_ai/godot/export_templates 的软链）
#   打包用的干净虚拟环境（不要用 --system-site-packages，否则 PyInstaller 会把系统里的大包全收进去，服务器从 14 MB 变成 2.8 GB）：
python3 -m venv /data/tmp/pyi-venv
/data/tmp/pyi-venv/bin/pip install pyinstaller==6.16.0 websockets==15.0.1 openai==2.44.0 PyYAML==6.0.2 python-dotenv==1.2.2

# 打包
/data/tmp/pyi-venv/bin/python tools/package.py      # 产物在 dist/starbay/（不入库）
```

导出预设在 `client/export_presets.cfg`（Linux、Windows Desktop 两个）。

## 产物

| 文件 | 大小 | 说明 |
|---|---|---|
| `client/starbay.x86_64` + `starbay.pck` | 214 MB | Godot 导出的客户端 |
| `starbay_server` | 14 MB | 模拟服务器（PyInstaller 单文件） |
| `content/` | 564 KB | 可改的内容（模组友好） |
| `启动.sh` / `启动.bat` | — | 一键启动：先起服务器（`--mock-llm`），再起客户端 |
| `saves/` | — | 第一次运行后生成的存档 |

## 验证（干净目录 `/data/tmp/starbay-test`，从 dist 拷出来，不依赖仓库）

- 只双击客户端：2 秒连不上本地服务器 → 自动拉起同目录 `starbay_server`（带 `--content-dir ../content --data-dir ../saves`）→ 世界加载，25 秒巡航正常。
- 0 条 SCRIPT ERROR。
- 客户端退出后 5 秒内服务器自己存档退出，没有残留进程（`saves/current.json` 已写出）。
- 服务器测试 117/117；客户端脚本全部编译通过。

## 这一版修了什么

- **服务器残留**：以前客户端被强退或崩溃时，自动拉起的服务器会一直留在后台。现在客户端把自己的进程号传给服务器（`--parent-pid`），
  服务器每 2 秒看一次，客户端没了就正常存档退出。Windows 上用 `OpenProcess` 判断（`os.kill(pid, 0)` 在 Windows 上会直接结束目标进程，不能用）。
- 性能小改动见 `docs/perf-g2-20261029.md`。

## 已知问题

- **帧率低**：GTX 1060 中画质约 16–19 fps，低画质约 22 fps，离 60 fps 的验收线很远；原因和改造方向见 `docs/perf-g2-20261029.md`。
- **只有 Linux 包**：Windows 客户端可以在这台机器上导出（预设和模板都有），但 `starbay_server.exe` 必须在 Windows 上用 PyInstaller 打，不能交叉编译。
- 单机版默认 Mock 大模型；要接真模型按 `README.txt` 配 `LLM_PROXY_URL` / `LLM_PROXY_TOKEN`。
- `--perf` 调试模式在打包版里写 `shots/` 会报 "Could not create directory"，只影响开发者测帧，玩家不会用到。
- 服务器测试 `test_market_fills_missing_supermarket` 在整套跑时偶尔失败一次（单独跑和再跑整套都过），和这次改动无关，原因还没查。
