#!/usr/bin/env bash
# 统一安装入口：按需将外部 Coding skill（externals.json）与画图/工作 skill 安装进大项目或全局。
#
# 用法示例：
#   ./scripts/setup-project.sh --project /path/to/big-project                 # 装外部 skill + diagram 画图 skill
#   ./scripts/setup-project.sh --project /path/to/big-project --with-work     # 额外装上 work
#   ./scripts/setup-project.sh --project /path/to/big-project --only diagram  # 只装画图 skill
#   ./scripts/setup-project.sh --project /path/to/big-project --offline       # 离线复用本机已有缓存
#   ./scripts/setup-project.sh --global                                       # 装进 ~/.agents/skills（并同步 Claude）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT=""
GLOBAL=0
WITH_WORK=0
ONLY=""
OFFLINE=0
FORCE=0
SOURCE_FILTER=""

usage() {
  cat <<'EOF'
用法：scripts/setup-project.sh (--project <目录> | --global) [选项]

选项：
  --project <dir>     安装到指定大项目的 <dir>/.agents/skills/
  --global            安装到全局 ~/.agents/skills/（若存在 ~/.agents/bin/sync-skills.py 则自动同步）
  --with-work         除 diagram 外同时安装内置 work skill（--global 默认包含 work）
  --only <mode>       仅安装某一部分：diagram | work | externals
  --source <id>       仅同步 externals.json 中的指定外部源（如 pstack 或 mattpocock-skills）
  --offline           离线模式：外部 skill 仅复用本机缓存，不访问网络
  --force             若已有指向他处的同名软链，允许改挂
  -h, --help          显示帮助
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --project)
      [ $# -ge 2 ] || { echo "错误：--project 需要目录参数" >&2; exit 2; }
      PROJECT="$2"
      shift 2
      ;;
    --global)
      GLOBAL=1
      shift
      ;;
    --with-work)
      WITH_WORK=1
      shift
      ;;
    --only)
      [ $# -ge 2 ] || { echo "错误：--only 需要 diagram|work|externals" >&2; exit 2; }
      ONLY="$2"
      shift 2
      ;;
    --source)
      [ $# -ge 2 ] || { echo "错误：--source 需要外部源 id" >&2; exit 2; }
      SOURCE_FILTER="$2"
      shift 2
      ;;
    --offline)
      OFFLINE=1
      shift
      ;;
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "错误：未知参数：$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -n "$PROJECT" ] && [ "$GLOBAL" -eq 1 ]; then
  echo "错误：--project 和 --global 不能同时指定" >&2
  exit 2
fi
if [ -z "$PROJECT" ] && [ "$GLOBAL" -eq 0 ]; then
  echo "错误：请指定 --project <目录> 或 --global" >&2
  usage >&2
  exit 2
fi

if [ "$GLOBAL" -eq 1 ]; then
  TARGET_DIR="$HOME/.agents/skills"
  WITH_WORK=1
else
  mkdir -p "$PROJECT"
  TARGET_DIR="$(cd "$PROJECT" && pwd)/.agents/skills"
fi
mkdir -p "$TARGET_DIR"

link_builtin() {
  local name="$1"
  local src="$ROOT/skills/$name"
  local dst="$TARGET_DIR/$name"
  [ -f "$src/SKILL.md" ] || { echo "错误：找不到内置 skill：$src" >&2; exit 1; }
  if [ -L "$dst" ]; then
    local cur
    cur="$(cd -P "$dst" 2>/dev/null && pwd || true)"
    if [ "$cur" = "$src" ]; then
      echo "  [ok] $name -> $src"
      return 0
    fi
    if [ "$FORCE" -eq 1 ]; then
      rm "$dst"
    else
      echo "错误：目标已存在指向他处的软链：$dst（加 --force 可改挂）" >&2
      exit 1
    fi
  elif [ -e "$dst" ]; then
    echo "错误：目标已存在非软链目录：$dst" >&2
    exit 1
  fi
  ln -s "$src" "$dst"
  echo "  [linked] $name -> $src"
}

INSTALL_DIAGRAM=1
INSTALL_EXTERNALS=1
INSTALL_WORK="$WITH_WORK"

case "$ONLY" in
  "") ;;
  diagram)
    INSTALL_DIAGRAM=1; INSTALL_EXTERNALS=0; INSTALL_WORK=0 ;;
  work)
    INSTALL_DIAGRAM=0; INSTALL_EXTERNALS=0; INSTALL_WORK=1 ;;
  externals)
    INSTALL_DIAGRAM=0; INSTALL_EXTERNALS=1; INSTALL_WORK=0 ;;
  *)
    echo "错误：--only 仅支持 diagram | work | externals" >&2
    exit 2 ;;
esac

echo "目标 skills 目录：$TARGET_DIR"

if [ "$INSTALL_DIAGRAM" -eq 1 ] || [ "$INSTALL_WORK" -eq 1 ]; then
  echo "[内置 skill]"
  [ "$INSTALL_DIAGRAM" -eq 1 ] && link_builtin diagram
  [ "$INSTALL_WORK" -eq 1 ] && link_builtin work
fi

if [ "$INSTALL_EXTERNALS" -eq 1 ]; then
  echo "[外部原生 skill]"
  EXT_ARGS=(--target "$TARGET_DIR" --link)
  [ "$OFFLINE" -eq 1 ] && EXT_ARGS+=(--offline)
  [ "$FORCE" -eq 1 ] && EXT_ARGS+=(--force)
  [ -n "$SOURCE_FILTER" ] && EXT_ARGS+=(--source "$SOURCE_FILTER")
  python3 "$ROOT/scripts/sync-externals.py" "${EXT_ARGS[@]}"
fi

if [ "$GLOBAL" -eq 1 ] && [ -f "$HOME/.agents/bin/sync-skills.py" ]; then
  echo "[同步客户端软链]"
  python3 "$HOME/.agents/bin/sync-skills.py" --apply
fi
