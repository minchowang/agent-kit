# agent-kit

v2 的用法在 [docs/v2-guide.md](docs/v2-guide.md)。这条分支和 `main` 并行：编码流程用 Superpowers，`work` 仍管信息。`dev` 和 `dev-*` 在这里退役，仍留在 `main`。

先写清可观察的完成标准，再让 agent 对着它验证。没跑过的检查写成未验证。

## 安装

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit
git checkout v2
./scripts/install.sh
```

其他机器先拉代码，再安装：

```bash
git pull
./scripts/install.sh
```

日常示例：把登录失败的提示改成「账号或密码不正确」。只改这一处。跑仓库里的验证命令，把命令和结果写在结尾。

| 你的情况 | 怎么说 |
| --- | --- |
| 需求还不熟 | `/reframe`，再用一句话描述任务 |
| 要改代码 | 直接描述。Superpowers 做计划和 TDD |
| 写周报、整理会议、调研、巡检 | `/work 周报`、`/work 整理这个会` |

确认装上了：

```bash
ls -l "$HOME/.codex/AGENTS.md"
ls -l "$HOME/.claude/agent-kit/AGENTS.md"
ls -l "$HOME/.agents/skills"
ls -l "$HOME/.claude/skills"
```

卸载：

```bash
./scripts/uninstall.sh
```

测试只用临时目录，不写当前用户的真实主目录：

```bash
./tests/test-install.sh
./tests/test-stop-hook.sh
./tests/test-fetch-pinned.sh
```

## 现在装哪些技能

| 技能 | 作用 |
| --- | --- |
| `work` | 信息类入口，可以自动触发 |
| `work-report` | 汇报 |
| `work-digest` | 整理会议和讨论 |
| `work-research` | 调研 |
| `work-watch` | 巡检 |
| `work-oncall` | 答疑和工单 |
| `work-data` | 取数 |
| `reframe` | 把不熟的需求说准。手动 |
| `interrogate` | 做完之后找能跑出来的问题。手动 |
| `unslop` | 改文档里的套话。手动 |
| `correct` | 把重复错误收成检查。手动 |
| `create-verification-skill` | 为当前仓库写验证技能。手动 |
| `doc-coauthoring` | 一起写文档。许可说不清，安装时按固定提交获取 |

## 这些原则还在，只是不全部塞进每次加载的规则

| 原则 | v2 放在哪 |
| --- | --- |
| 第一性原理 | Superpowers 的排障流程。共享规则只要求先有证据 |
| 问题定义 | `/reframe` |
| 二阶影响 | 要写影响时用 `/interrogate` 的发现 |
| 三套做法 | 真有取舍时再问，不默认出三套 |
| 跨领域类比 | `/reframe` 会看相邻领域，并写失效条件 |
| 反方 | `/interrogate` |
| Git 历史 | 接手一个仓库时先读真实提交，不编造 |
| 接手成本 | 仓库 `AGENTS.md` 只留事实 |
| 数据缺口 | 缺数据就写缺口 |
| 返工 | 同一类错误第二次出现，写成测试、lint 或 hook |

## 安装脚本

| 命令 | 作用 |
| --- | --- |
| `./scripts/install.sh` | 目标不存在时创建链接、导入块和用户级 Stop hook |
| `./scripts/install.sh --dry-run` | 只打印计划 |
| `./scripts/install.sh --backup-local-skills` | 把已有技能目录移到带时间戳的备份。默认不移动 |
| `./scripts/install.sh --restore-local-skills` | 把最近一次移走的技能目录放回去 |
| `./scripts/install.sh --with-unrig` | 可选。按固定提交安装 Unrig |
| `./scripts/install.sh --home DIR` | 装到另一个主目录，用于隔离对照 |
| `./scripts/install.sh --claude-config-dir DIR` | Claude 配置目录，对应 `CLAUDE_CONFIG_DIR` |
| `./scripts/install.sh --codex-home DIR` | Codex 家目录，对应 `CODEX_HOME` |
| `./scripts/uninstall.sh` | 按清单撤销。没有清单就不删 |

`--home` 存在时忽略环境变量 `CODEX_HOME` 和 `CLAUDE_CONFIG_DIR`，除非同时传入对应参数。

## 目录

```text
docs/v2-guide.md                  用法
shared/AGENTS.md                  用户全局规则，大约一页
skills/work*/                     信息类技能
vendor/skills/                    手动技能，附许可和提交
vendor/manifest.json              来源、提交、许可
templates/AGENTS.repo.md          每个仓库一份的事实模板
templates/hooks/stop-verify.sh    Stop hook
scripts/install.sh
scripts/fetch-pinned.sh           只按固定提交取官方仓库
.agent/verify                     本仓库的验证命令
```

## 官方依据

2026-11-30 又核对过技能策略和 Stop hook。下面这些链接是更早核对、这次说明仍要能找到的出处：

- Codex 的 `AGENTS.md`：<https://learn.chatgpt.com/docs/agent-configuration/agents-md>
- Codex 技能：<https://learn.chatgpt.com/docs/build-skills>
- Codex 全局目录：<https://learn.chatgpt.com/docs/customization/overview>
- Claude Code 的 `CLAUDE.md`：<https://code.claude.com/docs/en/claude-md>
- Claude Code skills：<https://code.claude.com/docs/en/skills>
- Claude Code 目录：<https://code.claude.com/docs/en/claude-directory>
- 十条提示的来源：<https://x.com/Khazix0918/status/2122268349707219333>
- Codex Stop hook：<https://developers.openai.com/codex/hooks>
- Claude Code hooks：<https://code.claude.com/docs/en/hooks>
- Codex 技能策略：<https://developers.openai.com/codex/skills>

## 限制

- 安装脚本在 Linux 上用临时 `HOME` 测过，包括带空格的路径。测试不写运行者的真实主目录。
- 没有在本环境启动 Codex、Claude Code 或 Cursor，所以没有观察它们是否加载这些链接，也没有观察 Stop hook 是否真的拦住结束。
- Codex 文档写明 Stop hook 可以用退出码 2，并提供 `stop_hook_active`。实机没有跑。
- `doc-coauthoring` 的再分发许可说不清，仓库里没有它的正文。
- 清单丢了之后，卸载不会猜测哪些链接该删。
- 公司内部的约定放在本机的 `~/.agents/agent-kit.local.md`，不进仓库。
