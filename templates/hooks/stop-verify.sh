#!/usr/bin/env bash
# 验证没通过时不要结束本轮。
# 命令来自 VERIFY_COMMAND、VERIFY_COMMAND_FILE，或项目里的 .agent-kit/verify-command。
# 都没有时放行。脚本自身出错也放行，避免把会话卡死。
# Claude 和 Codex 失败时打印 {"decision":"block","reason":"..."}。
# Cursor 失败时打印 {"followup_message":"..."}；aborted、error 或 loop_count>=5 时不跟进。
# 不使用某台机器上的固定路径。

dialect=${HOOK_DIALECT:-claude}
input=$(cat || true)

allow() {
  if [ "$dialect" = "cursor" ]; then
    printf '%s\n' '{}'
  fi
  exit 0
}

if [ "$dialect" = "cursor" ]; then
  if ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' '没有 python3，无法读取 Cursor 的 stop 输入，本次放行。' >&2
    allow
  fi
  action=$(printf '%s' "$input" | python3 -c 'import json,sys
raw=sys.stdin.read().strip()
if not raw:
    print("go")
    raise SystemExit
try:
    data=json.loads(raw)
except Exception:
    print("go")
    raise SystemExit
status=str(data.get("status") or "")
try:
    loop=int(data.get("loop_count") or 0)
except Exception:
    loop=0
if status in ("aborted", "error") or loop >= 5:
    print("stop")
else:
    print("go")
') || allow
  if [ "$action" = "stop" ]; then
    allow
  fi
fi

if [ "$dialect" != "cursor" ] && printf '%s' "$input" | grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  again=1
else
  again=0
fi

read_command() {
  local file=$1
  [ -n "$file" ] || return 1
  [ -f "$file" ] || return 1
  [ -L "$file" ] && return 1
  awk 'NF && $0 !~ /^[[:space:]]*#/ { print; exit }' "$file"
}

cmd=${VERIFY_COMMAND:-}
if [ -z "$cmd" ]; then
  cmd=$(read_command "${VERIFY_COMMAND_FILE:-}" || true)
fi
if [ -z "$cmd" ]; then
  root=${CLAUDE_PROJECT_DIR:-}
  if [ -z "$root" ] || [ ! -d "$root" ] || [ -L "$root" ]; then
    root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  fi
  if [ -n "$root" ]; then
    cmd=$(read_command "$root/.agent-kit/verify-command" || true)
  fi
fi

if [ -z "$cmd" ]; then
  allow
fi

out=$(mktemp "${TMPDIR:-/tmp}/agent-kit-verify.XXXXXX") || allow
bash -c "$cmd" >"$out" 2>&1
status=$?
if [ "$status" -eq 0 ]; then
  rm -f "$out"
  allow
fi

tail_text=$(tail -n 40 "$out" | tr '\r' ' ' || true)
rm -f "$out"
reason="验证没有通过，不能把这项写成完成。命令：${cmd}
退出码：${status}
输出末尾：
${tail_text}"

if [ "$again" -eq 1 ]; then
  printf '%s\n' "已经因验证失败续跑过一次，本次放行，交付时写明未通过。" "$reason" >&2
  allow
fi

if ! command -v python3 >/dev/null 2>&1; then
  if [ "$dialect" = "cursor" ]; then
    printf '%s\n' '没有 python3，无法给出 followup_message，本次放行。' >&2
    allow
  fi
  printf '%s\n' "$reason" >&2
  exit 2
fi

HOOK_DIALECT=$dialect HOOK_REASON=$reason python3 -c 'import json,os
reason=os.environ.get("HOOK_REASON","")
if os.environ.get("HOOK_DIALECT")=="cursor":
    print(json.dumps({"followup_message": reason}, ensure_ascii=False))
else:
    print(json.dumps({"decision":"block","reason": reason}, ensure_ascii=False))
'
exit 0
