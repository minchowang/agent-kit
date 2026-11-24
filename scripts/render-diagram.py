#!/usr/bin/env python3
"""按 agent-kit 的统一样式出图。

用法：python3 scripts/render-diagram.py <文件或目录>...
.mmd 用 templates/diagrams/mermaid.json 渲染出同名的 .svg 和 .png。
手写的 .svg 先把 templates/diagrams/style.css 写进文件里的样式标记之间，再导出同名 .png。
目录只处理其中的 .mmd 和 .svg；和 .mmd 同名的 .svg 是渲染产物，不再处理。
"""
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STYLE_DIR = os.path.join(ROOT, "templates", "diagrams")
BEGIN, END = "/* agent-kit:style-begin */", "/* agent-kit:style-end */"
HINTS = {
    "mmdc": "npm install -g @mermaid-js/mermaid-cli",
    "rsvg-convert": "brew install librsvg，或 apt install librsvg2-bin",
}


def need(tool):
    if shutil.which(tool):
        return True
    print(f"提示：没有安装 {tool}，已跳过。安装命令：{HINTS[tool]}", file=sys.stderr)
    return False


def render_mmd(path):
    if not need("mmdc"):
        return False
    base = os.path.splitext(path)[0]
    config = os.path.join(STYLE_DIR, "mermaid.json")
    for out, extra in ((base + ".svg", []), (base + ".png", ["-s", "2"])):
        r = subprocess.run(["mmdc", "-q", "-i", path, "-o", out, "-c", config, "-b", "#faf9f5"] + extra,
                           capture_output=True, text=True)
        if r.returncode != 0:
            print(f"{path}: 渲染失败：{(r.stderr or r.stdout).strip()[:200]}", file=sys.stderr)
            return False
        print(f"已生成：{out}")
    return True


def apply_style(path):
    css = open(os.path.join(STYLE_DIR, "style.css"), encoding="utf-8").read().strip()
    text = open(path, encoding="utf-8").read()
    block = f"{BEGIN}\n{css}\n{END}"
    if BEGIN in text and END in text:
        text = re.sub(re.escape(BEGIN) + r".*?" + re.escape(END), lambda _: block, text, count=1, flags=re.S)
    else:
        text = re.sub(r"<svg\b([^>]*?)\s*/>", r"<svg\1></svg>", text, count=1)
        text = re.sub(r"(<svg\b[^>]*>)", lambda m: m.group(1) + f"\n  <style>{block}</style>", text, count=1)
    open(path, "w", encoding="utf-8").write(text)


def render_svg(path):
    apply_style(path)
    print(f"已套用统一样式：{path}")
    if not need("rsvg-convert"):
        return False
    out = os.path.splitext(path)[0] + ".png"
    r = subprocess.run(["rsvg-convert", "-z", "2", "-o", out, path], capture_output=True, text=True)
    if r.returncode != 0:
        print(f"{path}: 导出失败：{r.stderr.strip()[:200]}", file=sys.stderr)
        return False
    print(f"已生成：{out}")
    return True


def collect(args):
    files = []
    for arg in args:
        if os.path.isdir(arg):
            names = sorted(os.listdir(arg))
            stems = {os.path.splitext(n)[0] for n in names if n.endswith(".mmd")}
            for n in names:
                if n.endswith(".mmd") or (n.endswith(".svg") and os.path.splitext(n)[0] not in stems):
                    files.append(os.path.join(arg, n))
        elif os.path.exists(arg):
            files.append(arg)
        else:
            print(f"提示：{arg} 不存在，已跳过。", file=sys.stderr)
    return files


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if argv else 2
    ok = True
    for path in collect(argv):
        if path.endswith(".mmd"):
            ok = render_mmd(path) and ok
        elif path.endswith(".svg"):
            ok = render_svg(path) and ok
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
