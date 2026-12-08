# agent-kit

按 `agentskills.io` 开放规范设计的个人 Agent 工具箱，四层对外开放，不绑定具体宿主、模型或公司平台。

本仓库坚持**社区优先、零重复造轮子**：全链路工程方法、交互式方案/代码批注、文档协作、技术写作与通用 Mermaid 绘图全部通过 `externals.json` 原生挂载 5 个一线社区源（`mattpocock/skills`、`cursor/plugins` `pstack`、`anthropics/skills`、`mermaid-diagram-skill`、`backnotprop/plannotator`）；仓库内仅保留 2 个 100% 自包含的胶水补位 skill——`diagram`（飞书/Lark 可编辑画板适配与统一色板渲染）与 `lead`（跨宿主大需求总控台 Coordinator 编排入口）。

常驻规则在 `shared/AGENTS.md`。仓库根目录的 `AGENTS.md` 只写怎么维护本仓库，安装脚本不会把它装进用户主目录。EGM 和本机桌面不进 `externals.json`：EGM 必须整插件安装，桌面规则只在 `--with-local-desktop` 时追加。

## 四层开放解耦

每一层都对外开放，不绑定具体产品，可按需热插拔：

| 层级 | 开放约定 | 替换方式 |
| --- | --- | --- |
| 宿主与指挥塔层 | 优先承接当前 ADE 或编辑器的原生编排与工作区能力；无外部宿主时退回标准 `git worktree` | 切换宿主官方 skill 并改本机规则，本仓库不改 |
| 模型引擎层 | 不规定模型选型或角色分工，所有 skill 遵循通用开放格式 | 由外部 ADE、CI 或客户端自行配置 |
| 通用方法论层 | 以 `mattpocock/skills` 为全链路编码基座，叠 `pstack`、`anthropics/skills`、`mermaid-diagram`、`plannotator` 社区源；自研仅留 `diagram` 与 `lead` | 改 `externals.json` 或跑同步脚本即可增删升级 |
| 业务与平台层 | 通过 `shared/business-context.md` 与 `~/.agents/agent-kit.local.md` 接入业务 skill 和内部平台工具 | 更换业务或环境时整层替换 |

## 安装和更新

按需把社区原生 skill（`externals.json`）与内置的 `diagram`、`lead` 一步安装进大项目或全局：

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit

./scripts/setup-project.sh --global                                         # 全局安装（~/.agents/skills + 自动同步客户端）
./scripts/setup-project.sh --project /path/to/big-project                   # 装进大项目：全部社区 skill + diagram + lead
./scripts/setup-project.sh --project /path/to/big-project --only diagram    # 只装飞书画图 skill
./scripts/setup-project.sh --project /path/to/big-project --only lead       # 只装总控编排 skill
./scripts/setup-project.sh --project /path/to/big-project --only externals  # 只装外部社区 skill
./scripts/setup-project.sh --project /path/to/big-project --offline         # 离线复用本机缓存
./scripts/setup-project.sh --global --with-egm                              # 只打印 EGM 的安装命令，不执行
./scripts/setup-project.sh --global --with-local-desktop                    # macOS 上检查桌面工具；其他系统跳过
```

也可以按源单独同步与更新（大仓库自动按 `sparse_subdir` / `sparse_subdirs` 稀疏检出，每次在线运行拉取目标分支最新提交并打印变更文件）：

```bash
python3 scripts/sync-externals.py --list
python3 scripts/sync-externals.py --link
python3 scripts/sync-externals.py --source plannotator --link
```

仅安装全局规则（`shared/AGENTS.md`）与内置 skill（零联网，写入卸载清单供 `uninstall.sh` 精确清理），以及运行临时 `HOME` 隔离测试：

```bash
./scripts/install.sh
./scripts/uninstall.sh
./tests/test-install.sh
```

脚本分工：`setup-project.sh` 负责把内置 skill 与外部社区 skill 按需软链进项目或全局（不写卸载清单，全局模式仅在存在 `~/.agents/bin/sync-skills.py` 时顺手同步客户端软链）；`install.sh` / `uninstall.sh` 负责管理全局规则与内置 skill 的受管安装和卸载。

生态标准分发开箱支持：仓库已含 `.claude-plugin/marketplace.json`，`skills/diagram` 与 `skills/lead` 均符合 `agentskills.io` 自包含结构，可直接通过 `npx skills`、Claude Marketplace、Codex、Antigravity（`agy`）或 Cursor 加载。

## 日常用法

一条需求一个会话。小改动直接做。跨模块或跨仓库时，用 `lead` 把当前会话留作总控：Claude Code 用 `/lead`，Codex 用 `$lead`，Antigravity 用 `lead：`。

1. 需求含糊才用 `grill-me`。范围清楚就写 `.scratch/<feature>/spec.md`。跨仓库再写同目录的 `contract.md`：参与仓库、接口、调用顺序、失败语义、联合验收、待定问题。待定问题还在，契约保持草稿。
2. 一份文档只过一道评审。给人划词用 `plannotator`。要对着该仓库现码做新鲜上下文审查用 `egm-review`，每个仓库一轮，最多两轮。同一份契约不再跑 `/interrogate`，也不单独跑 `egm-review-loop`。
3. 每个仓库一个 Codex worker、一个 worktree、一个 PR，用验证命令把关。合拢后换一个模型对照契约看 diff。这条循环稳定之前不加 swarm。
4. 结束前关掉本会话自己打开的 Ego Space、记下 PID 或端口的开发服务，以及自己建立的 Cua 会话。只有本会话跑过 `cua-driver serve` 才运行 `cua-driver stop`。汇报里写上关掉了什么。

EGM 和本机桌面都是选装，安装脚本只打印命令，不执行。Goldfish 审查默认在 Codex。Claude Code 需要 2.1.271 或更高，不作为默认。

## 全链路场景速查（5 个社区源 + 2 项自研补位）

英文社区 skill 同样可直接指导中文开发与文档写作，输出中文时遵循 `shared/AGENTS.md` 的中文表达规范：

| 研发阶段 | 直接调用的 Skill | 来源 |
| --- | --- | --- |
| 大需求总控台（主会话只调度、随时插单） | `lead`（`/lead` / `$lead` / `lead：...`） | 自研补位（本仓库内置） |
| 跨仓库契约，一份文档一道评审 | `lead` 写 `contract.md`；`plannotator` 或 `egm-review` 选一道 | 自研 `lead`；EGM 为选装整插件 |
| 仓库初始化与流程选型 | `setup-matt-pocock-skills`、`ask-matt` | 社区：`mattpocock/skills`（默认支持本地 `.scratch/`） |
| 需求拷问、ADR 与术语建模 | `grill-me`、`grilling`、`grill-with-docs`、`domain-modeling` | 社区：`mattpocock/skills` |
| 问题降维、任务打磨与跨会话大项目规划 | `reframe`、`sharpen` + `wayfinder`、`research`、`prototype` | 社区：`pstack` + `mattpocock/skills` |
| 老代码摸底与事前架构选型 | `how`、`why`、`architect` | 社区：`pstack` |
| 规格落地、切片拆单与 TDD 实现 | `to-spec`、`to-tickets`、`implement`、`implement-spec`、`tdd` | 社区：`mattpocock/skills` |
| 方案/HTML 划词批注放行与代码 Diff 交互审阅 | `plannotator`、`plannotator-annotate`、`plannotator-review` | 社区：`backnotprop/plannotator`（需本机已装 `plannotator` CLI） |
| 复杂 Bug 排障与性能指标审计 | `diagnosing-bugs` + `benchmark-checklist` | 社区：`mattpocock/skills` + `pstack` |
| 代码瘦身、深模块重构与结构防呆 | `codebase-design`、`improve-codebase-architecture` + `principle-subtract-before-you-add`、`correct` | 社区：`mattpocock/skills` + `pstack` |
| 代码评审与 PR 交付 | `code-review`、`pr`（重大改动叠宿主多 Agent 编排） | 社区：`mattpocock/skills` |
| 汇报、技术方案共创、写作与去 AI 味 | `internal-comms`、`doc-coauthoring` + `technical-writing`、`unslop` | 社区：`anthropics/skills` + `pstack` |
| 本地 Markdown 通用 Mermaid 绘图 | `mermaid-diagram` | 社区：`mgranberry/mermaid-diagram-skill` |
| 飞书/Lark 可编辑画板与统一色板出图 | `diagram` | 自研补位（本仓库内置） |
| 复盘沉淀与跨会话无损交接 | `retro`、`writing-for-agents`、`handoff` | 社区：`mattpocock/skills` |

## 内置的两个自包含 Skill

### `diagram`：飞书/Lark 可编辑画板适配与统一色板渲染

纯本地 Markdown 通用 Mermaid 绘图交由社区 `mermaid-diagram`，本 skill 专注补齐飞书/Lark 可编辑画板发布与统一色板 SVG/PNG 出图：

- `references/guide.md` 与 `references/lark.md`：架构/时序/泳道/血缘/C4 画法与 Lark 画板发布核对；
- `assets/`：`mermaid.json`、`style.css`、`skeleton.svg`、`whiteboard.json` 统一色板；
- `scripts/render.py` 与 `scripts/check-plantuml.sh`：统一渲染 `.svg`/`.png` 与飞书画板 PlantUML 预检。

### `lead`：大需求总控台（Coordinator）编排入口

不设置 `disable-model-invocation`，在 Claude Code（`/lead`）、Codex（`$lead`）与 Antigravity/Gemini（`lead：<需求>`）三端均可直接唤起，把主会话锁定为干净的协调者：只管对齐需求、落盘 `.scratch/<feature>/spec.md`（跨仓库再写 `contract.md`）、一份文档只留一道评审闸门、调用当前宿主的隔离工作区原语并发派工，并保持主会话空闲以便随时追加新任务。契约模板和定稿检查在 `skills/lead/references/contract.md` 与 `skills/lead/scripts/contract-check.py`。

## 仓库目录结构

```text
agent-kit/
├── .claude-plugin/
│   └── marketplace.json            # Claude Marketplace 标准清单
├── README.md / LICENSE / AGENTS.md
├── externals.json                  # 5 个社区源共 38 个零冲突 skill 声明清单
├── plugins.json                    # EGM 整插件的核对提交；不拷贝 skills/
├── extras.md                       # 其他外部工具试用避坑记录
├── shared/
│   ├── AGENTS.md                   # 四层开放通用规则、Markdown 评审约定与中文表达规范
│   └── business-context.md         # 业务与平台层接入协议
├── skills/
│   ├── diagram/                    # 飞书/Lark 画板与统一色板渲染（agentskills.io 标准）
│   └── lead/                       # 总控编排；references/contract.md、scripts/contract-check.py
├── scripts/                        # setup-project.sh / local-desktop.sh / sync-externals.py / install.sh / uninstall.sh / change-check.py
├── templates/
│   ├── local-desktop.block.md      # 选装桌面规则标记块，不进 shared/AGENTS.md
│   └── hooks/                      # 校验 hook 与可选的 stop-release.sh
└── tests/
    └── test-install.sh             # 全量临时 HOME 隔离测试
```
