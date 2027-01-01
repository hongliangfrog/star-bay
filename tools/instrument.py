"""给指定 GDScript 文件的 _process / _physics_process 包一层 Perf 计时（可恢复）。
用法：python3 tools/instrument.py on|off
on：在函数第一行插入 `Perf.begin("文件:函数")`，并把函数内所有 return 前和函数末尾插入 `Perf.end(...)`
为了简单可靠：改名原函数为 __p_<name>，新增同名包装函数调用它（不改原函数体）。
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "client" / "scripts"
MARK = "## [perf-wrap]"
FUNCS = ("_process", "_physics_process")


def on():
    n = 0
    for p in ROOT.rglob("*.gd"):
        if p.name in ("perf.gd", "smoke.gd"):
            continue
        s = p.read_text(encoding="utf-8")
        if MARK in s:
            continue
        changed = False
        for fn in FUNCS:
            m = re.search(rf"^func {fn}\((\w+)(: float)?\) -> void:", s, re.M)
            if not m:
                continue
            arg = m.group(1)
            s = s[:m.start()] + f"func __p{fn}({arg}: float) -> void:" + s[m.end():]
            zone = f"{p.stem}.{fn.strip('_')}"
            s += (f"\n\n{MARK}\nfunc {fn}(delta: float) -> void:\n"
                  f"\tPerf.begin(\"{zone}\")\n\t__p{fn}(delta)\n\tPerf.end(\"{zone}\")\n")
            changed = True
        if changed:
            if "const Perf" not in s:
                # 在 extends 行后加 preload
                s = re.sub(r"^(extends [^\n]+\n)", r'\1const Perf := preload("res://scripts/core/perf.gd")\n', s, count=1, flags=re.M)
            p.write_text(s, encoding="utf-8")
            n += 1
    print(f"instrumented {n} files")


def off():
    n = 0
    for p in ROOT.rglob("*.gd"):
        s = p.read_text(encoding="utf-8")
        if MARK not in s:
            continue
        s = s[: s.index("\n\n" + MARK)] + "\n" if ("\n\n" + MARK) in s else s
        # 一个文件可能有两段包装：循环去掉
        while ("\n\n" + MARK) in s:
            s = s[: s.index("\n\n" + MARK)] + "\n"
        for fn in FUNCS:
            s = re.sub(rf"^func __p{fn}\((\w+): float\) -> void:", rf"func {fn}(\1: float) -> void:", s, flags=re.M)
        s = s.replace('const Perf := preload("res://scripts/core/perf.gd")\n', "", 1)
        p.write_text(s, encoding="utf-8")
        n += 1
    print(f"restored {n} files")


if __name__ == "__main__":
    on() if sys.argv[1:] == ["on"] else off()
