# agent-kit

让 agent 安装时，把这句话交给它：按 <https://github.com/minchowang/agent-kit/blob/main/INSTALL.md> 安装 agent-kit。

- Claude Code：`/plugin marketplace add minchowang/agent-kit`，再按 INSTALL.md 运行 `scripts/install.sh`。
- Codex：`$skill-installer` 只装一个 skill。整套按 INSTALL.md 运行 `scripts/install.sh`。
- Cursor：在 Customize 里用 From GitHub Repository 添加本仓库。终端里没有官方安装命令，按 INSTALL.md 运行 `scripts/install.sh`。

先写清可观察的完成标准，再让 agent 对着它验证。范围外的问题只列出来。没跑过的检查写成未验证。跨仓库的业务需求由 `dev` 负责：可以一句话交给它做到首次验收，也可以按摸底、方案、方案评审、拆解、开发、代码评审、联调七步一步步把关。同一套用法给 Codex、Claude Code，以及会读 `AGENTS.md` 和 `SKILL.md` 的 Cursor。

常驻规则在 `shared/AGENTS.md`。仓库根目录的 `AGENTS.md` 只写怎么维护本仓库，安装脚本不会把它装进用户主目录。

## 安装和更新

agent 不要自己发明步骤。按仓库根目录的 `INSTALL.md` 判断工具、克隆到会保留的目录，再运行安装脚本。已有文件不覆盖。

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

更新 agent-kit 不会移动本机 pstack 副本，也不会改 `pstack.pin`。用户明确要求更新这份副本时，再运行 `./scripts/install.sh --update-pstack`。没有差异或校验失败时，原来的副本留着。

从旧版本升级时，旧命令对应如下。重新运行安装脚本会移除本工具管理的旧链接，用户自己的同名内容保留。

| 旧命令 | 现在用 |
| --- | --- |
| `deliver` | `dev` |
| `deliver-recon`、`recon` | `dev-explore` |
| 其余 `deliver-*` | 同名的 `dev-*` |
| `spec`、`review-spec`、`check-spec` | `dev-design`、`dev-review`、`dev-verify` |
| `options`、`cross`、`redteam` | `dev-options` |
| `history`、`handover` | `dev-audit` |
| `retro` | `dev-retro` |

确认 Codex、Claude Code 和 Cursor 能看到同一套内容：

```bash
ls -l "$HOME/.codex/AGENTS.md"
ls -l "$HOME/.claude/agent-kit/AGENTS.md"
ls -l "$HOME/.agents/skills"
ls -l "$HOME/.claude/skills"
```

前两个应指向本仓库的 `shared/AGENTS.md`。skills 应出现在 `$HOME/.agents/skills` 和 `$HOME/.claude/skills`。Codex 读 `$HOME/.agents/skills`。Claude Code 读 `$HOME/.claude/skills`，用 `/名称` 调用。Cursor 也会读 `$HOME/.agents/skills`，本地一般不必再加 `--cursor-skills`。

在工具里再确认一次：Claude Code 输入 `/dev` 应列出 `dev` 和十一个 `dev-*` 命令；Codex 运行 `/skills` 应能看到同样的名字。Cursor 在 Agent 的 skills 列表里看同名条目。本环境没有启动这三个产品，所以上面是按文档核对路径，不是一次实测加载。

卸载：

```bash
./scripts/uninstall.sh
```

只删除清单里记录的、而且仍然指向当时目标的链接，并去掉 Claude 导入块。用户自己的 skill、`AGENTS.override.md` 和 `config.toml` 不动。清单丢了就不会猜测该删什么。

下面的测试只用临时目录，不会安装到当前用户的真实主目录：

```bash
./tests/test-install.sh
```

### 本机 skill 放在哪

每个 skill 只留一份实体，放在 `~/.agents/skills`；各客户端的 skill 目录只放指向它的软链接。

```text
agent-kit 仓库 ──install.sh──┐
工具自带的安装命令 ──────────┼──>  ~/.agents/skills/<名字>  ──软链接──>  ~/.claude/skills
自己写的 skill ──────────────┘                                          其他客户端的 skills 目录
```

- agent-kit 的 skill 实体在仓库里，改仓库、跑 `install.sh`，不改链接目标。
- 自带安装和升级命令的工具 skill，用它自己的命令装到 `~/.agents/skills`，不手改，也不复制到别处，否则升级只更新其中一份。
- 不用第三方 skill 管理器再存一份副本。备份放 `~/.agents/backups`，不留在 skills 目录里，否则会被当成同名 skill 再扫一遍。
- 不想让某个 skill 自动触发时关调用，不删链接：Claude Code 用 `settings.json` 的 `skillOverrides`，Codex 用 skill 里 `agents/openai.yaml` 的 `allow_implicit_invocation: false`。`config.toml` 的 `[[skills.config]]` 设 `enabled = false` 会整个禁用 skill，连手动调用也不行。
- 个人规则也只留一份，放在 `~/.agents/AGENTS.md`。Claude Code 的 `~/.claude/CLAUDE.md` 只写导入：`@` 你的个人规则，再加安装脚本追加的 agent-kit 导入块。Codex 的全局 `AGENTS.md` 不支持导入，做成指向 `~/.agents/AGENTS.md` 的软链接，在里面写一行开工前先读 agent-kit 的 `shared/AGENTS.md`；安装时加 `--skip-codex-rules --import-into-existing`，脚本就不会去替换它。
- 删掉或改名 skill 之后查一次断链：

```bash
find ~/.agents/skills ~/.claude/skills ~/.codex/skills -maxdepth 1 -type l ! -exec test -e {} \; -print
```

## 日常小任务

范围清楚就直接做，不必先写方案，也不必出三套方案。

> 把登录失败时的提示改成「账号或密码不正确」。只改这一处文案。跑这个仓库 README 里的测试命令，把命令和结果写在结尾。

## 先选用法

研发交付只需要记住 `/dev`，日常工作记住 `/work`。输入 `/dev-` 时菜单会列出全部命令；也可以在 `/dev` 后面写动作，中文、英文或一句话都行，例如 `/dev 方案`、`/dev review 代码`、`/dev 帮我写个复盘`。

| 你的情况 | 怎么说 |
| --- | --- |
| 范围清楚的小改 | 直接说要改什么、怎么验证，不用点名命令 |
| 一句业务需求，交给 agent 做完再看 | `/dev <需求>`，或直接说「你看着做」 |
| 跨仓库的复杂需求，想每一步自己把关 | 按顺序用下面的交付命令 |
| 中断后接着做，或想知道到哪了 | `/dev 接着做 <需求>`、`/dev 进度` |
| 写周报、整理会议或群消息、调研、盯着某件事 | `/work 周报`、`/work 整理这个会`，见下面的「日常工作：work」 |

Codex 把 `/` 换成 `$`，例如 `$dev-design`。

## 研发交付：dev

当前会话就是这次交付的负责人：自己找仓库，按需开 worktree，改接口时先更新约定，再改提供方和调用方。用户不用按仓库开会话，也不用在会话之间传上下文。

`dev` 和 `work` 是两个会自动触发的总入口，其余命令都只能手动调用：Claude Code 里设了 `disable-model-invocation: true`，Codex 里由 `agents/openai.yaml` 关闭隐式调用，所以它们的描述不占上下文，不会和你的其他 skill 抢触发。

交付流程：

```text
摸底 → 方案 → 方案评审 → 拆解 → 开发 → 代码评审 → 联调
```

| 命令 | 动作 | 做什么 | 产物 | 停在 |
| --- | --- | --- | --- | --- |
| `/dev` | 交付、接着做、进度 | 一次做完，或从 `progress.md` 恢复 | 全部 | 首次人工验收前 |
| `/dev-explore` | 摸底 explore | 只读查清真实调用链、各仓库职责和实际部署版本，哪些要改、哪些只联调 | `SURVEY.md`，更新 `index.md` | 建议范围、验收样例、集中问题 |
| `/dev-design` | 方案 design | 先交大纲；按用例沿链路一步步讲，每步配伪代码和接口的请求、响应示例，不同情况分别给出；发飞书时图写成画板 | `DESIGN.md`、`diagrams/`、`contracts/` | 建议评审方案 |
| `/dev-review` | 评审 review | 多 agent 交叉预审方案或代码，至少一个视角交给另一个模型，逐条核实后分级；也审远端 MR、处理评审意见 | `reviews/`，代码评审包括仓库层和跨仓库收口 | 必须改的退回；方案评审后等你定案 |
| `/dev-plan` | 拆解 plan | 按业务切片拆，每个切片再按仓库拆任务，定合入顺序和验收命令 | `PLAN.md`、`progress.md` | 等你确认拆解 |
| `/dev-build` | 开发 build | 在 worktree 和任务分支上实现，接口约定先行，先红后绿 | 各仓库的提交 | 待评审 |
| `/dev-verify` | 联调 verify | 逐条取证，在测试环境跑真实链路，记录实际生效的版本和配置 | `delivery.md` 的业务层、证据和结论 | 通过、partial 或 blocked |

其他命令：

| 命令 | 动作 | 做什么 |
| --- | --- | --- |
| `/dev-options` | 对比 options | 三套有取舍的做法，按需借鉴其他领域，方案成形后找最强反方 |
| `/dev-audit` | 体检 audit | 用 Git 历史区分有意设计和包袱，评估接手成本 |
| `/dev-retro` | 复盘 retro | 事故复盘、项目复盘、近期慢 PR 与返工分析 |
| `/dev-rca` | 排障 rca | 沿链路找首个异常点和根因，写排障报告 |
| `/dev-runbook` | 手册 runbook | 把反复执行的操作写成运维手册 |

### 和 pstack 分工

pstack（Lauren Tan，MIT，<https://github.com/cursor/plugins/tree/main/pstack>）提供单仓做法。`/dev` 仍负责跨仓交付，现有命令名和「`/dev` 后面跟动作」不变。操作细则在 `skills/dev/references/pstack.md`。安装脚本按 `pstack.pin` 取得这一份副本，只把手动 skill 链到工具能发现的目录。不执行上游安装钩子，也不要再装官方插件。副本和仓库钉扎的更新方式在 `INSTALL.md`。

| 阶段 | 命令 | 上游 | 本仓库仍负责 |
| --- | --- | --- | --- |
| 开工前，还叫不出问题 | 用户自己跑 | `/reframe` | 只改写，不开工。没装就用 dev-explore 的逐个提问 |
| 开工前，想把提示写深 | 用户自己跑 | `/sharpen` | 只改写，不开工。没点名不跑 |
| 摸底 | `/dev-explore` | `/how`、`/why` | 仓库角色、实际版本、规模、`SURVEY.md` |
| 方案 | `/dev-design` | `/architect` | `DESIGN.md`、接口约定、等人定案 |
| 对比 | `/dev-options` | `/arena` | 三套取舍。选定前不改代码 |
| 评审 | `/dev-review` | `/interrogate`、`/blast-radius` | 业务流切片、单仓、跨仓收口 |
| 拆解 | `/dev-plan` | multi-phase-plan 的可验证切片 | `PLAN.md` 和合入顺序。不执行合入 |
| 开发 | `/dev-build` | `/architect`、`/tdd` | 接口约定先行，任务分支 |
| 联调 | `/dev-verify` | prove-it-works、`/create-verification-skill` | 测试环境按实际生效版本跑跨仓链路 |
| 接着做 | `/dev` | `progress.md` | `/recall` 只补对话，不代替进度文件 |
| 体检、排障、复盘、手册 | 同名命令 | `/why`、`/how`；复盘和手册无对应流程 | 报告和手册仍由这些命令写 |

已经能写成验收样例就直接 `/dev`。Claude Code 里上游命令带 `pstack:` 前缀，例如 `/pstack:reframe`。Codex 没有 pstack 的官方安装入口，没装或读不到时写「未加载 pstack：」加上 skill 名，用上表右列的步骤。升级钉扎和本地试跑写在 `extras.md` 和 `skills/dev/references/pstack.md`。

### 定时自动评审

扫描看已经合进默认分支的代码，只把意见写进 issue 或自动化输出。它不改主干，也不代替 `/dev-review` 里这次交付的交叉评审。PR 仍用各家官方的 PR 评审：Claude 的 `/code-review`、Codex 的云端 code review、Cursor Bugbot。

可复制的 workflow、提示词和配置在 `templates/auto-review/`。workflow 只有手动触发和 `repository_dispatch`，不内置 schedule。复制到业务仓库并填写目录和密钥后才运行。要按业务流看端到端是否合理，在配置里写业务 skill 和相关仓库。没写时报告会写「未加载业务 skill，未做端到端判断」。安装脚本不复制这些文件。启用步骤、三家工具的降级和来源都写在该目录的 README。

合并、生产发布、生产配置或数据，以及会改变业务结果又推不出的决定，以 `shared/AGENTS.md` 为准。上游的 principle-never-block-on-the-human、shipping、autopilot-full 不放宽这些停点。`/dev` 不调用 `/poteto-mode`，避免被路由进会自行合并的 playbook。

### 两种推进方式

| 方式 | 怎么用 | 中间停不停 |
| --- | --- | --- |
| 一次做完（默认） | `/dev <需求>` | 回执说明业务理解、边界、关键验收和待决。只有会改变业务结果、代码又推不出的问题，在方案初稿写完后一次问完并等答复；其余不停，到首次人工验收前、证据齐备时停 |
| 分阶段 | 按顺序调用交付命令 | 每一步跑完就停，结尾给出建议的下一步，由你决定 |

两种方式写的是同一套文件，可以随时切换：比如先 `/dev-explore`、`/dev-design`、`/dev-review` 把方案定下来，再说「按定案做，跑通给我看」，它会从拆解连续跑到联调。前置没满足时不会越级：没有摸底就出方案，`dev-design` 会先补够用的摸底；方案没定案就拆解，`dev-plan` 会停下列出未决项。

### 多 agent 交叉评审

`/dev-review` 是人工评审之前的 AI 预审，不替代人。方案评审在你拿方案找同事之前做，代码评审在 MR 人工评审和联调之前做。

1. 派审查者：单仓库小改 1 个；跨仓库 3 到 4 个，最多 4 个。每个都是没看过实现过程的新上下文，只看一个视角。方案看架构与取舍（含最强反方）、契约与兼容、数据与稳定性、读者能否看懂；代码看正确性与边界、契约与下游影响（拿方案的接口表核对 diff）、仓库约定与可维护性、安全。
2. 跨模型：至少一个视角交给另一个模型，例如 Claude 写的让 Codex 审。调用方式写在本机约定里，用不了时如实标明。
3. 核实：每条意见再交给一个没参与的子任务对照代码或文档核实，站不住的删掉。
4. 汇总：分成必须改、建议改、不采纳（写理由），写进交付目录的 `reviews/`。必须改的退回方案或开发，改完只复核这几条，默认只走一轮。

### 交付目录

一个需求一个目录，默认在多仓库总目录下：

```text
<总目录>/
├── index.md                    跨需求复用的短索引：仓库、对外契约、依赖
└── deliveries/<slug>/
    ├── SURVEY.md               摸底
    ├── DESIGN.md               技术方案
    ├── diagrams/               方案里的图
    ├── contracts/<接口>.md     接口约定
    ├── PLAN.md                 切片、任务、合入顺序
    ├── reviews/                方案评审和代码评审的结果
    ├── delivery.md             三层审查、证据、失败与修复、结论
    ├── .last/                  上一次交给你的文档副本，用来比对改动
    └── progress.md             阶段状态、进度、各仓库版本、下一步
```

阶段状态记在 `progress.md`，交付文档里不写状态和过程。换会话后说「接着做 <slug>」，`dev` 会读 `progress.md`，从记下的下一步接着做，并沿用已有的方案、分支和 worktree。

模板都在 `templates/`，各 skill 会自己复制，不需要手动拷。小任务不建交付目录。

### 本机约定

公司内部的平台、仓库位置和台账不进这个仓库。需要时在本机写 `~/.agents/agent-kit.local.md`，dev 和各阶段开工前会先读它，冲突时以它为准。它不能放宽生产、费用和破坏性操作的授权。例如：

```markdown
# agent-kit 本机约定

- 交付目录：~/work/ledger/<slug>/，短索引放 ~/work/ledger/index.md
- 仓库位置：~/code/<repo>，没有就克隆到这里；已有仓库只读，不自动 pull
- 分支命名：<前缀>/<slug>-T0N，建好 worktree 后用 <台账脚本> 登记
- 实际运行的版本和配置：从 <部署平台> 和 <配置中心> 读
- <某类专项链路> 交给 <专项 skill>，结论写回交付目录
```

没有这个文件时，用上面「交付目录」的默认值。

### 对外动作

| 动作 | 规则 |
| --- | --- |
| 读代码、文档、配置、日志、监控；克隆仓库 | 直接做 |
| 改代码、跑本地测试、提交到任务分支 | 开发阶段直接做 |
| 推任务分支、开 PR、在测试环境部署和调用 | 属于本次交付，限 `DESIGN.md` 写明的测试环境和范围 |
| 改共享的测试配置、写测试库数据 | 先问你 |
| 合并、生产发布、生产配置或数据 | 不做，只给步骤 |

### 文档写法

`SURVEY.md`、`DESIGN.md` 和 `delivery.md` 是给人看的交付文档，按 `templates/WRITING.md` 写：只写最终内容，最有用的信息放在文首，写完做读者测试（改写自 [anthropics/skills](https://github.com/anthropics/skills) 的 doc-coauthoring），交付前跑检查，非零退出就改到通过：

```bash
python3 scripts/doc-check.py deliveries/<slug>/DESIGN.md
```

它查五类问题：

- 写法：占位符、空表格行、编号标签、修改痕迹、元话语、中文里夹半角标点、空标题、标题编号、标题里的破折号、状态行、空章节、「不是 X 而是 Y」过多、「首先……其次……最后」骨架、一段里加粗多处、加粗冒号排比、超过 250 字的段落。
- 结构：按文件名识别 SURVEY、DESIGN 和 delivery，检查必选章节、章节顺序和模板外章节。
- 一致性：技术方案标题下有概述，正文不写本地提交、已验证这类开发进展；每个用例有伪代码或请求、响应示例，末尾有「不同情况」；每条验收有判定方式和验证层级；时序图上标了增或改的接口必须在「接口」表里；引用的图片存在。摸底的「规模」必须有数字或写待确认。
- 图样式：方案 `diagrams/` 里的 Mermaid 不在图里改主题，SVG 套用了统一样式、不写 `style` 属性；PlantUML 不写字体设置和块状 `skinparam`，画板 DSL 不手写途经点；都不用色板以外的颜色。
- 外部工具：装了 autocorrect 时查中英文排版，装了 mmdc 时查 `diagrams/` 下 Mermaid 的语法。没装时打印安装命令并跳过，不算失败：

```bash
brew install autocorrect
```

```bash
npm install -g @mermaid-js/mermaid-cli
```

传目录时只检查其中的 SURVEY、DESIGN 和 delivery，`--recent 120` 只查最近两小时改过的。

图的颜色、字体和线型放在 `templates/diagrams/`，不由模型决定，换一个模型画出来还是同一套样式。选什么格式、怎么画见 `templates/DIAGRAMS.md`。出图用：

```bash
python3 scripts/render-diagram.py deliveries/<slug>/diagrams
```

`.mmd` 按统一主题渲染出 SVG 和 PNG，手写的 SVG 先写入统一样式再导出 PNG。需要 mmdc 和 rsvg-convert，没装时打印安装命令并跳过。要让每次结束前都强制检查，把它写进 Stop hook 的验证命令，见 `templates/hooks/README.md`。结论是否先行、因果是否成立这类问题由读者测试检查。

改了文档的某一处，不管是你直接改的还是评审意见，agent 会按 `templates/WRITING.md` 的「改动之后全文同步」找出改动点，把受影响的章节一起改：改了接口，就同步用到它的用例步骤、请求和响应示例、时序图、接口表、兼容与上线和验收；改了范围，就同步概述、不做、验收、用例和各仓库改动。图和接口表对不上会被 doc-check 拦住。

### 不兼容变更、不变量和对数

文字规则管不住的地方，交给能跑的检查：

- `scripts/change-check.py` 在仓库里对比目标分支和当前工作区，列出依赖大版本升级（go.mod、Maven、Gradle、npm、pip）、proto 和 thrift 删字段或改类型、删接口方法、表删列、改列类型或改分区，以及超时、重试、并发这类参数的变化和只改了格式的文件。有不兼容变更、提交说明和 PR 描述里都没写「不兼容」或「breaking」时退出码为 1。dev-build 收尾和 dev-review 审代码时都会跑。

  它逐行匹配，结果是候选提示，漏报时以项目自己的 schema 检查为准。

```bash
python3 scripts/change-check.py --repo /path/to/repo --base origin/main --note pr.md
```

- 方案的「不变量」写任何时候都必须成立的业务和数据性质，例如金额不为负、主键唯一、关联后行数不膨胀。每条落成单测断言，或 `templates/data-checks.sql` 里按分区跑的校验，联调时每条 `bad_rows` 都要为 0。
- 重构、迁移这类行为不变的改动，服务和脚本用同一组输入逐字节比对新旧输出，数据任务按 `templates/data-diff.sql` 比行数、两个方向的主键差集和整行指纹。

### 三层审查和证据

结论写在 `delivery.md`，你第一次看的是业务是否成立，不是中途每个仓库的 diff：

1. 业务层按可验收的切片写原行为、新行为、范围外、仓库和 PR、风险、验收例子和证据。
2. 仓库层写每个 PR 的实现、安全、测试、可维护性，回链切片和依赖，并说明能否单独合并或发布，标明是独立审查还是自查。
3. 跨仓库收口写字段、状态、权限、错误语义、共享数据、版本兼容、迁移和发布顺序、回滚或前向修复，以及这次提交组合下的真实联调。

每条验收只有三种结果：通过、失败、未验证。通过必须附命令或操作和实际输出。单测和 mock 不能写成集成，更早的构建不能写成这次。审查发现要修的就修，修完重跑受影响的链路，再核对那条发现；默认只做一轮。关键链路没跑通只能是 partial 或 blocked。

## 日常工作：work

dev 管改代码和数据，work 管收集、整理和起草信息。两个入口会自动触发，其余命令都只能手动调用：

```text
agent-kit
├── shared/AGENTS.md       所有会话共用：执行纪律、证据、中文表达、授权
├── templates/WRITING.md   所有交付文档共用的写法，doc-check 检查
├── dev  ─ dev-explore … dev-runbook    改仓库、交付目录和数据
└── work ─ work-report … work-data    只读信息，产出汇报、回复和草稿
```

| 层级 | 职责 |
| --- | --- |
| 平台层 | 通过已配置的工具读取或操作外部系统，返回对象、版本和执行结果。 |
| 通用层（本仓库） | 按要交付的结果选入口。跨仓开发和联调用 `dev`，取数、整理信息和写汇报用 `work`。 |
| 业务层 | 由各业务自行维护模块、术语、诊断步骤和验收条件，供单项诊断或跨仓交付使用。 |

例如，只查一次构建状态可以直接用平台工具。要根据这次构建判断某项业务是否恢复，沿用业务 Skill 的验收条件。要写周报，`work` 引用已有结论和证据。具体工具、地址和默认值写在本机的 `~/.agents/agent-kit.local.md`。

| 命令 | 动作 | 做什么 |
| --- | --- | --- |
| `/work-report` | 汇报 report | 从提交、MR、交付目录、台账和协作文档汇总日报、周报，每条带来源 |
| `/work-digest` | 整理 digest | 会议纪要、群消息、邮件整理成已定的事、待办和待确认问题 |
| `/work-research` | 调研 research | 带来源的事实调研，结论交叉核对，分歧和不确定写清楚 |
| `/work-watch` | 巡检 watch | 定期检查 CI、告警、MR、任务进度，只报变化；也做每日简报 |
| `/work-oncall` | 答疑 oncall | 群里提问和工单：分类、查答案、写回复草稿，缺陷转 dev-rca，重复问题沉淀成 FAQ |
| `/work-data` | 取数 data | 先确认口径再只读取数，分析指标变化，结论附口径、SQL 和数据时间 |

两边的衔接：整理群消息时发现缺陷，转 dev-rca；写周报时 dev 的进度直接读交付目录的 `progress.md`。work 发消息、建协作文档、建任务或定时任务之前，都先给你看完整内容，你同意这一次才执行。汇报格式、数据来源和默认发布位置写在本机约定里。

## 示例：一个通用的跨仓库需求

下面的仓库名都是虚构的，只演示怎么用。

> 下单页要显示预计送达时间。配送服务已经能算，你自己找要改的仓库。

假设涉及这些仓库：`contracts`（接口定义）、`delivery-service`（配送服务）、`order-api`（订单接口）、`web`（下单页）、`analytics`（消费订单消息的统计任务）。

### 分阶段

1. 摸底：

   ```text
   /dev-explore 下单页要显示预计送达时间。配送服务已经能算，你自己找要改的仓库。
   ```

   它只读，写出 `deliveries/eta-on-checkout/SURVEY.md`：
   - 现状：`web` → `order-api` → `delivery-service`；订单创建后 `order-api` 往订单消息里写一份快照，`analytics` 消费。
   - 角色：`contracts`、`delivery-service`、`order-api`、`web` 要改；`analytics` 只参与联调，要确认它遇到新字段不报错。
   - 问题：「配送服务超时时，页面显示什么？」建议默认：不显示这一行，下单不受影响。
   - 验收样例：当正常下单时，下单页应该显示「预计 xx:xx 前送达」；当配送服务超时时，应该不显示，且下单成功；当开关 `show_eta` 关闭时，应该不显示；当新 `order-api` 配旧 `web` 时，页面应该和现在一样。

2. 回答问题后出方案，并先做一次 AI 预审：

   ```text
   超时就不显示。/dev-design
   /dev-review 方案
   ```

   `DESIGN.md` 的写法：
   - 方案概览一张图交代五个仓库，时序图上每条消息是一次接口调用：`POST /orders`【改】、`GetUser`【复用】、`QueryEta`【增】、`order_created`【改】。
   - 用例「下单时显示送达时间」跟着订单 o1 从 `web` 走到 `analytics`，每一步写仓库做什么、伪代码，以及 `POST /orders` 和 `QueryEta` 的请求、响应示例。
   - 用例末尾的「不同情况」分别给出正常、配送服务超时、旧前端收到新字段时的请求和响应。
   - 兼容与上线写依次部署 `delivery-service`、`order-api`、`web`，最后打开 `show_eta`；出问题时关掉开关。

3. 看过方案后：

   ```text
   定案。/dev-plan
   ```

   `PLAN.md` 拆成三个切片：S1 测试环境下单接口返回送达时间（T01 `contracts`、T02 `delivery-service`、T03 `order-api`）；S2 下单页展示和开关（T04 `web`）；S3 超时和旧数据兼容。

4. 一个切片一个切片地做：

   ```text
   /dev-build S1
   /dev-review 代码
   /dev-verify S1
   ```

   `dev-review` 会发现订单消息多了字段，按 `index.md` 找到下游 `analytics`，在它的代码里查实际的解析方式，写进下游影响报告。`dev-verify` 在测试环境下单，记下各服务实际部署的版本和 `show_eta` 的取值，按「正常下单」那条验收对照返回，并确认 `analytics` 正常消费新消息。

5. 换会话接着做：

   ```text
   /dev 接着做 eta-on-checkout
   ```

### 一次做完

同一个需求，也可以只说一句：

```text
/dev 下单页要显示预计送达时间。配送服务已经能算，你自己找要改的仓库，跑通给我看。
```

它会先给一段回执，把「超时显示什么」这类会改变业务结果的问题一次问完，其余自己定，理由记在 `PLAN.md` 的决策日志里，然后按上面的顺序推进，同样写出这些文件，在首次人工验收前停下。之后再要改退款规则，那是另一次范围。

## 单仓库的复杂任务

不跨仓库时也能用同一套阶段，只是文件更少：

1. 验收还看不清或改动需要评审时，用 `/dev-design` 写方案：用例的步骤写成「模块：做什么」，可以不画概览图，「各仓库改动」写成「改动」。已经能观察的完成标准不必再写一份。
2. 能写成测试的验收，`/dev-build` 先写会失败的测试，看到它按预期失败，再写刚好让它通过的实现。
3. 只有做法之间真有取舍时才用 `/dev-options`。`/plan` 是工具自带的计划模式。
4. 改动大时按业务切片拆。大约 1500 行只是提醒，不是硬阈值。
5. 用 Codex 的 `/goal`，或本仓库可选的 Stop hook，按验收命令循环。Claude Code 的 `/goal` 是另一个模型看对话，它不代替实际跑命令。
6. `/dev-review 代码` 做评审，`/dev-verify` 取证。做不到独立审查就标明，不要换成用户手工搬上下文。
7. 用 `/dev-retro` 看返工。同一类问题第二次出现，优先写成 lint、测试或 CI。

## 多目录

Claude Code 加多目录，2026-11-20 核对过 [CLI reference](https://code.claude.com/docs/en/cli-reference) 和 [large codebases](https://code.claude.com/docs/en/large-codebases)：

```bash
claude --add-dir ../apps ../lib
```

会话里用 `/add-dir`。要一直带上，把路径写进 `permissions.additionalDirectories`。`--add-dir` 让 Claude 能读和改这些目录里的文件，路径必须是已存在的目录，大多数 `.claude/` 配置不会从这些目录发现。

用 `--add-dir` 或 `/add-dir` 时，对方的 skills 会加载；要连 CLAUDE.md 和 rules 一起加载，启动前设置 `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1`。写在 `additionalDirectories` 里的目录只给文件访问，不加载 CLAUDE.md、rules 和 skills。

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

第 9 条和第 10 条都由 `dev-retro` 的近期返工完成，天数换成自己的 N。

| 项 | 原则 | 放在哪里 | 不适用 |
| --- | --- | --- | --- |
| 1 | 第一性原理，修根因 | 常驻规则，按需写 | 原因已经有证据的小改 |
| 2 | 三套有取舍的方案 | `dev-options` | 已经指定唯一做法。`/plan` 是工具自带的计划模式 |
| 3 | 质疑问题定义 | 常驻规则，按需写 | 完成标准已经写明 |
| 4 | 二阶、三阶影响 | 常驻规则，按需写 | 局部、可逆的小改 |
| 5 | 跨领域类比 | `dev-options` | 只是查一个 API |
| 6 | 最强反方 | `dev-options` | 还没有方案 |
| 7 | Git 历史里的有意设计和遗留 | `dev-audit` | 没有提交或 PR 证据 |
| 8 | 接手成本 | `dev-audit` | 只出报告 |
| 9 | 最慢的 PR 和数据缺口 | `dev-retro` | 没有时间戳就不编时长 |
| 10 | 返工共因 | `dev-retro` | 样本不够不能上升成规律 |

其余命令见上面「研发交付」。验收取证用 `dev-verify`，不要占用 Claude Code 自带的 `/verify`。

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

- 先计划，还是先粗做一版。Claude Code 和 Codex 都有计划模式；Boris Cherny 提醒不要过度搭脚手架。Mitchell Hashimoto 的做法是先宽松实现，diff 太大再拆。本仓库的默认是：小任务直接做；会影响结果的歧义先问，或写进 DESIGN 的目标与验收；真有取舍再用 dev-options。
- agent 集群是否被说得过热。Karpathy 认为集群的说法超过了现状，重要代码仍要人看。Boris Cherny 把多 agent 的动态流程当作长任务的一种做法。本仓库不默认开一群互不相干的 agent。跨仓库由同一个交付负责人协调，需要时再在内部用子任务或 worktree。

写法上还借用了 obra/superpowers（MIT，<https://github.com/obra/superpowers>）的三件事，并改写进了 dev-build、dev-verify 和 dev-review：先确定用哪条命令证明，跑完整条命令，读完整输出，再下结论；审查先对照规格，再看多余抽象、死代码和没写出来的假设；测试先红后绿。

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
| 对照验收 | `dev-verify` | `dev-verify`。自带 `/verify` 是构建并运行应用 | `dev-verify` |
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
| `./scripts/install.sh --skip-codex-rules` | 不管理 Codex 的全局 `AGENTS.md`，它是你自己维护的文件或链接时用 |
| `./scripts/install.sh --codex-home DIR` | 指定 Codex 家目录，默认 `$CODEX_HOME` 或 `$HOME/.codex` |
| `./scripts/uninstall.sh` | 按清单撤销。没有清单就不删 |

`--home` 存在时忽略环境变量 `CODEX_HOME`。真实安装如果设置了 `CODEX_HOME`，全局 `AGENTS.md` 会放进那个目录。技能仍在 `$HOME/.agents/skills`。

已有的 `AGENTS.md` 或同名 skill 不是本工具建的链接时，先自己留副本，再用 `--backup-and-link`；`CLAUDE.md` 里还有要留的文字时加 `--import-into-existing`。可以先 `--dry-run`。这两个参数就是明确选择，脚本不再询问。

## 目录

```text
AGENTS.md                         维护本仓库，不安装
INSTALL.md                        给 agent 的安装说明
llms.txt                          指向 INSTALL.md 的入口
CLAUDE.md                         导入上面的维护说明
shared/AGENTS.md                  用户全局规则
skills/dev/SKILL.md               总入口：一次做完、路由动作、恢复进度
skills/dev/references/pstack.md   和 pstack 的分工、覆盖和降级
skills/dev-explore/SKILL.md       摸底
skills/dev-design/SKILL.md        技术方案
skills/dev-review/SKILL.md        多 agent 交叉评审方案或代码
skills/dev-plan/SKILL.md          拆解
skills/dev-build/SKILL.md         开发
skills/dev-verify/SKILL.md        联调验收
skills/dev-options/SKILL.md       对比做法、跨领域借鉴、最强反方
skills/dev-audit/SKILL.md         历史包袱与接手成本
skills/dev-retro/SKILL.md         复盘
skills/dev-rca/SKILL.md           排障报告
skills/dev-runbook/SKILL.md       运维手册
skills/work/SKILL.md              日常工作入口
skills/work-report/SKILL.md       汇报
skills/work-digest/SKILL.md       会议和讨论整理
skills/work-research/SKILL.md     调研
skills/work-watch/SKILL.md        巡检和每日简报
skills/work-oncall/SKILL.md       答疑和工单
skills/work-data/SKILL.md         取数和指标分析
templates/                        摸底、方案、计划、交付、复盘、排障、手册、汇报、整理、调研、写作与画图规范、短索引、接口约定、审查、自检、数据校验和对数 SQL
templates/diagrams/               统一的图样式：Mermaid 主题、SVG 样式表和骨架
templates/auto-review/            定时评审模板。复制到业务仓库后才运行
templates/hooks/                  默认不启用的 hook 示例
extras.md                         推荐的外部 skill，不自动安装
.claude-plugin/marketplace.json  Claude Code 用来登记这个仓库
.cursor-plugin/marketplace.json   Cursor 从 GitHub 导入时要有的清单
.agents/plugins/marketplace.json  Codex 用来登记这个仓库
plugin.json                       插件根清单。整套安装仍走 scripts/install.sh
scripts/install.sh
scripts/uninstall.sh
scripts/doc-check.py              交付文档检查
scripts/change-check.py           不兼容变更和参数变化检查
scripts/render-diagram.py         按统一样式出图
tests/test-install.sh
```

`templates/features.json` 不要靠删条目变成全绿。这个约束来自 Anthropic 的长任务实验：<https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents>

## 指令体系

命令名没改，也没有新增别名。`/dev` 和 `/work` 仍会自动触发，其余命令仍要手动点名。对照依据是 [AGENTS.md](https://agents.md/)、[Agent Skills 规范](https://agentskills.io/specification) 的渐进披露，以及 pstack 把细 skill 标成 `disable-model-invocation: true`。上游正文放在按需阅读的 `skills/dev/references/pstack.md`，共享规则只留停点。

可选的 hook 示例会拒绝 `gh pr merge` 和 `origin pr merge`。默认安装不复制这些示例。这次没改的部分，包括不把 `/dev` 改成手动触发、不把拒绝合并放进默认安装，写在同一份引用的「指令体系」一节，留待另一次决定。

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
- AGENTS.md 开放格式：<https://agents.md/>
- Agent Skills 规范：<https://agentskills.io/specification>
- pstack 0.15.48，2026-11-25 核对的 `main` 提交 `41e400932eca14f289e7db717a70455256b6d388`：<https://github.com/cursor/plugins/tree/main/pstack>
- ExecPlan 文章已归档，本仓库只保留里程碑、每步验收、决策日志和进度：<https://cookbook.openai.com/articles/codex_exec_plans>
- 十条提示的来源：<https://x.com/Khazix0918/status/2122268349707219333>

技能文件的 frontmatter 只用共通的 `name` 和 `description`；手动命令另加 Claude Code 的 `disable-model-invocation: true`，Codex 侧用 `agents/openai.yaml` 关闭隐式调用。`description` 是一行，短于 500 字。

## 限制

- 安装脚本在 Linux 和 macOS 上用 `tests/test-install.sh` 测过，包括带空格的 `HOME`。测试把环境变量 `HOME` 指到一个空的诱饵目录，检查脚本只写 `--home` 指定的位置。
- 没有在本环境启动 Codex、Claude Code 或 Cursor，所以没有观察它们是否实际加载这些链接。
- `AGENTS.override.md` 会挡住全局 `AGENTS.md`。项目说明超过 Codex 的字节上限时，后面的内容会被截断。
- 清单丢了之后，卸载不会猜测哪些链接该删。
- Cursor 若同时读 `~/.agents/skills`、`~/.claude/skills` 和 `~/.cursor/skills`，同名 skill 可能列出多次。
- Stop hook 在命令没配置或脚本出错时放行。Codex 前缀规则只匹配命令开头，挡不住所有 force push 写法。
- spec-kit 除 Copilot 以外的 `--integration` 值没有逐个核实。`example-skills` 会装上一整组示例，没有看到只装 webapp-testing 的官方命令。superpowers 没有看到「只对当前仓库启用」的官方开关。
- 上面的 X 帖是通过公开页面读的，不是通过本机的 X 接口。
- dev 的七步流程只做了文本检查和安装测试，没有在真实的多仓库项目里完整跑过一次。
- 没有在本环境安装或启动 pstack，所以没有观察 Cursor 或 Claude Code 是否加载了上游 skill。Codex 没有官方安装入口，这一点来自对上游仓库的检索，不是一次产品内实测。钉扎和映射只跑过 `scripts/pstack-check.py`。
- 没有在本环境跑过自动评审的 workflow，也没有用真实令牌检出别的仓库。业务 skill 的加载只在临时目录里测过脚本。
- 仓库里没有凭据、私人对话或某台机器专用的路径。公司内部的约定放在本机的 `~/.agents/agent-kit.local.md`，不进仓库。
