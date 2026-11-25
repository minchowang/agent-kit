# Hook 示例

默认不安装。复制这些文件，或运行：

```bash
./scripts/install.sh --hooks-into /path/to/project
```

`--hooks-into` 只在目标文件不存在时复制，不覆盖已有的 `settings.json`、`hooks.json` 或 rules。上级目录是符号链接时跳过。卸载不会删除这些副本，因为你可能已经改过。

复制之后还要自己写验证命令。在项目里创建 `.agent-kit/verify-command`，只放一行命令。没有这个文件，也没有 `VERIFY_COMMAND` 时，Stop hook 放行。脚本解析失败、缺少 python3 或临时目录不可用时也放行，避免把会话卡死。验证命令自己失败时才会拦住结束。

要让交付文档每次结束前都过一遍检查，把 doc-check 写进 `.agent-kit/verify-command`，示例见 `verify-command.example`。它只查最近改过的文档，有问题时 Stop hook 拦住结束，agent 会按输出修改后再结束。

这不是安全闸门。Codex 的文档写明：`PreToolUse` 出错、超时或返回坏掉的响应时，工具调用仍可能继续。Cursor 的权限类 hook 在崩溃、超时或非 2 退出码时默认放行，除非那一条设了 `failClosed`。Claude Code 的 Stop hook 连续拦住大约 8 次且中间没有工具调用时，也会放行；可用 `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` 调整。

## Claude Code

`claude/settings.example.json` 含有 Stop hook，以及拒绝读取 `.env`、`.env.*` 和 `secrets/**` 的 deny 规则。官方写法是 `Read(./.env)` 和 `Read(./secrets/**)`。deny 挡的是 Claude 的读文件工具，以及它能认出的一部分 shell 读文件方式。它挡不住自己打开文件的 Python 或 Node 脚本。

格式化不在这份 settings 里。需要时把 `claude/format.fragment.json` 合并进 `hooks.PostToolUse`，并设置 `FORMAT_COMMAND` 或 `.agent-kit/format-command`。官方示例用的是 `PostToolUse` 加 `Edit|Write`。

`/goal` 是会话里的 Stop hook，条件由另一个模型看对话来判断，它自己不跑命令。要硬性检查时用这里的命令 hook。

## Codex

`codex/hooks.example.json` 只注册 Stop。命令通过 `git rev-parse --show-toplevel` 找仓库，避免写死路径。项目级 `hooks.json` 要放在受信任的 `.codex/` 下才会加载。

`codex/rules/default.rules` 示范强推前缀，以及 `gh pr merge` 和 `origin pr merge`。这是合并停点的示例，不拦截任务分支上的普通 `git merge`。`prefix_rule` 必须从头匹配参数，所以 `git push origin --force` 不会被这些规则拦住。规则语言可能变化。

Claude 的 `settings.example.json` 同样拒绝 `Bash(gh pr merge *)` 和 `Bash(origin pr merge *)`。写法核对过 2026-11-25 的权限文档：deny 先于 ask 和 allow，尾部空格加 `*` 也匹配不带参数的命令。生产发布命令随环境变化，不写进这份通用示例。

Cursor 的示例只有 Stop hook。这次没有在 Cursor 里验证 `beforeShellExecution`，所以没有加拒绝合并的脚本。

## Cursor

`cursor/hooks.example.json` 使用 `stop` 和 `followup_message`，`loop_limit` 设为 5。项目 hook 从仓库根目录运行，所以命令写的是 `.cursor/hooks/stop-verify.sh`。

文档：

- <https://code.claude.com/docs/en/hooks>
- <https://code.claude.com/docs/en/permissions>
- <https://code.claude.com/docs/en/goal>
- <https://developers.openai.com/codex/hooks>
- <https://developers.openai.com/codex/rules>
- <https://cursor.com/docs/hooks>
