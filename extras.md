# 外部 skill

这里只记录推荐，不代为安装。本仓库没有会执行这些安装命令的脚本。外部 skill 只提供做法，不改变这次的范围、验收和完成定义，也不要和 agent-kit 里同一职责的 skill 各做一遍。没有看到的自动触发，不要写成已经生效。

引入之前先自己读它的 `SKILL.md` 和脚本，看有没有 hook、联网和遥测。固定到某一个版本或提交，不要总跟默认分支。同时启用的 skill 不要多到把上下文占满。

## pstack

<https://github.com/cursor/plugins/tree/main/pstack>，MIT，Copyright (c) 2026 Lauren Tan。作者 Lauren Tan（poteto）。

这是 `/dev` 各阶段的单仓做法上游。本仓库只引用，不复制正文。分工、覆盖规则和 Codex 降级写在 `skills/dev/references/pstack.md`。共享规则里的合并、发布和关键业务决定优先于 principle-never-block-on-the-human、shipping 和 autopilot-full。

2026-11-25 核对的版本是 `plugin.json` 的 `0.15.48`，所在 `main` 提交是 `41e400932eca14f289e7db717a70455256b6d388`。安装后固定在这次核对的版本，不要总跟默认分支。Claude Code 对第三方市场默认关闭自动更新。

2026-11-25 从上游 README 读到的安装方式：

- Cursor：在对话里运行 `/add-plugin pstack`
- Claude Code：`/plugin marketplace add cursor/plugins`，然后 `/plugin install pstack@cursor-plugins`。命令带前缀，例如 `/pstack:poteto-mode`
- Codex：上游没有安装入口。不要把 pstack 目录复制到 `~/.agents/skills`

安装脚本不执行这些命令。更新前重新读 `plugin.json` 的版本和当时的提交，再改上面两处钉扎。

优先用工具自带的命令，而不是再装一套相近的 skill：

- Claude Code：`/code-review`、`/verify`、worktree（`/batch` 和 `WorktreeCreate` 会用到隔离工作区）。`/plan` 是计划模式，`/goal` 用来按条件继续做。
- Codex：`/review`、`/plan`、`/goal`。

## 定时自动评审

模板在 `templates/auto-review/`。复制到业务仓库并填写配置后才运行。安装脚本不复制 workflow，也不写入密钥。PR 评审仍用各家官方能力，定时任务只出意见。

## superpowers

<https://github.com/obra/superpowers>，MIT。

适合在单个项目或临时会话里试用，不要全局启用。`skills/using-superpowers/SKILL.md` 要求在任何回应之前调用可能相关的 skill，包括先问清楚问题之前。仓库里的 `hooks/hooks.json` 有 `SessionStart` hook。README 写明视觉伴侣会向作者的网站请求一张带版本号的图，不包含项目内容和提示词；设置 `SUPERPOWERS_DISABLE_TELEMETRY` 为任意真值可关闭，它也认 Claude Code 的 `DISABLE_TELEMETRY` 和 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`。这些机制会和 agent-kit 的按需 skill 抢触发。

2026-11-20 从上游 README 读到的安装方式：

- Claude Code：`/plugin install superpowers@claude-plugins-official`
- Codex CLI：在 `/plugins` 里搜索 `superpowers` 再安装
- Cursor：在 Agent 对话里 `/add-plugin superpowers`，或在插件市场搜索

这些是按工具安装插件，README 没有写「只对当前仓库启用」的开关。不确定卸载是否每个工具都有对称命令，用之前先看该工具自己的插件说明。

## spec-kit

<https://github.com/github/spec-kit>，适合重量级的规格驱动开发。agent-kit 的 dev-design 只写一份技术方案和可验证的验收，不替代它。

2026-11-20 README 里的安装示例需要 Python 3.11+ 和 uv：

```bash
uv tool install specify-cli
specify init my-project --integration copilot
```

示例用的是 GitHub Copilot。其他 Agent 的 `--integration` 值在官方 integrations 文档里，这里没有逐个核实。

## webapp-testing

<https://github.com/anthropics/skills> 的 `skills/webapp-testing`，用 Playwright 检查本地网页。适合按项目使用，不要因为一个技能装上一整套无关示例。

2026-11-20 README 里的安装会装上整个 `example-skills` 插件，其中包含 webapp-testing，也包含艺术、文档等其他示例：

```text
/plugin marketplace add anthropics/skills
/plugin install example-skills@anthropic-agent-skills
```

README 没有单独给出「只装 webapp-testing」的命令。若只要这一个，可以把该目录复制到项目的 `.claude/skills/webapp-testing` 或 `.agents/skills/webapp-testing`。这是按 Claude Code 和 Cursor 已核实的 skills 目录做的手动放法，不是上游 README 的原命令。
