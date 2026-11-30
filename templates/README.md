# 模板

除 `WRITING.md`、`DIAGRAMS.md` 和 `diagrams/` 外，复制到项目里再改。安装脚本默认不复制这些文件。

| 文件 | 用途 |
| --- | --- |
| `DESIGN.md` | 一个需求一份的技术方案，正文永远是当前最新的方案：背景、目标、方案设计（总览图、场景的时序图和使用示例、按调用顺序的仓库各节（接口写在提供方那一节）、数据口径与不变量、上线与兼容、备选方案）、待决策、风险；文末开发进展、联调进展和 Todo 随开发更新 |
| `POSTMORTEM.md` | dev-retro 写的事故复盘 |
| `RCA.md` | dev-rca 写的排障报告 |
| `RUNBOOK.md` | dev-runbook 写的运维手册 |
| `REPORT.md` | work-report 写的日报、周报和阶段汇报 |
| `DIGEST.md` | work-digest 写的会议和讨论整理 |
| `RESEARCH.md` | work-research 写的调研 |
| `WRITING.md` | 所有交付文档共用的写法，各 skill 开工前读，不复制到项目 |
| `DIAGRAMS.md` | 画图时选格式和画法，不复制到项目 |
| `diagrams/` | 统一的图样式：Mermaid 主题、SVG 样式表和骨架，由 `scripts/render-diagram.py` 使用；`whiteboard.json` 是飞书画板 DSL 按角色取的颜色 |
| `DoD.md` | 从验收标准抄出的清单 |
| [backfill-acceptance/](backfill-acceptance/SKILL.md) | 可复制到业务仓库的 Skill 示例，含联调与巡检共用的离线验收脚本 |
| `features.json` | 长任务的功能列表，做完并验证后才把 `passes` 改成 true |
| `AGENTS.md` | 旧的项目说明骨架。v2 复制 `AGENTS.repo.md` |
| `AGENTS.repo.md` | 仓库事实：验证命令、数据口径、禁止区域、约定 |
| `module-AGENTS.md` | 子目录示例，放进去时改名为 `AGENTS.md` |
| `CLAUDE.md` | 用 `@AGENTS.md` 导入项目说明 |
| `CURSOR.md` | Cursor 已核实的路径和差异 |
| `REVIEW.md` | 项目审查标准 |
| `self-verify.md` | 后端、浏览器、模拟器自检 |
| `index.md` | 放在多仓库总目录的短索引：仓库、对外契约、依赖，带适用版本和过期条件 |
| `data-checks.sql` | 把不变量落成按分区跑的数据校验：主键唯一、行数对账、取值范围、加总对账、关联不膨胀、日环比 |
| `data-diff.sql` | 新旧两版输出对数：行数、两个方向的主键差集、整行指纹 |
| `workspace-AGENTS.md` | 多仓库总目录的协作说明，放进去时改名为 `AGENTS.md` |
| `hooks/` | 默认不启用的 hook 示例 |

`features.json` 不要靠删条目来变成全绿。这个约束来自 Anthropic 的长任务实验：<https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents>
