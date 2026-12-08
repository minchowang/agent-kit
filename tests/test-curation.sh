#!/usr/bin/env bash
# 策展层：固定提交、目录预算、同名冲突、可选组和准入脚本。只用临时目录。
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/agent-kit-curation.XXXXXX")
trap 'rm -rf "$BASE"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'OK: %s\n' "$*"
}

git_id() {
  local repo=$1
  shift
  git -C "$repo" -c user.email=t@example.com -c user.name=t "$@"
}

python3 "$ROOT/scripts/check-skills.py" >"$BASE/catalog.out"
grep -q 'SUMMARY host=codex upstream=3774 effective=3131 budget=5400 status=ok invocables=16' "$BASE/catalog.out" || fail "Codex 目录预算与预期不符"
grep -q 'SUMMARY host=all-installed upstream=7760 effective=7117' "$BASE/catalog.out" || fail "全部 skill 的字符数与预期不符"
grep -q 'OVERRIDE name=plannotator upstream_description_chars=488 effective_description_chars=256' "$BASE/catalog.out" || fail "plannotator 覆盖长度不对"
grep -q 'OVERRIDE name=doc-coauthoring upstream_description_chars=428 effective_description_chars=207' "$BASE/catalog.out" || fail "doc-coauthoring 覆盖长度不对"
grep -q 'OVERRIDE name=code-review upstream_description_chars=417 effective_description_chars=227' "$BASE/catalog.out" || fail "code-review 覆盖长度不对"
if grep -q '^FAIL ' "$BASE/catalog.out"; then
  fail "默认目录检查不应失败"
fi
if grep -q '^WARN ' "$BASE/catalog.out"; then
  fail "当前描述没有达到 Jaccard 阈值，不应警告"
fi
ok "默认安装的目录预算、三处描述覆盖和同名登记通过"

python3 - "$ROOT" <<'PY'
import importlib.util
import sys
from pathlib import Path

root = Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("sync_externals", root / "scripts" / "sync-externals.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
assert mod.wants_blobless_filter(["pstack"], False, False) is False
assert mod.wants_blobless_filter(["pstack"], False, True) is True
assert mod.wants_blobless_filter(["pstack"], True, False) is True
assert mod.wants_blobless_filter([], True, True) is False
plain = mod.build_fetch_cmd("/tmp/cache", "abc", False)
filtered = mod.build_fetch_cmd("/tmp/cache", "abc", True)
assert "--filter=blob:none" not in plain
assert plain[-2:] == ["origin", "abc"]
assert "--filter=blob:none" in filtered
assert filtered[-2:] == ["origin", "abc"]
PY
ok "git < 2.22 时不会自动加 --filter=blob:none，显式 blobless 仍会加"

up="$BASE/pin-src"
cache="$BASE/pin-cache"
target="$BASE/pin-target"
mkdir -p "$up/skills/hello" "$cache" "$target"
git_id "$up" init -q
git_id "$up" symbolic-ref HEAD refs/heads/main
git_id "$up" config uploadpack.allowReachableSHA1InWant true
git_id "$up" config uploadpack.allowAnySHA1InWant true
printf -- '---\nname: hello\ndescription: v1 description here\n---\n# v1\n' > "$up/skills/hello/SKILL.md"
git_id "$up" add -A
git_id "$up" commit -qm v1
sha_v1=$(git -C "$up" rev-parse HEAD)
printf -- '---\nname: hello\ndescription: v2 description here\n---\n# v2\n' > "$up/skills/hello/SKILL.md"
git_id "$up" add -A
git_id "$up" commit -qm v2
sha_v2=$(git -C "$up" rev-parse HEAD)
cat > "$BASE/pin.json" <<JSON
{
  "version": 1,
  "cache_dir": "$cache",
  "target_skills_dir": "$target",
  "sources": [
    {
      "id": "demo-pin",
      "repo": "file://$up",
      "ref": "main",
      "commit": "$sha_v1",
      "sparse_subdirs": ["skills/hello"],
      "skills": [{"name": "hello", "path": "skills/hello"}]
    }
  ]
}
JSON
python3 "$ROOT/scripts/sync-externals.py" --manifest "$BASE/pin.json" --link >"$BASE/pin-sync.txt"
[ "$(git -C "$cache/demo-pin" rev-parse HEAD)" = "$sha_v1" ] || fail "固定提交的同步跟到了更新的 main"
grep -q '# v1' "$target/hello/SKILL.md" || fail "固定提交应检出 v1"
if grep -q '\[UPDATED\]' "$BASE/pin-sync.txt"; then
  fail "停在 pin 上不应报告 UPDATED"
fi
python3 "$ROOT/scripts/sync-externals.py" --manifest "$BASE/pin.json" --link >"$BASE/pin-again.txt"
[ "$(git -C "$cache/demo-pin" rev-parse HEAD)" = "$sha_v1" ] || fail "再次同步不应离开 pin"
python3 "$ROOT/scripts/sync-externals.py" --manifest "$BASE/pin.json" --bump demo-pin >"$BASE/pin-bump.txt"
[ "$(git -C "$cache/demo-pin" rev-parse HEAD)" = "$sha_v2" ] || fail "--bump 没有切到 ref 尖端"
grep -q '\[BUMP\] demo-pin' "$BASE/pin-bump.txt" || fail "--bump 没有打印变更摘要"
grep -q 'skills/hello/SKILL.md' "$BASE/pin-bump.txt" || fail "--bump 没有列出 skill 文件"
python3 - "$BASE/pin.json" "$sha_v2" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
assert data["sources"][0]["commit"] == sys.argv[2]
assert data["sources"][0]["ref"] == "main"
PY
printf -- '---\nname: hello\ndescription: v3 description here\n---\n# v3\n' > "$up/skills/hello/SKILL.md"
git_id "$up" add -A
git_id "$up" commit -qm v3
python3 "$ROOT/scripts/sync-externals.py" --manifest "$BASE/pin.json" --link >/dev/null
[ "$(git -C "$cache/demo-pin" rev-parse HEAD)" = "$sha_v2" ] || fail "bump 之后的同步又跟上了 main"
grep -q '# v2' "$target/hello/SKILL.md" || fail "bump 之后的同步应保持 v2"
ok "在线同步停在 pin，--bump 才打印 diff 并改 pin"

overlay_src="$BASE/overlay-src/skills/demo"
mkdir -p "$overlay_src/agents" "$BASE/overlay-cache" "$BASE/overlay-target"
printf -- '---\nname: demo\ndescription: this upstream description stays on disk\n---\n# body\n' > "$overlay_src/SKILL.md"
printf -- 'interface:\n  display_name: "Demo"\npolicy:\n  allow_implicit_invocation: true\n' > "$overlay_src/agents/openai.yaml"
cat > "$BASE/overlay.json" <<JSON
{
  "version": 1,
  "cache_dir": "$BASE/overlay-cache",
  "target_skills_dir": "$BASE/overlay-target",
  "sources": [
    {
      "id": "demo-overlay",
      "repo": "https://example.invalid/owner/demo.git",
      "ref": "main",
      "skills": [
        {
          "name": "demo",
          "path": "skills/demo",
          "description_override": "short kit description",
          "manual_only": true
        }
      ]
    }
  ]
}
JSON
python3 "$ROOT/scripts/sync-externals.py" --manifest "$BASE/overlay.json" --source demo-overlay --local-repo "$BASE/overlay-src" --target "$BASE/overlay-target" --link >/dev/null
grep -q 'this upstream description stays on disk' "$overlay_src/SKILL.md" || fail "覆盖层改写了上游 SKILL.md"
grep -q 'allow_implicit_invocation: true' "$overlay_src/agents/openai.yaml" || fail "覆盖层改写了上游 openai.yaml"
python3 - "$ROOT" "$BASE/overlay-target/demo" <<'PY'
import importlib.util
import sys
from pathlib import Path
root = Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("skilllib", root / "scripts" / "skilllib.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
rec = mod.read_skill_dir(Path(sys.argv[2]))
assert rec["description"] == "short kit description", rec
assert rec["disable_model_invocation"] is True
assert rec["allow_implicit_invocation"] is False
PY
ok "描述覆盖和 manual_only 写在 kit 目录，上游文件保持原样"

fixture="$BASE/fixture"
mkdir -p "$fixture/catalog" "$fixture/skills" "$fixture/groups/life"
cat > "$fixture/catalog/budgets.json" <<'JSON'
{
  "jaccard_threshold": 0.5,
  "hosts": {
    "codex": {"budget": 5400, "exclude_disable_model_invocation": true, "exclude_allow_implicit_false": true},
    "claude": {"budget": null, "exclude_disable_model_invocation": true, "exclude_allow_implicit_false": false},
    "gemini": {"budget": null, "exclude_disable_model_invocation": true, "exclude_allow_implicit_false": false}
  }
}
JSON
printf '%s\n' '# none' > "$fixture/catalog/overlap-allow.txt"
cat > "$fixture/externals.json" <<'JSON'
{
  "version": 1,
  "cache_dir": "/tmp/unused-curation-cache",
  "target_skills_dir": "/tmp/unused-curation-target",
  "sources": [
    {
      "id": "alpha",
      "repo": "https://example.invalid/alpha.git",
      "ref": "main",
      "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "skills": [
        {"name": "review-notes", "path": "skills/review-notes"}
      ]
    }
  ],
  "name_collisions": [
    {
      "name": "teach",
      "present_in": {"alpha": "skills/teach", "beta": "skills/teach"},
      "selected": null,
      "note": "fixture"
    }
  ]
}
JSON
# beta is not a real source; collision validation requires present_in sources to exist.
# Use alpha and a second declared source that does not select teach.
python3 - "$fixture/externals.json" <<'PY'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["sources"].append({
    "id": "beta",
    "repo": "https://example.invalid/beta.git",
    "ref": "main",
    "commit": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    "skills": [{"name": "other-beta", "path": "skills/other-beta"}],
})
json.dump(data, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
PY
cat > "$fixture/catalog/upstream-frontmatter.json" <<'JSON'
{
  "version": 1,
  "sources": {
    "alpha": {
      "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "skills": {
        "review-notes": {
          "path": "skills/review-notes",
          "description": "Review the notes for the release and write the summary for readers.",
          "disable_model_invocation": false,
          "allow_implicit_invocation": null,
          "frontmatter_name": "review-notes"
        }
      }
    },
    "beta": {
      "commit": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
      "skills": {
        "other-beta": {
          "path": "skills/other-beta",
          "description": "Count beans in the warehouse report.",
          "disable_model_invocation": true,
          "allow_implicit_invocation": false,
          "frontmatter_name": "other-beta"
        }
      }
    }
  }
}
JSON
python3 "$ROOT/scripts/check-skills.py" --root "$fixture" >/dev/null || fail "小清单的目录检查应通过"

python3 - "$fixture" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
data = json.loads((root / "externals.json").read_text(encoding="utf-8"))
data["sources"][1]["skills"].append({"name": "review-notes", "path": "skills/review-notes"})
snap = json.loads((root / "catalog" / "upstream-frontmatter.json").read_text(encoding="utf-8"))
snap["sources"]["beta"]["skills"]["review-notes"] = {
    "path": "skills/review-notes",
    "description": "Review the notes again.",
    "disable_model_invocation": False,
    "allow_implicit_invocation": None,
    "frontmatter_name": "review-notes",
}
dup = root / "dup.json"
snap_path = root / "dup-snap.json"
dup.write_text(json.dumps(data), encoding="utf-8")
snap_path.write_text(json.dumps(snap), encoding="utf-8")
PY
if python3 "$ROOT/scripts/check-skills.py" --root "$fixture" --manifest "$fixture/dup.json" --snapshot "$fixture/dup-snap.json" >"$BASE/dup.out"; then
  fail "同名 skill 应失败"
fi
grep -q 'duplicate skill name review-notes' "$BASE/dup.out" || fail "同名失败信息应点出 review-notes"

python3 - "$fixture/externals.json" <<'PY'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["sources"][0]["skills"].append({"name": "teach", "path": "skills/teach"})
json.dump(data, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
snap_path = path.replace("externals.json", "catalog/upstream-frontmatter.json")
snap = json.load(open(snap_path, encoding="utf-8"))
snap["sources"]["alpha"]["skills"]["teach"] = {
    "path": "skills/teach",
    "description": "Teach a concept over several sessions in this workspace.",
    "disable_model_invocation": True,
    "allow_implicit_invocation": False,
    "frontmatter_name": "teach",
}
json.dump(snap, open(snap_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
PY
if python3 "$ROOT/scripts/check-skills.py" --root "$fixture" >"$BASE/collision.out"; then
  fail "未登记为入选的同名 skill 应失败"
fi
grep -q 'name collision teach' "$BASE/collision.out" || fail "应指出 teach 的同名登记不一致"
ok "同名 skill 和 name_collisions 不一致都会失败"

similar="$BASE/similar"
mkdir -p "$similar/catalog"
python3 - "$fixture/catalog/budgets.json" "$similar/catalog/budgets.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
data["hosts"]["codex"]["budget"] = 5400
json.dump(data, open(sys.argv[2], "w", encoding="utf-8"), indent=2)
PY
printf '%s\n' '# none' > "$similar/catalog/overlap-allow.txt"
cat > "$similar/externals.json" <<'JSON'
{
  "version": 1,
  "cache_dir": "/tmp/unused-similar-cache",
  "target_skills_dir": "/tmp/unused-similar-target",
  "sources": [
    {
      "id": "alpha",
      "repo": "https://example.invalid/alpha.git",
      "ref": "main",
      "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "skills": [
        {"name": "review-alpha", "path": "skills/review-alpha"},
        {"name": "review-beta", "path": "skills/review-beta"}
      ]
    }
  ]
}
JSON
cat > "$similar/catalog/upstream-frontmatter.json" <<'JSON'
{
  "version": 1,
  "sources": {
    "alpha": {
      "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "skills": {
        "review-alpha": {
          "path": "skills/review-alpha",
          "description": "Review the release notes for readers and write a clear summary of the changes.",
          "disable_model_invocation": false,
          "allow_implicit_invocation": null,
          "frontmatter_name": "review-alpha"
        },
        "review-beta": {
          "path": "skills/review-beta",
          "description": "Review the release notes for readers and write a clear summary of the changes today.",
          "disable_model_invocation": false,
          "allow_implicit_invocation": null,
          "frontmatter_name": "review-beta"
        }
      }
    }
  }
}
JSON
python3 "$ROOT/scripts/check-skills.py" --root "$similar" >"$BASE/similar.out" || fail "相似描述默认只警告，不应失败"
grep -q 'WARN similar review-alpha ~ review-beta' "$BASE/similar.out" || fail "应警告高度相似的描述"
if python3 "$ROOT/scripts/check-skills.py" --root "$similar" --strict >"$BASE/similar-strict.out"; then
  fail "--strict 应因相似描述失败"
fi
printf '%s\n' 'review-beta review-alpha' >> "$similar/catalog/overlap-allow.txt"
python3 "$ROOT/scripts/check-skills.py" --root "$similar" --strict >"$BASE/similar-allow.out" || fail "允许名单中的相似对不应失败"
if grep -q 'WARN similar' "$BASE/similar-allow.out"; then
  fail "允许名单应消掉这对警告"
fi
ok "相似描述会警告，允许名单和 --strict 行为正确"

over="$BASE/over"
mkdir -p "$over/catalog"
printf '%s\n' '{"jaccard_threshold": 0.5, "hosts": {"codex": {"budget": 40, "exclude_disable_model_invocation": true, "exclude_allow_implicit_false": true}}}' > "$over/catalog/budgets.json"
printf '%s\n' '# none' > "$over/catalog/overlap-allow.txt"
cat > "$over/externals.json" <<'JSON'
{
  "version": 1,
  "cache_dir": "/tmp/unused-over-cache",
  "target_skills_dir": "/tmp/unused-over-target",
  "sources": [
    {
      "id": "alpha",
      "repo": "https://example.invalid/alpha.git",
      "ref": "main",
      "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "skills": [{"name": "long-skill", "path": "skills/long-skill"}]
    }
  ]
}
JSON
cat > "$over/catalog/upstream-frontmatter.json" <<'JSON'
{
  "version": 1,
  "sources": {
    "alpha": {
      "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "skills": {
        "long-skill": {
          "path": "skills/long-skill",
          "description": "This description is intentionally long enough to exceed the tiny test budget.",
          "disable_model_invocation": false,
          "allow_implicit_invocation": null,
          "frontmatter_name": "long-skill"
        }
      }
    }
  }
}
JSON
if python3 "$ROOT/scripts/check-skills.py" --root "$over" >"$BASE/over.out"; then
  fail "超过 Codex 预算应失败"
fi
grep -q 'catalog is ' "$BASE/over.out" || fail "应写出超出的预算"
python3 - "$over/catalog/upstream-frontmatter.json" <<'PY'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["sources"]["alpha"]["skills"]["long-skill"]["disable_model_invocation"] = True
json.dump(data, open(path, "w", encoding="utf-8"))
PY
python3 "$ROOT/scripts/check-skills.py" --root "$over" >/dev/null || fail "manual-only skill 不应计入 Codex 预算"
ok "Codex 预算会拦住可自动调用的超长目录，并跳过 manual-only"

scan_root="$BASE/scan"
mkdir -p "$scan_root/cache/alpha/skills/teach" "$scan_root/cache/beta/skills/teach" "$scan_root/catalog"
printf -- '---\nname: teach\ndescription: alpha teach\n---\n' > "$scan_root/cache/alpha/skills/teach/SKILL.md"
printf -- '---\nname: teach\ndescription: beta teach\n---\n' > "$scan_root/cache/beta/skills/teach/SKILL.md"
printf '%s\n' '{"jaccard_threshold": 0.9, "hosts": {"codex": {"budget": 5400, "exclude_disable_model_invocation": true, "exclude_allow_implicit_false": true}}}' > "$scan_root/catalog/budgets.json"
printf '%s\n' '# none' > "$scan_root/catalog/overlap-allow.txt"
cat > "$scan_root/externals.json" <<JSON
{
  "version": 1,
  "cache_dir": "$scan_root/cache",
  "target_skills_dir": "$scan_root/target",
  "sources": [
    {"id": "alpha", "repo": "https://example.invalid/alpha.git", "ref": "main", "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "skills": []},
    {"id": "beta", "repo": "https://example.invalid/beta.git", "ref": "main", "commit": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "skills": []}
  ]
}
JSON
printf '%s\n' '{"version":1,"sources":{"alpha":{"commit":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","skills":{}},"beta":{"commit":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","skills":{}}}}' > "$scan_root/catalog/upstream-frontmatter.json"
if python3 "$ROOT/scripts/check-skills.py" --root "$scan_root" --scan-cache >"$BASE/scan.out"; then
  fail "缓存里未登记的同名 skill 应失败"
fi
grep -q 'cached skills named teach' "$BASE/scan.out" || fail "扫描应指出 teach"
python3 - "$scan_root/externals.json" <<'PY'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["name_collisions"] = [{
    "name": "teach",
    "present_in": {"alpha": "skills/teach", "beta": "skills/teach"},
    "selected": None,
    "note": "scan fixture",
}]
json.dump(data, open(path, "w", encoding="utf-8"))
PY
python3 "$ROOT/scripts/check-skills.py" --root "$scan_root" --scan-cache >/dev/null || fail "已登记的缓存同名不应失败"
ok "本地缓存扫描能发现未登记的跨源同名"

life_proj="$BASE/life project"
life_out=$("$ROOT/scripts/setup-project.sh" --project "$life_proj" --only diagram --group life)
printf '%s\n' "$life_out" | grep -q '可选组 life' || fail "--group life 应说明正在处理 life 组"
printf '%s\n' "$life_out" | grep -q '\[empty\] life' || fail "空的 life 组应说明没有可安装 skill"
[ -L "$life_proj/.agents/skills/diagram" ] || fail "life 组测试仍应装上 diagram"
[ ! -e "$life_proj/.agents/skills/life" ] || fail "空组不应留下名为 life 的 skill"
plain_out=$("$ROOT/scripts/setup-project.sh" --project "$BASE/plain-group" --only diagram)
if printf '%s\n' "$plain_out" | grep -q '可选组'; then
  fail "默认安装不应处理 life 组"
fi
if "$ROOT/scripts/setup-project.sh" --project "$BASE/bad-group" --only diagram --group missing-group >/dev/null 2>"$BASE/bad-group.err"; then
  fail "未知组应失败"
fi
grep -q '没有这个 skill 组' "$BASE/bad-group.err" || fail "未知组的错误信息应点出组名"
ok "life 组默认关闭，显式 --group 才安装，空组不会占目录"

candidate="$BASE/candidate-skill"
mkdir -p "$candidate"
printf -- '---\nname: extra-notes\ndescription: Collect personal reading notes.\ndisable-model-invocation: true\n---\n# extra\n' > "$candidate/SKILL.md"
# Reset the collision fixture's manifest: the teach mutation above changed fixture.
# Rebuild a clean intake root from the similar pattern instead.
intake="$BASE/intake-root"
mkdir -p "$intake/catalog"
cp "$similar/catalog/budgets.json" "$intake/catalog/budgets.json"
# Raise the fixture budget so the existing skills fit; similar uses 80 which still fits two short skills.
python3 - "$intake/catalog/budgets.json" <<'PY'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["hosts"]["codex"]["budget"] = 5400
json.dump(data, open(path, "w", encoding="utf-8"), indent=2)
PY
printf '%s\n' '# none' > "$intake/catalog/overlap-allow.txt"
cp "$similar/externals.json" "$intake/externals.json"
cp "$similar/catalog/upstream-frontmatter.json" "$intake/catalog/upstream-frontmatter.json"
before_sum=$(cksum "$intake/externals.json")
"$ROOT/scripts/intake.sh" --dry-run --root "$intake" --path "$candidate" --repo-path skills/extra-notes alpha extra-notes >"$BASE/intake-dry.txt"
[ "$(cksum "$intake/externals.json")" = "$before_sum" ] || fail "--dry-run 不应修改清单"
grep -q '\[compare\] host=codex' "$BASE/intake-dry.txt" || fail "准入应打印前后预算"
grep -q 'dry-run: 不调用 agent CLI' "$BASE/intake-dry.txt" || fail "dry-run 应说明不调用 agent"
for id in W01 W02 W03 W04 W05 W06 W07 W08; do
  grep -q "^$id$" "$BASE/intake-dry.txt" || fail "dry-run 应列出 $id"
done
grep -q '\[apply\] 未修改清单' "$BASE/intake-dry.txt" || fail "dry-run 应说明未改清单"
"$ROOT/scripts/intake.sh" --root "$intake" --path "$candidate" --repo-path skills/extra-notes alpha extra-notes >"$BASE/intake-skip.txt"
grep -q '跳过行为评测：未找到本地 agent CLI' "$BASE/intake-skip.txt" || fail "没有 agent CLI 时应跳过评测并说明"
[ "$(cksum "$intake/externals.json")" = "$before_sum" ] || fail "未加 --apply 时不应修改清单"
eval_log="$BASE/eval-log.txt"
: > "$eval_log"
AGENT_KIT_EVAL_CMD='printf "%s\n" "$INTAKE_PHASE" >> "'"$eval_log"'"' \
  "$ROOT/scripts/intake.sh" --root "$intake" --path "$candidate" --repo-path skills/extra-notes alpha extra-notes >"$BASE/intake-cmd.txt"
grep -q '^before$' "$eval_log" || fail "评测命令应在 before 阶段运行"
grep -q '^after$' "$eval_log" || fail "评测命令应在 after 阶段运行"
"$ROOT/scripts/intake.sh" --apply --root "$intake" --path "$candidate" --repo-path skills/extra-notes alpha extra-notes >"$BASE/intake-apply.txt"
grep -q '已写入' "$BASE/intake-apply.txt" || fail "--apply 应写入清单"
python3 - "$intake/externals.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
names = [item["name"] for item in data["sources"][0]["skills"]]
assert "extra-notes" in names, names
PY
python3 "$ROOT/scripts/check-skills.py" --root "$intake" >/dev/null || fail "写入后的清单应能通过目录检查"
dup_candidate="$BASE/dup-candidate"
mkdir -p "$dup_candidate"
printf -- '---\nname: review-alpha\ndescription: Another review skill.\n---\n' > "$dup_candidate/SKILL.md"
manifest_sum=$(cksum "$intake/externals.json")
if "$ROOT/scripts/intake.sh" --dry-run --root "$intake" --path "$dup_candidate" alpha review-alpha >"$BASE/intake-dup.txt"; then
  fail "与已有 skill 同名的候选应失败"
fi
grep -q 'duplicate skill name review-alpha' "$BASE/intake-dup.txt" || fail "同名候选应打印 duplicate"
[ "$(cksum "$intake/externals.json")" = "$manifest_sum" ] || fail "失败的准入不应修改清单"
ok "准入脚本的 dry-run、跳过评测、命令挂钩和 --apply 通过"

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck --severity=warning -x -P "$ROOT/scripts" \
    "$ROOT/scripts/intake.sh" "$ROOT/scripts/run-work-evals.sh" "$ROOT/scripts/setup-project.sh"
  ok "shellcheck 通过"
else
  echo "SKIP shellcheck: 未安装 shellcheck"
fi

ok "策展测试完成"
