#!/usr/bin/env bash
# 候选 skill 的准入：目录检查前后对比，并跑（或跳过）work 行为评测。
# 默认不改清单。--apply 才把候选写入 externals.json 和目录快照。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
DRY=0
APPLY=0
SKILL_PATH=""
REPO_PATH=""
MANIFEST=""
CHECK_ROOT=""
SOURCE=""
SKILL=""

usage() {
  cat <<'EOF'
用法：scripts/intake.sh [选项] <source-id> <skill-name>

选项：
  --path <dir>         候选 skill 目录（内含 SKILL.md）
  --repo-path <path>   该 skill 在源仓库内的路径。--apply 时必填
  --root <dir>         检查用的仓库根。默认是本仓库
  --manifest <file>    externals.json 路径。默认是 <root>/externals.json
  --dry-run            不修改清单，行为评测只打印题号
  --apply              目录检查通过后把候选写入清单和快照
  -h, --help           显示帮助

不带 --apply 时只打印前后目录预算和行为评测，不改文件。
EOF
}

die() {
  printf '错误：%s\n' "$1" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY=1
      shift
      ;;
    --apply)
      APPLY=1
      shift
      ;;
    --path)
      [ $# -ge 2 ] || die "--path 需要目录"
      SKILL_PATH=$2
      shift 2
      ;;
    --repo-path)
      [ $# -ge 2 ] || die "--repo-path 需要路径"
      REPO_PATH=$2
      shift 2
      ;;
    --root)
      [ $# -ge 2 ] || die "--root 需要目录"
      CHECK_ROOT=$2
      shift 2
      ;;
    --manifest)
      [ $# -ge 2 ] || die "--manifest 需要文件"
      MANIFEST=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      die "未知参数：$1"
      ;;
    *)
      if [ -z "$SOURCE" ]; then
        SOURCE=$1
      elif [ -z "$SKILL" ]; then
        SKILL=$1
      else
        die "多余参数：$1"
      fi
      shift
      ;;
  esac
done

[ -n "$SOURCE" ] && [ -n "$SKILL" ] || die "需要 <source-id> <skill-name>"
if [ "$DRY" -eq 1 ] && [ "$APPLY" -eq 1 ]; then
  die "--dry-run 与 --apply 不能同时使用"
fi
if [ -z "$CHECK_ROOT" ]; then
  CHECK_ROOT=$ROOT
fi
if [ -z "$MANIFEST" ]; then
  MANIFEST=$CHECK_ROOT/externals.json
fi
if [ -z "$SKILL_PATH" ]; then
  die "需要 --path 指向候选 skill 目录"
fi
if [ ! -f "$SKILL_PATH/SKILL.md" ]; then
  printf '错误：候选目录没有 SKILL.md：%s\n' "$SKILL_PATH" >&2
  exit 1
fi

before=$(mktemp)
after=$(mktemp)
trap 'rm -f "$before" "$after"' EXIT

set +e
python3 "$ROOT/scripts/check-skills.py" --root "$CHECK_ROOT" --manifest "$MANIFEST" >"$before"
before_status=$?
python3 "$ROOT/scripts/check-skills.py" --root "$CHECK_ROOT" --manifest "$MANIFEST" \
  --candidate "$SKILL_PATH" --candidate-source "$SOURCE" --candidate-name "$SKILL" >"$after"
after_status=$?
set -e

printf '%s\n' "[before]"
cat "$before"
printf '%s\n' "[after]"
cat "$after"

python3 - "$before" "$after" <<'PY'
import sys

def summaries(path):
    found = {}
    for line in open(path, encoding="utf-8"):
        if not line.startswith("SUMMARY "):
            continue
        fields = {}
        for part in line.split()[1:]:
            if "=" not in part:
                continue
            key, value = part.split("=", 1)
            fields[key] = value
        found[fields.get("host", "")] = fields
    return found

before_sum = summaries(sys.argv[1])
after_sum = summaries(sys.argv[2])
hosts = ["codex", "claude", "gemini", "all-installed"]
for host in hosts:
    if host not in before_sum and host not in after_sum:
        continue
    left = before_sum.get(host, {})
    right = after_sum.get(host, {})
    print(
        "[compare] host=%s before_effective=%s after_effective=%s before_status=%s after_status=%s"
        % (
            host,
            left.get("effective", "-"),
            right.get("effective", "-"),
            left.get("status", "-"),
            right.get("status", "-"),
        )
    )
PY

printf '%s\n' "[evals]"
if [ "$DRY" -eq 1 ]; then
  "$ROOT/scripts/run-work-evals.sh" --dry-run
  printf '%s\n' "行为评测 dry-run 只列出题目。前后分数要在设置 AGENT_KIT_EVAL_CMD 且不带 --dry-run 时才有。"
elif [ "$before_status" -eq 0 ] && [ "$after_status" -eq 0 ]; then
  printf '%s\n' "评测阶段=before"
  INTAKE_PHASE=before "$ROOT/scripts/run-work-evals.sh"
  printf '%s\n' "评测阶段=after"
  INTAKE_PHASE=after "$ROOT/scripts/run-work-evals.sh"
else
  printf '%s\n' "目录检查未通过，跳过行为评测。"
fi

if [ "$before_status" -ne 0 ] || [ "$after_status" -ne 0 ]; then
  printf '%s\n' "目录检查未通过，不修改清单。" >&2
  exit 1
fi

if [ "$APPLY" -ne 1 ]; then
  printf '%s\n' "[apply] 未修改清单。确认后加 --apply --repo-path <源内路径>。"
  exit 0
fi

if [ -z "$REPO_PATH" ]; then
  die "--apply 需要 --repo-path，写明该 skill 在源仓库内的路径"
fi

python3 - "$ROOT/scripts" "$MANIFEST" "$SOURCE" "$SKILL" "$REPO_PATH" "$CHECK_ROOT/catalog/upstream-frontmatter.json" "$SKILL_PATH" <<'PY'
import json
import sys
from pathlib import Path

scripts_dir, manifest_path, source_id, skill_name, repo_path, snapshot_path, skill_dir = sys.argv[1:]
sys.path.insert(0, scripts_dir)
import skilllib

manifest_file = Path(manifest_path)
data = json.loads(manifest_file.read_text(encoding="utf-8"))
source = None
for item in data.get("sources") or []:
    if item.get("id") == source_id:
        source = item
        break
if source is None:
    raise SystemExit("清单里没有源 %s" % source_id)
skills = source.setdefault("skills", [])
for item in skills:
    if item.get("name") == skill_name:
        print("[apply] %s 已在 %s 中，未重复写入" % (skill_name, source_id))
        raise SystemExit(0)
skills.append({"name": skill_name, "path": repo_path})
manifest_file.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

snapshot_file = Path(snapshot_path)
snapshot = {"version": 1, "sources": {}}
if snapshot_file.is_file():
    snapshot = json.loads(snapshot_file.read_text(encoding="utf-8"))
record = skilllib.read_skill_dir(Path(skill_dir))
bucket = snapshot.setdefault("sources", {}).setdefault(
    source_id,
    {"commit": source.get("commit"), "skills": {}},
)
bucket.setdefault("skills", {})[skill_name] = {
    "path": repo_path,
    "description": record["description"],
    "disable_model_invocation": record["disable_model_invocation"],
    "allow_implicit_invocation": record["allow_implicit_invocation"],
    "frontmatter_name": record["name"],
}
if source.get("commit") and not bucket.get("commit"):
    bucket["commit"] = source.get("commit")
snapshot_file.parent.mkdir(parents=True, exist_ok=True)
snapshot_file.write_text(json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print("[apply] 已写入 %s 和 %s" % (manifest_file, snapshot_file))
PY
