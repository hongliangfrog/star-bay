"""提示词模板加载：content/prompts/*.md，{key} 占位符。"""
from __future__ import annotations

from pathlib import Path


class _Safe(dict):
    def __missing__(self, key):
        return "{" + key + "}"


class Prompts:
    def __init__(self, content_dir: Path):
        self.dir = Path(content_dir) / "prompts"
        self.cache: dict[str, str] = {}

    def get(self, name: str) -> str:
        if name not in self.cache:
            p = self.dir / f"{name}.md"
            self.cache[name] = p.read_text(encoding="utf-8") if p.exists() else ""
        return self.cache[name]

    def style(self) -> str:
        """文风指南的精简版（只取"总基调"与"禁用"两节，控制 token）。"""
        if "_style" not in self.cache:
            full = self.get("style_guide")
            keep, on = [], False
            for ln in full.splitlines():
                if ln.startswith("## "):
                    on = ln[3:].strip() in ("总基调", "禁用")
                    if on:
                        keep.append(ln)
                    continue
                if on and ln.strip():
                    keep.append(ln)
            self.cache["_style"] = ("【文风要求】\n" + "\n".join(keep)) if keep else ""
        return self.cache["_style"]

    def render(self, tpl_name: str, **kw) -> tuple[str, str]:
        """模板用一行 `---USER---` 分隔 system 与 user 部分。

        只替换 {已知键} 形式的占位符，模板里的 JSON 示例（{"a": 1}）原样保留；{{ }} 仍按转义处理。
        v82：首参改名 tpl_name——原参数名 name 会与模板变量 {name} 的关键字传参相撞（mind/deep_talk）。
        """
        import re

        tpl = self.get(tpl_name)
        # v11：统一文风（style_guide.md 附加到 system 部分）
        style = self.style()
        if style and tpl_name != "style_guide":
            if "---USER---" in tpl:
                s0, u0 = tpl.split("---USER---", 1)
                tpl = s0.rstrip() + "\n\n" + style + "\n---USER---" + u0
            else:
                tpl = style + "\n---USER---\n" + tpl

        def sub(m):
            k = m.group(1)
            return str(kw[k]) if k in kw else m.group(0)

        text = re.sub(r"(?<!\{)\{([a-zA-Z_][a-zA-Z0-9_]*)\}(?!\})", sub, tpl).replace("{{", "{").replace("}}", "}")
        if "---USER---" in text:
            sys, user = text.split("---USER---", 1)
            return sys.strip(), user.strip()
        return "", text.strip()
