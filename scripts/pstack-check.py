#!/usr/bin/env python3
"""Check the pstack pin and whether the mapping still names real upstream skills.

--offline only checks this repo: extras.md, README.md, and
skills/dev/references/pstack.md agree on the pin, and the mapping mentions
every skill this script knows about. Without --offline it also reads GitHub.
It does not clone.
"""
import base64
import json
import sys
import urllib.request
from pathlib import Path

PIN = "41e400932eca14f289e7db717a70455256b6d388"
VERSION = "0.15.48"
PIN_FILES = (
    "extras.md",
    "README.md",
    "skills/dev/references/pstack.md",
)
SKILLS = (
    "reframe",
    "sharpen",
    "in-your-own-words",
    "how",
    "why",
    "architect",
    "arena",
    "interrogate",
    "blast-radius",
    "tdd",
    "create-verification-skill",
    "recall",
    "reflect",
    "principle-never-block-on-the-human",
    "principle-prove-it-works",
    "poteto-mode",
)
PLAYBOOKS = (
    "multi-phase-plan.md",
    "shipping.md",
    "autopilot-full.md",
    "autopilot-stack.md",
    "autonomous-run.md",
    "babysit.md",
)


def repo_root(argv):
    if "--root" in argv:
        return Path(argv[argv.index("--root") + 1]).resolve()
    return Path(__file__).resolve().parents[1]


def mentioned(mapping, name):
    stem = name[:-3] if name.endswith(".md") else name
    return name in mapping or stem in mapping or stem.replace("-", " ") in mapping


def offline(root):
    mapping = (root / "skills/dev/references/pstack.md").read_text(encoding="utf-8")
    for rel in PIN_FILES:
        text = (root / rel).read_text(encoding="utf-8")
        if PIN not in text or VERSION not in text:
            print("%s 没有同时写上 %s 和 %s" % (rel, PIN, VERSION))
            return 1
    missing = [name for name in SKILLS + PLAYBOOKS if not mentioned(mapping, name)]
    if missing:
        print("映射表没有提到：" + "、".join(missing))
        return 1
    print("三处钉扎一致：%s，版本 %s" % (PIN, VERSION))
    print("映射表提到了 %s 个 skill 和 %s 个 playbook" % (len(SKILLS), len(PLAYBOOKS)))
    return 0


def fetch_json(url):
    request = urllib.request.Request(
        url,
        headers={"User-Agent": "agent-kit-pstack-check", "Accept": "application/vnd.github+json"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def names(path, ref):
    data = fetch_json("https://api.github.com/repos/cursor/plugins/contents/%s?ref=%s" % (path, ref))
    return {item["name"] for item in data}


def online():
    main = fetch_json("https://api.github.com/repos/cursor/plugins/commits/main")
    main_sha = main["sha"]
    plugin = fetch_json("https://api.github.com/repos/cursor/plugins/contents/pstack/plugin.json?ref=%s" % PIN)
    raw = base64.b64decode(plugin["content"]).decode("utf-8")
    version = json.loads(raw).get("version", "")
    print("上游 main：%s" % main_sha)
    print("钉扎提交的 plugin.json 版本：%s" % version)
    if version != VERSION:
        print("钉扎提交的版本和本仓库写的 %s 不一致" % VERSION)
        return 1
    skills = names("pstack/skills", PIN)
    playbooks = names("pstack/skills/poteto-mode/playbooks", PIN)
    missing = [name for name in SKILLS if name not in skills]
    missing += [name for name in PLAYBOOKS if name not in playbooks]
    if missing:
        print("钉扎提交缺少：" + "、".join(missing))
        return 1
    harness = names("harness/pstack/claude-code/skills", PIN)
    harness_missing = [name for name in SKILLS if name not in harness]
    if harness_missing:
        print("Claude Code 用的 harness 缺少：" + "、".join(harness_missing))
        return 1
    print("钉扎提交里的 skill、playbook 和 Claude harness 都在")
    if main_sha != PIN:
        print("钉扎落后于 main。升级前先看 upstream diff，再改三处钉扎。")
        return 2
    print("钉扎等于 main")
    return 0


def main():
    root = repo_root(sys.argv)
    status = offline(root)
    if status != 0 or "--offline" in sys.argv:
        return status
    try:
        return online()
    except Exception as exc:
        print("读取 GitHub 失败：%s" % exc)
        return 3


if __name__ == "__main__":
    sys.exit(main())
