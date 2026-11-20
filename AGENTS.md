# 维护本仓库

本文件只约束在本仓库里维护 agent-kit 的会话。不要把它链接或复制到 `~/.codex/AGENTS.md`。用户每次编码都要遵守的规则在 `shared/AGENTS.md`，由 `scripts/install.sh` 安装。

## 分层

- 根目录 `AGENTS.md` 和 `CLAUDE.md`：维护这个仓库时给 Codex 和 Claude Code 看。
- `shared/AGENTS.md`：用户全局规则，只放第一性原理、问题定义和多阶影响。
- `skills/`：plan、cross、redteam、history、handover、retro。按需调用，不写进全局规则正文。

初稿曾把用户规则放在根目录 `AGENTS.md`。那个布局会让仓库维护说明和用户全局规则混在一起。现在不要再装回根文件。

## 改安装脚本时

- 默认只检查冲突，不覆盖已有的 `AGENTS.md`、`CLAUDE.md` 或同名 skill。
- 不要用 `ln -sfn` 或 `ln -sf` 吞掉已有文件。
- 改已有文件必须先有显式参数，并留下备份。
- 卸载只删除本工具记录过的链接和标记块。
- 测试使用临时 `HOME`，包括带空格的路径。不要把脚本装进真实的用户主目录。
- 用户文档保持简体中文。

小改动直接做，并跑 `./tests/test-install.sh`。这个测试不得写入运行者的真实主目录。
