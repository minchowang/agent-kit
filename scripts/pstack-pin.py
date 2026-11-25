#!/usr/bin/env python3
"""Place or refresh the pinned pstack copy under $HOME/.agent-kit/pstack.

The copy is data. This script does not run anything from the archive.
prepare writes only under --work. activate writes the copy after install.sh
has decided there is no conflict. Repeat installs keep the installed commit.
--update is the only path that looks at upstream.

AGENT_KIT_PSTACK_TARBALL, AGENT_KIT_PSTACK_UPSTREAM_SHA and
AGENT_KIT_PSTACK_ASSUME_MAPPING are test seams. Install docs do not mention them.
"""
import importlib.util
import json
import os
import shutil
import sys
import tarfile
import urllib.request
from pathlib import Path


OURS_YAML = "policy:\n  allow_implicit_invocation: false\n"
STATUS_KEYS = (
    "mode",
    "update",
    "reused",
    "unchanged",
    "wrapper",
    "stage",
    "sha",
    "version",
    "official_path",
    "repo_sha",
    "repo_version",
)


def load_check():
    path = Path(__file__).with_name("pstack-check.py")
    spec = importlib.util.spec_from_file_location("pstack_check", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def arg_value(flag):
    if flag not in sys.argv:
        return ""
    index = sys.argv.index(flag)
    if index + 1 >= len(sys.argv):
        raise RuntimeError("缺少参数：" + flag)
    return sys.argv[index + 1]


def under(path, parent):
    path = path.resolve()
    parent = parent.resolve()
    return path == parent or parent in path.parents


def write_status(work, fields):
    lines = []
    for key in STATUS_KEYS:
        value = str(fields.get(key, ""))
        if "\t" in value or "\n" in value:
            raise RuntimeError("状态字段含有异常字符")
        lines.append("%s\t%s" % (key, value))
    (Path(work) / "pstack-status").write_text("\n".join(lines) + "\n", encoding="utf-8")


def read_status(work):
    data = {}
    path = Path(work) / "pstack-status"
    if not path.is_file():
        return data
    for line in path.read_text(encoding="utf-8").splitlines():
        if "\t" not in line:
            continue
        key, value = line.split("\t", 1)
        data[key] = value
    return data


def remember_error(work, text):
    clean = " ".join(str(text).split())
    (Path(work) / "pstack-error").write_text(clean[:400] + "\n", encoding="utf-8")


def write_lines(path, lines):
    path = Path(path)
    if path.is_symlink():
        raise RuntimeError("拒绝跟随符号链接：" + str(path))
    text = "".join(line + "\n" for line in lines)
    if path.is_file() and path.read_text(encoding="utf-8") == text:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, path)


def blank():
    return {key: "" for key in STATUS_KEYS}


def find_official(home):
    hits = []
    for rel in (".claude/plugins/installed_plugins.json", ".claude/settings.json"):
        path = home / rel
        if not path.is_file():
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        if '"pstack@' in text:
            hits.append(str(path))
    for rel in (".claude/plugins", ".cursor/plugins"):
        base = home / rel
        if not base.is_dir() or base.is_symlink():
            continue
        for dirpath, dirnames, filenames in os.walk(base, followlinks=False):
            dirnames[:] = [name for name in dirnames if name != ".git"]
            if "plugin.json" not in filenames:
                continue
            plugin_json = Path(dirpath) / "plugin.json"
            if plugin_json.is_symlink():
                continue
            try:
                data = json.loads(plugin_json.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            if isinstance(data, dict) and data.get("name") == "pstack":
                hits.append(str(plugin_json))
    return hits


def installed_record(module, home):
    pin_path = module.copy_root(home) / "pin"
    if not pin_path.exists() and not pin_path.is_symlink():
        return None
    if pin_path.is_symlink() or not pin_path.is_file():
        return "corrupt"
    data = module.parse_pin_text(pin_path.read_text(encoding="utf-8"))
    commit = data.get("commit", "")
    version = data.get("version", "")
    if len(commit) != 40 or any(char not in "0123456789abcdef" for char in commit) or not version:
        return "corrupt"
    return {"commit": commit, "version": version}


def tree_ok(module, home, commit, version):
    root = module.copy_root(home)
    current = root / "current"
    if not current.is_symlink():
        return False
    raw = str(current.readlink())
    if raw != "versions/" + commit:
        return False
    dest = root / "versions" / commit
    if not dest.is_dir() or dest.is_symlink():
        return False
    return module.verify_tree(dest, version, module.linked_names()) == ""


def wrapper_conflict(wrapper):
    if not wrapper.exists() and not wrapper.is_symlink():
        return ""
    if wrapper.is_symlink() or not wrapper.is_dir():
        return "已存在，不会覆盖：" + str(wrapper)
    for path in wrapper.rglob("*"):
        if path.is_symlink():
            target = str(path.readlink())
            if "/.agent-kit/pstack/" not in target:
                return "已存在，不会覆盖：" + str(path)
            continue
        if path.is_dir():
            continue
        if path.is_file() and path.name == "openai.yaml":
            text = path.read_text(encoding="utf-8", errors="replace")
            if "allow_implicit_invocation: false" not in text:
                return "已存在，不会覆盖：" + str(path)
            continue
        return "已存在，不会覆盖：" + str(path)
    return ""


def upstream_sha(module):
    override = os.environ.get("AGENT_KIT_PSTACK_UPSTREAM_SHA", "")
    if len(override) == 40 and all(char in "0123456789abcdef" for char in override):
        return override
    data = module.fetch_json("https://api.github.com/repos/cursor/plugins/commits/main")
    sha = data.get("sha", "")
    if len(sha) != 40 or any(char not in "0123456789abcdef" for char in sha):
        raise RuntimeError("上游提交号无法识别")
    return sha


def mapping_missing(module, sha):
    if (
        os.environ.get("AGENT_KIT_PSTACK_ASSUME_MAPPING") == "1"
        and os.environ.get("AGENT_KIT_PSTACK_TARBALL")
    ):
        return []
    skills = module.names("pstack/skills", sha)
    playbooks = module.names("pstack/skills/poteto-mode/playbooks", sha)
    missing = [name for name in module.SKILLS if name not in skills]
    missing += [name for name in module.PLAYBOOKS if name not in playbooks]
    harness = module.names("harness/pstack/claude-code/skills", sha)
    missing += [name for name in module.SKILLS if name not in harness]
    return missing


def materialize_tarball(sha, dest_file):
    override = os.environ.get("AGENT_KIT_PSTACK_TARBALL", "")
    if override:
        source = Path(override)
        if not source.is_file() or source.is_symlink():
            raise RuntimeError("指定的 pstack 压缩包无法读取")
        shutil.copyfile(source, dest_file)
        return
    url = "https://codeload.github.com/cursor/plugins/tar.gz/" + sha
    request = urllib.request.Request(url, headers={"User-Agent": "agent-kit"})
    with urllib.request.urlopen(request, timeout=180) as response, open(dest_file, "wb") as out:
        shutil.copyfileobj(response, out)


def extract_pstack(archive, dest, work):
    dest = Path(dest)
    work = Path(work)
    if dest.exists() or dest.is_symlink():
        if not under(dest, work):
            raise RuntimeError("拒绝清理工作区之外的目录")
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    try:
        with tarfile.open(archive, "r:gz") as handle:
            prefix = None
            members = handle.getmembers()
            for member in members:
                name = member.name
                if name.endswith("/pstack/LICENSE") or name == "pstack/LICENSE":
                    prefix = name[: -len("LICENSE")]
                    break
            if not prefix:
                raise RuntimeError("压缩包里没有 pstack/LICENSE")
            for member in members:
                if member.name != prefix.rstrip("/") and not member.name.startswith(prefix):
                    continue
                rel = member.name[len(prefix) :]
                if not rel:
                    continue
                parts = Path(rel).parts
                if not parts or ".." in parts or parts[0] == "":
                    raise RuntimeError("压缩包路径异常")
                target = dest.joinpath(*parts)
                if not under(target, dest):
                    raise RuntimeError("压缩包路径跑出目录")
                if member.issym() or member.islnk() or not (member.isdir() or member.isfile()):
                    continue
                if member.isdir():
                    target.mkdir(parents=True, exist_ok=True)
                    continue
                target.parent.mkdir(parents=True, exist_ok=True)
                source = handle.extractfile(member)
                if source is None:
                    continue
                with source, open(target, "wb") as out:
                    shutil.copyfileobj(source, out)
                os.chmod(target, 0o644)
    except Exception:
        if dest.exists() and under(dest, work):
            shutil.rmtree(dest, ignore_errors=True)
        raise


def stage_sha(module, work, sha, version, match_repo_version):
    stage = Path(work) / "pstack-stage"
    archive = Path(work) / "pstack.tar.gz"
    materialize_tarball(sha, archive)
    extract_pstack(archive, stage, work)
    plugin_path = stage / "plugin.json"
    plugin = json.loads(plugin_path.read_text(encoding="utf-8"))
    got = plugin.get("version", "") if isinstance(plugin, dict) else ""
    expect = version if match_repo_version else got
    if not match_repo_version:
        if not isinstance(got, str) or not got or any(char not in "0123456789." for char in got):
            raise RuntimeError("plugin.json 版本无法识别")
    err = module.verify_tree(stage, expect, module.linked_names())
    if err:
        raise RuntimeError(err)
    return stage, expect


def skill_list(module, work, names):
    text = "".join(name + "\n" for name in names)
    (Path(work) / "pstack-skills").write_text(text, encoding="utf-8")


def conflicts(work, rows):
    (Path(work) / "pstack-conflicts").write_text("".join(row + "\n" for row in rows), encoding="utf-8")


def prepare(module, home, repo, work, update):
    fields = blank()
    fields["update"] = "na"
    fields["reused"] = "0"
    fields["unchanged"] = "0"
    fields["wrapper"] = str(module.copy_root(home) / "wrappers")
    loaded = module.load_repo_pin(repo)
    if loaded is None:
        fields["mode"] = "skip"
        write_status(work, fields)
        remember_error(work, "仓库缺少可用的 pstack.pin")
        return 0
    repo_sha, repo_version = loaded
    fields["repo_sha"] = repo_sha
    fields["repo_version"] = repo_version
    record = installed_record(module, home)
    if record == "corrupt":
        fields["mode"] = "conflict"
        write_status(work, fields)
        conflicts(work, ["已有无法识别的 pstack 钉扎，不会覆盖：" + str(module.copy_root(home) / "pin")])
        return 0
    official = find_official(home)
    if official:
        fields["official_path"] = official[0]
    names = module.linked_names()
    skill_list(module, work, names)
    rows = []
    for name in names:
        rows.append(wrapper_conflict(Path(fields["wrapper"]) / name))
    rows = [row for row in rows if row]
    if rows:
        fields["mode"] = "conflict"
        write_status(work, fields)
        conflicts(work, rows)
        return 0

    desired_sha = repo_sha
    desired_version = repo_version
    match_repo = True
    if update:
        try:
            desired_sha = upstream_sha(module)
        except Exception as exc:
            fields["update"] = "fail"
            remember_error(work, exc)
            if record and tree_ok(module, home, record["commit"], record["version"]):
                fields["mode"] = "official" if official else "link"
                fields["reused"] = "1"
                fields["sha"] = record["commit"]
                fields["version"] = record["version"]
            else:
                fields["mode"] = "skip"
            write_status(work, fields)
            return 0
        if record and desired_sha == record["commit"] and tree_ok(module, home, record["commit"], record["version"]):
            fields["mode"] = "official" if official else "link"
            fields["update"] = "ok"
            fields["reused"] = "1"
            fields["unchanged"] = "1"
            fields["sha"] = record["commit"]
            fields["version"] = record["version"]
            write_status(work, fields)
            return 0
        try:
            missing = mapping_missing(module, desired_sha)
        except Exception as exc:
            fields["update"] = "fail"
            remember_error(work, exc)
            if record and tree_ok(module, home, record["commit"], record["version"]):
                fields["mode"] = "official" if official else "link"
                fields["reused"] = "1"
                fields["sha"] = record["commit"]
                fields["version"] = record["version"]
            else:
                fields["mode"] = "skip"
            write_status(work, fields)
            return 0
        if missing:
            fields["update"] = "fail"
            remember_error(work, "映射缺少 " + "、".join(missing))
            if record and tree_ok(module, home, record["commit"], record["version"]):
                fields["mode"] = "official" if official else "link"
                fields["reused"] = "1"
                fields["sha"] = record["commit"]
                fields["version"] = record["version"]
            else:
                fields["mode"] = "skip"
            write_status(work, fields)
            return 0
        match_repo = False
        desired_version = ""
    else:
        if record:
            desired_sha = record["commit"]
            desired_version = record["version"]
            match_repo = True
            if tree_ok(module, home, desired_sha, desired_version):
                fields["mode"] = "official" if official else "link"
                fields["reused"] = "1"
                fields["sha"] = desired_sha
                fields["version"] = desired_version
                write_status(work, fields)
                return 0

    if not update and tree_ok(module, home, desired_sha, desired_version):
        fields["mode"] = "official" if official else "link"
        fields["reused"] = "1"
        fields["sha"] = desired_sha
        fields["version"] = desired_version
        write_status(work, fields)
        return 0

    try:
        stage, version = stage_sha(module, work, desired_sha, desired_version, match_repo)
    except Exception as exc:
        remember_error(work, exc)
        if record and tree_ok(module, home, record["commit"], record["version"]):
            fields["mode"] = "official" if official else "link"
            fields["reused"] = "1"
            fields["sha"] = record["commit"]
            fields["version"] = record["version"]
            if update:
                fields["update"] = "fail"
        else:
            fields["mode"] = "skip"
            if update:
                fields["update"] = "fail"
        write_status(work, fields)
        return 0

    fields["mode"] = "official" if official else "link"
    fields["stage"] = str(stage)
    fields["sha"] = desired_sha
    fields["version"] = version
    if update:
        fields["update"] = "ok"
    write_status(work, fields)
    return 0


def place_symlink(dest, target):
    dest = Path(dest)
    target = Path(target)
    if dest.is_symlink() and Path(os.readlink(dest)) == target:
        return
    if dest.is_symlink():
        current = os.readlink(dest)
        if "/.agent-kit/pstack/" not in current:
            raise RuntimeError("已存在，不会覆盖：" + str(dest))
        dest.unlink()
    elif dest.exists():
        raise RuntimeError("已存在，不会覆盖：" + str(dest))
    dest.symlink_to(target)


def ensure_yaml(path):
    path = Path(path)
    if path.is_symlink():
        raise RuntimeError("已存在，不会覆盖：" + str(path))
    if path.is_file():
        text = path.read_text(encoding="utf-8", errors="replace")
        if "allow_implicit_invocation: false" not in text:
            raise RuntimeError("已存在，不会覆盖：" + str(path))
        return
    if path.exists():
        raise RuntimeError("已存在，不会覆盖：" + str(path))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(OURS_YAML, encoding="utf-8")


def build_wrapper(wrapper, skill_dir):
    wrapper.mkdir(parents=True, exist_ok=True)
    for child in skill_dir.iterdir():
        dest = wrapper / child.name
        if child.name == "agents":
            dest.mkdir(parents=True, exist_ok=True)
            if child.is_dir() and not child.is_symlink():
                for item in child.iterdir():
                    if item.name == "openai.yaml":
                        continue
                    place_symlink(dest / item.name, item)
            ensure_yaml(dest / "openai.yaml")
            continue
        place_symlink(dest, child)
    agents = wrapper / "agents"
    agents.mkdir(parents=True, exist_ok=True)
    ensure_yaml(agents / "openai.yaml")


def switch_current(current, relative):
    if current.is_symlink() and str(current.readlink()) == relative:
        return
    previous = str(current.readlink()) if current.is_symlink() else ""
    if current.is_symlink():
        if not previous.startswith("versions/") or ".." in previous:
            raise RuntimeError("current 指向意外位置")
        current.unlink()
    elif current.exists():
        raise RuntimeError("current 不是本工具的符号链接")
    try:
        current.symlink_to(relative)
    except Exception:
        if previous:
            current.symlink_to(previous)
        raise


def activate(module, home, work):
    fields = read_status(work)
    mode = fields.get("mode", "")
    if mode not in ("link", "official"):
        return 0
    sha = fields.get("sha", "")
    version = fields.get("version", "")
    if len(sha) != 40:
        remember_error(work, "没有可激活的提交")
        fields["mode"] = "skip"
        if fields.get("update") == "ok":
            fields["update"] = "fail"
        write_status(work, fields)
        return 0
    root = module.copy_root(home)
    versions = root / "versions"
    final = versions / sha
    stage = Path(fields.get("stage", "")) if fields.get("stage") else None
    try:
        versions.mkdir(parents=True, exist_ok=True)
        if final.exists() or (final.is_symlink()):
            if final.is_symlink() or not final.is_dir():
                raise RuntimeError("版本目录异常：" + sha)
            err = module.verify_tree(final, version, module.linked_names())
            if err:
                raise RuntimeError(err)
        else:
            if stage is None or not stage.is_dir():
                raise RuntimeError("没有准备好的副本")
            if not under(stage, Path(work)):
                raise RuntimeError("准备目录不在工作区")
            shutil.move(str(stage), str(final))
            err = module.verify_tree(final, version, module.linked_names())
            if err:
                shutil.rmtree(final)
                raise RuntimeError(err)
        write_lines(
            versions / (sha + ".provenance"),
            [
                "source https://github.com/cursor/plugins",
                "path pstack",
                "commit " + sha,
                "version " + version,
                "license MIT",
                "copyright Copyright (c) 2026 Lauren Tan",
                "license-file LICENSE",
                "retrieved-by agent-kit",
                "note 这份副本只作阅读。安装过程不执行其中的脚本、hook 或安装步骤。",
            ],
        )
        current = root / "current"
        previous = str(current.readlink()) if current.is_symlink() else ""
        switch_current(current, "versions/" + sha)
        try:
            for name in module.linked_names():
                build_wrapper(root / "wrappers" / name, final / "skills" / name)
        except Exception:
            if previous:
                switch_current(current, previous)
            elif current.is_symlink() and str(current.readlink()) == "versions/" + sha:
                current.unlink()
            raise
        write_lines(
            root / "pin",
            [
                "commit " + sha,
                "version " + version,
                "source https://github.com/cursor/plugins",
                "path pstack",
                "license MIT",
            ],
        )
    except Exception as exc:
        remember_error(work, exc)
        if installed_record(module, home) not in (None, "corrupt") and tree_ok(
            module, home, installed_record(module, home)["commit"], installed_record(module, home)["version"]
        ):
            record = installed_record(module, home)
            fields["mode"] = "official" if fields.get("official_path") else "link"
            fields["reused"] = "1"
            fields["sha"] = record["commit"]
            fields["version"] = record["version"]
            if fields.get("update") == "ok":
                fields["update"] = "fail"
        else:
            fields["mode"] = "skip"
            fields["stage"] = ""
            if fields.get("update") == "ok":
                fields["update"] = "fail"
        write_status(work, fields)
        return 0
    fields["reused"] = "0" if fields.get("stage") else fields.get("reused", "0")
    write_status(work, fields)
    return 0


def names_cmd(module):
    kind = "linked"
    if "--kind" in sys.argv:
        kind = arg_value("--kind")
    if kind == "all":
        chosen = module.SKILLS
    elif kind == "linked":
        chosen = module.linked_names()
    else:
        raise RuntimeError("未知 kind")
    for name in chosen:
        print(name)
    return 0


def main():
    if len(sys.argv) < 2:
        print("用法：pstack-pin.py prepare|activate|names", file=sys.stderr)
        return 1
    module = load_check()
    command = sys.argv[1]
    if command == "names":
        return names_cmd(module)
    home = Path(arg_value("--home"))
    work = Path(arg_value("--work"))
    if not home.is_dir() or home.resolve() == Path("/"):
        raise RuntimeError("HOME 不可用")
    if not work.is_dir() or not under(work, work):
        raise RuntimeError("工作目录不可用")
    if command == "prepare":
        repo = Path(arg_value("--repo"))
        return prepare(module, home, repo, work, "--update" in sys.argv)
    if command == "activate":
        return activate(module, home, work)
    raise RuntimeError("未知命令")


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("pstack 副本处理失败：%s" % exc, file=sys.stderr)
        sys.exit(1)
