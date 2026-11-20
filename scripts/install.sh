#!/usr/bin/env bash
# 把 shared/AGENTS.md 和 skills/ 装进用户目录。
# 默认只在目标不存在时创建链接；已有文件必须显式选择备份或追加。
# 建立链接时只使用不带覆盖选项的 ln。已有目标先失败，再由显式参数备份。
set -euo pipefail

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
  --legacy-codex-skills      额外链接到 $CODEX_HOME/skills。当前 Codex 仍会扫描这里，
                             可能和 $HOME/.agents/skills 里的同名 skill 同时出现。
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
DRY=0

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

SHARED=$REPO_ROOT/shared/AGENTS.md
CLAUDE_FILE=$HOME/.claude/CLAUDE.md
CLAUDE_RULES=$HOME/.claude/agent-kit/AGENTS.md
CODEX_AGENTS=$CODEX_HOME_DIR/AGENTS.md
CODEX_SKILLS=$HOME/.agents/skills
CLAUDE_SKILLS=$HOME/.claude/skills
LEGACY_SKILLS=$CODEX_HOME_DIR/skills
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

info "仓库：$REPO_ROOT"
info "HOME：$HOME"
info "Codex 规则：$CODEX_AGENTS"
info "Codex skills：$CODEX_SKILLS"
info "Claude 规则：$CLAUDE_FILE"
info "Claude skills：$CLAUDE_SKILLS"

if unsafe_dir "$CODEX_HOME_DIR"; then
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
  preflight_claude_file
fi

if unsafe_dir "$HOME/.agents"; then
  :
else
  preflight_skills "$CODEX_SKILLS" codex-skill
fi

if [ "$DO_LEGACY" -eq 1 ]; then
  if unsafe_dir "$CODEX_HOME_DIR"; then
    :
  else
    preflight_skills "$LEGACY_SKILLS" legacy-skill
  fi
fi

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
for name in $SKILL_NAMES; do
  apply_link "codex-skill-$name" "$CODEX_SKILLS/$name" "$REPO_ROOT/skills/$name"
  apply_link "claude-skill-$name" "$CLAUDE_SKILLS/$name" "$REPO_ROOT/skills/$name"
  if [ "$DO_LEGACY" -eq 1 ]; then
    apply_link "legacy-skill-$name" "$LEGACY_SKILLS/$name" "$REPO_ROOT/skills/$name"
  fi
done
apply_claude
write_manifest

info "完成。规则正文跟着仓库走，更新内容时在仓库里执行 git pull。"
if [ "$DO_LEGACY" -eq 1 ]; then
  warn "已额外链接到 $LEGACY_SKILLS。当前 Codex 同时扫描这里和 $CODEX_SKILLS，同名 skill 可能出现两次。"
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
