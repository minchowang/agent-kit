#!/usr/bin/env python3
"""Turn model output into the markdown report that gets commented.

Accepts either raw markdown or a JSON object with a report string.
Exit 1 when the result is empty.
"""
import json
import sys
from pathlib import Path


def main():
    if len(sys.argv) != 3:
        print("用法：extract-report.py INPUT OUTPUT", file=sys.stderr)
        return 1
    raw = Path(sys.argv[1]).read_text(encoding="utf-8")
    text = raw.strip()
    report = ""
    if text.startswith("{"):
        try:
            data = json.loads(text)
        except json.JSONDecodeError:
            data = None
        if isinstance(data, dict) and isinstance(data.get("report"), str):
            report = data["report"]
    if not report.strip():
        report = raw
    if not report.strip():
        print("模型没有返回报告", file=sys.stderr)
        return 1
    Path(sys.argv[2]).write_text(report, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
