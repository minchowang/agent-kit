# 上游吸收记录

下面这些上游 skill 的做法已经改写进本仓库自己的步骤。本仓库不在运行时链接、下载或调用上游，安装也不碰它们。

- 仓库：https://github.com/cursor/plugins
- 路径：pstack
- 提交：`41e400932eca14f289e7db717a70455256b6d388`
- 版本：`pstack/plugin.json` 的 0.15.48
- 许可：MIT，Copyright (c) 2026 Lauren Tan，全文在 `third_party/pstack/LICENSE`

| 上游文件 | blob | 改写进了 |
| --- | --- | --- |
| `pstack/skills/architect/SKILL.md` | `0c1a1338ff46497bf9086abab9dd9c44d244cd66` | dev-design 的 `references/sections.md`「待决策」：比较两种形状 |
| `pstack/skills/how/SKILL.md` | `dbddbecf2a911a5216c3a611f20bf95db809a938` | dev-explore 第 4 步：现状写给没接触过的资深工程师 |
| `pstack/skills/why/SKILL.md` | `99397830ddc11c8d7118272a4a3b2e59c8803891` | dev-explore 第 4 步：从提交和 PR 记录回答为什么 |
| `pstack/skills/blast-radius/SKILL.md` | `1f5c95140597b8aa42fadf165e1aa0bca01639ff` | dev「证据与对外动作」的五级证据；dev-review 第 5 步：找出安全依赖的那个事实并证明 |
| `pstack/skills/interrogate/SKILL.md` | `169f5b478f4cb53a4c5ab6046576034b4b07cfe8` | dev-review 第 7 步：问题要有一次运行能证明 |
| `pstack/skills/principle-prove-it-works/SKILL.md` | `1c293b3c3ad0f7cb021858b17e7588d30a0a1acb` | dev-verify 第 4 步之后：代理证据不算，先怀疑取证方法 |
| `pstack/skills/tdd/SKILL.md` | `ca6f24c963001d9d518db2936dfe3d12f29b4e94` | dev-build 第 5 步：不划算的测试不硬写 |
| `pstack/skills/create-verification-skill/SKILL.md` | `140d033a001e8d27acd14b06004506c43053b199` | `templates/self-verify.md` 的启动、自检、操作、取证、清理；dev-verify 第 6 步 |
| `pstack/skills/technical-writing/SKILL.md` | `6f53776d935064370738bebe79f9fc8f39987ade` | `templates/WRITING.md`：数量和目录树附生成命令 |

## 没有吸收的

| 上游 | 原因 |
| --- | --- |
| poteto-mode、shipping、autopilot 系列 | 会自己合并 PR，和共享规则里的合并停点冲突 |
| arena、swarm | 依赖 Cursor 的子任务字段、云端 worktree 和模型角色文件；dev-options 和 dev-review 已有各自的做法 |
| setup-pstack 和模型角色 | 只服务上面的多模型编排 |
| technical-writing 的英文句法层 | Google 风格、STE、Global English 针对英文；中文写法在 `templates/WRITING.md` |
| reframe、sharpen | dev-explore 第 2 步已经有一次问一个问题、附上猜测的做法 |

## 怎么对照上游

只在你要求时手动运行，脚本只打印报告，不改文件：

```bash
python3 scripts/upstream-diff.py
```

默认对照上游 `main`，也可以传一个提交。报告列出登记文件的 diff 和上游新增、删除的 skill。读完决定改哪些本地步骤；改完把上面的提交、版本和每行的 blob 换成新值，和改动放在同一个提交里。想定期提醒时，由仓库外的定时任务只跑这条命令并把报告发给你。
