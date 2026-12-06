# 外部做法吸收记录

本仓库以多仓库联合开发的全流程为骨架，外部的好做法改写进骨架里对应的那一步，就地注明出处。不在运行时链接、下载或调用外部 skill，安装也不碰它们。

obra/superpowers、addyosmani/agent-skills、anthropics 的几个仓库等来源，出处写在被改写的那一行旁边。例外是 `shared/AGENTS.md`：它每次会话都加载，为省篇幅不写出处，改写进它的条目只在这里登记。下面单独登记的是 cursor/plugins 的 pstack，它更新频繁，用脚本对照。

## pstack

- 仓库：https://github.com/cursor/plugins
- 路径：pstack
- 提交：`41e400932eca14f289e7db717a70455256b6d388`
- 版本：`pstack/plugin.json` 的 0.15.48
- 许可：MIT，Copyright (c) 2026 Lauren Tan，全文在 `third_party/pstack/LICENSE`

### 干活纪律

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/principle-fix-root-causes/SKILL.md` | `b5e41168eb5944f583cf1d225e39552a48473dfe` | `shared/AGENTS.md`「根因」：症状状态是否合法、同类找全、补一个常开信号 |
| `pstack/skills/principle-attack-the-premise/SKILL.md` | `5ee25b02e701ca3e304122248a412d2372ab097c` | `shared/AGENTS.md`「根因」：两次修复都失败时先证伪前提 |
| `pstack/skills/poteto-mode/playbooks/session-pickup.md` | `fcde2b226265e3597b9ca8681864aa7e0868e464` | dev「交付目录」：接手时复核前人的「已通过」 |
| `pstack/skills/poteto-mode/playbooks/pause-safely.md` | `9d1c5f8303976fff40de099f7f28185909430c11` | dev「交付目录」：暂停时提交 `wip:` 并写进度 |

### 摸底

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/how/SKILL.md` | `dbddbecf2a911a5216c3a611f20bf95db809a938` | dev-explore 第 4 步：现状写给没接触过的资深工程师 |
| `pstack/skills/why/SKILL.md` | `99397830ddc11c8d7118272a4a3b2e59c8803891` | dev-explore 第 4 步：从提交和 PR 记录回答为什么 |
| `pstack/skills/reframe/SKILL.md` | `57a219851a939cfb1ee46ed74b20a5196a983539` | dev-explore 第 11 步：从本地问题出发核实一手先例，说明可借用的做法和失效条件；dev-options 第 7 步从相邻领域的原始材料核实做法 |
| `pstack/skills/poteto-mode/playbooks/prototype.md` | `18bedc7e9249d180f9198d5b4b13e3817d41d281` | dev-explore 第 11 步：设计方向开放时找先例，方向明确时跳过 |

### 方案和技术文档

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/architect/SKILL.md` | `0c1a1338ff46497bf9086abab9dd9c44d244cd66` | dev-design 的 `references/sections.md`「备选方案」：比较两种形状 |
| `pstack/skills/technical-writing/SKILL.md` | `6f53776d935064370738bebe79f9fc8f39987ade` | `templates/WRITING.md`：数量和目录树附生成命令 |
| `pstack/skills/principle-explain-the-number/SKILL.md` | `7ff00fcf8805872cfb500308ed2bdf5fdd5d6b8b` | `templates/WRITING.md`：性能和实验数字附运行次数、离散和限制因素 |

### 对比做法

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/sharpen/SKILL.md` | `2a03402b704012a626e9351b4db9c05cfd3afd20` | dev-options「对比」之前的四个问题 |
| `pstack/skills/principle-exhaust-the-design-space/SKILL.md` | `395a0839126bb231430a9c9da02ebab5422557d5` | dev-options：没有先例的决策做两三个原型并排比 |

### 评审

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/interrogate/SKILL.md` | `169f5b478f4cb53a4c5ab6046576034b4b07cfe8` | dev-review 第 7 步：以运行复核问题；缺少条件的具体风险交给联调取证 |
| `pstack/skills/blast-radius/SKILL.md` | `1f5c95140597b8aa42fadf165e1aa0bca01639ff` | dev-review 第 5 步：找出安全依赖的那个事实并证明；dev「证据与对外动作」的五级证据 |

### 拆解

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/principle-sequence-verifiable-units/SKILL.md` | `3998185a29f287f6f30f0909c98ac4e2af5ddb97` | dev-plan 第 2 步：每个任务结束在能检查的状态 |
| `pstack/skills/principle-foundational-thinking/SKILL.md` | `4571b23e34a5037d44c152d966e37650450c9724` | dev-plan 第 2 步：共享类型、验证脚本和基线排在前面 |
| `pstack/skills/poteto-mode/playbooks/multi-phase-plan.md` | `8ddcfc7aec9ab5fc5962b1037d58880e09ca7307` | dev-plan 第 4 步：性能任务写指标、基线和失败阈值 |

### 开发

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/tdd/SKILL.md` | `ca6f24c963001d9d518db2936dfe3d12f29b4e94` | dev-build 第 5 步：不划算的测试不硬写 |
| `pstack/skills/principle-test-behavior-not-implementation/SKILL.md` | `094b9427aa64294afd64d83e9495a5ee303631e0` | dev-build 第 5 步：用两种假想改动检验测试 |
| `pstack/skills/principle-make-operations-idempotent/SKILL.md` | `7c61fe4b203bfae1de7db570af4c57fd0ba0a3d3` | dev-build 第 6 步：改状态的操作重跑收敛 |
| `pstack/skills/principle-boundary-discipline/SKILL.md` | `95b2209ce7d15ddbca7c2bf6ef3626ffdc8d595e` | dev-build 第 4 步：边界解析成领域类型 |
| `pstack/skills/principle-type-system-discipline/SKILL.md` | `852aab0340246c0d0dfd59ea6be962ce40a31272` | dev-build 第 4 步：类型从 IDL 或 schema 生成 |
| `pstack/skills/principle-build-the-lever/SKILL.md` | `8f9b5a931b10839ad5ef71ce43d5411c2c7a1f6b` | dev-build 第 3 步：先手改一处再写脚本 |
| `pstack/skills/principle-model-the-domain/SKILL.md` | `88ba012f47bd51b2db0758c657610d56f871e1ba` | dev-build 第 8 步：换状态机或类型模型的信号 |
| `pstack/skills/poteto-mode/playbooks/opening-a-pr.md` | `e7367ed4cc37c48caafcc1b20d1a66146e22976c` | dev-build 第 9 步：PR 描述的几节 |

### 联调

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/principle-prove-it-works/SKILL.md` | `1c293b3c3ad0f7cb021858b17e7588d30a0a1acb` | dev-verify 第 4 步之后：代理证据不算，先怀疑取证方法 |
| `pstack/skills/create-verification-skill/SKILL.md` | `140d033a001e8d27acd14b06004506c43053b199` | `templates/self-verify.md` 的启动、自检、操作、取证、清理；dev-verify 第 6 步 |

### 体检和复盘

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/principle-minimize-reader-load/SKILL.md` | `19dd4876d6e92c04caa2729d37ac87ac126d20ed` | dev-audit 第 5 步：30 秒测试 |
| `pstack/skills/principle-encode-lessons-in-structure/SKILL.md` | `4a96f77fe70e36cb030f9c5efa142f66877bf58a` | 根目录 `AGENTS.md`「加一条新规则时」：先用结构、类型、测试，最后才写文字并配反例 |
| `pstack/skills/correct/SKILL.md` | `c45e06f48a0982ae19f92c6e83a8cd05988097a3` | dev-retro 第 10 步：结构、类型、测试、规则的顺序 |

### 没有吸收的

| 上游 | 原因 |
| --- | --- |
| poteto-mode、shipping、autopilot 系列、autonomous-run、babysit | 会自己合并 PR 或长时间不停，和共享规则里的停点冲突 |
| principle-never-block-on-the-human | 和停点冲突；可逆的技术细节自己定，已写在共享规则 |
| arena、swarm、setup-pstack、poteto-help | 依赖 Cursor 的子任务字段、云端 worktree 和模型角色文件 |
| principle-outcome-oriented-execution、principle-migrate-callers-then-delete-legacy-apis | 前提是没有外部调用方、可以协调破坏性变更；跨仓库接口要兼容，dev-build 已写「只做加法、先废弃再删」 |
| principle-redesign-from-first-principles、principle-subtract-before-you-add、principle-laziness-protocol | 已有：`templates/WRITING.md` 的全文同步、共享规则的最小改动和不顺手重构 |
| principle-separate-before-serializing-shared-state、principle-guard-the-context-window | 已有：dev-build 不让两个任务改同一个文件，dev-explore 的只读子任务 |
| principle-experience-first | 偏产品和界面；做法对比用 dev-options |
| technical-writing 的英文句法层、unslop、no-comments | 针对英文写作或代码注释；中文写法在 `templates/WRITING.md`，注释规则在你的全局规则 |
| in-your-own-words、figure-it-out | dev-explore 第 2 步和一次做完的回执已经覆盖 |
| recall、reflect、show-me-your-work、automate-me | 依赖 Cursor 的对话记录；进度以 `DESIGN.md` 文末的「开发进展」为准 |
| statechart、typescript-best-practices、benchmark-checklist、形式化验证和 maintain 系列、make-bot-ui、ketchup、teach、bro | 和具体技术栈或单一场景绑定，用到时你自己点名装 |
| 其余 playbook：bug-fix、feature、investigation、refactoring、perf-issue、runtime-forensics 等 | 流程由 dev 各命令承担，其中的原则已按上面各节吸收 |

## mattpocock-skills

- 仓库：https://github.com/mattpocock/skills
- 路径：skills
- 提交：`c31e1691f9d22911b0819d8bf8e4624fdf190a9f`
- 许可：MIT，Copyright (c) 2026 Matt Pocock，全文在 `third_party/mattpocock-skills/LICENSE`

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `skills/productivity/grilling/SKILL.md` | `692b3210bcb2cfc964038c543634898fd20fe0ae` | `dev-explore` 第 2 步：设计树前沿分轮追问，前置已定时一次问全前沿并附默认建议，事实自己查、决策留给用户 |
| `skills/productivity/handoff/SKILL.md` | `d71825f2bcfb10e2f60ef00866952c9d28213584` | `dev`「交付目录」：跨会话交接标明时间戳与状态可能漂移提醒、引用已有产物不复抄、附建议 skill 并脱敏 |

## 怎么对照上游

只在你要求时手动运行，脚本只打印报告，不改文件：

```bash
python3 scripts/upstream-diff.py --list
python3 scripts/upstream-diff.py                                    # 对照所有已登记上游
python3 scripts/upstream-diff.py --source pstack                    # 只对照单个上游
python3 scripts/upstream-diff.py --source mattpocock-skills --local-repo /path/to/repo  # 弱网/离线对照本地克隆
```

默认对照每个上游的 `main`（或该节登记的 `- 分支：`），也可以传 `--ref <ref>`。报告列出登记文件的 diff 和上游新增、删除的 skill。读完决定改哪些本地步骤；改完把上面的提交、版本和每行的 blob 换成新值，和改动放在同一个提交里。想定期提醒时，由仓库外的定时任务只跑这条命令并把报告发给你。

吸收别的来源时照同一个办法：改写进骨架里的那一步，就地写出处；更新频繁、需要对照的来源，在这里加一节登记提交和 blob。
