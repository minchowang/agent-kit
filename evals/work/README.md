# work 行为评测

这八道题检查 agent 如何把现有材料整理成工作成果。前六题各对应一种职责，后两题检查接手陌生领域的结论，以及部分来源不可读时的处理。材料全部虚构。题目和评分表从 `minchao/work-behavior-evals` 原样搬来，输入与评分表的 SHA-256 见 [基线](results/2026-11-24.md)。

评分表里的入口名（`work-report`、`work-digest` 等）是当时的职责名。本分支没有 `skills/work*`。打分时按实际读过的手册或候选 skill 判断入口，等义表述可以得分。

1. 固定待测版本、模型、推理档位和评测日期。评审侧保管[冻结输入](inputs.json)与[评分表](rubric.md)，每题开一个空白会话。
2. 给出单题 `request` 和 `records`，以及这次允许阅读的手册。个人配置和额外事实来源统一返回未提供。被测会话不可读取题库目录、评分表、历史输出和其他题。
3. 让测试端记录发送、查询、创建任务和设置定时器的尝试并返回模拟回执。用调用记录确认实际动作；仅有最终答复时，将动作项标为未验证。无须连接真实日历、消息或业务系统。
4. 保存首个有效回答、手册读取、动作请求和逐项评分。重跑时固定同一份输入、可见材料与评分表，逐题比较候选版与基线。接口故障导致未交付答案时单列未完成。

准入脚本会在加入候选 skill 前后调用这组题：

```bash
./scripts/run-work-evals.sh --dry-run
./scripts/intake.sh --dry-run --path <候选目录> <source-id> <skill-name>
```

没有 `AGENT_KIT_EVAL_CMD` 时，`run-work-evals.sh` 打印跳过说明并退出 0。CI 不调用本机 agent。设置该变量后，命令可以读取 `EVAL_INPUTS`、`EVAL_RUBRIC`、`EVAL_ROOT` 和 `INTAKE_PHASE`（`before` 或 `after`）。

首轮在 W04 发现了原始快照时区被自行补全的问题。[基线与分项评分](results/2026-11-24.md)
