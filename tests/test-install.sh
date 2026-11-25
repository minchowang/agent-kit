#!/usr/bin/env bash
# 只用临时 HOME 验证安装和卸载。不要把 --home 指到真实主目录。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-test.XXXXXX")
trap 'rm -rf "$BASE"' EXIT
REAL_HOME="$BASE/decoy home"
mkdir -p "$REAL_HOME"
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
    fail "脚本写到了环境变量 HOME 指向的目录"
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
  cp -R "$ROOT/scripts" "$ROOT/skills" "$ROOT/shared" "$ROOT/templates" "$ROOT/AGENTS.md" "$ROOT/CLAUDE.md" "$ROOT/README.md" "$ROOT/pstack.pin" "$dest/"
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
    if not (path.parent / "agents" / "openai.yaml").is_file():
        errors.append(f"{path.parent.name} 缺少 agents/openai.yaml")
import re
docs = sorted((root / "skills").glob("*/SKILL.md")) + sorted((root / "skills").glob("*/references/*.md")) + sorted((root / "templates").glob("*.md")) + [root / "shared" / "AGENTS.md"]
for path in docs:
    text = path.read_text(encoding="utf-8")
    for ref in sorted(set(re.findall(r"`((?:templates|scripts)/[\w./-]+\.\w+)`", text))):
        if not (root / ref).exists():
            errors.append(f"{path.relative_to(root)} 引用了不存在的 {ref}")
    skill_dir = path.parent if path.name == "SKILL.md" else path.parent.parent
    for ref in sorted(set(re.findall(r"`(references/[\w./-]+\.md)`", text))):
        if not (skill_dir / ref).exists():
            errors.append(f"{path.relative_to(root)} 引用了不存在的 {ref}")
    if path.parent.name == "templates":
        continue
    for ref in re.findall(r"\]\((?!https?://|#)([^)\s]+)\)", text):
        if not (path.parent / ref.split("#")[0]).exists():
            errors.append(f"{path.relative_to(root)} 的链接指向不存在的 {ref}")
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
# shellcheck source=../scripts/lib.sh
. "$ROOT/scripts/lib.sh"
[ "$(printf '%s\n' $SKILL_NAMES | sort | tr '\n' ' ')" = "$(ls "$ROOT/skills" | sort | tr '\n' ' ')" ] || fail "SKILL_NAMES 与 skills/ 目录不一致"
for item in $SKILL_NAMES; do
  grep -q "$item" "$ROOT/README.md" || fail "README 没有提到 $item"
  case " $RETIRED_SKILL_NAMES " in *" $item "*) fail "$item 同时在退役名单里" ;; esac
done
[ ! -d "$ROOT/skills/plan" ] || fail "不应再保留会盖住 /plan 的 skill"
grep -q 'dev-verify' "$ROOT/shared/AGENTS.md" || fail "共享规则没有改用 dev-verify"
grep -q '1500' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少 diff 体量闸门"
grep -q '一个交付负责人' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少交付负责人"
grep -q '接口约定' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少接口约定"
if grep -R -n '一次只改一个仓库' "$ROOT/shared" "$ROOT/README.md" "$ROOT/templates" "$ROOT/skills"; then
  fail "仍要求一次只改一个仓库"
fi
if grep -R -n '确认前不改' "$ROOT/README.md" "$ROOT/templates" "$ROOT/skills" "$ROOT/shared"; then
  fail "仍要求确认前不能改"
fi
if grep -q 'IMPORTANT' "$ROOT/shared/AGENTS.md"; then
  fail "共享规则不应使用 IMPORTANT"
fi
grep -q '瘦身' "$ROOT/skills/dev-retro/SKILL.md" || fail "dev-retro 缺少规则瘦身"
for dir in "$ROOT"/skills/dev-*/ "$ROOT"/skills/work-*/; do
  name=$(basename "$dir")
  grep -q '^disable-model-invocation: true$' "$dir/SKILL.md" || fail "$name 应只能手动调用"
  grep -q 'allow_implicit_invocation: false' "$dir/agents/openai.yaml" || fail "$name 应关闭 Codex 隐式调用"
done
for hub in dev work; do
  if grep -q 'disable-model-invocation' "$ROOT/skills/$hub/SKILL.md"; then
    fail "$hub 应保留自动触发"
  fi
  grep -q 'allow_implicit_invocation: true' "$ROOT/skills/$hub/agents/openai.yaml" || fail "$hub 应允许 Codex 隐式调用"
done
for item in work-report work-digest work-research work-watch work-oncall work-data; do
  grep -q "$item" "$ROOT/skills/work/SKILL.md" || fail "work 没有列出 $item"
done
grep -q 'REVIEW.md' "$ROOT/skills/dev-review/SKILL.md" || fail "dev-review 没有引用 REVIEW.md"
grep -q 'verification-before-completion' "$ROOT/skills/dev-verify/SKILL.md" || fail "dev-verify 没有注明来源"
grep -q 'test-driven-development' "$ROOT/skills/dev-build/SKILL.md" || fail "dev-build 没有注明来源"
grep -q '未修改文件' "$ROOT/skills/dev-explore/SKILL.md" || fail "dev-explore 没有写明不改文件"
for item in dev-explore dev-design dev-plan dev-build dev-review dev-verify; do
  grep -q "$item" "$ROOT/skills/dev/SKILL.md" || fail "dev 没有列出 $item"
done
grep -q 'agent-kit.local.md' "$ROOT/skills/dev/SKILL.md" || fail "dev 没有写本机约定文件"
for item in SURVEY.md DESIGN.md PLAN.md cross-repo-contract.md workspace-AGENTS.md REVIEW.md self-verify.md index.md delivery.md data-checks.sql data-diff.sql REPORT.md DIGEST.md RESEARCH.md DIAGRAMS.md; do
  [ -f "$ROOT/templates/$item" ] || fail "缺少模板 $item"
done
grep -q '业务层' "$ROOT/skills/dev/SKILL.md" || fail "dev 没有业务层"
python3 "$ROOT/scripts/doc-check.py" --no-external "$ROOT/tests/fixtures/doc-check/clean.md" >/dev/null || fail "doc-check 不应拦住干净文档"
if python3 "$ROOT/scripts/doc-check.py" --no-external "$ROOT/tests/fixtures/doc-check/dirty.md" > "$BASE/doc-check.out" 2>&1; then
  fail "doc-check 应拦住带痕迹的文档"
fi
for item in 占位符 空表格行 编号标签 修改痕迹 元话语 中文夹半角标点 空标题 标题编号 标题破折号 状态行 不是X而是Y 首先其次最后 加粗过多 加粗冒号排比 空章节 段落过长; do
  grep -q "\[$item\]" "$BASE/doc-check.out" || fail "doc-check 没有发现：$item"
done
grep -q '文档写法' "$ROOT/skills/dev/SKILL.md" || fail "dev 缺少文档写法"
grep -q '读者测试' "$ROOT/skills/dev-design/SKILL.md" || fail "dev-design 缺少读者测试"
ok "doc-check 区分干净文档和带痕迹的文档"
python3 "$ROOT/scripts/doc-check.py" --no-external "$ROOT/tests/fixtures/doc-check/design-ok" >/dev/null 2>&1 || fail "doc-check 不应拦住结构完整的技术方案"
if python3 "$ROOT/scripts/doc-check.py" --no-external "$ROOT/tests/fixtures/doc-check/design-bad" > "$BASE/doc-check-design.out" 2>&1; then
  fail "doc-check 应拦住结构和清单不一致的技术方案"
fi
for item in 模板外章节 缺少章节 章节顺序 缺概述 进展 用例缺示例 验收不完整 图与清单不一致 图片不存在 图样式; do
  grep -q "\[$item\]" "$BASE/doc-check-design.out" || fail "doc-check 没有发现：$item"
done
grep -q '改动之后全文同步' "$ROOT/templates/WRITING.md" || fail "写作规范缺少全文同步"
last_dir="$BASE/doc-check last"
mkdir -p "$last_dir/.last"
cp "$ROOT/tests/fixtures/doc-check/design-ok/DESIGN.md" "$last_dir/.last/DESIGN.md"
python3 "$ROOT/scripts/doc-check.py" --no-external "$last_dir" "$BASE/no such dir" >/dev/null 2>&1 || fail "doc-check 应跳过 .last 和不存在的路径"
python3 "$ROOT/scripts/doc-check.py" --help >/dev/null || fail "doc-check --help 应正常退出"
for item in mermaid.json style.css skeleton.svg; do
  [ -f "$ROOT/templates/diagrams/$item" ] || fail "缺少统一图样式 $item"
done
python3 "$ROOT/scripts/doc-check.py" --no-external "$ROOT/templates/diagrams/skeleton.svg" >/dev/null || fail "骨架图应通过样式检查"
python3 "$ROOT/scripts/render-diagram.py" --help >/dev/null || fail "render-diagram --help 应正常退出"
render_dir="$BASE/render dir"
mkdir -p "$render_dir"
printf '<!-- from <svg> tool -->\n<svg xmlns="http://www.w3.org/2000/svg" aria-label="a > b" width="40" height="20"/>\n' > "$render_dir/plain.svg"
python3 "$ROOT/scripts/render-diagram.py" "$render_dir/plain.svg" >/dev/null 2>&1 || true
python3 "$ROOT/scripts/render-diagram.py" "$render_dir/plain.svg" >/dev/null 2>&1 || true
python3 "$ROOT/scripts/doc-check.py" --no-external "$render_dir/plain.svg" >/dev/null || fail "render-diagram 应把统一样式写进 SVG"
[ "$(grep -c 'agent-kit:style-begin' "$render_dir/plain.svg")" -eq 1 ] || fail "重复运行 render-diagram 不应重复写入样式"
python3 -c 'import sys, xml.dom.minidom; xml.dom.minidom.parse(sys.argv[1])' "$render_dir/plain.svg" || fail "render-diagram 改坏了 SVG"
if python3 "$ROOT/scripts/render-diagram.py" "$render_dir/missing.svg" >/dev/null 2>&1; then
  fail "render-diagram 对不存在的文件应返回非零"
fi
ok "统一图样式"
ok "doc-check 检查技术方案的结构、图与接口清单一致性和图片"

cc_repo="$BASE/change check repo"
mkdir -p "$cc_repo"
cc_git() { git -C "$cc_repo" -c user.email=t@example.com -c user.name=t "$@"; }
cc_git init -q -b main
printf '{"dependencies": {"axios": "^0.27.2", "lodash": "^4.17.0"}}\n' > "$cc_repo/package.json"
printf 'syntax = "proto3";\nmessage Order {\n  int64 id = 1;\n  string name = 2;\n}\n' > "$cc_repo/api.proto"
printf 'CREATE TABLE dw.orders (\n  order_id BIGINT,\n  note STRING\n) PARTITIONED BY (dt STRING);\n' > "$cc_repo/t.sql"
printf 'client:\n  timeout_ms: 5000\n' > "$cc_repo/conf.yaml"
printf 'def f(a,b):\n    return a+b\n' > "$cc_repo/fmt.py"
cc_git add -A
cc_git commit -qm base
printf '{"dependencies": {"axios": "^1.7.0", "lodash": "^4.18.0"}}\n' > "$cc_repo/package.json"
printf 'syntax = "proto3";\nmessage Order {\n  int64 id = 1;\n}\n' > "$cc_repo/api.proto"
printf 'CREATE TABLE dw.orders (\n  order_id BIGINT\n) PARTITIONED BY (dt STRING, hr STRING);\n' > "$cc_repo/t.sql"
printf 'client:\n  timeout_ms: 10000\n' > "$cc_repo/conf.yaml"
printf 'def f(a, b):\n    return a + b\n' > "$cc_repo/fmt.py"
if python3 "$ROOT/scripts/change-check.py" --repo "$cc_repo" --base main > "$BASE/change-check.out" 2>&1; then
  fail "change-check 应拦住没写说明的不兼容变更"
fi
for item in "axios ^0.27.2 → ^1.7.0" "删除字段 Order.name" "删除列 note" "分区 (dt string) → (dt string, hr string)" "timeout_ms: 5000 → timeout_ms: 10000" "- fmt.py"; do
  grep -qF -- "$item" "$BASE/change-check.out" || fail "change-check 没有发现：$item"
done
if grep -q lodash "$BASE/change-check.out"; then
  fail "change-check 不应把小版本升级当成不兼容"
fi
printf '不兼容变更：axios 升到 1.x\n' > "$BASE/pr.md"
python3 "$ROOT/scripts/change-check.py" --repo "$cc_repo" --base main --note "$BASE/pr.md" >/dev/null 2>&1 || fail "写了不兼容变更说明后 change-check 应通过"
ok "change-check 找出依赖大版本、接口和表结构的不兼容变更，以及参数和格式变化"
grep -q '仓库层' "$ROOT/skills/dev/SKILL.md" || fail "dev 没有仓库层"
grep -q '跨仓库收口' "$ROOT/skills/dev/SKILL.md" || fail "dev 没有跨仓库收口"
grep -q '示例' "$ROOT/README.md" || fail "README 缺少标为示例的用法"
grep -q 'SUPERPOWERS_DISABLE_TELEMETRY' "$ROOT/extras.md" || fail "extras 没有写遥测开关"
grep -q 'uv tool install specify-cli' "$ROOT/extras.md" || fail "extras 没有写已核实的 spec-kit 命令"
grep -q 'example-skills@anthropic-agent-skills' "$ROOT/extras.md" || fail "extras 没有写已核实的 webapp-testing 安装方式"
grep -q '没有会执行这些安装命令的脚本' "$ROOT/extras.md" || fail "extras 应写明不会自动安装"
[ -f "$ROOT/skills/dev/references/pstack.md" ] || fail "缺少 pstack 对照"
grep -q 'principle-never-block-on-the-human' "$ROOT/shared/AGENTS.md" || fail "共享规则没有写明覆盖 pstack"
grep -q '未加载 pstack' "$ROOT/skills/dev/references/pstack.md" || fail "对照没有写降级"
grep -q '41e400932eca14f289e7db717a70455256b6d388' "$ROOT/extras.md" || fail "extras 没有钉 pstack 提交"
grep -q '0.15.48' "$ROOT/extras.md" || fail "extras 没有钉 pstack 版本"
grep -q '/add-plugin pstack' "$ROOT/extras.md" || fail "extras 没有写 Cursor 的 pstack 安装方式"
grep -q 'pstack@cursor-plugins' "$ROOT/extras.md" || fail "extras 没有写 Claude Code 的 pstack 安装方式"
grep -q '/reframe' "$ROOT/README.md" || fail "README 没有写 /reframe"
grep -q '/sharpen' "$ROOT/README.md" || fail "README 没有写 /sharpen"
grep -q 'references/pstack.md' "$ROOT/skills/dev/SKILL.md" || fail "dev 没有指向 pstack 对照"
for item in dev-explore dev-design dev-plan dev-build dev-review dev-verify dev-options dev-audit dev-retro dev-rca dev-runbook; do
  grep -q 'pstack.md' "$ROOT/skills/$item/SKILL.md" || fail "$item 没有指向 pstack 对照"
done
grep -F -q 'Bash(gh pr merge *)' "$ROOT/templates/hooks/claude/settings.example.json" || fail "Claude 示例没有拒绝合并"
grep -q 'gh", "pr", "merge"' "$ROOT/templates/hooks/codex/rules/default.rules" || fail "Codex 示例没有拒绝合并"
grep -q '没有重新下载' "$ROOT/scripts/install.sh" || fail "安装脚本没有说明重复安装不下载 pstack"
grep -q -- '--update-pstack' "$ROOT/scripts/install.sh" || fail "安装脚本没有手动更新 pstack 的入口"
grep -q 'INSTALL.md' "$ROOT/README.md" || fail "README 没有指向安装说明"
grep -q '/plugin marketplace add minchowang/agent-kit' "$ROOT/README.md" || fail "README 没有写 Claude 的市场命令"
grep -q 'From GitHub Repository' "$ROOT/README.md" || fail "README 没有写 Cursor 的 GitHub 导入"
grep -q 'skill-installer' "$ROOT/INSTALL.md" || fail "安装说明没有写 Codex 的单 skill 安装器"
grep -q '不要加 `--backup-and-link`' "$ROOT/INSTALL.md" || fail "安装说明没有禁止默认覆盖"
grep -q '没有重新下载' "$ROOT/INSTALL.md" || fail "安装说明没有写重复安装不下载"
grep -q -- '--update-pstack' "$ROOT/INSTALL.md" || fail "安装说明没有分开写 pstack 更新"
grep -q '本脚本不复制 workflow' "$ROOT/INSTALL.md" || fail "安装说明没有保留不复制 workflow"
python3 - "$ROOT" <<'PY' || fail "官方清单不完整"
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
claude = json.loads((root / ".claude-plugin/marketplace.json").read_text())
cursor = json.loads((root / ".cursor-plugin/marketplace.json").read_text())
codex = json.loads((root / ".agents/plugins/marketplace.json").read_text())
plugin = json.loads((root / "plugin.json").read_text())
assert claude["name"] == "agent-kit" and claude["plugins"][0]["source"] == "./"
assert claude["plugins"][0]["name"] == "agent-kit"
assert json.loads((root / ".claude-plugin/plugin.json").read_text())["name"] == "agent-kit"
assert cursor["plugins"][0]["source"] == "." and cursor["plugins"][0]["name"] == "agent-kit"
assert json.loads((root / ".cursor-plugin/plugin.json").read_text())["name"] == "agent-kit"
assert codex["plugins"][0]["source"]["path"] == "./"
assert plugin["name"] == "agent-kit"
print("官方清单可读")
PY
python3 -B "$ROOT/scripts/pstack-check.py" --offline || fail "pstack 钉扎检查未通过"
neg="$BASE/pstack-drift"
mkdir -p "$neg/skills/dev/references"
cp "$ROOT/extras.md" "$ROOT/README.md" "$ROOT/pstack.pin" "$neg/"
cp "$ROOT/skills/dev/references/pstack.md" "$neg/skills/dev/references/pstack.md"
sed -i 's/0.15.48/0.0.0/' "$neg/extras.md"
if python3 "$ROOT/scripts/pstack-check.py" --offline --root "$neg" > "$BASE/pstack-drift.out"; then
  fail "钉扎不一致时检查应失败"
fi
grep -q 'extras.md' "$BASE/pstack-drift.out" || fail "钉扎检查没有指出不一致的文件"
if grep -R -n -E 'uv tool install|plugin install|git clone' "$ROOT/scripts"; then
  fail "安装脚本不应自动拉取第三方内容"
fi
if grep -R -n -E '/Users/|/home/ubuntu' "$ROOT/templates" "$ROOT/skills" "$ROOT/shared"; then
  fail "模板含有某台机器的路径"
fi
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

build_pstack_fixture() {
  local src="$BASE/pstack src"
  local plugin="$src/plugins-fixture/pstack"
  local name
  mkdir -p "$plugin/skills"
  printf 'MIT License\n\nCopyright (c) 2026 Lauren Tan\n' > "$plugin/LICENSE"
  printf '%s\n' '{"name":"pstack","version":"0.15.48"}' > "$plugin/plugin.json"
  while IFS= read -r name; do
    mkdir -p "$plugin/skills/$name"
    printf '%s\n' "---" "name: $name" "description: fixture" "disable-model-invocation: true" "---" "# $name" "fixture body" > "$plugin/skills/$name/SKILL.md"
  done < <(python3 "$ROOT/scripts/pstack-pin.py" names --kind all)
  tar -C "$src" -czf "$BASE/pstack-fixture.tar.gz" plugins-fixture
  export AGENT_KIT_PSTACK_TARBALL="$BASE/pstack-fixture.tar.gz"
}
build_pstack_fixture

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
assert_symlink "$home/.agents/skills/dev-options" "$repo_phys/skills/dev-options"
assert_symlink "$home/.agents/skills/dev-explore" "$repo_phys/skills/dev-explore"
assert_symlink "$home/.agents/skills/dev" "$repo_phys/skills/dev"
assert_symlink "$home/.claude/skills/dev-design" "$repo_phys/skills/dev-design"
assert_symlink "$home/.claude/skills/dev-verify" "$repo_phys/skills/dev-verify"
assert_symlink "$home/.claude/skills/dev-review" "$repo_phys/skills/dev-review"
assert_symlink "$home/.claude/skills/dev-retro" "$repo_phys/skills/dev-retro"
[ ! -e "$home/.agents/skills/plan" ] && [ ! -L "$home/.agents/skills/plan" ] || fail "首次安装不应留下 plan"
[ ! -e "$home/.cursor" ] || fail "默认不应创建 Cursor skills 目录"
[ ! -e "$home/.claude/settings.json" ] || fail "默认不应写入 Claude settings"
[ ! -e "$home/.codex/hooks.json" ] || fail "默认不应写入 Codex hooks"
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
[ ! -L "$home/.agents/skills/dev-options" ] || fail "卸载后 skill 链接还应删除"
[ ! -e "$home/.claude/agent-kit" ] || fail "卸载后应删除空的 agent-kit 目录"
[ ! -e "$home/.agent-kit/manifest" ] || fail "卸载后应删除清单"
[ -d "$home/.agent-kit/pstack/current" ] || fail "卸载不应删除 pstack 副本"
[ ! -L "$home/.agents/skills/how" ] || fail "卸载后应去掉 pstack 链接"
[ ! -L "$home/.claude/skills/how" ] || fail "卸载后应去掉 Claude 侧的 pstack 链接"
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
mkdir -p "$conflict/.codex" "$conflict/.claude" "$conflict/.agents/skills/dev-options" "$conflict/.claude/skills/dev-options"
printf 'USER RULES\n' > "$conflict/.codex/AGENTS.md"
printf 'USER CLAUDE\n' > "$conflict/.claude/CLAUDE.md"
printf 'USER SKILL\n' > "$conflict/.agents/skills/dev-options/SKILL.md"
printf 'USER CLAUDE SKILL\n' > "$conflict/.claude/skills/dev-options/SKILL.md"
fingerprint "$conflict" "$BASE/conflict-before"
expect_code 2 "$conflict" "$install"
fingerprint "$conflict" "$BASE/conflict-after"
assert_same_file "$BASE/conflict-before" "$BASE/conflict-after"
[ ! -e "$conflict/.agents/skills/dev-audit" ] || fail "有冲突时不应先装上其他 skill"
[ ! -e "$conflict/.agent-kit" ] || fail "有冲突时不应写清单"
ok "已有规则和同名 skill 时整次安装都不修改"

expect_ok "$conflict" "$install" --backup-and-link --import-into-existing
assert_symlink "$conflict/.codex/AGENTS.md" "$shared"
assert_symlink "$conflict/.agents/skills/dev-options" "$repo_phys/skills/dev-options"
assert_symlink "$conflict/.claude/skills/dev-options" "$repo_phys/skills/dev-options"
[ "$(count_marker "$conflict/.claude/CLAUDE.md")" -eq 1 ] || fail "追加后应只有一个导入块"
grep -F -q 'USER CLAUDE' "$conflict/.claude/CLAUDE.md" || fail "追加时应保留原有 CLAUDE.md"
agents_bak=$(find "$conflict/.codex" -maxdepth 1 -name 'AGENTS.md.agent-kit-bak.*')
claude_bak=$(find "$conflict/.claude" -maxdepth 1 -name 'CLAUDE.md.agent-kit-bak.*')
options_bak=$(find "$conflict/.agents/agent-kit-backups" -maxdepth 1 -name 'dev-options.agent-kit-bak.*')
[ -z "$(find "$conflict/.agents/skills" -maxdepth 1 -name '*.agent-kit-bak.*')" ] || fail "skill 备份不应留在扫描目录里"
[ -n "$agents_bak" ] && [ -n "$claude_bak" ] && [ -n "$options_bak" ] || fail "没有留下备份"
cmp -s "$agents_bak" <(printf 'USER RULES\n') || fail "AGENTS.md 备份内容不对"
cmp -s "$claude_bak" <(printf 'USER CLAUDE\n') || fail "CLAUDE.md 备份内容不对"
cmp -s "$options_bak/SKILL.md" <(printf 'USER SKILL\n') || fail "skill 备份内容不对"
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
[ -d "$conflict/.agents/skills/dev-options" ] && [ ! -L "$conflict/.agents/skills/dev-options" ] || fail "卸载没有恢复原来的 skill 目录"
cmp -s "$conflict/.agents/skills/dev-options/SKILL.md" <(printf 'USER SKILL\n') || fail "恢复的 skill 内容不对"
[ -f "$claude_bak" ] || fail "追加导入的备份副本应保留给用户确认"
ok "卸载恢复被移走的原配置，并保留追加前的副本"

relink_home="$BASE/relink home"
old_rules="$BASE/old marked/AGENTS.md"
mkdir -p "$(dirname "$old_rules")" "$relink_home/.codex" "$relink_home/.agents/skills/dev-options"
cp "$shared" "$old_rules"
ln -s "$old_rules" "$relink_home/.codex/AGENTS.md"
printf 'block-relink\n' > "$relink_home/.agents/skills/dev-options/SKILL.md"
expect_code 2 "$relink_home" "$install" --relink
[ "$(readlink "$relink_home/.codex/AGENTS.md")" = "$old_rules" ] || fail "--relink 在其他冲突未解时不应先改链接"
[ ! -e "$relink_home/.claude" ] || fail "--relink 遇冲突时不应创建其他文件"
ok "还有其他冲突时，即使带了 --relink 也不会先改已有链接"

rm -rf "$relink_home/.agents/skills/dev-options"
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

retire_home="$BASE/retire dangling"
mkdir -p "$retire_home/.agents/skills" "$retire_home/.claude/skills"
ln -s "$repo_phys/skills/plan" "$retire_home/.agents/skills/plan"
ln -s "$repo_phys/skills/plan" "$retire_home/.claude/skills/plan"
expect_ok "$retire_home" "$install" --dry-run
[ -L "$retire_home/.agents/skills/plan" ] || fail "预演不应删除旧 plan 链接"
expect_ok "$retire_home" "$install"
[ ! -e "$retire_home/.agents/skills/plan" ] && [ ! -L "$retire_home/.agents/skills/plan" ] || fail "应移除指向本仓库的旧 plan 链接"
[ ! -e "$retire_home/.claude/skills/plan" ] && [ ! -L "$retire_home/.claude/skills/plan" ] || fail "Claude 侧的旧 plan 链接也应移除"
assert_symlink "$retire_home/.agents/skills/dev-options" "$repo_phys/skills/dev-options"
if grep -F "$(printf 'link\t%s/.agents/skills/plan' "$retire_home")" "$retire_home/.agent-kit/manifest"; then
  fail "新清单不应再记录已退役的 plan"
fi
ok "指向本仓库 skills/plan 的旧链接会被移除"

renamed_home="$BASE/renamed home"
mkdir -p "$renamed_home/.agents/skills" "$renamed_home/.claude/skills"
for old in spec check-spec review-spec recon deliver deliver-recon options retro; do
  ln -s "$repo_phys/skills/$old" "$renamed_home/.agents/skills/$old"
  ln -s "$repo_phys/skills/$old" "$renamed_home/.claude/skills/$old"
done
expect_ok "$renamed_home" "$install"
for old in spec check-spec review-spec recon deliver deliver-recon options retro; do
  [ ! -L "$renamed_home/.agents/skills/$old" ] || fail "应移除合并前的 $old 链接"
  [ ! -L "$renamed_home/.claude/skills/$old" ] || fail "Claude 侧合并前的 $old 链接也应移除"
done
assert_symlink "$renamed_home/.agents/skills/dev-explore" "$repo_phys/skills/dev-explore"
ok "合并进 dev 阶段的旧 skill 链接会被移除"

restore_home="$BASE/restore home"
mkdir -p "$restore_home/.agents/skills" "$restore_home/.agent-kit"
restore_bak="$restore_home/.agents/skills/retro.agent-kit-bak.1"
mkdir -p "$restore_bak"
printf 'USER RETRO\n' > "$restore_bak/SKILL.md"
ln -s "$repo_phys/skills/retro" "$restore_home/.agents/skills/retro"
printf '%s\nbackup\t%s\t%s\n' "$MANIFEST_HEADER" "$restore_home/.agents/skills/retro" "$restore_bak" > "$restore_home/.agent-kit/manifest"
expect_ok "$restore_home" "$install"
[ -d "$restore_home/.agents/skills/retro" ] && [ ! -L "$restore_home/.agents/skills/retro" ] || fail "退役 retro 后应放回用户原来的 retro"
[ ! -e "$restore_bak" ] || fail "放回后不应留下备份目录"
if grep -qF "$restore_bak" "$restore_home/.agent-kit/manifest"; then
  fail "放回后清单不应再记录这个备份"
fi
ok "退役旧名时放回当初移走的用户同名 skill"

marked="$BASE/old checkout/skills/plan"
marked_home="$BASE/marked home"
mkdir -p "$marked" "$marked_home/.agents/skills"
cat > "$marked/SKILL.md" <<'EOF'
---
name: plan
description: 旧稿
---
<!-- agent-kit:skill -->
EOF
ln -s "$marked" "$marked_home/.agents/skills/plan"
expect_ok "$marked_home" "$install"
[ ! -L "$marked_home/.agents/skills/plan" ] || fail "带标记的旧 plan 链接应移除"
[ -f "$marked/SKILL.md" ] || fail "移除链接时不应删除旧目录里的文件"
ok "带 agent-kit 标记且名为 plan 的旧链接会被移除"

user_plan="$BASE/user plan home"
mkdir -p "$user_plan/.agents/skills/plan"
printf 'USER PLAN\n' > "$user_plan/.agents/skills/plan/SKILL.md"
expect_ok "$user_plan" "$install"
[ -d "$user_plan/.agents/skills/plan" ] && [ ! -L "$user_plan/.agents/skills/plan" ] || fail "用户自己的 plan 目录应保留"
cmp -s "$user_plan/.agents/skills/plan/SKILL.md" <(printf 'USER PLAN\n') || fail "用户 plan 内容被改了"
assert_symlink "$user_plan/.agents/skills/dev-explore" "$repo_phys/skills/dev-explore"
ok "用户自己的 plan 目录不会被删"

user_link="$BASE/user link home"
user_target="$BASE/user owned plan/skills/plan"
mkdir -p "$user_target" "$user_link/.agents/skills"
printf 'not ours\n' > "$user_target/SKILL.md"
ln -s "$user_target" "$user_link/.agents/skills/plan"
expect_ok "$user_link" "$install"
[ "$(readlink "$user_link/.agents/skills/plan")" = "$user_target" ] || fail "没有标记的用户 plan 链接应保留"
ok "没有标记的 plan 链接不会被删"

blocked="$BASE/blocked retire"
mkdir -p "$blocked/.agents/skills/dev-options" "$blocked/.claude" "$blocked/.codex"
printf 'BLOCK\n' > "$blocked/.agents/skills/dev-options/SKILL.md"
ln -s "$repo_phys/skills/plan" "$blocked/.agents/skills/plan"
expect_code 2 "$blocked" "$install"
[ -L "$blocked/.agents/skills/plan" ] || fail "有冲突时不应先删掉旧 plan 链接"
cmp -s "$blocked/.agents/skills/dev-options/SKILL.md" <(printf 'BLOCK\n') || fail "冲突时改动了用户的 options"
ok "存在其他冲突时，旧 plan 链接也不动"

legacy_plan="$BASE/legacy plan home"
mkdir -p "$legacy_plan/.codex/skills"
ln -s "$repo_phys/skills/plan" "$legacy_plan/.codex/skills/plan"
expect_ok "$legacy_plan" "$install"
[ ! -e "$legacy_plan/.codex/skills/plan" ] && [ ! -L "$legacy_plan/.codex/skills/plan" ] || fail "未加 legacy 参数也应移除本工具的旧 plan 链接"
[ ! -e "$legacy_plan/.codex/skills/dev-options" ] || fail "未加 legacy 参数不应安装其他旧路径 skill"
assert_symlink "$legacy_plan/.agents/skills/dev-options" "$repo_phys/skills/dev-options"
ok "旧 Codex skills 目录里的 plan 链接会被移除，其他 skill 不跟着装进去"

skip_home="$BASE/skip codex home"
mkdir -p "$skip_home/.codex"
printf 'MY RULES\n' > "$skip_home/.codex/AGENTS.md"
expect_ok "$skip_home" "$install" --skip-codex-rules
cmp -s "$skip_home/.codex/AGENTS.md" <(printf 'MY RULES\n') || fail "--skip-codex-rules 不应改动 Codex 的 AGENTS.md"
[ -f "$skip_home/.agent-kit/manifest" ] || fail "--skip-codex-rules 时也应写好安装清单"
assert_symlink "$skip_home/.agents/skills/dev" "$repo_phys/skills/dev"
expect_ok "$skip_home" "$uninstall"
cmp -s "$skip_home/.codex/AGENTS.md" <(printf 'MY RULES\n') || fail "卸载不应改动用户自己的 Codex AGENTS.md"
ok "--skip-codex-rules 不碰用户自己的 Codex 规则"

cursor_home="$BASE/cursor home"
mkdir -p "$cursor_home"
expect_ok "$cursor_home" "$install" --cursor-skills
assert_symlink "$cursor_home/.cursor/skills/dev-explore" "$repo_phys/skills/dev-explore"
assert_symlink "$cursor_home/.agents/skills/dev-explore" "$repo_phys/skills/dev-explore"
expect_ok "$cursor_home" "$install"
grep -qF "$cursor_home/.cursor/skills/dev-explore" "$cursor_home/.agent-kit/manifest" || fail "不带参数重装不应丢掉 Cursor 链接的记录"
expect_ok "$cursor_home" "$uninstall"
[ ! -e "$cursor_home/.cursor/skills/dev-explore" ] || fail "卸载应删除 Cursor skill 链接"
ok "只有 --cursor-skills 才写入 ~/.cursor/skills"

cursor_keep="$BASE/cursor keep"
mkdir -p "$cursor_keep/.cursor/skills/dev-explore"
printf 'CURSOR USER\n' > "$cursor_keep/.cursor/skills/dev-explore/SKILL.md"
expect_code 2 "$cursor_keep" "$install" --cursor-skills
cmp -s "$cursor_keep/.cursor/skills/dev-explore/SKILL.md" <(printf 'CURSOR USER\n') || fail "Cursor 同名 skill 被覆盖"
[ ! -e "$cursor_keep/.agents" ] || fail "Cursor 冲突时应整次安装都不改"
ok "已有 Cursor skill 时不覆盖"

hooks_proj="$BASE/proj with spaces"
mkdir -p "$hooks_proj/.claude"
printf 'keep-settings\n' > "$hooks_proj/.claude/settings.json"
hooks_home="$BASE/hooks home"
mkdir -p "$hooks_home"
expect_ok "$hooks_home" "$install" --dry-run --hooks-into "$hooks_proj"
[ ! -e "$hooks_proj/.codex/hooks.json" ] || fail "预演不应复制 hook"
expect_ok "$hooks_home" "$install" --hooks-into "$hooks_proj"
[ -x "$hooks_proj/.claude/hooks/stop-verify.sh" ] || fail "应复制可执行的 stop hook"
[ -f "$hooks_proj/.codex/hooks.json" ] || fail "应复制 Codex hooks 示例"
[ -f "$hooks_proj/.cursor/hooks.json" ] || fail "应复制 Cursor hooks 示例"
[ -f "$hooks_proj/.agent-kit/verify-command.example" ] || fail "应复制验证命令示例"
[ ! -e "$hooks_proj/.agent-kit/verify-command" ] || fail "不应替用户创建真正的验证命令"
cmp -s "$hooks_proj/.claude/settings.json" <(printf 'keep-settings\n') || fail "已有 settings.json 被覆盖"
expect_ok "$hooks_home" "$uninstall"
[ -f "$hooks_proj/.codex/hooks.json" ] || fail "卸载不应删除项目里的 hook 副本"
ok "hook 示例按项目复制，不覆盖已有文件，卸载也不删除"

blocked_proj="$BASE/blocked proj"
blocked_home="$BASE/blocked home"
mkdir -p "$blocked_proj" "$blocked_home"
printf 'not a dir\n' > "$blocked_proj/.codex"
expect_ok "$blocked_home" "$install" --hooks-into "$blocked_proj"
[ -f "$blocked_home/.agent-kit/manifest" ] || fail "hook 目录被占用时也应写好安装清单"
[ -x "$blocked_proj/.claude/hooks/stop-verify.sh" ] || fail "其他 hook 示例仍应复制"
expect_ok "$blocked_home" "$uninstall"
ok "hook 目录被普通文件占用时跳过这一项"

for example in claude/settings.example.json codex/hooks.example.json cursor/hooks.example.json; do
    [ -f "$ROOT/templates/hooks/$example" ] || fail "缺少 hook 示例 $example"
done

python3 - "$ROOT" <<'PYJSON'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
for directory in ("skills", "templates"):
    for path in sorted((root / directory).rglob("*.json")):
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as error:
            sys.exit(f"{path.relative_to(root)}: {error}")
PYJSON
ok "Skill 资源和模板可以解析为 JSON"

hook="$ROOT/templates/hooks/stop-verify.sh"
bash -n "$hook"
set +e
HOOK_DIALECT=claude bash "$hook" </dev/null >"$BASE/hook-allow.txt" 2>"$BASE/hook-allow.err"
hook_status=$?
set -e
[ "$hook_status" -eq 0 ] || fail "没有验证命令时应放行，实际 $hook_status"
[ ! -s "$BASE/hook-allow.txt" ] || fail "Claude 放行时不应打印 JSON"
set +e
VERIFY_COMMAND='exit 1' HOOK_DIALECT=claude bash "$hook" </dev/null >"$BASE/hook-block.txt"
hook_status=$?
set -e
[ "$hook_status" -eq 0 ] || fail "验证失败时应由 JSON 拦住，实际 $hook_status"
python3 - "$BASE/hook-block.txt" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
assert data.get("decision") == "block", data
assert "exit 1" in data.get("reason", "") or "退出码" in data.get("reason", "")
PY
printf '%s\n' '{"status":"aborted","loop_count":1}' | HOOK_DIALECT=cursor VERIFY_COMMAND='exit 1' bash "$hook" >"$BASE/hook-abort.txt"
cmp -s "$BASE/hook-abort.txt" <(printf '%s\n' '{}') || fail "Cursor aborted 时不应继续跟进"
printf '%s\n' '{"status":"completed","loop_count":5}' | HOOK_DIALECT=cursor VERIFY_COMMAND='exit 1' bash "$hook" >"$BASE/hook-loop.txt"
cmp -s "$BASE/hook-loop.txt" <(printf '%s\n' '{}') || fail "Cursor loop_count 达到 5 时不应继续跟进"
printf '%s\n' '{"status":"completed","loop_count":1}' | HOOK_DIALECT=cursor VERIFY_COMMAND='exit 1' bash "$hook" >"$BASE/hook-follow.txt"
python3 - "$BASE/hook-follow.txt" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
assert "followup_message" in data, data
PY
ok "Stop hook 按命令结果放行或拦住"

format_hook="$ROOT/templates/hooks/claude/format-after-edit.sh"
bash -n "$format_hook"
printf '%s\n' '{"tool_input":{"file_path":".env"}}' | FORMAT_COMMAND="touch \"$BASE/format-ran\"" bash "$format_hook"
[ ! -e "$BASE/format-ran" ] || fail "格式化 hook 不应处理 .env"
printf '%s\n' '{"tool_input":{"file_path":"src/app.ts"}}' | bash "$format_hook"
ok "格式化 hook 在没有命令或遇到 .env 时退出 0"

legacy_home="$BASE/legacy home"
mkdir -p "$legacy_home/.codex/skills/.system"
printf 'system-skill\n' > "$legacy_home/.codex/skills/.system/keep"
expect_ok "$legacy_home" "$install" --legacy-codex-skills
assert_symlink "$legacy_home/.codex/skills/dev-options" "$repo_phys/skills/dev-options"
assert_symlink "$legacy_home/.agents/skills/dev-options" "$repo_phys/skills/dev-options"
cmp -s "$legacy_home/.codex/skills/.system/keep" <(printf 'system-skill\n') || fail "旧目录安装影响了 .system"
expect_ok "$legacy_home" "$uninstall"
[ ! -e "$legacy_home/.codex/skills/dev-options" ] || fail "卸载应删除旧路径上的 skill 链接"
cmp -s "$legacy_home/.codex/skills/.system/keep" <(printf 'system-skill\n') || fail "卸载影响了 .system"
ok "旧 Codex skills 路径只有显式参数才写，并且不碰 .system"

capture_install() {
  local home=$1
  shift
  set +e
  env HOME="$REAL_HOME" CODEX_HOME="$BASE/env-codex-home" "$install" --home "$home" "$@" >"$BASE/pstack-out.txt" 2>"$BASE/pstack-err.txt"
  STATUS=$?
  set -e
  assert_real_untouched
}

pstack_home="$BASE/pstack home"
mkdir -p "$pstack_home"
capture_install "$pstack_home"
[ "$STATUS" -eq 0 ] || fail "pstack 副本安装失败：$STATUS"
grep -q '已获取 pstack 副本' "$BASE/pstack-out.txt" || fail "没有说明已获取 pstack 副本"
assert_symlink "$pstack_home/.agents/skills/how" "$pstack_home/.agent-kit/pstack/wrappers/how"
assert_symlink "$pstack_home/.claude/skills/how" "$pstack_home/.agent-kit/pstack/wrappers/how"
assert_symlink "$pstack_home/.agents/skills/tdd" "$pstack_home/.agent-kit/pstack/wrappers/tdd"
[ ! -e "$pstack_home/.agents/skills/poteto-mode" ] && [ ! -L "$pstack_home/.agents/skills/poteto-mode" ] || fail "不应把 poteto-mode 放进发现目录"
[ ! -e "$pstack_home/.claude/skills/principle-never-block-on-the-human" ] || fail "不应把 never-block 放进发现目录"
grep -q 'allow_implicit_invocation: false' "$pstack_home/.agent-kit/pstack/wrappers/how/agents/openai.yaml" || fail "Codex 包装没有关闭隐式调用"
grep -q 'MIT' "$pstack_home/.agent-kit/pstack/current/LICENSE" || fail "副本缺少 MIT"
grep -q 'Lauren Tan' "$pstack_home/.agent-kit/pstack/current/LICENSE" || fail "副本缺少版权声明"
grep -q '41e400932eca14f289e7db717a70455256b6d388' "$pstack_home/.agent-kit/pstack/pin" || fail "本机钉扎不是仓库 pin"
grep -q 'fixture body' "$pstack_home/.agent-kit/pstack/current/skills/how/SKILL.md" || fail "不能离线读到 how"
proven=$(find "$pstack_home/.agent-kit/pstack/versions" -name '*.provenance' -print)
grep -q 'https://github.com/cursor/plugins' "$proven" || fail "来源记录缺少上游地址"
grep -q '41e400932eca14f289e7db717a70455256b6d388' "$proven" || fail "来源记录缺少完整提交"
grep -q 'MIT' "$proven" || fail "来源记录缺少许可"
cp "$repo_phys/pstack.pin" "$BASE/repo-pin-before"
bad_tarball="$BASE/pstack-missing.tar.gz"
rm -f "$bad_tarball"
AGENT_KIT_PSTACK_TARBALL=$bad_tarball capture_install "$pstack_home"
[ "$STATUS" -eq 0 ] || fail "重复安装在压缩包缺失时不应失败"
grep -q '没有重新下载' "$BASE/pstack-out.txt" || fail "重复安装应说明没有重新下载"
grep -q '保持不变' "$BASE/pstack-out.txt" || fail "重复安装应保持已有链接"
grep -q 'fixture body' "$pstack_home/.agent-kit/pstack/current/skills/how/SKILL.md" || fail "重复安装后不能离线阅读"
export AGENT_KIT_PSTACK_TARBALL="$BASE/pstack-fixture.tar.gz"
export AGENT_KIT_PSTACK_UPSTREAM_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
export AGENT_KIT_PSTACK_ASSUME_MAPPING=1
capture_install "$pstack_home" --update-pstack
[ "$STATUS" -eq 0 ] || fail "映射通过时手动更新应成功"
grep -q 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' "$pstack_home/.agent-kit/pstack/pin" || fail "手动更新没有换本机提交"
cmp -s "$repo_phys/pstack.pin" "$BASE/repo-pin-before" || fail "手动更新改了仓库 pstack.pin"
grep -q '仓库里的 pstack.pin 没有改' "$BASE/pstack-out.txt" || fail "没有说明仓库钉扎未改"
grep -q 'fixture body' "$pstack_home/.agents/skills/how/SKILL.md" || fail "更新后的链接读不到正文"
AGENT_KIT_PSTACK_TARBALL=$bad_tarball capture_install "$pstack_home" --update-pstack
[ "$STATUS" -eq 0 ] || fail "上游没有变化时不应失败"
grep -q '没有更新' "$BASE/pstack-out.txt" || fail "没有差异时应说明没有更新"
grep -q 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' "$pstack_home/.agent-kit/pstack/pin" || fail "无更新检查改动了本机提交"
printf 'not a tar\n' > "$BASE/pstack-bad.tar.gz"
export AGENT_KIT_PSTACK_TARBALL="$BASE/pstack-bad.tar.gz"
export AGENT_KIT_PSTACK_UPSTREAM_SHA=cccccccccccccccccccccccccccccccccccccccc
capture_install "$pstack_home" --update-pstack
[ "$STATUS" -eq 1 ] || fail "更新失败时应返回 1，实际 $STATUS"
grep -q '没有替换' "$BASE/pstack-out.txt" || fail "更新失败时应说明没有替换"
grep -q 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' "$pstack_home/.agent-kit/pstack/pin" || fail "更新失败改动了本机提交"
assert_symlink "$pstack_home/.agents/skills/dev" "$repo_phys/skills/dev"
grep -q 'fixture body' "$pstack_home/.agent-kit/pstack/current/skills/how/SKILL.md" || fail "更新失败破坏了原副本"
unset AGENT_KIT_PSTACK_UPSTREAM_SHA AGENT_KIT_PSTACK_ASSUME_MAPPING
export AGENT_KIT_PSTACK_TARBALL="$BASE/pstack-fixture.tar.gz"
capture_install "$pstack_home"
[ "$STATUS" -eq 0 ] || fail "更新 agent-kit 不应失败"
grep -q 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' "$pstack_home/.agent-kit/pstack/pin" || fail "更新 agent-kit 静默改了 pstack 钉扎"
grep -q '这次没有改本机钉扎' "$BASE/pstack-out.txt" || fail "没有说明本机钉扎保持不变"
ok "pstack 副本可重复安装、离线阅读，手动更新失败时保留原件"

conflict_pstack="$BASE/pstack conflict"
mkdir -p "$conflict_pstack/.agents/skills"
printf 'user how\n' > "$conflict_pstack/.agents/skills/how"
fingerprint "$conflict_pstack" "$BASE/pstack-conflict-before"
expect_code 2 "$conflict_pstack" "$install"
fingerprint "$conflict_pstack" "$BASE/pstack-conflict-after"
assert_same_file "$BASE/pstack-conflict-before" "$BASE/pstack-conflict-after"
[ ! -e "$conflict_pstack/.codex/AGENTS.md" ] || fail "pstack 冲突时不应装上规则"
[ ! -d "$conflict_pstack/.agent-kit/pstack" ] || fail "pstack 冲突时不应写入副本"
cmp -s "$conflict_pstack/.agents/skills/how" <(printf 'user how\n') || fail "冲突安装改了用户的 how"
ok "pstack 链接冲突时不部分安装"

fail_home="$BASE/pstack fail"
mkdir -p "$fail_home"
AGENT_KIT_PSTACK_TARBALL="$BASE/pstack-bad.tar.gz" capture_install "$fail_home"
[ "$STATUS" -eq 0 ] || fail "首次下载失败时 agent-kit 仍应安装"
grep -q '未能获取 pstack 副本' "$BASE/pstack-out.txt" || fail "没有说明未能获取副本"
assert_symlink "$fail_home/.agents/skills/dev" "$repo_phys/skills/dev"
[ ! -e "$fail_home/.agents/skills/how" ] || fail "下载失败时不应留下 pstack 链接"
[ ! -d "$fail_home/.agent-kit/pstack/current" ] || fail "下载失败时不应留下半份副本"
export AGENT_KIT_PSTACK_TARBALL="$BASE/pstack-fixture.tar.gz"
ok "pstack 下载失败不破坏 agent-kit 安装"

official_home="$BASE/pstack official"
mkdir -p "$official_home/.claude/plugins"
printf '%s\n' '{"enabledPlugins":{"pstack@cursor-plugins":true}}' > "$official_home/.claude/plugins/installed_plugins.json"
capture_install "$official_home"
[ "$STATUS" -eq 0 ] || fail "已有官方 pstack 时安装应成功"
grep -q '已有官方 pstack，不再链接第二份' "$BASE/pstack-out.txt" || fail "没有说明跳过第二份"
assert_symlink "$official_home/.agents/skills/dev" "$repo_phys/skills/dev"
[ ! -e "$official_home/.agents/skills/how" ] || fail "官方 pstack 存在时不应再链接 how"
[ -d "$official_home/.agent-kit/pstack/current" ] || fail "官方插件存在时仍应保留钉扎副本供对照"
rm "$official_home/.claude/plugins/installed_plugins.json"
capture_install "$official_home"
[ "$STATUS" -eq 0 ] || fail "去掉官方插件后应能补上链接"
assert_symlink "$official_home/.agents/skills/how" "$official_home/.agent-kit/pstack/wrappers/how"
printf '%s\n' '{"enabledPlugins":{"pstack@cursor-plugins":true}}' > "$official_home/.claude/plugins/installed_plugins.json"
capture_install "$official_home"
[ "$STATUS" -eq 0 ] || fail "重新发现官方插件时安装应成功"
[ ! -e "$official_home/.agents/skills/how" ] && [ ! -L "$official_home/.agents/skills/how" ] || fail "重新发现官方插件后应去掉重复链接"
assert_symlink "$official_home/.agents/skills/dev" "$repo_phys/skills/dev"
ok "已有官方 pstack 时不重复链接"

bash "$ROOT/tests/test-auto-review.sh"

fingerprint "$repo_phys" "$BASE/repo-after"
assert_same_file "$BASE/repo-before" "$BASE/repo-after"
ok "安装和卸载都没有改仓库里的规则和 skill"

assert_real_untouched
ok "全部临时 HOME 测试完成，环境变量 HOME 指向的目录未变化"
