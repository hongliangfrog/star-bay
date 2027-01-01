#!/usr/bin/env python3
"""单机版打包（v11，v10 遗留）：

1) 服务器 → 单文件可执行（PyInstaller），内容目录 content/ 作为数据一并打包
2) 客户端 → Godot 导出（需要 export_presets.cfg 与导出模板；没有时跳过并提示）
3) 组装 dist/starbay/：
     starbay_server(.exe)    服务器
     content/                可修改的内容（模组友好）
     client/                 Godot 导出产物
     启动.sh / 启动.bat       一键启动（客户端也会自动拉起服务器，见 scripts/net/server_launcher.gd）

用法：python3 tools/package.py [--skip-client] [--skip-server]
依赖：pip install pyinstaller==6.16.0（仅打包机需要）
注意：打包产物不包含任何 API 密钥。模型档位：server.env（云端）→ 本机 Ollama（自动发现）→ 规则模板（见 README.txt）。
"""
from __future__ import annotations

import argparse
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist" / "starbay"
GODOT = os.getenv("GODOT", str(Path.home() / "tools/godot/Godot_v4.7.2-stable_linux.x86_64"))
EXE = ".exe" if platform.system() == "Windows" else ""


def build_server() -> bool:
    try:
        import PyInstaller  # noqa: F401
    except ImportError:
        print("✗ 未安装 PyInstaller：pip install pyinstaller==6.16.0")
        return False
    entry = ROOT / "server" / "starbay_entry.py"
    entry.write_text("import sys\nfrom town.__main__ import main\nif __name__ == '__main__':\n    sys.exit(main())\n", encoding="utf-8")
    sep = ";" if platform.system() == "Windows" else ":"
    cmd = [sys.executable, "-m", "PyInstaller", "--onefile", "--name", "starbay_server", "--clean", "--noconfirm",
           "--paths", str(ROOT / "server"), "--collect-submodules", "town",
           "--hidden-import", "websockets", "--hidden-import", "yaml",
           "--distpath", str(DIST), "--workpath", str(ROOT / "build" / "pyi"), "--specpath", str(ROOT / "build"),
           str(entry)]
    print("→", " ".join(cmd[:6]), "…")
    r = subprocess.run(cmd, cwd=ROOT / "server")
    entry.unlink(missing_ok=True)
    return r.returncode == 0


def build_client() -> bool:
    presets = ROOT / "client" / "export_presets.cfg"
    if not presets.exists():
        print("… 客户端：没有 export_presets.cfg（在 Godot 编辑器 → 项目 → 导出 里添加 Linux / Windows 预设后重试），跳过")
        return False
    out = DIST / "client" / ("starbay" + (".exe" if platform.system() == "Windows" else ".x86_64"))
    out.parent.mkdir(parents=True, exist_ok=True)
    preset = "Windows Desktop" if platform.system() == "Windows" else "Linux"
    r = subprocess.run([GODOT, "--headless", "--path", str(ROOT / "client"), "--export-release", preset, str(out)])
    return r.returncode == 0


def assemble() -> None:
    DIST.mkdir(parents=True, exist_ok=True)
    dst = DIST / "content"
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(ROOT / "content", dst)
    # 1.2：不再强制 --mock-llm。服务器按 server.env → 本机 Ollama（档位 B）→ 规则（档位 C）的顺序自己选（town/config.py）。
    (DIST / "启动.sh").write_text(
        "#!/usr/bin/env bash\ncd \"$(dirname \"$0\")\"\n"
        "if [ -f ./server.env ]; then set -a; . ./server.env; set +a; fi\n"
        "# 服务器由客户端的 ServerLauncher 拉起（带 --parent-pid，客户端退出它就存档退出）；这里先起会和它抢端口\n"
        "exec ./client/starbay.x86_64 \"$@\"\n", encoding="utf-8")
    os.chmod(DIST / "启动.sh", 0o755)
    (DIST / "启动.bat").write_text(
        "@echo off\r\ncd /d %~dp0\r\nif exist server.env for /f \"usebackq eol=# tokens=1,* delims==\" %%a in (\"server.env\") do set \"%%a=%%b\"\r\n"
        "client\\starbay.exe\r\n", encoding="utf-8")
    shutil.copy(ROOT / "server" / "server.env.example", DIST / "server.env.example")
    (DIST / "README.txt").write_text(
        "星湾 1.2 · 社交版试玩\n\n"
        "运行：双击「启动」（Linux 运行 ./启动.sh）。存档在 saves/。默认安全模式（低画质），暂停菜单 → 设置 里可以关。\n\n"
        "AI 居民用哪个模型（游戏启动后左下角会提示）：\n"
        "  A 云端：把 server.env.example 复制成 server.env，填上任一 OpenAI / Anthropic 兼容接口的地址和密钥；每小时 token 上限在里面。\n"
        "  B 本机（推荐，免费、离线）：安装 Ollama（https://ollama.com），运行 `ollama pull qwen3.5:2b`，有独立显卡最好。游戏会自动发现它。\n"
        "  C 规则：什么都不装也能玩，居民用内置模板说话，记忆、约定、晨报照常工作。\n\n"
        "按 P 打开手机：晨报 / 关系 / 约定。F1 查看按键。反馈请发给开发者：最喜欢的一件事、最烦的一件事、有没有「它记得我」的时刻。\n",
        encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--skip-server", action="store_true")
    ap.add_argument("--skip-client", action="store_true")
    a = ap.parse_args()
    ok = True
    if not a.skip_server:
        ok &= build_server()
    if not a.skip_client:
        build_client()
    assemble()
    print(f"{'✓' if ok else '⚠'} 产物：{DIST}")
    for p in sorted(DIST.iterdir()):
        print("   ", p.name)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
