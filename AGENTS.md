# 维护本仓库

本文件只约束维护 `agent-kit` 仓库本身的会话，不要把它链接或复制到 `~/.codex/AGENTS.md` 或 `~/.claude/CLAUDE.md`。用户全局规则在 `shared/AGENTS.md`，由 `scripts/install.sh` 安装。

## 仓库分层与定位

- 根目录 `AGENTS.md` 与 `CLAUDE.md`：维护本仓库时供 Agent 阅读。
- `shared/AGENTS.md`：用户全局规则，坚持宿主无关、模型无关、零公司绑定；只保留短句执行纪律、Markdown 优先评审约定与中文表达约束。
- `shared/business-context.md`：业务 skill 与平台工具的通用交接约定。公司内部命令、地址与默认值只写在本机 `~/.agents/agent-kit.local.md`，禁止写入本仓库。
- `skills/`：遵循社区优先原则，仅保留社区缺失的 2 个 100% 自包含 skill（符合 `agentskills.io` 规范与 `.claude-plugin/marketplace.json` 清单）：
  - `skills/diagram/`：飞书/Lark 可编辑画板适配、PlantUML 预检与统一色板 SVG/PNG 渲染（`SKILL.md`、`agents/openai.yaml`、`references/`、`scripts/`、`assets/`）。纯本地 Markdown 通用 Mermaid 绘图交由外部 `mermaid-diagram`。
  - `skills/lead/`：宿主无关的大需求总控台（Coordinator）编排入口（支持 `lead` / `/lead` / `$lead` 三端直调），串联需求对齐、`.scratch/` Markdown 契约、可选 `plannotator` 批注闸门与隔离工作区并发派工。
- `externals.json` 与 `scripts/sync-externals.py`：声明并按需稀疏同步 5 个一线社区源（`mattpocock-skills` 完整工程基座、`pstack` 硬核原子件、`anthropics-skills` 官方汇报与方案共创、`mermaid-diagram` 本地绘图、`plannotator` 交互式划词批注与代码评审）。每个源有 `commit` pin。在线同步只检出该提交。`--bump <source>` 才打印 skill diff 并改 pin。不在仓库内引入 git submodule 或复制上游提示词。上游描述需要缩短时写 `description_override`，链接时生成 `<cache>/<source>.overlay/`，不改检出的上游文件。
- `scripts/check-skills.py` 与 `catalog/`：同名、`name_collisions`、相似描述和各宿主目录预算。Codex 默认可自动调用的 name+description 合计不超过 5400。`groups/life/` 默认不计入。
- `scripts/intake.sh` 与 `evals/work/`：候选 skill 准入时对比目录检查，并跑或跳过八道工作行为题。
- `scripts/setup-project.sh`：按需把内置 `diagram` / `lead` 与外部社区 skill 软链进大项目（`<project>/.agents/skills/`）或全局（`~/.agents/skills/`）。`--group life` 才安装默认关闭的 life 组。
- `scripts/install.sh` / `scripts/uninstall.sh`：管理全局规则（`shared/AGENTS.md`）、内置 skill 软链与卸载清单。
- `templates/hooks/`：hook 示例，默认不安装，仅在 `--hooks-into` 或手动复制时进入项目。

## 修改规则与 skill 时的要求

- 不重复造社区已有轮子；不新增名为 `plan` 或 `verify` 的 skill，避免覆盖客户端内置命令。
- 保持 `skills/diagram/` 与 `skills/lead/` 各自 100% 自包含，不得硬依赖仓库根目录、特定宿主命令或公司内部路径。
- 改动 `skills/diagram/assets/` 的统一色板时，同步更新 `skills/diagram/references/guide.md` 里的 `classDef`。

## 修改脚本与测试时的要求

- 默认只检查冲突，不覆盖已有文件或非软链目录；不使用 `ln -sfn` 或 `ln -sf` 静默覆盖。
- `sync-externals.py` 更新缓存前必须校验目录非软链、`.git` 为目录且 `origin` URL 匹配清单；有 `commit` 时只检出该提交。`setup-project.sh` 写入项目目录前必须校验目标父目录不越界逃逸并预检冲突。
- 改外部 skill 名单、pin 或描述覆盖后运行 `python3 scripts/check-skills.py`。细则在 `docs/curation.md`。
- 卸载脚本只删除清单记录过的链接和标记块；退役旧 skill 名登记在 `scripts/lib.sh` 的 `RETIRED_SKILL_NAMES`。
- 每次改动后运行 `./tests/test-install.sh`。测试必须只操作临时目录（含带空格路径），不得写入真实 `$HOME`。
