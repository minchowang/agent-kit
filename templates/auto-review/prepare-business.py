#!/usr/bin/env python3
"""Append business-skill context to a review scope, and clone related repos read-only.

Reads config.yml. An empty skills list writes the exact sentence
「未加载业务 skill，未做端到端判断」 and does not clone anything.
Related repos are cloned only when skills are configured. The token stays in
AUTO_REVIEW_READ_TOKEN and is never printed or stored in the clone.
"""
import importlib.util
import os
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

UNLOADED = "未加载业务 skill，未做端到端判断"
REPO_RE_PART = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-/")


def load_parse():
    path = Path(__file__).with_name("select-scope.py")
    spec = importlib.util.spec_from_file_location("select_scope", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.parse


def safe_repo(name):
    if name.count("/") != 1:
        return False
    if name.startswith("/") or ".." in name.split("/"):
        return False
    return all(ch in REPO_RE_PART for ch in name)


def safe_rel(path):
    if not path or path.startswith("/") or "\\" in path:
        return False
    return ".." not in Path(path).parts


def split_skill(item):
    if ":" in item:
        repo, rel = item.split(":", 1)
        return repo, rel
    return "", item


def redact(text, token):
    if token:
        text = text.replace(token, "[REDACTED]")
    return text


def clone_repo(repo, dest, token, source_root):
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        return True, "已存在"
    if source_root:
        src = Path(source_root) / repo
        proc = subprocess.run(
            ["git", "-c", "credential.helper=", "clone", "--depth", "1", str(src), str(dest)],
            text=True,
            capture_output=True,
            check=False,
        )
        if proc.returncode != 0:
            return False, "本地检出失败"
        drop_origin(dest)
        return True, "已检出"
    if not token:
        return False, "没有 AUTO_REVIEW_READ_TOKEN"
    ask_path = None
    try:
        handle = tempfile.NamedTemporaryFile("w", delete=False)
        handle.write("#!/bin/sh\n")
        handle.write('case "$1" in\n')
        handle.write('*Username*) echo x-access-token ;;\n')
        handle.write('*) printf %s "$AUTO_REVIEW_READ_TOKEN" ;;\n')
        handle.write("esac\n")
        handle.close()
        ask_path = handle.name
        os.chmod(ask_path, stat.S_IRWXU)
        env = os.environ.copy()
        env["GIT_ASKPASS"] = ask_path
        env["GIT_TERMINAL_PROMPT"] = "0"
        proc = subprocess.run(
            [
                "git",
                "-c",
                "credential.helper=",
                "clone",
                "--depth",
                "1",
                "https://github.com/%s.git" % repo,
                str(dest),
            ],
            text=True,
            capture_output=True,
            check=False,
            env=env,
        )
    finally:
        if ask_path:
            os.unlink(ask_path)
    if proc.returncode != 0:
        sys.stderr.write(redact(proc.stderr or "检出失败\n", token))
        return False, "检出失败"
    drop_origin(dest)
    return True, "已检出"


def drop_origin(dest):
    subprocess.run(
        ["git", "-C", str(dest), "remote", "remove", "origin"],
        check=False,
        capture_output=True,
    )


def main():
    if len(sys.argv) != 4:
        print("用法：prepare-business.py CONFIG SCOPE DEST", file=sys.stderr)
        return 1
    config_path, scope_path, dest_root = sys.argv[1:]
    if not Path(config_path).is_file():
        print("没有配置文件", file=sys.stderr)
        return 1
    data = load_parse()(Path(config_path).read_text(encoding="utf-8"))
    skills = data.get("skills") or []
    repos = data.get("related_repos") or []
    lines = ["", "## 业务 skill", ""]
    if not skills:
        lines.append(UNLOADED)
        lines.append("")
        with open(scope_path, "a", encoding="utf-8") as handle:
            handle.write("\n".join(lines))
        print(UNLOADED)
        return 0

    workspace = Path.cwd()
    dest = Path(dest_root)
    token = os.environ.get("AUTO_REVIEW_READ_TOKEN", "")
    source_root = os.environ.get("AUTO_REVIEW_SOURCE_ROOT", "")
    cloned = {}
    lines.append("先读下面的业务 skill，再按业务流切片看本仓 diff。")
    lines.append("相关仓库只读检出，不推送。")
    lines.append("")
    for repo in repos:
        if not safe_repo(repo):
            lines.append("- `%s`：仓库名不合法，未检出" % repo)
            continue
        folder = dest / repo.replace("/", "__")
        ok, status = clone_repo(repo, folder, token, source_root)
        cloned[repo] = folder if ok else None
        lines.append("- `%s`：%s，目录 `%s`" % (repo, status, folder.as_posix()))
    lines.append("")
    lines.append("业务 skill：")
    for item in skills:
        repo, rel = split_skill(item)
        if repo and not safe_repo(repo):
            lines.append("- `%s`：路径不合法，未能验证" % item)
            continue
        if not safe_rel(rel):
            lines.append("- `%s`：路径不合法，未能验证" % item)
            continue
        if repo:
            root = cloned.get(repo)
            path = (root / rel) if root else None
        else:
            path = workspace / rel
        if path is not None and path.is_file():
            lines.append("- `%s`：可读" % item)
        else:
            lines.append("- `%s`：未找到，未能验证" % item)
    lines.append("")
    lines.append("每条端到端意见标明来自哪个 skill。没读到的写未能验证。")
    lines.append("")
    with open(scope_path, "a", encoding="utf-8") as handle:
        handle.write("\n".join(lines))
    print("已写入业务 skill 上下文")
    return 0


if __name__ == "__main__":
    sys.exit(main())
