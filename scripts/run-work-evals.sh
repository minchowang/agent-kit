#!/usr/bin/env bash
# 跑 evals/work 的八道行为题。没有本地 agent 命令时跳过并退出 0，便于 CI。
# 设置 AGENT_KIT_EVAL_CMD 后才会真正答题。--dry-run 只打印题号。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
DRY=0

usage() {
  cat <<'EOF'
用法：scripts/run-work-evals.sh [--dry-run]

--dry-run    只打印题号，不调用 agent CLI
不带参数时，若设置了 AGENT_KIT_EVAL_CMD，则执行该命令。
命令可读取 EVAL_INPUTS、EVAL_RUBRIC、EVAL_ROOT、INTAKE_PHASE。
未设置命令时打印跳过说明并退出 0。
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf '错误：未知参数：%s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

INPUTS="$ROOT/evals/work/inputs.json"
RUBRIC="$ROOT/evals/work/rubric.md"
if [ ! -f "$INPUTS" ] || [ ! -f "$RUBRIC" ]; then
  printf '错误：缺少 evals/work 的 inputs.json 或 rubric.md\n' >&2
  exit 1
fi

if [ "$DRY" -eq 1 ]; then
  printf '%s\n' "dry-run: 不调用 agent CLI"
  python3 - "$INPUTS" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
for item in data:
    print(item["id"])
PY
  exit 0
fi

export EVAL_INPUTS="$INPUTS"
export EVAL_RUBRIC="$RUBRIC"
export EVAL_ROOT="$ROOT/evals/work"
export INTAKE_PHASE="${INTAKE_PHASE:-}"

if [ -n "${AGENT_KIT_EVAL_CMD:-}" ]; then
  printf '%s\n' "运行行为评测命令。"
  bash -c "$AGENT_KIT_EVAL_CMD"
  exit 0
fi

printf '%s\n' "跳过行为评测：未找到本地 agent CLI。设置 AGENT_KIT_EVAL_CMD 指向可执行命令后才会答题。CI 不跑这组评测。"
exit 0
