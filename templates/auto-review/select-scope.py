#!/usr/bin/env python3
"""Pick one configured directory and the diff a scheduled review should read.

The workflow copies this file to .github/auto-review/select-scope.py.
It writes ready, reason, range, and scope.md. Exit 0 means the config was
readable, including a deliberate skip. Exit 1 means the config or arguments
are broken.
"""
import os
import re
import subprocess
import sys
from pathlib import Path

SECRET_RE = re.compile(
    r"(?i)(ghp_[A-Za-z0-9]{8,}|github_pat_[A-Za-z0-9_]{8,}"
    r"|sk-[A-Za-z0-9]{8,}|AKIA[0-9A-Z]{8,}"
    r"|-----BEGIN [A-Z ]*PRIVATE KEY-----)"
)
ASSIGN_RE = re.compile(
    r"(?i)((?:api[_-]?key|secret|token|password|passwd)\s*[:=]\s*)(\S+)"
)
INT_KEYS = ("lookback_days", "max_files", "max_diff_lines")
BOOL_KEYS = ("enabled", "post_when_empty")
LIST_KEYS = ("paths", "repos", "skills", "related_repos")


def redact(text):
    text = SECRET_RE.sub("[REDACTED]", text)
    return ASSIGN_RE.sub(r"\1[REDACTED]", text)


def parse(text):
    data = {
        "enabled": True,
        "lookback_days": 7,
        "max_files": 40,
        "max_diff_lines": 400,
        "post_when_empty": False,
        "paths": [],
        "repos": [],
        "skills": [],
        "related_repos": [],
    }
    section = None
    for raw in text.splitlines():
        if "#" in raw:
            raw = raw.split("#", 1)[0]
        if not raw.strip():
            continue
        stripped = raw.strip()
        if stripped.startswith("- "):
            if section not in LIST_KEYS:
                raise SystemExit("列表项没有挂在 paths、repos、skills 或 related_repos 下")
            item = stripped[2:].strip().strip("'\"")
            if item:
                data[section].append(item)
            continue
        if ":" not in stripped:
            raise SystemExit("无法解析配置行")
        key, val = stripped.split(":", 1)
        key = key.strip()
        val = val.strip().strip("'\"")
        if val == "" or val == "[]":
            if key in LIST_KEYS:
                section = key if val == "" else None
                data[key] = []
                continue
            raise SystemExit("配置项没有值：" + key)
        section = None
        if key in BOOL_KEYS:
            if val.lower() not in ("true", "false"):
                raise SystemExit(key + " 只能是 true 或 false")
            data[key] = val.lower() == "true"
        elif key in LIST_KEYS:
            raise SystemExit(key + " 请写成列表")
        elif key in INT_KEYS:
            if not val.isdigit() or int(val) < 1:
                raise SystemExit(key + " 必须是正整数")
            data[key] = int(val)
        elif key not in data:
            continue
        else:
            data[key] = val
    return data


def git(repo, *args):
    return subprocess.run(
        ["git", *args],
        cwd=repo,
        text=True,
        capture_output=True,
        check=False,
    )


def write_outputs(out, ready, reason, range_text, scope):
    out.mkdir(parents=True, exist_ok=True)
    (out / "ready").write_text("true\n" if ready else "false\n", encoding="utf-8")
    (out / "reason").write_text(reason + "\n", encoding="utf-8")
    (out / "range").write_text((range_text or "") + "\n", encoding="utf-8")
    (out / "scope.md").write_text(scope, encoding="utf-8")
    github_output = os.environ.get("GITHUB_OUTPUT")
    if github_output:
        with open(github_output, "a", encoding="utf-8") as handle:
            handle.write("ready=%s\n" % ("true" if ready else "false"))
            handle.write("range=%s\n" % (range_text or "").replace("\n", ""))
    print(reason)


def inside_repo(repo, path):
    root = repo.resolve()
    resolved = (repo / path).resolve()
    return resolved == root or root in resolved.parents


def finish_skip(out, reason):
    write_outputs(out, False, reason, "", "")
    return 0


def main():
    if len(sys.argv) != 3:
        print("用法：select-scope.py CONFIG OUT_DIR", file=sys.stderr)
        return 1
    config_path = Path(sys.argv[1])
    out = Path(sys.argv[2])
    if not config_path.is_file():
        return finish_skip(out, "没有配置文件，拒绝扫描")
    try:
        data = parse(config_path.read_text(encoding="utf-8"))
    except SystemExit as exc:
        print(str(exc), file=sys.stderr)
        return 1
    if not data["enabled"]:
        return finish_skip(out, "enabled 为 false，本次不扫描")
    if not data["paths"]:
        return finish_skip(out, "未配置 paths，拒绝全仓扫描")

    repo = Path.cwd()
    if git(repo, "rev-parse", "--is-inside-work-tree").returncode != 0:
        return finish_skip(out, "当前目录不是 git 仓库")
    run_number = os.environ.get("RUN_NUMBER", "1")
    if not run_number.isdigit() or int(run_number) < 1:
        print("RUN_NUMBER 必须是正整数", file=sys.stderr)
        return 1
    path = data["paths"][(int(run_number) - 1) % len(data["paths"])]
    if path.startswith("/") or ".." in Path(path).parts:
        return finish_skip(out, "paths 里有越界路径，拒绝扫描")
    if not (repo / path).exists() or not inside_repo(repo, path):
        return finish_skip(out, "路径不存在：" + path)

    head = git(repo, "rev-parse", "HEAD")
    if head.returncode != 0:
        return finish_skip(out, "仓库没有提交")
    head_sha = head.stdout.strip()
    notes = []
    since = os.environ.get("SINCE_SHA", "").strip()
    use_since = bool(since) and len(data["paths"]) == 1
    if since and len(data["paths"]) > 1:
        notes.append("配置了多个目录，本次按回看天数轮转，不用上次扫描的提交。")
        use_since = False
    if use_since:
        ancestor = git(repo, "merge-base", "--is-ancestor", since, "HEAD")
        if ancestor.returncode != 0:
            notes.append("上次成功的提交不在本次检出里，改用回看天数。")
            use_since = False

    if use_since:
        base = since
        diff_range = since + ".." + head_sha
        names = git(repo, "diff", "--name-only", diff_range, "--", path)
    else:
        since_arg = "--since=%s days ago" % data["lookback_days"]
        log = git(repo, "log", since_arg, "--format=%H", "--", path)
        if log.returncode != 0:
            print(log.stderr, file=sys.stderr)
            return 1
        commits = [line for line in log.stdout.splitlines() if line]
        if not commits:
            reason = "最近 %s 天 %s 没有提交" % (data["lookback_days"], path)
            if not data["post_when_empty"]:
                return finish_skip(out, reason)
            marker = "<!-- auto-review-range: empty %s %s -->" % (head_sha, path)
            scope = marker + "\n\n# 扫描范围\n\n" + reason + "\n"
            write_outputs(out, True, reason, "empty", scope)
            return 0
        oldest = commits[-1]
        parent = git(repo, "rev-parse", "--verify", oldest + "^")
        shallow = git(repo, "rev-parse", "--is-shallow-repository").stdout.strip() == "true"
        if parent.returncode == 0:
            base = parent.stdout.strip()
            diff_range = base + ".." + head_sha
            names = git(repo, "diff", "--name-only", diff_range, "--", path)
        else:
            base = ""
            diff_range = head_sha
            names = git(repo, "diff-tree", "--no-commit-id", "--name-only", "-r", oldest, "--", path)
            if shallow:
                notes.append("检出历史不够深，只看到窗口里最早一次提交。把 workflow 的 fetch-depth 调大。")
    if names.returncode != 0:
        print(names.stderr, file=sys.stderr)
        return 1
    files = [line for line in names.stdout.splitlines() if line]
    if not files:
        reason = "范围 %s 在 %s 没有文件变化" % (diff_range, path)
        if not data["post_when_empty"]:
            return finish_skip(out, reason)
    truncated = len(files) > data["max_files"]
    if truncated:
        files = files[: data["max_files"]]
        notes.append("文件数超过 max_files=%s，只保留前 %s 个。" % (data["max_files"], data["max_files"]))
    if base:
        diff = git(repo, "diff", "--unified=3", diff_range, "--", *files) if files else git(repo, "diff", "--stat", diff_range, "--", path)
    elif files:
        diff = git(repo, "show", "--unified=3", "--format=", head_sha, "--", *files)
    else:
        diff = git(repo, "show", "--stat", "--format=", head_sha, "--", path)
    if diff.returncode != 0:
        print(diff.stderr, file=sys.stderr)
        return 1
    diff_lines = diff.stdout.splitlines()
    if len(diff_lines) > data["max_diff_lines"]:
        diff_lines = diff_lines[: data["max_diff_lines"]]
        notes.append("diff 超过 %s 行，已截断。" % data["max_diff_lines"])
    marker = "<!-- auto-review-range: %s %s -->" % (diff_range, path)
    scope = "\n".join([
        marker,
        "",
        "# 扫描范围",
        "",
        "只包含当前仓库。本次目录是 `%s`。" % path,
        "提交范围是 `%s`。回看天数是 %s。" % (diff_range, data["lookback_days"]),
        "\n".join(notes),
        "",
        "## 文件",
        "",
        "```",
        redact("\n".join(files)),
        "```",
        "",
        "## diff",
        "",
        "```",
        redact("\n".join(diff_lines)),
        "```",
        "",
    ])
    write_outputs(out, True, "范围 %s %s" % (diff_range, path), diff_range, scope)
    return 0


if __name__ == "__main__":
    sys.exit(main())
