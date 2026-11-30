#!/usr/bin/env bash
# 按固定提交取出一个目录。只接受官方仓库，或测试里显式打开的本地镜像。
# 不执行远程脚本。取出后只复制指定路径。
set -euo pipefail

DEST=""
REPO_URL=""
COMMIT=""
SPARSE_PATH=""
MARKER="SKILL.md"
MANUAL=0
ALLOW_UNLISTED=0

die() {
  printf '错误：%s\n' "$1" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case $1 in
    --dest)
      [ $# -ge 2 ] || die "--dest 需要路径"
      DEST=$2
      shift 2
      ;;
    --repo)
      [ $# -ge 2 ] || die "--repo 需要地址"
      REPO_URL=$2
      shift 2
      ;;
    --commit)
      [ $# -ge 2 ] || die "--commit 需要提交"
      COMMIT=$2
      shift 2
      ;;
    --path)
      [ $# -ge 2 ] || die "--path 需要路径"
      SPARSE_PATH=$2
      shift 2
      ;;
    --marker)
      [ $# -ge 2 ] || die "--marker 需要文件名"
      MARKER=$2
      shift 2
      ;;
    --manual-only)
      MANUAL=1
      shift
      ;;
    --allow-unlisted)
      ALLOW_UNLISTED=1
      shift
      ;;
    -h|--help)
      printf '%s\n' "用法：fetch-pinned.sh --dest DIR --repo URL --commit SHA --path PATH [--marker FILE] [--manual-only]"
      exit 0
      ;;
    *)
      die "未知参数：$1"
      ;;
  esac
done

[ -n "$DEST" ] || die "需要 --dest"
[ -n "$REPO_URL" ] || die "需要 --repo"
[ -n "$COMMIT" ] || die "需要 --commit"
[ -n "$SPARSE_PATH" ] || die "需要 --path"

case $COMMIT in
  [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
  *) die "提交必须是 40 位小写十六进制" ;;
esac

case $SPARSE_PATH in
  .) ;;
  /*|*..*|*' '*|*'	'*|.*) die "路径不合法：$SPARSE_PATH" ;;
esac

case $MARKER in
  */*|*'..'*|*' '*|*'	'*) die "marker 不合法" ;;
esac

case $DEST in
  /*) ;;
  *) die "--dest 必须是绝对路径" ;;
esac
case $DEST in
  *..*) die "--dest 含有 .." ;;
esac

allowed_repo() {
  case $1 in
    https://github.com/anthropics/skills|https://github.com/anthropics/skills.git) return 0 ;;
    https://github.com/Janson79jc/unrig|https://github.com/Janson79jc/unrig.git) return 0 ;;
    https://github.com/obra/superpowers|https://github.com/obra/superpowers.git) return 0 ;;
    *) return 1 ;;
  esac
}

if ! allowed_repo "$REPO_URL"; then
  if [ "$ALLOW_UNLISTED" -eq 1 ] && [ "${AGENT_KIT_TEST_MIRROR:-}" = "1" ]; then
    case $REPO_URL in
      /*) [ -d "$REPO_URL" ] || die "本地镜像不是目录：$REPO_URL" ;;
      *) die "测试镜像只接受本机绝对路径" ;;
    esac
  else
    die "拒绝未列出的来源：$REPO_URL"
  fi
fi

case $DEST in
  */.agent-kit/*) ;;
  /tmp/*|/private/tmp/*|/var/tmp/*)
    [ "${AGENT_KIT_TEST_MIRROR:-}" = "1" ] || die "临时目录只在测试镜像里可用：$DEST"
    ;;
  *) die "目标必须在 .agent-kit 目录下：$DEST" ;;
esac

if [ -f "$DEST/STAMP" ] && [ "$(cat "$DEST/STAMP")" = "$COMMIT" ] && [ -f "$DEST/$MARKER" ]; then
  if [ "$MANUAL" -eq 0 ] || { [ -f "$DEST/agents/openai.yaml" ] && grep -q 'allow_implicit_invocation: false' "$DEST/agents/openai.yaml"; }; then
    printf '已是提交 %s：%s\n' "$COMMIT" "$DEST"
    exit 0
  fi
fi

parent=$(dirname "$DEST")
[ -d "$parent" ] || mkdir -p "$parent"

work=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-fetch.XXXXXX")
cleanup() {
  status=$?
  trap - EXIT
  if [ -n "${work:-}" ] && [ -d "$work" ] && [ ! -L "$work" ]; then
    case $work in
      /|/tmp|/var/tmp|/private/tmp) ;;
      *) rm -rf "$work" ;;
    esac
  fi
  exit "$status"
}
trap cleanup EXIT

git init -q "$work/src"
git -C "$work/src" remote add origin "$REPO_URL"
git -C "$work/src" -c protocol.file.allow=always fetch --depth 1 origin "$COMMIT"
git -C "$work/src" checkout --detach --quiet FETCH_HEAD
got=$(git -C "$work/src" rev-parse HEAD)
[ "$got" = "$COMMIT" ] || die "提交不符：得到 $got ，期望 $COMMIT"
if [ "$SPARSE_PATH" = "." ]; then
  [ -f "$work/src/$MARKER" ] || die "提交里没有 $MARKER"
else
  [ -d "$work/src/$SPARSE_PATH" ] || die "提交里没有目录 $SPARSE_PATH"
fi

stage=$work/out
mkdir -p "$stage"
if [ "$SPARSE_PATH" = "." ]; then
  tar -C "$work/src" --exclude .git -cf - . | tar -C "$stage" -xf -
else
  cp -a "$work/src/$SPARSE_PATH/." "$stage/"
fi
[ -f "$stage/$MARKER" ] || die "复制后缺少 $MARKER"

if [ "$MANUAL" -eq 1 ]; then
  python3 - "$stage/SKILL.md" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
if not text.startswith("---\n"):
    sys.exit("SKILL.md 缺少 frontmatter")
end = text.find("\n---\n", 4)
if end < 0:
    sys.exit("frontmatter 没有结束")
front = text[4:end]
if "disable-model-invocation:" not in front:
    front = front.rstrip() + "\ndisable-model-invocation: true"
    text = "---\n" + front + "\n" + text[end:]
    path.write_text(text, encoding="utf-8")
agents = path.parent / "agents"
agents.mkdir(exist_ok=True)
policy = agents / "openai.yaml"
policy.write_text("policy:\n  allow_implicit_invocation: false\n", encoding="utf-8")
PY
fi

rm -rf "$DEST"
mkdir -p "$DEST"
cp -a "$stage/." "$DEST/"
printf '%s\n' "$COMMIT" > "$DEST/STAMP"
printf '已取到 %s：%s\n' "$COMMIT" "$DEST"
