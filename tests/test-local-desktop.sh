#!/usr/bin/env bash
# 只使用临时目录。不写真实 HOME，不执行 npx、curl 或官方安装脚本。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
DESK=$ROOT/scripts/local-desktop.sh
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-desktop.XXXXXX")
trap 'rm -rf "$BASE"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'OK: %s\n' "$*"
}

bash -n "$DESK"
"$DESK" --help >/dev/null
set +e
"$DESK" --nope >/dev/null 2>&1
status=$?
set -e
[ "$status" -eq 2 ] || fail "未知参数应退出 2，实际 $status"
ok "local-desktop 帮助与未知参数"

python3 - "$DESK" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
    if "curl" not in line and "npx " not in line and "eval " not in line:
        continue
    stripped = line.strip()
    if stripped.startswith("#") or stripped.startswith("printf ") or stripped.startswith("echo "):
        continue
    sys.exit("%s:%s 可能执行了安装命令" % (lineno, line))
PY

forbid=$BASE/forbid
linuxbin=$BASE/linuxbin
mkdir -p "$forbid" "$linuxbin"
for cmd in curl npx codex claude; do
  printf '#!/bin/sh\nprintf "ran %%s\\n" "%s" >> "%s"\nexit 99\n' "$cmd" "$BASE/ran" > "$forbid/$cmd"
  chmod +x "$forbid/$cmd"
done
printf '#!/bin/sh\nprintf "Darwin\\n"\n' > "$forbid/uname"
printf '#!/bin/sh\nprintf "Linux\\n"\n' > "$linuxbin/uname"
chmod +x "$forbid/uname" "$linuxbin/uname"

safe_path="$forbid:/usr/bin:/bin"
linux_path="$linuxbin:$forbid:/usr/bin:/bin"

printf 'keep\n' > "$BASE/linux-file"
set +e
linux_out=$(PATH="$linux_path" bash "$DESK" --into "$BASE/linux-file" 2>"$BASE/linux.err")
linux_status=$?
set -e
[ "$linux_status" -eq 0 ] || fail "非 Darwin 应退出 0，实际 $linux_status"
printf '%s\n' "$linux_out" | grep -q '跳过本地桌面' || fail "非 Darwin 应打印跳过"
cmp -s "$BASE/linux-file" <(printf 'keep\n') || fail "非 Darwin 不应改写 --into"
[ ! -e "$BASE/ran" ] || fail "非 Darwin 路径执行了安装命令：$(cat "$BASE/ran")"
ok "非 Darwin 跳过且不写文件"

dest="$BASE/desk rules/local.md"
mkdir -p "$(dirname "$dest")"
printf 'keep\n' > "$dest"
set +e
darwin_out=$(PATH="$safe_path" bash "$DESK" --into "$dest" 2>"$BASE/darwin.err")
darwin_status=$?
set -e
[ "$darwin_status" -eq 0 ] || fail "Darwin 检查应退出 0，实际 $darwin_status。$(cat "$BASE/darwin.err")"
printf '%s\n' "$darwin_out" | grep -F -q '未找到' || fail "应报告未找到的桌面命令"
printf '%s\n' "$darwin_out" | grep -F -q 'npx skills add citrolabs/ego-lite' || fail "应打印 ego-lite 的 skill 命令"
printf '%s\n' "$darwin_out" | grep -F -q 'https://lite.ego.app/' || fail "应打印 Ego Lite 应用地址"
printf '%s\n' "$darwin_out" | grep -F -q 'cua.ai/driver/install.sh' || fail "应打印 Cua 官方安装脚本"
printf '%s\n' "$darwin_out" | grep -F -q 'cua-driver permissions grant' || fail "应打印 permissions grant"
printf '%s\n' "$darwin_out" | grep -F -q 'cua-driver connect --client codex' || fail "应打印 connect --client codex"
printf '%s\n' "$darwin_out" | grep -F -q 'cua-driver doctor' || fail "应打印 doctor"
grep -q -F 'keep' "$dest" || fail "应保留原有内容"
[ "$(grep -c -F '<!-- agent-kit:local-desktop:begin -->' "$dest")" -eq 1 ] || fail "应追加一块桌面规则"
grep -q -F 'ego-browser skill' "$dest" || fail "规则应要求先跑 ego-browser skill"
grep -q -F 'orca snapshot' "$dest" || fail "规则应写明 Orca snapshot"
grep -q -F 'orca click' "$dest" || fail "规则应写明 Orca click"
grep -q -F 'orca fill' "$dest" || fail "规则应写明 Orca fill"
grep -q -F 'Playwright' "$dest" || fail "规则应写明 Playwright 回退"
[ ! -e "$BASE/ran" ] || fail "Darwin 检查执行了安装命令：$(cat "$BASE/ran")"
PATH="$safe_path" bash "$DESK" --into "$dest" >/dev/null
[ "$(grep -c -F '<!-- agent-kit:local-desktop:begin -->' "$dest")" -eq 1 ] || fail "重复运行不应再追加一块"
ok "Darwin 只打印下一步并追加一次标记块"

cp "$dest" "$BASE/once"
printf '<!-- agent-kit:local-desktop:begin -->\nonly begin\n' > "$BASE/broken"
set +e
PATH="$safe_path" bash "$DESK" --into "$BASE/broken" >/dev/null 2>&1
broken_status=$?
set -e
[ "$broken_status" -eq 1 ] || fail "标记不完整时应退出 1，实际 $broken_status"
cmp -s "$BASE/broken" <(printf '<!-- agent-kit:local-desktop:begin -->\nonly begin\n') || fail "标记不完整时不应改写文件"
ok "不完整标记不改写"

printf 'secret\n' > "$BASE/secret"
ln -s "$BASE/secret" "$BASE/link"
set +e
PATH="$safe_path" bash "$DESK" --into "$BASE/link" >/dev/null 2>&1
link_status=$?
set -e
[ "$link_status" -eq 1 ] || fail "符号链接目标应拒绝，实际 $link_status"
cmp -s "$BASE/secret" <(printf 'secret\n') || fail "不应写穿符号链接"
mkdir -p "$BASE/real parent"
ln -s "$BASE/real parent" "$BASE/linked-parent"
set +e
PATH="$safe_path" bash "$DESK" --into "$BASE/linked-parent/rules.md" >/dev/null 2>&1
parent_status=$?
set -e
[ "$parent_status" -eq 1 ] || fail "符号链接上级目录应拒绝，实际 $parent_status"
[ ! -e "$BASE/real parent/rules.md" ] || fail "不应写入符号链接指向的目录"
ok "桌面规则不跟随符号链接"

proj="$BASE/proj with spaces"
set +e
setup_out=$(PATH="$safe_path" "$ROOT/scripts/setup-project.sh" --project "$proj" --only lead --with-egm --with-local-desktop 2>"$BASE/setup.err")
setup_status=$?
set -e
[ "$setup_status" -eq 0 ] || fail "setup-project 选装参数应成功，实际 $setup_status。$(cat "$BASE/setup.err")"
printf '%s\n' "$setup_out" | grep -F -q 'codex plugin marketplace add google/elephant-goldfish-model' || fail "setup 未打印 EGM 命令"
printf '%s\n' "$setup_out" | grep -F -q '41d5696aee3212f5e6ca7e4360a9d09e8d2333b5' || fail "setup 未打印已核对提交"
grep -q -F '<!-- agent-kit:local-desktop:begin -->' "$proj/.agents/local-desktop.md" || fail "setup 未追加桌面规则"
[ -L "$proj/.agents/skills/lead" ] || fail "setup 应仍安装 lead"
[ ! -e "$proj/.agents/skills/diagram" ] || fail "--only lead 不应安装 diagram"
[ ! -e "$BASE/ran" ] || fail "setup 执行了安装命令：$(cat "$BASE/ran")"
ok "setup-project 的选装参数只打印、不执行"

ok "local-desktop 检查完成"
