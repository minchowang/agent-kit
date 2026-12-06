#!/usr/bin/env python3
"""Report how upstream files recorded in UPSTREAM.md changed since the absorbed commit.

Read-only: fetches commit metadata into a temporary git directory and prints a
Markdown report. It never edits this repository.

Usage: python3 scripts/upstream-diff.py [ref]   (ref defaults to main)
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RECORD = ROOT / "UPSTREAM.md"


def git(work, *args, check=True):
    result = subprocess.run(["git", "-C", str(work), *args], capture_output=True, text=True)
    if check and result.returncode != 0:
        raise RuntimeError("git %s failed: %s" % (" ".join(args), result.stderr.strip()))
    return result.stdout


def parse_record():
    text = RECORD.read_text(encoding="utf-8")
    repo = re.search(r"^- 仓库：(\S+)", text, re.M)
    base = re.search(r"^- 路径：(\S+)", text, re.M)
    commit = re.search(r"^- 提交：`([0-9a-f]{40})`", text, re.M)
    if not (repo and base and commit):
        raise RuntimeError("UPSTREAM.md is missing repo, path or commit")
    if len(re.findall(r"^- 仓库：", text, re.M)) > 1:
        raise RuntimeError("UPSTREAM.md registers more than one upstream; only one is supported")
    rows = []
    for no, line in enumerate(text.splitlines(), 1):
        if not line.startswith("| `"):
            continue
        m = re.match(r"^\|\s*`([^`]+)`\s*\|\s*`([0-9a-f]{40})`\s*\|\s*(.+?)\s*\|\s*$", line)
        if not m:
            raise RuntimeError("UPSTREAM.md line %d is not `path` | `40-hex blob` | location" % no)
        rows.append(m.groups())
    if not rows:
        raise RuntimeError("UPSTREAM.md has no absorbed files")
    return repo.group(1), base.group(1), commit.group(1), rows


def tree(work, commit, base):
    out = {}
    for line in git(work, "ls-tree", "-r", commit, "--", base).splitlines():
        meta, path = line.split("\t", 1)
        out[path] = meta.split()[2]
    return out


def skills(paths, base):
    prefix = base.rstrip("/") + "/skills/"
    return {p[len(prefix):].split("/", 1)[0] for p in paths if p.startswith(prefix)}


def main():
    ref = sys.argv[1] if len(sys.argv) > 1 else "main"
    repo, base, old, rows = parse_record()
    with tempfile.TemporaryDirectory(prefix="upstream-diff.") as tmp:
        work = Path(tmp)
        git(work, "init", "-q")
        git(work, "remote", "add", "origin", repo)
        git(work, "fetch", "-q", "--depth", "1", "--filter=blob:none", "origin", old)
        git(work, "fetch", "-q", "--depth", "1", "--filter=blob:none", "origin", ref)
        new = git(work, "rev-parse", "FETCH_HEAD").strip()
        print("# 上游差异报告\n")
        print("- 上游：%s 的 `%s`" % (repo, base))
        print("- 已吸收：`%s`" % old)
        print("- 对照：`%s`（%s）\n" % (new, ref))
        if new == old:
            print("上游没有新提交，不用改。")
            return 0
        old_tree, new_tree = tree(work, old, base), tree(work, new, base)
        changed, gone = [], []
        for path, blob, local in rows:
            now = new_tree.get(path)
            if now is None:
                gone.append((path, local))
            elif now != blob:
                changed.append((path, local))
        print("## 已吸收的文件\n")
        if not changed and not gone:
            print("登记的文件都没有变化。\n")
        for path, local in gone:
            print("- `%s` 在对照提交里不存在了。本地对应：%s" % (path, local))
        for path, local in changed:
            print("### `%s`\n\n本地对应：%s\n" % (path, local))
            diff = git(work, "diff", old, new, "--", path)
            print("```diff\n%s```\n" % diff)
        added = sorted(skills(new_tree, base) - skills(old_tree, base))
        removed = sorted(skills(old_tree, base) - skills(new_tree, base))
        print("## 上游 skill 的增减\n")
        print("- 新增：%s" % ("、".join(added) if added else "没有"))
        print("- 删除：%s" % ("、".join(removed) if removed else "没有"))
        print("\n本脚本没有改任何文件。决定吸收后，改本地步骤，再更新 UPSTREAM.md 的提交、版本和 blob。")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("upstream-diff failed: %s" % exc, file=sys.stderr)
        sys.exit(2)
