# 维护本仓库

本文件只约束维护 `agent-kit` 仓库本身的会话，不要把它链接或复制到 `~/.codex/AGENTS.md` 或 `~/.claude/CLAUDE.md`。用户全局规则在 `shared/AGENTS.md`，由 `scripts/install.sh` 安装。

## 仓库分层与定位

- 根目录 `AGENTS.md` 与 `CLAUDE.md`：维护本仓库时供 Agent 阅读。
- `shared/AGENTS.md`：用户全局规则，坚持宿主无关、模型无关、零公司绑定；只保留短句执行纪律与中文表达约束。
- `shared/business-context.md`：业务 skill 与平台工具的通用交接约定。公司内部命令、地址与默认值只写在本机 `~/.agents/agent-kit.local.md`，禁止写入本仓库。
- `skills/`：仅保留两个 100% 自包含、符合 `agentskills.io` 开放规范与 `.claude-plugin/marketplace.json` 清单的自研 skill：
  - `skills/diagram/`：飞书/Lark 可编辑画板适配、PlantUML 预检与统一色板 SVG/PNG 渲染（`SKILL.md`、`agents/openai.yaml`、`references/`、`scripts/`、`assets/`）。纯本地 Markdown 通用 Mermaid 绘图交由外部 `mermaid-diagram`。
  - `skills/report/`：工程报告（周报/日报/月报）、技术评审方案（`DESIGN.md`）、排障报告（`RCA.md`）、复盘（`POSTMORTEM.md`）与 `scripts/doc-check.py` 机械门禁。通用技术写作与去 AI 味优先交给外部 `technical-writing` / `unslop`（中英文输出均可），包内 `writing-style.md` 聚焦 `DESIGN.md` 影响链同步与 `doc-check.py` 配套规则。
- `externals.json` 与 `scripts/sync-externals.py`：声明并按需同步零耦合社区原生 skill（`mattpocock-skills`、`pstack`、`mermaid-diagram`），不在仓库内引入 git submodule 或复制上游提示词。
- `scripts/setup-project.sh`：按需把自包含 skill 和外部 skill 软链进大项目（`<project>/.agents/skills/`）或全局（`~/.agents/skills/`）。
- `scripts/install.sh` / `scripts/uninstall.sh`：管理全局规则（`shared/AGENTS.md`）、内置 skill 软链与卸载清单。
- `templates/hooks/`：hook 示例，默认不安装，仅在 `--hooks-into` 或手动复制时进入项目。

## 修改规则与 skill 时的要求

- 不新增与社区原生重叠的通用编码 skill；不新增名为 `plan` 或 `verify` 的 skill，避免覆盖客户端内置命令。
- 保持 `skills/diagram/` 与 `skills/report/` 各自 100% 自包含：包内文档、模板与脚本不得硬依赖仓库根目录或其他 skill 目录；`doc-check.py` 需内置统一色板兜底，单独安装 `report` 时也能检查 SVG 与方案目录。
- 改动 `skills/diagram/assets/` 的统一色板时，同步更新 `skills/report/scripts/doc-check.py` 的内置兜底色板与 `skills/diagram/references/guide.md` 里的 `classDef`。
- 改动 `DESIGN.md` 章节名或顺序时，同步更新 `skills/report/scripts/doc-check.py` 的 `STRUCTURE`、`skills/report/references/tech-design.md` 与 `tests/fixtures/doc-check/`。
- `doc-check.py` 默认模式只拦截交付硬伤，严苛文风检查通过 `--strict` 开启；内置词表在 `skills/report/scripts/vocab/` 的 `accept.txt` 与 `reject.txt`。

## 修改脚本与测试时的要求

- 默认只检查冲突，不覆盖已有文件或非软链目录；不使用 `ln -sfn` 或 `ln -sf` 静默覆盖。
- `sync-externals.py` 更新缓存前必须校验目录非软链、`.git` 为目录且 `origin` URL 匹配清单；`setup-project.sh` 写入项目目录前必须校验目标父目录不越界逃逸并预检冲突。
- 卸载脚本只删除清单记录过的链接和标记块；退役旧 skill 名登记在 `scripts/lib.sh` 的 `RETIRED_SKILL_NAMES`。
- 每次改动后运行 `./tests/test-install.sh`。测试必须只操作临时目录（含带空格路径），不得写入真实 `$HOME`。
