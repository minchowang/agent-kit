# 技能策展

默认安装保持 5 个已 pin 的社区源、38 个外部 skill，加上内置的 `diagram` 和 `lead`。在线同步只检出 pin，不跟随 `main`。Codex 可自动调用的 name+description 合计是 3131，预算 5400。

大技能库会选错 skill，同职责的 skill 也会互相遮挡。Codex 的技能目录大约占上下文的 2%，约 5440 字；超出后先截断描述，再整段丢掉 skill。本仓库把闸门放在 5400，并在准入时对照八道工作行为题。

## 发现来源

新 skill 先从这些公开目录里找，再决定要不要进 `externals.json`。找到不等于安装。

| 来源 | 地址 |
| --- | --- |
| skills.sh / `npx skills` | <https://skills.sh> ，命令来自 <https://github.com/vercel-labs/skills> |
| Claude Code | <https://code.claude.com/docs/en/skills> ，官方示例仓库 <https://github.com/anthropics/skills> |
| Codex | <https://learn.chatgpt.com/docs/build-skills> ，技能仓库 <https://github.com/openai/skills> |
| Cursor | 产品文档中的 Agent Skills，项目内看 `.agents/skills` 和 `.cursor/skills` |
| Gemini CLI | <https://geminicli.com/docs/cli/skills/> |
| wshobson/agents | <https://github.com/wshobson/agents> |

## 准入

四项都要过，才把候选写进清单。

1. 安全：读 `SKILL.md`、脚本和 hook。看有没有未声明的联网、遥测、外发凭据。`extras.md` 记录了已经核对过的例子。仓库文件里不写密钥。
2. 重叠：`python3 scripts/check-skills.py` 拒绝同名，并在描述的词集合 Jaccard 达到 `catalog/budgets.json` 的阈值（默认 0.5）时警告。已经核对、可以共存的一对写进 `catalog/overlap-allow.txt`，一行两个名字。
3. 预算：Codex 只加总仍会自动调用的 skill。`disable-model-invocation: true`，或 `agents/openai.yaml` 里 `allow_implicit_invocation: false`，都不计入。Claude 和 Gemini 目前只排除 `disable-model-invocation`，预算不设上限，脚本照样打印合计。字符数是 `len(name) + len(description)`，中间不加分隔符。
4. 行为题：`scripts/intake.sh` 对加入候选前后各跑一次目录检查，并调用 `scripts/run-work-evals.sh`。八道题和评分表在 `evals/work/`，材料是虚构的，评分表原文来自 `minchao/work-behavior-evals`。没有 `AGENT_KIT_EVAL_CMD` 时评测跳过并说明原因，CI 因此不会去调本机 agent。

很少需要自动选中的 skill，优先在清单里写 `"manual_only": true`，或沿用上游已有的 `disable-model-invocation`。这比删掉 skill 保留了显式调用。上游描述太长时写 `description_override`，不要改检出的上游文件。链接时脚本把覆盖结果写到缓存旁的 `<source>.overlay/`。

当前三处覆盖只缩短了最长的三条描述，没有把额外 skill 改成仅手动调用。可自动调用的合计在缩短前已经是 3774，低于 5400。缩短是为了让这三条在目录里保留触发条件的同时少占字数。

| skill | 上游 description | 覆盖后 |
| --- | ---: | ---: |
| plannotator | 488 | 256 |
| doc-coauthoring | 428 | 207 |
| code-review | 417 | 227 |

| 口径 | 缩短前 | 缩短后 | 预算 |
| --- | ---: | ---: | ---: |
| Codex 可自动调用（16 个） | 3774 | 3131 | 5400 |
| 全部已装 skill 的 name+description（40 个，含仅手动） | 7760 | 7117 | 不设闸 |

7760 是把仅手动调用的 skill 也算进去的合计，接近「整个工具箱约 7800 字」的估计。Codex 目录闸只看还能被自动选中的那 16 个。

## 同名

mattpocock/skills 和 pstack 都有 `tdd`、`teach`，含义不同。清单用 `name_collisions` 记下两边的路径和当前选择。`check-skills.py` 会核对：`selected` 必须和 `externals.json` 里实际入选的源一致；`selected` 为 `null` 时任何源都不能收入这个名字。

| 名字 | 现在的选择 | 原因 |
| --- | --- | --- |
| tdd | 只选 mattpocock-skills | matt 的 tdd 是 red-green-refactor 功能实现；pstack 的 tdd 只在用户点名或有廉价失败测试时补回归 |
| teach | 两边都不选 | matt 的 teach 是工作区内的多会话教学；pstack 的 teach 把 how 与 why 织成讲解 |

本机已经有源缓存时，加 `--scan-cache` 会再扫检出树里的 `SKILL.md` 名字。稀疏检出看不到未入选的路径，所以 CI 以清单里的 `name_collisions` 为准。

## 固定提交

每个源的 `commit` 是 40 位 SHA。`ref` 仍写 `main`，只给 `--bump` 用来找上游尖端。同步命令在 git 2.22 及以上、并且该源声明了稀疏路径时使用 `--filter=blob:none`。git 低于 2.22 时不自动加这个参数，因为旧版本会按文件逐个拉取 blob。源上显式写了 `"blobless": true` 时仍按原规则使用过滤器。

| 源 | pin |
| --- | --- |
| mattpocock-skills | `9169c92c5e536f285f006f878095963b4afc675e` |
| pstack | `faa9c56d0f8034ef75948c7f0dc411ff2d950251` |
| anthropics-skills | `c82f95bc9d46711013adb11f692bcd915f559ce0` |
| mermaid-diagram | `491c608d42d86143e03aff53ebf5e1e3e0f605ba` |
| plannotator | `5e73b034e96965a06a64a8b2c96acada09d20870` |

这些 SHA 是 2026-12-08 当天各源 `main` 的尖端。上游 frontmatter 快照在 `catalog/upstream-frontmatter.json`，commit 必须和 pin 一致。

## 升级

不按日历自动跟分支。需要上游修复或确认要收一版新 skill 时，一次只升级一个源：

```bash
python3 scripts/sync-externals.py --bump mattpocock-skills
python3 scripts/check-skills.py
```

`--bump` 拉取该源 `ref` 的尖端，打印已选 skill 路径上的 diff，然后改 `externals.json` 的 pin。对仓库自带的清单，它同时刷新 `catalog/upstream-frontmatter.json`。看完 diff，确认描述覆盖仍然成立，再提交。不要一次 bump 多个源。

## life 组

`groups/life/` 放生活和效率类 skill，默认不安装，也不进上面的 Codex 预算。安装时加 `--group life`。组内还没有 skill，说明写在 `groups/life/README.md`。

## 命令

```bash
python3 scripts/sync-externals.py --list
python3 scripts/sync-externals.py --link
python3 scripts/sync-externals.py --bump <source>
python3 scripts/check-skills.py
./scripts/intake.sh --dry-run --path <候选目录> <source-id> <skill-name>
./scripts/intake.sh --apply --path <候选目录> --repo-path <源内路径> <source-id> <skill-name>
./scripts/run-work-evals.sh --dry-run
./scripts/setup-project.sh --project <目录> --group life
```
