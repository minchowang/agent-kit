#!/usr/bin/env python3
"""Sync curated external native coding skills defined in externals.json.

Keeps agent-kit free of git submodules and avoids cloning giant monorepos in full
by using sparse-checkout when sparse_subdir / sparse_subdirs is declared.
Online runs check out each source's pinned commit and do not follow the branch tip.
`ref` is only the branch --bump reads. Pass --bump <source> to print the skill diff
and move that source's pin on purpose.

Examples:
  python3 scripts/sync-externals.py --list
  python3 scripts/sync-externals.py --link
  python3 scripts/sync-externals.py --source pstack --link
  python3 scripts/sync-externals.py --bump mattpocock-skills
  python3 scripts/sync-externals.py --target /path/to/project/.agents/skills --offline --link
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import skilllib

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "externals.json"
SNAPSHOT = ROOT / "catalog" / "upstream-frontmatter.json"
SHA40 = re.compile(r"^[0-9a-fA-F]{40}$")


def run(cmd, cwd=None, timeout=120, check=True):
    res = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout)
    if check and res.returncode != 0:
        raise RuntimeError("command failed (%s): %s" % (" ".join(cmd), (res.stderr or res.stdout).strip()))
    return res.stdout.strip()


def load_manifest(path: Path):
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("version") != 1:
        raise ValueError("Unsupported externals.json version")
    return data


def normalize_repo_url(url: str) -> str:
    value = url.strip().rstrip("/")
    if value.endswith(".git"):
        value = value[:-4]
    m = re.match(r"^(?:https?|ssh)://(?:[^@/]+@)?([^/]+)/(.*)$", value)
    if m:
        return (m.group(1).lower() + "/" + m.group(2)).rstrip("/")
    m = re.match(r"^(?:[^@/]+@)?([^:/]+):(.*)$", value)
    if m:
        return (m.group(1).lower() + "/" + m.group(2)).rstrip("/")
    return value


def managed_roots(sid: str, cache_root: Path):
    return [
        cache_root / sid,
        Path("~/.agents/vendor").expanduser() / sid,
    ]


def find_local_cache(sid: str, cache_root: Path):
    for path in managed_roots(sid, cache_root):
        if path.is_dir() and not path.is_symlink():
            return path.resolve()
    return None


def is_within(child: Path, parent: Path) -> bool:
    try:
        child.resolve().relative_to(parent.resolve())
        return True
    except ValueError:
        return False


def is_managed_symlink(dst: Path, sid: str, cache_root: Path) -> bool:
    if not dst.is_symlink():
        return False
    try:
        resolved = dst.resolve()
    except OSError:
        return False
    for base in managed_roots(sid, cache_root):
        if base.exists() and is_within(resolved, base):
            return True
    return False


def git_supports_fast_partial_clone() -> bool:
    """Git < 2.22 fetches promisor blobs one SSH round-trip per file; require >= 2.22 for --filter=blob:none."""
    try:
        out = run(["git", "--version"], timeout=10)
    except Exception:
        return False
    m = re.search(r"(\d+)\.(\d+)", out)
    if not m:
        return False
    return (int(m.group(1)), int(m.group(2))) >= (2, 22)


def wants_blobless_filter(sparse_paths, blobless_flag, git_ok) -> bool:
    """Automatic --filter=blob:none stays off on git < 2.22. An explicit blobless source still opts in."""
    return bool(sparse_paths and (blobless_flag or git_ok))


def build_fetch_cmd(dest, spec: str, use_blobless: bool):
    cmd = ["git", "-C", str(dest), "fetch", "--depth", "1"]
    if use_blobless:
        cmd.append("--filter=blob:none")
    cmd.extend(["origin", spec])
    return cmd


def pin_of(src) -> str:
    commit = str(src.get("commit") or "").strip()
    if not commit:
        return ""
    if not SHA40.fullmatch(commit):
        raise RuntimeError("commit pin for %s must be 40 hex characters, got %s" % (src.get("id"), commit))
    return commit.lower()


def checkout_spec(src) -> str:
    """Pinned commit wins. Without a pin, follow ref (tests and not-yet-pinned manifests)."""
    commit = pin_of(src)
    if commit:
        return commit
    return src.get("ref", "main")


def get_head_sha(dest: Path, timeout: int = 10):
    if dest is None or not (dest / ".git").is_dir():
        return None
    res = subprocess.run(
        ["git", "-C", str(dest), "rev-parse", "--verify", "HEAD^{commit}"],
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    sha = res.stdout.strip()
    return sha if (res.returncode == 0 and len(sha) == 40) else None


def get_sparse_paths(src):
    if src.get("sparse_subdirs"):
        return [str(p).strip("/") for p in src["sparse_subdirs"] if str(p).strip("/")]
    if src.get("sparse_subdir"):
        val = str(src["sparse_subdir"]).strip("/")
        return [val] if val else []
    return []


def apply_sparse_checkout(dest: Path, sparse_paths, timeout: int):
    run(["git", "-C", str(dest), "config", "core.sparseCheckout", "true"], timeout=timeout)
    sparse_file = dest / ".git" / "info" / "sparse-checkout"
    sparse_file.parent.mkdir(parents=True, exist_ok=True)
    lines = ["/" + p.strip("/") + "/" for p in sparse_paths]
    sparse_file.write_text("\n".join(lines) + "\n", encoding="utf-8")


def validate_existing_cache(dest: Path, expected_repo: str, timeout: int):
    if dest.is_symlink():
        raise RuntimeError("Refusing to operate on symlink cache directory: %s" % dest)
    git_dir = dest / ".git"
    if git_dir.is_symlink() or not git_dir.is_dir():
        raise RuntimeError("Cache path is not an owned standalone git repository: %s" % dest)
    actual_repo = run(["git", "-C", str(dest), "remote", "get-url", "origin"], timeout=timeout)
    if normalize_repo_url(actual_repo) != normalize_repo_url(expected_repo):
        raise RuntimeError(
            "Cache origin mismatch for %s: expected %s, got %s" % (dest, expected_repo, actual_repo)
        )


def configure_blobless(dest: Path, timeout: int):
    run(["git", "-C", str(dest), "config", "core.repositoryformatversion", "1"], timeout=timeout)
    run(["git", "-C", str(dest), "config", "extensions.partialClone", "origin"], timeout=timeout)
    run(["git", "-C", str(dest), "config", "remote.origin.promisor", "true"], timeout=timeout)
    run(["git", "-C", str(dest), "config", "remote.origin.partialclonefilter", "blob:none"], timeout=timeout)


def fetch_spec(dest: Path, spec: str, sparse_paths, timeout: int, blobless: bool = False) -> str:
    """Fetch one commit or ref with the same sparse and blobless rules as a normal sync. Do not check out."""
    if sparse_paths:
        apply_sparse_checkout(dest, sparse_paths, timeout)
    use_blobless = wants_blobless_filter(sparse_paths, blobless, git_supports_fast_partial_clone())
    if use_blobless:
        configure_blobless(dest, timeout)
    run(build_fetch_cmd(dest, spec, use_blobless), timeout=timeout)
    sha = run(["git", "-C", str(dest), "rev-parse", "--verify", "FETCH_HEAD^{commit}"], timeout=timeout)
    if not SHA40.fullmatch(sha):
        raise RuntimeError("fetch of %s did not resolve to a commit (%s)" % (spec, sha))
    return sha.lower()


def checkout_sha(dest: Path, sha: str, timeout: int):
    run(
        ["git", "-C", str(dest), "-c", "advice.detachedHead=false", "checkout", "-f", sha],
        timeout=timeout,
    )


def fetch_into_repo(dest: Path, spec: str, sparse_paths, timeout: int, blobless: bool = False) -> str:
    sha = fetch_spec(dest, spec, sparse_paths, timeout, blobless=blobless)
    checkout_sha(dest, sha, timeout)
    return sha


def has_commit(dest: Path, sha: str) -> bool:
    res = subprocess.run(
        ["git", "-C", str(dest), "cat-file", "-t", sha],
        capture_output=True,
        text=True,
    )
    return res.returncode == 0 and res.stdout.strip() == "commit"


def collect_skill_diff(dest: Path, old_sha: str, new_sha: str, src, timeout: int):
    if not old_sha or not new_sha or old_sha == new_sha:
        return []
    paths = [item["path"] for item in src.get("skills", []) if item.get("path") and item["path"] != "."]
    cmd = ["git", "-C", str(dest), "diff", "--name-status", old_sha, new_sha]
    if paths:
        cmd.append("--")
        cmd.extend(paths)
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    if res.returncode != 0:
        return []
    return [line.strip() for line in res.stdout.splitlines() if line.strip()]


def sync_source(src, cache_root: Path, local_repo: Path = None, offline: bool = False, timeout: int = 120):
    sid = src["id"]
    dest = cache_root / sid
    if local_repo is not None:
        local_path = local_repo.expanduser().resolve(strict=True)
        if not local_path.is_dir():
            raise RuntimeError("Invalid --local-repo: %s" % local_path)
        return local_path, None, None, []

    commit = pin_of(src)
    if offline:
        cached = find_local_cache(sid, cache_root)
        sha = get_head_sha(cached, timeout) if cached else None
        if cached and commit and sha and sha.lower() != commit:
            raise RuntimeError(
                "offline cache for %s is %s, pin is %s; run without --offline to check out the pin"
                % (sid, sha, commit)
            )
        return cached, None, sha, []

    repo = src["repo"]
    spec = checkout_spec(src)
    sparse_paths = get_sparse_paths(src)
    blobless = bool(src.get("blobless"))
    cache_root.mkdir(parents=True, exist_ok=True)

    if os.path.lexists(dest):
        validate_existing_cache(dest, repo, timeout)
        old_sha = get_head_sha(dest, timeout)
        fetch_into_repo(dest, spec, sparse_paths, timeout, blobless=blobless)
    else:
        old_sha = None
        tmp_dir = Path(tempfile.mkdtemp(prefix=f".{sid}-tmp-", dir=str(cache_root)))
        try:
            run(["git", "-C", str(tmp_dir), "init", "-q"], timeout=timeout)
            run(["git", "-C", str(tmp_dir), "remote", "add", "origin", repo], timeout=timeout)
            fetch_into_repo(tmp_dir, spec, sparse_paths, timeout, blobless=blobless)
            os.rename(str(tmp_dir), str(dest))
        except Exception:
            shutil.rmtree(tmp_dir, ignore_errors=True)
            raise

    new_sha = get_head_sha(dest, timeout)
    if commit and (not new_sha or new_sha.lower() != commit):
        raise RuntimeError("checkout of %s is %s, pin is %s" % (sid, new_sha, commit))
    changed = collect_skill_diff(dest, old_sha, new_sha, src, timeout)
    return dest.resolve(), old_sha, new_sha, changed


def validate_target_dir(target_dir: Path, project_root: Path = None):
    if target_dir.is_symlink():
        raise RuntimeError("Refusing to link into symlink target directory: %s" % target_dir)
    if project_root is None:
        return
    proj_real = project_root.expanduser().resolve(strict=True)
    # Reject any symlink component between project_root and target_dir.
    cur = target_dir
    while True:
        if os.path.lexists(cur) and cur.is_symlink():
            raise RuntimeError("Refusing symlink component inside project target path: %s" % cur)
        if cur == cur.parent:
            break
        if os.path.lexists(cur) and cur.resolve() == proj_real:
            break
        cur = cur.parent
    target_dir.mkdir(parents=True, exist_ok=True)
    if not is_within(target_dir, proj_real):
        raise RuntimeError("Target directory escapes project root: %s (root: %s)" % (target_dir, proj_real))


def overlay_root(cache_root: Path, sid: str) -> Path:
    return cache_root / ("%s.overlay" % sid)


def skill_override(item):
    description = item.get("description_override")
    if isinstance(description, str):
        description = description.strip()
    else:
        description = None
    if not description:
        description = None
    manual = item.get("manual_only")
    manual_flag = True if manual is True else None
    return description, manual_flag


def materialize_overlay(origin: Path, dest: Path, description: str = None, manual: bool = None):
    """Write a kit-owned skill directory. Upstream files stay untouched; overridden files are real copies."""
    if dest.exists() or dest.is_symlink():
        if dest.is_symlink() or dest.is_file():
            dest.unlink()
        else:
            shutil.rmtree(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.mkdir()
    for child in origin.iterdir():
        target = dest / child.name
        if child.name == "SKILL.md":
            text = child.read_text(encoding="utf-8")
            target.write_text(skilllib.rewrite_skill_md(text, description=description, manual=manual), encoding="utf-8")
            continue
        if child.name == "agents" and manual is True and child.is_dir():
            target.mkdir()
            saw_yaml = False
            for sub in child.iterdir():
                if sub.name == "openai.yaml":
                    saw_yaml = True
                    patched = skilllib.rewrite_openai_yaml(sub.read_text(encoding="utf-8"), allow_implicit=False)
                    (target / sub.name).write_text(patched, encoding="utf-8")
                else:
                    (target / sub.name).symlink_to(sub.resolve())
            if not saw_yaml:
                (target / "openai.yaml").write_text(skilllib.manual_openai_yaml(), encoding="utf-8")
            continue
        target.symlink_to(child.resolve())
    if manual is True and not (origin / "agents").exists():
        (dest / "agents").mkdir()
        (dest / "agents" / "openai.yaml").write_text(skilllib.manual_openai_yaml(), encoding="utf-8")


def effective_origin(src, item, source_root: Path, cache_root: Path) -> Path:
    origin = (source_root / item["path"]).resolve()
    if not (origin / "SKILL.md").is_file():
        raise RuntimeError("Missing SKILL.md for %s at %s" % (item["name"], origin))
    description, manual = skill_override(item)
    if description is None and manual is None:
        return origin
    dest = overlay_root(cache_root, src["id"]) / item["name"]
    materialize_overlay(origin, dest, description=description, manual=manual)
    return dest.resolve()


def plan_links(src, source_root: Path, target_dir: Path, cache_root: Path, force: bool = False):
    sid = src["id"]
    plan = []
    for item in src["skills"]:
        name = item["name"]
        origin = effective_origin(src, item, source_root, cache_root)
        dst = target_dir / name
        if os.path.lexists(dst):
            if dst.is_symlink():
                try:
                    if dst.resolve() == origin:
                        plan.append((name, "ok", origin, dst, False))
                        continue
                except OSError:
                    pass
                if force or is_managed_symlink(dst, sid, cache_root):
                    plan.append((name, "relinked", origin, dst, True))
                    continue
                raise RuntimeError("Target exists and differs: %s (pass --force to relink)" % dst)
            raise RuntimeError("Refusing to overwrite non-symlink path: %s" % dst)
        plan.append((name, "linked", origin, dst, False))
    return plan


def apply_links(plan, target_dir: Path):
    target_dir.mkdir(parents=True, exist_ok=True)
    results = []
    for name, state, origin, dst, unlink_first in plan:
        if state == "ok":
            results.append((name, "ok", str(origin)))
            continue
        if unlink_first:
            dst.unlink()
        dst.symlink_to(origin, target_is_directory=True)
        results.append((name, state, str(origin)))
    return results


def write_pin(manifest_path: Path, source_id: str, sha: str):
    """Replace or insert the commit pin for one source without reformatting the rest of the file."""
    text = manifest_path.read_text(encoding="utf-8")
    lines = text.splitlines()
    needle = '"id": "%s"' % source_id
    idx = None
    for i, line in enumerate(lines):
        if needle in line:
            idx = i
            break
    if idx is None:
        raise RuntimeError("cannot find source %s in %s" % (source_id, manifest_path))
    commit_at = None
    ref_at = None
    for j in range(idx + 1, min(len(lines), idx + 30)):
        if '"id"' in lines[j]:
            break
        if '"commit"' in lines[j] and commit_at is None:
            commit_at = j
        if '"ref"' in lines[j] and ref_at is None:
            ref_at = j
    if commit_at is not None:
        prefix = re.match(r"^(\s*)", lines[commit_at]).group(1)
        lines[commit_at] = '%s"commit": "%s",' % (prefix, sha)
    elif ref_at is not None:
        prefix = re.match(r"^(\s*)", lines[ref_at]).group(1)
        lines.insert(ref_at + 1, '%s"commit": "%s",' % (prefix, sha))
    else:
        raise RuntimeError("source %s has neither ref nor commit" % source_id)
    manifest_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def ensure_cache_repo(src, cache_root: Path, timeout: int) -> Path:
    sid = src["id"]
    dest = cache_root / sid
    cache_root.mkdir(parents=True, exist_ok=True)
    if os.path.lexists(dest):
        validate_existing_cache(dest, src["repo"], timeout)
        return dest
    tmp_dir = Path(tempfile.mkdtemp(prefix=".%s-tmp-" % sid, dir=str(cache_root)))
    try:
        run(["git", "-C", str(tmp_dir), "init", "-q"], timeout=timeout)
        run(["git", "-C", str(tmp_dir), "remote", "add", "origin", src["repo"]], timeout=timeout)
        os.rename(str(tmp_dir), str(dest))
    except Exception:
        shutil.rmtree(tmp_dir, ignore_errors=True)
        raise
    return dest


def bump_source(src, manifest_path: Path, cache_root: Path, timeout: int, link: bool, target_dir: Path, project_root, force: bool):
    """Fetch ref's tip, print the skill diff against the current pin, then move the pin."""
    sid = src["id"]
    ref = src.get("ref", "main")
    old = pin_of(src) or None
    dest = ensure_cache_repo(src, cache_root, timeout)
    sparse_paths = get_sparse_paths(src)
    blobless = bool(src.get("blobless"))
    if old is None:
        old = get_head_sha(dest, timeout)
    new = fetch_spec(dest, ref, sparse_paths, timeout, blobless=blobless)
    changed = []
    if old and old != new:
        if not has_commit(dest, old):
            fetch_spec(dest, old, sparse_paths, timeout, blobless=blobless)
        changed = collect_skill_diff(dest, old, new, src, timeout)
    checkout_sha(dest, new, timeout)
    if old and old != new:
        print("[BUMP] %s: %s -> %s (%s)" % (sid, old[:12], new[:12], dest.resolve()))
        for entry in changed:
            print("  [diff] %s" % entry)
        if not changed:
            print("  [diff] (no changes under selected skill paths)")
    else:
        print("[UNCHANGED] %s @ %s" % (sid, new[:12]))
    src["commit"] = new
    snapshot_update = None
    if manifest_path.resolve() == MANIFEST.resolve() and SNAPSHOT.is_file():
        snapshot_update = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
        skilllib.refresh_snapshot_source(snapshot_update, src, dest)
    write_pin(manifest_path, sid, new)
    if snapshot_update is not None:
        SNAPSHOT.write_text(json.dumps(snapshot_update, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print("[SNAPSHOT] updated %s for %s" % (SNAPSHOT, sid))
    print("[PIN] %s commit=%s" % (sid, new))
    if link:
        validate_target_dir(target_dir, project_root=project_root)
        for name, state, origin in apply_links(
            plan_links(src, dest, target_dir, cache_root, force=force), target_dir
        ):
            print("  [%s] %s -> %s" % (state, name, origin))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--manifest", type=Path, default=MANIFEST)
    parser.add_argument("--source", help="Only process one source id from externals.json")
    parser.add_argument("--local-repo", type=Path, help="Use an existing local checkout offline (requires --source)")
    parser.add_argument("--target", type=Path, help="Override target skills directory (e.g. <project>/.agents/skills)")
    parser.add_argument("--project-root", type=Path, help="Enforce that --target stays physically inside this project root")
    parser.add_argument("--offline", action="store_true", help="Reuse local cache only; skip sources not cached locally")
    parser.add_argument("--link", action="store_true", help="Symlink selected skills into target skills directory")
    parser.add_argument("--force", action="store_true", help="Relink existing symlinks pointing elsewhere")
    parser.add_argument("--timeout", type=int, default=120, help="Per-git-command timeout in seconds")
    parser.add_argument("--list", action="store_true", help="List declared external sources and link status")
    parser.add_argument("--bump", metavar="SOURCE", help="Fetch ref tip, print the skill diff, and update that source's commit pin")
    args = parser.parse_args()

    data = load_manifest(args.manifest)
    cache_root = Path(data["cache_dir"]).expanduser()
    target_dir = (args.target or Path(data["target_skills_dir"])).expanduser()
    sources = data["sources"]

    if args.source:
        sources = [s for s in sources if s["id"] == args.source]
        if not sources:
            raise RuntimeError("Unknown source id: %s" % args.source)
    if args.local_repo and len(sources) != 1:
        raise RuntimeError("--local-repo requires --source matching exactly one source")
    if args.bump:
        if args.list or args.offline or args.local_repo:
            raise RuntimeError("--bump cannot be combined with --list, --offline, or --local-repo")
        if args.source and args.source != args.bump:
            raise RuntimeError("--bump %s does not match --source %s" % (args.bump, args.source))
        matched = [s for s in data["sources"] if s["id"] == args.bump]
        if len(matched) != 1:
            raise RuntimeError("Unknown source id: %s" % args.bump)
        return bump_source(
            matched[0],
            args.manifest,
            cache_root,
            args.timeout,
            link=args.link,
            target_dir=target_dir,
            project_root=args.project_root,
            force=args.force,
        )

    if args.list:
        for src in sources:
            sid = src["id"]
            cached = find_local_cache(sid, cache_root)
            sparse_label = ",".join(get_sparse_paths(src)) or "-"
            ref_label = src.get("ref", "main")
            pin = pin_of(src)
            pin_label = pin[:12] if pin else "-"
            head_sha = get_head_sha(cached, args.timeout) if cached else None
            head_label = head_sha[:12] if head_sha else "-"
            print(
                f"[{sid}] repo={src['repo']} ref={ref_label} pin={pin_label} head={head_label} "
                f"sparse={sparse_label} cached={cached or 'no'}"
            )
            for item in src["skills"]:
                dst = target_dir / item["name"]
                if dst.is_symlink():
                    if not dst.exists():
                        status = "broken"
                    else:
                        actual = dst.resolve()
                        upstream = (cached / item["path"]).resolve() if cached else None
                        overlay = (overlay_root(cache_root, sid) / item["name"]).resolve()
                        if actual == upstream or actual == overlay:
                            status = "linked"
                        else:
                            status = f"linked(other -> {actual})"
                elif dst.exists():
                    status = "exists"
                else:
                    status = "missing"
                print(f"  - {item['name']} ({item['path']}) [{status}]")
        return 0

    if args.link:
        validate_target_dir(target_dir, project_root=args.project_root)

    synced = []
    for src in sources:
        root, old_sha, new_sha, changed = sync_source(
            src,
            cache_root,
            local_repo=args.local_repo,
            offline=args.offline,
            timeout=args.timeout,
        )
        if root is None:
            print(f"[SKIPPED offline] {src['id']}: not cached locally; run without --offline on a GitHub-reachable host")
            continue
        synced.append((src, root, old_sha, new_sha, changed))

    # Preflight all link operations before mutating target_dir.
    planned = []
    if args.link:
        for src, root, _, _, _ in synced:
            planned.append((src, root, plan_links(src, root, target_dir, cache_root, force=args.force)))

    for idx, (src, root, old_sha, new_sha, changed) in enumerate(synced):
        if not args.local_repo and not args.offline and not pin_of(src):
            print("[UNPINNED] %s follows %s; pass --bump %s to pin a commit" % (src["id"], src.get("ref", "main"), src["id"]))
        if old_sha and new_sha and old_sha != new_sha:
            print(f"[UPDATED] {src['id']}: {old_sha[:12]} -> {new_sha[:12]} ({root})")
            for entry in changed:
                print(f"  [diff] {entry}")
        else:
            rev_note = f" @ {new_sha[:12]}" if new_sha else ""
            print(f"[SYNCED] {src['id']}{rev_note} -> {root}")
        if args.link:
            for name, state, origin in apply_links(planned[idx][2], target_dir):
                print(f"  [{state}] {name} -> {origin}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"sync-externals failed: {exc}", file=sys.stderr)
        sys.exit(2)
