#!/usr/bin/env python3
"""Report how upstream files recorded in UPSTREAM.md changed since each absorbed commit.

Read-only: inspects commit metadata in a temporary git directory (or a local checkout)
and prints a Markdown report. It never edits this repository.

Usage:
  python3 scripts/upstream-diff.py [ref]
  python3 scripts/upstream-diff.py --list
  python3 scripts/upstream-diff.py --source mattpocock-skills --local-repo /path/to/repo
"""
import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RECORD = ROOT / "UPSTREAM.md"


def git(work, *args, check=True, timeout=60):
    result = subprocess.run(
        ["git", "-C", str(work), *args],
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    if check and result.returncode != 0:
        raise RuntimeError("git %s failed: %s" % (" ".join(args), result.stderr.strip()))
    return result.stdout


def parse_records():
    text = RECORD.read_text(encoding="utf-8")
    sections = []
    current_name = None
    current_lines = []
    start_line = 1
    for no, line in enumerate(text.splitlines(), 1):
        m = re.match(r"^##\s+(.+?)\s*$", line)
        if m:
            if current_name is not None:
                sections.append((current_name, start_line, current_lines))
            current_name = m.group(1)
            start_line = no
            current_lines = []
        elif current_name is not None:
            current_lines.append((no, line))
    if current_name is not None:
        sections.append((current_name, start_line, current_lines))

    records = []
    for name, _start, lines in sections:
        block = "\n".join(line for _, line in lines)
        repo = re.search(r"^- 仓库：(\S+)", block, re.M)
        if not repo:
            continue
        base = re.search(r"^- 路径：(\S+)", block, re.M)
        commit = re.search(r"^- 提交：`([0-9a-f]{40})`", block, re.M)
        branch = re.search(r"^- 分支：(\S+)", block, re.M)
        if not (base and commit):
            raise RuntimeError("UPSTREAM.md section '%s' is missing 路径 or 提交" % name)
        rows = []
        for no, line in lines:
            if not line.startswith("| `"):
                continue
            m = re.match(r"^\|\s*`([^`]+)`\s*\|\s*`([0-9a-f]{40})`\s*\|\s*(.+?)\s*\|\s*$", line)
            if not m:
                raise RuntimeError("UPSTREAM.md line %d is not `path` | `40-hex blob` | location" % no)
            rows.append(m.groups())
        if not rows:
            raise RuntimeError("UPSTREAM.md section '%s' has no absorbed files" % name)
        records.append(
            {
                "id": name,
                "repo": repo.group(1),
                "base": base.group(1),
                "commit": commit.group(1),
                "default_ref": branch.group(1) if branch else "main",
                "rows": rows,
            }
        )
    if not records:
        raise RuntimeError("UPSTREAM.md has no registered upstreams")
    return records


def parse_record(source=None):
    """Backward-compatible single-upstream accessor (defaults to the first registered upstream)."""
    records = parse_records()
    if source is not None:
        matches = [r for r in records if r["id"] == source]
        if not matches:
            raise RuntimeError("Unknown upstream source: %s" % source)
        rec = matches[0]
    else:
        rec = records[0]
    return rec["repo"], rec["base"], rec["commit"], rec["rows"]


def tree(work, commit, base, timeout=60):
    args = ["ls-tree", "-r", commit]
    if base and base != ".":
        args.extend(["--", base])
    out = {}
    for line in git(work, *args, timeout=timeout).splitlines():
        meta, path = line.split("\t", 1)
        out[path] = meta.split()[2]
    return out


def skill_names(paths, base):
    norm = base.strip("/")
    found = set()
    for p in paths:
        if not p.endswith("/SKILL.md"):
            continue
        rel = p
        if norm and norm != "." and rel.startswith(norm + "/"):
            rel = rel[len(norm) + 1 :]
        if rel.startswith("skills/"):
            rel = rel[len("skills/") :]
        found.add(rel[: -len("/SKILL.md")])
    return found


def diff_one(rec, ref_override=None, local_repo=None, timeout=60):
    repo = rec["repo"]
    base = rec["base"]
    old = rec["commit"]
    rows = rec["rows"]
    ref = ref_override or rec["default_ref"]

    print("## 上游：%s\n" % rec["id"])
    print("- 仓库：%s（路径 `%s`）" % (repo, base))
    print("- 已吸收：`%s`" % old)

    if local_repo is not None:
        work = Path(local_repo).expanduser().resolve(strict=True)
        target_ref = ref_override or "HEAD"
        new = git(work, "rev-parse", target_ref, timeout=timeout).strip()
        old_exists = subprocess.run(
            ["git", "-C", str(work), "cat-file", "-e", old + "^{commit}"],
            capture_output=True,
        ).returncode == 0
        print("- 对照（本地仓库 `%s`）：`%s`（%s）\n" % (work, new, target_ref))
        return emit_diff(work, old if old_exists else None, new, base, rows, timeout=timeout)

    with tempfile.TemporaryDirectory(prefix="upstream-diff.") as tmp:
        work = Path(tmp)
        git(work, "init", "-q", timeout=timeout)
        git(work, "remote", "add", "origin", repo, timeout=timeout)
        git(work, "fetch", "-q", "--depth", "1", "--filter=blob:none", "origin", old, timeout=timeout)
        git(work, "fetch", "-q", "--depth", "1", "--filter=blob:none", "origin", ref, timeout=timeout)
        new = git(work, "rev-parse", "FETCH_HEAD", timeout=timeout).strip()
        print("- 对照：`%s`（%s）\n" % (new, ref))
        return emit_diff(work, old, new, base, rows, timeout=timeout)


def emit_diff(work, old, new, base, rows, timeout=60):
    if old is not None and new == old:
        print("上游没有新提交，不用改。\n")
        return 0
    new_tree = tree(work, new, base, timeout=timeout)
    old_tree = tree(work, old, base, timeout=timeout) if old is not None else None
    changed, gone = [], []
    for path, blob, local in rows:
        now = new_tree.get(path)
        if now is None:
            gone.append((path, local))
        elif now != blob:
            changed.append((path, local))
    print("### 已吸收的文件\n")
    if not changed and not gone:
        print("登记的文件都没有变化。\n")
    for path, local in gone:
        print("- `%s` 在对照提交里不存在了。本地对应：%s" % (path, local))
    for path, local in changed:
        print("#### `%s`\n\n本地对应：%s\n" % (path, local))
        if old is not None:
            diff = git(work, "diff", old, new, "--", path, timeout=timeout)
            print("```diff\n%s```\n" % diff)
        else:
            print("本地仓库缺少旧提交 `%s`，仅检测到 blob 变化（当前 `%s`）。\n" % (old, new_tree[path]))
    if old_tree is not None:
        added = sorted(skill_names(new_tree, base) - skill_names(old_tree, base))
        removed = sorted(skill_names(old_tree, base) - skill_names(new_tree, base))
        print("### 上游 skill 的增减\n")
        print("- 新增：%s" % ("、".join(added) if added else "没有"))
        print("- 删除：%s\n" % ("、".join(removed) if removed else "没有"))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("positional_ref", nargs="?", help="Optional git ref to compare against")
    parser.add_argument("--source", help="Only check one upstream section by its H2 heading")
    parser.add_argument("--ref", help="Git ref to compare against (overrides default branch)")
    parser.add_argument("--local-repo", help="Compare offline against a local git checkout")
    parser.add_argument("--timeout", type=int, default=60, help="Per-git-command timeout in seconds (default: 60)")
    parser.add_argument("--list", action="store_true", help="List registered upstreams from UPSTREAM.md and exit")
    args = parser.parse_args()

    records = parse_records()
    if args.list:
        for rec in records:
            print("%s\t%s\t%s\t%s" % (rec["id"], rec["commit"][:12], rec["base"], rec["repo"]))
        return 0

    if args.source:
        records = [r for r in records if r["id"] == args.source]
        if not records:
            raise RuntimeError("Unknown upstream source: %s" % args.source)
    if args.local_repo and len(records) > 1:
        raise RuntimeError("--local-repo requires --source when multiple upstreams are registered")

    ref_override = args.ref or args.positional_ref
    print("# 上游差异报告\n")
    for rec in records:
        diff_one(rec, ref_override=ref_override, local_repo=args.local_repo, timeout=args.timeout)
    print("本脚本没有改任何文件。决定吸收后，改本地步骤，再更新 UPSTREAM.md 的提交、版本和 blob。")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("upstream-diff failed: %s" % exc, file=sys.stderr)
        sys.exit(2)
