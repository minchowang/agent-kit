# 模板

复制到项目里再改。安装脚本默认不复制这些文件。

| 文件 | 用途 |
| --- | --- |
| `SPEC.md` | 目标、范围、验收、验证 |
| `PLAN.md` | 多里程碑时的进度、验收和决策 |
| `DoD.md` | 从 SPEC 抄出的验收清单 |
| `progress.md` | 给下一次会话的进度 |
| `features.json` | 长任务的功能列表，做完并验证后才把 `passes` 改成 true |
| `AGENTS.md` | 项目级说明骨架 |
| `module-AGENTS.md` | 子目录示例，放进去时改名为 `AGENTS.md` |
| `CLAUDE.md` | 用 `@AGENTS.md` 导入项目说明 |
| `CURSOR.md` | Cursor 已核实的路径和差异 |
| `REVIEW.md` | 项目审查标准 |
| `self-verify.md` | 后端、浏览器、模拟器自检 |
| `project-map.md` | 单个仓库的只读摸底 |
| `index.md` | 可复用的短索引，带适用版本和过期条件 |
| `delivery.md` | 一次交付的三层审查和证据 |
| `cross-repo-contract.md` | 跨仓库接口约定 |
| `workspace-AGENTS.md` | 多仓库总目录的协作说明，放进去时改名为 `AGENTS.md` |
| `hooks/` | 默认不启用的 hook 示例 |

`features.json` 不要靠删条目来变成全绿。这个约束来自 Anthropic 的长任务实验：<https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents>
