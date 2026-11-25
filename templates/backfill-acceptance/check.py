"""用本次实例和分区的只读快照判定回溯结果。"""
import argparse
import json
import sys


def assess(capability, record, run, partition):
    if not isinstance(record, dict):
        return {"result": "未验证", "reason": "缺少记录"}
    source = record.get("source")
    if not isinstance(source, str) or not source.strip():
        return {"result": "未验证", "reason": "缺少证据来源"}
    if record.get("run") != run or record.get("partition") != partition:
        return {"result": "未验证", "source": source, "reason": "实例或分区不匹配"}

    value = record.get("value")
    result = "未验证"
    if capability == "scheduler":
        if value == "succeeded":
            result = "通过"
        elif value in ("failed", "cancelled"):
            result = "失败"
    elif capability == "output" and type(value) is bool:
        result = "通过" if value else "失败"
    elif capability == "quality" and type(value) is int and value >= 0:
        result = "通过" if value == 0 else "失败"
    return {"result": result, "value": value, "source": source}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", help="本次执行的唯一实例 ID")
    parser.add_argument("partition", help="目标分区")
    args = parser.parse_args()
    if not args.run.strip() or not args.partition.strip():
        parser.error("实例 ID 和目标分区不能为空")
    try:
        snapshot = json.load(sys.stdin)
    except ValueError:
        parser.error("输入应为 JSON 快照")
    if not isinstance(snapshot, dict):
        parser.error("快照应为 JSON 对象")

    checks = {key: assess(key, snapshot.get(key), args.run, args.partition)
              for key in ("scheduler", "output", "quality")}
    outcomes = [check["result"] for check in checks.values()]
    if "失败" in outcomes:
        outcome, code = "失败", 1
    elif "未验证" in outcomes:
        outcome, code = "未验证", 2
    else:
        outcome, code = "通过", 0
    print(json.dumps({"run": args.run, "partition": args.partition, "result": outcome,
                      "checks": checks}, ensure_ascii=False))
    return code


if __name__ == "__main__":
    sys.exit(main())
