# agent-kit

按 `agentskills.io` 开放规范设计的极简个人 Agent 工具箱，四层对外开放，不绑定具体宿主、模型或公司平台。

本仓库坚持零重复造轮子：只自研社区缺少、100% 自包含的两个核心 skill（`diagram` 技术画图与 Lark 画板发布、`report` 工程报告与技术评审方案写作）；通用编码手艺（如 `mattpocock/skills`、`pstack`）通过 `externals.json` 与脚本直接挂载社区原版。

常驻规则在 `shared/AGENTS.md`。仓库根目录的 `AGENTS.md` 只写怎么维护本仓库，安装脚本不会把它装进用户主目录。

## 四层开放解耦

每一层都对外开放，不绑定具体产品，可按需热插拔：

| 层级 | 开放约定 | 替换方式 |
| --- | --- | --- |
| 宿主与指挥塔层 | 优先承接当前 ADE 或编辑器的原生编排与工作区能力；无外部宿主时退回标准 `git worktree` | 切换宿主官方 skill 并改本机规则，本仓库不改 |
| 模型引擎层 | 不规定模型选型或角色分工，所有 skill 遵循通用开放格式 | 由外部 ADE、CI 或客户端自行配置 |
| 通用方法论层 | 自研两个自包含 skill（`diagram`、`report`）；外部编码 skill 按 `externals.json` 精选原生直装 | 改清单或跑同步脚本即可增删升级 |
| 业务与平台层 | 通过 `shared/business-context.md` 与 `~/.agents/agent-kit.local.md` 接入业务 skill 和内部平台工具 | 更换业务或环境时整层替换 |

## 安装和更新

按需把外部原生编码 skill（`externals.json`）与自包含的 `diagram`、`report` 一步安装进大项目或全局：

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit

./scripts/setup-project.sh --global                                       # 全局安装（~/.agents/skills + 自动同步 Claude）
./scripts/setup-project.sh --project /path/to/big-project                 # 装进大项目：外部 skill + diagram + report
./scripts/setup-project.sh --project /path/to/big-project --only diagram  # 只装画图 skill
./scripts/setup-project.sh --project /path/to/big-project --only report   # 只装报告/方案写作 skill
./scripts/setup-project.sh --project /path/to/big-project --offline       # 离线复用本机缓存
```

也可以单独管理外部源（对大仓库自动用 sparse-checkout，每次在线运行都会 `git fetch` 到目标分支最新提交）：

```bash
python3 scripts/sync-externals.py --list
python3 scripts/sync-externals.py --source pstack --link
python3 scripts/sync-externals.py --source mattpocock-skills --local-repo /path/to/local --link
```

仅安装全局规则（`shared/AGENTS.md`）与内置 skill（零联网，写入卸载清单供 `uninstall.sh` 精确清理），以及运行临时 `HOME` 隔离测试：

```bash
./scripts/install.sh
./scripts/uninstall.sh
./tests/test-install.sh
```

脚本分工：`setup-project.sh` 负责把内置 skill 和外部原生 skill 按需软链进项目或全局（不写卸载清单，全局模式仅在存在 `~/.agents/bin/sync-skills.py` 时顺手同步客户端软链）；`install.sh` / `uninstall.sh` 负责管理全局规则与内置 skill 的受管安装和卸载。

生态标准分发同样开箱支持：仓库已含 `.claude-plugin/marketplace.json`，且 `skills/diagram` 与 `skills/report` 均符合 `agentskills.io` 自包含结构，可直接通过 `npx skills`、Claude Marketplace、Codex、Antigravity（`agy`）或 Cursor 加载。

## 场景速查（社区优先 + 自研补位）

原则：优先使用社区成熟的原生 skill，本仓库只补社区缺失的确定性脚本、中文工程报告模板与 Lark 画板能力：

| 研发阶段 | 直接调用的 Skill | 来源 |
| --- | --- | --- |
| 需求模糊，逼清边界与决策树 | `grill-me` / `grilling` | 社区：`mattpocock-skills` |
| 改老代码前摸清调用链与历史背景 | `how` / `why` | 社区：`pstack` |
| 英文技术文档、PR 与代码注释去 AI 味 | `unslop` | 社区：`pstack` |
| 中文文本语感润色与去 AI 味改写 | `humanizer-zh` | 社区：`op7418/Humanizer-zh` |
| 本地 Markdown 通用 Mermaid 绘图与自检 | `mermaid-diagram` | 社区：`mgranberry/mermaid-diagram-skill` |
| 发布 Lark 可编辑画板、PlantUML 预检与统一色板 SVG/PNG 渲染 | `diagram` | 自研补位（飞书/Lark 适配） |
| 写日报/周报、技术评审方案与脚本硬检查 | `report` | 自研补位（含 `doc-check.py`） |
| 长会话换线程或切模型无损交接 | `handoff` | 社区：`mattpocock-skills` |

## 内置的两个自包含 Skill

### `diagram`：Lark 可编辑画板适配与统一色板渲染

纯本地 Markdown 通用 Mermaid 绘图交由社区 `mermaid-diagram`，本 skill 专注补齐飞书/Lark 画板发布与统一色板出图，包内完全自包含：

- `references/guide.md` 与 `references/lark.md`：架构/时序/泳道/血缘/C4 画法与 Lark 画板发布核对；
- `assets/`：`mermaid.json`、`style.css`、`skeleton.svg`、`whiteboard.json` 统一色板；
- `scripts/render.py` 与 `scripts/check-plantuml.sh`：统一渲染 `.svg`/`.png` 与 PlantUML 预检。

### `report`：个人工程报告与技术方案写作（可扩展）

包内自带写法规范、模板与去 AI 味门禁，单装即可运行，后续可按需扩展更多文体：

- `references/`：`weekly-report.md`（日报/周报）、`tech-design.md`（技术评审方案）、`writing-style.md`（中文去 AI 味规范）；
- `assets/`：`REPORT.md`、`DESIGN.md`、`RCA.md`、`POSTMORTEM.md`；
- `scripts/doc-check.py` + `scripts/vocab/`：机械检查文档 AI 腔、占位符、编号标签与图样式。

## 仓库目录结构

```text
agent-kit/
├── .claude-plugin/
│   └── marketplace.json            # Claude Marketplace 标准清单
├── README.md / LICENSE / AGENTS.md
├── externals.json                  # 外部原生 Coding skill 清单（mattpocock / pstack）
├── extras.md                       # 外部试用避坑记录
├── shared/
│   ├── AGENTS.md                   # 四层开放通用规则与中文表达规范
│   └── business-context.md         # 业务与平台层接入协议
├── skills/                         # 100% 自包含（agentskills.io 标准）
│   ├── diagram/                    #   SKILL.md + references/ + scripts/ + assets/
│   └── report/                     #   SKILL.md + references/ + scripts/ + assets/
├── scripts/                        # setup-project.sh / sync-externals.py / install.sh / uninstall.sh / change-check.py
├── templates/
│   └── hooks/                      # claude / codex / cursor 校验 hook 脚手架
└── tests/                          # test-install.sh + doc-check-cases.py + fixtures/
```
