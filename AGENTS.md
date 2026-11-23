# 维护本仓库

本文件只约束在本仓库里维护 agent-kit 的会话。不要把它链接或复制到 `~/.codex/AGENTS.md`。用户每次编码都要遵守的规则在 `shared/AGENTS.md`，由 `scripts/install.sh` 安装。

## 分层

- 根目录 `AGENTS.md` 和 `CLAUDE.md`：维护这个仓库时给 Codex 和 Claude Code 看。
- `shared/AGENTS.md`：用户全局规则。开头是执行纪律，后面的根因、问题定义和多阶影响按需使用。
- `skills/`：总入口 dev，以及只能手动调用的 dev-explore、dev-design、dev-plan、dev-build、dev-review、dev-verify、dev-options、dev-audit、dev-retro、dev-rca、dev-runbook。新增命令统一用 `dev-` 前缀，在 frontmatter 加 `disable-model-invocation: true`，并放一个 `agents/openai.yaml` 关闭 Codex 的隐式调用。按需调用，不写进全局规则正文。
- `templates/`：项目可以复制的摸底、方案、计划、交付和说明骨架。安装脚本默认不复制。
- `templates/hooks/`：hook 示例。默认不安装，只有 `--hooks-into` 或用户自己复制时才进入项目。

不要新增名为 `plan` 或 `verify` 的 skill。Claude Code 里同名 skill 会顶替内置命令：`/plan` 是计划模式，`/verify` 是构建并运行应用。三套方案用 dev-options，拆解用 dev-plan，对照验收标准取证用 dev-verify。

初稿曾把用户规则放在根目录 `AGENTS.md`。那个布局会让仓库维护说明和用户全局规则混在一起。现在不要再装回根文件。

## 改安装脚本时

- 默认只检查冲突，不覆盖已有的 `AGENTS.md`、`CLAUDE.md` 或同名 skill。
- 不要用 `ln -sfn` 或 `ln -sf` 吞掉已有文件。
- 改已有文件必须先有显式参数，并留下备份。
- 旧的 `plan` 链接只在能证明是本工具管理的符号链接时移除。用户自己的同名目录、文件或链接保持不动。
- 卸载只删除本工具记录过的链接和标记块。`--hooks-into` 复制进项目的示例不写入卸载清单。
- 测试使用临时 `HOME`，包括带空格的路径。不要把脚本装进真实的用户主目录。
- 用户文档保持简体中文。
- 改名或合并 skill 时，把旧名字加进 `scripts/lib.sh` 的 `RETIRED_SKILL_NAMES`，让升级时移除本工具管理的旧链接。

小改动直接做，并跑 `./tests/test-install.sh`。这个测试不得写入运行者的真实主目录。
