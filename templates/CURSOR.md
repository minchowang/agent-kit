# Cursor

下面只写 2026-11-20 在官方文档里核对过的行为。

Cursor 会读项目根目录和子目录的 `AGENTS.md`。离当前文件更近的说明和上层一起生效。项目规则的另一种格式是 `.cursor/rules/*.mdc`。`.cursor/rules` 里的普通 `.md` 不会被当成规则。本模板用 `AGENTS.md`，不另写一份 `.mdc`。

用户级规则没有文件路径，在 Customize → Rules 里写。本工具不会去改它。

Skills 会从这些目录加载：

- 项目：`.agents/skills/`、`.cursor/skills/`
- 用户：`~/.agents/skills/`、`~/.cursor/skills/`

另外还会为了兼容读取 `.claude/skills/`、`.codex/skills/`、`~/.claude/skills/`、`~/.codex/skills/`。因此默认安装已经放进 `~/.agents/skills/` 和 `~/.claude/skills/` 的 skill，在本机 Cursor 里可能各出现一次。`--cursor-skills` 会再链到 `~/.cursor/skills/`，本机可能再多一次。Cloud Agent 的技能同步只包含 `~/.cursor/skills/`，不复制 `~/.agents/skills/`。

在对话里用 `/` 加上 skill 名调用，例如 `/options`。这和 Claude Code 一样。不要用名为 `plan` 或 `verify` 的 skill 去盖住别的工具里的内置命令。

Cursor 有子 Agent。对照 SPEC 审查时，要明确要求新开一个没看过实现的子 Agent。

Hooks 的项目文件是 `.cursor/hooks.json`，用户文件是 `~/.cursor/hooks.json`。`stop` 事件用 `followup_message` 让会话继续，和 Claude、Codex 的 `decision: block` 不是同一种 JSON。默认 `loop_limit` 是 5。权限类 hook 在崩溃、超时或非 2 的退出码上默认放行，除非该条设了 `failClosed: true`。示例在 `templates/hooks/cursor/`，安装脚本默认不复制。

文档：

- <https://cursor.com/docs/rules>
- <https://cursor.com/docs/skills>
- <https://cursor.com/docs/hooks>
- <https://cursor.com/blog/agent-best-practices>
