#!/usr/bin/env python3
"""Sync curated external native coding skills defined in externals.json.

Keeps agent-kit free of git submodules and avoids cloning giant monorepos in full
by using sparse-checkout when sparse_subdir is declared.

Examples:
  python3 scripts/sync-externals.py --list
  python3 scripts/sync-externals.py --link
  python3 scripts/sync-externals.py --source pstack --link
  python3 scripts/sync-externals.py --target /path/to/project/.agents/skills --offline --link
"""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "externals.json"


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


def sync_source(src, cache_root: Path, local_repo: Path = None, offline: bool = False, timeout: int = 120):
    sid = src["id"]
    dest = cache_root / sid
    if local_repo is not None:
        local_path = local_repo.expanduser().resolve(strict=True)
        if not local_path.is_dir():
            raise RuntimeError("Invalid --local-repo: %s" % local_path)
        return local_path

    if offline:
        return find_local_cache(sid, cache_root)

    repo = src["repo"]
    ref = src.get("ref", "main")
    sparse_paths = get_sparse_paths(src)
    cache_root.mkdir(parents=True, exist_ok=True)

    if os.path.lexists(dest):
        validate_existing_cache(dest, repo, timeout)
        if sparse_paths:
            apply_sparse_checkout(dest, sparse_paths, timeout)
        run(["git", "-C", str(dest), "fetch", "--depth", "1", "origin", ref], timeout=timeout)
        run(["git", "-C", str(dest), "checkout", "-f", "FETCH_HEAD"], timeout=timeout)
    else:
        cmd = ["git", "clone", "--depth", "1", "--branch", ref]
        if sparse_paths:
            if git_supports_fast_partial_clone():
                cmd.append("--filter=blob:none")
            cmd.append("--no-checkout")
        cmd.extend([repo, str(dest)])
        run(cmd, timeout=timeout)
        if sparse_paths:
            apply_sparse_checkout(dest, sparse_paths, timeout)
            run(["git", "-C", str(dest), "checkout", "-f", "HEAD"], timeout=timeout)
    return dest.resolve()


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


def plan_links(src, source_root: Path, target_dir: Path, cache_root: Path, force: bool = False):
    sid = src["id"]
    plan = []
    for item in src["skills"]:
        name = item["name"]
        origin = (source_root / item["path"]).resolve()
        if not (origin / "SKILL.md").is_file():
            raise RuntimeError("Missing SKILL.md for %s at %s" % (name, origin))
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

    if args.list:
        for src in sources:
            sid = src["id"]
            cached = find_local_cache(sid, cache_root)
            sparse_label = ",".join(get_sparse_paths(src)) or "-"
            print(f"[{sid}] repo={src['repo']} sparse={sparse_label} cached={cached or 'no'}")
            for item in src["skills"]:
                dst = target_dir / item["name"]
                if dst.is_symlink():
                    if not dst.exists():
                        status = "broken"
                    else:
                        actual = dst.resolve()
                        if cached and actual == (cached / item["path"]).resolve():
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
        root = sync_source(src, cache_root, local_repo=args.local_repo, offline=args.offline, timeout=args.timeout)
        if root is None:
            print(f"[SKIPPED offline] {src['id']}: not cached locally; run without --offline on a GitHub-reachable host")
            continue
        synced.append((src, root))

    # Preflight all link operations before mutating target_dir.
    planned = []
    if args.link:
        for src, root in synced:
            planned.append((src, root, plan_links(src, root, target_dir, cache_root, force=args.force)))

    for idx, (src, root) in enumerate(synced):
        print(f"[SYNCED] {src['id']} -> {root}")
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
