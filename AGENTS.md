# 维护本仓库

本文件只约束在本仓库里维护 agent-kit 的会话。不要把它链接或复制到 `~/.codex/AGENTS.md`。用户每次编码都要遵守的规则在 `shared/AGENTS.md`，由 `scripts/install.sh` 安装。

## 分层

- 根目录 `AGENTS.md` 和 `CLAUDE.md`：维护这个仓库时给 Codex 和 Claude Code 看。
- `shared/AGENTS.md`：用户全局规则。开头是执行纪律，后面的根因、问题定义和多阶影响按需使用。
- `skills/`：两个会自动触发的总入口，其余命令只能手动调用。
  - dev 管改代码和数据的研发交付：dev-explore、dev-design、dev-plan、dev-build、dev-review、dev-verify、dev-options、dev-audit、dev-retro、dev-rca、dev-runbook。
  - work 管收集、整理和起草信息的日常工作：work-report、work-digest、work-research、work-watch、work-oncall、work-data。
  - 新命令按对象选前缀：面向代码和研发过程的用 `dev-`，包括只读的分析和报告；面向信息收集、沟通和汇报的用 `work-`。两边都要在 frontmatter 加 `disable-model-invocation: true`，并放一个 `agents/openai.yaml` 关闭 Codex 的隐式调用，再加进 `scripts/lib.sh` 的 `SKILL_NAMES`。
  - 不再新增会自动触发的入口。两边共用的规则写进 `shared/AGENTS.md`，共用的写法写进 `templates/WRITING.md`，不在各命令里复制。
  - 业务与平台的交接约定在 `shared/business-context.md`。平台特有的格式、检查和公开 CLI 用法放在 `platforms/<平台>/`，只有发布到该平台时才读。
  - 内部平台的命令、地址和默认值写进用户本机的 `~/.agents/agent-kit.local.md`，不进本仓库。
  - 外部 skill 的做法改写进对应步骤，就地注明出处，不在运行时链接、下载或调用对方。上游 pstack 的来源、提交、每个文件的 blob 和改写位置登记在 `UPSTREAM.md`，许可全文在 `third_party/`。对照上游只用 `scripts/upstream-diff.py`，它只打印报告。
- `templates/`：项目可以复制的技术方案、复盘、排障、手册、汇报和说明骨架。安装脚本默认不复制。
- `templates/hooks/`：hook 示例。默认不安装，只有 `--hooks-into` 或用户自己复制时才进入项目。

不要新增名为 `plan` 或 `verify` 的 skill。Claude Code 里同名 skill 会顶替内置命令：`/plan` 是计划模式，`/verify` 是构建并运行应用。三套方案用 dev-options，拆解用 dev-plan，对照验收标准取证用 dev-verify。

## 加一条新规则时

骨架是多仓库联合开发的全流程：共享规则管干活纪律，dev 各命令管摸底、方案、评审、拆解、开发、联调，模板和 doc-check 管文档。新规则按它管的事放进骨架里的那一处，不另起一份并列的规则文件。

| 规则管什么 | 放哪里 |
| --- | --- |
| 每次干活都要遵守，例如停点、证据、中文写法 | `shared/AGENTS.md`，它每次都加载，只放短句 |
| 某一步怎么做，例如方案怎么写、评审看什么 | 对应的 `skills/dev-*/SKILL.md` 或它的 `references/` |
| 文档的结构和格式 | `templates/`，能机械检查的加进 `scripts/doc-check.py` |
| 公司内部的平台、仓库位置和命令 | 用户本机的 `~/.agents/agent-kit.local.md`，不进本仓库 |
| 外部的好做法 | 改写进上面对应的那一处，就地写出处，需要对照上游的登记进 `UPSTREAM.md` |

先问这条规则能不能不靠文字：能用结构消除就改结构，能让错误写不出来就用类型或 lint，能用测试检验就写测试，都不行才写成文字。写成文字的，配一个违反它的例子。这个顺序改写自 cursor/plugins 的 pstack principle-encode-lessons-in-structure（MIT），出处见 `UPSTREAM.md`。加完跑 `./tests/test-install.sh`。

## 改安装脚本时

- 默认只检查冲突，不覆盖已有的 `AGENTS.md`、`CLAUDE.md` 或同名 skill。
- 不要用 `ln -sfn` 或 `ln -sf` 吞掉已有文件。
- 改已有文件必须先有显式参数，并留下备份。
- 旧的 `plan` 链接只在能证明是本工具管理的符号链接时移除。用户自己的同名目录、文件或链接保持不动。
- 卸载只删除本工具记录过的链接和标记块。`--hooks-into` 复制进项目的示例不写入卸载清单。
- 测试使用临时 `HOME`，包括带空格的路径。不要把脚本装进真实的用户主目录。
- 用户文档保持简体中文。README 按首次使用写当前入口和用法，改名时同步修正菜单、示例和目录树。
- 改名或合并 skill 时，把旧名字加进 `scripts/lib.sh` 的 `RETIRED_SKILL_NAMES`，让升级时移除本工具管理的旧链接。

小改动直接做，并跑 `./tests/test-install.sh`。这个测试不得写入运行者的真实主目录。

## 改模板和检查时

- 改 `DESIGN.md` 的章节名或顺序，同步 `scripts/doc-check.py` 的 `STRUCTURE`、`skills/dev-design/references/sections.md`、`templates/README.md` 和 `tests/fixtures/doc-check/`。
- 改 `templates/diagrams/` 的颜色，同步 `templates/DIAGRAMS.md` 里的 `classDef`。
- doc-check 的内置术语和禁用词在 `scripts/vocab/` 的 `accept.txt`、`reject.txt`，每行一个正则。加术语改词表，不改脚本里的规则。
- `./tests/test-install.sh` 同时覆盖安装、skill 引用和 doc-check。
