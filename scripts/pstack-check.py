#!/usr/bin/env python3
"""Check the pstack pin and whether the mapping still names real upstream skills.

The pin itself is pstack.pin. extras.md, README.md and
skills/dev/references/pstack.md must quote the same commit and version.
--offline only checks this repo. Without it, the script also reads GitHub.
--home DIR also checks that home's installed copy against its own pin file.
It does not download a tree and it does not follow upstream by itself.
"""
import base64
import json
import sys
import urllib.request
from pathlib import Path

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
# poteto-mode routes into merge playbooks. principle-never-block-on-the-human
# disagrees with this repo's stops, so neither is placed on a tool's skill path.
SKIP_LINK = (
    "poteto-mode",
    "principle-never-block-on-the-human",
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


def linked_names():
    return [name for name in SKILLS if name not in SKIP_LINK]


def parse_pin_text(text):
    data = {}
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) >= 2:
            data[parts[0]] = parts[1]
    return data


def load_repo_pin(root):
    path = Path(root) / "pstack.pin"
    if not path.is_file() or path.is_symlink():
        print("缺少 pstack.pin")
        return None
    data = parse_pin_text(path.read_text(encoding="utf-8"))
    commit = data.get("commit", "")
    version = data.get("version", "")
    if len(commit) != 40 or any(char not in "0123456789abcdef" for char in commit):
        print("pstack.pin 的 commit 不是 40 位小写提交")
        return None
    if not version:
        print("pstack.pin 缺少 version")
        return None
    return commit, version


def copy_root(home):
    return Path(home) / ".agent-kit" / "pstack"


def mentioned(mapping, name):
    stem = name[:-3] if name.endswith(".md") else name
    return name in mapping or stem in mapping or stem.replace("-", " ") in mapping


def frontmatter_manual(text, name):
    if not text.startswith("---\n"):
        return False
    end = text.find("\n---\n", 3)
    if end < 0:
        return False
    head = text[3:end]
    if "disable-model-invocation: true" not in head:
        return False
    for line in head.splitlines():
        if line.startswith("name:"):
            got = line.split(":", 1)[1].strip().strip('"').strip("'")
            return got == name
    return False


def verify_tree(dest, version, names):
    dest = Path(dest)
    license_path = dest / "LICENSE"
    plugin_path = dest / "plugin.json"
    if license_path.is_symlink() or not license_path.is_file():
        return "缺少 LICENSE"
    if plugin_path.is_symlink() or not plugin_path.is_file():
        return "缺少 plugin.json"
    license_text = license_path.read_text(encoding="utf-8", errors="replace")
    if "MIT" not in license_text or "Lauren Tan" not in license_text:
        return "LICENSE 不是 MIT 或没有 Lauren Tan 的版权声明"
    try:
        plugin = json.loads(plugin_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        return "plugin.json 无法解析"
    if not isinstance(plugin, dict) or plugin.get("name") != "pstack":
        return "plugin.json 的 name 不是 pstack"
    if plugin.get("version") != version:
        return "plugin.json 版本是 %s，期望 %s" % (plugin.get("version"), version)
    for name in names:
        skill = dest / "skills" / name / "SKILL.md"
        if skill.is_symlink() or not skill.is_file():
            return "缺少 skill：" + name
        try:
            text = skill.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return "无法读取 skill：" + name
        if not frontmatter_manual(text, name):
            return "不是手动 skill：" + name
    return ""


def offline(root):
    loaded = load_repo_pin(root)
    if loaded is None:
        return 1
    commit, version = loaded
    mapping = (root / "skills/dev/references/pstack.md").read_text(encoding="utf-8")
    for rel in PIN_FILES:
        text = (root / rel).read_text(encoding="utf-8")
        if commit not in text or version not in text:
            print("%s 没有同时写上 %s 和 %s" % (rel, commit, version))
            return 1
    missing = [name for name in SKILLS + PLAYBOOKS if not mentioned(mapping, name)]
    if missing:
        print("映射表没有提到：" + "、".join(missing))
        return 1
    print("pstack.pin 与三处文档一致：%s，版本 %s" % (commit, version))
    print("映射表提到了 %s 个 skill 和 %s 个 playbook" % (len(SKILLS), len(PLAYBOOKS)))
    return 0


def check_installed(home, repo_commit, repo_version):
    root = copy_root(home)
    pin_path = root / "pin"
    if pin_path.is_symlink() or not pin_path.is_file():
        print("本机没有 pstack 副本")
        return 1
    data = parse_pin_text(pin_path.read_text(encoding="utf-8"))
    commit = data.get("commit", "")
    version = data.get("version", "")
    current = root / "current"
    if current.is_symlink():
        raw = os_readlink(current)
        if not raw.startswith("versions/") or ".." in raw:
            print("本机 pstack 副本的 current 指向意外位置")
            return 1
    if not current.is_dir():
        print("本机 pstack 副本不完整")
        return 1
    err = verify_tree(current, version, linked_names())
    if err:
        print(err)
        return 1
    proven = root / "versions" / (commit + ".provenance")
    if proven.is_symlink() or not proven.is_file():
        print("缺少来源记录")
        return 1
    text = proven.read_text(encoding="utf-8", errors="replace")
    if commit not in text or "MIT" not in text or "https://github.com/cursor/plugins" not in text:
        print("来源记录不完整")
        return 1
    print("本机副本：%s，版本 %s" % (commit, version))
    if commit != repo_commit or version != repo_version:
        print("本机副本和仓库 pstack.pin 不同。安装脚本不会自动改它。")
    return 0


def os_readlink(path):
    raw = path.readlink() if hasattr(path, "readlink") else __import__("os").readlink(path)
    return str(raw)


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


def online(root):
    loaded = load_repo_pin(root)
    if loaded is None:
        return 1
    commit, version = loaded
    main = fetch_json("https://api.github.com/repos/cursor/plugins/commits/main")
    main_sha = main["sha"]
    plugin = fetch_json(
        "https://api.github.com/repos/cursor/plugins/contents/pstack/plugin.json?ref=%s" % commit
    )
    raw = base64.b64decode(plugin["content"]).decode("utf-8")
    got = json.loads(raw).get("version", "")
    print("上游 main：%s" % main_sha)
    print("钉扎提交的 plugin.json 版本：%s" % got)
    if got != version:
        print("钉扎提交的版本和 pstack.pin 的 %s 不一致" % version)
        return 1
    skills = names("pstack/skills", commit)
    playbooks = names("pstack/skills/poteto-mode/playbooks", commit)
    missing = [name for name in SKILLS if name not in skills]
    missing += [name for name in PLAYBOOKS if name not in playbooks]
    if missing:
        print("钉扎提交缺少：" + "、".join(missing))
        return 1
    harness = names("harness/pstack/claude-code/skills", commit)
    harness_missing = [name for name in SKILLS if name not in harness]
    if harness_missing:
        print("Claude Code 用的 harness 缺少：" + "、".join(harness_missing))
        return 1
    print("钉扎提交里的 skill、playbook 和 Claude harness 都在")
    if main_sha != commit:
        print("钉扎落后于 main。升级前先看 upstream diff，再改 pstack.pin 和三处文档。")
        return 2
    print("钉扎等于 main")
    return 0


def main():
    argv = sys.argv
    root = repo_root(argv)
    status = offline(root)
    if status == 0 and "--home" in argv:
        home = Path(argv[argv.index("--home") + 1])
        loaded = load_repo_pin(root)
        if loaded is None:
            status = 1
        else:
            status = check_installed(home, loaded[0], loaded[1])
    if status != 0 or "--offline" in argv:
        return status
    try:
        return online(root)
    except Exception as exc:
        print("读取 GitHub 失败：%s" % exc)
        return 3


if __name__ == "__main__":
    sys.exit(main())
