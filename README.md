# agent-kit

极简、四层开放解耦的个人 Agent 工具箱，同时覆盖 Agent Work 与 Coding。

本仓库坚持零重复造轮子：只维护社区缺少的自研能力（`work` 日常工作总控、`diagram` 技术画图与 Lark 画板发布、`doc-check.py` 中文写法检查、通用规则与模板）；通用编码手艺（如 `mattpocock/skills`、`pstack`）通过 `externals.json` 与 `scripts/sync-externals.py` 直接挂载社区原版，不人工抄写改写。

常驻规则在 `shared/AGENTS.md`。仓库根目录的 `AGENTS.md` 只写怎么维护本仓库，安装脚本不会把它装进用户主目录。

## 四层开放解耦

每一层都对外开放，不绑定具体产品，可按需热插拔：

| 层级 | 开放约定 | 替换方式 |
| --- | --- | --- |
| 宿主与指挥塔层 | 优先承接当前 ADE 或编辑器的原生编排与工作区能力；无外部宿主时退回标准 `git worktree` | 切换宿主官方 skill 并改本机规则，本仓库不改 |
| 模型引擎层 | 按统筹终审、实现验证、大上下文调研分工 | 具体模型映射写在本机配置 |
| 通用方法论层 | 自研只保留 `work` 与 `diagram` 两个入口；外部编码 skill 按 `externals.json` 精选原生直装 | 改清单或跑同步脚本即可增删升级 |
| 业务与平台层 | 通过 `shared/business-context.md` 与 `~/.agents/agent-kit.local.md` 接入业务 skill 和内部平台工具 | 更换业务或环境时整层替换 |

## 安装和更新

```bash
git clone https://github.com/minchowang/agent-kit.git
cd agent-kit
./scripts/install.sh
```

按需把外部原生编码 skill（`externals.json`）和画图 skill（`diagram`）一步安装进某个大项目或全局：

```bash
./scripts/setup-project.sh --project /path/to/big-project                 # 装进大项目：外部 skill + diagram
./scripts/setup-project.sh --project /path/to/big-project --only diagram  # 只装画图 skill
./scripts/setup-project.sh --project /path/to/big-project --offline       # 离线复用本机缓存
./scripts/setup-project.sh --global                                       # 全局安装（含 work + diagram + 外部 skill）
```

也可以单独管理外部源（支持对大仓库做 sparse-checkout，只拉所需子目录）：

```bash
python3 scripts/sync-externals.py --list
python3 scripts/sync-externals.py --source pstack --link
python3 scripts/sync-externals.py --source mattpocock-skills --local-repo /path/to/local --link
```

确认 Codex、Claude Code、Antigravity（`agy`）和 Cursor 能看到同一套内容：

```bash
ls -l "$HOME/.codex/AGENTS.md"
ls -l "$HOME/.claude/agent-kit/AGENTS.md"
ls -l "$HOME/.agents/skills"
ls -l "$HOME/.claude/skills"
```

Codex、Antigravity 和 Cursor 直接读 `$HOME/.agents/skills`；Claude Code 读 `$HOME/.claude/skills`。本机如果已有独立的同步脚本维护 `~/.claude/skills` 镜像和冷库，让 `agent-kit` 只维护 `~/.agents/skills` 真身，其余客户端的软链交给本机同步脚本独占。

卸载和测试（测试只使用临时目录，不改动当前用户的真实主目录）：

```bash
./scripts/uninstall.sh
./tests/test-install.sh
```

## 内置的两个核心入口

### `work`：Agent Work 总控

承接 6 个高频非编码工作场景，全部指南收在 `skills/work/references/`，按需加载，不产生多余顶层 skill 目录：

| 场景 | 参考文件 | 做什么 |
| --- | --- | --- |
| 汇报 report | `references/report.md` | 从提交、MR、台账与协作文档汇总日报、周报、月报 |
| 整理 digest | `references/digest.md` | 把会议纪要、群消息、邮件整理成决定、待办和待确认项 |
| 调研 research | `references/research.md` | 带来源的事实调研，交叉核对分歧与不确定点 |
| 巡检 watch | `references/watch.md` | 定期检查 CI、告警、MR、任务进度，只报变化 |
| 答疑 oncall | `references/oncall.md` | 群内提问与工单分类、查证据、起草回复与沉淀 FAQ |
| 取数 data | `references/data.md` | 确认口径后只读取数并分析指标变化，结论附口径与 SQL |

### `diagram`：技术画图与 Lark 画板发布

按 `templates/DIAGRAMS.md` 的统一样式与色板绘制架构图、流程图、时序图、状态图、泳道图、数据血缘图和 C4 图：

- Mermaid 与 SVG 通过 `scripts/render-diagram.py` 按 `templates/diagrams/` 统一渲染出 `.svg` 与 `.png`；
- 图和文档通过 `scripts/doc-check.py` 做样式与中文写法检查；
- 发布到 Lark 可编辑画板遵循 `platforms/lark/diagrams.md`，PlantUML 发布前用 `platforms/lark/check-plantuml.sh` 预检。

## 仓库目录结构

```text
agent-kit/
├── README.md
├── AGENTS.md                       # 本仓库维护规范
├── CLAUDE.md
├── externals.json                  # 外部原生 Coding skill 清单（mattpocock / pstack）
├── extras.md                       # 外部试用避坑记录
├── shared/
│   ├── AGENTS.md                   # 四层开放通用规则与中文表达规范
│   └── business-context.md         # 业务与平台层接入协议
├── skills/
│   ├── work/                       # Agent Work 总控（6 个场景收在 references/）
│   └── diagram/                    # 技术画图与 Lark 可编辑画板发布
├── platforms/
│   └── lark/                       # Lark 画板发布与 PlantUML 预检
├── templates/                      # 文档、画图色板、校验脚本与回溯示例（templates/backfill-acceptance/SKILL.md）
├── scripts/                        # setup-project.sh / sync-externals.py / install.sh / doc-check.py / render-diagram.py
├── evals/
└── tests/
```
