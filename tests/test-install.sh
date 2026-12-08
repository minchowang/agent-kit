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
  cp -R "$ROOT/scripts" "$ROOT/skills" "$ROOT/shared" "$ROOT/templates" "$ROOT/.claude-plugin" "$ROOT/externals.json" "$ROOT/AGENTS.md" "$ROOT/CLAUDE.md" "$ROOT/README.md" "$dest/"
  chmod +x "$dest/scripts/install.sh" "$dest/scripts/uninstall.sh"
}

count_marker() {
  grep -c -F '<!-- agent-kit:begin -->' "$1" || true
}

snapshot_real "$SNAP1"

bash -n "$ROOT/scripts/lib.sh"
bash -n "$ROOT/scripts/install.sh"
bash -n "$ROOT/scripts/uninstall.sh"
bash -n "$ROOT/scripts/local-desktop.sh"
bash -n "$ROOT/scripts/setup-project.sh"
bash -n "$ROOT/templates/hooks/stop-release.sh"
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
    skill_dir = path.parent if path.name == "SKILL.md" else path.parent.parent
    for ref in sorted(set(re.findall(r"`((?:templates|scripts|assets)/[\w./-]+\.\w+)`", text))):
        if not ((skill_dir / ref).exists() or (root / ref).exists()):
            errors.append(f"{path.relative_to(root)} 引用了不存在的 {ref}")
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
grep -q 'diagram' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少 diagram 说明"
grep -q 'disable-model-invocation' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少显式 skill 路径回退说明"
grep -q '\.scratch/' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少本地 .scratch/ 默认拆单约定"
grep -q 'contract.md' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少跨仓库 contract.md"
grep -q 'egm-review' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少单闸门评审"
grep -q 'cua-driver stop' "$ROOT/shared/AGENTS.md" || fail "共享规则缺少收尾"
if grep -q 'agent-kit:local-desktop' "$ROOT/shared/AGENTS.md"; then
  fail "桌面规则不应写进默认共享规则"
fi
grep -q '最多两轮' "$ROOT/skills/lead/SKILL.md" || fail "lead 没有写明 egm-review 最多两轮"
grep -q '/interrogate' "$ROOT/skills/lead/SKILL.md" || fail "lead 没有写明不要对同一契约再跑 /interrogate"
grep -q 'egm-review-loop' "$ROOT/skills/lead/SKILL.md" || fail "lead 没有写明 egm-review-loop 不单独开一轮"
grep -q 'references/contract.md' "$ROOT/skills/lead/SKILL.md" || fail "lead 没有指向契约模板"
grep -q 'swarm' "$ROOT/skills/lead/SKILL.md" || fail "lead 没有写明循环稳定前不加 swarm"
grep -q -- '--with-egm' "$ROOT/README.md" || fail "README 没有 --with-egm"
grep -q -- '--with-local-desktop' "$ROOT/README.md" || fail "README 没有 --with-local-desktop"
grep -q '日常用法' "$ROOT/README.md" || fail "README 没有日常用法"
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
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["plugins"][0]["skills"]==["./skills/diagram","./skills/lead"]' "$ROOT/.claude-plugin/marketplace.json" || fail "marketplace.json 校验失败"
for hub in diagram lead; do
  if grep -q 'disable-model-invocation' "$ROOT/skills/$hub/SKILL.md"; then
    fail "$hub 应保留三端可见（无 disable-model-invocation）"
  fi
  grep -q 'allow_implicit_invocation: true' "$ROOT/skills/$hub/agents/openai.yaml" || fail "$hub 应允许隐式发现"
done
grep -q 'references/lark.md' "$ROOT/skills/diagram/SKILL.md" || fail "diagram 没有引用包内 references/lark.md"
grep -q 'scripts/render.py' "$ROOT/skills/diagram/SKILL.md" || fail "diagram 没有引用包内 scripts/render.py"
python3 -c '
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["version"] == 1
ids = [s["id"] for s in d["sources"]]
assert ids == ["mattpocock-skills", "pstack", "anthropics-skills", "mermaid-diagram", "plannotator"], ids
total = sum(len(s["skills"]) for s in d["sources"])
assert total == 38, total
' "$ROOT/externals.json" || fail "externals.json 清单结构校验失败"
python3 "$ROOT/scripts/sync-externals.py" --list >/dev/null || fail "sync-externals.py --list 失败"
python3 -c '
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["version"] == 1
egm = next(item for item in d["plugins"] if item["id"] == "egm")
assert egm["verified_commit"] == "41d5696aee3212f5e6ca7e4360a9d09e8d2333b5"
assert egm["install"] == "whole-plugin"
assert egm["hosts"]["default"] == "codex"
assert egm["hosts"]["codex"]["commands"] == [
    "codex plugin marketplace add google/elephant-goldfish-model",
    "codex plugin add egm@egm",
]
claude = egm["hosts"]["claude_code"]
assert claude["default"] is False
assert claude["min_version"] == "2.1.271"
assert "claude plugin install egm@egm" in claude["commands"]
' "$ROOT/plugins.json" || fail "plugins.json 未记下已核对的 EGM 整插件"
bash -n "$ROOT/scripts/setup-project.sh" || fail "setup-project.sh 语法检查失败"
proj_setup="$BASE/big project"
"$ROOT/scripts/setup-project.sh" --project "$proj_setup" --only diagram >/dev/null || fail "setup-project --only diagram 失败"
root_phys=$(cd -P "$ROOT" && pwd)
assert_symlink "$proj_setup/.agents/skills/diagram" "$root_phys/skills/diagram"
[ ! -e "$proj_setup/.agents/skills/lead" ] || fail "--only diagram 不应安装 lead"
proj_offline="$BASE/big project offline"
"$ROOT/scripts/setup-project.sh" --project "$proj_offline" --offline >/dev/null || fail "setup-project --offline 失败"
assert_symlink "$proj_offline/.agents/skills/diagram" "$root_phys/skills/diagram"
assert_symlink "$proj_offline/.agents/skills/lead" "$root_phys/skills/lead"
egm_proj="$BASE/egm project"
egm_out=$("$ROOT/scripts/setup-project.sh" --project "$egm_proj" --only diagram --with-egm)
printf '%s\n' "$egm_out" | grep -F -q 'codex plugin marketplace add google/elephant-goldfish-model' || fail "未打印 Codex marketplace 命令"
printf '%s\n' "$egm_out" | grep -F -q 'codex plugin add egm@egm' || fail "未打印 Codex plugin add"
printf '%s\n' "$egm_out" | grep -F -q '41d5696aee3212f5e6ca7e4360a9d09e8d2333b5' || fail "未打印已核对的 EGM 提交"
printf '%s\n' "$egm_out" | grep -F -q 'claude plugin install egm@egm' || fail "未打印 Claude Code 安装命令"
printf '%s\n' "$egm_out" | grep -F -q '2.1.271' || fail "未写明 Claude Code 版本要求"
printf '%s\n' "$egm_out" | grep -F -q '不执行' || fail "应写明 EGM 命令不执行"
assert_symlink "$egm_proj/.agents/skills/diagram" "$root_phys/skills/diagram"
[ ! -e "$egm_proj/.agents/skills/lead" ] || fail "--only diagram --with-egm 不应安装 lead"
desk_proj="$BASE/desk project"
desk_out=$("$ROOT/scripts/setup-project.sh" --project "$desk_proj" --only lead --with-local-desktop)
if [ "$(uname -s)" = "Darwin" ]; then
  grep -q -F '<!-- agent-kit:local-desktop:begin -->' "$desk_proj/.agents/local-desktop.md" || fail "macOS 应写入桌面规则"
else
  printf '%s\n' "$desk_out" | grep -q '跳过本地桌面' || fail "非 macOS 应跳过本地桌面模块"
  [ ! -e "$desk_proj/.agents/local-desktop.md" ] || fail "非 macOS 不应写入桌面规则"
fi
assert_symlink "$desk_proj/.agents/skills/lead" "$root_phys/skills/lead"
# 越界软链保护：项目 .agents/skills 指向外部目录时必须拒绝
proj_escape="$BASE/project escape"
trap_dir="$BASE/global trap"
mkdir -p "$proj_escape/.agents" "$trap_dir"
ln -s "$trap_dir" "$proj_escape/.agents/skills"
if "$ROOT/scripts/setup-project.sh" --project "$proj_escape" --only diagram --force >/dev/null 2>&1; then
  fail "setup-project 不应允许跟随项目内软链越界写入"
fi
[ ! -e "$trap_dir/diagram" ] || fail "越界写入保护失败：外部目录被修改"
# sync-externals 缓存归属、origin 校验与多路径 sparse_subdirs 校验
ext_base="$BASE/ext test"
ext_cache="$ext_base/cache"
ext_target="$ext_base/target"
ext_local="$ext_base/local-src"
mkdir -p "$ext_cache/demo" "$ext_local/skills/hello" "$ext_target"
printf -- '---\nname: hello\ndescription: demo\n---\n# hello\n' > "$ext_local/skills/hello/SKILL.md"
cat > "$ext_base/externals.json" <<JSON
{
  "version": 1,
  "cache_dir": "$ext_cache",
  "target_skills_dir": "$ext_target",
  "sources": [
    {
      "id": "demo",
      "repo": "https://example.invalid/owner/demo.git",
      "ref": "main",
      "sparse_subdirs": ["skills/hello", "skills/world"],
      "skills": [{"name": "hello", "path": "skills/hello"}]
    }
  ]
}
JSON
git -C "$ext_cache/demo" -c user.email=t@example.com -c user.name=t init -q
git -C "$ext_cache/demo" remote add origin https://example.invalid/wrong/repo.git
if python3 "$ROOT/scripts/sync-externals.py" --manifest "$ext_base/externals.json" --source demo >/dev/null 2>&1; then
  fail "sync-externals 应拒绝 origin 不匹配的缓存仓库"
fi
python3 "$ROOT/scripts/sync-externals.py" --manifest "$ext_base/externals.json" --list | grep -q 'sparse=skills/hello,skills/world' || fail "sync-externals --list 应展示多路径 sparse_subdirs"
python3 "$ROOT/scripts/sync-externals.py" --manifest "$ext_base/externals.json" --source demo --local-repo "$ext_local" --target "$ext_target" --link >/dev/null || fail "sync-externals --local-repo 挂载失败"
assert_symlink "$ext_target/hello" "$(cd -P "$ext_local/skills/hello" && pwd)"
# sync-externals 默认跟进分支最新提交并自动输出变更文件摘要校验
track_up="$ext_base/up-repo"
track_cache="$ext_base/track-cache"
track_target="$ext_base/track-target"
mkdir -p "$track_up/skills/hello" "$track_cache" "$track_target"
git -C "$track_up" -c user.email=t@example.com -c user.name=t init -q
git -C "$track_up" symbolic-ref HEAD refs/heads/main
printf -- '---\nname: hello\ndescription: v1\n---\n# v1\n' > "$track_up/skills/hello/SKILL.md"
git -C "$track_up" add -A
git -C "$track_up" -c user.email=t@example.com -c user.name=t commit -qm "v1"
cat > "$ext_base/track.json" <<JSON
{
  "version": 1,
  "cache_dir": "$track_cache",
  "target_skills_dir": "$track_target",
  "sources": [
    {
      "id": "demo-track",
      "repo": "file://$track_up",
      "ref": "main",
      "sparse_subdirs": ["skills/hello"],
      "skills": [{"name": "hello", "path": "skills/hello"}]
    }
  ]
}
JSON
python3 "$ROOT/scripts/sync-externals.py" --manifest "$ext_base/track.json" --link >/dev/null || fail "首次按分支拉取失败"
grep -q '# v1' "$track_target/hello/SKILL.md" || fail "首次检出的 SKILL.md 内容不是 v1"
printf -- '---\nname: hello\ndescription: v2\n---\n# v2\n' > "$track_up/skills/hello/SKILL.md"
git -C "$track_up" add -A
git -C "$track_up" -c user.email=t@example.com -c user.name=t commit -qm "v2"
sha_v2=$(git -C "$track_up" rev-parse HEAD)
up_out=$(python3 "$ROOT/scripts/sync-externals.py" --manifest "$ext_base/track.json" --link)
[ "$(git -C "$track_cache/demo-track" rev-parse HEAD)" = "$sha_v2" ] || fail "再次同步未跟进到最新 main"
printf '%s\n' "$up_out" | grep -q '\[UPDATED\] demo-track' || fail "上游更新时未输出 UPDATED 摘要"
printf '%s\n' "$up_out" | grep -q 'skills/hello/SKILL.md' || fail "上游更新时未列出变更的 SKILL.md"
ok "setup-project.sh 与 sync-externals.py 越界/归属保护、多路径 sparse、离线挂载与分支跟进变更提示通过"
for item in mermaid.json style.css skeleton.svg whiteboard.json; do
  [ -f "$ROOT/skills/diagram/assets/$item" ] || fail "缺少统一图样式 $item"
done
python3 "$ROOT/skills/diagram/scripts/render.py" --help >/dev/null || fail "render.py --help 应正常退出"
render_dir="$BASE/render dir"
mkdir -p "$render_dir"
printf '<!-- from <svg> tool -->\n<svg xmlns="http://www.w3.org/2000/svg" aria-label="a > b" width="40" height="20"/>\n' > "$render_dir/plain.svg"
python3 "$ROOT/skills/diagram/scripts/render.py" "$render_dir/plain.svg" >/dev/null 2>&1 || true
python3 "$ROOT/skills/diagram/scripts/render.py" "$render_dir/plain.svg" >/dev/null 2>&1 || true
[ "$(grep -c 'agent-kit:style-begin' "$render_dir/plain.svg")" -eq 1 ] || fail "重复运行 render.py 不应重复写入样式"
python3 -c 'import sys, xml.dom.minidom; xml.dom.minidom.parse(sys.argv[1])' "$render_dir/plain.svg" || fail "render.py 改坏了 SVG"
if python3 "$ROOT/skills/diagram/scripts/render.py" "$render_dir/missing.svg" >/dev/null 2>&1; then
  fail "render.py 对不存在的文件应返回非零"
fi
puml="$BASE/font.puml"
printf '@startuml\nskinparam defaultFontName Sans\n@enduml\n' > "$puml"
if bash "$ROOT/skills/diagram/scripts/check-plantuml.sh" "$puml" >/dev/null; then
  fail "发布 Lark 画板前应指出不支持的字体设置"
fi
puml_case="$BASE/case.puml"
printf '@startuml\nSkinParam Sequence {\n  ArrowColor #141413\n}\n@enduml\n' > "$puml_case"
if bash "$ROOT/skills/diagram/scripts/check-plantuml.sh" "$puml_case" >/dev/null; then
  fail "check-plantuml.sh 应对混合大小写 SkinParam 块状语法报错"
fi
puml_ok="$BASE/ok.puml"
printf '@startuml\nparticipant "API" as A #e3f1ef\nparticipant "DB" as B #efeeea\nA -> B: query\n@enduml\n' > "$puml_ok"
bash "$ROOT/skills/diagram/scripts/check-plantuml.sh" "$puml_ok" || fail "可发布的 PlantUML 应通过"
# 陈旧路径与旧命令残留扫描
if grep -rnE 'dev-design|dev-plan|work-report|templates/WRITING\.md|templates/DIAGRAMS\.md|templates/diagrams|render-diagram\.py|UPSTREAM\.md|platforms/feishu|platforms/lark|writing-style\.md|skills/report|doc-check\.py' \
  "$ROOT/AGENTS.md" "$ROOT/CLAUDE.md" "$ROOT/README.md" "$ROOT/extras.md" "$ROOT/shared" "$ROOT/skills"; then
  fail "仓库文档或 skill 内残留已废弃路径或旧命令引用"
fi
ok "统一图样式、PlantUML 预检与陈旧引用扫描通过"

cc_repo="$BASE/change check repo"
mkdir -p "$cc_repo"
cc_git() { git -C "$cc_repo" -c user.email=t@example.com -c user.name=t "$@"; }
cc_git init -q
cc_git symbolic-ref HEAD refs/heads/main
printf '{"dependencies": {"axios": "^0.27.2", "lodash": "^4.17.0"}}\n' > "$cc_repo/package.json"
printf 'syntax = "proto3";\nmessage Order {\n  int64 id = 1;\n  string name = 2;\n}\n' > "$cc_repo/api.proto"
printf 'CREATE TABLE dw.orders (\n  order_id BIGINT,\n  note STRING\n) PARTITIONED BY (dt STRING);\n' > "$cc_repo/t.sql"
printf 'client:\n  timeout_ms: 5000\n' > "$cc_repo/conf.yaml"
printf 'def f(a,b):\n    return a+b\n' > "$cc_repo/fmt.py"
cat > "$cc_repo/state.proto" <<'PROTO'
syntax = "proto3";
message Delivery {
  enum State { UNKNOWN = 0; READY = 1; }
}
PROTO
cc_git add -A
cc_git commit -qm base
sed 's/READY = 1/READY = 2/' "$cc_repo/state.proto" > "$BASE/renumber.proto"
cat "$BASE/renumber.proto" > "$cc_repo/state.proto"
if python3 "$ROOT/scripts/change-check.py" --repo "$cc_repo" --base main > "$BASE/enum.out" 2>&1; then
  fail "枚举改号应报不兼容"
fi
grep -Fq 'Delivery.State.READY 的编号 1 → 2' "$BASE/enum.out" || fail "应指出枚举名和前后编号"
cc_git show HEAD:state.proto | sed 's/READY = 1;/READY = 1; SENT = 2;/' > "$cc_repo/state.proto"
python3 "$ROOT/scripts/change-check.py" --repo "$cc_repo" --base main >/dev/null || fail "新增枚举值应通过"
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
grep -q 'SUPERPOWERS_DISABLE_TELEMETRY' "$ROOT/extras.md" || fail "extras 没有写遥测开关"
grep -q 'uv tool install specify-cli' "$ROOT/extras.md" || fail "extras 没有写已核实的 spec-kit 命令"
grep -q 'example-skills@anthropic-agent-skills' "$ROOT/extras.md" || fail "extras 没有写已核实的 webapp-testing 安装方式"
grep -q '没有会执行这些安装命令的脚本' "$ROOT/extras.md" || fail "extras 应写明不会自动安装"
if grep -n -E 'uv tool install|plugin install|git clone' "$ROOT/scripts/install.sh" "$ROOT/scripts/uninstall.sh" "$ROOT/scripts/lib.sh"; then
  fail "安装脚本不应自动拉取第三方内容"
fi
if grep -R -n -E '/Users/|/home/ubuntu' "$ROOT/templates" "$ROOT/skills" "$ROOT/shared"; then
  fail "模板含有某台机器的路径"
fi
ok "脚本、模板与路径检查通过"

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
assert_symlink "$home/.agents/skills/diagram" "$repo_phys/skills/diagram"
assert_symlink "$home/.agents/skills/lead" "$repo_phys/skills/lead"
assert_symlink "$home/.claude/skills/diagram" "$repo_phys/skills/diagram"
assert_symlink "$home/.claude/skills/lead" "$repo_phys/skills/lead"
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
[ ! -L "$home/.agents/skills/diagram" ] || fail "卸载后 skill 链接还应删除"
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
mkdir -p "$conflict/.codex" "$conflict/.claude" "$conflict/.agents/skills/diagram" "$conflict/.claude/skills/diagram"
printf 'USER RULES\n' > "$conflict/.codex/AGENTS.md"
printf 'USER CLAUDE\n' > "$conflict/.claude/CLAUDE.md"
printf 'USER SKILL\n' > "$conflict/.agents/skills/diagram/SKILL.md"
printf 'USER CLAUDE SKILL\n' > "$conflict/.claude/skills/diagram/SKILL.md"
fingerprint "$conflict" "$BASE/conflict-before"
expect_code 2 "$conflict" "$install"
fingerprint "$conflict" "$BASE/conflict-after"
assert_same_file "$BASE/conflict-before" "$BASE/conflict-after"
[ ! -L "$conflict/.agents/skills/diagram" ] || fail "有冲突时不应改写原有 skill 目录"
[ ! -e "$conflict/.agents/skills/lead" ] || fail "有冲突时不应先装上其他 skill"
[ ! -e "$conflict/.agent-kit" ] || fail "有冲突时不应写清单"
ok "已有规则和同名 skill 时整次安装都不修改"

expect_ok "$conflict" "$install" --backup-and-link --import-into-existing
assert_symlink "$conflict/.codex/AGENTS.md" "$shared"
assert_symlink "$conflict/.agents/skills/diagram" "$repo_phys/skills/diagram"
assert_symlink "$conflict/.claude/skills/diagram" "$repo_phys/skills/diagram"
[ "$(count_marker "$conflict/.claude/CLAUDE.md")" -eq 1 ] || fail "追加后应只有一个导入块"
grep -F -q 'USER CLAUDE' "$conflict/.claude/CLAUDE.md" || fail "追加时应保留原有 CLAUDE.md"
agents_bak=$(find "$conflict/.codex" -maxdepth 1 -name 'AGENTS.md.agent-kit-bak.*')
claude_bak=$(find "$conflict/.claude" -maxdepth 1 -name 'CLAUDE.md.agent-kit-bak.*')
options_bak=$(find "$conflict/.agents/agent-kit-backups" -maxdepth 1 -name 'diagram.agent-kit-bak.*')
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
[ -d "$conflict/.agents/skills/diagram" ] && [ ! -L "$conflict/.agents/skills/diagram" ] || fail "卸载没有恢复原来的 skill 目录"
cmp -s "$conflict/.agents/skills/diagram/SKILL.md" <(printf 'USER SKILL\n') || fail "恢复的 skill 内容不对"
[ -f "$claude_bak" ] || fail "追加导入的备份副本应保留给用户确认"
ok "卸载恢复被移走的原配置，并保留追加前的副本"

relink_home="$BASE/relink home"
old_rules="$BASE/old marked/AGENTS.md"
mkdir -p "$(dirname "$old_rules")" "$relink_home/.codex" "$relink_home/.agents/skills/diagram"
cp "$shared" "$old_rules"
ln -s "$old_rules" "$relink_home/.codex/AGENTS.md"
printf 'block-relink\n' > "$relink_home/.agents/skills/diagram/SKILL.md"
expect_code 2 "$relink_home" "$install" --relink
[ "$(readlink "$relink_home/.codex/AGENTS.md")" = "$old_rules" ] || fail "--relink 在其他冲突未解时不应先改链接"
[ ! -e "$relink_home/.claude" ] || fail "--relink 遇冲突时不应创建其他文件"
ok "还有其他冲突时，即使带了 --relink 也不会先改已有链接"

rm -rf "$relink_home/.agents/skills/diagram"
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
assert_symlink "$retire_home/.agents/skills/diagram" "$repo_phys/skills/diagram"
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
assert_symlink "$renamed_home/.agents/skills/diagram" "$repo_phys/skills/diagram"
ok "退役的旧 skill 链接会被移除"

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
assert_symlink "$user_plan/.agents/skills/diagram" "$repo_phys/skills/diagram"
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
mkdir -p "$blocked/.agents/skills/diagram" "$blocked/.claude" "$blocked/.codex"
printf 'BLOCK\n' > "$blocked/.agents/skills/diagram/SKILL.md"
ln -s "$repo_phys/skills/plan" "$blocked/.agents/skills/plan"
expect_code 2 "$blocked" "$install"
[ -L "$blocked/.agents/skills/plan" ] || fail "有冲突时不应先删掉旧 plan 链接"
cmp -s "$blocked/.agents/skills/diagram/SKILL.md" <(printf 'BLOCK\n') || fail "冲突时改动了用户的 diagram"
ok "存在其他冲突时，旧 plan 链接也不动"

legacy_plan="$BASE/legacy plan home"
mkdir -p "$legacy_plan/.codex/skills"
ln -s "$repo_phys/skills/plan" "$legacy_plan/.codex/skills/plan"
expect_ok "$legacy_plan" "$install"
[ ! -e "$legacy_plan/.codex/skills/plan" ] && [ ! -L "$legacy_plan/.codex/skills/plan" ] || fail "未加 legacy 参数也应移除本工具的旧 plan 链接"
[ ! -e "$legacy_plan/.codex/skills/diagram" ] || fail "未加 legacy 参数不应安装其他旧路径 skill"
assert_symlink "$legacy_plan/.agents/skills/diagram" "$repo_phys/skills/diagram"
ok "旧 Codex skills 目录里的 plan 链接会被移除，其他 skill 不跟着装进去"

skip_home="$BASE/skip codex home"
mkdir -p "$skip_home/.codex"
printf 'MY RULES\n' > "$skip_home/.codex/AGENTS.md"
expect_ok "$skip_home" "$install" --skip-codex-rules
cmp -s "$skip_home/.codex/AGENTS.md" <(printf 'MY RULES\n') || fail "--skip-codex-rules 不应改动 Codex 的 AGENTS.md"
[ -f "$skip_home/.agent-kit/manifest" ] || fail "--skip-codex-rules 时也应写好安装清单"
assert_symlink "$skip_home/.agents/skills/diagram" "$repo_phys/skills/diagram"
expect_ok "$skip_home" "$uninstall"
cmp -s "$skip_home/.codex/AGENTS.md" <(printf 'MY RULES\n') || fail "卸载不应改动用户自己的 Codex AGENTS.md"
ok "--skip-codex-rules 不碰用户自己的 Codex 规则"

cursor_home="$BASE/cursor home"
mkdir -p "$cursor_home"
expect_ok "$cursor_home" "$install" --cursor-skills
assert_symlink "$cursor_home/.cursor/skills/diagram" "$repo_phys/skills/diagram"
assert_symlink "$cursor_home/.agents/skills/diagram" "$repo_phys/skills/diagram"
expect_ok "$cursor_home" "$install"
grep -qF "$cursor_home/.cursor/skills/diagram" "$cursor_home/.agent-kit/manifest" || fail "不带参数重装不应丢掉 Cursor 链接的记录"
expect_ok "$cursor_home" "$uninstall"
[ ! -e "$cursor_home/.cursor/skills/diagram" ] || fail "卸载应删除 Cursor skill 链接"
ok "只有 --cursor-skills 才写入 ~/.cursor/skills"

cursor_keep="$BASE/cursor keep"
mkdir -p "$cursor_keep/.cursor/skills/diagram"
printf 'CURSOR USER\n' > "$cursor_keep/.cursor/skills/diagram/SKILL.md"
expect_code 2 "$cursor_keep" "$install" --cursor-skills
cmp -s "$cursor_keep/.cursor/skills/diagram/SKILL.md" <(printf 'CURSOR USER\n') || fail "Cursor 同名 skill 被覆盖"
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
[ -x "$hooks_proj/.claude/hooks/stop-release.sh" ] || fail "应复制可执行的 stop-release hook"
[ -x "$hooks_proj/.codex/hooks/stop-release.sh" ] || fail "应复制 Codex 的 stop-release hook"
[ -f "$hooks_proj/.agent-kit/release.fragment.json" ] || fail "应复制收尾 hook 片段"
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
assert_symlink "$legacy_home/.codex/skills/diagram" "$repo_phys/skills/diagram"
assert_symlink "$legacy_home/.agents/skills/diagram" "$repo_phys/skills/diagram"
cmp -s "$legacy_home/.codex/skills/.system/keep" <(printf 'system-skill\n') || fail "旧目录安装影响了 .system"
expect_ok "$legacy_home" "$uninstall"
[ ! -e "$legacy_home/.codex/skills/diagram" ] || fail "卸载应删除旧路径上的 skill 链接"
cmp -s "$legacy_home/.codex/skills/.system/keep" <(printf 'system-skill\n') || fail "卸载影响了 .system"
ok "旧 Codex skills 路径只有显式参数才写，并且不碰 .system"

fingerprint "$repo_phys" "$BASE/repo-after"
assert_same_file "$BASE/repo-before" "$BASE/repo-after"
ok "安装和卸载都没有改仓库里的规则和 skill"

assert_real_untouched
ok "全部临时 HOME 测试完成，环境变量 HOME 指向的目录未变化"
bash "$ROOT/tests/test-stop-release.sh"
bash "$ROOT/tests/test-local-desktop.sh"
bash "$ROOT/tests/test-contract-check.sh"
