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


def find_local_cache(sid: str, cache_root: Path):
    candidates = [
        cache_root / sid,
        Path("~/.agents/vendor").expanduser() / sid,
    ]
    for path in candidates:
        if path.is_dir():
            return path.resolve()
    return None


def sync_source(src, cache_root: Path, local_repo: Path = None, offline: bool = False, timeout: int = 120):
    sid = src["id"]
    dest = cache_root / sid
    if local_repo is not None:
        local_path = local_repo.expanduser().resolve(strict=True)
        if not local_path.is_dir():
            raise RuntimeError("Invalid --local-repo: %s" % local_path)
        return local_path

    if offline:
        cached = find_local_cache(sid, cache_root)
        if cached is None:
            return None
        return cached

    repo = src["repo"]
    ref = src.get("ref", "main")
    sparse = src.get("sparse_subdir")
    cache_root.mkdir(parents=True, exist_ok=True)

    if (dest / ".git").exists():
        run(["git", "-C", str(dest), "fetch", "--depth", "1", "origin", ref], timeout=timeout)
        run(["git", "-C", str(dest), "checkout", "-f", "FETCH_HEAD"], timeout=timeout)
    else:
        if dest.exists():
            raise RuntimeError("Cache path exists but is not a git repo: %s" % dest)
        cmd = ["git", "clone", "--depth", "1", "--branch", ref]
        if sparse:
            cmd.extend(["--filter=blob:none", "--no-checkout"])
        cmd.extend([repo, str(dest)])
        run(cmd, timeout=timeout)
        if sparse:
            run(["git", "-C", str(dest), "config", "core.sparseCheckout", "true"], timeout=timeout)
            sparse_file = dest / ".git" / "info" / "sparse-checkout"
            sparse_file.parent.mkdir(parents=True, exist_ok=True)
            sparse_file.write_text(sparse.strip("/") + "/\n", encoding="utf-8")
            run(["git", "-C", str(dest), "checkout", "-f", "HEAD"], timeout=timeout)
    return dest


def link_skills(src, source_root: Path, target_dir: Path, force: bool = False):
    target_dir.mkdir(parents=True, exist_ok=True)
    linked = []
    for item in src["skills"]:
        name = item["name"]
        origin = (source_root / item["path"]).resolve()
        if not (origin / "SKILL.md").is_file():
            raise RuntimeError("Missing SKILL.md for %s at %s" % (name, origin))
        dst = target_dir / name
        if os.path.lexists(dst):
            if dst.is_symlink() and dst.resolve() == origin:
                linked.append((name, "ok", str(origin)))
                continue
            if not force:
                raise RuntimeError("Target exists and differs: %s (pass --force to relink)" % dst)
            if dst.is_symlink():
                dst.unlink()
            else:
                raise RuntimeError("Refusing to overwrite non-symlink directory: %s" % dst)
        dst.symlink_to(origin, target_is_directory=True)
        linked.append((name, "linked", str(origin)))
    return linked


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--manifest", type=Path, default=MANIFEST)
    parser.add_argument("--source", help="Only process one source id from externals.json")
    parser.add_argument("--local-repo", type=Path, help="Use an existing local checkout offline (requires --source)")
    parser.add_argument("--target", type=Path, help="Override target skills directory (e.g. <project>/.agents/skills)")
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
            print(f"[{sid}] repo={src['repo']} sparse={src.get('sparse_subdir') or '-'} cached={cached or 'no'}")
            for item in src["skills"]:
                dst = target_dir / item["name"]
                status = "linked" if dst.is_symlink() and dst.exists() else ("exists" if dst.exists() else "missing")
                print(f"  - {item['name']} ({item['path']}) [{status}]")
        return 0

    for src in sources:
        root = sync_source(src, cache_root, local_repo=args.local_repo, offline=args.offline, timeout=args.timeout)
        if root is None:
            print(f"[SKIPPED offline] {src['id']}: not cached locally; run without --offline on a GitHub-reachable host")
            continue
        print(f"[SYNCED] {src['id']} -> {root}")
        if args.link:
            for name, state, origin in link_skills(src, root, target_dir, force=args.force):
                print(f"  [{state}] {name} -> {origin}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"sync-externals failed: {exc}", file=sys.stderr)
        sys.exit(2)
