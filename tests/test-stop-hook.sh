#!/usr/bin/env bash
# Stop hook 的行为。只用临时目录。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-hook.XXXXXX")
trap 'rm -rf "$BASE"' EXIT
HOOK=$ROOT/templates/hooks/stop-verify.sh

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'OK: %s\n' "$*"
}

bash -n "$HOOK"

empty=$BASE/empty
mkdir -p "$empty"
set +e
CLAUDE_PROJECT_DIR=$empty HOOK_DIALECT=claude bash "$HOOK" </dev/null >"$BASE/allow.out" 2>"$BASE/allow.err"
status=$?
set -e
[ "$status" -eq 0 ] || fail "没有验证命令时应放行，实际 $status"
[ ! -s "$BASE/allow.out" ] || fail "放行时 stdout 应为空"

set +e
CLAUDE_PROJECT_DIR=$empty VERIFY_COMMAND='exit 1' HOOK_DIALECT=claude bash "$HOOK" </dev/null >"$BASE/block.out" 2>"$BASE/block.err"
status=$?
set -e
[ "$status" -eq 2 ] || fail "验证失败应退出 2，实际 $status"
[ ! -s "$BASE/block.out" ] || fail "Claude 失败时 stdout 应为空"
grep -q '验证没有通过' "$BASE/block.err" || fail "stderr 应说明验证没有通过"
if grep -E -i -q 'no such file|can'"'"'t open|cannot open' "$BASE/block.err"; then
  fail "失败信息里不该出现会被当成脚本缺失的字样"
fi

set +e
CLAUDE_PROJECT_DIR=$empty VERIFY_COMMAND='printf "No such file\n"; exit 1' HOOK_DIALECT=claude bash "$HOOK" </dev/null >"$BASE/scrub.out" 2>"$BASE/scrub.err"
status=$?
set -e
[ "$status" -eq 2 ] || fail "带敏感字样的输出仍应退出 2，实际 $status"
if grep -E -i -q 'no such file|can'"'"'t open' "$BASE/scrub.err"; then
  fail "应抹掉输出里的缺失文件字样"
fi
grep -q 'missing path' "$BASE/scrub.err" || fail "应保留改写后的输出"

set +e
printf '%s\n' '{"stop_hook_active":true}' | CLAUDE_PROJECT_DIR=$empty VERIFY_COMMAND='exit 1' HOOK_DIALECT=claude bash "$HOOK" >"$BASE/again.out" 2>"$BASE/again.err"
status=$?
set -e
[ "$status" -eq 0 ] || fail "stop_hook_active 时应放行，实际 $status"

set +e
printf '%s\n' '{"stop_hook_active":true}' | CLAUDE_PROJECT_DIR=$empty VERIFY_COMMAND='exit 1' HOOK_DIALECT=codex bash "$HOOK" >"$BASE/codex-again.out"
status=$?
set -e
[ "$status" -eq 0 ] || fail "Codex 的 stop_hook_active 也应放行，实际 $status"

proj=$BASE/proj
mkdir -p "$proj/.agent"
printf '%s\n' '#!/bin/sh' 'exit 3' > "$proj/.agent/verify"
chmod +x "$proj/.agent/verify"
set +e
CLAUDE_PROJECT_DIR=$proj HOOK_DIALECT=codex bash "$HOOK" </dev/null >"$BASE/exec.out" 2>"$BASE/exec.err"
status=$?
set -e
[ "$status" -eq 2 ] || fail ".agent/verify 失败应退出 2，实际 $status"
grep -q '退出码：3' "$BASE/exec.err" || fail "应报告 .agent/verify 的退出码"

ln -s /tmp "$proj/.agent/verify-link"
rm "$proj/.agent/verify"
ln -s "$proj/.agent/verify-link" "$proj/.agent/verify"
set +e
CLAUDE_PROJECT_DIR=$proj HOOK_DIALECT=claude bash "$HOOK" </dev/null >"$BASE/link.out"
status=$?
set -e
[ "$status" -eq 0 ] || fail "符号链接形式的 .agent/verify 应跳过并放行，实际 $status"
rm "$proj/.agent/verify"

printf '%s\n' '# 仓库' '验证命令：`exit 4`' > "$proj/AGENTS.md"
set +e
CLAUDE_PROJECT_DIR=$proj HOOK_DIALECT=claude bash "$HOOK" </dev/null >"$BASE/agents.out" 2>"$BASE/agents.err"
status=$?
set -e
[ "$status" -eq 2 ] || fail "AGENTS.md 的验证命令失败应退出 2，实际 $status"
grep -q 'exit 4' "$BASE/agents.err" || fail "应写上 AGENTS.md 里的命令"

rm "$proj/AGENTS.md"
printf '%s\n' 'verify:' '	false' > "$proj/Makefile"
set +e
CLAUDE_PROJECT_DIR=$proj HOOK_DIALECT=claude bash "$HOOK" </dev/null >"$BASE/make.out" 2>"$BASE/make.err"
status=$?
set -e
[ "$status" -eq 2 ] || fail "Makefile verify 失败应退出 2，实际 $status"
grep -q 'make -C' "$BASE/make.err" || fail "应执行 make verify"

set +e
CLAUDE_PROJECT_DIR=$empty VERIFY_COMMAND='sleep 30' VERIFY_TIMEOUT=1 HOOK_DIALECT=claude bash "$HOOK" </dev/null >"$BASE/time.out" 2>"$BASE/time.err"
status=$?
set -e
[ "$status" -eq 2 ] || fail "超时应退出 2，实际 $status"
grep -q '超过 1 秒' "$BASE/time.err" || fail "超时应说明时限"

printf '%s\n' '{"status":"aborted","loop_count":1}' | HOOK_DIALECT=cursor CLAUDE_PROJECT_DIR=$empty VERIFY_COMMAND='exit 1' bash "$HOOK" >"$BASE/abort.out"
cmp -s "$BASE/abort.out" <(printf '%s\n' '{}') || fail "Cursor aborted 时不应跟进"

ok "Stop hook 覆盖放行、失败、续跑、超时和三种命令来源"
