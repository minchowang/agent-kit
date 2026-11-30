# shellcheck shell=bash
# 被 install.sh 和 uninstall.sh source。不要直接执行。
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  printf '%s\n' "请运行 scripts/install.sh 或 scripts/uninstall.sh" >&2
  exit 1
fi

# 这些变量由安装脚本读取。
# shellcheck disable=SC2034
MARKER_RULES='agent-kit:shared-rules'
# shellcheck disable=SC2034
MARKER_SKILL='agent-kit:skill'
MARKER_BEGIN='<!-- agent-kit:begin -->'
MARKER_END='<!-- agent-kit:end -->'
# shellcheck disable=SC2034
MANIFEST_HEADER='agent-kit-manifest-v1'
# shellcheck disable=SC2034
SKILL_NAMES='work work-report work-digest work-research work-watch work-oncall work-data'
# shellcheck disable=SC2034
RETIRED_SKILL_NAMES='plan spec check-spec review-spec recon deliver deliver-recon deliver-design deliver-plan deliver-build deliver-review deliver-verify options cross redteam history handover retro dev dev-explore dev-design dev-plan dev-build dev-review dev-verify dev-options dev-audit dev-retro dev-rca dev-runbook'

die() {
  printf '错误：%s\n' "$1" >&2
  exit 1
}

warn() {
  printf '注意：%s\n' "$1" >&2
}

info() {
  printf '%s\n' "$1"
}

reject_special_path() {
  local label=$1
  local path=$2
  case $path in
    *$'\t'*|*$'\n'*)
      die "$label 含有制表符或换行：$path"
      ;;
  esac
}

abs_logical() {
  local path=$1
  local parent base
  if [ -z "$path" ]; then
    die "路径为空"
  fi
  if [ "$path" != "/" ]; then
    path=${path%/}
  fi
  case $path in
    /*) ;;
    *)
      if [ -d "$path" ]; then
        path=$(cd "$path" && pwd) || die "无法进入：$1"
      else
        parent=$(dirname "$path")
        base=$(basename "$path")
        if [ ! -d "$parent" ]; then
          die "上级目录不存在：$parent"
        fi
        parent=$(cd "$parent" && pwd) || die "无法进入：$parent"
        path=$parent/$base
      fi
      ;;
  esac
  if [ "$path" != "/" ]; then
    path=${path%/}
  fi
  printf '%s\n' "$path"
}

file_id() {
  if stat -c '%d:%i' / >/dev/null 2>&1; then
    stat -L -c '%d:%i' "$1"
  else
    stat -L -f '%d:%i' "$1" 2>/dev/null || stat -f '%d:%i' "$1"
  fi
}

abs_from_link() {
  local link=$1
  local raw dir
  raw=$(readlink "$link") || return 1
  case $raw in
    /*)
      printf '%s\n' "$raw"
      ;;
    *)
      dir=$(cd "$(dirname "$link")" && pwd) || return 1
      printf '%s\n' "$dir/$raw"
      ;;
  esac
}

normalize_lex() {
  local path=$1
  local dir base
  [ -n "$path" ] || return 1
  if [ "$path" != "/" ]; then
    path=${path%/}
  fi
  dir=$(dirname "$path")
  base=$(basename "$path")
  if [ -d "$dir" ]; then
    dir=$(cd "$dir" && pwd) || return 1
  fi
  if [ "$dir" = "/" ]; then
    printf '/%s\n' "$base"
  else
    printf '%s/%s\n' "$dir" "$base"
  fi
}

is_same_link() {
  local dest=$1
  local expected=$2
  local got left right
  [ -L "$dest" ] || return 1
  got=$(abs_from_link "$dest") || return 1
  left=$(normalize_lex "$got") || return 1
  right=$(normalize_lex "$expected") || return 1
  if [ "$left" = "$right" ]; then
    return 0
  fi
  if [ -e "$got" ] && [ -e "$expected" ] && [ "$(file_id "$got")" = "$(file_id "$expected")" ]; then
    return 0
  fi
  return 1
}

hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{ print $1 }'
  else
    shasum -a 256 "$1" | awk '{ print $1 }'
  fi
}

under_managed_home() {
  local path=$1
  safe_under "$path" "$HOME" && return 0
  if [ -n "${CODEX_HOME_DIR:-}" ] && safe_under "$path" "$CODEX_HOME_DIR"; then
    return 0
  fi
  if [ -n "${CLAUDE_DIR:-}" ] && safe_under "$path" "$CLAUDE_DIR"; then
    return 0
  fi
  return 1
}

safe_under() {
  local path=$1
  local prefix=$2
  [ -n "$path" ] || return 1
  [ -n "$prefix" ] || return 1
  case $path in
    *".."*|*$'\n'*|*$'\t'*)
      return 1
      ;;
  esac
  case $path in
    "$prefix"/*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

claude_block() {
  cat <<EOF
$MARKER_BEGIN
<!-- 由 agent-kit 管理。卸载只删除从 begin 到 end 的这块，不改块外内容。 -->
@agent-kit/AGENTS.md
$MARKER_END
EOF
}

block_status() {
  local file=$1
  local begins ends
  begins=$(grep -c -F "$MARKER_BEGIN" "$file" || true)
  ends=$(grep -c -F "$MARKER_END" "$file" || true)
  if [ "$begins" -eq 0 ] && [ "$ends" -eq 0 ]; then
    printf 'none\n'
    return 0
  fi
  if [ "$begins" -eq 1 ] && [ "$ends" -eq 1 ] && awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
    $0 == begin {
      if (seen_begin) exit 2
      seen_begin = NR
      next
    }
    $0 == end {
      if (!seen_begin || seen_end) exit 2
      seen_end = NR
      next
    }
    END {
      if (seen_begin && seen_end && seen_begin < seen_end) exit 0
      exit 2
    }
  ' "$file"; then
    printf 'one\n'
    return 0
  fi
  printf 'broken\n'
}

strip_block_file() {
  local input=$1
  local output=$2
  awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
    $0 == begin { skip = 1; next }
    $0 == end { skip = 0; next }
    skip != 1 { print }
  ' "$input" > "$output"
}

whitespace_only() {
  awk 'BEGIN { empty = 1 } NF { empty = 0 } END { exit empty ? 0 : 1 }' "$1"
}

read_frontmatter_name() {
  awk '
    NR == 1 {
      if ($0 != "---") exit 2
      next
    }
    $0 == "---" {
      exit (found ? 0 : 3)
    }
    $0 ~ /^name:[ \t]*/ {
      sub(/^name:[ \t]*/, "", $0)
      sub(/^"/, "", $0)
      sub(/"$/, "", $0)
      print
      found = 1
    }
  ' "$1"
}

frontmatter_has_description() {
  awk '
    NR == 1 {
      if ($0 != "---") exit 2
      next
    }
    $0 == "---" {
      exit (found ? 0 : 3)
    }
    $0 ~ /^description:/ { found = 1 }
  ' "$1"
}
