# 订单部分退款（虚构示例）

> 这是演示 dev-design 写法的虚构方案。仓库、接口、表和数字都是编的，不对应任何真实系统。

用户可以只退订单里的部分商品，退款结果实时回到订单详情，财务日报按退款成功时间扣减净收入。改动涉及 `idl`、`web`、`order-api`、`payment-service` 和 `finance-etl` 五个仓库，以后端为主。

## 背景

现在只能整单退款，入口在客服后台（`order-api@a1b2c3d:internal/refund/full.go:40`）。用户只想退一件商品时要找客服，财务日报也只认整单退款。完整的调用链和规模见 `SURVEY.md`。

## 目标

- 用户在订单详情页按商品行发起部分退款，结果自动回到页面。
- 财务日报的净收入扣减部分退款。
- 不做：不改整单退款的客服入口，不支持退运费。

验收标准：

- 当订单 o1 实付 300 元、用户退其中 100 元的一件商品时，订单详情应该显示一条成功的退款，判定方式是 `GET /orders/o1` 返回 `refunded_amount=10000`，由真实联调验证。
- 当同一个 `Idempotency-Key` 重复提交时，应该只产生一笔退款，判定方式是 `refund_order` 里只有一行，由集成测试验证。
- 当渠道回调重复或晚到 3 天时，日报应该只计一次且落在退款成功那天，判定方式是 `ads_net_revenue_di` 和 `refund_order` 对账差为 0，由数据校验验证。
- 当累计退款将超过实付时，应该返回 409 且不调渠道，判定方式是接口返回码和渠道调用日志，由单测验证。

## 方案概览

![架构图](diagrams/architecture.svg)

绿框是新增，黄框是改动；`channel-gateway` 只联调不改。退款状态只由 `payment-service` 维护，其他仓库通过 `refund_events` 同步。

样本数据：

```json
{
  "order": {"order_id": "o1", "user_id": "u1", "paid_amount": 30000,
            "items": [{"line_id": "l1", "sku": "cup", "amount": 10000},
                      {"line_id": "l2", "sku": "pot", "amount": 20000}]},
  "refund": {"refund_no": "r1", "line_ids": ["l1"], "amount": 10000}
}
```

## 用例一：用户退一件商品

用户 u1 在订单 o1 的详情页勾选杯子，点「申请退款」。

![退款主流程](diagrams/refund-sequence.svg)

使用示例：

```bash
curl -X POST https://test-refund.example/orders/o1/refunds \
  -H 'Idempotency-Key: 7f3c' \
  -d '{"line_ids": ["l1"], "reason": "不想要了"}'
```

```text
202 {"refund_no": "r1", "status": "PROCESSING", "amount": 10000}
```

### order-api：校验可退金额并受理

锁住订单行，确认这次加上已退的不超过实付，再转给 `payment-service`。

```text
请求  POST /orders/o1/refunds
Idempotency-Key: 7f3c
{"line_ids": ["l1"], "reason": "不想要了"}

响应  202
{"refund_no": "r1", "status": "PROCESSING", "amount": 10000}
```

```python
with tx():
    order = select_for_update(order_id)
    amount = sum(line.amount for line in order.lines if line.id in line_ids and not line.refunded)
    if order.refunded_amount + order.refunding_amount + amount > order.paid_amount:
        return 409, "REFUND_EXCEEDS_PAID"
    order.refunding_amount += amount
resp = payment.CreateRefund(order_id, line_ids, amount, idem_key=header["Idempotency-Key"])
```

### payment-service：建退款单并调渠道

按 `(order_id, idem_key)` 唯一建单，已存在就返回原单；新单调渠道后进入 `PROCESSING`。

```text
请求  CreateRefund
{"order_id": "o1", "line_ids": ["l1"], "amount": 10000, "idem_key": "7f3c"}

响应
{"refund_no": "r1", "status": "PROCESSING"}
```

```python
refund = insert_ignore(refund_order, order_id=order_id, idem_key=idem_key, amount=amount)
if refund.existed:
    return refund
channel.ChannelRefund(pay_no=order.pay_no, out_refund_no=refund.no, amount=amount)
cas(refund, CREATED, PROCESSING)
```

状态只按下图走，`cas` 失败就说明已被别的请求推进：

![退款状态](diagrams/refund-state.svg)

### payment-service：收回调并发事件

渠道回调后按状态机推进，推进成功才发 `refund_events`。

```text
请求  POST /callbacks/refund
{"out_refund_no": "r1", "result": "SUCCESS", "finish_time": "2026-11-25T10:02:00+08:00"}

响应
{"code": "OK"}

消息  refund_events
{"event_id": "r1-SUCCEEDED", "refund_no": "r1", "order_id": "o1", "line_ids": ["l1"],
 "amount": 10000, "status": "SUCCEEDED", "succeeded_at": "2026-11-25T10:02:00+08:00"}
```

### order-api：消费事件更新订单

把 `refunding_amount` 挪到 `refunded_amount`，标记商品行已退；按 `event_id` 去重。

```text
请求  GET /orders/o1
响应
{"order_id": "o1", "paid_amount": 30000, "refunded_amount": 10000,
 "refunds": [{"refund_no": "r1", "line_ids": ["l1"], "amount": 10000, "status": "SUCCEEDED"}]}
```

### 不同情况

| 情况 | 输入 | 预期 |
| --- | --- | --- |
| 正常 | 退 l1，100 元 | 202，回调后 `refunded_amount=10000` |
| 重复提交 | 同一个 `Idempotency-Key: 7f3c` 再提交 | 返回同一个 `r1`，渠道只调一次 |
| 超过实付 | 已退 l1 后再退 l1 和 l2 | 409 `REFUND_EXCEEDS_PAID`，不调渠道 |
| 并发两笔 | 两个请求同时退 l2 | 行锁串行，第二笔 409 |
| 渠道拒绝 | `ChannelRefund` 返回 `INSUFFICIENT_BALANCE` | 退款单 `FAILED`，`refunding_amount` 释放，页面显示「退款失败」 |

## 用例二：渠道回调重复或晚到

渠道对 r1 回调两次，或者 3 天后才回调。

![回调与补偿](diagrams/callback-sequence.svg)

使用示例：

```bash
curl -X POST https://test-refund.example/callbacks/refund \
  -d '{"out_refund_no": "r1", "result": "SUCCESS", "finish_time": "2026-11-25T10:02:00+08:00"}'
```

```text
第一次  {"code": "OK"}
第二次  {"code": "OK", "note": "duplicate"}
```

### payment-service：重复回调只推进一次

`cas(PROCESSING, SUCCEEDED)` 只成功一次，失败时直接回 200，不发事件。

### payment-service：24 小时没回调时主动查

定时任务对超过 24 小时的 `PROCESSING` 调 `QueryRefund`，结果按回调同样处理。

```text
请求  QueryRefund
{"out_refund_no": "r1"}

响应
{"result": "SUCCESS", "finish_time": "2026-11-25T10:02:00+08:00"}
```

### 不同情况

| 情况 | 输入 | 预期 |
| --- | --- | --- |
| 回调两次 | 同一个 r1 成功回调两次 | 只发一条 `r1-SUCCEEDED` |
| 回调晚到 3 天 | 11-28 收到 `finish_time=11-25` 的回调 | 事件的 `succeeded_at` 是 11-25，日报重算后落在 11-25 |
| 一直不回调 | 24 小时没有回调 | `QueryRefund` 补偿；查询也失败则 72 小时后告警 |

## 用例三：财务日报扣减退款

`finance-etl` 每天 03:00 生成净收入日报。

![日报计算](diagrams/etl-sequence.svg)

使用示例：

```sql
SELECT dt, pay_amount, refund_amount, net_amount
FROM ads_net_revenue_di
WHERE dt = '2026-11-25';
```

```text
dt          pay_amount  refund_amount  net_amount
2026-11-25  30000       10000          20000
```

### finance-etl：去重落明细并重算近 3 天

按 `event_id` 去重写 `dwd_refund_di`，按 `succeeded_at` 的北京时间日期归分区；每次覆盖写近 3 天的 `ads_net_revenue_di`。

```sql
INSERT OVERWRITE TABLE ads_net_revenue_di PARTITION (dt)
SELECT p.dt, p.pay_amount, COALESCE(r.refund_amount, 0), p.pay_amount - COALESCE(r.refund_amount, 0), p.dt
FROM dws_pay_di p
LEFT JOIN (SELECT to_date(succeeded_at) AS dt, SUM(amount) AS refund_amount
           FROM dwd_refund_di WHERE status = 'SUCCEEDED' GROUP BY to_date(succeeded_at)) r
ON p.dt = r.dt
WHERE p.dt >= date_sub('${run_date}', 3);
```

### 不同情况

| 情况 | 输入 | 预期 |
| --- | --- | --- |
| 正常 | 11-25 有一笔 r1 | 11-25 分区 `refund_amount=10000` |
| 事件重放 | 从昨天的 offset 重放 `refund_events` | 去重后金额不变 |
| 晚到超过 3 天 | 11-30 才收到 11-25 的事件 | 不进日常重算，由补数任务重跑 11-25 |

## 各仓库改动

| 仓库 | 改什么 | 出现在 |
| --- | --- | --- |
| `idl` | 新增 `CreateRefund`、`QueryRefund` 的消息定义和 `refund_events` 的 schema | 用例一 · payment-service |
| `web` | 订单详情页加勾选退款和退款列表 | 用例一 |
| `order-api` | 新增退款受理接口；消费 `refund_events`；`GET /orders/{id}` 返回 `refunds` | 用例一 · order-api |
| `payment-service` | 新增退款单、状态机、回调接口和补偿查询 | 用例一、用例二 |
| `finance-etl` | 新增 `dwd_refund_di`，改 `ads_net_revenue_di` 的计算 | 用例三 |
| `channel-gateway` | 不改，联调时开测试渠道 | 用例一 |

## 接口

| 接口 | 调用方 → 提供方 | 状态 | 新增或改动 | 示例见 |
| --- | --- | --- | --- | --- |
| `POST /orders/{id}/refunds` | web → order-api | 增 | 按商品行发起退款，必带 `Idempotency-Key` | 用例一 · order-api |
| `CreateRefund` | order-api → payment-service | 增 | 建退款单并调渠道 | 用例一 · payment-service |
| `POST /callbacks/refund` | channel-gateway → payment-service | 增 | 渠道退款结果回调 | 用例一、用例二 |
| `refund_events` | payment-service → order-api、finance-etl | 增 | 退款状态变化事件 | 用例一 · payment-service |
| `GET /orders/{id}` | web → order-api | 改 | 增加可选字段 `refunded_amount`、`refunds` | 用例一 · order-api |
| `ChannelRefund` | payment-service → channel-gateway | 复用 | 不变 | 用例一 |
| `QueryRefund` | payment-service → channel-gateway | 复用 | 不变 | 用例二 |

字段定义在 `idl@<提交>:refund/v1/refund.proto` 和 `idl@<提交>:events/refund_events.avsc`，这里不另抄。

## 数据口径与不变量

| 项 | 本次约定 | 依据或验证 |
| --- | --- | --- |
| 时间口径 | 按 `succeeded_at` 的北京时间自然日归分区，不用回调到达时间 | `refund_events.avsc` 的 `succeeded_at` |
| 迟到数据 | 回调晚到 3 天内由日常任务重算；超过 3 天走补数 | 渠道回调延迟监控 P99 为 2 天 |
| 重放和补数 | 补数任务按日期覆盖写 `ads_net_revenue_di`；`refund_events` 可从任意 offset 重放 | `finance-etl` 的 `backfill_net_revenue` |
| 幂等 | 建单按 `(order_id, idem_key)` 唯一；事件按 `event_id` 去重；日报分区覆盖写 | 集成测试和重跑两次比对 |
| 上下游兼容 | `GET /orders/{id}` 新字段可选，旧版 `web` 忽略；`refund_events` 是新 Topic | 消费方只有 `order-api` 和 `finance-etl` |

不变量：

- 一个订单的已退金额加退款中金额不超过实付：由 `order-api` 单测 `test_refund_never_exceeds_paid` 检查。
- 同一个 `refund_no` 最多一条 `SUCCEEDED` 事件：由 `data-checks.sql` 的主键唯一校验检查 `dwd_refund_di`。
- 每天的 `refund_amount` 等于 `refund_order` 里当天成功的退款总额：由 `data-checks.sql` 的加总对账检查。

## 兼容与上线

依次发 `idl`、`payment-service`、`order-api`（退款入口在开关 `refund_partial` 后面）、`finance-etl`、`web`，最后打开开关。出问题时关 `refund_partial`，已受理的退款由 `payment-service` 继续走完。

联调：泳道 `test-refund`，`channel-gateway` 用测试渠道；准备订单 o1（两件商品）和一笔已整单退款的订单验证旧数据。

## 待决策

按商品行退还是按任意金额退：推荐按商品行，对账和商品状态清楚；代价是不能只退差价，差价补偿仍走客服。

## 风险

退款状态集中在 `payment-service`，以后加退运费、退差价都要改它的状态机。渠道回调延迟超过 3 天的比例上升时，要重看日报的重算窗口。
