#!/usr/bin/env python3
"""检查交付文档的工程硬伤与图样式（默认只拦硬错误，加 --strict 开启严苛文风检查），有问题时退出码为 1。

用法：python3 doc-check.py [--strict] [--recent 分钟] [--no-external] <文件或目录>...
目录只检查其中的 DESIGN.md，跳过以点开头的目录（例如 .last）。
也可以直接检查 .mmd、.svg、.puml 和 .board.json；检查 DESIGN.md 时一并检查同级 diagrams/ 里的图是否用了统一样式。
显式给出的路径必须存在。目录扫描或时间过滤没有命中文件时，报告检查了 0 个文件。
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
PROGRESS = re.compile(r"本地提交|本地验证|worktree|已验证|已跑通|已取证|待取证|未取证|\d+\s*个(?:测试|用例)?\s*通过")
DIAGRAM_EXT = (".mmd", ".svg", ".puml", ".board.json")

# 每种文档允许的章节：(标题, 是否必选)，按出现顺序排列。
TRACKING = ("开发进展", "联调进展", "Todo")
STRUCTURE = {
    "DESIGN.md": {
        ("", 2): [("背景", 1), ("名词解释", 0), ("目标", 1), ("方案设计", 1), ("待决策", 0),
                  ("风险", 0), ("开发进展", 0), ("联调进展", 0), ("Todo", 0)],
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
        keep = keep_inline or line.lstrip().startswith("#")
        out.append(re.sub(r"`([^`]*)`", r"\1" if keep else "", line))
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


def clean_name(text):
    return re.sub(r"[`*]", "", text).strip()


def has_diagram(body):
    return any(re.search(r"!\[[^\]]*\]\(|^\s*(```|~~~)\s*(mermaid|plantuml)|<whiteboard", l) for l in body)


def prose_len(text):
    """读者看到的字数：去掉链接地址和空白。"""
    text = re.sub(r"\]\([^)]*\)", "]", text)
    return len(re.sub(r"\s", "", URL.sub("", text)))


def check_prose(found, lines, limit=150):
    para, begin = [], 0
    for no, line in enumerate(lines + [""], 1):
        text = line.strip()
        prose = text and not re.match(r"^(#|\||- |\* |\d+\. |!\[|>|<)", text)
        if prose:
            begin = begin or no
            para.append(text)
            continue
        if para and prose_len("".join(para)) > limit:
            found.append((begin, "文字过长", "方案里一段超过 %d 字，改成图、表或示例，文字留一两句" % limit))
        para, begin = [], 0


INTERFACE = re.compile(r"^\s*[-*]\s+`([^`]+)`[^\n]*?【(增|改|复用)】")
CHANGE_PARENTS = ("各仓库改动", "各模块改动")


def drop_comments(raw):
    """去掉代码块之外的 HTML 注释，代码块原样保留，供图和示例的判断使用。"""
    out, fence, comment = [], "", False
    for line in raw:
        mark = line.lstrip()[:3]
        if mark in ("```", "~~~") and (not fence or mark == fence):
            fence = "" if fence else mark
            out.append(line)
            continue
        if fence:
            out.append(line)
            continue
        if comment:
            if "-->" not in line:
                out.append("")
                continue
            line, comment = line.split("-->", 1)[1], False
        line = re.sub(r"<!--.*?-->", "", line)
        if "<!--" in line:
            line, comment = line.split("<!--", 1)[0], True
        out.append(line)
    return out


def has_example(body):
    """非图代码块必须有内容；单独重抄 HTTP 方法和路径不算示例。"""
    fence = ""
    is_diagram = False
    lines = []
    for line in body:
        marker = re.fullmatch(r"\s*(`{3,}|~{3,})(.*)", line.rstrip("\n"))
        if not fence:
            if marker:
                fence = marker.group(1)
                is_diagram = marker.group(2).strip().lower() in ("mermaid", "plantuml")
                lines = []
            continue
        if marker and marker.group(1).startswith(fence) and not marker.group(2).strip():
            if not is_diagram and any(not re.fullmatch(
                r"(?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)\s+/[^\s?#]*", value
            ) for value in lines):
                return True
            fence = ""
        elif line.strip():
            lines.append(line.strip())
    return False


def parent_title(lines, start, level):
    for line in reversed(lines[:start - 1]):
        m = re.match(r"^(#{1,6})\s+(.*?)\s*$", line)
        if m and len(m.group(1)) < level + 1:
            return m.group(2) if len(m.group(1)) == level else ""
    return ""


def tracked_lines(lines):
    out = set()
    for title, start, end in spans(lines):
        if title in TRACKING:
            out.update(range(start + 1, end + 1))
    return out


def check_design(found, raw, lines, folder):
    check_prose(found, lines)
    body_raw = drop_comments(raw)
    hs = headings(lines)
    first = next((no for no, level, _ in hs if level == 2), len(lines) + 1)
    top = next((no for no, level, _ in hs if level == 1), 0)
    if not any(l.strip() for l in lines[top:first - 1]):
        found.append((0, "缺概述", "标题下先写两三句概述，再开始第一节"))
    tracked = tracked_lines(lines)
    for no, line in enumerate(lines, 1):
        if no in tracked:
            continue
        m = PROGRESS.search(line)
        if m:
            found.append((no, "进展", f"{m.group(0)}：方案正文只写目标状态，进展写进文末「开发进展」「联调进展」"))
    goal = section(lines, "目标")
    criteria = [l for l in goal if l.lstrip().startswith("- 当")]
    if not criteria and any(t == "目标" for _, lv, t in hs if lv == 2):
        found.append((0, "缺验收", "「目标」里至少写一条「- 当……应该……」的验收标准"))
    for line in criteria:
        if "判定方式" not in line or "验证" not in line:
            found.append((0, "验收不完整", line.strip()[:40]))
    if any(l.strip().startswith("规模") for l in section(lines, "背景")):
        check_scale(found, lines)
    for title, start, end in spans(lines):
        if title == "方案设计" and not has_diagram(body_raw[start:end]):
            found.append((start, "方案缺图", "方案设计里至少要有一张架构图或时序图"))
    names = {}
    for title, start, end in spans(lines, 3):
        if title not in CHANGE_PARENTS:
            continue
        fence = False
        for line in body_raw[start:end]:
            if line.lstrip().startswith(("```", "~~~")):
                fence = not fence
                continue
            m = None if fence else INTERFACE.match(line)
            if m:
                names[clean_name(m.group(1))] = m.group(2)
    fours = spans(lines, 4)
    for title, start, end in fours:
        parent = parent_title(lines, start, 3)
        body = body_raw[start:end]
        if parent == "关键场景" and not has_diagram(body):
            found.append((start, "场景缺图", f"{title}：要有一张时序图"))
        split = any(other.startswith(title + "/") for other, _, _ in fours)
        if parent in CHANGE_PARENTS and not split and not has_example(body):
            found.append((start, "仓库缺示例", f"{title}：要有接口示例或关键代码"))
    sources = ["\n".join(body_raw)]
    diagrams = os.path.join(folder, "diagrams")
    if os.path.isdir(diagrams):
        for name in sorted(os.listdir(diagrams)):
            if name.endswith((".mmd", ".puml")):
                sources.append(open(os.path.join(diagrams, name), encoding="utf-8").read())
    marked = {}
    for text in sources:
        for m in MARK.finditer(text):
            marked.setdefault(clean_name(m.group(1)), m.group(2))
    for name, state in marked.items():
        if not names and state != "复用":
            found.append((0, "缺接口", f"图上标了 {name}【{state}】，各仓库改动里没有标【增】【改】的接口"))
            break
        if name not in names:
            if state != "复用":
                found.append((0, "图与清单不一致", f"{name} 图上标了{state}，各仓库改动里没有写这个接口"))
        elif names[name] != state:
            found.append((0, "图与清单不一致", f"{name} 图上是{state}，仓库那一节写的是{names[name]}"))
    if marked:
        for name, state in names.items():
            if state != "复用" and name not in marked:
                found.append((0, "图与清单不一致", f"{name} 在仓库那一节标了{state}，时序图上没有"))


LABEL = re.compile(r"(?<![A-Za-z0-9_./#@!:-])(?<!年)(?<!年 )(?<!FY\d\d )(?<!FY\d{4} )([A-Z]{1,3})(-?)(\d{1,3})(?![A-Za-z0-9.%])(?!\s*留存)")
VOCAB_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vocab")
DISABLE = re.compile(r"<!--\s*doc-check-(disable|enable)\s*([^>]*?)\s*-->")


class VocabError(Exception):
    pass


def read_vocab(path):
    if not os.path.isfile(path):
        return []
    out = []
    for no, line in enumerate(open(path, encoding="utf-8").read().splitlines(), 1):
        line = line.strip()
        if line and not line.startswith("#"):
            try:
                out.append(re.compile(line))
            except re.error as exc:
                raise VocabError(f"{path}:{no} 正则无效：{exc}")
    return out


def vocab(folder):
    """内置词表加上离文档最近的项目词表 .doc-check/，做法参考 Vale 的 Vocabularies。"""
    accept = read_vocab(os.path.join(VOCAB_DIR, "accept.txt"))
    reject = read_vocab(os.path.join(VOCAB_DIR, "reject.txt"))
    here = os.path.abspath(folder)
    while True:
        local = os.path.join(here, ".doc-check")
        if os.path.isdir(local):
            accept += read_vocab(os.path.join(local, "accept.txt"))
            reject += read_vocab(os.path.join(local, "reject.txt"))
            break
        parent = os.path.dirname(here)
        if parent == here:
            break
        here = parent
    return accept, reject


def disabled_lines(raw):
    """<!-- doc-check-disable 规则 --> 到 <!-- doc-check-enable --> 之间不报这些规则，不写规则名表示全部。"""
    off, active, fence = {}, None, ""
    for no, line in enumerate(raw, 1):
        mark = line.lstrip()[:3]
        if mark in ("```", "~~~") and (not fence or mark == fence):
            fence = "" if fence else mark
        m = None if fence or mark in ("```", "~~~") else DISABLE.fullmatch(line.strip())
        if m:
            active = (set(m.group(2).split()) or {"*"}) if m.group(1) == "disable" else None
            continue
        if active:
            off[no] = active
    return off
LABEL_START = re.compile(r"^\s*(?:#{1,6}\s+|[-*]\s+|\d+\.\s+|\|\s*)$")


def check_labels(found, lines, accept):
    hits = []
    for no, line in enumerate(lines, 1):
        line = re.sub(r"(?<=\d)/(?=[A-Z])", " ", line)
        for m in LABEL.finditer(line):
            prefix, num = m.group(1), m.group(3)
            if any(term.fullmatch(m.group(0)) for term in accept):
                continue
            hits.append((no, prefix + m.group(2), num, m.group(0), bool(LABEL_START.match(line[:m.start()]))))
    series = {}
    for _, prefix, num, _, _ in hits:
        series.setdefault(prefix, set()).add(num)
    reported = set()
    for no, prefix, num, text, at_start in hits:
        padded = len(num) > 1 and num.startswith("0")
        if (len(series[prefix]) > 1 or at_start or padded) and (no, text) not in reported:
            reported.add((no, text))
            found.append((no, "编号标签", f"{text}：不编号，用名字称呼"))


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


def check_scale(found, lines):
    line = next(l for l in section(lines, "背景") if l.strip().startswith("规模"))
    if not re.search(r"\d|待确认", line):
        found.append((0, "规模", "「规模」没有数字，也没写待确认"))
    elif "假设" in line and "假设" not in "\n".join(section(lines, "待决策")):
        found.append((0, "规模", "标了假设的数字没有放进「待决策」"))


PALETTE_FILES = ("style.css", "mermaid.json", "whiteboard.json")
# 内置统一色板兜底，保证单独安装 report（未安装 diagram）时也能检查图样式。
BUILTIN_PALETTE = frozenset({
    "#141413", "#3a8a55", "#3d3d3a", "#3f8f85", "#73726c", "#7c6bc4",
    "#8a8880", "#b4b2a9", "#c08a1e", "#d0694a", "#e3f1ef", "#ece9f7",
    "#efeeea", "#f1efe8", "#f9e6df", "#faf9f5", "#fbf0d9",
})


def _resolve_style_dir():
    real_root = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
    link_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    candidates = [
        os.path.join(real_root, "..", "diagram", "assets"),
        os.path.join(link_root, "..", "diagram", "assets"),
        os.path.expanduser("~/.agents/skills/diagram/assets"),
    ]
    for path in candidates:
        if all(os.path.isfile(os.path.join(path, name)) for name in PALETTE_FILES):
            return os.path.realpath(path)
    return None


STYLE_DIR = _resolve_style_dir()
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
    if not STYLE_DIR:
        return set(BUILTIN_PALETTE)
    try:
        text = "".join(open(os.path.join(STYLE_DIR, n), encoding="utf-8").read() for n in PALETTE_FILES)
    except OSError:
        return set(BUILTIN_PALETTE)
    colors = {h.lower() for h in re.findall(r"#[0-9a-fA-F]{6}\b", text)}
    return colors or set(BUILTIN_PALETTE)


def check_diagram(path):
    found, name = [], os.path.basename(path)
    text = open(path, encoding="utf-8").read()
    body = re.sub(r"agent-kit:style-begin.*?agent-kit:style-end", "", text, flags=re.S)
    colors = COLOR.findall(body)
    if path.endswith(".puml"):
        colors = re.findall(r"#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{3})\b|#[A-Za-z]+\b", body)
    elif path.endswith(".board.json"):
        if "waypoints" in text:
            found.append((0, "图样式", f"{name}：只用 dagre 自动布局，不手写途经点"))
        colors = re.findall(r"#[0-9a-fA-F]{3,8}\b", body)
    elif path.endswith(".mmd"):
        if re.search(r"%%\{\s*init", text):
            found.append((0, "图样式", f"{name}：不在图里改主题，主题统一用 diagram skill 的 assets/mermaid.json"))
        if re.search(r"^\s*style\s", text, re.M):
            found.append((0, "图样式", f"{name}：用 classDef 的统一类，不写 style 语句"))
    else:
        if "agent-kit:style-begin" not in text:
            found.append((0, "图样式", f"{name}：没有套用统一样式，运行 diagram skill 的 scripts/render.py"))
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


STRICT_RULES = {"元话语", "中文夹半角标点", "标题编号", "标题破折号", "状态行"}


def check(path, use_external=True, strict=False):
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
    tracked = tracked_lines(lines) if kind == "DESIGN.md" else set()
    for no, line in enumerate(lines, 1):
        for name, pattern in RULES:
            if not strict and name in STRICT_RULES:
                continue
            if name == "状态行" and no in tracked:
                continue
            m = pattern.search(inline[no - 1] if name == "空表格行" else line)
            if m:
                found.append((no, name, m.group(0)))
    if strict:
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
    accept, reject = vocab(folder)
    if strict:
        check_labels(found, lines, accept)
    for no, line in enumerate(lines, 1):
        for word in reject:
            m = word.search(line)
            if m:
                found.append((no, "禁用词", m.group(0)))
    if strict and kind != "DESIGN.md":
        check_length(found, inline)
    for no, line in enumerate(lines, 1):
        if line.startswith("#"):
            rest = [l.strip() for l in lines[no:] if l.strip()]
            if rest and EMPTY_SECTION.match(rest[0]):
                found.append((no, "空章节", line.strip()))
    if kind in STRUCTURE:
        check_structure(found, kind, lines)
        if any(l.strip().startswith("阶段：摸底完成") for l in section(lines, "开发进展")):
            found = [f for f in found if f[1:] != ("缺少章节", "方案设计")]
    if kind == "DESIGN.md":
        check_design(found, raw, lines, folder)
        check_diagrams(found, folder)
    check_images(found, raw, folder)
    if use_external:
        external(found, path, folder)
    off = disabled_lines(raw)
    return [f for f in found if not (f[0] in off and ({"*", f[1]} & off[f[0]]))]


def collect(args, recent):
    files = []
    for arg in args:
        if os.path.isdir(arg):
            for root, dirs, names in os.walk(arg):
                dirs[:] = sorted(d for d in dirs if not d.startswith("."))
                files += [os.path.join(root, n) for n in sorted(names) if n in STRUCTURE]
        elif not os.path.exists(arg):
            raise FileNotFoundError(f"找不到输入路径：{arg}")
        else:
            files.append(arg)
    if recent:
        cutoff = time.time() - recent * 60
        files = [f for f in files if os.path.getmtime(f) >= cutoff]
    return files


def main(argv):
    recent, use_external, strict, args = 0, True, False, []
    it = iter(argv)
    for arg in it:
        if arg == "--recent":
            recent = int(next(it, "0"))
        elif arg == "--no-external":
            use_external = False
        elif arg == "--strict":
            strict = True
        elif arg in ("-h", "--help"):
            print(__doc__.strip())
            return 0
        else:
            args.append(arg)
    if not args:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    bad = 0
    try:
        files = collect(args, recent)
    except OSError as exc:
        print(f"doc-check：{exc}", file=sys.stderr)
        return 2
    if not files:
        print("doc-check：检查了 0 个文件")
        return 0
    for path in files:
        try:
            results = check(path, use_external, strict=strict)
        except VocabError as exc:
            print(f"doc-check：词表写错了，{exc}", file=sys.stderr)
            return 2
        for no, name, frag in results:
            bad += 1
            print(f"{path}:{no}: [{name}] {frag}")
    for tool in sorted(MISSING):
        print(f"提示：没有安装 {tool}，已跳过。{HINTS[tool]}", file=sys.stderr)
    for tool in sorted(BROKEN):
        print(f"提示：{tool} 无法运行，已跳过。mmdc 需要能启动无头浏览器，可在终端运行 mmdc -i 某个.mmd -o /tmp/x.svg 查看原因。", file=sys.stderr)
    if bad:
        print(f"doc-check：{bad} 处问题", file=sys.stderr)
        return 1
    print(f"doc-check：通过，检查了 {len(files)} 个文件")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
