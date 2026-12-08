# 外部 skill

这里只记录推荐，不代为安装。本仓库没有会执行这些安装命令的脚本。外部 skill 只提供做法，不改变这次的范围、验收和完成定义，也不要和 agent-kit 里同一职责的 skill 各做一遍。没有看到的自动触发，不要写成已经生效。

引入之前先自己读它的 `SKILL.md` 和脚本，看有没有 hook、联网和遥测。固定到某一个版本或提交，不要总跟默认分支。本仓库外部源的 pin 写在 `externals.json` 的 `commit` 字段，准入和升级见 `docs/curation.md`。同时启用的 skill 不要多到把上下文占满。

优先用工具自带的命令，而不是再装一套相近的 skill：

- Claude Code：`/code-review`、`/verify`、worktree（`/batch` 和 `WorktreeCreate` 会用到隔离工作区）。`/plan` 是计划模式，`/goal` 用来按条件继续做。
- Codex：`/review`、`/plan`、`/goal`。

## superpowers

<https://github.com/obra/superpowers>，MIT。

适合在单个项目或临时会话里试用，不要全局启用。`skills/using-superpowers/SKILL.md` 要求在任何回应之前调用可能相关的 skill，包括先问清楚问题之前。仓库里的 `hooks/hooks.json` 有 `SessionStart` hook。README 写明视觉伴侣会向作者的网站请求一张带版本号的图，不包含项目内容和提示词；设置 `SUPERPOWERS_DISABLE_TELEMETRY` 为任意真值可关闭，它也认 Claude Code 的 `DISABLE_TELEMETRY` 和 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`。这些机制会和 agent-kit 的按需 skill 抢触发。

2026-11-20 从上游 README 读到的安装方式：

- Claude Code：`/plugin install superpowers@claude-plugins-official`
- Codex CLI：在 `/plugins` 里搜索 `superpowers` 再安装
- Cursor：在 Agent 对话里 `/add-plugin superpowers`，或在插件市场搜索

这些是按工具安装插件，README 没有写「只对当前仓库启用」的开关。不确定卸载是否每个工具都有对称命令，用之前先看该工具自己的插件说明。

## spec-kit

<https://github.com/github/spec-kit>，适合重量级的规格驱动开发。日常轻量规格与方案直接用外部挂载的 `to-spec` 或 `doc-coauthoring`，不替代它。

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
