# agent-kit

按 `agentskills.io` 开放规范设计的个人 Agent 工具箱，四层对外开放，不绑定具体宿主、模型或公司平台。

本仓库坚持**社区优先、零重复造轮子**：全链路工程方法、文档协作、技术写作与通用 Mermaid 绘图全部通过 `externals.json` 原生挂载 4 个一线社区源（`mattpocock/skills`、`cursor/plugins` `pstack`、`anthropics/skills`、`mermaid-diagram-skill`）；仓库内仅自研社区真正缺失的 1 个 100% 自包含 skill——`diagram`（飞书/Lark 可编辑画板适配与统一色板 SVG/PNG 渲染）。

常驻规则在 `shared/AGENTS.md`。仓库根目录的 `AGENTS.md` 只写怎么维护本仓库，安装脚本不会把它装进用户主目录。

## 四层开放解耦

每一层都对外开放，不绑定具体产品，可按需热插拔：

| 层级 | 开放约定 | 替换方式 |
| --- | --- | --- |
| 宿主与指挥塔层 | 优先承接当前 ADE 或编辑器的原生编排与工作区能力；无外部宿主时退回标准 `git worktree` | 切换宿主官方 skill 并改本机规则，本仓库不改 |
| 模型引擎层 | 不规定模型选型或角色分工，所有 skill 遵循通用开放格式 | 由外部 ADE、CI 或客户端自行配置 |
| 通用方法论层 | 以 `mattpocock/skills` 为全链路编码基座，叠 `pstack`、`anthropics/skills`、`mermaid-diagram` 社区原生源；自研仅留 `diagram` 补飞书画板 | 改 `externals.json` 或跑同步脚本即可增删升级 |
| 业务与平台层 | 通过 `shared/business-context.md` 与 `~/.agents/agent-kit.local.md` 接入业务 skill 和内部平台工具 | 更换业务或环境时整层替换 |

## 安装和更新

按需把社区原生 skill（`externals.json`）与自包含的 `diagram` 一步安装进大项目或全局：

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit

./scripts/setup-project.sh --global                                         # 全局安装（~/.agents/skills + 自动同步客户端）
./scripts/setup-project.sh --project /path/to/big-project                   # 装进大项目：全部社区 skill + diagram
./scripts/setup-project.sh --project /path/to/big-project --only diagram    # 只装飞书画图 skill
./scripts/setup-project.sh --project /path/to/big-project --only externals  # 只装外部社区 skill
./scripts/setup-project.sh --project /path/to/big-project --offline         # 离线复用本机缓存
```

也可以按源单独同步（大仓库自动按 `sparse_subdir` / `sparse_subdirs` 稀疏检出，在线运行时拉取目标分支最新提交）：

```bash
python3 scripts/sync-externals.py --list
python3 scripts/sync-externals.py --source pstack --link
python3 scripts/sync-externals.py --source mattpocock-skills --local-repo /path/to/local --link
```

仅安装全局规则（`shared/AGENTS.md`）与内置 `diagram`（零联网，写入卸载清单供 `uninstall.sh` 精确清理），以及运行临时 `HOME` 隔离测试：

```bash
./scripts/install.sh
./scripts/uninstall.sh
./tests/test-install.sh
```

脚本分工：`setup-project.sh` 负责把内置 `diagram` 与外部社区 skill 按需软链进项目或全局（不写卸载清单，全局模式仅在存在 `~/.agents/bin/sync-skills.py` 时顺手同步客户端软链）；`install.sh` / `uninstall.sh` 负责管理全局规则与内置 skill 的受管安装和卸载。

生态标准分发开箱支持：仓库已含 `.claude-plugin/marketplace.json`，且 `skills/diagram` 符合 `agentskills.io` 自包含结构，可直接通过 `npx skills`、Claude Marketplace、Codex、Antigravity（`agy`）或 Cursor 加载。

## 全链路场景速查（社区优先 + 1 项自研补位）

英文社区 skill 同样可直接指导中文开发与文档写作，输出中文时遵循 `shared/AGENTS.md` 的中文表达规范：

| 研发阶段 | 直接调用的 Skill | 来源 |
| --- | --- | --- |
| 仓库初始化与流程选型 | `setup-matt-pocock-skills`、`ask-matt` | 社区：`mattpocock/skills`（支持本地 `.scratch/` / GitHub / GitLab） |
| 需求拷问、ADR 与术语建模 | `grill-me`、`grilling`、`grill-with-docs`、`domain-modeling` | 社区：`mattpocock/skills` |
| 问题降维、任务打磨与跨会话大项目规划 | `reframe`、`sharpen` + `wayfinder`、`research`、`prototype` | 社区：`pstack` + `mattpocock/skills` |
| 老代码摸底与事前架构选型 | `how`、`why`、`architect` | 社区：`pstack` |
| 规格落地、切片拆单与 TDD 实现 | `to-spec`、`to-tickets`、`implement`、`implement-spec`、`tdd` | 社区：`mattpocock/skills` |
| 复杂 Bug 排障与性能指标审计 | `diagnosing-bugs` + `benchmark-checklist` | 社区：`mattpocock/skills` + `pstack` |
| 代码瘦身、深模块重构与结构防呆 | `codebase-design`、`improve-codebase-architecture` + `principle-subtract-before-you-add`、`correct` | 社区：`mattpocock/skills` + `pstack` |
| 代码评审与 PR 交付 | `code-review`、`pr`（重大改动叠宿主多 Agent 编排） | 社区：`mattpocock/skills` |
| 汇报、技术方案共创、写作与去 AI 味 | `internal-comms`、`doc-coauthoring` + `technical-writing`、`unslop` | 社区：`anthropics/skills` + `pstack` |
| 本地 Markdown 通用 Mermaid 绘图 | `mermaid-diagram` | 社区：`mgranberry/mermaid-diagram-skill` |
| 飞书/Lark 可编辑画板与统一色板出图 | `diagram` | 自研补位（本仓库内置） |
| 复盘沉淀与跨会话无损交接 | `retro`、`writing-for-agents`、`handoff` | 社区：`mattpocock/skills` |

## 唯一内置的自包含 Skill：`diagram`

纯本地 Markdown 通用 Mermaid 绘图交由社区 `mermaid-diagram`，本 skill 专注补齐飞书/Lark 可编辑画板发布与统一色板 SVG/PNG 出图，包内完全自包含：

- `references/guide.md` 与 `references/lark.md`：架构/时序/泳道/血缘/C4 画法与 Lark 画板发布核对；
- `assets/`：`mermaid.json`、`style.css`、`skeleton.svg`、`whiteboard.json` 统一色板；
- `scripts/render.py` 与 `scripts/check-plantuml.sh`：统一渲染 `.svg`/`.png` 与飞书画板 PlantUML 预检。

## 仓库目录结构

```text
agent-kit/
├── .claude-plugin/
│   └── marketplace.json            # Claude Marketplace 标准清单
├── README.md / LICENSE / AGENTS.md
├── externals.json                  # 4 个社区源共 35 个零冲突 skill 声明清单
├── extras.md                       # 其他外部工具试用避坑记录
├── shared/
│   ├── AGENTS.md                   # 四层开放通用规则与中文表达规范
│   └── business-context.md         # 业务与平台层接入协议
├── skills/
│   └── diagram/                    # 唯一内置自包含 skill（agentskills.io 标准）
├── scripts/                        # setup-project.sh / sync-externals.py / install.sh / uninstall.sh / change-check.py
├── templates/
│   └── hooks/                      # claude / codex / cursor 校验 hook 脚手架
└── tests/
    └── test-install.sh             # 全量临时 HOME 隔离测试
```
