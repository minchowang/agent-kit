#!/usr/bin/env bash
# 只用临时 HOME 验证安装和卸载。不要把 --home 指到真实主目录。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
REAL_HOME=$HOME
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-test.XXXXXX")
SNAP1=$BASE/real-home-before
STATUS=0

snapshot_real() {
  local out=$1
  local path
  : > "$out"
  for path in "$REAL_HOME/.codex" "$REAL_HOME/.claude" "$REAL_HOME/.agents" "$REAL_HOME/.agent-kit"; do
    if [ -e "$path" ] || [ -L "$path" ]; then
      find "$path" -print | sort | while IFS= read -r line; do
        printf 'PRESENT %s\n' "$line"
      done >> "$out"
    else
      printf 'ABSENT %s\n' "$path" >> "$out"
    fi
  done
}

assert_real_untouched() {
  local now
  now=$(mktemp "$BASE/real-home.XXXXXX")
  snapshot_real "$now"
  if ! cmp -s "$SNAP1" "$now"; then
    diff -u "$SNAP1" "$now" >&2 || true
    fail "真实 HOME 发生变化"
  fi
  rm -f "$now"
}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'OK: %s\n' "$*"
}

fingerprint() {
  local root=$1
  local out=$2
  local path
  : > "$out"
  find "$root" -print | sort | while IFS= read -r path; do
    if [ -L "$path" ]; then
      printf 'L %s -> %s\n' "$path" "$(readlink "$path")"
    elif [ -f "$path" ]; then
      printf 'F %s ' "$path"
      cksum "$path"
    else
      printf 'D %s\n' "$path"
    fi
  done >> "$out"
}

assert_same_file() {
  if ! cmp -s "$1" "$2"; then
    diff -u "$1" "$2" >&2 || true
    fail "文件不一致：$1 与 $2"
  fi
}

assert_symlink() {
  local path=$1
  local expected=$2
  local got
  [ -L "$path" ] || fail "不是符号链接：$path"
  got=$(readlink "$path")
  [ "$got" = "$expected" ] || fail "$path -> $got ，期望 $expected"
}

invoke() {
  local home=$1
  local script=$2
  shift 2
  set +e
  env HOME="$REAL_HOME" CODEX_HOME="$BASE/env-codex-home" "$script" --home "$home" "$@"
  STATUS=$?
  set -e
  if [ -e "$BASE/env-codex-home" ] || [ -L "$BASE/env-codex-home" ]; then
    fail "脚本使用了环境变量 CODEX_HOME"
  fi
  assert_real_untouched
}

expect_ok() {
  invoke "$@"
  [ "$STATUS" -eq 0 ] || fail "期望成功，实际退出码 $STATUS。参数：$*"
}

expect_code() {
  local want=$1
  shift
  invoke "$@"
  [ "$STATUS" -eq "$want" ] || fail "期望退出码 $want，实际 $STATUS。参数：$*"
}

stage_repo() {
  local dest=$1
  mkdir -p "$dest"
  cp -R "$ROOT/scripts" "$ROOT/skills" "$ROOT/shared" "$ROOT/AGENTS.md" "$ROOT/CLAUDE.md" "$ROOT/README.md" "$dest/"
  chmod +x "$dest/scripts/install.sh" "$dest/scripts/uninstall.sh" "$dest/tests/test-install.sh" 2>/dev/null || true
  chmod +x "$dest/scripts/install.sh" "$dest/scripts/uninstall.sh"
}

count_marker() {
  grep -c -F '<!-- agent-kit:begin -->' "$1" || true
}

snapshot_real "$SNAP1"

bash -n "$ROOT/scripts/lib.sh"
bash -n "$ROOT/scripts/install.sh"
bash -n "$ROOT/scripts/uninstall.sh"
ok "bash -n"

if grep -n -E 'ln[[:space:]]+-[A-Za-z]*f' "$ROOT/scripts/"*.sh; then
  fail "脚本使用了会覆盖目标的 ln"
fi
if grep -n 'rm -rf' "$ROOT/scripts/uninstall.sh"; then
  fail "卸载脚本不应使用 rm -rf"
fi
ok "脚本没有强制覆盖的 ln，卸载也不使用 rm -rf"

python3 - "$ROOT" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
errors = []
for path in sorted((root / "skills").glob("*/SKILL.md")):
    text = path.read_text(encoding="utf-8")
    if not text.startswith("---\n"):
        errors.append(f"{path} 的 frontmatter 不是第一行")
        continue
    end = text.find("\n---\n", 4)
    if end < 0:
        errors.append(f"{path} 的 frontmatter 没有结束")
        continue
    frontmatter = text[4:end]
    body = text[end + 5 :]
    name = None
    description = None
    for line in frontmatter.splitlines():
        if line.startswith("name:"):
            name = line.split(":", 1)[1].strip().strip('"')
        elif line.startswith("description:"):
            description = line.split(":", 1)[1].strip()
            if len(description) >= 2 and description[0] == '"' and description[-1] == '"':
                description = description[1:-1]
    if name != path.parent.name:
        errors.append(f"{path.parent.name} 的 name 是 {name}")
    if not description:
        errors.append(f"{path} 缺少 description")
    elif len(description) > 500:
        errors.append(f"{path} description 长度为 {len(description)}")
    if "agent-kit:skill" not in body:
        errors.append(f"{path} 正文缺少标记")
    for heading in ("## 何时使用", "## 何时不用", "## 步骤", "## 可验证输出"):
        if heading not in text:
            errors.append(f"{path} 缺少 {heading}")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("frontmatter ok")
PY
ok "skill frontmatter"

grep -q 'agent-kit:shared-rules' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少标记"
if grep -q 'agent-kit:shared-rules' "$ROOT/AGENTS.md"; then
  fail "根 AGENTS.md 含有用户规则标记，可能被误装成全局规则"
fi
for item in plan cross redteam history handover retro; do
  grep -q "$item" "$ROOT/README.md" || fail "README 没有提到 $item"
done
for item in "第一性原理" "问题定义" "二阶" "三套" "跨领域" "反方" "Git" "接手" "数据缺口" "返工"; do
  grep -q "$item" "$ROOT/README.md" || fail "README 没有覆盖：$item"
done
for url in \
  "https://learn.chatgpt.com/docs/agent-configuration/agents-md" \
  "https://learn.chatgpt.com/docs/build-skills" \
  "https://learn.chatgpt.com/docs/customization/overview" \
  "https://code.claude.com/docs/en/claude-md" \
  "https://code.claude.com/docs/en/skills" \
  "https://code.claude.com/docs/en/claude-directory" \
  "https://x.com/Khazix0918/status/2122268349707219333"
do
  grep -F -q "$url" "$ROOT/README.md" || fail "README 缺少 $url"
done
ok "文档覆盖十条和官方来源"

"$ROOT/scripts/install.sh" --help >/dev/null
"$ROOT/scripts/uninstall.sh" --help >/dev/null
assert_real_untouched
ok "帮助命令不写文件"

repo="$BASE/repo with spaces/agent kit"
home="$BASE/home with spaces"
stage_repo "$repo"
repo_phys=$(cd "$repo" && pwd -P)
install="$repo_phys/scripts/install.sh"
uninstall="$repo_phys/scripts/uninstall.sh"
shared="$repo_phys/shared/AGENTS.md"

fingerprint "$repo_phys" "$BASE/repo-before"

mkdir -p "$home"
expect_code 1 "$home" "$install" --not-a-flag
fingerprint "$home" "$BASE/empty-home"
expect_ok "$home" "$install" --dry-run
fingerprint "$home" "$BASE/after-dry"
assert_same_file "$BASE/empty-home" "$BASE/after-dry"
ok "预演和未知参数都不改文件"

expect_ok "$home" "$install"
assert_symlink "$home/.codex/AGENTS.md" "$shared"
assert_symlink "$home/.claude/agent-kit/AGENTS.md" "$shared"
assert_symlink "$home/.agents/skills/plan" "$repo_phys/skills/plan"
assert_symlink "$home/.claude/skills/retro" "$repo_phys/skills/retro"
[ ! -e "$home/.codex/skills" ] || fail "默认不应写入旧的 Codex skills 目录"
[ "$(count_marker "$home/.claude/CLAUDE.md")" -eq 1 ] || fail "导入块应只有一块"
grep -F -q '@agent-kit/AGENTS.md' "$home/.claude/CLAUDE.md" || fail "缺少相对导入"
[ -f "$home/.agent-kit/manifest" ] || fail "缺少清单"
ok "带空格的路径可以首次安装"

cp "$home/.claude/CLAUDE.md" "$BASE/claude-once"
cp "$home/.agent-kit/manifest" "$BASE/manifest-once"
expect_ok "$home" "$install"
assert_same_file "$home/.claude/CLAUDE.md" "$BASE/claude-once"
assert_same_file "$home/.agent-kit/manifest" "$BASE/manifest-once"
[ "$(count_marker "$home/.claude/CLAUDE.md")" -eq 1 ] || fail "重复安装追加了导入块"
ok "重复安装不改已正确的文件"

printf 'keep-me\n' > "$home/.codex/config.toml"
printf 'keep-settings\n' > "$home/.claude/settings.json"
mkdir -p "$home/.agents/skills/other" "$home/.claude/skills/other"
printf 'other-skill\n' > "$home/.agents/skills/other/SKILL.md"
printf 'other-claude-skill\n' > "$home/.claude/skills/other/SKILL.md"
printf 'USER LATER\n' >> "$home/.claude/CLAUDE.md"
expect_ok "$home" "$uninstall"
[ ! -e "$home/.codex/AGENTS.md" ] || fail "卸载后全局规则链接还应删除"
[ ! -L "$home/.agents/skills/plan" ] || fail "卸载后 skill 链接还应删除"
[ ! -e "$home/.claude/agent-kit" ] || fail "卸载后应删除空的 agent-kit 目录"
[ ! -e "$home/.agent-kit" ] || fail "卸载后应删除清单目录"
cmp -s "$home/.codex/config.toml" <(printf 'keep-me\n') || fail "卸载删掉了 Codex 的其他配置"
cmp -s "$home/.claude/settings.json" <(printf 'keep-settings\n') || fail "卸载删掉了 Claude 的其他配置"
cmp -s "$home/.agents/skills/other/SKILL.md" <(printf 'other-skill\n') || fail "卸载删掉了其他 skill"
grep -F -q 'USER LATER' "$home/.claude/CLAUDE.md" || fail "卸载删掉了导入块之外的文字"
if grep -F -q 'agent-kit:begin' "$home/.claude/CLAUDE.md"; then
  fail "卸载后导入块还应删除"
fi
expect_ok "$home" "$uninstall"
cmp -s "$home/.codex/config.toml" <(printf 'keep-me\n') || fail "第二次卸载改动了其他配置"
ok "卸载只撤销本工具的内容，并可以重复执行"

conflict="$BASE/conflict home"
mkdir -p "$conflict/.codex" "$conflict/.claude" "$conflict/.agents/skills/plan" "$conflict/.claude/skills/plan"
printf 'USER RULES\n' > "$conflict/.codex/AGENTS.md"
printf 'USER CLAUDE\n' > "$conflict/.claude/CLAUDE.md"
printf 'USER SKILL\n' > "$conflict/.agents/skills/plan/SKILL.md"
printf 'USER CLAUDE SKILL\n' > "$conflict/.claude/skills/plan/SKILL.md"
fingerprint "$conflict" "$BASE/conflict-before"
expect_code 2 "$conflict" "$install"
fingerprint "$conflict" "$BASE/conflict-after"
assert_same_file "$BASE/conflict-before" "$BASE/conflict-after"
[ ! -e "$conflict/.agents/skills/cross" ] || fail "有冲突时不应先装上其他 skill"
[ ! -e "$conflict/.agent-kit" ] || fail "有冲突时不应写清单"
ok "已有规则和同名 skill 时整次安装都不修改"

expect_ok "$conflict" "$install" --backup-and-link --import-into-existing
assert_symlink "$conflict/.codex/AGENTS.md" "$shared"
assert_symlink "$conflict/.agents/skills/plan" "$repo_phys/skills/plan"
assert_symlink "$conflict/.claude/skills/plan" "$repo_phys/skills/plan"
[ "$(count_marker "$conflict/.claude/CLAUDE.md")" -eq 1 ] || fail "追加后应只有一个导入块"
grep -F -q 'USER CLAUDE' "$conflict/.claude/CLAUDE.md" || fail "追加时应保留原有 CLAUDE.md"
agents_bak=$(find "$conflict/.codex" -maxdepth 1 -name 'AGENTS.md.agent-kit-bak.*')
claude_bak=$(find "$conflict/.claude" -maxdepth 1 -name 'CLAUDE.md.agent-kit-bak.*')
plan_bak=$(find "$conflict/.agents/skills" -maxdepth 1 -name 'plan.agent-kit-bak.*')
[ -n "$agents_bak" ] && [ -n "$claude_bak" ] && [ -n "$plan_bak" ] || fail "没有留下备份"
cmp -s "$agents_bak" <(printf 'USER RULES\n') || fail "AGENTS.md 备份内容不对"
cmp -s "$claude_bak" <(printf 'USER CLAUDE\n') || fail "CLAUDE.md 备份内容不对"
cmp -s "$plan_bak/SKILL.md" <(printf 'USER SKILL\n') || fail "skill 备份内容不对"
cp "$conflict/.claude/CLAUDE.md" "$BASE/claude-imported"
bak_count=$(find "$conflict" -name '*.agent-kit-bak.*' | wc -l | tr -d '[:space:]')
expect_ok "$conflict" "$install"
assert_same_file "$conflict/.claude/CLAUDE.md" "$BASE/claude-imported"
bak_count_again=$(find "$conflict" -name '*.agent-kit-bak.*' | wc -l | tr -d '[:space:]')
[ "$bak_count" = "$bak_count_again" ] || fail "重复安装又做了一次备份"
ok "显式备份后安装，重复执行不再备份"

expect_ok "$conflict" "$uninstall"
cmp -s "$conflict/.codex/AGENTS.md" <(printf 'USER RULES\n') || fail "卸载没有恢复原来的 AGENTS.md"
[ ! -L "$conflict/.codex/AGENTS.md" ] || fail "恢复后的 AGENTS.md 不应仍是链接"
cmp -s "$conflict/.claude/CLAUDE.md" <(printf 'USER CLAUDE\n') || fail "卸载没有保留原来的 CLAUDE.md 正文"
[ -d "$conflict/.agents/skills/plan" ] && [ ! -L "$conflict/.agents/skills/plan" ] || fail "卸载没有恢复原来的 skill 目录"
cmp -s "$conflict/.agents/skills/plan/SKILL.md" <(printf 'USER SKILL\n') || fail "恢复的 skill 内容不对"
[ -f "$claude_bak" ] || fail "追加导入的备份副本应保留给用户确认"
ok "卸载恢复被移走的原配置，并保留追加前的副本"

relink_home="$BASE/relink home"
old_rules="$BASE/old marked/AGENTS.md"
mkdir -p "$(dirname "$old_rules")" "$relink_home/.codex" "$relink_home/.agents/skills/plan"
cp "$shared" "$old_rules"
ln -s "$old_rules" "$relink_home/.codex/AGENTS.md"
printf 'block-relink\n' > "$relink_home/.agents/skills/plan/SKILL.md"
expect_code 2 "$relink_home" "$install" --relink
[ "$(readlink "$relink_home/.codex/AGENTS.md")" = "$old_rules" ] || fail "--relink 在其他冲突未解时不应先改链接"
[ ! -e "$relink_home/.claude" ] || fail "--relink 遇冲突时不应创建其他文件"
ok "还有其他冲突时，即使带了 --relink 也不会先改已有链接"

rm -rf "$relink_home/.agents/skills/plan"
expect_ok "$relink_home" "$install" --relink
assert_symlink "$relink_home/.codex/AGENTS.md" "$shared"
ok "带标记的旧链接只在 --relink 且没有其他冲突时改挂"

plain_home="$BASE/plain home"
plain_target="$BASE/plain target.md"
mkdir -p "$plain_home/.codex"
printf 'plain\n' > "$plain_target"
ln -s "$plain_target" "$plain_home/.codex/AGENTS.md"
expect_code 2 "$plain_home" "$install" --relink
[ "$(readlink "$plain_home/.codex/AGENTS.md")" = "$plain_target" ] || fail "--relink 改写了没有标记的链接"
cmp -s "$plain_target" <(printf 'plain\n') || fail "没有标记的链接目标被改动"
expect_ok "$plain_home" "$install" --backup-and-link --import-into-existing
assert_symlink "$plain_home/.codex/AGENTS.md" "$shared"
expect_ok "$plain_home" "$uninstall"
[ "$(readlink "$plain_home/.codex/AGENTS.md")" = "$plain_target" ] || fail "卸载没有恢复原来的符号链接"
cmp -s "$plain_target" <(printf 'plain\n') || fail "原链接目标的内容变了"
ok "没有标记的链接要显式备份才会替换，卸载后恢复"

linked_skills="$BASE/linked skills home"
real_skills="$BASE/real skills dir"
mkdir -p "$real_skills" "$linked_skills/.agents"
ln -s "$real_skills" "$linked_skills/.agents/skills"
fingerprint "$linked_skills" "$BASE/linked-before"
fingerprint "$real_skills" "$BASE/real-skills-before"
expect_code 2 "$linked_skills" "$install"
fingerprint "$linked_skills" "$BASE/linked-after"
fingerprint "$real_skills" "$BASE/real-skills-after"
assert_same_file "$BASE/linked-before" "$BASE/linked-after"
assert_same_file "$BASE/real-skills-before" "$BASE/real-skills-after"
ok "skills 父目录是符号链接时不跟随、不写入"

outside="$BASE/outside claude.md"
claude_link_home="$BASE/claude link home"
mkdir -p "$claude_link_home/.claude"
printf 'OUTSIDE\n' > "$outside"
ln -s "$outside" "$claude_link_home/.claude/CLAUDE.md"
expect_code 2 "$claude_link_home" "$install"
expect_code 2 "$claude_link_home" "$install" --import-into-existing
cmp -s "$outside" <(printf 'OUTSIDE\n') || fail "导入参数跟着符号链接改写了外部文件"
expect_ok "$claude_link_home" "$install" --backup-and-link
cmp -s "$outside" <(printf 'OUTSIDE\n') || fail "备份参数改写了符号链接的目标"
[ -f "$claude_link_home/.claude/CLAUDE.md" ] && [ ! -L "$claude_link_home/.claude/CLAUDE.md" ] || fail "备份后应新建普通文件"
expect_ok "$claude_link_home" "$uninstall"
[ "$(readlink "$claude_link_home/.claude/CLAUDE.md")" = "$outside" ] || fail "卸载没有恢复 CLAUDE.md 符号链接"
cmp -s "$outside" <(printf 'OUTSIDE\n') || fail "外部 CLAUDE.md 内容变了"
ok "符号链接形式的 CLAUDE.md 不会被追加写穿"

override_home="$BASE/override home"
mkdir -p "$override_home/.codex"
printf 'override\n' > "$override_home/.codex/AGENTS.override.md"
set +e
env HOME="$REAL_HOME" CODEX_HOME="$BASE/env-codex-home" "$install" --home "$override_home" >"$BASE/override-out.txt" 2>"$BASE/override-err.txt"
STATUS=$?
set -e
[ "$STATUS" -eq 0 ] || fail "存在 override 时安装应成功并给出注意，实际 $STATUS"
grep -F -q 'AGENTS.override.md' "$BASE/override-err.txt" || fail "没有警告 AGENTS.override.md 会挡住全局规则"
cmp -s "$override_home/.codex/AGENTS.override.md" <(printf 'override\n') || fail "安装改动了 AGENTS.override.md"
assert_symlink "$override_home/.codex/AGENTS.md" "$shared"
assert_real_untouched
[ ! -e "$BASE/env-codex-home" ] || fail "override 测试写进了环境 CODEX_HOME"
ok "AGENTS.override.md 只警告，不修改"

legacy_home="$BASE/legacy home"
mkdir -p "$legacy_home/.codex/skills/.system"
printf 'system-skill\n' > "$legacy_home/.codex/skills/.system/keep"
expect_ok "$legacy_home" "$install" --legacy-codex-skills
assert_symlink "$legacy_home/.codex/skills/plan" "$repo_phys/skills/plan"
assert_symlink "$legacy_home/.agents/skills/plan" "$repo_phys/skills/plan"
cmp -s "$legacy_home/.codex/skills/.system/keep" <(printf 'system-skill\n') || fail "旧目录安装影响了 .system"
expect_ok "$legacy_home" "$uninstall"
[ ! -e "$legacy_home/.codex/skills/plan" ] || fail "卸载应删除旧路径上的 skill 链接"
cmp -s "$legacy_home/.codex/skills/.system/keep" <(printf 'system-skill\n') || fail "卸载影响了 .system"
ok "旧 Codex skills 路径只有显式参数才写，并且不碰 .system"

fingerprint "$repo_phys" "$BASE/repo-after"
assert_same_file "$BASE/repo-before" "$BASE/repo-after"
ok "安装和卸载都没有改仓库里的规则和 skill"

assert_real_untouched
ok "全部临时 HOME 测试完成，真实主目录未变化"

rm -rf "$BASE"
