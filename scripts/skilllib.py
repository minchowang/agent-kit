"""Shared skill frontmatter, overlay, and catalog helpers.

Used by sync-externals.py and check-skills.py. Descriptions stored here are the
installed text after kit overrides; upstream wording stays in the git checkout
and in catalog/upstream-frontmatter.json.
"""
import json
import re
from pathlib import Path

TOKEN = re.compile(r"[a-z0-9]+")
ALLOW_IMPLICIT = re.compile(r"^(\s*)allow_implicit_invocation\s*:\s*\S+\s*$", re.M)


def flag_true(value) -> bool:
    return str(value).strip().lower() in ("true", "yes", "1")


def parse_frontmatter(text: str) -> dict:
    """Parse a SKILL.md frontmatter block. Folded descriptions become one line."""
    if not text.startswith("---"):
        return {}
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return {}
    end = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end = i
            break
    if end is None:
        return {}
    data = {}
    i = 1
    while i < end:
        line = lines[i]
        if not line.strip() or line[0] in " \t" or line.startswith("#") or ":" not in line:
            i += 1
            continue
        key, val = line.split(":", 1)
        key = key.strip()
        val = val.strip()
        if val in (">", ">-", "|", "|-", "|+"):
            i += 1
            parts = []
            while i < end and lines[i].startswith((" ", "\t")):
                piece = lines[i].strip()
                if piece:
                    parts.append(piece)
                i += 1
            data[key] = " ".join(parts)
            continue
        if val.startswith('"'):
            try:
                data[key] = json.loads(val)
            except json.JSONDecodeError:
                data[key] = val.strip('"')
        elif len(val) >= 2 and val.startswith("'") and val.endswith("'"):
            data[key] = val[1:-1].replace("''", "'")
        else:
            data[key] = val
        i += 1
    return data


def parse_allow_implicit(text: str):
    """Return True/False when openai.yaml sets the flag, else None."""
    match = None
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("allow_implicit_invocation:"):
            match = stripped.split(":", 1)[1].strip().strip("\"'")
            break
    if match is None:
        return None
    if match.lower() in ("true", "yes", "1"):
        return True
    if match.lower() in ("false", "no", "0"):
        return False
    return None


def _split_frontmatter(text: str):
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        raise ValueError("SKILL.md is missing frontmatter")
    end = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end = i
            break
    if end is None:
        raise ValueError("SKILL.md frontmatter has no closing marker")
    body = "\n".join(lines[1:end])
    rest = "\n".join(lines[end:])
    return body, rest


def _replace_yaml_key(body: str, key: str, new_line: str) -> str:
    lines = body.splitlines()
    out = []
    found = False
    i = 0
    while i < len(lines):
        line = lines[i]
        if not found and line.startswith(key + ":") and (not line or line[0] not in " \t"):
            found = True
            out.append(new_line)
            i += 1
            while i < len(lines) and lines[i].startswith((" ", "\t")):
                i += 1
            continue
        out.append(line)
        i += 1
    if not found:
        out.append(new_line)
    return "\n".join(out)


def rewrite_skill_md(text: str, description: str = None, manual: bool = None) -> str:
    """Return SKILL.md with an optional description override and manual-only flag.

    manual=True sets disable-model-invocation. manual=None leaves that flag alone.
    The rest of the file, including the body, is kept.
    """
    body, rest = _split_frontmatter(text)
    if description is not None:
        body = _replace_yaml_key(body, "description", "description: " + json.dumps(description, ensure_ascii=False))
    if manual is True:
        body = _replace_yaml_key(body, "disable-model-invocation", "disable-model-invocation: true")
    return "---\n" + body.strip("\n") + "\n" + rest + ("\n" if text.endswith("\n") else "")


def manual_openai_yaml() -> str:
    return "policy:\n  allow_implicit_invocation: false\n"


def rewrite_openai_yaml(text: str, allow_implicit: bool) -> str:
    value = "true" if allow_implicit else "false"
    lines = text.splitlines()
    out = []
    found = False
    for line in lines:
        if line.strip().startswith("allow_implicit_invocation:"):
            indent = re.match(r"^(\s*)", line).group(1) or "  "
            out.append("%sallow_implicit_invocation: %s" % (indent, value))
            found = True
        else:
            out.append(line)
    if not found:
        inserted = False
        rebuilt = []
        for line in out:
            rebuilt.append(line)
            if not inserted and re.match(r"^policy\s*:\s*$", line):
                rebuilt.append("  allow_implicit_invocation: %s" % value)
                inserted = True
        if not inserted:
            if rebuilt and rebuilt[-1].strip():
                rebuilt.append("")
            rebuilt.append("policy:")
            rebuilt.append("  allow_implicit_invocation: %s" % value)
        out = rebuilt
    return "\n".join(out).rstrip() + "\n"


def read_skill_dir(path: Path) -> dict:
    skill_md = path / "SKILL.md"
    if not skill_md.is_file():
        raise FileNotFoundError("missing SKILL.md at %s" % path)
    fm = parse_frontmatter(skill_md.read_text(encoding="utf-8"))
    allow = None
    openai = path / "agents" / "openai.yaml"
    if openai.is_file():
        allow = parse_allow_implicit(openai.read_text(encoding="utf-8"))
    return {
        "name": (fm.get("name") or path.name).strip(),
        "description": fm.get("description") or "",
        "disable_model_invocation": flag_true(fm.get("disable-model-invocation")),
        "allow_implicit_invocation": allow,
    }


def tokens(text: str) -> set:
    return {item for item in TOKEN.findall((text or "").lower()) if len(item) > 2}


def jaccard(left: str, right: str):
    """Return token Jaccard, or None when either side has fewer than 4 tokens."""
    a, b = tokens(left), tokens(right)
    if len(a) < 4 or len(b) < 4:
        return None
    union = a | b
    if not union:
        return None
    return len(a & b) / len(union)


def load_allowlist(path: Path) -> set:
    pairs = set()
    if not path.is_file():
        return pairs
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) != 2:
            raise ValueError("%s:%s allowlist entries need two skill names" % (path, lineno))
        pairs.add(tuple(sorted(parts)))
    return pairs


def catalog_chars(name: str, description: str) -> int:
    return len(name or "") + len(description or "")


def refresh_snapshot_source(snapshot: dict, source: dict, checkout: Path) -> dict:
    """Replace one source in the frontmatter snapshot from a checked-out tree."""
    skills = {}
    for item in source.get("skills") or []:
        origin = checkout / item["path"]
        rec = read_skill_dir(origin)
        skills[item["name"]] = {
            "path": item["path"],
            "description": rec["description"],
            "disable_model_invocation": rec["disable_model_invocation"],
            "allow_implicit_invocation": rec["allow_implicit_invocation"],
            "frontmatter_name": rec["name"],
        }
    snapshot.setdefault("version", 1)
    snapshot.setdefault("sources", {})[source["id"]] = {
        "commit": (source.get("commit") or "").lower() or None,
        "skills": skills,
    }
    return snapshot
