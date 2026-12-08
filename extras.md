# 外部 skill

这里只记录推荐，不代为安装。本仓库没有会执行这些安装命令的脚本。`setup-project.sh --with-egm` 和 `--with-local-desktop` 也只打印下一步，不执行。外部 skill 只提供做法，不改变这次的范围、验收和完成定义，也不要和 agent-kit 里同一职责的 skill 各做一遍。没有看到的自动触发，不要写成已经生效。

引入之前先自己读它的 `SKILL.md` 和脚本，看有没有 hook、联网和遥测。固定到某一个版本或提交，不要总跟默认分支。同时启用的 skill 不要多到把上下文占满。

优先用工具自带的命令，而不是再装一套相近的 skill：

- Claude Code：`/code-review`、`/verify`、worktree（`/batch` 和 `WorktreeCreate` 会用到隔离工作区）。`/plan` 是计划模式，`/goal` 用来按条件继续做。
- Codex：`/review`、`/plan`、`/goal`。

## elephant-goldfish-model

<https://github.com/google/elephant-goldfish-model>，Apache-2.0。

Goldfish 审查要新鲜上下文，并且 skill 会读插件根目录的 `agents/` 和 `resources/`。不要把 `skills/` 单独拷进 `externals.json`。本仓库用 `plugins.json` 记下核对过的提交。`setup-project.sh --with-egm` 只打印下面两组命令，不执行。

默认在 Codex 里审：

```bash
codex plugin marketplace add google/elephant-goldfish-model
codex plugin add egm@egm
```

2026-12-08 用 Codex CLI 0.174.0，在临时 HOME 里执行 `codex plugin marketplace add google/elephant-goldfish-model --ref 41d5696aee3212f5e6ca7e4360a9d09e8d2333b5`，再执行 `codex plugin add egm@egm`。装入的插件根目录同时有 `skills/`、`agents/` 和 `resources/`。要对齐这一版，给第一条加上 `--ref 41d5696aee3212f5e6ca7e4360a9d09e8d2333b5`。Gemini CLI 不在 EGM 支持的宿主里。Antigravity 在中国大陆不可用。

Claude Code 不作为默认。上游要求 2.1.271 或更高，才把 `omitClaudeMd` 当成已核实的隔离：

```bash
claude plugin marketplace add google/elephant-goldfish-model
claude plugin install egm@egm
```

Codex 的 `fork_turns: none` 只隔离父会话回合。上游 [issue 237](https://github.com/google/elephant-goldfish-model/issues/237) 记录过子会话仍会看到项目和用户的 `AGENTS.md`。装上插件不等于这条隔离已经在本机核实。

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
