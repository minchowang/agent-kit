#!/usr/bin/env python3
"""检查交付文档里机械可查的问题，有问题时退出码为 1。

用法：python3 scripts/doc-check.py [--recent 分钟] [--no-external] <文件或目录>...
目录只检查其中的 SURVEY.md、DESIGN.md 和 delivery.md，跳过以点开头的目录（例如 .last）。
也可以直接检查 .mmd、.svg、.puml 和 .board.json；检查 DESIGN.md 时一并检查同级 diagrams/ 里的图是否用了统一样式。
不存在的路径提示后跳过。
"""
import functools
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

CJK = "一-鿿"
RULES = [
    ("占位符", re.compile(rf"<(?:[^<>\s][^<>\n]*)?[{CJK}](?:[^<>\n]*[^<>\s])?>")),
    ("空表格行", re.compile(r"^\|(\s*\|)+\s*$")),
    ("编号标签", re.compile(r"(?<![A-Za-z0-9_./#-])(?<!年)(?<!年 )(?<!FY\d\d )(?<!FY\d{4} )(?!(?:C4|D2)(?![A-Za-z0-9]))(?:[ACDQ]\d{1,2}|T0\d)(?![A-Za-z0-9])(?!\s*留存)")),
    ("修改痕迹", re.compile(r"已更新|已修改|已调整|已补充|[（(](新增|更新|修改|删除)[)）]|按评审意见|根据评审意见|原方案|上一版|之前的版本|v\d+\s*版|~~|TODO|TBD|待补充")),
    ("元话语", re.compile(r"本文将|本文档将|下面我们|接下来我们|值得注意的是|需要注意的是|综上所述|总而言之|总的来说|总之|简而言之|一句话总结|总结一下|概括来说|值得深思|值得玩味|引人深思|发人深省|令人深思|不禁要问|好问题|希望(这|以上)?对你有(所)?帮助")),
    ("中文夹半角标点", re.compile(rf"[{CJK}][,;:!?]|[,;:!?][{CJK}]")),
    ("空标题", re.compile(r"^#+\s.*(核心价值|痛点|亮点|抓手)")),
    ("标题编号", re.compile(r"^#{1,6}\s*([一二三四五六七八九十]+、|第[一二三四五六七八九十\d]+[章节步刀条]|其[一二三四五六七八九十]|[一二三四五六七八九十\d]+(板斧|刀))")),
    ("标题破折号", re.compile(r"^#{1,6}\s.*——")),
    ("状态行", re.compile(r"^(状态|更新)[:：]")),
]
CONTRAST = re.compile(r"不是[^。；\n]{1,20}?而是|(看似|表面上)[^。；\n]{1,20}?实则|不在[^。；\n]{1,20}?而在|你以为[^。；\n]{1,20}?其实")
SKELETON = re.compile(r"首先.{0,300}?其次.{0,300}?最后", re.S)
BOLD = re.compile(r"\*\*[^*\n]+\*\*")
BOLD_COLON = re.compile(r"^\s*(?:[-*]\s*)?\*\*[^*\n]+(?:\*\*\s*[：:]|[：:]\*\*)")
EMPTY_SECTION = re.compile(r"^(无|暂无|不涉及|N/A)[。.]?$")
LONG_PARAGRAPH = 250
URL = re.compile(r"<https?://[^>]*>|\(https?://[^)]*\)|https?://\S+")
IMAGE = re.compile(r"!\[[^\]]*\]\(([^)\s]+)\)")
MARK = re.compile(r":\s*([^:【\n]+?)\s*【(增|改|复用)】")
STATES = {"增", "改", "复用"}
PROGRESS = re.compile(r"本地提交|本地验证|worktree|已验证|已跑通|已取证|待取证|未取证|\d+\s*个(?:测试|用例)?\s*通过")
DIAGRAM_EXT = (".mmd", ".svg", ".puml", ".board.json")

# 每种文档允许的章节：(标题, 是否必选)，按出现顺序排列。
STRUCTURE = {
    "DESIGN.md": {
        ("", 2): [("背景", 1), ("名词解释", 0), ("目标", 1), ("方案概览", 1), ("用例.+", 1),
                  ("各仓库改动|改动", 1), ("接口", 0), ("数据口径与不变量", 0), ("兼容与上线", 0), ("待决策", 0),
                  ("备选方案", 0), ("风险", 0), ("排期", 0)],
    },
    "SURVEY.md": {
        ("", 2): [("结论", 1), ("目标与线索", 1), ("现状怎么跑", 1), ("仓库", 1), ("对外接口", 0),
                  ("依赖关系", 0), ("待确认问题", 0), ("建议范围", 1), ("验收样例", 1)],
    },
    "delivery.md": {
        ("", 2): [("结论", 1), ("业务层", 1), ("仓库层", 0), ("跨仓库收口", 0), ("证据", 1),
                  ("失败与修复", 0), ("未验证与风险", 0)],
    },
}


def strip_code(lines, keep_inline=False):
    out, fence, comment = [], "", False
    for line in lines:
        mark = line.lstrip()[:3]
        if mark in ("```", "~~~") and (not fence or mark == fence):
            fence = "" if fence else mark
            out.append("")
            continue
        if fence:
            out.append("")
            continue
        if comment:
            if "-->" not in line:
                out.append("")
                continue
            line, comment = line.split("-->", 1)[1], False
        line = re.sub(r"<!--.*?-->", "", line)
        if "<!--" in line:
            line, comment = line.split("<!--", 1)[0], True
        out.append(re.sub(r"`([^`]*)`", r"\1" if keep_inline else "", line))
    return out


def headings(lines):
    out = []
    for no, line in enumerate(lines, 1):
        m = re.match(r"^(#{1,6})\s+(.*?)\s*$", line)
        if m:
            out.append((no, len(m.group(1)), m.group(2)))
    return out


def check_order(found, items, allowed, where):
    pos = -1
    seen = set()
    for no, text in items:
        idx = next((i for i, (name, _) in enumerate(allowed) if re.fullmatch(name, text)), None)
        if idx is None:
            found.append((no, "模板外章节", f"{where}{text}"))
            continue
        if idx < pos:
            found.append((no, "章节顺序", f"{where}{text}"))
        pos = max(pos, idx)
        seen.add(idx)
    for i, (name, required) in enumerate(allowed):
        if required and i not in seen:
            found.append((0, "缺少章节", f"{where}{name.split('|')[0]}"))


def check_structure(found, kind, lines):
    hs = headings(lines)
    if sum(1 for _, level, _ in hs if level == 1) != 1:
        found.append((0, "标题", "需要且只需要一个一级标题"))
    for (parent, level), allowed in STRUCTURE[kind].items():
        if not parent:
            items = [(no, text) for no, lv, text in hs if lv == level]
            check_order(found, items, allowed, "")
            continue
        inside, items = False, []
        for no, lv, text in hs:
            if lv == level - 1:
                inside = text == parent
            elif inside and lv == level:
                items.append((no, text))
        if any(text == parent for _, lv, text in hs if lv == level - 1):
            check_order(found, items, allowed, f"{parent} / ")


def section(lines, title, level=2):
    start = None
    for i, line in enumerate(lines):
        m = re.match(r"^(#{1,6})\s+(.*?)\s*$", line)
        if m and start is None and len(m.group(1)) == level and m.group(2) == title:
            start = i + 1
        elif m and start is not None and len(m.group(1)) <= level:
            return lines[start:i]
    return lines[start:] if start is not None else []


def spans(lines, level=2):
    marks = [(i, m.group(2)) for i, line in enumerate(lines)
             for m in [re.match(r"^(#{1,6})\s+(.*?)\s*$", line)] if m and len(m.group(1)) <= level]
    out = []
    for k, (i, title) in enumerate(marks):
        if re.match(r"^#{%d}\s" % level, lines[i]):
            end = marks[k + 1][0] if k + 1 < len(marks) else len(lines)
            out.append((title, i + 1, end))
    return out


def first_table(raw):
    rows = []
    for row in raw:
        if row.strip().startswith("|"):
            cells = row.strip().strip("|").replace("\\|", "\0").split("|")
            rows.append([c.replace("\0", "|").strip() for c in cells])
        elif rows:
            break
    return (rows[0], rows[2:]) if len(rows) >= 2 else None


def table_after(raw, label):
    for i, line in enumerate(raw):
        if line.strip().startswith(label):
            rows = []
            for row in raw[i + 1:]:
                if row.strip().startswith("|"):
                    cells = row.strip().strip("|").replace("\\|", "\0").split("|")
                    rows.append([c.replace("\0", "|").strip() for c in cells])
                elif rows or row.strip():
                    break
            if len(rows) >= 2:
                return rows[0], rows[2:]
            return None
    return None


def clean_name(text):
    return re.sub(r"[`*]", "", text).strip()


def contains(text, part):
    return re.search(r"(?<![A-Za-z0-9_])" + re.escape(part) + r"(?![A-Za-z0-9_])", text) is not None


def has_diagram(body):
    return any(re.search(r"!\[[^\]]*\]\(|^\s*(```|~~~)\s*(mermaid|plantuml)|<whiteboard", l) for l in body)


def check_prose(found, lines, limit=150):
    para, begin = [], 0
    for no, line in enumerate(lines + [""], 1):
        text = line.strip()
        prose = text and not re.match(r"^(#|\||- |\* |\d+\. |!\[|>|<)", text)
        if prose:
            begin = begin or no
            para.append(text)
            continue
        if para and len("".join(para)) > limit:
            found.append((begin, "文字过长", "方案里一段超过 %d 字，改成图、表或示例，文字留一两句" % limit))
        para, begin = [], 0


def check_design(found, raw, lines, folder):
    check_prose(found, lines)
    hs = headings(lines)
    first = next((no for no, level, _ in hs if level == 2), len(lines) + 1)
    top = next((no for no, level, _ in hs if level == 1), 0)
    if not any(l.strip() for l in lines[top:first - 1]):
        found.append((0, "缺概述", "标题下先写两三句概述，再开始第一节"))
    for no, line in enumerate(lines, 1):
        m = PROGRESS.search(line)
        if m:
            found.append((no, "进展", f"{m.group(0)}：方案只写目标状态，进展写进 progress.md"))
    for no, line in enumerate(section(lines, "目标"), 1):
        if line.lstrip().startswith("- 当") and ("判定方式" not in line or "验证" not in line):
            found.append((0, "验收不完整", line.strip()[:40]))
    blocks = spans(lines)
    for title, start, end in blocks:
        if title == "方案概览" and not has_diagram(raw[start:end]):
            found.append((start, "缺架构图", "方案概览要有一张架构图"))
        if not title.startswith("用例"):
            continue
        body = raw[start:end]
        if not has_diagram(body):
            found.append((start, "用例缺图", f"{title}：要有一张时序图"))
        if not any(re.match(r"^\s*使用示例", l) for l in body):
            found.append((start, "用例缺使用示例", f"{title}：要有「使用示例」，写调用方怎么用和拿到什么"))
        if not any(l.lstrip().startswith(("```", "~~~")) for l in body):
            found.append((start, "用例缺示例", f"{title}：每一步要有接口调用示例"))
        if not any(re.match(r"^#{3,}\s+不同情况\s*$", l) for l in lines[start:end]):
            found.append((start, "用例缺示例", f"{title}：末尾要有「不同情况」表"))
    inventory = next((first_table(raw[start:end]) for title, start, end in blocks if title == "接口"), None)
    names = {}
    if inventory:
        header, rows = inventory
        col = header.index("状态") if "状态" in header else None
        for row in rows:
            name = clean_name(row[0]) if row else ""
            state = row[col] if col is not None and col < len(row) else ""
            if col is not None and state not in STATES:
                found.append((0, "接口状态", f"{name}：{state}"))
            names[name] = state
    sources = ["\n".join(raw)]
    diagrams = os.path.join(folder, "diagrams")
    if os.path.isdir(diagrams):
        for name in sorted(os.listdir(diagrams)):
            if name.endswith((".mmd", ".puml")):
                sources.append(open(os.path.join(diagrams, name), encoding="utf-8").read())
    for text in sources:
        for m in MARK.finditer(text):
            name, state = clean_name(m.group(1)), m.group(2)
            if not names and state != "复用":
                found.append((0, "缺接口表", f"图上标了 {name}【{state}】，「接口」一节没有表"))
                break
            hit = name if name in names else next((k for k in names if k and (contains(name, k) or contains(k, name))), None)
            if hit is None and state == "复用":
                continue
            if hit is None:
                found.append((0, "图与清单不一致", f"{name} 不在接口表"))
            elif names[hit] and names[hit] != state:
                found.append((0, "图与清单不一致", f"{name} 图上是{state}，接口表是{names[hit]}"))


def check_length(found, lines):
    units, start, buf = [], 0, []
    for no, line in enumerate(lines + [""], 1):
        s = line.strip()
        item = re.match(r"^([-*]|\d+\.)\s", s)
        if not s or s.startswith(("#", "|", ">")) or item:
            if buf:
                units.append((start, "".join(buf)))
                buf = []
            if item:
                units.append((no, s))
            continue
        if not buf:
            start = no
        buf.append(s)
    for no, text in units:
        size = len(re.sub(r"\s", "", URL.sub("", text)))
        if size > LONG_PARAGRAPH:
            found.append((no, "段落过长", f"{size} 字，拆开或改成图表"))


def check_scale(found, kind, lines):
    where, label = ("目标", "性能与容量要求") if kind == "DESIGN.md" else ("现状怎么跑", "规模")
    line = next((l for l in section(lines, where) if l.strip().startswith(label)), None)
    if line is None:
        found.append((0, "规模", f"「{where}」里缺少「{label}」"))
    elif not re.search(r"\d|待确认", line):
        found.append((0, "规模", f"「{label}」没有数字，也没写待确认"))
    elif kind == "DESIGN.md" and "假设" in line and "假设" not in "\n".join(section(lines, "待决策")):
        found.append((0, "规模", "标了假设的数字没有放进「待决策」"))


STYLE_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "templates", "diagrams")
COLOR = re.compile(r"(?:fill|stroke|color|background|stop-color)\s*[:=]\s*[\"']?([#\w]+(?:\([^)]*\))?)")
NEUTRAL = {"none", "transparent", "currentcolor", "inherit"}


def norm_color(value):
    v = value.lower()
    if re.fullmatch(r"#[0-9a-f]{3}", v):
        return "#" + "".join(c * 2 for c in v[1:])
    if re.fullmatch(r"#[0-9a-f]{8}", v):
        return v[:7]
    return v


@functools.lru_cache(maxsize=None)
def palette():
    text = "".join(open(os.path.join(STYLE_DIR, n), encoding="utf-8").read() for n in ("style.css", "mermaid.json", "whiteboard.json"))
    return {h.lower() for h in re.findall(r"#[0-9a-fA-F]{6}\b", text)}


def check_diagram(path):
    found, name = [], os.path.basename(path)
    text = open(path, encoding="utf-8").read()
    body = re.sub(r"agent-kit:style-begin.*?agent-kit:style-end", "", text, flags=re.S)
    colors = COLOR.findall(body)
    if path.endswith(".puml"):
        if re.search(r"defaultFontName", text, re.I):
            found.append((0, "图样式", f"{name}：不写字体设置，飞书画板解析不了"))
        if re.search(r"^\s*skinparam\s+\w+\s*\{", text, re.M):
            found.append((0, "图样式", f"{name}：不写块状 skinparam，参与方颜色直接写在那一行"))
        colors = re.findall(r"#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{3})\b|#[A-Za-z]+\b", body)
    elif path.endswith(".board.json"):
        if "waypoints" in text:
            found.append((0, "图样式", f"{name}：只用 dagre 自动布局，不手写途经点"))
        colors = re.findall(r"#[0-9a-fA-F]{3,8}\b", body)
    elif path.endswith(".mmd"):
        if re.search(r"%%\{\s*init", text):
            found.append((0, "图样式", f"{name}：不在图里改主题，主题统一用 templates/diagrams/mermaid.json"))
        if re.search(r"^\s*style\s", text, re.M):
            found.append((0, "图样式", f"{name}：用 classDef 的统一类，不写 style 语句"))
    else:
        if "agent-kit:style-begin" not in text:
            found.append((0, "图样式", f"{name}：没有套用统一样式，运行 scripts/render-diagram.py"))
        if re.search(r"\sstyle\s*=", body):
            found.append((0, "图样式", f"{name}：用样式类，不写 style 属性"))
    for color in sorted({norm_color(c) for c in colors if not c.lower().startswith("url(")} - palette() - NEUTRAL):
        found.append((0, "图样式", f"{name}：{color} 不在统一色板"))
    return found


def check_diagrams(found, folder):
    diagrams = os.path.join(folder, "diagrams")
    if not os.path.isdir(diagrams):
        return
    names = sorted(os.listdir(diagrams))
    stems = {os.path.splitext(n)[0] for n in names if n.endswith(".mmd")}
    for n in names:
        if n.endswith((".mmd", ".puml", ".board.json")) or (n.endswith(".svg") and os.path.splitext(n)[0] not in stems):
            found += check_diagram(os.path.join(diagrams, n))


def check_images(found, raw, folder):
    for no, line in enumerate(raw, 1):
        for target in IMAGE.findall(line):
            if re.match(r"^[a-z]+://", target):
                continue
            if not os.path.exists(os.path.join(folder, target)):
                found.append((no, "图片不存在", target))


HINTS = {
    "autocorrect": "中英文排版检查需要 autocorrect：brew install autocorrect，或 npm install -g autocorrect-node",
    "mmdc": "Mermaid 语法检查需要 mmdc：npm install -g @mermaid-js/mermaid-cli",
}
MISSING = set()
BROKEN = set()


def external(found, path, folder):
    for tool in HINTS:
        if not shutil.which(tool):
            MISSING.add(tool)
    if shutil.which("autocorrect"):
        r = subprocess.run(["autocorrect", "--lint", "--format", "json", path], capture_output=True, text=True)
        try:
            messages = json.loads(r.stdout).get("messages", [])
        except ValueError:
            messages = []
        for message in messages:
            for item in message.get("lines", []):
                found.append((item.get("l", 0), "中英文排版", f"应为：{item.get('new', '').strip()[:60]}"))
    diagrams = os.path.join(folder, "diagrams")
    if os.path.isdir(diagrams):
        for name in sorted(os.listdir(diagrams)):
            if name.endswith(".mmd"):
                mermaid_syntax(found, os.path.join(diagrams, name))


def mermaid_syntax(found, path):
    if not shutil.which("mmdc"):
        MISSING.add("mmdc")
        return
    with tempfile.TemporaryDirectory() as tmp:
        r = subprocess.run(["mmdc", "-q", "-i", path, "-o", os.path.join(tmp, "out.svg")], capture_output=True, text=True)
    if r.returncode == 0:
        return
    err = r.stderr + r.stdout
    if re.search(r"Parse error|Syntax error|Lexical error|No diagram type detected", err):
        first = next((l.strip() for l in err.splitlines() if "error" in l.lower()), "")
        found.append((0, "Mermaid 语法", f"{os.path.basename(path)}：{first[:80]}"))
    else:
        BROKEN.add("mmdc")


def check(path, use_external=True):
    if path.endswith(DIAGRAM_EXT):
        found = check_diagram(path)
        if use_external and path.endswith(".mmd"):
            mermaid_syntax(found, path)
        return found
    raw = open(path, encoding="utf-8").read().splitlines()
    lines = strip_code(raw)
    folder = os.path.dirname(os.path.abspath(path))
    kind = os.path.basename(path)
    inline = strip_code(raw, keep_inline=True)
    found = []
    for no, line in enumerate(lines, 1):
        for name, pattern in RULES:
            m = pattern.search(inline[no - 1] if name == "空表格行" else line)
            if m:
                found.append((no, name, m.group(0)))
    contrast = CONTRAST.findall("\n".join(lines))
    if len(contrast) > 2:
        found.append((0, "不是X而是Y", f"出现 {len(contrast)} 次"))
    if SKELETON.search("\n".join(lines)):
        found.append((0, "首先其次最后", "按内容本身的顺序写，不套「首先……其次……最后」"))
    for no, line in enumerate(lines, 1):
        if not line.lstrip().startswith("|") and len(BOLD.findall(line)) > 1:
            found.append((no, "加粗过多", "一段话最多加粗一处"))
    bold = [no for no, line in enumerate(lines, 1) if BOLD_COLON.match(line)]
    if len(bold) >= 3:
        found.append((bold[0], "加粗冒号排比", f"{len(bold)} 行"))
    check_length(found, inline)
    for no, line in enumerate(lines, 1):
        if line.startswith("#"):
            rest = [l.strip() for l in lines[no:] if l.strip()]
            if rest and EMPTY_SECTION.match(rest[0]):
                found.append((no, "空章节", line.strip()))
    if kind in STRUCTURE:
        check_structure(found, kind, lines)
    if kind == "DESIGN.md":
        check_design(found, raw, lines, folder)
        check_diagrams(found, folder)
    if kind == "SURVEY.md":
        check_scale(found, kind, lines)
    check_images(found, raw, folder)
    if use_external:
        external(found, path, folder)
    return found


def collect(args, recent):
    files = []
    for arg in args:
        if os.path.isdir(arg):
            for root, dirs, names in os.walk(arg):
                dirs[:] = sorted(d for d in dirs if not d.startswith("."))
                files += [os.path.join(root, n) for n in sorted(names) if n in STRUCTURE]
        elif not os.path.exists(arg):
            print(f"提示：{arg} 不存在，已跳过。", file=sys.stderr)
        else:
            files.append(arg)
    if recent:
        cutoff = time.time() - recent * 60
        files = [f for f in files if os.path.getmtime(f) >= cutoff]
    return files


def main(argv):
    recent, use_external, args = 0, True, []
    it = iter(argv)
    for arg in it:
        if arg == "--recent":
            recent = int(next(it, "0"))
        elif arg == "--no-external":
            use_external = False
        elif arg in ("-h", "--help"):
            print(__doc__.strip())
            return 0
        else:
            args.append(arg)
    if not args:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    bad = 0
    for path in collect(args, recent):
        for no, name, frag in check(path, use_external):
            bad += 1
            print(f"{path}:{no}: [{name}] {frag}")
    for tool in sorted(MISSING):
        print(f"提示：没有安装 {tool}，已跳过。{HINTS[tool]}", file=sys.stderr)
    for tool in sorted(BROKEN):
        print(f"提示：{tool} 无法运行，已跳过。mmdc 需要能启动无头浏览器，可在终端运行 mmdc -i 某个.mmd -o /tmp/x.svg 查看原因。", file=sys.stderr)
    if bad:
        print(f"doc-check：{bad} 处问题", file=sys.stderr)
        return 1
    print("doc-check：通过")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
