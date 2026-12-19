#!/usr/bin/env python3
"""Install independent user files and link only the selected clients (offline)."""
import argparse
import os
import sys
from contextlib import ExitStack
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLIENTS = {
    "codex": ".codex/AGENTS.md",
    "claude": ".claude/CLAUDE.md",
    "gemini": ".gemini/GEMINI.md",
    "antigravity": ".gemini/GEMINI.md",
    "pi": ".pi/agent/AGENTS.md",
    "trae": ".trae/AGENTS.md",
    "opencode": ".config/opencode/AGENTS.md",
    "copilot": ".copilot/copilot-instructions.md",
}


def install(home, clients, dry_run):
    rules = home / ".agents/AGENTS.md"
    lead = home / ".agents/skills/lead"
    links = {home / CLIENTS[name]: rules for name in clients}
    if "claude" in clients:
        links[home / ".claude/skills/lead"] = lead

    # Preflight every destination before creating files or following a client path.
    for target in [rules, lead, *links]:
        for parent in target.relative_to(home).parents:
            folder = home / parent
            if folder.is_symlink() or (folder.exists() and not folder.is_dir()):
                raise ValueError(f"Unsafe parent directory: {folder}")
    copies = {}
    if rules.is_symlink() or (rules.exists() and not rules.is_file()):
        raise ValueError(f"Expected a local instructions file: {rules}")
    if not rules.exists():
        copies[rules] = ROOT / "shared/AGENTS.md"
    else:
        print(f"Keeping existing instructions: {rules}")

    if lead.is_symlink():
        raise ValueError(f"Expected a local skill directory: {lead}")
    if lead.exists():
        for part in ("SKILL.md", "agents", "agents/openai.yaml"):
            if (lead / part).is_symlink():
                raise ValueError(f"Unexpected skill symlink: {lead / part}")
        if not (lead / "SKILL.md").is_file() or not (lead / "agents/openai.yaml").is_file():
            raise ValueError(f"Incomplete existing skill: {lead}")
        print(f"Keeping existing skill: {lead}")
    else:
        for part in ("SKILL.md", "agents/openai.yaml"):
            copies[lead / part] = ROOT / "skills/lead" / part

    pending = {}
    for path, target in links.items():
        if not os.path.lexists(path):
            pending[path] = target
        elif not path.is_symlink() or path.resolve() != target:
            raise ValueError(f"Existing client file or unrelated link: {path}")

    with ExitStack() as undo:
        for dest, source in copies.items():
            print(f"Copy {source} -> {dest}")
            if not dry_run:
                dest.parent.mkdir(parents=True, exist_ok=True)
                with dest.open("xb") as out:
                    undo.callback(dest.unlink)
                    out.write(source.read_bytes())
        for dest, source in pending.items():
            print(f"Link {dest} -> {source}")
            if not dry_run:
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.symlink_to(os.path.relpath(source, dest.parent))
                undo.callback(dest.unlink)
        undo.pop_all()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clients", choices=CLIENTS, nargs="+")
    parser.add_argument("--dry-run", action="store_true")
    opts = parser.parse_args()
    try:
        install(Path.home().resolve(strict=True), opts.clients, opts.dry_run)
    except (OSError, ValueError, RuntimeError) as exc:
        sys.exit(f"Installation failed: {exc}")
