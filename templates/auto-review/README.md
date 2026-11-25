# 定时自动评审

这份模板扫描已经合进默认分支的代码，把意见写进一个固定 issue。它不改文件，不开修复 PR，也不合并。

workflow 里没有 schedule。人可以在 Actions 页面手动跑，仓库外的调度也可以发 `repository_dispatch`。

交付过程中的方案评审和代码评审仍走 `/dev-review`。PR 上的即时评审用各家官方的 PR 评审，不用这份模板。

模板放在本目录。复制到业务仓库并改配置后才运行。agent-kit 自己的 `.github/workflows` 不放这份任务，安装脚本也不复制它。

## 两种评审

| | PR 评审 | 这次扫描 |
| --- | --- | --- |
| 看什么 | 这一次 PR 的 diff | 默认分支上，上次扫描之后或回看天数内的变更 |
| 何时跑 | PR 更新或有人点名 | `workflow_dispatch`，或外部系统发 `repository_dispatch` |
| 结果 | PR 评论 | 一个持续更新的 issue，或自动化运行的输出 |
| 改代码 | 默认不改。Bugbot Autofix 会改，本模板不启用 | 不改 |

## 三家工具

| 工具 | PR 评审 | 这次扫描 | 本模板怎么用 |
| --- | --- | --- | --- |
| Claude Code | 官方 `/code-review`，评论写在 PR 上 | `anthropics/claude-code-action@v1`，`prompt` 触发自动化模式 | `workflows/auto-review-claude.yml` |
| Codex | 云端 code review 审 PR。action 也能审 PR | `openai/codex-action@v1` 跑 `codex exec` | `workflows/auto-review-codex.yml`，`sandbox: read-only` |
| Cursor | Bugbot 只审 PR diff。评论 `cursor review` 或 `bugbot run` 可手动触发 | 手动跑一次，或由你自己的外部调度调用。不在这里配置 cron | 粘贴提示词。没有可提交的 workflow |

两份 GitHub workflow 只启用一份。两份一起开会把同一次 diff 评两遍。

## 模板怎么补缝

官方 action 负责跑模型。本目录只补它们没有的约束，并接到现有的 dev-review、dev-audit：

- 三级仍是必须改、建议改、不采纳。三层仍是业务流切片、仓库层、跨仓。
- 没有方案就写「没有 DESIGN」。只有一个模型就写「未做跨模型审查」。
- 历史归类要有提交证据，否则写「未做历史归类」。
- 没配 `related_repos` 时，跨仓只根据当前 diff 里出现的契约列下游。配了并且检出成功时，可以读那些只读副本。这不代替 dev-verify 的实链验证。
- 每个仓库一份 workflow。`repos` 只是复制清单，不会去克隆别的仓库。
- 只配一个 `paths` 时，用上次成功运行的提交做增量。配了多个目录时按 `github.run_number` 轮转，并用 `lookback_days` 回看。回看天数要盖住你自己两次运行之间会转完的一轮。
- 未配置 `paths` 时直接跳过，避免一次扫完整仓。
- 文件数和 diff 行数有上限。模型侧 Claude 限制 `--max-turns 6`，工具只给 Read、Grep、Glob。
- 同一范围标记已经评论过就不再发。评论超过长度会截断。
- 范围 diff 和最终评论都会打码常见密钥样式。模型步骤不打开完整日志。
- 没配对应密钥时跳过模型，不把别的 CI 跑红。用 Actions 页面的 Run workflow 可以手工跑一次。

模型作业的 `GITHUB_TOKEN` 只有 `contents: read`。Claude 这一步传入的是这个 token，不用 Claude GitHub App 自带的写权限。检出使用 `persist-credentials: false`。发布评论的作业单独要 `issues: write`。`actions: write` 只给上传 artifact 和查询上次成功运行，不给内容写权限。

## 业务 skill

`skills` 留空时，范围文件和报告写「未加载业务 skill，未做端到端判断」。这时不检出 `related_repos`，也不做端到端判断。

写了 skill 之后，模型先读这些文件，再按业务流切片看本仓 diff。只评契约、数据流、时序和时间口径、幂等、上下游兼容。每条意见标明来自哪个 skill。文件不存在或仓库没检出，写未能验证。

本仓 skill 写相对路径，例如 `skills/billing/SKILL.md`。别的仓库写成 `owner/repo:skills/billing/SKILL.md`。路径不能是绝对路径，也不能含 `..`。

`related_repos` 写成 `owner/repo`。检出是只读的浅克隆，令牌只从 secret `AUTO_REVIEW_READ_TOKEN` 读取，不写进 remote。没有这枚令牌时，该仓库记为未检出，评审继续，相关结论写未能验证。

## 启用

1. 选一个业务仓库。把 `workflows/` 里的一份文件复制到该仓库的 `.github/workflows/`。
2. 把 `select-scope.py`、`prepare-business.py`、`dedupe-report.py`、`extract-report.py`、`prompt.md`、`report.schema.json`、`config.example.yml` 复制到该仓库的 `.github/auto-review/`。
3. 把 `config.example.yml` 复制成 `config.yml`。改 `paths`。多个目录时把 `lookback_days` 调到能盖住一整轮。需要端到端意见时再填 `skills` 和 `related_repos`。
4. 在仓库的 Actions secrets 里添加 `ANTHROPIC_API_KEY` 或 `OPENAI_API_KEY`。要读私有上下游时再加 `AUTO_REVIEW_READ_TOKEN`。不要写进文件，也不要写进日志。
5. 提交到默认分支。手动跑：`gh workflow run auto-review-claude.yml --repo YOUR_ORG/YOUR_REPO --ref main`。
6. 仓库外的调度：`gh api --method POST /repos/YOUR_ORG/YOUR_REPO/dispatches -f event_type=auto-review`。`event_type` 必须是 `auto-review`。令牌需要仓库写权限，不要写进文件。
7. 用 Run workflow 跑一次。确认只多了 issue 评论，没有新提交，也没有新 PR。
8. Cursor 的 PR 评审用 Bugbot，并保持 Autofix 关闭。可选的 `bugbot.example.yaml` 会把该仓库的 Autofix 降为关闭。团队已经打开 Autofix 时，先确认再复制。
9. Cursor 不在这里建 cron。需要时由人在 Automations 里手动跑一次，或从外部系统触发。先贴 `cursor-automation-prompt.md`，再贴 `prompt.md`。指定要读的仓库，并关掉 Open pull request。

创建 dispatch 的接口见 <https://docs.github.com/en/rest/repos/repos#create-a-repository-dispatch-event>。

## 停用

- GitHub：在 Actions 页面 Disable workflow，或把 `config.yml` 的 `enabled` 设为 `false` 后提交。
- Cursor：关掉对应的 Automation。Bugbot 用仓库开关关掉。

## 降级

- Codex 没有 pstack 那种安装入口。这次扫描不依赖 pstack，直接按 `prompt.md` 的三层写。
- Codex workflow 写的是 `sandbox: read-only`。2026-11-25 的 `v1` 也有 `permission-profile`，两者互斥。actionlint 1.7.12 自带的元数据还没有后一个输入，所以模板只用 sandbox。
- 不把 `safety-strategy` 设成 `read-only`。那种模式会断网，模型可能连不上本机代理。Linux 上只要传了 prompt，这份 action 会跳过默认的 drop-sudo。推送防护靠只读 sandbox、只读 token，以及检出时不留凭证。
- 触发人要能通过写权限检查。`repository_dispatch` 用的令牌属于 bot 时，Codex 这条会失败。不要为了绕过检查把 `allow-bots` 设成对所有 bot 开放。
- Claude 仍要求触发人是人类。不要把 `allowed_bots` 设成 `*`。
- 单模型做不到 `/dev-review` 的跨模型和独立核实。报告里写「未做跨模型审查」。
- Cursor 不能从本仓库提交一份会自己跑起来的 Automation。Open pull request 默认开启，必须在设置里关掉。
- Vulnerability Remediation 会扫描已合入代码并让 agent 改代码。它和「只出意见」冲突，不采用。
- 没有 `AUTO_REVIEW_READ_TOKEN` 时不检出相关仓库，相关结论写未能验证。检出的副本只供这一次阅读。
- 已经提交进仓库的密钥，模型仍可能用 Read 读到。范围 diff 会先打码，评论发布前再打一次。不要把密钥提交进仓库。

## 来源

2026-11-25 核对：

- GitHub Actions 的 `workflow_dispatch` 和 `repository_dispatch`。见 <https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows>。
- 创建 dispatch 的接口见 <https://docs.github.com/en/rest/repos/repos#create-a-repository-dispatch-event>。
- Claude Code GitHub Action 的自动化模式、权限和密钥写法。见 <https://code.claude.com/docs/en/github-actions>。action 输入以 `anthropics/claude-code-action` 的 `action.yml` 为准，使用 `@v1`。
- Codex action 的 `prompt-file`、`output-file`、`permission-profile` 和 `output-schema-file`。见 <https://github.com/openai/codex-action>。权限档见 <https://developers.openai.com/codex/permissions>。PR 级产品见 <https://developers.openai.com/codex/cloud/code-review>。
- Bugbot 只分析 PR diff，检查名是 `Cursor Bugbot`。见 <https://cursor.com/docs/bugbot>。
- Automations 的 cron 不在本模板里使用。Open pull request 默认开启。见 <https://cursor.com/docs/cloud-agent/automations>。

## 校验

能在本机做的是：Python 语法、选范围、业务 skill 上下文和去重的临时仓库测试、文档检查，以及装了 actionlint 时的 workflow 语法。

这台环境没有跑过真实的 `workflow_dispatch`，也没有调用 Claude、Codex 或 Cursor 的评审接口。密钥、issue 评论和「模型确实不推送」都要在业务仓库里用 Run workflow 看一次。
