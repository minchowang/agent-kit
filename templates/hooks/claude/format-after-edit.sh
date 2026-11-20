#!/usr/bin/env bash
# 可选。只有设置了 FORMAT_COMMAND，或项目里有 .agent-kit/format-command 时才运行。
# 文件路径会作为最后一个参数。失败、解析失败、.env 和 secrets 都直接退出 0。

input=$(cat || true)
[ -n "$input" ] || exit 0

read_command() {
  local file=$1
  [ -n "$file" ] || return 1
  [ -f "$file" ] || return 1
  [ -L "$file" ] && return 1
  awk 'NF && $0 !~ /^[[:space:]]*#/ { print; exit }' "$file"
}

cmd=${FORMAT_COMMAND:-}
if [ -z "$cmd" ]; then
  cmd=$(read_command "${FORMAT_COMMAND_FILE:-}" || true)
fi
if [ -z "$cmd" ]; then
  root=${CLAUDE_PROJECT_DIR:-}
  if [ -z "$root" ] || [ ! -d "$root" ] || [ -L "$root" ]; then
    root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  fi
  if [ -n "$root" ]; then
    cmd=$(read_command "$root/.agent-kit/format-command" || true)
  fi
fi
[ -n "$cmd" ] || exit 0
command -v python3 >/dev/null 2>&1 || exit 0

file=$(printf '%s' "$input" | python3 -c 'import json,sys
raw=sys.stdin.read().strip()
if not raw:
    raise SystemExit
try:
    data=json.loads(raw)
except Exception:
    raise SystemExit
tool=data.get("tool_input") or {}
path=tool.get("file_path") or tool.get("filePath") or ""
if isinstance(path, str):
    print(path)
' || true)
[ -n "$file" ] || exit 0

case $file in
  -*|*'
'*) exit 0 ;;
esac
base=$(basename "$file")
case $base in
  .env|.env.*) exit 0 ;;
esac
case $file in
  */secrets/*|secrets/*) exit 0 ;;
esac

bash -c "$cmd \"\$1\"" _ "$file" >/dev/null 2>&1 || true
exit 0
