#!/usr/bin/env python3
"""Lint the curated skill catalog.

Fails when two installed skills share a name, when name_collisions disagrees
with the manifest, or when a host's model-invocable name+description total
exceeds its budget. Similar descriptions warn unless the pair is allowlisted.
Manual-only skills (disable-model-invocation, or Codex allow_implicit_invocation
false) stay out of that host's budget.

The default Codex budget is 5400 characters, under the ~5440 character catalog
window (about 2% of context) past which Codex truncates descriptions and then
drops whole skills.

Examples:
  python3 scripts/check-skills.py
  python3 scripts/check-skills.py --jaccard 0.5 --strict
  python3 scripts/check-skills.py --candidate /path/to/skill --candidate-source mattpocock-skills
  python3 scripts/check-skills.py --include-group life
"""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import skilllib

ROOT = Path(__file__).resolve().parent.parent


def load_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def group_skills(root: Path):
    groups = root / "groups"
    if not groups.is_dir():
        return
    for group in sorted(path for path in groups.iterdir() if path.is_dir()):
        for skill in sorted(path for path in group.iterdir() if path.is_dir()):
            if (skill / "SKILL.md").is_file():
                yield group.name, skill


def record_from_dir(path: Path, source: str, group, upstream_description: str = None):
    rec = skilllib.read_skill_dir(path)
    description = rec["description"]
    return {
        "name": rec["name"],
        "dir_name": path.name,
        "source": source,
        "group": group,
        "path": str(path),
        "description": description,
        "upstream_description": upstream_description if upstream_description is not None else description,
        "disable_model_invocation": rec["disable_model_invocation"],
        "allow_implicit_invocation": rec["allow_implicit_invocation"],
    }


def apply_item_flags(record, item):
    override = item.get("description_override")
    if isinstance(override, str) and override.strip():
        record["description"] = override.strip()
    if item.get("manual_only") is True:
        record["disable_model_invocation"] = True
        record["allow_implicit_invocation"] = False
    return record


def assemble(root: Path, manifest: dict, snapshot: dict, candidate: Path = None, candidate_source: str = "candidate", candidate_name: str = None):
    records = []
    problems = []
    skills_dir = root / "skills"
    if skills_dir.is_dir():
        for path in sorted(item for item in skills_dir.iterdir() if item.is_dir()):
            if not (path / "SKILL.md").is_file():
                continue
            rec = record_from_dir(path, "built-in", None)
            if rec["name"] != path.name:
                problems.append("built-in directory %s has frontmatter name %s" % (path.name, rec["name"]))
            records.append(rec)

    snap_sources = (snapshot or {}).get("sources") or {}
    for src in manifest.get("sources") or []:
        sid = src["id"]
        snap = snap_sources.get(sid)
        if snap is None:
            problems.append("catalog snapshot has no source %s" % sid)
            continue
        manifest_commit = str(src.get("commit") or "").lower()
        snap_commit = str(snap.get("commit") or "").lower()
        if manifest_commit and snap_commit and manifest_commit != snap_commit:
            problems.append("snapshot for %s is %s but externals.json pins %s" % (sid, snap_commit[:12], manifest_commit[:12]))
        snap_skills = snap.get("skills") or {}
        for item in src.get("skills") or []:
            cached = snap_skills.get(item["name"])
            if not cached:
                problems.append("snapshot for %s is missing %s" % (sid, item["name"]))
                continue
            upstream = cached.get("description") or ""
            record = {
                "name": item["name"],
                "dir_name": item["name"],
                "source": sid,
                "group": None,
                "path": item.get("path") or "",
                "description": upstream,
                "upstream_description": upstream,
                "disable_model_invocation": bool(cached.get("disable_model_invocation")),
                "allow_implicit_invocation": cached.get("allow_implicit_invocation"),
            }
            front_name = cached.get("frontmatter_name")
            if front_name and front_name != item["name"]:
                problems.append("%s/%s frontmatter name is %s" % (sid, item["name"], front_name))
            records.append(apply_item_flags(record, item))

    for group, path in group_skills(root):
        rec = record_from_dir(path, "group:%s" % group, group)
        if rec["name"] != path.name:
            problems.append("group %s directory %s has frontmatter name %s" % (group, path.name, rec["name"]))
        records.append(rec)

    if candidate is not None:
        rec = record_from_dir(candidate, candidate_source, None)
        if candidate_name:
            rec["name"] = candidate_name
        rec["candidate"] = True
        records.append(rec)
    return records, problems


def duplicate_problems(records):
    found = {}
    for rec in records:
        found.setdefault(rec["name"], []).append(rec)
    problems = []
    for name, group in sorted(found.items()):
        if len(group) < 2:
            continue
        where = ", ".join("%s:%s" % (rec["source"], rec["path"]) for rec in group)
        problems.append("duplicate skill name %s (%s)" % (name, where))
    return problems


def collision_problems(manifest):
    problems = []
    selected = {}
    known_sources = set()
    for src in manifest.get("sources") or []:
        known_sources.add(src["id"])
        for item in src.get("skills") or []:
            selected.setdefault(item["name"], []).append((src["id"], item.get("path") or ""))
    for entry in manifest.get("name_collisions") or []:
        name = entry.get("name")
        present = entry.get("present_in") or {}
        chosen = entry.get("selected", None)
        if not name or len(present) < 2:
            problems.append("name collision %s needs a name and at least two sources" % (name or "?"))
            continue
        unknown = [sid for sid in present if sid not in known_sources]
        if unknown:
            problems.append("name collision %s lists unknown source %s" % (name, ", ".join(unknown)))
        if chosen is not None and chosen not in present:
            problems.append("name collision %s selects %s which is not in present_in" % (name, chosen))
            continue
        actual = selected.get(name, [])
        actual_sources = [sid for sid, _ in actual]
        if chosen is None:
            if actual_sources:
                problems.append("name collision %s is not selected, but manifest includes it from %s" % (name, ", ".join(actual_sources)))
            continue
        if actual_sources != [chosen]:
            shown = ", ".join(actual_sources) if actual_sources else "(none)"
            problems.append("name collision %s selects %s, manifest has %s" % (name, chosen, shown))
            continue
        expected_path = present.get(chosen)
        actual_path = actual[0][1]
        if expected_path and actual_path != expected_path:
            problems.append("name collision %s path for %s is %s, manifest has %s" % (name, chosen, expected_path, actual_path))
    return problems


def host_counts(record, host_cfg, include_groups):
    if record.get("group") and record["group"] not in include_groups:
        return False
    if host_cfg.get("exclude_disable_model_invocation") and record["disable_model_invocation"]:
        return False
    if host_cfg.get("exclude_allow_implicit_false") and record["allow_implicit_invocation"] is False:
        return False
    return True


def budget_lines(records, budgets, include_groups):
    lines = []
    failures = []
    hosts = (budgets or {}).get("hosts") or {}
    if not hosts:
        hosts = {
            "codex": {
                "budget": 5400,
                "exclude_disable_model_invocation": True,
                "exclude_allow_implicit_false": True,
            }
        }
    for host, cfg in hosts.items():
        upstream = 0
        effective = 0
        count = 0
        for rec in records:
            if not host_counts(rec, cfg, include_groups):
                continue
            count += 1
            upstream += skilllib.catalog_chars(rec["name"], rec["upstream_description"])
            effective += skilllib.catalog_chars(rec["name"], rec["description"])
        budget = cfg.get("budget")
        if budget is None:
            status = "no-limit"
        elif effective > int(budget):
            status = "over"
            failures.append("%s catalog is %s characters, budget is %s" % (host, effective, budget))
        else:
            status = "ok"
        budget_text = "-" if budget is None else str(budget)
        lines.append(
            "SUMMARY host=%s upstream=%s effective=%s budget=%s status=%s invocables=%s"
            % (host, upstream, effective, budget_text, status, count)
        )
    installed = sum(skilllib.catalog_chars(rec["name"], rec["upstream_description"]) for rec in records if not rec.get("group"))
    lines.append("SUMMARY host=all-installed upstream=%s effective=%s budget=- status=info invocables=%s" % (
        installed,
        sum(skilllib.catalog_chars(rec["name"], rec["description"]) for rec in records if not rec.get("group")),
        len([rec for rec in records if not rec.get("group")]),
    ))
    return lines, failures


def similarity_warnings(records, threshold: float, allowlist: set, include_groups):
    chosen = [rec for rec in records if not rec.get("group") or rec["group"] in include_groups]
    warnings = []
    for i, left in enumerate(chosen):
        for right in chosen[i + 1:]:
            if left["name"] == right["name"]:
                continue
            score = skilllib.jaccard(left["description"], right["description"])
            if score is None or score < threshold:
                continue
            pair = tuple(sorted((left["name"], right["name"])))
            if pair in allowlist:
                continue
            warnings.append("WARN similar %s ~ %s jaccard=%.3f" % (pair[0], pair[1], score))
    return warnings


def override_lines(records):
    lines = []
    for rec in records:
        if rec["description"] == rec["upstream_description"]:
            continue
        lines.append(
            "OVERRIDE name=%s upstream_description_chars=%s effective_description_chars=%s"
            % (rec["name"], len(rec["upstream_description"]), len(rec["description"]))
        )
    return lines


def skill_table(records, budgets, include_groups):
    codex = ((budgets or {}).get("hosts") or {}).get("codex") or {
        "exclude_disable_model_invocation": True,
        "exclude_allow_implicit_false": True,
    }
    rows = ["name\tsource\tgroup\tmanual_codex\tupstream_chars\teffective_chars"]
    for rec in records:
        manual = not host_counts(rec, codex, include_groups) and (not rec.get("group") or rec["group"] in include_groups)
        if rec.get("group") and rec["group"] not in include_groups:
            manual = True
        rows.append(
            "%s\t%s\t%s\t%s\t%s\t%s"
            % (
                rec["name"],
                rec["source"],
                rec.get("group") or "-",
                "yes" if manual else "no",
                skilllib.catalog_chars(rec["name"], rec["upstream_description"]),
                skilllib.catalog_chars(rec["name"], rec["description"]),
            )
        )
    return rows


def scan_cache(manifest, cache_root: Path):
    """Fail when a local checkout contains a same-named skill across sources that name_collisions does not list."""
    problems = []
    present = {}
    for src in manifest.get("sources") or []:
        root = cache_root / src["id"]
        if not root.is_dir():
            print("SKIP scan: %s is not cached at %s" % (src["id"], root))
            continue
        for skill_md in root.rglob("SKILL.md"):
            if any(part == ".git" for part in skill_md.parts):
                continue
            try:
                fm = skilllib.parse_frontmatter(skill_md.read_text(encoding="utf-8"))
            except OSError:
                continue
            name = (fm.get("name") or skill_md.parent.name).strip()
            present.setdefault(name, set()).add(src["id"])
    declared = {}
    for entry in manifest.get("name_collisions") or []:
        declared[entry.get("name")] = set((entry.get("present_in") or {}))
    for name, sources in sorted(present.items()):
        if len(sources) < 2:
            continue
        if not sources <= declared.get(name, set()):
            problems.append(
                "cached skills named %s appear in %s without a covering name_collisions entry"
                % (name, ", ".join(sorted(sources)))
            )
    return problems


def write_snapshot(manifest, snapshot_path: Path, cache_root: Path, only_source: str = None):
    snapshot = {}
    if snapshot_path.is_file():
        snapshot = load_json(snapshot_path)
    wrote = False
    for src in manifest.get("sources") or []:
        if only_source and src["id"] != only_source:
            continue
        checkout = cache_root / src["id"]
        if not checkout.is_dir():
            raise RuntimeError("cannot refresh snapshot; %s is not checked out at %s" % (src["id"], checkout))
        skilllib.refresh_snapshot_source(snapshot, src, checkout)
        wrote = True
    if not wrote:
        raise RuntimeError("no source matched --source for snapshot refresh")
    snapshot_path.parent.mkdir(parents=True, exist_ok=True)
    snapshot_path.write_text(json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("WROTE %s" % snapshot_path)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--snapshot", type=Path)
    parser.add_argument("--budgets", type=Path)
    parser.add_argument("--allowlist", type=Path)
    parser.add_argument("--jaccard", type=float)
    parser.add_argument("--include-group", action="append", default=[], help="Count this optional group in host budgets")
    parser.add_argument("--candidate", type=Path, help="Extra skill directory to score as if it were added")
    parser.add_argument("--candidate-source", default="candidate")
    parser.add_argument("--candidate-name")
    parser.add_argument("--strict", action="store_true", help="Fail when a similar-description warning is not allowlisted")
    parser.add_argument("--scan-cache", action="store_true", help="Also compare SKILL.md names inside local source checkouts")
    parser.add_argument("--write-snapshot", action="store_true", help="Refresh catalog/upstream-frontmatter.json from the local checkout")
    parser.add_argument("--source", help="With --write-snapshot, refresh one source id")
    args = parser.parse_args()

    root = args.root.expanduser().resolve()
    manifest_path = args.manifest or (root / "externals.json")
    snapshot_path = args.snapshot or (root / "catalog" / "upstream-frontmatter.json")
    budgets_path = args.budgets or (root / "catalog" / "budgets.json")
    allow_path = args.allowlist or (root / "catalog" / "overlap-allow.txt")
    manifest = load_json(manifest_path)
    if args.write_snapshot:
        cache_root = Path(manifest["cache_dir"]).expanduser()
        write_snapshot(manifest, snapshot_path, cache_root, only_source=args.source)
        return 0

    snapshot = load_json(snapshot_path) if snapshot_path.is_file() else {"sources": {}}
    budgets = load_json(budgets_path) if budgets_path.is_file() else {}
    threshold = args.jaccard if args.jaccard is not None else float(budgets.get("jaccard_threshold", 0.5))
    allowlist = skilllib.load_allowlist(allow_path)
    include_groups = set(args.include_group or [])

    records, problems = assemble(
        root,
        manifest,
        snapshot,
        candidate=args.candidate,
        candidate_source=args.candidate_source,
        candidate_name=args.candidate_name,
    )
    problems.extend(duplicate_problems(records))
    problems.extend(collision_problems(manifest))
    if args.scan_cache:
        problems.extend(scan_cache(manifest, Path(manifest["cache_dir"]).expanduser()))

    warnings = similarity_warnings(records, threshold, allowlist, include_groups)
    lines, budget_failures = budget_lines(records, budgets, include_groups)
    problems.extend(budget_failures)

    print("catalog threshold=%.2f skills=%s" % (threshold, len(records)))
    for line in override_lines(records):
        print(line)
    for line in lines:
        print(line)
    print("TABLE")
    for row in skill_table(records, budgets, include_groups):
        print(row)
    for warning in warnings:
        print(warning)
    for problem in problems:
        print("FAIL %s" % problem)
    if args.strict and warnings:
        for warning in warnings:
            print("FAIL %s" % warning)
        return 1
    return 1 if problems else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("check-skills failed: %s" % exc, file=sys.stderr)
        sys.exit(2)
