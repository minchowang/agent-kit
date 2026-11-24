# 模板

除 `WRITING.md`、`DIAGRAMS.md` 和 `diagrams/` 外，复制到项目里再改。安装脚本默认不复制这些文件。

| 文件 | 用途 |
| --- | --- |
| `SURVEY.md` | dev-explore 写的摸底：现状、仓库角色、依赖、建议范围和验收样例 |
| `DESIGN.md` | dev-design 写的技术方案：标题下的概述，背景、目标、用起来是什么样、核心设计、整体方案、各仓库改动（改动总览、沿一条数据走一遍、仓库卡片）、接口、存储与数据口径、容量、成本与稳定性、安全与合规、联调、上线、观测与回滚、待决策、备选方案、风险，不涉及的可选章节整节删掉 |
| `POSTMORTEM.md` | dev-retro 写的事故复盘 |
| `RCA.md` | dev-rca 写的排障报告 |
| `RUNBOOK.md` | dev-runbook 写的运维手册 |
| `REPORT.md` | work-report 写的日报、周报和阶段汇报 |
| `DIGEST.md` | work-digest 写的会议和讨论整理 |
| `RESEARCH.md` | work-research 写的调研 |
| `WRITING.md` | 所有交付文档共用的写法，各 skill 开工前读，不复制到项目 |
| `DIAGRAMS.md` | 画图时选格式和画法，不复制到项目 |
| `diagrams/` | 统一的图样式：Mermaid 主题、SVG 样式表和骨架，由 `scripts/render-diagram.py` 使用；`whiteboard.json` 是飞书画板 DSL 按角色取的颜色 |
| `PLAN.md` | dev-plan 写的切片、任务、合入顺序和决策 |
| `DoD.md` | 从验收标准抄出的清单 |
| `progress.md` | 给下一次会话的进度 |
| `features.json` | 长任务的功能列表，做完并验证后才把 `passes` 改成 true |
| `AGENTS.md` | 项目级说明骨架 |
| `module-AGENTS.md` | 子目录示例，放进去时改名为 `AGENTS.md` |
| `CLAUDE.md` | 用 `@AGENTS.md` 导入项目说明 |
| `CURSOR.md` | Cursor 已核实的路径和差异 |
| `REVIEW.md` | 项目审查标准 |
| `self-verify.md` | 后端、浏览器、模拟器自检 |
| `index.md` | 放在多仓库总目录的短索引：仓库、对外契约、依赖，带适用版本和过期条件 |
| `delivery.md` | 一次交付的三层审查、证据、失败与修复和结论 |
| `cross-repo-contract.md` | 跨仓库接口约定 |
| `data-checks.sql` | 把不变量落成按分区跑的数据校验：主键唯一、行数对账、取值范围、加总对账、关联不膨胀、日环比 |
| `data-diff.sql` | 新旧两版输出对数：行数、两个方向的主键差集、整行指纹 |
| `workspace-AGENTS.md` | 多仓库总目录的协作说明，放进去时改名为 `AGENTS.md` |
| `hooks/` | 默认不启用的 hook 示例 |

`features.json` 不要靠删条目来变成全绿。这个约束来自 Anthropic 的长任务实验：<https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents>
