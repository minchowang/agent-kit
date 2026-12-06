#!/usr/bin/env python3
"""列出一次改动里的不兼容变更和行为参数变化，有不兼容变更却没写进说明时退出码为 1。

用法：python3 scripts/change-check.py [--repo 目录] [--base 分支] [--note PR描述文件]
对比 base 与当前工作区（含未提交的改动，不含未跟踪的文件）。base 默认依次取 origin/HEAD、main、master。
不兼容变更：依赖大版本升级、proto 和 thrift 删字段或改类型、删接口方法、proto 枚举改号、表删列或改列类型、改分区。
说明里写了「不兼容变更」或「breaking」才算已说明，来源是 --note 文件和 base 之后的提交说明。
"""
import json
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

REPO = "."
KEYWORDS = re.compile(r"timeout|time_out|retry|retries|concurren|parallel|pool|qps|rate|limit|batch|ttl|interval|thread"
                      r"|memory|executor|cores|shuffle|partitions|buffer|capacity|window|delay", re.I)
ACK = re.compile(r"(?<!无)(?<!没有)(?<!不含)(?<!no )(?<!non-)(?:不兼容|breaking)", re.I)


def git(*args, check=True):
    r = subprocess.run(["git", "-C", REPO, "-c", "core.quotePath=false", *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit(f"change-check：git {' '.join(args)} 失败：{r.stderr.strip()}")
    return r


def resolve_base(base):
    for ref in ([base] if base else ["origin/HEAD", "main", "master"]):
        if git("rev-parse", "--verify", "-q", ref, check=False).returncode == 0:
            return git("merge-base", ref, "HEAD").stdout.strip(), ref
    raise SystemExit("change-check：找不到对比基线，请用 --base 指定")


def old_text(mb, path):
    r = git("show", f"{mb}:{path}", check=False)
    return r.stdout if r.returncode == 0 else ""


def new_text(path):
    full = os.path.join(REPO, path)
    if not os.path.isfile(full):
        return ""
    with open(full, encoding="utf-8", errors="replace") as f:
        return f.read()


# ---------- 依赖 ----------

def ver_key(v):
    m = re.search(r"(\d+)(?:\.(\d+))?", v or "")
    return (int(m.group(1)), int(m.group(2) or 0)) if m else None


def is_major_bump(old, new):
    a, b = ver_key(old), ver_key(new)
    if not a or not b:
        return False
    return a[0] != b[0] or (a[0] == 0 and a[1] != b[1])


def deps_go(text):
    out, block = {}, False
    for line in text.splitlines():
        s = line.split("//")[0].strip()
        if s.startswith("require ("):
            block = True
            continue
        if block and s == ")":
            block = False
            continue
        m = re.match(r"^(?:require\s+)?([\w.\-~/]+)\s+(v[\w.\-+]+)$", s)
        if m and (block or s.startswith("require ")):
            out[re.sub(r"/v\d+$", "", m.group(1))] = m.group(2)
    return out


def deps_npm(text):
    try:
        data = json.loads(text or "{}")
    except ValueError:
        return {}
    out = {}
    for sec in ("dependencies", "devDependencies", "peerDependencies", "optionalDependencies"):
        for k, v in (data.get(sec) or {}).items():
            out[k] = str(v)
    return out


NOT_DEPS = {"version", "name", "requires-python", "python_requires", "description"}


def deps_pip(text):
    out = {}
    for m in re.finditer(r"^\s*([A-Za-z0-9_.\-]+)(?:\[[^\]]*\])?\s*(?:==|>=|~=|<=|>|<)\s*(\d[\w.]*)", text, re.M):
        out[m.group(1).lower()] = m.group(2)
    for m in re.finditer(r"[\"']([A-Za-z0-9_.\-]+)(?:\[[^\]]*\])?\s*(?:==|>=|~=|<=|\^)\s*(\d[\w.]*)", text):
        out[m.group(1).lower()] = m.group(2)
    for m in re.finditer(r"^\s*([A-Za-z0-9_.\-]+)\s*=\s*[\"'][\^~>=]*\s*(\d[\w.]*)[\"']", text, re.M):
        out[m.group(1).lower()] = m.group(2)
    return {k: v for k, v in out.items() if k not in NOT_DEPS}


def deps_maven(text):
    out = {}
    try:
        root = ET.fromstring(text)
    except ET.ParseError:
        return out
    tag = lambda e: e.tag.split("}")[-1]
    for el in root.iter():
        if tag(el) in ("dependency", "plugin"):
            kids = {tag(c): (c.text or "").strip() for c in el}
            if kids.get("version") and not kids["version"].startswith("${"):
                out[f"{kids.get('groupId', '')}:{kids.get('artifactId', '')}"] = kids["version"]
        elif tag(el) == "properties":
            for c in el:
                if tag(c).endswith("version") and (c.text or "").strip():
                    out["${" + tag(c) + "}"] = c.text.strip()
    return out


def deps_gradle(text):
    out = {}
    for m in re.finditer(r"[\"']([\w.\-]+):([\w.\-]+):(\d[\w.\-]*)[\"']", text):
        out[f"{m.group(1)}:{m.group(2)}"] = m.group(3)
    for m in re.finditer(r"^\s*([\w.\-]+)\s*=\s*\"(\d[\w.\-]*)\"", text, re.M):
        if m.group(1).lower() not in NOT_DEPS:
            out[m.group(1)] = m.group(2)
    return out


def dep_parser(path):
    name = os.path.basename(path)
    if name == "go.mod":
        return deps_go
    if name == "package.json":
        return deps_npm
    if re.match(r"requirements.*\.txt$", name) or name == "pyproject.toml":
        return deps_pip
    if name == "pom.xml":
        return deps_maven
    if name in ("build.gradle", "build.gradle.kts") or name.endswith(".versions.toml"):
        return deps_gradle
    return None


# ---------- 接口契约 ----------

def strip_comments(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"(//|#).*", "", text)


def walk_blocks(text, kinds):
    """逐行给出 (所在块的路径, 块类型, 行)。oneof 不计入路径。"""
    stack, depth = [], 0
    for line in strip_comments(text).splitlines():
        m = re.match(rf"^\s*({kinds})\s+(\w+)[^{{]*\{{", line)
        if m:
            stack.append((m.group(1), m.group(2), depth))
            depth += 1
            line = line[m.end():]
        path = ".".join(n for k, n, _ in stack if k != "oneof")
        kind = next((k for k, _, _ in reversed(stack) if k != "oneof"), "")
        yield path, kind, line
        depth += line.count("{") - line.count("}")
        while stack and depth <= stack[-1][2]:
            stack.pop()


def proto_statements(text):
    """按声明切行，让嵌套定义、紧凑写法和跨行声明经过同一套检查。"""
    # 字符串和注释内的分号、花括号不参与声明分隔。
    text = re.sub(r"""//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'""",
                  " ", text, flags=re.S)
    return re.sub(r"([{};])", r"\1\n", " ".join(text.split()))


def proto_schema(text):
    fields, enums, methods = {}, {}, set()
    for path, kind, line in walk_blocks(proto_statements(text), "message|enum|service|oneof"):
        if kind == "message":
            for part in line.split(";"):
                m = re.match(r"^\s*(optional|required|repeated)?\s*([\w.]+(?:\s*<.*>)?)\s+(\w+)\s*=\s*(\d+)", part)
                if m:
                    fields[(path, m.group(4))] = (m.group(1) or "", re.sub(r"\s+", "", m.group(2)), m.group(3))
        elif kind == "enum":
            m = re.match(r"^\s*(\w+)\s*=\s*(-?)\s*(0[xX][\da-fA-F]+|0[0-7]*|[1-9]\d*)\b", line)
            if m:
                number = m.group(3)
                base = 8 if re.fullmatch(r"0[0-7]+", number) else 0
                enums[(path, m.group(1))] = int(m.group(2) + number, base)
        elif kind == "service":
            m = re.match(r"^\s*rpc\s+(\w+)", line)
            if m:
                methods.add(f"{path}.{m.group(1)}")
    return fields, enums, methods


def thrift_schema(text):
    fields, methods = {}, set()
    for path, kind, line in walk_blocks(text, "struct|union|exception|service|enum"):
        if kind in ("struct", "union", "exception"):
            m = re.match(r"^\s*(\d+)\s*:\s*(required|optional)?\s*([\w.]+(?:\s*<.*>)?)\s+(\w+)", line)
            if m:
                fields[(path, m.group(1))] = (m.group(2) or "", re.sub(r"\s+", "", m.group(3)), m.group(4))
        elif kind == "service":
            m = re.match(r"^\s*(?:oneway\s+)?[\w.]+(?:<[^>]*>)?\s+(\w+)\s*\(", line)
            if m:
                methods.add(f"{path}.{m.group(1)}")
    return fields, {}, methods


def contract_breaks(path, old, new, parse):
    out = []
    of, oe, om = parse(old)
    nf, ne, nm = parse(new)
    for (msg, num), (label, typ, name) in sorted(of.items()):
        cur = nf.get((msg, num))
        if cur is None:
            out.append(f"{path}：删除字段 {msg}.{name}（编号 {num}）")
        elif cur[1] != typ:
            out.append(f"{path}：{msg}.{name}（编号 {num}）类型 {typ} → {cur[1]}")
        elif cur[0] == "required" and label != "required":
            out.append(f"{path}：{msg}.{name}（编号 {num}）改成 required")
    for (msg, num), (label, typ, name) in sorted(nf.items()):
        if (msg, num) not in of and label == "required":
            out.append(f"{path}：新增 required 字段 {msg}.{name}（编号 {num}）")
    for key, old_number in sorted(oe.items()):
        enum, name = key
        if key not in ne:
            out.append(f"{path}：删除枚举值 {enum}.{name}")
        elif ne[key] != old_number:
            out.append(f"{path}：枚举值 {enum}.{name} 的编号 {old_number} → {ne[key]}")
    for meth in sorted(om - nm):
        out.append(f"{path}：删除接口方法 {meth}")
    return out


# ---------- 表结构 ----------

DDL_HINTS = [
    (re.compile(r"\bdrop\s+(table|column|partition)\b", re.I), "删除"),
    (re.compile(r"\brename\s+(column\b|to\b)", re.I), "重命名"),
    (re.compile(r"\bchange\s+(column\s+)?\w+\s+\w+\s+\w+", re.I), "改列"),
    (re.compile(r"\breplace\s+columns\b", re.I), "替换全部列"),
    (re.compile(r"\balter\s+column\b.*\btype\b", re.I), "改列类型"),
]


def split_top(s):
    parts, depth, cur = [], 0, ""
    for ch in s:
        depth += ch in "(<"
        depth -= ch in ")>"
        if ch == "," and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += ch
    return parts + [cur]


def tables(text):
    out = {}
    pattern = re.compile(r"create\s+(?:external\s+)?table\s+(?:if\s+not\s+exists\s+)?([\w.`]+)\s*\(", re.I)
    for m in pattern.finditer(text):
        depth, i = 1, m.end()
        while i < len(text) and depth:
            depth += text[i] == "("
            depth -= text[i] == ")"
            i += 1
        cols = {}
        for part in split_top(text[m.end():i - 1]):
            cm = re.match(r"^\s*`?(\w+)`?\s+(\w+(?:\s*\([^)]*\))?(?:\s*<.*>)?)", part)
            if cm and cm.group(1).lower() not in ("primary", "key", "unique", "index", "constraint", "foreign"):
                cols[cm.group(1).lower()] = re.sub(r"\s+", "", cm.group(2)).lower()
        end = text.find(";", i)
        rest = text[i:end if end >= 0 else i + 400]
        pm = re.search(r"partitioned\s+by\s*\(([^)]*)\)", rest, re.I)
        out[m.group(1).strip("`").lower()] = (cols, re.sub(r"\s+", " ", pm.group(1).strip().lower()) if pm else "")
    return out


def ddl_breaks(path, old, new, added_lines):
    out = []
    ot, nt = tables(old), tables(new)
    for name, (cols, part) in ot.items():
        if name not in nt:
            continue
        ncols, npart = nt[name]
        for col, typ in cols.items():
            if col not in ncols:
                out.append(f"{path}：{name} 删除列 {col}")
            elif ncols[col] != typ:
                out.append(f"{path}：{name}.{col} 类型 {typ} → {ncols[col]}")
        if part != npart:
            out.append(f"{path}：{name} 分区 ({part}) → ({npart})")
    recreated = set(nt)
    for line in added_lines:
        line = re.sub(r"--.*", "", line)
        dm = re.search(r"\bdrop\s+table\s+if\s+exists\s+([\w.`]+)", line, re.I)
        if dm and dm.group(1).strip("`").lower() in recreated:
            continue
        for pattern, label in DDL_HINTS:
            if pattern.search(line):
                out.append(f"{path}：{label}：{line.strip()[:80]}")
                break
    return out


# ---------- 行为参数 ----------

def hunks(mb, path):
    diff = git("diff", "-U0", mb, "--", path).stdout
    cur = None
    for line in diff.splitlines():
        if line.startswith("@@"):
            if cur:
                yield cur
            cur = ([], [])
        elif cur is not None and line.startswith("-"):
            cur[0].append(line[1:])
        elif cur is not None and line.startswith("+"):
            cur[1].append(line[1:])
    if cur:
        yield cur


def param_changes(path, mb):
    out = []
    skeleton = lambda s: re.sub(r"\d+(\.\d+)?", "#", s.strip())
    for removed, added in hunks(mb, path):
        for old in removed:
            if not KEYWORDS.search(old):
                continue
            match = next((a for a in added if skeleton(a) == skeleton(old) and a.strip() != old.strip()), None)
            if match:
                out.append(f"{path}：{old.strip()[:70]} → {match.strip()[:70]}")
    return out


# ---------- 主流程 ----------

def main(argv):
    global REPO
    base, note = None, None
    it = iter(argv)
    for arg in it:
        if arg in ("-h", "--help"):
            print(__doc__.strip())
            return 0
        if arg == "--repo":
            REPO = next(it, ".")
        elif arg == "--base":
            base = next(it, None)
        elif arg == "--note":
            note = next(it, None)
        else:
            print(f"change-check：不认识的参数 {arg}", file=sys.stderr)
            return 2
    mb, ref = resolve_base(base)
    breaking, params, fmt_only, substantive = [], [], [], 0
    for row in git("diff", "--name-status", "-M", mb).stdout.splitlines():
        cols = row.split("\t")
        status, path = cols[0], cols[-1]
        old_path = cols[1] if status.startswith("R") else path
        if status.startswith("D"):
            if path.endswith((".proto", ".thrift")):
                breaking.append(f"{path}：删除整个接口定义文件")
            continue
        old, new = old_text(mb, old_path), new_text(path)
        if status.startswith("M") and git("diff", "-w", "--ignore-blank-lines", "--quiet", mb, "--", path,
                                          check=False).returncode == 0:
            fmt_only.append(path)
            continue
        substantive += 1
        parser = dep_parser(path)
        if parser:
            od, nd = parser(old), parser(new)
            for name in sorted(od):
                if name in nd and is_major_bump(od[name], nd[name]):
                    breaking.append(f"{path}：依赖大版本升级 {name} {od[name]} → {nd[name]}")
            continue
        if path.endswith(".proto"):
            breaking += contract_breaks(path, old, new, proto_schema)
        elif path.endswith(".thrift"):
            breaking += contract_breaks(path, old, new, thrift_schema)
        elif path.endswith((".sql", ".hql", ".ddl")):
            added = [a for _, adds in hunks(mb, path) for a in adds]
            breaking += ddl_breaks(path, old, new, added)
        if not path.endswith(("lock", ".lock", ".sum")):
            params += param_changes(path, mb)
    print(f"对比基线：{ref}（{mb[:10]}）")
    if breaking:
        print("\n不兼容变更（要写进 PR 描述的「不兼容变更」）：")
        print("\n".join(f"- {b}" for b in breaking))
    if params:
        print("\n行为参数变化（建议写进 PR 描述）：")
        print("\n".join(f"- {p}" for p in params))
    if fmt_only and substantive:
        print("\n只有格式变化的文件（建议单独提交）：")
        print("\n".join(f"- {f}" for f in fmt_only))
    if breaking:
        text = git("log", "--format=%B", f"{mb}..HEAD").stdout
        if note:
            with open(note, encoding="utf-8") as f:
                text += f.read()
        if not ACK.search(text):
            sys.stdout.flush()
            print(f"\nchange-check：{len(breaking)} 处不兼容变更，PR 描述和提交说明里都没有写「不兼容变更」", file=sys.stderr)
            return 1
    print("\nchange-check：通过")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
