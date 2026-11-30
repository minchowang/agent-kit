#!/usr/bin/env bash
# 用本地 git 镜像检查固定提交的获取。不访问网络。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-fetch-test.XXXXXX")
trap 'rm -rf "$BASE"' EXIT
export AGENT_KIT_TEST_MIRROR=1

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'OK: %s\n' "$*"
}

src=$BASE/src
mkdir -p "$src/skills/demo"
cat > "$src/skills/demo/SKILL.md" <<'EOF'
---
name: demo
description: 测试用
---

# Demo
EOF
git -C "$src" init -q -b main
git -C "$src" config user.email t@example.com
git -C "$src" config user.name t
git -C "$src" add skills/demo/SKILL.md
git -C "$src" commit -qm 'demo skill'
git -C "$src" config uploadpack.allowReachableSHA1InWant true
git -C "$src" config uploadpack.allowAnySHA1InWant true
sha=$(git -C "$src" rev-parse HEAD)

dest=$BASE/out/.agent-kit/fetched/demo
mkdir -p "$(dirname "$dest")"
"$ROOT/scripts/fetch-pinned.sh" \
  --dest "$dest" \
  --repo "$src" \
  --commit "$sha" \
  --path skills/demo \
  --allow-unlisted \
  --manual-only
grep -q '^disable-model-invocation: true$' "$dest/SKILL.md" || fail "应补上手动调用开关"
grep -q 'allow_implicit_invocation: false' "$dest/agents/openai.yaml" || fail "应写上 Codex 策略"
[ "$(cat "$dest/STAMP")" = "$sha" ] || fail "STAMP 与提交不符"

"$ROOT/scripts/fetch-pinned.sh" \
  --dest "$dest" \
  --repo "$src" \
  --commit "$sha" \
  --path skills/demo \
  --allow-unlisted \
  --manual-only >/dev/null
count=$(grep -c 'disable-model-invocation:' "$dest/SKILL.md")
[ "$count" -eq 1 ] || fail "重复获取不应把开关写两次"

set +e
AGENT_KIT_TEST_MIRROR= "$ROOT/scripts/fetch-pinned.sh" \
  --dest "$BASE/nope" \
  --repo https://github.com/example/not-allowed \
  --commit "$sha" \
  --path skills/demo >"$BASE/deny.out" 2>"$BASE/deny.err"
status=$?
set -e
[ "$status" -ne 0 ] || fail "未列出的来源应被拒绝"
grep -q '拒绝未列出的来源' "$BASE/deny.err" || fail "拒绝信息应说明来源"

python3 "$ROOT/scripts/hook-config.py" claude 'bash "/tmp/a b/stop-verify.sh"' >"$BASE/hook.json"
python3 - "$BASE/hook.json" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
command = data["hooks"]["Stop"][0]["hooks"][0]["command"]
assert "AGENT_KIT_HOOK" not in command
assert "/tmp/a b/stop-verify.sh" in command
assert data["hooks"]["Stop"][0]["hooks"][0]["timeout"] == 120
PY

ok "固定提交的获取会拒绝未列出的来源，并给技能补上手动开关"
