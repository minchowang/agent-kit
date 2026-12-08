#!/usr/bin/env bash
# 只使用临时目录。不写真实 HOME。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
HOOK=$ROOT/templates/hooks/stop-release.sh
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-release.XXXXXX")
listener=""
sleeper=""

cleanup() {
  # 不要 wait 被信号结束的子进程。bash 5.2 在 set -e 下对这种 wait 会跑 EXIT trap。
  if [ -n "$listener" ]; then
    kill "$listener" 2>/dev/null || true
  fi
  if [ -n "$sleeper" ]; then
    kill "$sleeper" 2>/dev/null || true
  fi
  rm -rf "$BASE"
}
trap cleanup EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'OK: %s\n' "$*"
}

run_hook() {
  set +e
  env -u CLAUDE_PROJECT_DIR "$@" bash "$HOOK" </dev/null >"$BASE/out" 2>"$BASE/err"
  HOOK_STATUS=$?
  set -e
}

bash -n "$HOOK"

mkdir -p "$BASE/empty"
empty_status=0
(
  cd "$BASE/empty" || exit 1
  env -u CLAUDE_PROJECT_DIR -u AGENT_KIT_RELEASE_FILE bash "$HOOK" </dev/null >"$BASE/out" 2>"$BASE/err"
) || empty_status=$?
[ "$empty_status" -eq 0 ] || fail "没有记录文件时应退出 0，实际 $empty_status"
ok "没有记录文件时放行"

run_hook AGENT_KIT_RELEASE_FILE="$BASE/missing"
[ "$HOOK_STATUS" -eq 0 ] || fail "指向不存在的记录文件时应退出 0，实际 $HOOK_STATUS"

: > "$BASE/empty-record"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/empty-record"
[ "$HOOK_STATUS" -eq 0 ] || fail "空记录文件时应退出 0，实际 $HOOK_STATUS"
ok "空记录放行"

if kill -0 99999999 2>/dev/null; then
  fail "测试用的空闲 pid 意外存在"
fi
dead=99999999
printf 'pid %s\n' "$dead" > "$BASE/dead"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/dead"
[ "$HOOK_STATUS" -eq 0 ] || fail "已退出的进程不应拦住，实际 $HOOK_STATUS"
ok "已退出的 pid 放行"

sleep 60 &
sleeper=$!
printf 'pid %s\n' "$sleeper" > "$BASE/live"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/live"
[ "$HOOK_STATUS" -eq 2 ] || fail "仍在运行的进程应退出 2，实际 $HOOK_STATUS"
grep -q "pid $sleeper" "$BASE/err" || fail "应指出仍在的 pid"
if ! kill -0 "$sleeper" 2>/dev/null; then
  fail "检查不应杀掉记录里的进程"
fi
ok "仍在的 pid 退出 2，且不杀进程"

run_hook_in() {
  local input=$1
  shift
  set +e
  printf '%s\n' "$input" | env -u CLAUDE_PROJECT_DIR "$@" bash "$HOOK" >"$BASE/out" 2>"$BASE/err"
  HOOK_STATUS=$?
  set -e
}

run_hook_in '{"stop_hook_active": true}' AGENT_KIT_RELEASE_FILE="$BASE/live"
[ "$HOOK_STATUS" -eq 0 ] || fail "stop_hook_active 为 true 时应退出 0，实际 $HOOK_STATUS"
ok "stop_hook_active 为 true 时放行"

run_hook_in '{"stop_hook_active": false}' AGENT_KIT_RELEASE_FILE="$BASE/live"
[ "$HOOK_STATUS" -eq 2 ] || fail "stop_hook_active 为 false 时仍应退出 2，实际 $HOOK_STATUS"
ok "stop_hook_active 为 false 时不放行"

set +e
env -u CLAUDE_PROJECT_DIR AGENT_KIT_RELEASE_TIMEOUT=0 AGENT_KIT_RELEASE_FILE="$BASE/live" bash "$HOOK" </dev/null >"$BASE/out" 2>"$BASE/err"
timeout_status=$?
set -e
[ "$timeout_status" -eq 0 ] || fail "超时时应退出 0，实际 $timeout_status"
grep -q '超时' "$BASE/err" || fail "超时应写明没检查完"
ok "超时放行"

printf 'nope\n' > "$BASE/bad"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/bad"
[ "$HOOK_STATUS" -eq 2 ] || fail "无法识别的行应退出 2，实际 $HOOK_STATUS"

printf 'pid 0\n' > "$BASE/zero"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/zero"
[ "$HOOK_STATUS" -eq 2 ] || fail "pid 0 应退出 2，实际 $HOOK_STATUS"

printf 'port 0\n' > "$BASE/port0"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/port0"
[ "$HOOK_STATUS" -eq 2 ] || fail "port 0 应退出 2，实际 $HOOK_STATUS"

printf 'port 65536\n' > "$BASE/porthigh"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/porthigh"
[ "$HOOK_STATUS" -eq 2 ] || fail "超出范围的端口应退出 2，实际 $HOOK_STATUS"
ok "坏记录退出 2"

mkdir -p "$BASE/dir-record"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/dir-record"
[ "$HOOK_STATUS" -eq 2 ] || fail "目录记录应退出 2，实际 $HOOK_STATUS"

printf 'secret\n' > "$BASE/secret"
ln -s "$BASE/secret" "$BASE/link-record"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/link-record"
[ "$HOOK_STATUS" -eq 2 ] || fail "符号链接记录应退出 2，实际 $HOOK_STATUS"
cmp -s "$BASE/secret" <(printf 'secret\n') || fail "不应跟随符号链接改写目标"
ok "符号链接记录不跟随"

{
  printf '# comment\n'
  printf '\n'
  printf 'pid %s\n' "$dead"
} > "$BASE/commented"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/commented"
[ "$HOOK_STATUS" -eq 0 ] || fail "注释和已退出 pid 应放行，实际 $HOOK_STATUS"
ok "注释行被忽略"

python3 - "$BASE/port" <<'PY' &
import socket
import sys
import time

path = sys.argv[1]
sock = socket.socket()
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.bind(("127.0.0.1", 0))
sock.listen(1)
with open(path, "w", encoding="utf-8") as handle:
    handle.write(str(sock.getsockname()[1]))
time.sleep(60)
PY
listener=$!
tries=0
while [ ! -s "$BASE/port" ]; do
  tries=$((tries + 1))
  [ "$tries" -le 50 ] || fail "监听端口没有写出来"
  sleep 0.1
done
port=$(cat "$BASE/port")
printf 'port %s\n' "$port" > "$BASE/open-port"
run_hook AGENT_KIT_RELEASE_FILE="$BASE/open-port"
[ "$HOOK_STATUS" -eq 2 ] || fail "仍在监听的端口应退出 2，实际 $HOOK_STATUS"
grep -q "port $port" "$BASE/err" || fail "应指出仍在监听的端口"
ok "仍在监听的端口退出 2"

kill "$listener" 2>/dev/null || true
listener=""
sleep 0.2
run_hook AGENT_KIT_RELEASE_FILE="$BASE/open-port"
[ "$HOOK_STATUS" -eq 0 ] || fail "端口关闭后应退出 0，实际 $HOOK_STATUS"
ok "端口关闭后放行"

ok "stop-release 检查完成"
