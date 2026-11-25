# 给 agent 的安装说明

用户说「按这份说明安装 agent-kit」时，按下面的顺序做完再回报。不要安装 pstack。不要把 `templates/auto-review/` 复制进任何仓库的 `.github/workflows`。不要写入密钥。

给人看的用法在 `README.md`。本文件只写安装。

## 先判断工具

按用户这句话和当前环境判断，三项可以同时成立：

- 能运行 `claude`，或用户点名 Claude Code。
- 能运行 `codex`，或用户点名 Codex。
- 能运行 `cursor` 或 `cursor-agent`，或当前会话是 Cursor。

三个命令都不在时，仍然继续下面的拉取和 `scripts/install.sh`。这个脚本按目录安装，不要求三个产品已经启动。

用户只点了一个工具时，也运行同一次 `scripts/install.sh`。它会把同一套规则和 skills 放到 Codex 与 Claude Code 都会读的位置。Cursor 读 `$HOME/.agents/skills`，本地不必再加 `--cursor-skills`。

## 各工具的官方入口

官方命令用来让工具认出这个仓库。整套规则和 skills 的安装仍是后面的 `scripts/install.sh`。不要在跑完脚本之后再安装同名插件，否则会多一份副本。

Claude Code 的市场文件是仓库根的 `.claude-plugin/marketplace.json`。登记命令：

```bash
claude plugin marketplace add minchowang/agent-kit
```

会话里的对应写法是 `/plugin marketplace add minchowang/agent-kit`。要钉分支或标签时，在仓库名后加 `#ref`。见 <https://code.claude.com/docs/en/plugins/install>。

不要接着执行 `claude plugin install agent-kit@agent-kit`。插件里的 skill 会带插件名前缀，例如 `/agent-kit:dev`，而且插件根目录的 `CLAUDE.md` 不会变成用户的全局规则。见 <https://code.claude.com/docs/en/plugins/components>。本仓库要的命令名是 `/dev`，全局规则由 `scripts/install.sh` 链接 `shared/AGENTS.md`。

校验市场文件：

```bash
claude plugin validate .
```

最后一行应包含 `Validation passed`。没有安装 Claude Code 时，写明未跑这条校验。

Cursor 从 GitHub 仓库导入规则时，仓库根要有 `.cursor-plugin/marketplace.json`。入口是 Customize 里的 Plugins、Add、From GitHub Repository，粘贴 `https://github.com/minchowang/agent-kit`。见 <https://cursor.com/docs/rules>。

没有看到 agent 能在终端里跑完的、把任意 GitHub 仓库装成 Cursor 插件的官方命令。`/add-plugin` 用在已经上架的市场插件，不是这条路径。因此 Cursor 的安装降级为 `scripts/install.sh`。Cursor 会读取装好的 `$HOME/.agents/skills`。

Codex 的 `$skill-installer` 只从一个 GitHub 目录安装一个 skill，目标目录已存在就中止，并且默认写到 `$CODEX_HOME/skills`（未设置时是 `~/.codex/skills`）。它不安装整套规则。见 <https://github.com/openai/skills/blob/main/skills/.system/skill-installer/SKILL.md>。当前文档把用户 skills 放在 `$HOME/.agents/skills`。见 <https://learn.chatgpt.com/docs/build-skills>。

Codex 的市场文件是 `.agents/plugins/marketplace.json`。有 `codex` 命令时可以登记：

```bash
codex plugin marketplace add minchowang/agent-kit
```

见 <https://developers.openai.com/plugins/build/plugins>。登记之后仍然用 `scripts/install.sh` 装规则和 skills。插件安装会把副本放进缓存，不写这份共享规则的链接。没有 `codex` 命令时，写明未登记市场，然后继续跑安装脚本。

`llms.txt` 只指向本文件，本身不执行安装。

## 拉取

克隆到用户会保留的目录。默认是 `$HOME/src/agent-kit`。不要克隆到临时目录，链接会跟着那个目录失效。

用户指定了别的目录就用那个目录。上级目录不存在时先创建。目标已存在时不要删除。

```bash
mkdir -p "$HOME/src"
git clone https://github.com/minchowang/agent-kit.git "$HOME/src/agent-kit"
```

用户点名了分支、标签或提交时，把那一个 ref 加到克隆命令上，例如 `--branch cursor/fuse-pstack-dev-13fc`。没点名就用仓库默认分支。

目录已经存在时：

- 它是 git 仓库，并且某个 remote 指向 `github.com/minchowang/agent-kit`：不要重新克隆。工作区干净时再 `git fetch`，然后检出用户点名的 ref。没点名就快进当前分支。
- 工作区有未提交改动：停下来，把 `git status --short` 给用户看。不要 `reset`，不要 `clean`。
- 不是这个仓库：停下来，不要往里面写入。

## 安装

在克隆下来的仓库根目录运行，不要加覆盖参数：

```bash
./scripts/install.sh
```

不要加 `--backup-and-link`、`--import-into-existing`、`--relink`、`--hooks-into`、`--legacy-codex-skills`。用户没有明确说要替换已有文件或复制 hook 时，这些参数都不加。

给用户安装时不要改 `HOME`，也不要加 `--home`。只有验收或测试才能把 `--home` 指到一个空目录，避免写进运行者的真实主目录。

脚本退出码是 2，并且输出「存在冲突，没有修改任何文件」时，停下来把冲突原文给用户。不要自行改成覆盖参数再跑。

这次安装会链接到：

- `$HOME/.codex/AGENTS.md`，指向克隆里的 `shared/AGENTS.md`。Codex 家目录不是 `$HOME/.codex` 时，以脚本打印的「Codex 规则」那一行为准。
- `$HOME/.claude/agent-kit/AGENTS.md`，指向同一份 `shared/AGENTS.md`。
- `$HOME/.claude/CLAUDE.md` 里的 agent-kit 导入块。这个文件原先不存在时由脚本创建。
- `$HOME/.agents/skills/<名字>` 和 `$HOME/.claude/skills/<名字>`，指向克隆里的 `skills/<名字>`。

脚本结束时应打印「完成。规则正文跟着仓库走」，以及「本脚本不安装它」和「本脚本不复制 workflow」。

## 自检

把下面的 `$HOME` 换成这次安装实际使用的家目录。`<克隆>` 是仓库根目录。

```bash
readlink "$HOME/.codex/AGENTS.md"
readlink "$HOME/.claude/agent-kit/AGENTS.md"
readlink "$HOME/.agents/skills/dev"
readlink "$HOME/.claude/skills/dev"
readlink "$HOME/.agents/skills/work"
readlink "$HOME/.claude/skills/work"
```

预期：

- 前两行都指向 `<克隆>/shared/AGENTS.md`。
- 后四行分别指向 `<克隆>/skills/dev` 和 `<克隆>/skills/work`。
- 两个 skills 目录里还能看到 `dev-explore`、`dev-design`、`dev-plan`、`dev-build`、`dev-review`、`dev-verify`、`dev-options`、`dev-audit`、`dev-retro`、`dev-rca`、`dev-runbook`、`work-report`、`work-digest`、`work-research`、`work-watch`、`work-oncall`、`work-data`。
- 再跑一次 `./scripts/install.sh`，这些已有链接应出现「跳过已存在」，退出码仍是 0。

任一链接缺失、指向别处，或第二次运行改写了用户原有文件，就不要报告安装成功。

## 升级

在同一个克隆里执行。工作区不干净时按「拉取」一节停下来。

```bash
git pull --ff-only
./scripts/install.sh
```

用户钉住了分支或提交时，不要切回默认分支。只更新文字时，链接不用重建。增加或改名 skill 之后必须再跑安装脚本。

## 卸载

```bash
./scripts/uninstall.sh
```

它只删除清单里记录的、而且仍然指向当时目标的链接，并去掉 Claude 导入块。用户自己的 skill、`AGENTS.override.md` 和 `config.toml` 不动。清单丢了就不会猜测该删什么。

不要删除克隆，除非用户明确要求。登记过市场时，再分别运行 `claude plugin marketplace remove agent-kit` 或 `codex plugin marketplace remove agent-kit`。没登记就不要跑。
