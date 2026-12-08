#!/usr/bin/env bash
# 只使用临时目录。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CHECK=$ROOT/skills/lead/scripts/contract-check.py
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-contract.XXXXXX")
trap 'rm -rf "$BASE"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'OK: %s\n' "$*"
}

run_check() {
  set +e
  python3 "$CHECK" "$1" >"$BASE/out" 2>"$BASE/err"
  CHECK_STATUS=$?
  set -e
}

python3 "$CHECK" "$ROOT/skills/lead/references/contract.md" >/dev/null || fail "仓库里的契约模板应是草稿并通过检查"
ok "契约模板是草稿"

set +e
python3 "$CHECK" >/dev/null 2>"$BASE/usage.err"
usage_status=$?
set -e
[ "$usage_status" -eq 2 ] || fail "缺少参数应退出 2，实际 $usage_status"

run_check "$BASE/missing.md"
[ "$CHECK_STATUS" -eq 1 ] || fail "缺少文件应退出 1，实际 $CHECK_STATUS"

cat > "$BASE/draft.md" <<'EOF'
状态：草稿
## 待定问题
- [ ] 还开着
EOF
run_check "$BASE/draft.md"
[ "$CHECK_STATUS" -eq 0 ] || fail "草稿可以保留未关闭问题，实际 $CHECK_STATUS"

cat > "$BASE/final-open.md" <<'EOF'
状态：定稿
## 联合验收
- [ ] 这项不在待定问题里
## 待定问题
- [x] 已关闭
- [ ] 还开着
EOF
run_check "$BASE/final-open.md"
[ "$CHECK_STATUS" -eq 1 ] || fail "定稿且待定问题未关闭应退出 1，实际 $CHECK_STATUS"
grep -q '还开着' "$BASE/err" || fail "应指出未关闭的待定问题"
ok "定稿不能带着未关闭的待定问题"

cat > "$BASE/final-ok.md" <<'EOF'
状态：定稿
## 联合验收
- [ ] 验收还没做，但不算待定问题
## 待定问题
- [x] 已关闭
EOF
run_check "$BASE/final-ok.md"
[ "$CHECK_STATUS" -eq 0 ] || fail "待定问题都关闭后定稿应通过，实际 $CHECK_STATUS"

cat > "$BASE/final-empty.md" <<'EOF'
状态：定稿
## 待定问题
无。
EOF
run_check "$BASE/final-empty.md"
[ "$CHECK_STATUS" -eq 0 ] || fail "待定问题一节没有未关闭条目时应通过，实际 $CHECK_STATUS"

cat > "$BASE/final-missing-section.md" <<'EOF'
状态：定稿
## 接口
没有待定问题一节。
EOF
run_check "$BASE/final-missing-section.md"
[ "$CHECK_STATUS" -eq 1 ] || fail "定稿但没有待定问题一节应退出 1，实际 $CHECK_STATUS"

printf '状态：定稿\n## 待定问题\n无。\n' > "$BASE/real.md"
ln -s "$BASE/real.md" "$BASE/link.md"
run_check "$BASE/link.md"
[ "$CHECK_STATUS" -eq 1 ] || fail "符号链接契约应拒绝，实际 $CHECK_STATUS"
ok "contract-check 检查完成"
