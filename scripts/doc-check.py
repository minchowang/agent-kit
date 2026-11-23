#!/usr/bin/env python3
"""检查交付文档里机械可查的问题。用法：python3 scripts/doc-check.py <文件>...，有问题时退出码为 1。"""
import re
import sys

CJK = "一-鿿"
RULES = [
    ("占位符", re.compile(rf"<[^<>\n]*[{CJK}][^<>\n]*>")),
    ("空表格行", re.compile(r"^\|(\s*\|)+\s*$")),
    ("编号标签", re.compile(r"(?<![A-Za-z0-9_./#-])(?:[ACDQ]\d{1,2}|T0\d)(?![A-Za-z0-9])")),
    ("修改痕迹", re.compile(r"已更新|已修改|已调整|已补充|已删除|[（(](新增|更新|修改|删除)[)）]|修订|按评审意见|根据评审意见|原方案|上一版|之前的版本|v\d+\s*版|~~|TODO|TBD|待补充")),
    ("元话语", re.compile(r"本文将|本文档将|下面我们|接下来我们|值得注意的是|需要注意的是|综上所述|总而言之|总的来说")),
    ("中文夹半角标点", re.compile(rf"[{CJK}][,;:!?]|[,;:!?][{CJK}]")),
    ("空标题", re.compile(r"^#+\s.*(核心价值|痛点|亮点|抓手)")),
    ("状态行", re.compile(r"^(状态|更新)[:：]")),
]
CONTRAST = re.compile(r"不是[^。；，,\n]{1,20}?而是")
BOLD_COLON = re.compile(r"^\s*(?:[-*]\s*)?\*\*[^*\n]+\*\*\s*[：:]")
EMPTY_SECTION = re.compile(r"^(无|暂无|不涉及|N/A)[。.]?$")


def strip_code(lines):
    out, fenced = [], False
    for line in lines:
        if line.lstrip().startswith("```"):
            fenced = not fenced
            out.append("")
            continue
        out.append("" if fenced else re.sub(r"`[^`]*`", "", line))
    return out


def check(path):
    raw = open(path, encoding="utf-8").read().splitlines()
    lines = strip_code(raw)
    found = []
    for no, line in enumerate(lines, 1):
        for name, pattern in RULES:
            m = pattern.search(line)
            if m:
                found.append((no, name, m.group(0)))
    text = "\n".join(lines)
    contrast = CONTRAST.findall(text)
    if len(contrast) > 2:
        found.append((0, "不是X而是Y", f"出现 {len(contrast)} 次"))
    bold = [no for no, line in enumerate(lines, 1) if BOLD_COLON.match(line)]
    if len(bold) >= 3:
        found.append((bold[0], "加粗冒号排比", f"{len(bold)} 行"))
    body = [line for line in lines if line.strip() and not line.startswith("#")]
    table = [line for line in body if line.lstrip().startswith("|")]
    if body and len(table) / len(body) > 0.5:
        found.append((0, "表格过多", f"表格行占正文 {len(table)}/{len(body)}"))
    for no, line in enumerate(lines, 1):
        if line.startswith("#"):
            rest = [l.strip() for l in lines[no:] if l.strip()]
            if rest and EMPTY_SECTION.match(rest[0]):
                found.append((no, "空章节", line.strip()))
    return found


def main(paths):
    if not paths:
        print("用法：python3 scripts/doc-check.py <文件>...", file=sys.stderr)
        return 2
    bad = 0
    for path in paths:
        for no, name, frag in check(path):
            bad += 1
            print(f"{path}:{no}: [{name}] {frag}")
    if bad:
        print(f"doc-check：{bad} 处问题", file=sys.stderr)
        return 1
    print("doc-check：通过")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
