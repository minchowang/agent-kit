#!/usr/bin/env bash
# 只在 macOS 上检查本机是否已有 ego-browser 和 cua-driver，并打印下一步。
# 不安装、不联网，不执行 npx、curl 或官方安装脚本。
# 非 Darwin 打印跳过并退出 0，不写文件。
# 下一步命令对过 2026-12-08 的上游说明：citrolabs/ego-lite README，
# trycua/cua 的 cua-driver quickstart 与 connect-your-agent。
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BLOCK=$ROOT/templates/local-desktop.block.md
INTO=""
BEGIN='<!-- agent-kit:local-desktop:begin -->'
END='<!-- agent-kit:local-desktop:end -->'

usage() {
  cat <<'EOF'
用法：scripts/local-desktop.sh [--into 文件]

在 macOS 上检查 ego-browser 和 cua-driver 是否在 PATH 里，并打印下一步。
这些命令只打印，不执行。--into 把桌面规则标记块追加到指定文件；标记已在则不重复追加。
非 macOS 打印跳过并退出 0，不写文件。
EOF
}

while [ $# -gt 0 ]; do
  case $1 in
    --into)
      [ $# -ge 2 ] || { printf '%s\n' "错误：--into 需要文件路径" >&2; exit 2; }
      INTO=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf '%s\n' "错误：未知参数：$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

os=$(uname -s 2>/dev/null || printf 'unknown')
if [ "$os" != "Darwin" ]; then
  printf '%s\n' "非 macOS（$os），跳过本地桌面模块。"
  exit 0
fi

printf '%s\n' "本地桌面模块只检查、只打印，不安装。"

if command -v ego-browser >/dev/null 2>&1; then
  printf '%s\n' "ego-browser：已找到 $(command -v ego-browser)"
else
  printf '%s\n' "ego-browser：未找到。下一步请你自己做，本脚本不会执行："
  printf '%s\n' "  安装 Ego Lite 应用：https://lite.ego.app/"
  printf '%s\n' "  或只添加 skill：npx skills add citrolabs/ego-lite"
fi

if command -v cua-driver >/dev/null 2>&1; then
  printf '%s\n' "cua-driver：已找到 $(command -v cua-driver)"
else
  printf '%s\n' "cua-driver：未找到。下一步请你自己做，本脚本不会执行："
  printf '%s\n' '  官方安装脚本：/bin/bash -c "$(curl -fsSL https://cua.ai/driver/install.sh)"'
  printf '%s\n' "  cua-driver permissions grant"
  printf '%s\n' "  cua-driver connect --client codex"
  printf '%s\n' "  cua-driver doctor"
fi

if [ -z "$INTO" ]; then
  exit 0
fi

parent=$(dirname "$INTO")
if [ -L "$parent" ] || [ -L "$INTO" ]; then
  printf '%s\n' "拒绝跟随符号链接：$INTO" >&2
  exit 1
fi
if [ -e "$parent" ] && [ ! -d "$parent" ]; then
  printf '%s\n' "上级路径不是目录：$parent" >&2
  exit 1
fi
mkdir -p "$parent"
if [ -L "$parent" ]; then
  printf '%s\n' "拒绝跟随符号链接：$parent" >&2
  exit 1
fi
if [ -e "$INTO" ] && [ ! -f "$INTO" ]; then
  printf '%s\n' "不是普通文件：$INTO" >&2
  exit 1
fi

if [ -f "$INTO" ] && grep -q -F "$BEGIN" "$INTO"; then
  begins=$(grep -c -F "$BEGIN" "$INTO" || true)
  ends=$(grep -c -F "$END" "$INTO" || true)
  if [ "$begins" -ne 1 ] || [ "$ends" -ne 1 ]; then
    printf '%s\n' "桌面规则标记不完整，没有改写：$INTO" >&2
    exit 1
  fi
  printf '%s\n' "桌面规则标记块已在：$INTO"
  exit 0
fi

[ -f "$BLOCK" ] || { printf '%s\n' "缺少规则块：$BLOCK" >&2; exit 1; }

if [ -f "$INTO" ] && [ -s "$INTO" ]; then
  last=$(tail -c 1 "$INTO" | wc -l | tr -d '[:space:]')
  if [ "$last" -eq 0 ]; then
    printf '\n' >> "$INTO"
  fi
  printf '\n' >> "$INTO"
fi
cat "$BLOCK" >> "$INTO"
printf '%s\n' "已追加桌面规则：$INTO"
