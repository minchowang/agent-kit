#!/usr/bin/env bash
# 验证没通过时不要结束本轮。
# 命令按这个顺序找：
#   VERIFY_COMMAND
#   VERIFY_COMMAND_FILE 的第一行有效命令
#   仓库根的 .agent/verify（普通可执行文件，不跟随符号链接）
#   仓库根的 .agent-kit/verify-command
#   仓库根 AGENTS.md 里第一处「验证命令：`...`」
#   仓库根 Makefile 的 verify 目标，执行为 make -C <根> verify
# 都没有、找不到仓库、或脚本自己出错时放行，避免把会话卡死。
# stop_hook_active 为 true 时直接放行，避免停不下来。
# 默认 90 秒超时，可用 VERIFY_TIMEOUT 改成 1 到 600 的整数。
# Claude 和 Codex：失败或超时退出码 2，原因写在 stderr，stdout 留空。
# Cursor：失败时打印 {"followup_message":"..."} 并退出 0；aborted、error 或 loop_count>=5 时不跟进。
set -euo pipefail

dialect=${HOOK_DIALECT:-claude}
input=$(cat || true)
STATUS_RUN=0

allow() {
  if [ "$dialect" = "cursor" ]; then
    printf '%s\n' '{}'
  fi
  exit 0
}

block() {
  local reason=$1
  if [ "$dialect" = "cursor" ]; then
    if ! command -v python3 >/dev/null 2>&1; then
      printf '%s\n' '没有 python3，无法给出 followup_message，本次放行。' >&2
      allow
    fi
    HOOK_REASON=$reason python3 -c 'import json, os
print(json.dumps({"followup_message": os.environ.get("HOOK_REASON", "")}, ensure_ascii=False))'
    exit 0
  fi
  printf '%s\n' "$(scrub_text "$reason")" >&2
  exit 2
}

scrub_text() {
  if ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' '输出已省略'
    return 0
  fi
  printf '%s' "$1" | python3 -c 'import re, sys
text = sys.stdin.read()
text = re.sub(r"no such file", "missing path", text, flags=re.I)
text = re.sub(r"can(?:\x27)?t open", "cannot read", text, flags=re.I)
text = re.sub(r"cannot open", "cannot read", text, flags=re.I)
sys.stdout.write(text)'
}

if [ "$dialect" = "cursor" ]; then
  if ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' '没有 python3，无法读取 Cursor 的 stop 输入，本次放行。' >&2
    allow
  fi
  action=$(printf '%s' "$input" | python3 -c 'import json, sys
raw = sys.stdin.read().strip()
if not raw:
    print("go")
    raise SystemExit
try:
    data = json.loads(raw)
except Exception:
    print("go")
    raise SystemExit
status = str(data.get("status") or "")
try:
    loop = int(data.get("loop_count") or 0)
except Exception:
    loop = 0
if status in ("aborted", "error") or loop >= 5:
    print("stop")
else:
    print("go")
') || allow
  if [ "$action" = "stop" ]; then
    allow
  fi
fi

if printf '%s' "$input" | grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  allow
fi

read_command() {
  local file=$1
  [ -n "$file" ] || return 1
  [ -f "$file" ] || return 1
  [ -L "$file" ] && return 1
  awk 'NF && $0 !~ /^[[:space:]]*#/ { print; exit }' "$file"
}

find_root() {
  local root
  root=${CLAUDE_PROJECT_DIR:-}
  if [ -n "$root" ] && [ -d "$root" ] && [ ! -L "$root" ]; then
    printf '%s\n' "$root"
    return 0
  fi
  root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  if [ -n "$root" ] && [ -d "$root" ] && [ ! -L "$root" ]; then
    printf '%s\n' "$root"
    return 0
  fi
  return 1
}

agents_command() {
  local file=$1
  [ -f "$file" ] || return 1
  [ -L "$file" ] && return 1
  awk '
    /^验证命令：/ {
      if (match($0, /`[^`]+`/)) {
        print substr($0, RSTART + 1, RLENGTH - 2)
        exit
      }
    }
  ' "$file"
}

timeout_secs() {
  local secs=${VERIFY_TIMEOUT:-90}
  case $secs in
    ''|*[!0-9]*) secs=90 ;;
  esac
  if [ "$secs" -lt 1 ] || [ "$secs" -gt 600 ]; then
    secs=90
  fi
  printf '%s\n' "$secs"
}

run_limited() {
  local secs=$1
  local mode=$2
  local cmd=$3
  local outfile=$4
  local pid elapsed status
  if command -v timeout >/dev/null 2>&1; then
    set +e
    if [ "$mode" = "exec" ]; then
      timeout "$secs" "$cmd" >"$outfile" 2>&1
    else
      timeout "$secs" bash -c "$cmd" >"$outfile" 2>&1
    fi
    status=$?
    set -e
    STATUS_RUN=$status
    return 0
  fi
  if [ "$mode" = "exec" ]; then
    "$cmd" >"$outfile" 2>&1 &
  else
    bash -c "$cmd" >"$outfile" 2>&1 &
  fi
  pid=$!
  elapsed=0
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$elapsed" -ge "$secs" ]; then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      STATUS_RUN=124
      return 0
    fi
    sleep 1
    elapsed=$((elapsed + 1))
  done
  set +e
  wait "$pid"
  status=$?
  set -e
  STATUS_RUN=$status
}

root=$(find_root || true)
cmd=${VERIFY_COMMAND:-}
mode=shell
if [ -z "$cmd" ] && [ -n "${VERIFY_COMMAND_FILE:-}" ]; then
  cmd=$(read_command "$VERIFY_COMMAND_FILE" || true)
fi
if [ -z "$cmd" ] && [ -n "$root" ]; then
  if [ -f "$root/.agent/verify" ] && [ ! -L "$root/.agent/verify" ] && [ -x "$root/.agent/verify" ]; then
    cmd=$root/.agent/verify
    mode="exec"
  fi
fi
if [ -z "$cmd" ] && [ -n "$root" ]; then
  cmd=$(read_command "$root/.agent-kit/verify-command" || true)
fi
if [ -z "$cmd" ] && [ -n "$root" ]; then
  cmd=$(agents_command "$root/AGENTS.md" || true)
fi
if [ -z "$cmd" ] && [ -n "$root" ] && [ -f "$root/Makefile" ] && [ ! -L "$root/Makefile" ]; then
  if awk '$1 == "verify:" { found = 1 } END { exit !found }' "$root/Makefile"; then
    cmd="make -C $(printf '%q' "$root") verify"
  fi
fi

if [ -z "$cmd" ]; then
  allow
fi

out=$(mktemp "${TMPDIR:-/tmp}/agent-kit-verify.XXXXXX") || allow
# 只由下面的 trap 调用。0.9 报 SC2317，0.11 报 SC2329。
# shellcheck disable=SC2317,SC2329
cleanup_out() {
  rm -f "$out"
}
trap cleanup_out EXIT

if [ -n "$root" ]; then
  cd "$root" || allow
fi

secs=$(timeout_secs)
run_limited "$secs" "$mode" "$cmd" "$out" || allow

if [ "$STATUS_RUN" -eq 0 ]; then
  allow
fi

if [ "$STATUS_RUN" -eq 124 ]; then
  block "验证超过 ${secs} 秒，已停止。不能结束。
命令：${cmd}"
fi

tail_text=$(scrub_text "$(tail -n 40 "$out" | tr '\r' ' ' || true)")
block "验证没有通过，不能结束。
命令：${cmd}
退出码：${STATUS_RUN}
输出末尾：
${tail_text}"
