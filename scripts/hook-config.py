#!/usr/bin/env python3
"""打印 Claude Code 或 Codex 的 Stop hook 配置。stdout 是稳定的 JSON。"""

import json
import sys


def render(dialect, command):
    hook = {
        "type": "command",
        "command": command,
        "timeout": 120,
    }
    body = {"hooks": {"Stop": [{"hooks": [hook]}]}}
    if dialect == "codex":
        body = {
            "description": "agent-kit Stop hook。没有验证命令时放行。",
            "hooks": body["hooks"],
        }
    elif dialect != "claude":
        sys.exit("未知方言：" + dialect)
    return json.dumps(body, ensure_ascii=False, indent=2) + "\n"


def main(argv):
    if len(argv) != 3 or argv[1] not in ("claude", "codex"):
        sys.exit("用法：hook-config.py claude|codex COMMAND")
    sys.stdout.write(render(argv[1], argv[2]))


if __name__ == "__main__":
    main(sys.argv)
