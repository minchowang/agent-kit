#!/usr/bin/env python3
"""Prepare one issue comment, and skip a range that was already posted.

Exit 0 writes the comment body. Exit 3 means the same range marker is already
in previous comments. Exit 2 means there is nothing safe to post.
"""
import argparse
import re
import sys
from pathlib import Path

SECRET_RE = re.compile(
    r"(?i)(ghp_[A-Za-z0-9]{8,}|github_pat_[A-Za-z0-9_]{8,}"
    r"|sk-[A-Za-z0-9]{8,}|AKIA[0-9A-Z]{8,}"
    r"|-----BEGIN [A-Z ]*PRIVATE KEY-----)"
)
ASSIGN_RE = re.compile(
    r"(?i)((?:api[_-]?key|secret|token|password|passwd)\s*[:=]\s*)(\S+)"
)
MARKER_RE = re.compile(r"<!-- auto-review-range: [^>]+ -->")
COMMENT_LIMIT = 60000


def redact(text):
    text = SECRET_RE.sub("[REDACTED]", text)
    return ASSIGN_RE.sub(r"\1[REDACTED]", text)


def marker_from(scope_text):
    found = MARKER_RE.search(scope_text or "")
    return found.group(0) if found else ""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--report", required=True)
    parser.add_argument("--previous", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--scope", default="")
    args = parser.parse_args()
    report_path = Path(args.report)
    if not report_path.is_file():
        print("没有报告文件", file=sys.stderr)
        return 2
    report = report_path.read_text(encoding="utf-8").strip()
    if not report:
        print("报告是空的", file=sys.stderr)
        return 2
    scope_text = ""
    if args.scope and Path(args.scope).is_file():
        scope_text = Path(args.scope).read_text(encoding="utf-8")
    marker = marker_from(scope_text) or marker_from(report)
    if not marker:
        print("报告缺少范围标记", file=sys.stderr)
        return 2
    previous = ""
    previous_path = Path(args.previous)
    if previous_path.is_file():
        previous = previous_path.read_text(encoding="utf-8")
    if marker in previous:
        print("同一范围已经评论过")
        return 3
    body = report
    if marker not in body:
        body = marker + "\n\n" + body
    body = redact(body).strip() + "\n"
    if len(body) > COMMENT_LIMIT:
        body = body[:COMMENT_LIMIT] + "\n\n评论超过长度限制，已截断。\n"
    Path(args.out).write_text(body, encoding="utf-8")
    print("可以发布")
    return 0


if __name__ == "__main__":
    sys.exit(main())
