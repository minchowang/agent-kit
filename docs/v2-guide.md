# v2 使用说明

这条分支和 `main` 并行，用来对比。`main` 上的 `dev` 和 `dev-*` 保持原样。v2 的编码流程只有 Superpowers，会自动触发。`work` 仍负责汇报、整理、调研、巡检、答疑和取数，不改代码。

约束放在 hook、测试和 lint 里。同一类错误第二次出现，写成检查，不新增 skill。

## 装到一台新机器

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit
git checkout v2
./scripts/install.sh
```

另一台机器更新：

```bash
git pull
./scripts/install.sh
```

链接指向仓库。改文字后 `git pull` 即可。新增技能后再跑一次安装。目标已经正确时，脚本不改文件。

脚本结束时会打印 Superpowers 的安装步骤。插件安装是交互的，脚本不代为执行。

| 工具 | 在会话里做 |
| --- | --- |
| Claude Code | `/plugin install superpowers@claude-plugins-official` |
| Codex | 打开 `/plugins`，搜索 superpowers，安装 |
| Cursor | `/add-plugin superpowers` |

关掉可选遥测：把 `SUPERPOWERS_DISABLE_TELEMETRY` 设成任意真值。它也认 `DISABLE_TELEMETRY` 和 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`。

来源是 <https://github.com/obra/superpowers>，MIT。核对到的提交是 `22f0b463e7a5e579904dd6211a520321035526f7`。

手动技能会装进 `~/.claude/skills` 和 `~/.agents/skills`。Codex 的用户技能目录以 2026-11-30 的 [Build skills](https://developers.openai.com/codex/skills) 为准，是 `$HOME/.agents/skills`。还要旧路径时加 `--legacy-codex-skills`，写到 `$CODEX_HOME/skills`。

`reframe`、`interrogate`、`unslop`、`correct`、`create-verification-skill` 来自 cursor/plugins 的 pstack。

许可是 MIT。提交是 `4d5593ed7f5d978ab643800443aad3d8c131d289`。正文在 `vendor/skills/`。

Claude 用 `disable-model-invocation: true`。Codex 用 `agents/openai.yaml` 里的 `policy.allow_implicit_invocation: false`。这是当前 Codex 的写法，见同一篇 Build skills。

`doc-coauthoring` 不放进仓库。anthropics/skills 根目录没有 LICENSE，这个目录也没有 LICENSE.txt。安装时按提交 `e4bb5d960d87126ff3b3a8af1a104b7db67560ba` 获取，并补上手动调用的两处开关。

## 每天怎么用

先把需求说清楚，再让 Superpowers 做。做完用手动命令复核，文档单独走。

| 时机 | 命令 |
| --- | --- |
| 需求不熟，先把问题说准 | `/reframe`，然后用一句话描述任务 |
| 编码 | 直接描述。Superpowers 做 brainstorm、计划和 TDD |
| 实现之后 | `/interrogate`。只有跑出来的发现才留下来 |
| CI，可选 | [open-code-review](https://github.com/alibaba/open-code-review)。仓库地址已核对，本环境没有跑过它 |
| 写文档 | `doc-coauthoring`，再用 `/unslop` |
| 同一类错误又出现 | `/correct`。收成测试、lint、hook 或仓库 `AGENTS.md` 里的一条事实 |

跨仓库：一份设计和一份契约。每个仓库一份计划、一个 PR。计划要批注时可以用 [plannotator](https://github.com/backnotprop/plannotator)。地址已核对，本环境没有跑过。

## 每个仓库先做这两件事

1. 在仓库里运行 `/create-verification-skill`，得到能启动应用、按用户路径操作、留下证据的本地技能。
2. 把 `templates/AGENTS.repo.md` 复制到仓库根目录，改名为 `AGENTS.md`。写上验证命令、数据口径、禁止区域和约定。能写成一行命令的，放进「验证命令：`...`」，或做成可执行的 `.agent/verify`，或 Makefile 的 `verify` 目标。

Stop hook 在 Claude 和 Codex 结束前跑这条命令。没有命令就放行。失败或超时退出码 2，原因在 stderr。`stop_hook_active` 为 true 时放行，避免停不下来。默认 90 秒，可用 `VERIFY_TIMEOUT` 改。

Codex 的 Stop hook 在 2026-11-30 的 [hooks 文档](https://developers.openai.com/codex/hooks) 里有：退出码 2 把 stderr 当作续跑原因，输入里有 `stop_hook_active`。本环境没有启动 Codex 看它是否真的拦住。

Cursor 的用户级 hook 没有自动安装。项目示例仍用 `./scripts/install.sh --hooks-into <项目>`，失败时走 `followup_message`。

已有 `settings.json` 或 `hooks.json` 时，脚本不改写，只把脚本文件放进配置目录，并在终端打印要合并的 JSON。

## 和 main 做对照

用真实任务，不用演示题。3 到 5 个任务，每个在 v2 和 main 上各跑 2 到 3 次。验收测试不要放进给 agent 的仓库。记录第一次就过的次数、返工轮数和费用。

隔离安装，避免和正在用的技能混在一起：

```bash
base=$HOME/ab-v2
mkdir -p "$base"
./scripts/install.sh --home "$base"
```

启动时让配置落到这套目录：

```bash
env HOME="$base" \
  CLAUDE_CONFIG_DIR="$base/.claude" \
  CODEX_HOME="$base/.codex" \
  SUPERPOWERS_DISABLE_TELEMETRY=1 \
  claude
```

Codex 同样带上 `HOME` 和 `CODEX_HOME`。只改 `CODEX_HOME`、不改 `HOME` 时，官方用户技能仍在原来的 `~/.agents/skills`。要用旧扫描路径，再加 `--legacy-codex-skills`。

也可以不换 `HOME`，单独指定 `--claude-config-dir` 和 `--codex-home`。Claude 的技能会进指定目录。Codex 的技能仍写到当前 `HOME` 的 `~/.agents/skills`。

## 把旧技能挪开

默认不移动任何技能目录。确认要给 v2 腾位置时：

```bash
./scripts/install.sh --backup-local-skills
```

`~/.claude/skills`、`~/.agents/skills`、以及已经存在的 `~/.codex/skills`、`~/.cursor/skills` 会被移到 `~/.agent-kit/skill-backups/<时间戳>/`。这是移动，不是删除。

放回去：

```bash
./scripts/install.sh --restore-local-skills
```

指定某一次：`--restore-stamp <编号>`。当前目录若已有同名 `skills`，会先挪到备份里的 `displaced-` 目录。恢复单独运行，不和安装参数一起用。先加 `--dry-run` 看它要动哪些路径。

## 可选的 Unrig

[Unrig](https://github.com/Janson79jc/unrig) 是 0.1.x，用来拦住改测试、假绿灯和过期的 JUnit。Apache-2.0。默认不装。

```bash
./scripts/install.sh --with-unrig
```

脚本按标签 `v0.1.1` 的提交 `7d1e2052e7a42a557b0960d165f45360fbe35d17` 取源码，再在本地 `python3 -m pip install --user`。不使用 `curl | bash`。卸载 agent-kit 不会卸载这个 pip 包。

## 每周收一轮

删掉两周没人调用的手动命令。同一类错误再出现，加测试、lint 或 hook，不要再写一个 skill。`/correct` 就是做这件事的。

## 这次没有核实的部分

- 没有在本环境启动 Claude Code、Codex 或 Cursor，所以没有看到 Stop hook 是否真的让会话继续。
- Codex 文档写了 Stop、退出码 2 和 `stop_hook_active`。实机行为没有跑。
- Cursor 没有装用户级 Stop hook。项目示例沿用仓库里已有的 `followup_message`。
- `doc-coauthoring` 的再分发许可说不清，所以没有放进 git。
- `interrogate` 正文提到 `in-your-own-words`。按范围没有收录那个技能。
- open-code-review 和 plannotator 只核对了上面的仓库地址，没有安装，也没有跑过。
- Unrig 只按固定提交准备了安装路径，本环境的测试没有执行 `pip install`。
