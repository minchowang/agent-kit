"""对同一份文档样例执行验收，覆盖缺证据和跨实例误判。"""
import json
import re
import subprocess
import sys
from pathlib import Path

example = Path(__file__).resolve().parents[1] / "templates" / "backfill-acceptance"
skill = (example / "SKILL.md").read_text()
snapshot = json.loads(re.search(r"```json\n(.*?)\n```", skill, re.S)[1])


def check(records, expected_code, expected_checks):
    proc = subprocess.run([sys.executable, str(example / "check.py"), "run-42", "2026-11-24"],
                          input=json.dumps(records), text=True, capture_output=True)
    assert proc.returncode == expected_code, (proc.stdout, proc.stderr)
    report = json.loads(proc.stdout)
    assert report["result"] == ["通过", "失败", "未验证"][expected_code]
    assert [report["checks"][key]["result"] for key in ("scheduler", "output", "quality")] == expected_checks


passed = ["通过", "通过", "通过"]
check(snapshot, 0, passed)
check({"scheduler": snapshot["scheduler"]}, 2, ["通过", "未验证", "未验证"])
for key, override, code, outcome in [
    ("quality", {"value": 3}, 1, "失败"),
    ("output", {"value": False}, 1, "失败"),
    ("scheduler", {"value": "failed"}, 1, "失败"),
    ("scheduler", {"value": "running"}, 2, "未验证"),
    ("quality", {"source": ""}, 2, "未验证"),
    ("quality", {"run": "run-41"}, 2, "未验证"),
    ("quality", {"partition": "2026-11-23"}, 2, "未验证"),
    ("quality", {"value": False}, 2, "未验证"),
]:
    expected = passed.copy()
    expected[("scheduler", "output", "quality").index(key)] = outcome
    check({**snapshot, key: {**snapshot[key], **override}}, code, expected)
check({"scheduler": {**snapshot["scheduler"], "value": "failed"}},
      1, ["失败", "未验证", "未验证"])
