# agent-kit

先写清可观察的完成标准，再让 agent 对着它验证。范围外的问题只列出来。没跑过的检查写成未验证。同一套用法给 Codex、Claude Code，以及会读 `AGENTS.md` 和 `SKILL.md` 的 Cursor。

常驻规则在 `shared/AGENTS.md`。仓库根目录的 `AGENTS.md` 只写怎么维护本仓库，安装脚本不会把它装进用户主目录。

## 安装和更新

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit
./scripts/install.sh
```

更新：

```bash
git pull
./scripts/install.sh
```

只改规则或 skill 的文字时，`git pull` 就够，链接指向仓库文件。增加或改名 skill 之后要再跑一次安装脚本。目标已经正确时，它不会改文件。

确认 Codex、Claude Code 和 Cursor 能看到同一套内容：

```bash
ls -l "$HOME/.codex/AGENTS.md"
ls -l "$HOME/.claude/agent-kit/AGENTS.md"
ls -l "$HOME/.agents/skills"
ls -l "$HOME/.claude/skills"
```

前两个应指向本仓库的 `shared/AGENTS.md`。skills 应出现在 `$HOME/.agents/skills` 和 `$HOME/.claude/skills`。Codex 读 `$HOME/.agents/skills`。Claude Code 读 `$HOME/.claude/skills`，用 `/名称` 调用。Cursor 也会读 `$HOME/.agents/skills`，本地一般不必再加 `--cursor-skills`。

在工具里再确认一次：Codex 运行 `/skills`，应能看到 `options`、`spec`、`check-spec`、`review-spec`、`recon`、`deliver`。Claude Code 输入 `/spec` 应出现本工具的描述，而不是一个不存在的命令。Cursor 在 Agent 的 skills 列表里看同名条目。本环境没有启动这三个产品，所以上面是按文档核对路径，不是一次实测加载。

卸载：

```bash
./scripts/uninstall.sh
```

只删除清单里记录的、而且仍然指向当时目标的链接，并去掉 Claude 导入块。用户自己的 skill、`AGENTS.override.md` 和 `config.toml` 不动。清单丢了就不会猜测该删什么。

下面的测试只用临时目录，不会安装到当前用户的真实主目录：

```bash
./tests/test-install.sh
```

## 日常小任务

范围清楚就直接做，不必先写 SPEC，也不必出三套方案。

> 把登录失败时的提示改成「账号或密码不正确」。只改这一处文案。跑这个仓库 README 里的测试命令，把命令和结果写在结尾。

## 复杂任务

用户只给一句业务需求时，用 deliver，不必自己走下面的步骤。下面是想点名步骤时的顺序。

1. 验收还看不清时，用 spec 写 `SPEC.md`。已经能观察的完成标准不必再写一份。
2. 能写成测试的验收，先写会失败的测试，看到它按预期失败，再写刚好让它通过的实现。
3. 只有做法之间真有取舍时才用 options。`/plan` 是工具自带的计划模式。
4. 改动大时按业务切片拆。大约 1500 行只是提醒，不是硬阈值。
5. 用 Codex 的 `/goal`，或本仓库可选的 Stop hook，按验收命令循环。Claude Code 的 `/goal` 是另一个模型看对话，它不代替实际跑命令。
6. 仓库层用 review-spec。业务层和跨仓库收口由 deliver 一起写。做不到独立审查就标明，不要换成用户手工搬上下文。
7. 用 retro 看返工。同一类问题第二次出现，优先写成 lint、测试或 CI。

## 多项目联合开发

一次对话一个交付负责人。用户不用按仓库开会话，也不用在会话之间传上下文。负责人自己找仓库，按需用 worktree，改接口时先更新约定，再改提供方和调用方。

不熟悉的仓库用 recon，只读。已有短索引且未过期时不要全库重扫。地图和接口约定分别用 `templates/project-map.md`、`templates/index.md` 和 `templates/cross-repo-contract.md`。会改变业务结果、代码又推不出的选择才问用户。

实现展开前，先在安全的测试环境跑最小的一条真实链路。各仓库测试通过不等于做完。三层审查记在 `templates/delivery.md`：

1. 业务层按可验收的切片写原行为、新行为、范围外、仓库和 PR、风险、验收例子和证据。
2. 仓库层写每个 PR 的实现、安全、测试、可维护性，回链切片和依赖，并说明能否单独合并或发布。
3. 跨仓库收口写字段、状态、权限、错误语义、共享数据、版本兼容、迁移和发布顺序、回滚或前向修复，以及这次提交组合下的真实联调。

审查发现要修的就修，修完重跑受影响的链路，再核对那条发现。关键链路没跑通只能是 partial 或 blocked。不自动合并，也不部署。

### 示例

下面这条不是本仓库的功能，只说明从一句话到交付怎么用。

> 用户下单后，订单状态要能在管理后台看到；支付失败要能重试一次。你自己找该改的仓库。

新开一个会话，只发这句话。负责人用 deliver：读或建立短索引，用几句回执说明业务理解、边界、关键验收和待决，然后自己定切片。在测试环境跑通「下单 → 支付失败 → 重试一次 → 后台看得到状态」。三层审查和证据交给用户。用户第一次看的是这条业务是否成立，不是中途每个仓库的 diff。之后如果要改退款规则，那是另一次范围。

Claude Code 加多目录，2026-11-20 核对过 [CLI reference](https://code.claude.com/docs/en/cli-reference) 和 [large codebases](https://code.claude.com/docs/en/large-codebases)：

```bash
claude --add-dir ../apps ../lib
```

会话里用 `/add-dir`。要一直带上，把路径写进 `permissions.additionalDirectories`。`--add-dir` 让 Claude 能读和改这些目录里的文件，路径必须是已存在的目录。大多数 `.claude/` 配置不会从这些目录发现。用 `--add-dir` 或 `/add-dir` 时，对方的 skills 会加载；要连 CLAUDE.md 和 rules 一起加载，启动前设置 `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1`。写在 `additionalDirectories` 里的目录只给文件访问，不加载 CLAUDE.md、rules 和 skills。

Codex 加多目录，同一天核对过 [CLI reference](https://developers.openai.com/codex/cli/reference) 和 [config reference](https://developers.openai.com/codex/config-reference)：

```bash
codex --cd ../api
codex --add-dir ../web --add-dir ../contracts
```

`--cd`（`-C`）设置这次会话的工作目录。`--add-dir` 可以重复，文档写的是在主工作区之外再给这些目录写权限。需要更多目录的写权限时，文档建议用它，而不是改成 `--sandbox danger-full-access`。要长期保留，在 `sandbox_mode = "workspace-write"` 时配置 `sandbox_workspace_write.writable_roots`。

可以在总目录执行 `codex`，或 `codex --cd <总目录>`。这只是把工作目录设成总目录。文档没有写它会自动把每个子仓库当成独立项目，也没有写 `--add-dir` 会加载那个目录自己的 `AGENTS.md`。总目录如果不是 Git 仓库，Codex 会不会读那里的 `AGENTS.md`，本次没有核实。协作规则要在每个仓库的 `AGENTS.md` 里留一句，或在会话里指出总目录的 `workspace-AGENTS.md`。

有人报告 Ubuntu 上 `--add-dir` 配合 workspace-write 没有放开写入，而 `writable_roots` 可以：<https://github.com/openai/codex/issues/18448>。本环境没有复现。

## 十条可以怎么说

前三条不用点名 skill。其余可以直接说下面的话。Codex 用 `$名称` 或 `/skills`。Claude Code 和 Cursor 用 `/名称`。

1. 这个失败从第一性原理看，最本质的原因是什么？先给证据，再修，并说明怎样验证原因已经消失。
2. 先问会改变选择的偏好和约束，再给三套有取舍的方案。我选定之前不要改代码。
3. 不要默认我的问题定义是对的。把需求、症状、原因、手段和目标分开。如果有更值得做的问题，先指出来。
4. 除了直接效果，继续写二阶、三阶影响：模块和调用方、用户行为、复杂度和以后的维护成本。标明哪些已经验证。
5. 别的领域怎么处理这类问题？借过来之前，写明类比在哪里会失效，以及怎样验证。
6. 假设当前方案是错的。找出最强反方、反例和边界，然后重新评估是维持、修补还是更换。
7. 看这个仓库真实的 Git 历史和关键 PR。分开写哪些是有意设计，哪些是遗留，哪些是为已经不存在的问题加的。不要编造提交。
8. 假设明天有一位能力很强、但完全不了解项目的工程师来接手。指出命名、抽象和职责上的认知成本。只出报告。
9. 分析最近 14 天最慢的 PR。写明时区、起止时间和数据缺口。没有读到的时长不要补。
10. 复盘最近 14 天的 bug、返工、回滚和重复修改，提炼共因，并建议规则、自动化或 skill。不要直接改我的全局配置。

第 9 条和第 10 条都由 retro 完成。天数换成自己的 N。原帖里的 `XX` 只是占位。

| 项 | 原则 | 放在哪里 | 不适用 |
| --- | --- | --- | --- |
| 1 | 第一性原理，修根因 | 常驻规则，按需写 | 原因已经有证据的小改 |
| 2 | 三套有取舍的方案 | `options` | 已经指定唯一做法。`/plan` 是工具自带的计划模式 |
| 3 | 质疑问题定义 | 常驻规则，按需写 | 完成标准已经写明 |
| 4 | 二阶、三阶影响 | 常驻规则，按需写 | 局部、可逆的小改 |
| 5 | 跨领域类比 | `cross` | 只是查一个 API |
| 6 | 最强反方 | `redteam` | 还没有方案 |
| 7 | Git 历史里的有意设计和遗留 | `history` | 没有提交或 PR 证据 |
| 8 | 接手成本 | `handover` | 只出报告 |
| 9 | 最慢的 PR 和数据缺口 | `retro` | 没有时间戳就不编时长 |
| 10 | 返工共因 | `retro` | 样本不够不能上升成规律 |

另外五个按需 skill：`deliver` 负责一次业务交付，`spec` 写验收，`check-spec` 按验收取证，`review-spec` 做仓库层审查，`recon` 只读摸底。验收取证不要占用 Claude Code 自带的 `/verify`。

## 权限底线

不建议使用 `--dangerously-skip-permissions`，也不建议使用绕过审批和沙箱的参数，例如 Codex 的 `--dangerously-bypass-approvals-and-sandbox`。长任务可以用工具自己的自动模式或 `/goal`，那和关掉沙箱不是一回事。

无人值守要放在 worktree 或容器里，并配上拒绝规则。示例在 `templates/hooks/`：Claude 拒绝读取 `.env` 和 `secrets/`，Codex 用前缀规则拒绝 force push。这些示例默认不安装。Codex 的 PreToolUse 出错或超时会放行，不是完整的安全闸。读拒绝也挡不住程序自己打开文件。

## 社区共识

下面是 2026-11-20 读过的公开说法，用来解释本仓库为什么这样写。没有把某个人的整套工作流原样搬过来。

- 给 agent 一条能自己判断做完没有的办法。界面用浏览器看，移动端用模拟器，后端要能一条命令启动。Boris Cherny：<https://x.com/bcherny/status/2063792263067754658>
- 像跟同事说话：说做什么、做到什么程度、怎样验证，不必先搭很多脚手架。Boris Cherny：<https://x.com/bcherny/status/2107565388250874193>
- 同一类问题第二次出现，写成 lint、测试或 CI，而不是再修一次。团队自己的审查标准写成 REVIEW.md。Boris Cherny：<https://x.com/bcherny/status/2077460395279692197>
- 把假设写出来。不要顺手改无关注释和代码，做完看有没有多余抽象和死代码。重要代码要有人看着。Andrej Karpathy：<https://x.com/karpathy/status/2015883857489522876>
- diff 大约超过 1500 行就考虑拆开再审。这是提醒，不是硬阈值，也不按文件机械拆。Mitchell Hashimoto：<https://x.com/mitchellh/status/2066645959539556852>
- 瓶颈会从写代码移到证明写对了。验收要分层，不要只靠一句「应该好了」。Addy Osmani：<https://x.com/addyosmani/status/2111604705340326393>
- `--dangerously-skip-permissions` 会把本该拦住的破坏命令放过去。Simon Willison：<https://x.com/simonw/status/1998447540916936947>

还有两处没有收成一条规则：

- 先计划，还是先粗做一版。Claude Code 和 Codex 都有计划模式；Boris Cherny 提醒不要过度搭脚手架。Mitchell Hashimoto 的做法是先宽松实现，diff 太大再拆。本仓库的默认是：小任务直接做；会影响结果的歧义先问或写 SPEC；真有取舍再用 options。
- agent 集群是否被说得过热。Karpathy 认为集群的说法超过了现状，重要代码仍要人看。Boris Cherny 把多 agent 的动态流程当作长任务的一种做法。本仓库不默认开一群互不相干的 agent。跨仓库由同一个交付负责人协调，需要时再在内部用子任务或 worktree。

写法上还借用了 obra/superpowers（MIT，<https://github.com/obra/superpowers>）的三件事，并改写进了 spec、check-spec 和 review-spec：先确定用哪条命令证明，跑完整条命令，读完整输出，再下结论；审查先对照规格，再看多余抽象、死代码和没写出来的假设；测试先红后绿。

推荐的外部 skill、为什么不要全局启用 superpowers，以及引入前要看的 hook 和遥测，写在 `extras.md`。本仓库没有会自动安装第三方内容的脚本。

## 可选的 hook

`templates/hooks/` 默认不安装。确认要放进某个项目时：

```bash
./scripts/install.sh --hooks-into /path/to/project
```

已有文件不覆盖。复制进去的示例不写入卸载清单，卸载不会删它们。项目里没有 `.agent-kit/verify-command` 时，Stop hook 放行，避免把会话卡死。验证命令非零才拦住。Cursor 的 `stop` 用 `followup_message`，`loop_count` 达到 5 或状态是 aborted、error 时不再跟进。

Claude Code 也可以用自带的 `/goal`，不必为了循环再装 hook。格式化 hook 在 `format.fragment.json`，要自己合并，默认的 `settings.example.json` 不含它。

## 和各工具的差别

| | Codex | Claude Code | Cursor |
| --- | --- | --- | --- |
| 全局规则 | `$CODEX_HOME/AGENTS.md`，默认 `~/.codex` | `~/.claude/CLAUDE.md` 里的 `@agent-kit/AGENTS.md` | 用户 Rules 不是一个文件。项目用根目录或子目录的 `AGENTS.md` |
| 技能 | `$HOME/.agents/skills`，`$名称` 或 `/skills` | `~/.claude/skills`，`/名称` | 也读 `~/.agents/skills`。`--cursor-skills` 才写入 `~/.cursor/skills`，可能和前两处重复列出 |
| 计划 | `/plan` | `/plan` | 用会话里的计划，不另造同名 skill |
| 对照验收 | `check-spec` | `check-spec`。自带 `/verify` 是构建并运行应用 | `check-spec` |
| 审 diff | 用户明确要求时才能用子 agent。另有 `/review` | `/code-review`，别名 `/review` | 用户明确要求时用新的子 agent |
| 多目录 | `--cd`、重复的 `--add-dir` | `--add-dir`、`/add-dir` | 打开多根工作区。本次没有把 Cursor 的多根参数写成命令 |

非空的 `AGENTS.override.md` 会让 Codex 忽略全局 `AGENTS.md`。安装脚本只警告，不改它。项目说明从仓库根走到当前目录，默认合并上限是 `project_doc_max_bytes`，文档写的默认值是 32 KiB。

当前 Codex 仍会扫描 `$CODEX_HOME/skills`。默认不往那里放链接。很旧的版本才加 `--legacy-codex-skills`。升级时，若旧的 `plan` 链接能证明是本工具管理的，脚本会去掉它，避免挡住计划模式。用户自己的 `plan` 目录或链接保留。

## 安装脚本还做什么

脚本支持 macOS 和 Linux 的 bash，尊重 `HOME`，路径里可以有空格。默认先检查全部目标，有冲突就一条都不改，包括本该移除的旧 `plan` 链接。不会使用 `ln -sfn` 或 `ln -sf`。

| 命令 | 作用 |
| --- | --- |
| `./scripts/install.sh` | 目标不存在时创建链接和导入块 |
| `./scripts/install.sh --dry-run` | 只打印计划 |
| `./scripts/install.sh --backup-and-link` | 移走已有的 `AGENTS.md`、同名 skill，或符号链接形式的 `CLAUDE.md`，再建立链接 |
| `./scripts/install.sh --import-into-existing` | 备份已有的普通文件 `CLAUDE.md`，再追加导入块 |
| `./scripts/install.sh --relink` | 链接指向另一份带本工具标记的内容时，改指当前仓库 |
| `./scripts/install.sh --legacy-codex-skills` | 额外链接到 `$CODEX_HOME/skills` |
| `./scripts/install.sh --cursor-skills` | 额外链接到 `$HOME/.cursor/skills` |
| `./scripts/install.sh --hooks-into DIR` | 把 hook 示例复制进已存在的项目目录 |
| `./scripts/install.sh --home DIR` | 安装到别的主目录。目录必须已经存在 |
| `./scripts/uninstall.sh` | 按清单撤销。没有清单就不删 |

`--home` 存在时忽略环境变量 `CODEX_HOME`。真实安装如果设置了 `CODEX_HOME`，全局 `AGENTS.md` 会放进那个目录。技能仍在 `$HOME/.agents/skills`。

早先把仓库根目录的 `AGENTS.md` 链到用户目录，并用 `ln -sfn` 覆盖同名 skill。那个根文件现在只写维护说明。已有旧文件时，先自己留副本，再用 `--backup-and-link`。`CLAUDE.md` 里还有要留的文字时加上 `--import-into-existing`。可以先 `--dry-run`。脚本不会再询问一次，这两个参数就是明确选择。

## 目录

```text
AGENTS.md                         维护本仓库，不安装
CLAUDE.md                         导入上面的维护说明
shared/AGENTS.md                  用户全局规则
skills/options/SKILL.md           第 2 项，三套方案
skills/spec/SKILL.md              先写 SPEC
skills/check-spec/SKILL.md        按验收取证
skills/review-spec/SKILL.md       对照 SPEC 审 diff
skills/recon/SKILL.md             多仓库只读摸底
skills/deliver/SKILL.md           一句业务需求的交付负责人
skills/cross/SKILL.md             第 5 项
skills/redteam/SKILL.md           第 6 项
skills/history/SKILL.md           第 7 项
skills/handover/SKILL.md          第 8 项
skills/retro/SKILL.md             第 9、10 项
templates/                        SPEC、审查、自检、短索引、三层交付、接口约定
templates/hooks/                  默认不启用的 hook 示例
extras.md                         推荐的外部 skill，不自动安装
scripts/install.sh
scripts/uninstall.sh
tests/test-install.sh
```

`templates/features.json` 不要靠删条目变成全绿。这个约束来自 Anthropic 的长任务实验：<https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents>

## 官方依据

2026-11-20 核对过的公开文档：

- Codex 的 `AGENTS.md`、`AGENTS.override.md`、32 KiB：<https://learn.chatgpt.com/docs/agent-configuration/agents-md>
- Codex 全局规则与技能目录：<https://learn.chatgpt.com/docs/customization/overview>
- Codex 技能、`$name` 和 `/skills`：<https://learn.chatgpt.com/docs/build-skills>
- Codex CLI 的 `--cd` 和 `--add-dir`：<https://developers.openai.com/codex/cli/reference>
- Codex `writable_roots`：<https://developers.openai.com/codex/config-reference>
- Codex hooks、rules、子 agent、斜杠命令和最佳实践：<https://developers.openai.com/codex/hooks>、<https://developers.openai.com/codex/rules>、<https://developers.openai.com/codex/subagents>、<https://developers.openai.com/codex/cli/slash-commands>、<https://developers.openai.com/codex/learn/best-practices>
- 仍扫描 `$CODEX_HOME/skills` 的加载器：<https://github.com/openai/codex/blob/main/codex-rs/core-skills/src/loader.rs>
- Claude Code 的 `CLAUDE.md` 和 `@` 导入：<https://code.claude.com/docs/en/claude-md>
- Claude Code 目录：<https://code.claude.com/docs/en/claude-directory>
- Claude Code skills：<https://code.claude.com/docs/en/skills>
- Claude Code `--add-dir`：<https://code.claude.com/docs/en/cli-reference>、<https://code.claude.com/docs/en/large-codebases>
- Claude Code hooks、权限、`/goal`、命令和最佳实践：<https://code.claude.com/docs/en/hooks>、<https://code.claude.com/docs/en/permissions>、<https://code.claude.com/docs/en/goal>、<https://code.claude.com/docs/en/commands>、<https://code.claude.com/docs/en/best-practices>
- Cursor skills、rules、hooks：<https://cursor.com/docs/skills>、<https://cursor.com/docs/rules>、<https://cursor.com/docs/hooks>
- ExecPlan 文章已归档，本仓库只保留里程碑、每步验收、决策日志和进度：<https://cookbook.openai.com/articles/codex_exec_plans>
- 十条提示的来源：<https://x.com/Khazix0918/status/2122268349707219333>

技能文件只用共通的 `name` 和 `description`。`description` 是一行，短于 500 字。

## 限制

- 安装脚本在 Linux 上用 `tests/test-install.sh` 测过，包括带空格的 `HOME`。没有在 macOS 上执行。
- 没有在本环境启动 Codex、Claude Code 或 Cursor，所以没有观察它们是否实际加载这些链接。
- `AGENTS.override.md` 会挡住全局 `AGENTS.md`。项目说明超过 Codex 的字节上限时，后面的内容会被截断。
- 清单丢了之后，卸载不会猜测哪些链接该删。
- Cursor 若同时读 `~/.agents/skills`、`~/.claude/skills` 和 `~/.cursor/skills`，同名 skill 可能列出多次。
- Stop hook 在命令没配置或脚本出错时放行。Codex 前缀规则只匹配命令开头，挡不住所有 force push 写法。
- spec-kit 除 Copilot 以外的 `--integration` 值没有逐个核实。`example-skills` 会装上一整组示例，没有看到只装 webapp-testing 的官方命令。superpowers 没有看到「只对当前仓库启用」的官方开关。
- 上面的 X 帖是通过公开页面读的，不是通过本机的 X 接口。
- 仓库里没有凭据、私人对话或某台机器专用的路径。
