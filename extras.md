# 怎样跟进工程方法

选择会解决实际问题的流程。上游安装包保持原样，本机只维护客户端入口、平台接口和项目验收。下列都可单独选用。

| 组件 | 借鉴的内容 | 接入边界 |
|---|---|---|
| [Cursor Projects](https://cursor.com/blog/projects) | 一项长期工作由一条协调会话持续跟进 | 换用 Orca 时，任务记录、隔离工作区与唤醒由 Orca 提供 |
| [pstack](https://github.com/cursor/plugins/tree/main/pstack) | poteto-mode 选工程流程，必要时独立探索、审查或验证 | 由宿主管理模型和权限，避免 Worker 再开一层总控 |
| [Cursor Team Kit](https://github.com/cursor/plugins/tree/main/cursor-team-kit) | 让改动更易审、汇总反馈、核对 CI、验证声明 | 代码托管平台不同时，沿用方法，替换取数和写入命令 |
| [orchestrate](https://github.com/cursor/plugins/tree/main/orchestrate/skills/orchestrate) | [交接记录](https://github.com/cursor/plugins/blob/main/orchestrate/skills/orchestrate/references/handoffs.md)和[独立验证者](https://github.com/cursor/plugins/blob/main/orchestrate/skills/orchestrate/prompts/verifier.md) | 已有宿主编排时不重复运行另一套调度器 |

## 显式使用专项流程

Cursor 和 Claude Code 的安装入口见 [pstack README](https://github.com/cursor/plugins/blob/main/pstack/README.md)。从客户端技能菜单确认实际的 poteto-mode 名称和命名空间。仅能加载普通技能的宿主可保留一个手动入口，指向完整原包的入口文件，按原文件所在目录解析相对引用。仅复制单个 SKILL.md 会丢失 playbooks 和同级依赖。没有插件支持的子代理、模型或工具不能假定可用。

[externals.json](externals.json) 是历史可选目录，条目跟踪各自的 ref。里面的 pstack 子集不等同于完整插件。用 `python3 scripts/sync-externals.py --list` 查看映射。需要旧版单项时在独立目录中选择来源，避免把整个清单挂到全局。不要直接编辑第三方缓存。

## 只读更新检查

可在宿主自动化中保存以下提示。先手动运行，明确目标、频率、预算和接收人后再启用。只对照公开上游和本机安装元数据，不读取私人对话。

> 对比当前已安装版本和上游指定版本，逐项列出涉及入口、授权、角色分工、提交行为、验证或宿主适配的实际文件变化。注明来源、影响和可复测的场景。无变化只报版本。不得安装、升级、改文件、发消息或开单。

用同一模型、推理预算、版本和样本对比两个配置。重点看误触发、漏报、返工、人工介入和耗时。至少试一次普通问答、一次失败验证、一次任务中断后恢复。保留可回退版本。

[持续改进](https://github.com/cursor/plugins/blob/main/pstack/docs/guide/09-make-it-yours.md)可借鉴 reflect、correct 和 no-prose。一次反馈先核实。重复错误优先用接口、类型、测试或 CI 解决。读取会话历史、改规则和改代码分别按授权执行。

## 往期可选工具记录

以下为早期版本的独立安装说明，仅供已有环境核对。使用前检查上游当前版本。这里没有会执行这些安装命令的脚本。

### superpowers

<https://github.com/obra/superpowers>，MIT。

适合在单个项目或临时会话里试用，不要全局启用。`skills/using-superpowers/SKILL.md` 要求在任何回应之前调用可能相关的 skill，包括先问清楚问题之前。仓库里的 `hooks/hooks.json` 有 `SessionStart` hook。README 写明视觉伴侣会向作者的网站请求一张带版本号的图，不包含项目内容和提示词；设置 `SUPERPOWERS_DISABLE_TELEMETRY` 为任意真值可关闭，它也认 Claude Code 的 `DISABLE_TELEMETRY` 和 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`。这些机制会和 agent-kit 的按需 skill 抢触发。

2026-11-20 从上游 README 读到的安装方式：

- Claude Code：`/plugin install superpowers@claude-plugins-official`
- Codex CLI：在 `/plugins` 里搜索 `superpowers` 再安装
- Cursor：在 Agent 对话里 `/add-plugin superpowers`，或在插件市场搜索

这些是按工具安装插件，README 没有写「只对当前仓库启用」的开关。不确定卸载是否每个工具都有对称命令，用之前先看该工具自己的插件说明。

### spec-kit

<https://github.com/github/spec-kit>，适合重量级的规格驱动开发。日常轻量规格与方案直接用外部挂载的 `to-spec` 或 `doc-coauthoring`，不替代它。

2026-11-20 README 里的安装示例需要 Python 3.11+ 和 uv：

```bash
uv tool install specify-cli
specify init my-project --integration copilot
```

示例用的是 GitHub Copilot。其他 Agent 的 `--integration` 值在官方 integrations 文档里，这里没有逐个核实。

### webapp-testing

<https://github.com/anthropics/skills> 的 `skills/webapp-testing`，用 Playwright 检查本地网页。适合按项目使用，不要因为一个技能装上一整套无关示例。

2026-11-20 README 里的安装会装上整个 `example-skills` 插件，其中包含 webapp-testing，也包含艺术、文档等其他示例：

```text
/plugin marketplace add anthropics/skills
/plugin install example-skills@anthropic-agent-skills
```

README 没有单独给出「只装 webapp-testing」的命令。若只要这一个，可以把该目录复制到项目的 `.claude/skills/webapp-testing` 或 `.agents/skills/webapp-testing`。这是按 Claude Code 和 Cursor 已核实的 skills 目录做的手动放法，不是上游 README 的原命令。
