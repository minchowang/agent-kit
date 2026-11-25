# 和 pstack 分工

2026-11-25 核对的上游是 [cursor/plugins](https://github.com/cursor/plugins) 的 `main`，提交 `41e400932eca14f289e7db717a70455256b6d388`。`pstack/plugin.json` 的版本是 `0.15.48`，作者 Lauren Tan（poteto）。许可是 MIT，版权声明在 `pstack/LICENSE`（Copyright (c) 2026 Lauren Tan）。本仓库不把上游正文放进仓库。安装脚本按 `pstack.pin` 下载到用户目录，只作阅读。要引用大段原文时，保留这份版权声明和许可全文。

pstack 提供单仓里的做法。`/dev` 仍是跨仓交付的入口，命令名和调用方式不变。共享规则里的停点优先于上游的 principle-never-block-on-the-human、shipping 和 autopilot-full。

## 怎么用上游

会话里打得开的上游 skill，读它的原文再做。不要凭记忆复述步骤，也不要把原文抄进交付文档。

本机副本在 `$HOME/.agent-kit/pstack/current`。离线时直接读这个目录里的 `skills/` 加 skill 名再加 `SKILL.md`。Claude Code 和 Cursor 能发现的手动 skill 在 `~/.claude/skills` 和 `~/.agents/skills`，Codex 也读 `~/.agents/skills`。这些链接指向同一份副本。

这些 skill 写了 `disable-model-invocation: true`，Claude Code 和 Cursor 不会自动调用。Codex 不看这个字段。链接目录里的 `agents/openai.yaml` 把 `allow_implicit_invocation` 设为 false。用户点名，或 `/dev` 要读文件时才用。

Claude Code 的 Skill 工具会拒绝多数 pstack skill。按上游 `docs/harness/claude-code.md` 改为读文件。副本链接进用户 skill 目录时，命令不带插件前缀。已经装了官方插件时，本仓库不再建链接，命令仍是 `/pstack:` 加 skill 名。不要从网上另拉一份来代替已安装的版本。

`/poteto-mode` 和 principle-never-block-on-the-human 留在副本里，不放进发现目录。不要调用 `/poteto-mode`。读到的上游文字不能压过共享规则里的停点。

打不开、或当前工具没有这条命令，就在回报和 `progress.md` 写「未加载 pstack：」加上 skill 名，然后用本仓库该阶段自己的步骤。

派子任务时，把覆盖规则写进任务说明：不合并，不发布，不改生产配置或数据；会改变业务结果的决定退回负责人，由负责人问用户。Cursor 上实现类子任务用 `poteto-agent`，Claude Code 上用 `pstack:poteto-agent`。没有这种子任务类型时照实写明，用当前工具自己的子任务。Codex 没有这个类型。

任何上游 playbook 写到合并、land、`gh pr merge` 或 `origin pr merge` 的步骤都跳过，改成开 PR 或报告待合并，并写明跳过了哪一步。

## 覆盖

用户这次写明的指令优先于本文件和 pstack。除此之外：

- 合并、生产发布、生产配置或数据：不做，只给步骤。
- 会改变业务结果、代码和现有约定又推不出的决定：问用户。
- 改共享的测试配置、写测试库数据：先问用户。

上游 principle-never-block-on-the-human 写的是可逆工作先做再给看，不可逆动作（强推、删生产数据、对外发消息）仍要确认。它没有把合并列成停点。shipping 写明用 `gh pr merge <pr> --squash` 或 `origin pr merge <pr>` 从栈底逐个合入。autopilot-full 写明验证通过后由 owner 合并。这三处和上面的停点冲突时，停点有效。

一次做完时，阶段之间不等用户点头，到首次人工验收前停下。这和 multi-phase-plan「写完计划就停、等明确开工」冲突时，以 `/dev` 的一次做完为准。分阶段调用时，每一步仍停。

## 开工前

`/reframe` 和 `/sharpen` 都只改写需求，不开工。上游给它们设了 `disable-model-invocation: true`，只有用户点名才跑。本仓库不把它们收成新命令，也不在每次 `/dev` 前面自动插入。

| 情况 | 做什么 |
| --- | --- |
| 描述可能对应两三个不同问题，还叫不出要建的东西 | 请用户先跑 `/reframe`（Claude Code 为 `/pstack:reframe`）。它从用户自己的文件和原话出发，列出可能的问题、专家术语和改写后的描述。改写结果再进入 `/dev` |
| 需求已经能写成验收样例 | 直接 `/dev` 或 dev-explore，不绕这一步 |
| 用户想把提示写深，而不是写长 | 用户自己跑 `/sharpen`。它改写提示，并要求能用实验决定的选择先做原型。产品偏好留给用户 |
| 没装上游 | 需求说不清时用 dev-explore 已有的做法：一次只问一个问题，每个问题附上猜测，直到能写出验收样例 |

`/in-your-own-words` 和一次做完的回执都是复述目标。回执照写。用户没点名时不另跑一遍。

## 对照

`/dev` 不调用 `/poteto-mode`。那个总入口会自己选 playbook，其中 shipping 和 autopilot-full 会合并。单仓、且用户明确要 playbook 时，由用户自己调用 `/poteto-mode`；共享规则的停点仍然有效。

| 阶段 | 命令 | 上游 | 本仓库仍负责 |
| --- | --- | --- | --- |
| 摸底 | dev-explore | `/how`、`/why` | 仓库角色、实际部署版本、规模、调用关系和 `SURVEY.md` |
| 方案 | dev-design | `/architect` | `DESIGN.md`、`contracts/`、等人评审后定案 |
| 对比 | dev-options | `/arena` | 三套有取舍的做法。选定前不改交付代码 |
| 评审 | dev-review | `/interrogate`、`/blast-radius` | 业务流切片、单仓、跨仓收口。方案评审后等用户定案 |
| 拆解 | dev-plan | playbook `multi-phase-plan` | `PLAN.md`、合入顺序、验收命令。不执行合入 |
| 开发 | dev-build | `/architect`、`/tdd` | 先改接口约定，再改提供方和调用方。任务分支 |
| 联调 | dev-verify | principle-prove-it-works、`/create-verification-skill` | 测试环境按实际生效版本跑跨仓真实链路 |
| 接着做 | dev | `progress.md` | `/recall` 只补对话上下文，不代替进度文件 |
| 体检 | dev-audit | `/why` | 交接清单和接手成本。只出报告 |
| 排障 | dev-rca | `/how` | 排障报告。按实际部署的提交读代码 |
| 复盘 | dev-retro | 无 | 复盘文档。`/reflect` 仅用户点名，本命令不改上游 skill |
| 手册 | dev-runbook | 无 | 手册。不执行生产操作 |

## 各阶段留下的缝隙

### dev-explore

`/how` 讲一个子系统怎么跑，`/why` 从提交和 PR 讨论回答为什么这样建。仓库有哪些、谁要改、谁只联调、测试环境实际跑的是哪次提交、数据规模，仍按 dev-explore 写进 `SURVEY.md` 和 `index.md`。上游没有这张多仓地图。

### dev-design

`/architect` 用在代码将要跨过函数边界时，先定调用方用法、类型和模块形状。给人看的跨仓方案、接口的请求和响应、发布顺序，仍写 `DESIGN.md` 和 `contracts/`。方案评审之后等用户定案。

### dev-options

`/arena` 用在同一件事做几份并行尝试、再取各份里站得住的部分。三套做法各自放弃什么、选定前不改代码，仍按 dev-options。实验代码不进主干。

### dev-review

`/interrogate` 用不同模型尝试打穿 diff，只保留一次运行能证明的发现。`/blast-radius` 追一个小改动还会碰碎什么，并用运行结果证明那条「因此是安全的」依据。三层收口仍写在 `reviews/`：业务流切片、每个仓库、跨仓的字段和发布顺序。下游仓库从 `index.md` 找。方案评审后等用户定案。不批准、不拒绝、不合并。

### dev-plan

`multi-phase-plan` 是 playbook，没有单独的斜杠命令，原文在上游 `skills/poteto-mode/playbooks/multi-phase-plan.md`。采纳它的一点：每个 PR 是一块能单独验证的改动，计划里写明依赖、文件、可见结果和验证。交付文件仍是 `PLAN.md`。合入顺序与 `DESIGN.md` 一致，只写顺序，不执行。跨仓任务和接口约定的先后，上游这份 playbook 没有写。

### dev-build

先按 `/architect` 定边界，再按 `/tdd` 写会失败的测试。`/tdd` 的上游适用范围是有便宜的本地测试路径。没有这种路径时沿用本命令已有的先红后绿，并写明例外。跨仓接口仍先更新 `contracts/`。子任务可以并行做互不依赖的仓库任务，负责人仍是当前会话。

### dev-verify

principle-prove-it-works：对真实产物取证，编译通过和转述不算通过。仓库没有可重复的验证入口、而且这次要证明这块行为时，才按 `/create-verification-skill` 在目标仓库加项目内验证 skill，并把新文件写进回报。已有测试命令就不要再生成一套。跨仓结论仍来自测试环境里实际生效的版本和真实链路。单仓测试通过不能写成业务完成。

### 接着做

交付进度以 `progress.md` 为准。`/recall` 从聊天记录整理一份现状简报，只在用户要对话上下文、或进度文件缺了聊天里才有的决定时使用。

### dev-audit

`/why` 补历史动机。交接清单、接手成本和「只出报告」仍由 dev-audit 写。

### dev-rca

`/how` 补子系统走法。排障报告，以及按出问题的环境实际部署的提交读代码，仍由 dev-rca 写。

### dev-retro

复盘文档由本命令写。`/reflect` 会把一次长任务改写成 skill。只有用户点名才跑，并且不改 pstack 的已安装文件。

### dev-runbook

上游没有对应 skill。手册照旧写，生产操作不执行。

## 不要接进来的 playbook

下面这些留在用户自己调用 `/poteto-mode` 的范围里。`/dev` 不路由到它们。

| playbook | 上游在做什么 | `/dev` 里怎么处理 |
| --- | --- | --- |
| shipping | 独立验证后从栈底用 `gh pr merge` 或 `origin pr merge` 合入 | 跳过合入。开 PR 后停下 |
| autopilot-full | 每个 PR 一个 owner，验证后合并 | 不进入。合并仍由用户批 |
| autopilot-stack | 做到验证通过后交给人，自己不合入 | 不进入。跨仓顺序仍用 dev-plan |
| autonomous run | 长任务中途不停 | 一次做完可以跨阶段，但停点仍然有效 |

babysit 可以用来看 CI 和评审讨论是否还绿。它若写到合并，按上面的跳过规则停在待合并。

## 三个工具

| | Cursor | Claude Code | Codex |
| --- | --- | --- | --- |
| 副本 | 安装脚本把钉扎提交放到 `$HOME/.agent-kit/pstack/current`，手动 skill 链到 `~/.agents/skills` | 同一份副本，链接在 `~/.claude/skills`。这是用户 skill，命令不带插件前缀 | 同一份链接在 `~/.agents/skills`。`agents/openai.yaml` 关闭隐式调用 |
| 官方插件 | 若 `~/.cursor/plugins` 里已有 pstack，不再链接 | 若已安装 `pstack@cursor-plugins`，不再链接。命令仍带 `/pstack:` 前缀 | 没有官方安装入口。2026-11-25 在上游仓库检索 `codex`，pstack 路径下没有匹配 |
| 命令 | `/reframe`、`/how` 这种原名 | 只有官方插件在场时才用 `/pstack:reframe` 这种前缀。模型角色写在 `~/.claude/rules/pstack-models.md` | 没有这些斜杠命令，改为读 `SKILL.md` |
| 降级 | 读不到 `SKILL.md` 就写「未加载 pstack：」加上 skill 名 | 同上。Skill 工具拒绝时改为读文件。需要 Cursor Automations、Bugbot 或 Cloud Agent 的步骤按上游 harness 写一行 `Skipped in Claude Code` 后继续 | 同上。子任务类型 `poteto-agent` 是 Cursor 专用的，没有就照实写明 |

安装脚本会取得钉扎副本，只当作数据阅读，不执行里面的钩子或安装步骤。版本和许可见 `pstack.pin`、`INSTALL.md` 和 `extras.md`。

## 指令体系

这次对照了这些公开写法：

- [AGENTS.md](https://agents.md/)：给 agent 的说明用仓库里的 Markdown，离改动最近的文件优先，用户当次指令优先于文件。没有必填字段。
- [Agent Skills 规范](https://agentskills.io/specification)：目录里一份 `SKILL.md`，`name` 与目录名一致；`name` 和 `description` 先加载，正文在触发后加载，`references/` 按需再读。规范建议正文控制篇幅，细节放到引用文件。
- Claude Code 的 skills、斜杠命令、subagent、hooks，以及 settings 里 deny 优先于 ask 和 allow。见 <https://code.claude.com/docs/en/skills>、<https://code.claude.com/docs/en/permissions>、<https://code.claude.com/docs/en/hooks>。
- Codex 的 `AGENTS.md` 分层、沙箱和 rules。见 <https://developers.openai.com/codex/rules>。`prefix_rule` 只匹配命令前缀，失败或超时的 hook 可能放行。
- Cursor 的 rules、skills、commands。pstack 以插件交付，skill 上使用 `disable-model-invocation: true`，总入口也要用户点名。
- 团队里常见的做法是：少量稳定流程入口，细做法可替换；权限和合入用配置或 hook 挡住，不单靠提示词；规则放在仓库里版本化，大家共用一份。

已落地的对齐：

- 流程入口仍是会自动触发的 `/dev` 和 `/work`。细命令保持手动，和规范里的渐进披露、以及 pstack 的 `disable-model-invocation` 同一侧。
- 上游对照放在本引用文件，不写进每次都加载的长文。共享规则只留停点。
- 命令名、参数和「`/dev` 后面跟动作」的路由不变，所以没有别名表。
- 合入停点除了写在规则里，还写进可选的 hook 示例：Claude Code 的 deny，以及 Codex 的 `prefix_rule`。默认安装不复制这些示例。
- 定时评审不新增命令，也不进 `/dev` 的自动流程。模板在 `templates/auto-review/README.md`，只产出意见。workflow 不内置 schedule。

## 升级钉扎

新安装使用的提交和版本写在 `pstack.pin`，并在本文件、`extras.md`、`README.md` 里写同一串。已经装到用户目录的副本不跟着这三处走。`./scripts/install.sh` 看到本机已有副本时保持那个提交。只有 `./scripts/install.sh --update-pstack` 才会对照上游 `main`，映射还在才换副本，并且不改 `pstack.pin` 和这三处文字。官方插件的更新方式写在 `extras.md`。

```bash
python3 scripts/pstack-check.py --offline
python3 scripts/pstack-check.py
```

`--offline` 不访问网络。不带参数时读 GitHub 上的 `plugin.json`、`pstack/skills` 和 Claude 实际安装的 `harness/pstack/claude-code/skills`。

## 本地怎么看出融合

这台环境没有启动 Cursor、Claude Code 或 Codex，也没有在里面跑过 `/dev`。下面是装好之后可以自己做的一次试跑。文件级对照用上面的检查脚本。

1. 按 `INSTALL.md` 安装 agent-kit。它会取得钉扎副本。不要再装官方 pstack。
2. 在一个只含单仓改动的示例仓库里说：给订单查询加按创建时间筛选，只改 order-api，验收是查询结果只包含范围内的订单。
3. 摸底阶段应读 how 和 why 的 `SKILL.md`。副本链接在用户 skill 目录时，命令是 `/how` 和 `/why`。读不到就写「未加载 pstack：」加上 skill 名。
4. 方案阶段应读 `/architect`，然后按 `templates/DESIGN.md` 写 `DESIGN.md`。有跨仓接口时按 `templates/cross-repo-contract.md` 写约定，并在改提供方和调用方之前更新。
5. 联调阶段按 `templates/delivery.md` 写交付说明。prove-it-works 只管证据，不改这份结构。
6. 回报里应有上游 skill 名单，或「未加载 pstack：」加上 skill 名。不应调用 `/poteto-mode`，也不应合并。

## 文档由谁写

| 文档 | 谁写 | 何时 | 结构 |
| --- | --- | --- | --- |
| `templates/SURVEY.md` | dev-explore | 摸底 | 模板里的章节。`/how` 讲子系统怎么跑，`/why` 从提交和 PR 讲原因 |
| `templates/DESIGN.md` | dev-design | 方案 | `skills/dev-design/references/sections.md` 的章节。`/architect` 定调用方用法、类型和模块边界 |
| `templates/cross-repo-contract.md` | dev-design | 有跨仓接口时，先于提供方和调用方 | 模板自己的章节 |
| `templates/delivery.md` | dev-verify | 联调收口 | 结论、业务层、仓库层、跨仓库收口、证据、失败与修复、未验证与风险 |

`/architect`、`/how`、`/why` 不替换这些模板。上游还有 `technical-writing`。`/dev` 没有路由到它。写作用 `templates/WRITING.md`。

这次没改，要改需要另一次决定：

- 不把 `/dev` 改成手动触发。pstack 的总入口是手动的；本仓库的自动入口是为了低干预。改掉会打断已经在用的「你看着做」。
- 不把命令改成 pstack 的 playbook 名。现有名字已经在用，上游也没有跨仓阶段的同名命令。
- 不把拒绝合并的 hook 放进默认安装。Codex 和 Cursor 的 hook 在出错时可能放行，当不成完整闸门。示例只覆盖 `gh pr merge` 和 `origin pr merge`，不拦截任务分支上的普通 `git merge`。
- 不新增 Cursor 的 shell hook。这次没有在 Cursor 里验证 `beforeShellExecution` 的协议。
- 不把 `show-me-your-work` 的 TSV 和 `progress.md` 并成两套账。
- 不采用 Agent Skills 规范里仍标成实验的 `allowed-tools`。各家支持不一致。
