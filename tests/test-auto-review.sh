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

python3 -m py_compile "$AUTO/select-scope.py" "$AUTO/prepare-business.py" "$AUTO/dedupe-report.py" "$AUTO/extract-report.py"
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
grep -q '未加载业务 skill，未做端到端判断' "$AUTO/prompt.md" || fail "提示词没有写未加载业务 skill"
for workflow in "$AUTO/workflows/"*.yml; do
  grep -q 'workflow_dispatch:' "$workflow" || fail "workflow 没有手动触发：$workflow"
  grep -q 'repository_dispatch:' "$workflow" || fail "workflow 没有外部入口：$workflow"
  grep -q 'types: \[auto-review\]' "$workflow" || fail "外部入口的事件名不对：$workflow"
  grep -q 'AUTO_REVIEW_READ_TOKEN' "$workflow" || fail "workflow 没有只读令牌占位：$workflow"
  grep -q 'prepare-business.py' "$workflow" || fail "workflow 没有准备业务上下文：$workflow"
  if grep -E -q 'schedule:|cron:' "$workflow"; then
    fail "workflow 仍有内置定时：$workflow"
  fi
done
if grep -R -n '60 天' "$AUTO"; then
  fail "模板仍写着长期无活动会停掉 schedule"
fi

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

phrase='未加载业务 skill，未做端到端判断'
printf '# scope\n' > "$BASE/biz-scope.md"
(
  cd "$repo"
  AUTO_REVIEW_READ_TOKEN='ghp_should_not_leak' \
    python3 "$AUTO/prepare-business.py" "$AUTO/config.example.yml" "$BASE/biz-scope.md" "$BASE/biz-related"
)
grep -q "$phrase" "$BASE/biz-scope.md" || fail "未配置业务 skill 时没有写明未做端到端判断"
if grep -q 'ghp_should_not_leak' "$BASE/biz-scope.md"; then
  fail "范围文件写出了令牌"
fi
if [ -d "$BASE/biz-related" ]; then
  fail "未配置业务 skill 时不应检出相关仓库"
fi

mkdir -p "$repo/skills/billing"
printf '# billing\n' > "$repo/skills/billing/SKILL.md"
cat > "$repo/biz.yml" <<'EOF'
enabled: true
skills:
  - skills/billing/SKILL.md
related_repos:
EOF
printf '# scope\n' > "$BASE/biz-hit.md"
(
  cd "$repo"
  python3 "$AUTO/prepare-business.py" "$repo/biz.yml" "$BASE/biz-hit.md" "$BASE/biz-hit-related"
)
grep -q 'skills/billing/SKILL.md`：可读' "$BASE/biz-hit.md" || fail "已有的业务 skill 没有标成可读"
if grep -q "$phrase" "$BASE/biz-hit.md"; then
  fail "已配置业务 skill 时不应写未加载"
fi

cat > "$repo/biz-miss.yml" <<'EOF'
enabled: true
skills:
  - skills/missing/SKILL.md
EOF
printf '# scope\n' > "$BASE/biz-miss.md"
(
  cd "$repo"
  python3 "$AUTO/prepare-business.py" "$repo/biz-miss.yml" "$BASE/biz-miss.md" "$BASE/biz-miss-related"
)
grep -q '未找到，未能验证' "$BASE/biz-miss.md" || fail "缺失的业务 skill 没有标成未能验证"

cat > "$repo/biz-bad.yml" <<'EOF'
enabled: true
skills:
  - skills/billing/SKILL.md
related_repos:
  - ../outside
EOF
printf '# scope\n' > "$BASE/biz-bad.md"
(
  cd "$repo"
  python3 "$AUTO/prepare-business.py" "$repo/biz-bad.yml" "$BASE/biz-bad.md" "$BASE/biz-bad-related"
)
grep -q '仓库名不合法，未检出' "$BASE/biz-bad.md" || fail "非法相关仓库没有被拒绝"

src="$BASE/sources/acme/billing"
mkdir -p "$src/skills/settle"
git -C "$src" init -b main >/dev/null
git -C "$src" config user.email test@example.com
git -C "$src" config user.name test
printf '# settle\n' > "$src/skills/settle/SKILL.md"
git -C "$src" add skills/settle/SKILL.md
git -C "$src" commit -m settle >/dev/null
cat > "$repo/biz-remote.yml" <<'EOF'
enabled: true
skills:
  - acme/billing:skills/settle/SKILL.md
related_repos:
  - acme/billing
EOF
printf '# scope\n' > "$BASE/biz-remote.md"
(
  cd "$repo"
  AUTO_REVIEW_SOURCE_ROOT="$BASE/sources" AUTO_REVIEW_READ_TOKEN='ghp_should_not_leak' \
    python3 "$AUTO/prepare-business.py" "$repo/biz-remote.yml" "$BASE/biz-remote.md" "$BASE/biz-remote-related"
)
grep -q 'acme/billing:skills/settle/SKILL.md`：可读' "$BASE/biz-remote.md" || fail "本地只读检出的业务 skill 没有标成可读"
if grep -q 'ghp_should_not_leak' "$BASE/biz-remote.md"; then
  fail "检出结果写出了令牌"
fi
if [ -d "$BASE/biz-remote-related/acme__billing/.git" ]; then
  if git -C "$BASE/biz-remote-related/acme__billing" remote get-url origin >/dev/null 2>&1; then
    fail "只读检出仍留着 origin"
  fi
fi

cat > "$repo/biz-scalar.yml" <<'EOF'
skills: skills/billing/SKILL.md
EOF
if (
  cd "$repo"
  python3 "$AUTO/prepare-business.py" "$repo/biz-scalar.yml" "$BASE/biz-scalar.md" "$BASE/biz-scalar-related"
) >/dev/null 2>"$BASE/biz-scalar.err"; then
  fail "skills 写成标量时应失败"
fi
grep -q '请写成列表' "$BASE/biz-scalar.err" || fail "skills 标量没有说明要写成列表"

if command -v actionlint >/dev/null 2>&1; then
  actionlint -shellcheck= -pyflakes= "$AUTO/workflows/auto-review-claude.yml" "$AUTO/workflows/auto-review-codex.yml"
fi

printf 'OK: 定时评审模板通过本地校验\n'
