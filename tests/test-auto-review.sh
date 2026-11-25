#!/usr/bin/env bash
# 校验定时评审模板：语法、选范围、去重、打码。不调用模型，不写真实主目录。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
AUTO="$ROOT/templates/auto-review"
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-auto-review.XXXXXX")
trap 'rm -rf "$BASE"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

select_scope() {
  local config=$1
  local out=$2
  shift 2
  (
    cd "$repo"
    env "$@" python3 "$AUTO/select-scope.py" "$config" "$out"
  )
}

python3 -m py_compile "$AUTO/select-scope.py" "$AUTO/dedupe-report.py" "$AUTO/extract-report.py"
for item in README.md prompt.md cursor-automation-prompt.md; do
  python3 "$ROOT/scripts/doc-check.py" --no-external "$AUTO/$item" || fail "doc-check 未通过：$item"
done

for workflow in "$AUTO/workflows/"*.yml; do
  grep -q 'persist-credentials: false' "$workflow" || fail "检出仍会留下推送凭证：$workflow"
  grep -q 'issues: write' "$workflow" || fail "没有单独的 issue 写权限：$workflow"
  if grep -q 'contents: write' "$workflow"; then
    fail "workflow 不应申请 contents: write：$workflow"
  fi
  if grep -E -q 'git push|pr merge|pull-requests: write' "$workflow"; then
    fail "workflow 含有推送或合并：$workflow"
  fi
  if grep -E -q 'allow-bots: true|allowed_bots: "\*"' "$workflow"; then
    fail "workflow 放宽了 bot 触发：$workflow"
  fi
done
grep -q 'anthropics/claude-code-action@v1' "$AUTO/workflows/auto-review-claude.yml" || fail "Claude workflow 没有钉官方 action"
grep -q 'openai/codex-action@v1' "$AUTO/workflows/auto-review-codex.yml" || fail "Codex workflow 没有钉官方 action"
grep -q 'sandbox: read-only' "$AUTO/workflows/auto-review-codex.yml" || fail "Codex 没有使用只读 sandbox"
if grep -q 'permission-profile:' "$AUTO/workflows/auto-review-codex.yml"; then
  fail "Codex workflow 同时写了互斥的 permission-profile"
fi
grep -q 'ANTHROPIC_API_KEY' "$AUTO/workflows/auto-review-claude.yml" || fail "Claude workflow 没有密钥占位"
grep -q 'OPENAI_API_KEY' "$AUTO/workflows/auto-review-codex.yml" || fail "Codex workflow 没有密钥占位"
grep -q 'templates/auto-review/README.md' "$ROOT/shared/AGENTS.md" || fail "共享规则没有指向定时评审"
grep -q '本脚本不复制 workflow' "$ROOT/scripts/install.sh" || fail "安装脚本没有说明不复制 workflow"
grep -q '定时自动评审' "$ROOT/README.md" || fail "README 没有定时评审"
grep -q '未做跨模型审查' "$AUTO/prompt.md" || fail "提示词没有写明单模型"
grep -q 'Open pull request' "$AUTO/cursor-automation-prompt.md" || fail "Cursor 提示词没有要求关掉开 PR 工具"

repo="$BASE/repo"
mkdir -p "$repo/src" "$repo/other"
git -C "$repo" init -b main >/dev/null
git -C "$repo" config user.email test@example.com
git -C "$repo" config user.name test
printf 'old\n' > "$repo/src/old.txt"
GIT_AUTHOR_DATE='2020-01-01T00:00:00Z' GIT_COMMITTER_DATE='2020-01-01T00:00:00Z' \
  git -C "$repo" add src/old.txt
GIT_AUTHOR_DATE='2020-01-01T00:00:00Z' GIT_COMMITTER_DATE='2020-01-01T00:00:00Z' \
  git -C "$repo" commit -m old >/dev/null
old_sha=$(git -C "$repo" rev-parse HEAD)

cat > "$repo/config.yml" <<'EOF'
enabled: true
lookback_days: 7
max_files: 40
max_diff_lines: 400
post_when_empty: false
paths:
  - src
EOF
select_scope "$repo/config.yml" "$BASE/old-out" \
  || fail "只有过期提交时选范围不应失败"
grep -q 'false' "$BASE/old-out/ready" || fail "过期提交不应进入扫描"
if grep -q 'old.txt' "$BASE/old-out/scope.md"; then
  fail "过期提交的文件进了范围"
fi

printf 'token = "ghp_abcdefghijklmnopqrstuvwxyz012345"\n' > "$repo/src/new.txt"
git -C "$repo" add src/new.txt
git -C "$repo" commit -m new >/dev/null
head_sha=$(git -C "$repo" rev-parse HEAD)
select_scope "$repo/config.yml" "$BASE/new-out"
grep -q 'true' "$BASE/new-out/ready" || fail "新提交应进入扫描"
grep -q 'new.txt' "$BASE/new-out/scope.md" || fail "范围没有包含新文件"
if grep -q 'ghp_' "$BASE/new-out/scope.md"; then
  fail "范围文件含有密钥样式"
fi
grep -q 'auto-review-range' "$BASE/new-out/scope.md" || fail "范围文件没有标记"

select_scope "$repo/config.yml" "$BASE/since-out" "SINCE_SHA=$old_sha"
grep -q 'true' "$BASE/since-out/ready" || fail "上次提交之后的增量应进入扫描"
grep -q "$old_sha..$head_sha" "$BASE/since-out/range" || fail "增量范围没有用上次提交"

select_scope "$repo/config.yml" "$BASE/same-out" "SINCE_SHA=$head_sha"
grep -q 'false' "$BASE/same-out/ready" || fail "没有新变更时不应发评论"

printf 'other\n' > "$repo/other/keep.txt"
git -C "$repo" add other/keep.txt
git -C "$repo" commit -m other >/dev/null
cat > "$repo/rotate.yml" <<'EOF'
enabled: true
lookback_days: 7
max_files: 1
max_diff_lines: 400
post_when_empty: false
paths:
  - src
  - other
EOF
select_scope "$repo/rotate.yml" "$BASE/rotate-out" "RUN_NUMBER=2"
grep -q 'true' "$BASE/rotate-out/ready" || fail "轮转到第二个目录时应有结果"
grep -q 'other' "$BASE/rotate-out/scope.md" || fail "没有轮转到第二个目录"
select_scope "$repo/rotate.yml" "$BASE/rotate-since-out" "SINCE_SHA=$old_sha"
grep -q '不用上次扫描的提交' "$BASE/rotate-since-out/scope.md" || fail "多目录时不应改用上次扫描提交"

cat > "$repo/off.yml" <<'EOF'
enabled: false
paths:
  - src
EOF
select_scope "$repo/off.yml" "$BASE/off-out"
grep -q 'false' "$BASE/off-out/ready" || fail "enabled 为 false 时仍在扫描"

cat > "$repo/all.yml" <<'EOF'
enabled: true
paths:
EOF
select_scope "$repo/all.yml" "$BASE/all-out"
grep -q '拒绝全仓扫描' "$BASE/all-out/reason" || fail "空 paths 应拒绝全仓扫描"

cat > "$repo/escape.yml" <<'EOF'
enabled: true
paths:
  - ../outside
EOF
select_scope "$repo/escape.yml" "$BASE/escape-out"
grep -q 'false' "$BASE/escape-out/ready" || fail "越界路径不应扫描"

select_scope "$AUTO/config.example.yml" "$BASE/example-out"
grep -q 'false' "$BASE/example-out/ready" || fail "示例配置在没有对应目录时不应扫描"
grep -q '路径不存在' "$BASE/example-out/reason" || fail "示例配置没有被读到"

cat > "$repo/bad.yml" <<'EOF'
enabled: maybe
paths:
  - src
EOF
if select_scope "$repo/bad.yml" "$BASE/bad-out" >/dev/null 2>"$BASE/bad.err"; then
  fail "非法配置应失败"
fi
grep -q 'true 或 false' "$BASE/bad.err" || fail "非法配置没有说明原因"

printf '%s\n' '{"report":"## 仓库层\n\n看过 src/new.txt。"}' > "$BASE/model.json"
python3 "$AUTO/extract-report.py" "$BASE/model.json" "$BASE/report.md"
grep -q '仓库层' "$BASE/report.md" || fail "没有从 JSON 取出报告"
python3 "$AUTO/dedupe-report.py" \
  --report "$BASE/report.md" \
  --scope "$BASE/new-out/scope.md" \
  --previous "$BASE/missing-previous.txt" \
  --out "$BASE/body.md"
grep -q 'auto-review-range' "$BASE/body.md" || fail "评论没有带上范围标记"
set +e
python3 "$AUTO/dedupe-report.py" \
  --report "$BASE/report.md" \
  --scope "$BASE/new-out/scope.md" \
  --previous "$BASE/body.md" \
  --out "$BASE/body-again.md"
dedupe_status=$?
set -e
[ "$dedupe_status" -eq 3 ] || fail "同一范围不应再次发布，实际 $dedupe_status"
printf 'token = "ghp_abcdefghijklmnopqrstuvwxyz012345"\n' > "$BASE/leak.md"
printf '<!-- auto-review-range: leak -->\n' >> "$BASE/leak.md"
python3 "$AUTO/dedupe-report.py" \
  --report "$BASE/leak.md" \
  --previous "$BASE/missing-previous.txt" \
  --out "$BASE/leak-body.md"
if grep -q 'ghp_' "$BASE/leak-body.md"; then
  fail "评论正文含有密钥样式"
fi

if command -v actionlint >/dev/null 2>&1; then
  actionlint -shellcheck= -pyflakes= "$AUTO/workflows/auto-review-claude.yml" "$AUTO/workflows/auto-review-codex.yml"
fi

printf 'OK: 定时评审模板通过本地校验\n'
