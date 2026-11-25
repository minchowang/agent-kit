# 外部 skill

这里只记录推荐，不代为安装。本仓库没有会执行这些安装命令的脚本。外部 skill 只提供做法，不改变这次的范围、验收和完成定义，也不要和 agent-kit 里同一职责的 skill 各做一遍。没有看到的自动触发，不要写成已经生效。

引入之前先自己读它的 `SKILL.md` 和脚本，看有没有 hook、联网和遥测。固定到某一个版本或提交，不要总跟默认分支。同时启用的 skill 不要多到把上下文占满。

## pstack

<https://github.com/cursor/plugins/tree/main/pstack>，MIT，Copyright (c) 2026 Lauren Tan。作者 Lauren Tan（poteto）。

这是 `/dev` 各阶段的单仓做法上游。本仓库只引用，不把正文放进仓库。分工、覆盖规则和三个工具的读法写在 `skills/dev/references/pstack.md`。共享规则里的合并、发布和关键业务决定优先于 principle-never-block-on-the-human、shipping 和 autopilot-full。

2026-11-25 核对的版本是 `plugin.json` 的 `0.15.48`，所在 `main` 提交是 `41e400932eca14f289e7db717a70455256b6d388`。机器可读的钉扎在仓库根的 `pstack.pin`。新安装按这个文件取副本，不要总跟默认分支。

`scripts/install.sh` 把这一份下载到 `$HOME/.agent-kit/pstack/current`，只作阅读，不执行上游的安装步骤或 hook。已经有官方 pstack 时不再往 skill 目录做链接。日常更新 agent-kit 不会移动这份副本。

2026-11-25 从上游 README 读到的官方安装方式如下。不要和上面的副本同时启用。

- Cursor：在对话里运行 `/add-plugin pstack`
- Claude Code：`/plugin marketplace add cursor/plugins`，然后 `/plugin install pstack@cursor-plugins`。命令带前缀，例如 `/pstack:poteto-mode`
- Codex：上游没有安装入口。本仓库的副本通过 `~/.agents/skills` 里的链接阅读，不要再复制第二份目录

安装脚本不执行这些官方命令。

## 升级本机的 pstack

本仓库副本的更新命令是 `./scripts/install.sh --update-pstack`。它对照上游 `main`，映射还在才替换副本。没有差异或校验失败时保留原件，并且不改 `pstack.pin`。

下面是官方插件自己的更新方式。装了官方插件就不要再链接本仓库的副本。

Cursor 的上游 README 只写了 `/add-plugin pstack`，没有写更新命令。

2026-07-25 Cursor 员工 deanrie 在论坛说明：市场插件在启动或窗口聚焦时刷新。用 `/add-plugin` 从 GitHub 装上的插件会钉在当时的提交，Update 或 Reinstall 仍是那份快照。已装版本的目录在 `~/.cursor/plugins/cache/`。这是论坛回复，不是产品文档。

<https://forum.cursor.com/t/plugin-update-version-management-how-are-installed-plugins-updated/166454>

Claude Code 第三方市场默认不自动更新。在 `/plugin` 里打开 `cursor-plugins` 的自动更新，或执行 `claude plugin update pstack@cursor-plugins`。

市场钉到完整小写提交时，更新市场不会跟着 `main` 走。见 <https://code.claude.com/docs/en/plugins/marketplace-reference>。`plugin.json` 写了版本时，版本字符串不变，`claude plugin update` 可能显示已经最新并跳过新提交。见 <https://code.claude.com/docs/en/plugins/host-marketplace>。这次钉的版本是 `0.15.48`，所以只看命令输出不够。

Codex 没有官方安装入口。本仓库副本的更新只用上一节的 `--update-pstack`，不要另复制一份目录。

## 改本仓库的钉扎

`pstack.pin` 和三处文档都要改成同一次提交和同一个 `plugin.json` 版本。三处是 `extras.md`、`README.md`、`skills/dev/references/pstack.md`。这只影响还没有本机副本的新安装。已经装过的机器要换副本，必须由用户明确要求后再跑 `--update-pstack`。

```bash
python3 scripts/pstack-check.py --offline
python3 scripts/pstack-check.py
```

第一条只对 `pstack.pin` 和本地三处。第二条读 GitHub。退出码 0 表示钉扎等于 `main`，且映射到的 skill 都在。退出码 2 表示钉扎落后于 `main`。退出码 1 表示文件不一致，或钉扎提交里缺了映射到的名字。

看差异时打开 `https://github.com/cursor/plugins/compare/41e400932eca14f289e7db717a70455256b6d388...main`。核对 `pstack/skills/` 和 `harness/pstack/claude-code/skills/`。Claude Code 的官方插件装的是 harness 那棵树。映射表里的名字还在，才改 `pstack.pin` 和三处文档。名字没了，先改 `skills/dev/references/pstack.md` 的对照，再改钉扎。

优先用工具自带的命令，而不是再装一套相近的 skill：

- Claude Code：`/code-review`、`/verify`、worktree（`/batch` 和 `WorktreeCreate` 会用到隔离工作区）。`/plan` 是计划模式，`/goal` 用来按条件继续做。
- Codex：`/review`、`/plan`、`/goal`。

## 定时自动评审

模板在 `templates/auto-review/`。复制到业务仓库并填写配置后才运行。安装脚本不复制 workflow，也不写入密钥。workflow 不内置 schedule，由人手动触发，或由仓库外的调度发 `repository_dispatch`。PR 评审仍用各家官方能力，这次扫描只出意见。要做端到端判断，在配置里写业务 skill 和相关仓库。没写时报告写「未加载业务 skill，未做端到端判断」。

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
