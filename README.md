# agent-kit

Codex 和 Claude Code 共用的个人规则与 skills。常驻规则只有三条：先找根因、先核对问题定义、改动大时写出二阶和三阶影响。其余七条放在六个按需调用的 skill 里。小任务直接做，不必把十条都走一遍。

规则正文在 `shared/AGENTS.md`。仓库根目录的 `AGENTS.md` 只写如何维护本仓库，安装脚本不会把它装进用户主目录。

## 快速开始

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit
./scripts/install.sh
```

安装后可以这样确认：

```bash
ls -l "$HOME/.codex/AGENTS.md"
ls -l "$HOME/.claude/agent-kit/AGENTS.md"
ls -l "$HOME/.agents/skills"
ls -l "$HOME/.claude/skills"
```

`~/.codex/AGENTS.md` 和 `~/.claude/agent-kit/AGENTS.md` 应指向本仓库的 `shared/AGENTS.md`。六个 skill 目录应分别出现在 Codex 与 Claude Code 的用户技能目录里。

更新规则正文：

```bash
git pull
```

链接指向仓库文件，拉取后两边都会看到新内容。想再检查链接是否还在，可以重复执行 `./scripts/install.sh`。目标已经正确时，它不会改文件。

卸载：

```bash
./scripts/uninstall.sh
```

下面的测试只用临时目录，不会安装到当前用户的真实主目录：

```bash
./tests/test-install.sh
```

## 日常可以怎么说

前三条不用点名 skill。后七条可以直接说下面的话，也可以在 Codex 里用 `$名称`，在 Claude Code 里用 `/名称`。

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

第 9 条和第 10 条都由 retro 完成。你把天数换成自己的 N 即可。原帖里的 `XX` 只是占位，不是一个真实天数。

## 十项怎么映射

| 项 | 原则 | 放在哪里 | 适用 | 不适用 |
| --- | --- | --- | --- | --- |
| 1 | 第一性原理，修根因 | 常驻 `shared/AGENTS.md` | 失败、缺陷、说不清为什么的行为 | 原因已经有证据的小改。仍用一两句写原因和验证，不必写成调查报告 |
| 2 | 先澄清偏好和约束，再给三套有取舍的方案 | `plan` | 设计、重构，不同做法会放弃不同的东西 | 用户已经指定唯一做法，或这处修改没有取舍 |
| 3 | 质疑问题定义，分开需求、症状、原因、手段和目标 | 常驻 `shared/AGENTS.md` | 请求把现象、手段和目标混在一起 | 需求、约束和完成标准已经写明，并且定义站得住 |
| 4 | 推演二阶、三阶影响 | 常驻 `shared/AGENTS.md` | 跨模块、改变用户可见行为、提高复杂度或以后的维护成本 | 局部、可逆、没有跨模块影响的小改。一两句说明影响即可 |
| 5 | 跨领域类比，并验证类比边界 | `cross` | 当前结构可能不合适，想借用别处的做法 | 语法、API 名称，或已经有明确的局部改法 |
| 6 | 先找最强反方、反例和边界，再重评方案 | `redteam` | 方案已经成形，准备动手之前 | 还没有方案，或只是在查一个事实 |
| 7 | 用真实 Git 历史和关键 PR 区分有意设计与历史包袱 | `history` | 接手或清理，要判断一段设计现在还有没有理由 | 没有提交、PR 或文件证据时。不能靠代码风格猜测，也不能直接删 |
| 8 | 评估新人接手的认知成本，重点看命名、抽象和职责 | `handover` | 想知道别人接手时会卡在哪里 | 已经明确根因的行为修复。这个 skill 只出报告 |
| 9 | 分析最近 N 天真实最慢的 PR，写明时间口径和数据缺口 | `retro` | 要看评审、反复修改、CI 或范围哪里慢 | 没有时间戳或没有 PR 记录时。不能编时长 |
| 10 | 从 bug、返工、回滚和重复修改提炼共因，并建议规则、自动化或 skill | `retro` | 同一类成本反复出现 | 样本不够时不能上升成规律。未要求时不改全局规则 |

Codex 里对应的调用是 `$plan`、`$cross`、`$redteam`、`$history`、`$handover`、`$retro`，也可以先运行 `/skills` 再选。Claude Code 里是 `/plan`、`/cross`、`/redteam`、`/history`、`/handover`、`/retro`。描述对上任务时，两边都可能自动选用；skill 里写了何时不要用，小任务不应被自动升成完整流程。

## 安装、更新、卸载

脚本支持 macOS 和 Linux 的 bash，尊重 `HOME`，路径里可以有空格。默认先检查全部目标，有冲突就一条都不改。不会使用 `ln -sfn` 或 `ln -sf`。

| 命令 | 作用 |
| --- | --- |
| `./scripts/install.sh` | 目标不存在时创建链接和导入块。已有文件则退出并说明，不覆盖 |
| `./scripts/install.sh --dry-run` | 只打印计划 |
| `./scripts/install.sh --backup-and-link` | 明确选择：把已有的 `AGENTS.md`、同名 skill，或符号链接形式的 `CLAUDE.md` 移走备份，再建立链接 |
| `./scripts/install.sh --import-into-existing` | 明确选择：先复制已有的普通文件 `CLAUDE.md`，再追加导入块 |
| `./scripts/install.sh --relink` | 已有链接指向另一份带本工具标记的规则或 skill 时，改指当前仓库 |
| `./scripts/install.sh --legacy-codex-skills` | 额外链接到 `$CODEX_HOME/skills`。当前 Codex 可能因此把同一个 skill 列两次 |
| `./scripts/install.sh --home DIR` | 安装到别的主目录。测试用，目录必须已经存在 |
| `./scripts/uninstall.sh` | 按清单撤销。没有清单就不删任何文件 |
| `./scripts/uninstall.sh --home DIR` | 卸载当时用同一个 `--home` 安装的那一份 |

`--home` 存在时，脚本忽略环境里的 `CODEX_HOME`，改为使用这个主目录下的 `.codex`。真实安装时如果设置了 `CODEX_HOME`，全局 `AGENTS.md` 会放进那个目录。技能仍放在 `$HOME/.agents/skills`，这是当前 Codex 文档写的用户目录，不跟 `CODEX_HOME` 走。

更新分两种：

- 改规则或 skill 的文字：在仓库里 `git pull`。不需要重新链接。
- 仓库换了路径：确认旧链接指向带 `agent-kit:shared-rules` 或 `agent-kit:skill` 标记的内容后，执行 `./scripts/install.sh --relink`。

卸载会做这些事：

- 删除清单里记录的、而且仍然指向当时目标的符号链接。
- 删除本工具新建的、标记块以外没有内容的 `CLAUDE.md`。
- 如果 `CLAUDE.md` 里还有你的文字，只删除 `<!-- agent-kit:begin -->` 到 `<!-- agent-kit:end -->` 之间的块。
- 安装时被移走的原文件或原目录，等原路径空出来后移回去。
- 追加导入前复制的 `*.agent-kit-bak.*` 会留下。确认内容无误后可以自己删。
- 删除本工具创建且已经空了的目录。
- 不删除 `AGENTS.override.md`、其他 skill、`config.toml`、标记块以外的文字，也不删除清单里没有的路径。

## 已有配置怎么迁移

早先的初稿建议把仓库根目录的 `AGENTS.md` 链接到 `~/.codex/AGENTS.md`，用 `echo >> ~/.claude/CLAUDE.md` 追加一行导入，并用 `ln -sfn` 把 skill 链进 `~/.codex/skills` 和 `~/.claude/skills`。那个做法有三个问题：根目录文件现在只写仓库维护说明；`ln -sfn` 会换掉同名 skill；`echo >>` 每次执行都会再追加一行。

按现在的布局迁移：

1. 先自己留一份 `~/.codex/AGENTS.md`、`~/.claude/CLAUDE.md` 和同名 skill 的副本。
2. 已有普通文件或指向旧稿的链接时，执行 `./scripts/install.sh --backup-and-link`。初稿没有本工具的标记，所以 `--relink` 不会改它。
3. `CLAUDE.md` 里还有你要保留的文字时，再加上 `--import-into-existing`。脚本会先复制一份 `CLAUDE.md.agent-kit-bak.*`，再追加导入块。
4. 初稿追加的 `@~/agent-kit/AGENTS.md` 不是本工具的标记块，脚本不会自动删。仓库更新后，那一行可能导入已经改成维护说明的根文件。确认后自己删掉那一行。
5. 同名 skill 如果已经被 `ln -sfn` 换掉，原来的目录不在磁盘上的话，本工具无法找回。

可以先看会改什么：

```bash
./scripts/install.sh --dry-run --backup-and-link --import-into-existing
```

脚本不会再询问一次。这两个参数就是明确选择。

## 全局规则和项目规则

Codex 每次启动先看 Codex 家目录，默认是 `~/.codex`，也可以用 `CODEX_HOME` 换地方。这里如果有非空的 `AGENTS.override.md`，就只用它，不读旁边的 `AGENTS.md`。安装脚本发现这个文件时会警告，但不会改它。然后再从项目根走到当前目录，每一层最多取一个说明文件，靠近当前目录的内容排在后面。默认合并上限是 `project_doc_max_bytes`，文档写的默认值是 32 KiB。

因此本仓库根目录的 `AGENTS.md` 只在你打开本仓库时作为项目说明出现，会和全局规则叠在一起。它不应该被链接到 `~/.codex/AGENTS.md`。用户全局规则是 `shared/AGENTS.md`。

Claude Code 的用户说明是 `~/.claude/CLAUDE.md`，项目说明是 `./CLAUDE.md` 或 `./.claude/CLAUDE.md`。文件会一起进入上下文，离当前目录更近的排在后面。官方导入语法是 `@路径`。相对路径相对于写着这行导入的文件，不相对于你启动命令的目录。代码片段和围栏代码块里的 `@` 不会被导入。

本工具在 `~/.claude/CLAUDE.md` 里写的是：

```text
@agent-kit/AGENTS.md
```

对应文件是 `~/.claude/agent-kit/AGENTS.md`，它是指向 `shared/AGENTS.md` 的符号链接。导入行本身没有空格，所以 `HOME` 里有空格也不影响这一行。

Claude 的记忆文档写明 Claude Code 读取 `CLAUDE.md` 而不是 `AGENTS.md`，并建议在 `CLAUDE.md` 里用 `@AGENTS.md` 导入。同一套文档的目录说明又写，项目里的 `AGENTS.md` 可以代替 `CLAUDE.md` 被加载。两处说法不完全一致。用户全局规则不依赖第二句，而是写进文档明确要求的 `~/.claude/CLAUDE.md`。本仓库同时放了根目录 `CLAUDE.md`，内容只有 `@AGENTS.md` 和一句维护提示，用来让 Claude Code 读到仓库维护说明。

技能目录：

| 产品 | 用户技能目录 | 显式调用 |
| --- | --- | --- |
| Codex | `$HOME/.agents/skills/<name>/SKILL.md` | `$name`，或 `/skills` |
| Claude Code | `$HOME/.claude/skills/<name>/SKILL.md` | `/name` |

当前 Codex 加载器还为了兼容而扫描 `$CODEX_HOME/skills`。默认不往那里放链接，避免同一个 skill 出现两次。很旧的版本如果只认识这个目录，再使用 `--legacy-codex-skills`。两边的文档都说明会跟随指向技能目录的符号链接。本工具只链接每一个 skill 目录，不把整个 `skills` 目录换成一个符号链接，这样你原来放在旁边的其他 skill 还在。

项目自己的 `.agents/skills` 或 `.claude/skills` 和用户目录是分开的。同名时两边都可能出现。本工具不会把 skill 写进当前项目。

## 目录

```text
AGENTS.md                 维护本仓库的说明，不安装到用户主目录
CLAUDE.md                 导入上面的维护说明
shared/AGENTS.md          安装到用户全局的常驻规则
skills/plan/SKILL.md      第 2 项
skills/cross/SKILL.md     第 5 项
skills/redteam/SKILL.md   第 6 项
skills/history/SKILL.md   第 7 项
skills/handover/SKILL.md  第 8 项
skills/retro/SKILL.md     第 9、10 项
scripts/install.sh
scripts/uninstall.sh
scripts/lib.sh
tests/test-install.sh
```

## 官方依据

下面是 2026-11-20 核对过的公开文档，不是初稿里的路径。

- Codex 全局和项目 `AGENTS.md` 的发现顺序、`AGENTS.override.md`、默认 32 KiB 上限：<https://learn.chatgpt.com/docs/agent-configuration/agents-md>
- Codex 全局规则与用户技能目录的分工：<https://learn.chatgpt.com/docs/customization/overview>
- Codex 技能位置、符号链接、`$name` 和 `/skills`：<https://learn.chatgpt.com/docs/build-skills>
- 同一天看到的 Codex 加载器源码仍把 `$CODEX_HOME/skills` 标为兼容路径，并另外读取 `$HOME/.agents/skills`：<https://github.com/openai/codex/blob/main/codex-rs/core-skills/src/loader.rs>
- Claude Code 的 `CLAUDE.md`、`@` 导入，以及「读 CLAUDE.md 而不是 AGENTS.md」：<https://code.claude.com/docs/en/claude-md>
- Claude Code 目录布局，以及项目 `AGENTS.md` 的另一种说法：<https://code.claude.com/docs/en/claude-directory>
- Claude Code 个人技能目录 `~/.claude/skills/<name>/SKILL.md`、`/name`、符号链接目录和 frontmatter：<https://code.claude.com/docs/en/skills>

技能文件只用 Agent Skills 共通的 `name` 和 `description`。没有使用只在 Claude Code 里有效的 frontmatter 字段，避免别的加载器把它们当成非法字段。`description` 是一行，并短于旧版 Codex 文档里的 500 字限制。

## 启发来源

用法整理自数字生命卡兹克（@Khazix0918）2026-11-16 的公开帖：<https://x.com/Khazix0918/status/2122268349707219333>

以下是 2026-11-20 读到的正文，原样摘录，没有改写。`XX` 是原帖里的占位。

> 翻了一下最近两个月，我用Agent干活最爱说的几句Prompt：
>
> 1. 从第一性原理出发，找到最本质原因，修复一下。
> 2. 先问一些不清晰的问题，对齐我的喜好，然后再出3版方案。
> 3.不要默认我提出的问题定义就是正确的。你先分析我真正想解决的底层需求，判断我有没有把症状误认为原因、把手段误认为目标。如果存在更值得解决的问题，直接指出来
> 4. 不要只考虑这个改动产生的直接效果。继续推演它的二阶、三阶影响，尤其关注对其他模块、用户行为、系统复杂度和长期维护成本的潜在影响。
> 5. 其他领域里有没有类似的方案，用跨领域的方式全面思考，找到最优解。
> 6. 先假设你当前认为最合理的方案是错误的。站在最强反对者的角度，寻找能够推翻它的证据、反例和边界情况。然后重新评估方案，看看有没有更好的解法。
> 7. 深入分析整个代码库的 Git 历史、关键 PR 和架构演变过程。找出哪些设计是有意为之，哪些是历史遗留，哪些是为了解决已经不存在的问题而引入的。识别可以安全移除的历史包袱。
> 8. 假设明天有一个完全不了解项目、但是能力很强的工程师来接手。请评估他理解整个项目需要付出的认知成本，找出那些命名混乱、抽象过度、职责不清晰、需要大量上下文才能理解的代码，并提出简化方案。
> 9. 全面分析最近XX天里的所有的PR，找出最慢的那几个，看看有没有导致卡顿、可以优化的地方。
> 10. 全面复盘最近XX时间的 Bug、返工、回滚和重复修改。不要只统计发生了什么，要分析这些问题背后有没有共同的根因。把能够预防的共性问题沉淀成项目规则、自动化或者Skill，避免我们反复支付同样的成本。

帖子下面的回复没有当作本仓库的要求。

## 限制

- 安装脚本在 Linux 的 bash 5.2 上用 `tests/test-install.sh` 测过，包括带空格的 `HOME` 和仓库路径、重复安装、已有规则、同名 skill、卸载后保留原配置。没有在 macOS 上执行。脚本不依赖 `readlink -f`、`realpath` 或关联数组。
- 测试不会把文件写进运行者的真实主目录，也会故意设置 `CODEX_HOME`，确认 `--home` 不会跟着它写出去。
- 没有在本环境启动 Codex 或 Claude Code，因此没有观察它们是否实际加载了这些链接。路径和调用方式按上面的官方文档实现。
- `AGENTS.override.md` 会让 Codex 忽略全局 `AGENTS.md`。
- 全局说明和项目说明合在一起超过 Codex 的字节上限时，后面的内容会被截断。
- 清单 `~/.agent-kit/manifest` 丢了之后，卸载不会猜测哪些链接该删。
- 仓库里没有凭据、私人对话或某台机器专用的路径。
