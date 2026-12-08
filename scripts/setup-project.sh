#!/usr/bin/env bash
# 统一安装入口：按需将外部社区 skill（externals.json）与内置 diagram/lead skill 安装进大项目或全局。
#
# 用法示例：
#   ./scripts/setup-project.sh --project /path/to/big-project                 # 装进大项目：外部 skill + diagram + lead
#   ./scripts/setup-project.sh --project /path/to/big-project --only diagram  # 只装飞书画图 skill
#   ./scripts/setup-project.sh --project /path/to/big-project --only lead     # 只装总控编排 skill
#   ./scripts/setup-project.sh --project /path/to/big-project --only externals # 只装外部社区 skill
#   ./scripts/setup-project.sh --project /path/to/big-project --offline       # 离线复用本机已有缓存
#   ./scripts/setup-project.sh --global                                       # 装进 ~/.agents/skills（并同步 Claude）
#   ./scripts/setup-project.sh --global --with-egm                            # 额外只打印 EGM 安装命令，不执行
#   ./scripts/setup-project.sh --global --with-local-desktop                  # macOS 上检查桌面工具；其他系统跳过
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
PROJECT=""
PROJECT_PHYS=""
GLOBAL=0
ONLY=""
OFFLINE=0
FORCE=0
SOURCE_FILTER=""
WITH_EGM=0
WITH_DESKTOP=0

usage() {
  cat <<'EOF'
用法：scripts/setup-project.sh (--project <目录> | --global) [选项]

选项：
  --project <dir>     安装到指定大项目的 <dir>/.agents/skills/
  --global            安装到全局 ~/.agents/skills/（若存在 ~/.agents/bin/sync-skills.py 则自动同步）
  --only <mode>       仅安装某一部分：diagram | lead | externals
  --source <id>       仅同步 externals.json 中的指定外部源（如 pstack 或 mattpocock-skills）
  --offline           离线模式：外部 skill 仅复用本机缓存，不访问网络
  --force             若已有指向他处的同名软链，允许改挂
  --with-egm          只打印 EGM 完整插件的安装命令，不执行、不联网
  --with-local-desktop
                      macOS 上检查 ego-browser 与 cua-driver 并追加桌面规则；其他系统跳过并退出 0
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
    --only)
      [ $# -ge 2 ] || { echo "错误：--only 需要 diagram|lead|externals" >&2; exit 2; }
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
    --with-egm)
      WITH_EGM=1
      shift
      ;;
    --with-local-desktop)
      WITH_DESKTOP=1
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
  if [ -L "$TARGET_DIR" ]; then
    echo "错误：拒绝写入软链目标目录：$TARGET_DIR" >&2
    exit 1
  fi
  mkdir -p "$TARGET_DIR"
else
  mkdir -p "$PROJECT"
  PROJECT_PHYS="$(cd "$PROJECT" && pwd -P)"
  if [ -L "$PROJECT_PHYS/.agents" ]; then
    echo "错误：项目 .agents 是软链，拒绝越界写入：$PROJECT_PHYS/.agents" >&2
    exit 1
  fi
  if [ -L "$PROJECT_PHYS/.agents/skills" ]; then
    echo "错误：项目 .agents/skills 是软链，拒绝越界写入：$PROJECT_PHYS/.agents/skills" >&2
    exit 1
  fi
  TARGET_DIR="$PROJECT_PHYS/.agents/skills"
  mkdir -p "$TARGET_DIR"
  TARGET_PHYS="$(cd "$TARGET_DIR" && pwd -P)"
  case "$TARGET_PHYS" in
    "$PROJECT_PHYS"/*) ;;
    *)
      echo "错误：目标目录越出项目边界：$TARGET_PHYS" >&2
      exit 1
      ;;
  esac
fi

preflight_builtin() {
  local name="$1"
  local src="$ROOT/skills/$name"
  local dst="$TARGET_DIR/$name"
  [ -f "$src/SKILL.md" ] || { echo "错误：找不到内置 skill：$src" >&2; exit 1; }
  if [ -L "$dst" ]; then
    local cur
    cur="$(cd -P "$dst" 2>/dev/null && pwd || true)"
    if [ "$cur" = "$src" ]; then
      return 0
    fi
    if [ "$FORCE" -ne 1 ]; then
      echo "错误：目标已存在指向他处的软链：$dst（加 --force 可改挂）" >&2
      exit 1
    fi
  elif [ -e "$dst" ]; then
    echo "错误：目标已存在非软链目录：$dst" >&2
    exit 1
  fi
}

link_builtin() {
  local name="$1"
  local src="$ROOT/skills/$name"
  local dst="$TARGET_DIR/$name"
  if [ -L "$dst" ]; then
    local cur
    cur="$(cd -P "$dst" 2>/dev/null && pwd || true)"
    if [ "$cur" = "$src" ]; then
      echo "  [ok] $name -> $src"
      return 0
    fi
    rm "$dst"
    ln -s "$src" "$dst"
    echo "  [relinked] $name -> $src"
    return 0
  fi
  ln -s "$src" "$dst"
  echo "  [linked] $name -> $src"
}

INSTALL_DIAGRAM=1
INSTALL_LEAD=1
INSTALL_EXTERNALS=1

case "$ONLY" in
  "") ;;
  diagram)
    INSTALL_DIAGRAM=1; INSTALL_LEAD=0; INSTALL_EXTERNALS=0 ;;
  lead)
    INSTALL_DIAGRAM=0; INSTALL_LEAD=1; INSTALL_EXTERNALS=0 ;;
  externals)
    INSTALL_DIAGRAM=0; INSTALL_LEAD=0; INSTALL_EXTERNALS=1 ;;
  *)
    echo "错误：--only 仅支持 diagram | lead | externals" >&2
    exit 2 ;;
esac

echo "目标 skills 目录：$TARGET_DIR"

# 先做内置 skill 全量冲突预检，避免部分写入
[ "$INSTALL_DIAGRAM" -eq 1 ] && preflight_builtin diagram
[ "$INSTALL_LEAD" -eq 1 ] && preflight_builtin lead

if [ "$INSTALL_DIAGRAM" -eq 1 ] || [ "$INSTALL_LEAD" -eq 1 ]; then
  echo "[内置自包含 skill]"
  [ "$INSTALL_DIAGRAM" -eq 1 ] && link_builtin diagram
  [ "$INSTALL_LEAD" -eq 1 ] && link_builtin lead
fi

if [ "$INSTALL_EXTERNALS" -eq 1 ]; then
  echo "[外部原生 skill]"
  EXT_ARGS=(--target "$TARGET_DIR" --link)
  [ -n "$PROJECT_PHYS" ] && EXT_ARGS+=(--project-root "$PROJECT_PHYS")
  [ "$OFFLINE" -eq 1 ] && EXT_ARGS+=(--offline)
  [ "$FORCE" -eq 1 ] && EXT_ARGS+=(--force)
  [ -n "$SOURCE_FILTER" ] && EXT_ARGS+=(--source "$SOURCE_FILTER")
  python3 "$ROOT/scripts/sync-externals.py" "${EXT_ARGS[@]}"
fi

if [ "$GLOBAL" -eq 1 ] && [ -f "$HOME/.agents/bin/sync-skills.py" ]; then
  echo "[同步客户端软链]"
  python3 "$HOME/.agents/bin/sync-skills.py" --apply
fi

print_egm() {
  python3 - "$ROOT/plugins.json" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
egm = next(item for item in data["plugins"] if item["id"] == "egm")
print("EGM 以完整插件安装（skills 要读插件里的 agents/ 和 resources/）。Goldfish 审查默认在 Codex。下面的命令只打印，不执行。")
for cmd in egm["hosts"]["codex"]["commands"]:
    print(cmd)
print(
    "已核对提交 %s（%s，%s）。要对齐这一版，把第一条换成："
    % (egm["verified_commit"], egm["verified_on"], egm["verified_with"])
)
print("codex plugin marketplace add %s --ref %s" % (egm["marketplace"], egm["verified_commit"]))
print("codex plugin add %s" % egm["plugin"])
claude = egm["hosts"]["claude_code"]
print("Claude Code 不作为默认，需要 >= %s。" % claude["min_version"])
for cmd in claude["commands"]:
    print(cmd)
PY
}

if [ "$WITH_EGM" -eq 1 ]; then
  echo "[EGM]"
  print_egm
fi

if [ "$WITH_DESKTOP" -eq 1 ]; then
  echo "[本地桌面]"
  if [ "$GLOBAL" -eq 1 ]; then
    desktop_into="$HOME/.agents/agent-kit.local.md"
  else
    desktop_into="$PROJECT_PHYS/.agents/local-desktop.md"
  fi
  bash "$ROOT/scripts/local-desktop.sh" --into "$desktop_into"
fi
