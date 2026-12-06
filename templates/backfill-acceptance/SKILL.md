---
name: backfill-acceptance
description: 判断一次数据回溯是否通过验收。开发联调和日常巡检均可引用。适用于已知运行实例及目标分区的批处理任务。
---

# 验收一次回溯

先确定本次执行的唯一实例 ID 和目标分区。重跑后使用新的实例 ID。读取用户点名或本机约定中登记的平台 Skill，按下表取得同一次执行的三份证据。

| 所需能力 | 平台应返回的事实 | 本业务的通过条件 |
| --- | --- | --- |
| 读调度实例 | 实例的运行状态 | 状态为 succeeded |
| 查本次产出 | 这次运行是否已产出目标分区 | 已产出 |
| 读质量报告 | 对本次产出执行约定校验得到的异常行数 | 为 0 |

各平台自行处理认证、分页和原始字段。平台 Skill 或它附带的转换脚本把事实写成下面的快照，保留可复查的链接或记录 ID。查询被拒、读到旧结果或平台无法证明产出归属时，保留缺口。只有能确认产出环节已结束且目标分区确实缺失时，才把产出记为 false。运行中或报告还没出时，可以先提交已知的证据。

在本示例目录运行：

```sh
python3 check.py run-42 2026-11-24 < snapshot.json
```

```json
{
  "scheduler": {"run": "run-42", "partition": "2026-11-24", "value": "succeeded", "source": "job/42"},
  "output": {"run": "run-42", "partition": "2026-11-24", "value": true, "source": "manifest/42"},
  "quality": {"run": "run-42", "partition": "2026-11-24", "value": 0, "source": "report/42"}
}
```

退出码 0 表示三项通过，1 表示已有反例，2 表示未验证。逐项结果保留事实和来源。一次联调把结果写入对应的验收记录；巡检每轮重新取证，比较同一对象的逐项结果。上一轮的零异常不能补本轮缺失的报告。

这里的三项条件和快照格式属于这个回溯业务示例。其他业务按自己的完成条件编写 Skill，已有验收脚本可以直接引用。按域声明检查、在平台边界转换字段的做法参考 [claude-skills 项目管理 Skill](https://github.com/alirezarezvani/claude-skills/blob/main/project-management/skills/pm-skills/SKILL.md)。按能力选择工具参考 [Anthropic 的连接器约定](https://github.com/anthropics/knowledge-work-plugins/blob/main/engineering/CONNECTORS.md)，业务步骤引用平台 Skill 的做法参考[飞书会议汇总](https://github.com/larksuite/cli/blob/main/skills/lark-workflow-meeting-summary/SKILL.md)。
