#!/usr/bin/env python3
"""Exit 1 when a contract is marked final while open questions remain.

The status is the first line matching ``状态：`` or ``状态:``.
Open questions are unchecked items under the ``待定问题`` heading.
Any status other than ``定稿`` passes, including a missing status.
"""
import re
import sys
from pathlib import Path

STATUS_RE = re.compile(r"^状态\s*[:：]\s*(\S+)")
HEADING_RE = re.compile(r"^#{1,6}\s+待定问题\b")
NEXT_HEADING_RE = re.compile(r"^#{1,6}\s+")
OPEN_RE = re.compile(r"^\s*[-*]\s+\[\s\]")


def open_section(lines):
    start = None
    for index, line in enumerate(lines):
        if HEADING_RE.match(line):
            start = index + 1
            break
    if start is None:
        return None
    end = len(lines)
    for index in range(start, len(lines)):
        if NEXT_HEADING_RE.match(lines[index]):
            end = index
            break
    return lines[start:end]


def main(argv):
    if len(argv) != 2:
        print("用法：contract-check.py <contract.md>", file=sys.stderr)
        return 2
    path = Path(argv[1])
    if not path.is_file() or path.is_symlink():
        print("找不到契约：%s" % path, file=sys.stderr)
        return 1
    lines = path.read_text(encoding="utf-8").splitlines()
    status = ""
    for line in lines:
        matched = STATUS_RE.match(line.strip())
        if matched:
            status = matched.group(1).strip("。.")
            break
    if status != "定稿":
        print("状态不是定稿（%s），不检查待定问题。" % (status or "未写"))
        return 0
    body = open_section(lines)
    if body is None:
        print("状态是定稿，但没有「待定问题」一节：%s" % path, file=sys.stderr)
        return 1
    open_items = [line for line in body if OPEN_RE.match(line)]
    if open_items:
        print("状态是定稿，仍有未关闭的待定问题：", file=sys.stderr)
        for line in open_items:
            print(line, file=sys.stderr)
        return 1
    print("定稿，待定问题已关闭。")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
