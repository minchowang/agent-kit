# agent-kit

一份个人规则，多个客户端共用。日常工作直接描述目标，需要持续协调时才启动 `lead`。让宿主管理工作区和任务，让工程插件提供方法，让项目自己的测试和真实读回决定验收结果。

适合同时使用多个编码 Agent、经常跨仓交付，又想随时向主会话追加任务的开发者。仓库提供可移植的规则和工作方式，私有平台、业务样本、凭据及机器路径留在本地。

## 五分钟开始

需要 Python 3 和软链接支持。在仓库根目录选择实际使用的客户端，先预览再安装。

```bash
python3 scripts/install-local.py --dry-run codex claude antigravity
python3 scripts/install-local.py codex claude antigravity
```

新开会话。先试单个任务，再尝试总控。

> 只读核对这个合并请求。按真实目标分支看增量，给出最容易漏掉的行为变化、当前版本的检查结果和待决问题。不要发表评论。

> lead，协调一个跨仓字段变更。先查生产者和消费者的兼容条件，交一份可批注的计划，等我确认后再开发。先不要提交或发布。

总控保持可响应，新查询、写作、开发与验证交给 Worker。主会话按版本核对回报，收到“退出总控”后恢复日常工作。没有可用的编排工具时会说明阻塞。

### 安装后维护什么

- 只编辑 `~/.agents/AGENTS.md`。初次安装从 [共享模板](shared/AGENTS.md) 复制，已存在的普通文件保留。客户端入口都指向这份本地文件。
- [lead](skills/lead/SKILL.md) 独立放在 `~/.agents/skills/lead/`。Claude Code 还会得到一个技能链接。移走仓库不会破坏这两份本地内容。重跑时保留已有规则和完整技能，更新时先看差异再决定采用哪些改动。
- 脚本只写所选客户端的入口，遇到冲突先退出，不覆盖现有入口。不下载插件，不安装 Hook，不改权限。已有旧版链接时先检查来源；只有使用旧安装器管理的链接才由旧卸载脚本处理。
- 要撤销本地安装，按安装输出检查每个 `Link` 的目标，只移除仍指向本次本地文件的链接。规则和技能由本人保管，其他客户端可能还在使用。

| 客户端参数 | 用户规则入口 | 启动总控 |
|---|---|---|
| `codex` | `~/.codex/AGENTS.md` | `$lead` |
| `claude` | `~/.claude/CLAUDE.md` | `/lead` |
| `gemini`、`antigravity` | `~/.gemini/GEMINI.md` | 以 lead 开头 |
| `pi`、`trae` | `~/.pi/agent/AGENTS.md`、`~/.trae/AGENTS.md` | 以 lead 开头 |
| `opencode`、`copilot` | `~/.config/opencode/AGENTS.md`、`~/.copilot/copilot-instructions.md` | 以 lead 开头 |

共享规则不会自动提供相同的插件、工具、模型或后台唤醒。请在具体客户端检查技能列表和授权。没有快捷命令时可明确要求读取本机的 `~/.agents/skills/lead/SKILL.md` 进入总控。

## 怎么选工作方式

| 需求 | 入口 | 交付重点 |
|---|---|---|
| 日常开发、写作、画图、一次性评审 | 当前会话 | 按用户目标和项目约定交付 |
| 临时请另一个 Agent 独立检查 | 宿主编排，例如 Orca orchestration | 交代版本、读写范围和回报条件 |
| 复杂故障、重构或性能实验 | 显式选择 [pstack](https://github.com/cursor/plugins/tree/main/pstack) 的 poteto-mode | 在相同环境复现，核对真实结果和副作用 |
| 需要持续插单、返修或跨仓验收 | lead + 宿主原生编排 | 主会话掌握派工和验收，按需要指定 Worker 使用专项方法 |

[跨仓交付实操](templates/coordinator.md) 包含派工、交接、退回和恢复模板。[合并请求评审](templates/review.md) 说明如何把 PR 方法迁移到其他代码托管平台。[项目验证](templates/project-verification.md) 给出可复用的证据约定和反例。业务知识的归属见[业务与平台接入](shared/business-context.md)。

## 可选组件与以前的安装方式

- 需要长期跟进工程方法时，看[上游选择和更新检查](extras.md)。优先使用当前宿主的原生插件。同一套插件只选一种加载方式。
- `./scripts/setup-project.sh --project /path/to/repo` 默认只链接 lead。只需画板或指定色板时加 `--only diagram`。外部技能按源显式选择，如 `--only externals --source plannotator`。**行为变更**：旧版全量安装需要显式传 `--only all`。不要与原生插件重复挂载。
- `./scripts/install.sh --dry-run` 预览原有的仓库链接模式，涉及 Codex、Claude、lead 和 diagram，依赖本仓库路径。它与 `scripts/uninstall.sh` 配对，独立安装不使用该清单。不要混用两种模式。
- [Hook 示例](templates/hooks/README.md) 默认停用。先在可信项目验证实际检查命令、超时和失败语义。已有 [change-check.py](scripts/change-check.py) 可检查部分接口和表结构变更。

## 验证

```bash
./tests/test-install.sh
```

测试在临时 HOME 中检查独立安装、冲突保护、移走仓库后的可用性、旧安装与卸载、项目链接和验证脚本。实际模型是否按要求派工和停止，需要在对应宿主单独验收。
