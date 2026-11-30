#!/usr/bin/env bash
# 只删除 install.sh 记录过的链接、导入块和空目录，并在原路径已空出时把移走的备份放回去。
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
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

usage() {
  cat <<'EOF'
用法：scripts/uninstall.sh [选项]

读取 $HOME/.agent-kit/manifest，只撤销本工具管理的内容。
没有清单时什么都不删。

选项：
  --home DIR       把这个目录当作 HOME。必须和安装时一致。
  -h, --help       显示本说明。
EOF
}

HOME_FLAG=""
while [ $# -gt 0 ]; do
  case $1 in
    --home)
      [ $# -ge 2 ] || die "--home 需要一个目录"
      HOME_FLAG=$2
      shift 2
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
else
  [ -n "${HOME:-}" ] || die "HOME 为空"
  HOME=$(abs_logical "$HOME")
  export HOME
fi

if [ "$HOME" = "/" ]; then
  die "拒绝 HOME=/"
fi
reject_special_path "HOME" "$HOME"

MANIFEST=$HOME/.agent-kit/manifest
if [ ! -e "$MANIFEST" ] && [ ! -L "$MANIFEST" ]; then
  info "未找到 $MANIFEST。没有安装记录，不会删除其他文件。"
  exit 0
fi
if [ -L "$MANIFEST" ] || [ ! -f "$MANIFEST" ]; then
  die "清单不是本工具写下的普通文件，拒绝卸载：$MANIFEST"
fi

header=$(head -n 1 "$MANIFEST" || true)
if [ "$header" != "$MANIFEST_HEADER" ]; then
  die "清单无法识别，拒绝卸载：$MANIFEST"
fi

manifest_home=""
CODEX_HOME_DIR=""
while IFS=$'\t' read -r kind value _; do
  case $kind in
    home) manifest_home=$value ;;
    codex-home) CODEX_HOME_DIR=$value ;;
  esac
done < "$MANIFEST"

if [ "$manifest_home" != "$HOME" ]; then
  die "清单中的 HOME 是 ${manifest_home:-<空>}，与当前 $HOME 不一致。拒绝卸载。"
fi
if [ -z "$CODEX_HOME_DIR" ]; then
  die "清单里没有 Codex 家目录，拒绝卸载。"
fi

CLAUDE_DIR=""
allowed() {
  under_managed_home "$1"
}

WORK=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-uninstall.XXXXXX")
cleanup() {
  status=$?
  trap - EXIT
  if [ -n "${WORK:-}" ] && [ -d "$WORK" ] && [ ! -L "$WORK" ]; then
    case $WORK in
      /|/tmp|/var/tmp|/private/tmp) ;;
      *)
        find "$WORK" -mindepth 1 -depth -delete
        rmdir "$WORK"
        ;;
    esac
  fi
  exit "$status"
}
trap cleanup EXIT

: > "$WORK/links"
: > "$WORK/backups"
: > "$WORK/dirs"
: > "$WORK/claude-created"
: > "$WORK/claude-block"
: > "$WORK/owned"

while IFS=$'\t' read -r kind first second; do
  case $kind in
    claude-config)
      # 供 lib.sh 的 under_managed_home 判断路径是否在 Claude 配置目录里。
      # shellcheck disable=SC2034
      CLAUDE_DIR=$first
      ;;
    owned-file)
      printf '%s\t%s\n' "$first" "$second" >> "$WORK/owned"
      ;;
    link)
      printf '%s\t%s\n' "$first" "$second" >> "$WORK/links"
      ;;
    backup)
      printf '%s\t%s\n' "$first" "$second" >> "$WORK/backups"
      ;;
    dir)
      printf '%s\n' "$first" >> "$WORK/dirs"
      ;;
    claude-created)
      printf '%s\n' "$first" >> "$WORK/claude-created"
      ;;
    claude-block)
      printf '%s\n' "$first" >> "$WORK/claude-block"
      ;;
  esac
done < "$MANIFEST"

info "只处理清单 $MANIFEST 里的记录。"

while IFS=$'\t' read -r dest expected; do
  [ -n "${dest:-}" ] || continue
  # 链接目标在仓库里，不要求落在 HOME 内。只删除 HOME 或 Codex 家目录里的符号链接本身。
  if ! allowed "$dest"; then
    warn "跳过清单中不受信任的链接：$dest"
    continue
  fi
  case ${expected:-} in
    *".."*|*$'\n'*|*$'\t'*)
      warn "跳过目标路径不正常的链接：$dest"
      continue
      ;;
  esac
  if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then
    info "已不存在：$dest"
    continue
  fi
  if is_same_link "$dest" "$expected"; then
    rm "$dest"
    info "已删除链接：$dest"
  else
    warn "保留不是本工具这条记录的路径：$dest"
  fi
done < "$WORK/links"

while IFS= read -r file; do
  [ -n "${file:-}" ] || continue
  if ! allowed "$file"; then
    warn "跳过不受信任的 CLAUDE.md：$file"
    continue
  fi
  if [ ! -e "$file" ] && [ ! -L "$file" ]; then
    info "CLAUDE.md 已不存在：$file"
    continue
  fi
  if [ -L "$file" ] || [ ! -f "$file" ]; then
    warn "CLAUDE.md 不是普通文件，保留：$file"
    continue
  fi
  block=$(block_status "$file")
  if [ "$block" != "one" ]; then
    warn "CLAUDE.md 没有完整的 agent-kit 标记块，不改动：$file"
    continue
  fi
  strip_block_file "$file" "$WORK/claude-stripped"
  created=0
  if [ -s "$WORK/claude-created" ] && grep -F -x -q "$file" "$WORK/claude-created"; then
    created=1
  fi
  if [ "$created" -eq 1 ] && whitespace_only "$WORK/claude-stripped"; then
    rm "$file"
    info "已删除本工具创建的 $file"
  else
    cat "$WORK/claude-stripped" > "$file"
    info "已从 $file 删除 agent-kit 导入块"
  fi
done < "$WORK/claude-block"

while IFS=$'\t' read -r original backup; do
  [ -n "${original:-}" ] || continue
  if ! allowed "$original" || ! allowed "${backup:-}"; then
    warn "跳过不受信任的备份：$original"
    continue
  fi
  if [ -e "$original" ] || [ -L "$original" ]; then
    warn "原路径仍在，备份保留：$backup"
    continue
  fi
  if [ -e "$backup" ] || [ -L "$backup" ]; then
    mv "$backup" "$original"
    info "已恢复：$original"
  else
    warn "备份缺失，无法恢复：$original"
  fi
done < "$WORK/backups"

while IFS=$'\t' read -r owned_path owned_hash; do
  [ -n "${owned_path:-}" ] || continue
  if ! allowed "$owned_path"; then
    warn "跳过不受信任的文件：$owned_path"
    continue
  fi
  if [ ! -e "$owned_path" ]; then
    info "已不存在：$owned_path"
    continue
  fi
  if [ -L "$owned_path" ] || [ ! -f "$owned_path" ]; then
    warn "保留不是普通文件的路径：$owned_path"
    continue
  fi
  if [ "$(hash_file "$owned_path")" = "$owned_hash" ]; then
    rm "$owned_path"
    info "已删除本工具写入且未改过的文件：$owned_path"
  else
    warn "保留已改过的文件：$owned_path"
  fi
done < "$WORK/owned"

if [ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ]; then
  rm "$MANIFEST"
  info "已删除清单：$MANIFEST"
fi

if [ -s "$WORK/dirs" ]; then
  awk '{ print length($0) "\t" $0 }' "$WORK/dirs" | sort -nr | while IFS=$'\t' read -r _ dir; do
    [ -n "${dir:-}" ] || continue
    if ! allowed "$dir"; then
      warn "跳过不受信任的目录：$dir"
      continue
    fi
    if [ -L "$dir" ] || [ ! -d "$dir" ]; then
      continue
    fi
    if rmdir "$dir" 2>/dev/null; then
      info "已删除空目录：$dir"
    fi
  done
fi

info "卸载完成。未记录的配置都还留在原地。"
