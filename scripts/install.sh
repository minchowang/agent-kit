#!/usr/bin/env bash
# 把 shared/AGENTS.md 和 skills/ 装进用户目录。
# 默认只在目标不存在时创建链接；已有文件必须显式选择备份或追加。
# 建立链接时只使用不带覆盖选项的 ln。已有目标先失败，再由显式参数备份。
set -euo pipefail
# 读 pstack 副本的脚本时不要在仓库里留下字节码。
export PYTHONDONTWRITEBYTECODE=1

source_path=${BASH_SOURCE[0]}
while [ -L "$source_path" ]; do
  source_dir=$(cd "$(dirname "$source_path")" && pwd)
  source_link=$(readlink "$source_path")
  case $source_link in
    /*) source_path=$source_link ;;
    *) source_path=$source_dir/$source_link ;;
  esac
done
SCRIPT_DIR=$(cd "$(dirname "$source_path")" && pwd)
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd -P)

usage() {
  cat <<'EOF'
用法：scripts/install.sh [选项]

把本仓库的共享规则和 skills 装到用户目录。
默认只检查冲突，不覆盖已有的 AGENTS.md、CLAUDE.md 或同名 skill。

选项：
  --home DIR                 把这个目录当作 HOME。测试时用它，避免写到真实主目录。
                             设置后忽略环境变量 CODEX_HOME。
  --codex-home DIR           Codex 家目录。默认是 $CODEX_HOME，否则是 $HOME/.codex。
  --import-into-existing     已有普通文件 CLAUDE.md 时，先复制备份，再追加导入块。
  --backup-and-link          已有 AGENTS.md 或同名 skill 时，先移走备份，再建立链接。
                             也用于移走符号链接形式的 CLAUDE.md，再新建导入文件。
  --relink                   已有链接指向另一份带本工具标记的规则或 skill 时，改指当前仓库。
  --skip-codex-rules         不管理 Codex 的全局 AGENTS.md。它已经是你自己维护的文件或链接时用，
                             共享规则改由你在那份文件里引用。
  --legacy-codex-skills      额外链接到 $CODEX_HOME/skills。当前 Codex 仍会扫描这里，
                             可能和 $HOME/.agents/skills 里的同名 skill 同时出现。
  --cursor-skills            额外链接到 $HOME/.cursor/skills。Cursor 已经会读
                             $HOME/.agents/skills，所以本机可能把同一个 skill 列多次。
                             Cloud Agent 的技能同步只包含 ~/.cursor/skills。
  --hooks-into DIR           把 templates/hooks 的示例复制到这个已存在的项目目录。
                             默认不复制。已有文件不覆盖，符号链接目录不跟随。
  --update-pstack            仅当用户明确要求时，对照上游并在映射通过后更换本机 pstack 副本。
                             不改仓库里的 pstack.pin。没有差异或校验失败时保留已有副本。
  --dry-run                  只打印计划，不修改文件。
  -h, --help                 显示本说明。
EOF
}

HOME_FLAG=""
CODEX_FLAG=""
DO_IMPORT=0
DO_BACKUP=0
DO_RELINK=0
DO_LEGACY=0
DO_CURSOR=0
SKIP_CODEX_RULES=0
DRY=0
DO_UPDATE_PSTACK=0
HOOKS_INTO=""

while [ $# -gt 0 ]; do
  case $1 in
    --home)
      [ $# -ge 2 ] || die "--home 需要一个目录"
      HOME_FLAG=$2
      shift 2
      ;;
    --codex-home)
      [ $# -ge 2 ] || die "--codex-home 需要一个目录"
      CODEX_FLAG=$2
      shift 2
      ;;
    --import-into-existing)
      DO_IMPORT=1
      shift
      ;;
    --backup-and-link)
      DO_BACKUP=1
      shift
      ;;
    --relink)
      DO_RELINK=1
      shift
      ;;
    --legacy-codex-skills)
      DO_LEGACY=1
      shift
      ;;
    --cursor-skills)
      DO_CURSOR=1
      shift
      ;;
    --skip-codex-rules)
      SKIP_CODEX_RULES=1
      shift
      ;;
    --hooks-into)
      [ $# -ge 2 ] || die "--hooks-into 需要一个已存在的项目目录"
      HOOKS_INTO=$2
      shift 2
      ;;
    --update-pstack)
      DO_UPDATE_PSTACK=1
      shift
      ;;
    --dry-run)
      DRY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "未知参数：$1"
      ;;
  esac
done

if [ -n "$HOME_FLAG" ]; then
  [ -d "$HOME_FLAG" ] || die "--home 不是已存在的目录：$HOME_FLAG"
  HOME=$(abs_logical "$HOME_FLAG")
  export HOME
  if [ -n "$CODEX_FLAG" ]; then
    CODEX_HOME_DIR=$(abs_logical "$CODEX_FLAG")
  else
    CODEX_HOME_DIR=$HOME/.codex
    unset CODEX_HOME || true
  fi
else
  [ -n "${HOME:-}" ] || die "HOME 为空"
  HOME=$(abs_logical "$HOME")
  export HOME
  if [ -n "$CODEX_FLAG" ]; then
    CODEX_HOME_DIR=$(abs_logical "$CODEX_FLAG")
  elif [ -n "${CODEX_HOME:-}" ]; then
    CODEX_HOME_DIR=$(abs_logical "$CODEX_HOME")
  else
    CODEX_HOME_DIR=$HOME/.codex
  fi
fi

if [ "$HOME" = "/" ] || [ "$CODEX_HOME_DIR" = "/" ]; then
  die "拒绝把 HOME 或 Codex 家目录设为 /"
fi
reject_special_path "HOME" "$HOME"
reject_special_path "Codex 家目录" "$CODEX_HOME_DIR"
reject_special_path "仓库" "$REPO_ROOT"

if [ -n "$HOOKS_INTO" ]; then
  [ -d "$HOOKS_INTO" ] || die "--hooks-into 不是已存在的目录：$HOOKS_INTO"
  [ ! -L "$HOOKS_INTO" ] || die "拒绝跟随符号链接：$HOOKS_INTO"
  HOOKS_INTO=$(abs_logical "$HOOKS_INTO")
  [ "$HOOKS_INTO" != "/" ] || die "拒绝把 hook 示例复制到 /"
  reject_special_path "hook 目标" "$HOOKS_INTO"
fi

SHARED=$REPO_ROOT/shared/AGENTS.md
CLAUDE_FILE=$HOME/.claude/CLAUDE.md
CLAUDE_RULES=$HOME/.claude/agent-kit/AGENTS.md
CODEX_AGENTS=$CODEX_HOME_DIR/AGENTS.md
CODEX_SKILLS=$HOME/.agents/skills
CLAUDE_SKILLS=$HOME/.claude/skills
LEGACY_SKILLS=$CODEX_HOME_DIR/skills
CURSOR_SKILLS=$HOME/.cursor/skills
MANIFEST_DIR=$HOME/.agent-kit
MANIFEST=$MANIFEST_DIR/manifest

WORK=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-install.XXXXXX")
cleanup() {
  status=$?
  trap - EXIT
  if [ -n "${WORK:-}" ] && [ -d "$WORK" ] && [ ! -L "$WORK" ]; then
    case $WORK in
      /|/tmp|/var/tmp|/private/tmp) ;;
      *) rm -rf "$WORK" ;;
    esac
  fi
  exit "$status"
}
trap cleanup EXIT

: > "$WORK/conflicts"
: > "$WORK/plan.txt"
: > "$WORK/actions"
: > "$WORK/links"
: > "$WORK/backups"
: > "$WORK/dirs"

add_conflict() {
  printf '%s\n' "$1" >> "$WORK/conflicts"
}

plan_line() {
  printf '%s\n' "$1" >> "$WORK/plan.txt"
}

set_action() {
  printf '%s\t%s\n' "$1" "$2" >> "$WORK/actions"
}

get_action() {
  awk -F '\t' -v key="$1" '$1 == key { value = $2 } END { print value }' "$WORK/actions"
}

record_link() {
  printf '%s\t%s\n' "$1" "$2" >> "$WORK/links"
}

record_backup() {
  printf '%s\t%s\n' "$1" "$2" >> "$WORK/backups"
}

backup_path_for() {
  local path=$1
  local stamp dest n
  stamp=$(date +%Y%m%d%H%M%S).$$
  if [ "$(basename "$(dirname "$path")")" = "skills" ]; then
    ensure_dir "$(dirname "$(dirname "$path")")/agent-kit-backups"
    path="$(dirname "$(dirname "$path")")/agent-kit-backups/$(basename "$path")"
  fi
  dest="${path}.agent-kit-bak.${stamp}"
  n=0
  while [ -e "$dest" ] || [ -L "$dest" ]; do
    n=$((n + 1))
    dest="${path}.agent-kit-bak.${stamp}.${n}"
  done
  printf '%s\n' "$dest"
}

ensure_dir() {
  local dest=$1
  local cur missing
  missing=""
  cur=$dest
  while [ ! -d "$cur" ]; do
    if [ -L "$cur" ] || [ -e "$cur" ]; then
      die "无法创建目录，路径已被占用：$cur"
    fi
    if [ -z "$missing" ]; then
      missing=$cur
    else
      missing=$cur$'\n'$missing
    fi
    cur=$(dirname "$cur")
    if [ "$cur" = "/" ]; then
      die "无法创建目录：$dest"
    fi
  done
  if [ -n "$missing" ]; then
    mkdir -p "$dest"
    printf '%s\n' "$missing" >> "$WORK/dirs"
  fi
}

unsafe_dir() {
  local path=$1
  if [ -L "$path" ]; then
    add_conflict "拒绝跟随符号链接目录：$path"
    return 0
  fi
  if [ -e "$path" ] && [ ! -d "$path" ]; then
    add_conflict "路径已存在但不是目录：$path"
    return 0
  fi
  return 1
}

target_is_ours() {
  local dest=$1
  local kind=$2
  local target
  target=$(abs_from_link "$dest") || return 1
  if [ "$kind" = "rules" ]; then
    [ -f "$target" ] || return 1
    grep -q -F "$MARKER_RULES" "$target"
  else
    [ -f "$target/SKILL.md" ] || return 1
    grep -q -F "$MARKER_SKILL" "$target/SKILL.md"
  fi
}

preflight_link() {
  local key=$1
  local dest=$2
  local expected=$3
  local kind=$4
  if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then
    set_action "$key" create
    plan_line "创建链接：$dest -> $expected"
    return 0
  fi
  if [ -L "$dest" ]; then
    if is_same_link "$dest" "$expected"; then
      set_action "$key" keep
      plan_line "保持不变：$dest"
      return 0
    fi
    if [ "$DO_RELINK" -eq 1 ] && target_is_ours "$dest" "$kind"; then
      set_action "$key" relink
      plan_line "改挂到当前仓库：$dest"
      return 0
    fi
    if [ "$DO_BACKUP" -eq 1 ]; then
      set_action "$key" backup
      plan_line "备份后建立链接：$dest"
      return 0
    fi
    add_conflict "已存在符号链接，且不是当前仓库：$dest -> $(readlink "$dest")"
    return 0
  fi
  if [ "$DO_BACKUP" -eq 1 ]; then
    set_action "$key" backup
    plan_line "备份后建立链接：$dest"
    return 0
  fi
  add_conflict "已存在，不会覆盖：$dest"
}

preflight_skills() {
  local root=$1
  local prefix=$2
  local parent name
  parent=$(dirname "$root")
  if unsafe_dir "$parent"; then
    return 0
  fi
  if unsafe_dir "$root"; then
    return 0
  fi
  for name in $SKILL_NAMES; do
    preflight_link "$prefix-$name" "$root/$name" "$REPO_ROOT/skills/$name" skill
  done
}

preflight_claude_file() {
  local status
  if [ ! -e "$CLAUDE_FILE" ] && [ ! -L "$CLAUDE_FILE" ]; then
    set_action claude-file create
    plan_line "新建 $CLAUDE_FILE，只写入本工具的导入块"
    return 0
  fi
  if [ -L "$CLAUDE_FILE" ]; then
    if [ "$DO_BACKUP" -eq 1 ]; then
      set_action claude-file backup
      plan_line "移走符号链接并备份，再新建 $CLAUDE_FILE"
      return 0
    fi
    add_conflict "CLAUDE.md 是符号链接，不会跟随或改写：$CLAUDE_FILE -> $(readlink "$CLAUDE_FILE")"
    return 0
  fi
  if [ ! -f "$CLAUDE_FILE" ]; then
    add_conflict "CLAUDE.md 不是普通文件：$CLAUDE_FILE"
    return 0
  fi
  status=$(block_status "$CLAUDE_FILE")
  case $status in
    one)
      set_action claude-file keep
      plan_line "保留已有导入块：$CLAUDE_FILE"
      ;;
    none)
      if [ "$DO_IMPORT" -eq 1 ]; then
        set_action claude-file append
        plan_line "备份后向 $CLAUDE_FILE 追加导入块"
      else
        add_conflict "已有 CLAUDE.md，且没有本工具的导入块：$CLAUDE_FILE"
      fi
      ;;
    *)
      add_conflict "CLAUDE.md 里的 agent-kit 标记不完整，不会改写：$CLAUDE_FILE"
      ;;
  esac
}

load_manifest_links() {
  local kind dest expected
  : > "$WORK/manifest-links"
  [ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ] || return 0
  header=$(head -n 1 "$MANIFEST" || true)
  [ "$header" = "$MANIFEST_HEADER" ] || return 0
  while IFS=$'\t' read -r kind dest expected; do
    [ "$kind" = "link" ] || continue
    [ -n "${dest:-}" ] || continue
    printf '%s\t%s\n' "$dest" "${expected:-}" >> "$WORK/manifest-links"
  done < "$MANIFEST"
}

manifest_expected_for() {
  awk -F '\t' -v dest="$1" '$1 == dest { print $2; exit }' "$WORK/manifest-links"
}

managed_retired_link() {
  local dest=$1
  local name=$2
  local target expected got
  [ -L "$dest" ] || return 1
  target=$(abs_from_link "$dest") || return 1
  if [ "$target" != "/" ]; then
    target=${target%/}
  fi
  expected=$(manifest_expected_for "$dest" || true)
  if [ -n "$expected" ] && is_same_link "$dest" "$expected"; then
    case $expected in
      */skills/"$name") return 0 ;;
    esac
  fi
  if is_same_link "$dest" "$REPO_ROOT/skills/$name"; then
    return 0
  fi
  case $target in
    */skills/"$name") ;;
    *) return 1 ;;
  esac
  [ -f "$target/SKILL.md" ] || return 1
  grep -q -F "$MARKER_SKILL" "$target/SKILL.md" || return 1
  got=$(read_frontmatter_name "$target/SKILL.md") || return 1
  [ "$got" = "$name" ]
}

preflight_retired() {
  local root=$1
  local prefix=$2
  local name dest
  [ -d "$root" ] || return 0
  [ ! -L "$root" ] || return 0
  for name in $RETIRED_SKILL_NAMES; do
    dest=$root/$name
    if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then
      continue
    fi
    if managed_retired_link "$dest" "$name"; then
      set_action "retire-$prefix-$name" retire
      plan_line "移除本工具管理的旧链接：$dest"
    else
      warn "保留不是本工具管理的同名内容：$dest"
    fi
  done
}

apply_retired() {
  local key=$1
  local dest=$2
  local name action backup
  action=$(get_action "$key")
  [ "$action" = "retire" ] || return 0
  name=$(basename "$dest")
  if [ -L "$dest" ] && managed_retired_link "$dest" "$name"; then
    rm "$dest"
    info "已移除本工具管理的旧链接：$dest"
    backup=$(awk -F '\t' -v p="$dest" '$1 == p { b = $2 } END { print b }' "$WORK/backups")
    if [ -n "$backup" ] && { [ -e "$backup" ] || [ -L "$backup" ]; }; then
      mv "$backup" "$dest"
      awk -F '\t' -v p="$dest" '$1 != p' "$WORK/backups" > "$WORK/backups.next"
      mv "$WORK/backups.next" "$WORK/backups"
      info "已放回当初移走的同名内容：$dest"
    fi
  else
    die "旧链接在执行前变了，已停止：$dest"
  fi
}

symlink_ancestor() {
  local path=$1
  local cur
  cur=$(dirname "$path")
  while [ "$cur" != "$HOOKS_INTO" ] && [ "$cur" != "/" ] && [ "$cur" != "." ]; do
    if [ -L "$cur" ]; then
      return 0
    fi
    cur=$(dirname "$cur")
  done
  return 1
}

file_ancestor() {
  local cur
  cur=$(dirname "$1")
  while [ "$cur" != "$HOOKS_INTO" ] && [ "$cur" != "/" ] && [ "$cur" != "." ]; do
    if [ -e "$cur" ] && [ ! -d "$cur" ]; then
      return 0
    fi
    cur=$(dirname "$cur")
  done
  return 1
}

plan_hook_file() {
  local src=$1
  local dest=$2
  [ -f "$src" ] || die "缺少示例：$src"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    plan_line "跳过已存在：$dest"
    return 0
  fi
  if symlink_ancestor "$dest"; then
    plan_line "跳过，上级是符号链接：$dest"
    return 0
  fi
  if file_ancestor "$dest"; then
    plan_line "跳过，上级被文件占用：$dest"
    return 0
  fi
  plan_line "复制示例：$dest"
}

pstack_value() {
  local key=$1
  [ -f "$WORK/pstack-status" ] || return 0
  awk -F '\t' -v key="$key" '$1 == key { value = $2 } END { printf "%s", value }' "$WORK/pstack-status"
}

pstack_dir_blocked() {
  local path=$1
  if [ -L "$path" ]; then
    return 0
  fi
  if [ -e "$path" ] && [ ! -d "$path" ]; then
    return 0
  fi
  return 1
}

prepare_pstack() {
  local update_word
  : > "$WORK/pstack-status"
  : > "$WORK/pstack-skills"
  : > "$WORK/pstack-drops"
  : > "$WORK/pstack-conflicts"
  : > "$WORK/pstack-error"
  if [ -L "$HOME/.agent-kit/pstack" ]; then
    add_conflict "拒绝跟随符号链接：$HOME/.agent-kit/pstack"
    return 0
  fi
  if [ -e "$HOME/.agent-kit/pstack" ] && [ ! -d "$HOME/.agent-kit/pstack" ]; then
    add_conflict "路径已存在但不是目录：$HOME/.agent-kit/pstack"
    return 0
  fi
  if [ "$DO_UPDATE_PSTACK" -eq 1 ]; then
    python3 "$SCRIPT_DIR/pstack-pin.py" prepare --home "$HOME" --repo "$REPO_ROOT" --work "$WORK" --update \
      || update_word=fail
  else
    python3 "$SCRIPT_DIR/pstack-pin.py" prepare --home "$HOME" --repo "$REPO_ROOT" --work "$WORK" \
      || update_word=na
  fi
  if [ -n "${update_word:-}" ]; then
    warn "pstack 准备失败，不改动已有副本。"
    printf 'mode\tskip\nupdate\t%s\nreused\t0\nunchanged\t0\n' "$update_word" > "$WORK/pstack-status"
  fi
  if [ "$(pstack_value mode)" = "conflict" ] && [ -s "$WORK/pstack-conflicts" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      add_conflict "$line"
    done < "$WORK/pstack-conflicts"
  fi
}

preflight_pstack_root() {
  local root=$1
  local prefix=$2
  local wrapper name
  wrapper=$(pstack_value wrapper)
  [ -n "$wrapper" ] || return 0
  if pstack_dir_blocked "$(dirname "$root")" || pstack_dir_blocked "$root"; then
    return 0
  fi
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    preflight_link "$prefix-$name" "$root/$name" "$wrapper/$name" skill
  done < "$WORK/pstack-skills"
}

preflight_pstack() {
  local mode wrapper name dest
  mode=$(pstack_value mode)
  wrapper=$(pstack_value wrapper)
  if [ "$mode" = "link" ]; then
    if pstack_dir_blocked "$HOME/.agents"; then
      :
    else
      preflight_pstack_root "$CODEX_SKILLS" pstack-codex
    fi
    if pstack_dir_blocked "$HOME/.claude"; then
      :
    else
      preflight_pstack_root "$CLAUDE_SKILLS" pstack-claude
    fi
    if [ "$DO_LEGACY" -eq 1 ]; then
      preflight_pstack_root "$LEGACY_SKILLS" pstack-legacy
    fi
    if [ "$DO_CURSOR" -eq 1 ]; then
      preflight_pstack_root "$CURSOR_SKILLS" pstack-cursor
    fi
  elif [ "$mode" = "official" ] && [ -n "$wrapper" ]; then
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      for dest in "$CODEX_SKILLS/$name" "$CLAUDE_SKILLS/$name" "$LEGACY_SKILLS/$name" "$CURSOR_SKILLS/$name"; do
        if is_same_link "$dest" "$wrapper/$name"; then
          printf '%s\t%s\n' "$dest" "$wrapper/$name" >> "$WORK/pstack-drops"
          plan_line "去掉重复的 pstack 链接：$dest"
        fi
      done
    done < "$WORK/pstack-skills"
  fi
}

apply_pstack() {
  local mode wrapper name dest expected ready
  ready=0
  if python3 "$SCRIPT_DIR/pstack-pin.py" activate --home "$HOME" --work "$WORK"; then
    ready=1
  else
    warn "pstack 副本没有写入。已有安装保持不变。"
  fi
  mode=$(pstack_value mode)
  wrapper=$(pstack_value wrapper)
  if [ "$ready" -eq 1 ] && [ "$mode" = "link" ] && [ -n "$wrapper" ]; then
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      apply_link "pstack-codex-$name" "$CODEX_SKILLS/$name" "$wrapper/$name"
      apply_link "pstack-claude-$name" "$CLAUDE_SKILLS/$name" "$wrapper/$name"
      if [ "$DO_LEGACY" -eq 1 ]; then
        apply_link "pstack-legacy-$name" "$LEGACY_SKILLS/$name" "$wrapper/$name"
      fi
      if [ "$DO_CURSOR" -eq 1 ]; then
        apply_link "pstack-cursor-$name" "$CURSOR_SKILLS/$name" "$wrapper/$name"
      fi
    done < "$WORK/pstack-skills"
  fi
  if [ "$ready" -eq 1 ] && [ "$mode" = "official" ] && [ -s "$WORK/pstack-drops" ]; then
    while IFS=$'\t' read -r dest expected; do
      [ -n "${dest:-}" ] || continue
      if is_same_link "$dest" "$expected"; then
        rm "$dest"
        info "已去掉重复链接：$dest"
      fi
    done < "$WORK/pstack-drops"
  fi
}

print_pstack_result() {
  local mode reused unchanged update official sha version repo_sha
  mode=$(pstack_value mode)
  reused=$(pstack_value reused)
  unchanged=$(pstack_value unchanged)
  update=$(pstack_value update)
  official=$(pstack_value official_path)
  sha=$(pstack_value sha)
  version=$(pstack_value version)
  repo_sha=$(pstack_value repo_sha)
  if [ "$mode" = "official" ]; then
    info "已有官方 pstack，不再链接第二份。"
    if [ -n "$official" ]; then
      info "官方位置：$official"
    fi
  fi
  if [ "$reused" != "1" ] && [ "$update" != "fail" ] && { [ "$mode" = "link" ] || [ "$mode" = "official" ]; }; then
    info "已获取 pstack 副本。许可 MIT。来源、完整提交和版本写在 $HOME/.agent-kit/pstack 。"
  fi
  if [ "$reused" = "1" ]; then
    info "复用已有 pstack 副本，没有重新下载。"
  fi
  if [ "$unchanged" = "1" ]; then
    info "pstack 已是这次看到的上游，没有更新。"
  fi
  if [ "$update" = "fail" ] && [ "$mode" = "link" ]; then
    info "pstack 没有替换，已有副本保持不变。"
  fi
  if [ "$mode" = "skip" ]; then
    info "未能获取 pstack 副本。已有的 agent-kit 安装保持可用。"
  fi
  if [ -s "$WORK/pstack-error" ]; then
    warn "$(head -n 1 "$WORK/pstack-error")"
  fi
  if [ "$DO_UPDATE_PSTACK" -eq 0 ] && [ -n "$repo_sha" ] && [ -n "$sha" ] && [ "$repo_sha" != "$sha" ]; then
    info "本机 pstack 副本是 $sha 。仓库 pstack.pin 是 $repo_sha 。这次没有改本机钉扎。"
  fi
  if [ "$DO_UPDATE_PSTACK" -eq 1 ]; then
    info "仓库里的 pstack.pin 没有改。"
  else
    info "这次没有检查上游，也没有移动本机 pstack 钉扎。要更新副本再运行 ./scripts/install.sh --update-pstack。"
  fi
}

preflight_hooks() {
  [ -n "$HOOKS_INTO" ] || return 0
  plan_line "hook 示例目录：$HOOKS_INTO"
  plan_hook_file "$REPO_ROOT/templates/hooks/stop-verify.sh" "$HOOKS_INTO/.claude/hooks/stop-verify.sh"
  plan_hook_file "$REPO_ROOT/templates/hooks/stop-verify.sh" "$HOOKS_INTO/.codex/hooks/stop-verify.sh"
  plan_hook_file "$REPO_ROOT/templates/hooks/stop-verify.sh" "$HOOKS_INTO/.cursor/hooks/stop-verify.sh"
  plan_hook_file "$REPO_ROOT/templates/hooks/claude/format-after-edit.sh" "$HOOKS_INTO/.claude/hooks/format-after-edit.sh"
  plan_hook_file "$REPO_ROOT/templates/hooks/claude/format.fragment.json" "$HOOKS_INTO/.claude/hooks/format.fragment.json"
  plan_hook_file "$REPO_ROOT/templates/hooks/claude/settings.example.json" "$HOOKS_INTO/.claude/settings.json"
  plan_hook_file "$REPO_ROOT/templates/hooks/codex/hooks.example.json" "$HOOKS_INTO/.codex/hooks.json"
  plan_hook_file "$REPO_ROOT/templates/hooks/codex/rules/default.rules" "$HOOKS_INTO/.codex/rules/default.rules"
  plan_hook_file "$REPO_ROOT/templates/hooks/cursor/hooks.example.json" "$HOOKS_INTO/.cursor/hooks.json"
  plan_hook_file "$REPO_ROOT/templates/hooks/verify-command.example" "$HOOKS_INTO/.agent-kit/verify-command.example"
}

copy_hook_file() {
  local src=$1
  local dest=$2
  local mode=$3
  local parent
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    return 0
  fi
  if symlink_ancestor "$dest"; then
    warn "跳过，上级是符号链接：$dest"
    return 0
  fi
  if file_ancestor "$dest"; then
    warn "跳过，上级被文件占用：$dest"
    return 0
  fi
  parent=$(dirname "$dest")
  mkdir -p "$parent"
  cp "$src" "$dest"
  if [ "$mode" = "exec" ]; then
    chmod +x "$dest"
  fi
  info "已复制示例：$dest"
}

apply_hooks() {
  [ -n "$HOOKS_INTO" ] || return 0
  copy_hook_file "$REPO_ROOT/templates/hooks/stop-verify.sh" "$HOOKS_INTO/.claude/hooks/stop-verify.sh" exec
  copy_hook_file "$REPO_ROOT/templates/hooks/stop-verify.sh" "$HOOKS_INTO/.codex/hooks/stop-verify.sh" exec
  copy_hook_file "$REPO_ROOT/templates/hooks/stop-verify.sh" "$HOOKS_INTO/.cursor/hooks/stop-verify.sh" exec
  copy_hook_file "$REPO_ROOT/templates/hooks/claude/format-after-edit.sh" "$HOOKS_INTO/.claude/hooks/format-after-edit.sh" exec
  copy_hook_file "$REPO_ROOT/templates/hooks/claude/format.fragment.json" "$HOOKS_INTO/.claude/hooks/format.fragment.json" file
  copy_hook_file "$REPO_ROOT/templates/hooks/claude/settings.example.json" "$HOOKS_INTO/.claude/settings.json" file
  copy_hook_file "$REPO_ROOT/templates/hooks/codex/hooks.example.json" "$HOOKS_INTO/.codex/hooks.json" file
  copy_hook_file "$REPO_ROOT/templates/hooks/codex/rules/default.rules" "$HOOKS_INTO/.codex/rules/default.rules" file
  copy_hook_file "$REPO_ROOT/templates/hooks/cursor/hooks.example.json" "$HOOKS_INTO/.cursor/hooks.json" file
  copy_hook_file "$REPO_ROOT/templates/hooks/verify-command.example" "$HOOKS_INTO/.agent-kit/verify-command.example" file
}

validate_skill() {
  local dir=$1
  local name file got
  name=$(basename "$dir")
  file=$dir/SKILL.md
  [ -f "$file" ] || die "缺少 $file"
  got=$(read_frontmatter_name "$file") || die "无法读取 $file 的 frontmatter name"
  [ "$got" = "$name" ] || die "$file 的 name 是「$got」，目录名是「$name」"
  frontmatter_has_description "$file" || die "$file 缺少 description，或 frontmatter 不是文件开头"
  grep -q -F "$MARKER_SKILL" "$file" || die "$file 缺少 $MARKER_SKILL 标记"
}

validate_repo() {
  local name first
  [ -f "$SHARED" ] || die "缺少共享规则：$SHARED"
  first=$(head -n 1 "$SHARED")
  case $first in
    *"$MARKER_RULES"*) ;;
    *) die "共享规则第一行缺少标记：$SHARED" ;;
  esac
  for name in $SKILL_NAMES; do
    validate_skill "$REPO_ROOT/skills/$name"
  done
}

check_manifest_slot() {
  if [ -L "$MANIFEST_DIR" ]; then
    add_conflict "拒绝跟随符号链接：$MANIFEST_DIR"
  elif [ -e "$MANIFEST_DIR" ] && [ ! -d "$MANIFEST_DIR" ]; then
    add_conflict "路径已存在但不是目录：$MANIFEST_DIR"
  fi
  if [ -L "$MANIFEST" ]; then
    add_conflict "清单是符号链接，不会跟随：$MANIFEST"
  elif [ -e "$MANIFEST" ] && [ ! -f "$MANIFEST" ]; then
    add_conflict "清单不是普通文件：$MANIFEST"
  elif [ -f "$MANIFEST" ]; then
    header=$(head -n 1 "$MANIFEST" || true)
    if [ "$header" != "$MANIFEST_HEADER" ]; then
      add_conflict "已有无法识别的清单，不会覆盖：$MANIFEST"
    fi
  fi
}

load_old_manifest() {
  local kind original backup dir
  PREV_CREATED=0
  [ -f "$MANIFEST" ] || return 0
  while IFS=$'\t' read -r kind original backup; do
    case $kind in
      "$MANIFEST_HEADER"|"")
        ;;
      backup)
        if [ -n "${original:-}" ] && [ -n "${backup:-}" ] && { [ -e "$backup" ] || [ -L "$backup" ]; }; then
          if safe_under "$original" "$HOME" || safe_under "$original" "$CODEX_HOME_DIR"; then
            if safe_under "$backup" "$HOME" || safe_under "$backup" "$CODEX_HOME_DIR"; then
              record_backup "$original" "$backup"
            fi
          fi
        fi
        ;;
      dir)
        if [ -n "${original:-}" ] && [ -d "$original" ] && [ ! -L "$original" ]; then
          if safe_under "$original" "$HOME" || safe_under "$original" "$CODEX_HOME_DIR"; then
            printf '%s\n' "$original" >> "$WORK/dirs"
          fi
        fi
        ;;
      link)
        if [ -n "${original:-}" ] && [ -n "${backup:-}" ]; then
          printf '%s\t%s\n' "$original" "$backup" >> "$WORK/old-links"
        fi
        ;;
      claude-created)
        if [ "${original:-}" = "$CLAUDE_FILE" ]; then
          PREV_CREATED=1
        fi
        ;;
    esac
  done < "$MANIFEST"
}

apply_link() {
  local key=$1
  local dest=$2
  local expected=$3
  local action old backup
  action=$(get_action "$key")
  [ -n "$action" ] || return 0
  case $action in
    keep)
      record_link "$dest" "$expected"
      return 0
      ;;
    create)
      ensure_dir "$(dirname "$dest")"
      ln -s "$expected" "$dest"
      ;;
    relink)
      old=$(readlink "$dest")
      rm "$dest"
      if ! ln -s "$expected" "$dest"; then
        ln -s "$old" "$dest" || true
        die "改挂失败，已尝试恢复旧链接：$dest"
      fi
      ;;
    backup)
      ensure_dir "$(dirname "$dest")"
      backup=$(backup_path_for "$dest")
      mv "$dest" "$backup"
      if ! ln -s "$expected" "$dest"; then
        mv "$backup" "$dest"
        die "建立链接失败，已放回原文件：$dest"
      fi
      record_backup "$dest" "$backup"
      ;;
    *)
      die "未知动作：$key=$action"
      ;;
  esac
  record_link "$dest" "$expected"
}

terminate_line() {
  local file=$1
  local last
  [ -s "$file" ] || return 0
  last=$(tail -c 1 "$file" | wc -l | tr -d '[:space:]')
  if [ "$last" -eq 0 ]; then
    printf '\n' >> "$file"
  fi
}

apply_claude() {
  local action backup
  action=$(get_action claude-file)
  [ -n "$action" ] || return 0
  case $action in
    create)
      ensure_dir "$(dirname "$CLAUDE_FILE")"
      claude_block > "$CLAUDE_FILE"
      CREATED=1
      ;;
    keep)
      ;;
    append)
      backup=$(backup_path_for "$CLAUDE_FILE")
      cp "$CLAUDE_FILE" "$backup"
      terminate_line "$CLAUDE_FILE"
      claude_block >> "$CLAUDE_FILE"
      record_backup "$CLAUDE_FILE" "$backup"
      ;;
    backup)
      backup=$(backup_path_for "$CLAUDE_FILE")
      mv "$CLAUDE_FILE" "$backup"
      if ! claude_block > "$CLAUDE_FILE"; then
        mv "$backup" "$CLAUDE_FILE"
        die "写入 CLAUDE.md 失败，已放回原路径"
      fi
      record_backup "$CLAUDE_FILE" "$backup"
      CREATED=1
      ;;
    *)
      die "未知的 CLAUDE.md 动作：$action"
      ;;
  esac
}

write_manifest() {
  local tmp dir original backup dest expected
  ensure_dir "$MANIFEST_DIR"
  tmp=$(mktemp "$MANIFEST_DIR/manifest.XXXXXX")
  {
    printf '%s\n' "$MANIFEST_HEADER"
    printf 'home\t%s\n' "$HOME"
    printf 'codex-home\t%s\n' "$CODEX_HOME_DIR"
    printf 'repo\t%s\n' "$REPO_ROOT"
    if [ -s "$WORK/dirs" ]; then
      sort -u "$WORK/dirs" | while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        printf 'dir\t%s\n' "$dir"
      done
    fi
    if [ -s "$WORK/links" ]; then
      while IFS=$'\t' read -r dest expected; do
        [ -n "$dest" ] || continue
        printf 'link\t%s\t%s\n' "$dest" "$expected"
      done < "$WORK/links"
    fi
    if [ -s "$WORK/old-links" ]; then
      while IFS=$'\t' read -r dest expected; do
        [ -n "$dest" ] || continue
        if [ -s "$WORK/links" ] && awk -F '\t' -v d="$dest" '$1 == d { found = 1 } END { exit !found }' "$WORK/links"; then
          continue
        fi
        if is_same_link "$dest" "$expected"; then
          printf 'link\t%s\t%s\n' "$dest" "$expected"
        fi
      done < "$WORK/old-links"
    fi
    if [ -s "$WORK/backups" ]; then
      sort -u "$WORK/backups" | while IFS=$'\t' read -r original backup; do
        [ -n "$original" ] || continue
        printf 'backup\t%s\t%s\n' "$original" "$backup"
      done
    fi
    if [ "$CREATED" -eq 1 ]; then
      printf 'claude-created\t%s\n' "$CLAUDE_FILE"
    fi
    if [ -f "$CLAUDE_FILE" ] && [ "$(block_status "$CLAUDE_FILE")" = "one" ]; then
      printf 'claude-block\t%s\n' "$CLAUDE_FILE"
    fi
  } > "$tmp"
  mv "$tmp" "$MANIFEST"
}

validate_repo
check_manifest_slot
load_manifest_links

info "仓库：$REPO_ROOT"
info "HOME：$HOME"
info "Codex 规则：$CODEX_AGENTS"
info "Codex skills：$CODEX_SKILLS"
info "Claude 规则：$CLAUDE_FILE"
info "Claude skills：$CLAUDE_SKILLS"

if [ "$SKIP_CODEX_RULES" -eq 1 ]; then
  plan_line "不管理 Codex 规则：$CODEX_AGENTS"
elif unsafe_dir "$CODEX_HOME_DIR"; then
  :
else
  preflight_link codex-agents "$CODEX_AGENTS" "$SHARED" rules
fi

if unsafe_dir "$HOME/.claude"; then
  :
else
  if unsafe_dir "$HOME/.claude/agent-kit"; then
    :
  else
    preflight_link claude-rules "$CLAUDE_RULES" "$SHARED" rules
  fi
  preflight_skills "$CLAUDE_SKILLS" claude-skill
  preflight_retired "$CLAUDE_SKILLS" claude-skill
  preflight_claude_file
fi

if unsafe_dir "$HOME/.agents"; then
  :
else
  preflight_skills "$CODEX_SKILLS" codex-skill
  preflight_retired "$CODEX_SKILLS" codex-skill
fi

if [ -d "$LEGACY_SKILLS" ] && [ ! -L "$LEGACY_SKILLS" ]; then
  preflight_retired "$LEGACY_SKILLS" legacy-skill
fi
if [ "$DO_LEGACY" -eq 1 ]; then
  if unsafe_dir "$CODEX_HOME_DIR"; then
    :
  else
    preflight_skills "$LEGACY_SKILLS" legacy-skill
  fi
fi

if [ -d "$CURSOR_SKILLS" ] && [ ! -L "$CURSOR_SKILLS" ]; then
  preflight_retired "$CURSOR_SKILLS" cursor-skill
fi
if [ "$DO_CURSOR" -eq 1 ]; then
  if unsafe_dir "$HOME/.cursor"; then
    :
  else
    preflight_skills "$CURSOR_SKILLS" cursor-skill
  fi
fi

preflight_hooks
prepare_pstack
preflight_pstack

if [ -s "$WORK/conflicts" ]; then
  printf '%s\n' "存在冲突，没有修改任何文件：" >&2
  cat "$WORK/conflicts" >&2
  cat <<'EOF' >&2
已有 AGENTS.md 或同名 skill 时，确认要替换后再加 --backup-and-link。
已有普通文件 CLAUDE.md 时，确认要追加导入后再加 --import-into-existing。
链接指向另一份带 agent-kit 标记的内容时，确认要改挂后再加 --relink。
EOF
  exit 2
fi

info "计划："
cat "$WORK/plan.txt"

if [ "$DRY" -eq 1 ]; then
  info "这是预演，没有修改任何文件。"
  exit 0
fi

PREV_CREATED=0
load_old_manifest
CREATED=$PREV_CREATED

apply_link codex-agents "$CODEX_AGENTS" "$SHARED"
apply_link claude-rules "$CLAUDE_RULES" "$SHARED"
for name in $RETIRED_SKILL_NAMES; do
  apply_retired "retire-codex-skill-$name" "$CODEX_SKILLS/$name"
  apply_retired "retire-claude-skill-$name" "$CLAUDE_SKILLS/$name"
  apply_retired "retire-legacy-skill-$name" "$LEGACY_SKILLS/$name"
  apply_retired "retire-cursor-skill-$name" "$CURSOR_SKILLS/$name"
done
for name in $SKILL_NAMES; do
  apply_link "codex-skill-$name" "$CODEX_SKILLS/$name" "$REPO_ROOT/skills/$name"
  apply_link "claude-skill-$name" "$CLAUDE_SKILLS/$name" "$REPO_ROOT/skills/$name"
  if [ "$DO_LEGACY" -eq 1 ]; then
    apply_link "legacy-skill-$name" "$LEGACY_SKILLS/$name" "$REPO_ROOT/skills/$name"
  fi
  if [ "$DO_CURSOR" -eq 1 ]; then
    apply_link "cursor-skill-$name" "$CURSOR_SKILLS/$name" "$REPO_ROOT/skills/$name"
  fi
done
apply_pstack
apply_claude
write_manifest
apply_hooks

info "完成。规则正文跟着仓库走，更新内容时在仓库里执行 git pull。增加或改名 skill 后要重新运行本脚本。"
print_pstack_result
info "定时评审模板在 templates/auto-review/。本脚本不复制 workflow，也不写入密钥。"
if [ "$DO_LEGACY" -eq 1 ]; then
  warn "已额外链接到 $LEGACY_SKILLS。当前 Codex 同时扫描这里和 $CODEX_SKILLS，同名 skill 可能出现两次。"
fi
if [ "$DO_CURSOR" -eq 1 ]; then
  warn "已额外链接到 $CURSOR_SKILLS。Cursor 也会读取 $CODEX_SKILLS 和 $CLAUDE_SKILLS，同名 skill 可能出现多次。"
fi
if [ -n "$HOOKS_INTO" ]; then
  info "hook 示例已按计划复制到 $HOOKS_INTO。未配置验证命令时 Stop hook 会放行。卸载不会删除这些副本。"
fi
if [ -f "$CODEX_HOME_DIR/AGENTS.override.md" ] && [ -s "$CODEX_HOME_DIR/AGENTS.override.md" ]; then
  warn "发现 $CODEX_HOME_DIR/AGENTS.override.md。Codex 会用它替换全局 AGENTS.md，本次安装的全局规则要等你移走或清空该文件后才生效。本工具没有修改它。"
fi
if [ -s "$WORK/backups" ]; then
  info "备份："
  sort -u "$WORK/backups" | while IFS=$'\t' read -r original backup; do
    [ -n "$backup" ] || continue
    info "  $backup"
  done
fi
if [ "$DO_UPDATE_PSTACK" -eq 1 ] && [ "$(pstack_value update)" != "ok" ]; then
  exit 1
fi
