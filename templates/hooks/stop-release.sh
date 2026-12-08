#!/usr/bin/env bash
# 只检查本会话记录下来的 PID 和端口。没有记录文件就退出 0。
# 记录文件：AGENT_KIT_RELEASE_FILE，否则是仓库根目录的 .agent-kit/release-session。
# 每行一条：pid <数字> 或 port <数字>。空行和 # 开头的行忽略。
# 进程还在，或 127.0.0.1 上的端口还在监听，就退出 2。
# 输入里 stop_hook_active 为 true 时退出 0。
# 检查超过 AGENT_KIT_RELEASE_TIMEOUT 秒（默认 15）就退出 0，避免拖住 Stop hook。
set -euo pipefail

timeout_secs=${AGENT_KIT_RELEASE_TIMEOUT:-15}
case $timeout_secs in
  ''|*[!0-9]*)
    printf '%s\n' "AGENT_KIT_RELEASE_TIMEOUT 不是非负整数，本次放行。" >&2
    exit 0
    ;;
esac

if [ -t 0 ]; then
  input=""
else
  input=$(cat || true)
fi

if printf '%s' "$input" | grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  exit 0
fi

start=${SECONDS:-0}
timed_out() {
  [ $((SECONDS - start)) -ge "$timeout_secs" ]
}

if timed_out; then
  printf '%s\n' "收尾检查超时，本次放行。请在汇报里写明没检查完。" >&2
  exit 0
fi

record=${AGENT_KIT_RELEASE_FILE:-}
if [ -z "$record" ]; then
  root=${CLAUDE_PROJECT_DIR:-}
  if [ -z "$root" ] || [ ! -d "$root" ] || [ -L "$root" ]; then
    root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  fi
  if [ -n "${root:-}" ]; then
    record=$root/.agent-kit/release-session
  fi
fi

if [ -z "$record" ] || [ ! -e "$record" ]; then
  exit 0
fi

if [ -L "$record" ] || [ ! -f "$record" ]; then
  printf '%s\n' "收尾记录不是普通文件，不跟随：$record" >&2
  exit 2
fi

port_open() {
  python3 - "$1" <<'PY'
import socket
import sys

port = int(sys.argv[1])
sock = socket.socket()
sock.settimeout(0.2)
try:
    sock.connect(("127.0.0.1", port))
except Exception:
    sys.exit(1)
else:
    sys.exit(0)
finally:
    sock.close()
PY
}

leftover=0
while IFS= read -r line || [ -n "$line" ]; do
  if timed_out; then
    if [ "$leftover" -ne 0 ]; then
      exit 2
    fi
    printf '%s\n' "收尾检查超时，本次放行。请在汇报里写明没检查完。" >&2
    exit 0
  fi
  trim=${line#"${line%%[![:space:]]*}"}
  case $trim in
    ''|'#'*)
      continue
      ;;
  esac
  read -r kind value extra <<< "$trim"
  if [ -n "${extra:-}" ]; then
    printf '%s\n' "无法识别的记录行：$line" >&2
    leftover=1
    continue
  fi
  case ${kind:-} in
    pid)
      case ${value:-} in
        ''|*[!0-9]*|0)
          printf '%s\n' "无法识别的 pid：$line" >&2
          leftover=1
          continue
          ;;
      esac
      if kill -0 "$value" 2>/dev/null; then
        printf '%s\n' "进程仍在：pid $value" >&2
        leftover=1
      fi
      ;;
    port)
      case ${value:-} in
        ''|*[!0-9]*)
          printf '%s\n' "无法识别的 port：$line" >&2
          leftover=1
          continue
          ;;
      esac
      if [ "${#value}" -gt 5 ] || [ "$((10#$value))" -lt 1 ] || [ "$((10#$value))" -gt 65535 ]; then
        printf '%s\n' "端口超出范围：$line" >&2
        leftover=1
        continue
      fi
      if ! command -v python3 >/dev/null 2>&1; then
        printf '%s\n' "没有 python3，跳过端口 $value。" >&2
        continue
      fi
      if port_open "$value"; then
        printf '%s\n' "端口仍在监听：port $value" >&2
        leftover=1
      fi
      ;;
    *)
      printf '%s\n' "无法识别的记录行：$line" >&2
      leftover=1
      ;;
  esac
done < "$record"

if [ "$leftover" -ne 0 ]; then
  exit 2
fi
exit 0
