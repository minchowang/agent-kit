# 订单部分退款（虚构示例）

> 这是演示 dev-design 写法的虚构方案。仓库、接口、表和数字都是编的，不对应任何真实系统。

用户可以只退订单里的部分商品，退款结果实时回到订单详情，财务日报按退款成功时间扣减净收入。改动涉及 `idl`、`web`、`order-api`、`payment-service` 和 `finance-etl` 五个仓库，以后端为主。

## 背景

现在只能整单退款，入口在客服后台。用户只想退一件商品时要找客服，财务日报也只认整单退款。

![现状调用链](diagrams/current.svg)

整单退款的入口在 [order-api internal/refund/full.go 第 40 行](https://code.example.com/order-api/blob/a1b2c3d/internal/refund/full.go#L40)，日报只读支付表，见 [finance-etl jobs/net_revenue.sql 第 12 行](https://code.example.com/finance-etl/blob/e4f5a6b/jobs/net_revenue.sql#L12)；两条路径都用测试环境日志确认过。

| 仓库 | 职责 | 本次角色 | 实际部署版本 | 启动和测试 |
| --- | --- | --- | --- | --- |
| `idl` | 接口和事件定义 | 改 | `2.8.0` | `make gen` |
| `web` | 订单详情页 | 改 | `5.12.3` | `pnpm test` |
| `order-api` | 订单和整单退款 | 改 | `3.4.1` | `go test ./...` |
| `payment-service` | 支付单 | 改 | `1.19.0` | `go test ./...` |
| `finance-etl` | 财务日报 | 改 | `0.33.2` | `make test` |
| `channel-gateway` | 对接支付渠道 | 只联调 | `4.2.0` | 不涉及 |

规模：退款日均 2 万笔、峰值 30 QPS，`dws_pay_di` 单分区 4 GB，来源是订单监控大盘和表元数据。

| 业界叫法 | 含义 | 对应这次的哪部分 | 先例 |
| --- | --- | --- | --- |
| 幂等键（Idempotency Key） | 调用方给每次请求带一个唯一键，服务端按键去重 | 退款受理和建单 | [Stripe 幂等请求](https://docs.stripe.com/api/idempotent_requests) |
| 事务外发（Transactional Outbox） | 业务数据和待发事件在同一个事务里写，再异步投递 | 退款状态变化发 `refund_events` | [microservices.io](https://microservices.io/patterns/data/transactional-outbox.html) |
| 迟到数据和水位线（Late Data、Watermark） | 按事件时间统计时，允许晚到多久、晚到的怎么补 | 日报按退款成功时间归分区 | [Flink 时间概念](https://nightlies.apache.org/flink/flink-docs-stable/docs/concepts/time/) |

## 目标

- 用户在订单详情页按商品行发起部分退款，结果自动回到页面。
- 财务日报的净收入扣减部分退款。
- 不做：不改整单退款的客服入口，不支持退运费。

验收标准：

- 当订单 o1 实付 300 元、用户退其中 100 元的一件商品时，订单详情应该显示一条成功的退款，判定方式是 `GET /orders/o1` 返回 `refunded_amount=10000`，由真实联调验证。
- 当同一个 `Idempotency-Key` 重复提交，包括第一笔还在处理中时，应该返回同一笔退款且只调一次渠道，判定方式是返回的 `refund_no` 相同、`refund_order` 只有一行，由集成测试 `TestCreateRefundIdempotent` 验证。
- 当再退一件已退或退款中的商品时，应该返回 409 且不调渠道，判定方式是返回码 `LINE_ALREADY_REFUNDED` 和渠道调用日志，由单测 `TestRefundRejectsRefundedLine` 验证。
- 当渠道回调重复或晚到 2 天时，日报应该只计一次且落在退款成功那天，判定方式是 `ads_net_revenue_di` 和 `refund_order` 对账差为 0，由数据校验验证。
- 当渠道 24 小时没有回调时，退款应该被主动查询并推进到终态，判定方式是退款单状态和 `QueryRefund` 调用日志，由集成测试 `TestReconcileQueriesStaleRefund` 验证。

## 方案设计

### 总览

![架构图](diagrams/architecture.svg)

黄框是改动的仓库。退款状态只由 `payment-service` 维护，其他仓库通过 `refund_events` 同步；`channel-gateway` 不改，联调时开测试渠道。

样本数据，金额单位都是分：

```json
{
  "order": {"order_id": "o1", "user_id": "u1", "paid_amount": 30000,
            "items": [{"line_id": "l1", "sku": "cup", "amount": 10000},
                      {"line_id": "l2", "sku": "pot", "amount": 20000}]},
  "refund": {"refund_no": "r1", "line_ids": ["l1"], "amount": 10000, "idem_key": "7f3c"}
}
```

### 关键场景

三个场景覆盖目标里的五条验收：主路径、回调异常和日报。每一跳的命令和代码看「各仓库改动」。

#### 用户退一件商品

用户 u1 在订单 o1 的详情页勾选杯子，点「申请退款」。

![退款主流程](diagrams/refund-sequence.svg)

使用示例：

```text
订单详情页 → 勾选「杯子 100.00」→ 申请退款
页面立即显示「退款处理中」，约 1 分钟后变成「已退款 100.00」，订单实付 300.00、已退 100.00
经过的接口：POST /orders/{id}/refunds、CreateRefund、POST /callbacks/refund、GET /orders/{id}
```

分支与异常：

| 在哪一步 | 条件 | 系统怎么处理 |
| --- | --- | --- |
| `order-api` | 同一个 `Idempotency-Key: 7f3c` 再提交，第一笔还在处理中 | 先按幂等键查到 `r1` 直接返回，不再校验金额，渠道只调一次 |
| `order-api` | 再退已退或退款中的 l1 | 409 `LINE_ALREADY_REFUNDED`，不调渠道 |
| `order-api` | 两个请求同时退 l2 | 行锁串行，第二笔 409 `LINE_ALREADY_REFUNDED` |
| `order-api` | `CreateRefund` 超时 | 预留的退款中金额保留，返回 503；页面用同一个幂等键重试；30 分钟仍没建单的预留由 `order-api` 定时释放 |
| `payment-service` | `ChannelRefund` 返回 `INSUFFICIENT_BALANCE` | 退款单 `FAILED` 并发事件，`order-api` 消费后释放退款中金额，页面显示「退款失败」 |

#### 渠道回调重复或晚到

渠道对 r1 回调两次、晚到两天，或者一直不回调。

![回调与补偿](diagrams/callback-sequence.svg)

使用示例：

```text
渠道回调两次 → refund_order.r1 仍是一行 SUCCEEDED，refund_events 里只有一条 r1-SUCCEEDED
11-27 才收到 finish_time=11-25 的回调 → 11-28 03:00 的日报重算后，11-25 分区 refund_amount=10000
```

分支与异常：

| 在哪一步 | 条件 | 系统怎么处理 |
| --- | --- | --- |
| `payment-service` | 同一个 r1 成功回调两次 | 第二次状态推进不成功，回 OK，不再发事件 |
| `payment-service` | 回调验签失败 | 回 401，不推进状态，告警 |
| `finance-etl` | 回调晚到超过 3 天 | 不在日常重算窗口里，由补数任务按日期重跑 |
| `payment-service` | 24 小时没有回调 | 定时任务调 `QueryRefund`，结果按回调同样处理；查询也失败则 72 小时后告警 |

#### 财务日报扣减退款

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

分支与异常：

| 在哪一步 | 条件 | 系统怎么处理 |
| --- | --- | --- |
| `finance-etl` | 从昨天的 offset 重放 `refund_events` | 按 `event_id` 去重，金额不变 |
| `finance-etl` | 某天只有退款、没有支付 | 照样产出这一天，`pay_amount=0`，`net_amount` 为负 |

### 各仓库改动

按退款主路径的调用顺序排，`idl` 放在最后。

#### web

订单详情页加勾选退款；提交后轮询订单详情，直到退款结束。重试时沿用同一个幂等键。

```ts
// 示意：web/src/pages/order/RefundPanel.tsx
const idemKey = useMemo(() => crypto.randomUUID(), [orderId, picked]);
await api.post(`/orders/${orderId}/refunds`, { line_ids: picked }, { headers: { "Idempotency-Key": idemKey } });
await pollUntil(() => api.get(`/orders/${orderId}`), o => o.refunds.every(r => r.status !== "PROCESSING"));
```

#### order-api

收到页面的退款请求，先按幂等键查已有退款，再锁订单行校验，转给 `payment-service`；之后消费 `refund_events`，把退款中金额挪到已退或释放。

- `POST /orders/{id}/refunds`【增】：按商品行发起退款，请求头必带 `Idempotency-Key`。定义见 [openapi.yaml](https://code.example.com/order-api/blob/2b3c4d5/api/openapi.yaml#L210)。

```bash
curl -X POST 'https://order-test.example/orders/o1/refunds' \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $TOKEN" \
  -H 'Idempotency-Key: 7f3c' \
  -d '{"line_ids": ["l1"], "reason": "不想要了"}'
```

```jsonc
{"refund_no": "r1", "status": "PROCESSING", "amount": 10000}  // 202；行已退或退款中 409 LINE_ALREADY_REFUNDED；建单超时 503
```

```go
// 示意：order-api/internal/refund/partial.go
if r, ok := repo.FindRefundByIdemKey(ctx, orderID, idemKey); ok {
	return r, nil // 同键重试直接返回原单，不再校验
}
order, _ := repo.LockOrder(ctx, tx, orderID) // SELECT ... FOR UPDATE
if order.AnyLineRefundedOrRefunding(lineIDs) {
	return nil, ErrLineAlreadyRefunded // 409 LINE_ALREADY_REFUNDED
}
order.MarkRefunding(lineIDs, idemKey) // 记下幂等键和预留金额
```

入口开关在配置中心，默认关闭：

```yaml
# order-api 配置中心 refund.yaml
refund_partial:
  enabled: false        # 打开后才放行 POST /orders/{id}/refunds
  allow_users: ["u1"]   # 灰度名单，为空表示全量
```

- `GET /orders/{id}`【改】：响应增加可选字段 `refunded_amount`、`refunds`。定义见 [openapi.yaml](https://code.example.com/order-api/blob/2b3c4d5/api/openapi.yaml#L88)。

```bash
curl 'https://order-test.example/orders/o1' -H "Authorization: Bearer $TOKEN"
```

```jsonc
{"order_id": "o1", "paid_amount": 30000, "refunded_amount": 10000,
 "refunds": [{"refund_no": "r1", "line_ids": ["l1"], "amount": 10000, "status": "SUCCEEDED"}]}  // 旧版 web 忽略这两个字段
```

消费 `refund_events` 时按 `event_id` 去重：SUCCEEDED 把退款中金额挪到已退，FAILED 释放退款中金额。

#### payment-service

收到 `order-api` 的建单请求，调渠道退款，再按回调或补偿查询推进状态，状态变化通过 `refund_events` 发出去。内部拆成五个模块，三个入口都只通过 `refund/statemachine` 改状态。

![payment-service 内部](diagrams/payment-service-modules.svg)

#### payment-service/refund/api

对 `order-api` 提供建单接口，按 `(order_id, idem_key)` 唯一建单，已存在就返回原单。

- `CreateRefund`【增】：gRPC，建退款单并调渠道。定义见 [refund.proto](https://code.example.com/idl/blob/3a4b5c6/refund/v1/refund.proto#L12)。

```bash
grpcurl -plaintext \
  -d '{"order_id": "o1", "line_ids": ["l1"], "amount": 10000, "idem_key": "7f3c"}' \
  payment-service.test-refund:8888 refund.v1.RefundService/CreateRefund
```

```jsonc
{"refund_no": "r1", "status": "PROCESSING"}  // 同一个 idem_key 再调，返回同一个 r1
```

#### payment-service/refund/statemachine

唯一改退款状态的地方，状态只按下图走，推进用条件更新，推进不成功说明已被别的请求处理过。

- `ChannelRefund`【复用】：渠道已有的退款接口，不改。定义见 [channel.proto](https://code.example.com/channel-gateway/blob/9f0a1b2/api/channel.proto#L30)。

![退款状态](diagrams/refund-state.svg)

```sql
CREATE TABLE refund_order (
  refund_no   VARCHAR(32) PRIMARY KEY,
  order_id    VARCHAR(32) NOT NULL,
  idem_key    VARCHAR(64) NOT NULL,
  amount      BIGINT      NOT NULL,   -- 单位：分
  status      VARCHAR(16) NOT NULL,   -- PROCESSING、SUCCEEDED、FAILED
  UNIQUE KEY uk_order_idem (order_id, idem_key)
);
```

#### payment-service/refund/callback

收渠道回调，验签后交给状态机推进。回调走单独的域名，不和 `order-api` 共用。

- `POST /callbacks/refund`【增】：渠道退款结果回调。定义见 [callback.yaml](https://code.example.com/payment-service/blob/8d9e0f1/api/callback.yaml#L5)。

```bash
curl -X POST 'https://pay-callback-test.example/callbacks/refund' \
  -H 'Content-Type: application/json' \
  -H "X-Signature: $SIGNATURE" \
  -d '{"out_refund_no": "r1", "result": "SUCCESS", "finish_time": "2026-11-25T10:02:00+08:00"}'
```

```jsonc
{"code": "OK"}  // 重复回调也回 OK，不再发事件；验签失败回 401
```

#### payment-service/refund/reconcile

定时任务查超过 24 小时还是 `PROCESSING` 的退款，调渠道查询，结果按回调同样处理。

- `QueryRefund`【复用】：渠道已有的查询接口，不改。定义见 [channel.proto](https://code.example.com/channel-gateway/blob/9f0a1b2/api/channel.proto#L48)。

```yaml
# payment-service 配置中心 reconcile.yaml
reconcile:
  stale_after: 24h      # 超过这个时长还在 PROCESSING 才查
  alert_after: 72h      # 查询也拿不到结果时告警
  batch: 200
```

#### payment-service/refund/outbox

状态机改状态时在同一个事务里写一条待发事件，投递成功后标记已发，投递失败下次重试。

- `refund_events`【增】：退款状态变化事件，`order-api` 和 `finance-etl` 消费。定义见 [refund_events.avsc](https://code.example.com/idl/blob/3a4b5c6/events/refund_events.avsc#L1)。

```sql
CREATE TABLE refund_outbox (
  event_id    VARCHAR(64) PRIMARY KEY,  -- 例如 r1-SUCCEEDED，重复写入会冲突
  payload     JSON        NOT NULL,
  sent_at     DATETIME    NULL          -- 为空表示还没投递
);
```

```jsonc
{"event_id": "r1-SUCCEEDED", "refund_no": "r1", "order_id": "o1", "amount": 10000,
 "status": "SUCCEEDED", "succeeded_at": "2026-11-25T10:02:00+08:00"}  // status：SUCCEEDED、FAILED
```

#### finance-etl

消费 `refund_events`，按 `event_id` 去重写 `dwd_refund_di`，按 `succeeded_at` 的北京时间日期归分区。每天 03:00 覆盖写跑批日前三天的 `ads_net_revenue_di`，`run_date` 是跑批当天。

```sql
INSERT OVERWRITE TABLE ads_net_revenue_di PARTITION (dt)
SELECT COALESCE(p.pay_amount, 0),
       COALESCE(r.refund_amount, 0),
       COALESCE(p.pay_amount, 0) - COALESCE(r.refund_amount, 0),
       COALESCE(p.dt, r.dt) AS dt
FROM (SELECT dt, pay_amount FROM dws_pay_di
      WHERE dt BETWEEN date_sub('${run_date}', 3) AND date_sub('${run_date}', 1)) p
FULL OUTER JOIN (
      SELECT to_date(succeeded_at) AS dt, SUM(amount) AS refund_amount
      FROM dwd_refund_di
      WHERE status = 'SUCCEEDED'
        AND to_date(succeeded_at) BETWEEN date_sub('${run_date}', 3) AND date_sub('${run_date}', 1)
      GROUP BY to_date(succeeded_at)) r
ON p.dt = r.dt;
```

#### idl

新增退款接口和事件定义，`order-api`、`payment-service` 都从这里生成代码，上面各节链接的定义都在这个仓库。

```bash
make gen   # 生成 go/refund/v1 和 go/events，提交到各自仓库的 gen/ 目录
```

### 数据口径与不变量

| 项 | 本次约定 | 依据或验证 |
| --- | --- | --- |
| 时间口径 | 按 `succeeded_at` 的北京时间自然日归分区，不用回调到达时间 | `refund_events.avsc` 的 `succeeded_at` |
| 迟到数据 | 每天重算跑批日前三天，晚到 3 天内自动补上；更晚的走补数 | 渠道回调延迟监控 P99 为 2 天 |
| 重放和补数 | 补数任务按日期覆盖写 `ads_net_revenue_di`；`refund_events` 可从任意 offset 重放 | `finance-etl` 的 `backfill_net_revenue` |
| 幂等 | 受理和建单按 `(order_id, idem_key)`；`order-api` 和 `finance-etl` 消费事件都按 `event_id` 去重；日报分区覆盖写 | 集成测试和重跑两次比对 |
| 上下游兼容 | `GET /orders/{id}` 新字段可选，旧版 `web` 忽略；`refund_events` 是新 Topic | 消费方只有 `order-api` 和 `finance-etl` |

不变量：

- 一个订单的已退金额加退款中金额不超过实付，同一商品行最多退一次：由 `order-api` 单测 `TestRefundNeverExceedsPaid` 和 `TestRefundRejectsRefundedLine` 检查。
- 同一个 `refund_no` 最多一条 `SUCCEEDED` 事件：由 `data-checks.sql` 的主键唯一校验检查 `dwd_refund_di`。
- 每天的 `refund_amount` 等于 `refund_order` 里当天成功的退款总额：由 `data-checks.sql` 的加总对账检查。

### 上线与兼容

| 切片 | 完成时能看到什么 | 仓库 | 验收标准和命令 |
| --- | --- | --- | --- |
| 退款主路径 | 测试环境里退 l1 后，`GET /orders/o1` 显示退款成功 | `idl`、`payment-service`、`order-api` | 退一件商品、同键重复提交、再退已退的行；`go test ./...` 和 order-api 那一节的 curl |
| 回调和补偿 | 重复回调只发一条事件，24 小时无回调会主动查 | `payment-service` | 24 小时没有回调；回放两次回调 |
| 日报 | 晚到 2 天的退款落在退款成功那天，对账差为 0 | `finance-etl` | 回调重复或晚到 2 天；`data-checks.sql` |
| 页面 | 订单详情页能勾选退款、看到退款列表 | `web` | 退一件商品；页面走一遍 |

![合入顺序](diagrams/rollout.svg)

`refund_events` 是新 Topic，没有存量消费者，所以先上生产方 `payment-service`，再上消费方。`GET /orders/{id}` 的新字段可选，旧版 `web` 忽略。出问题时关 `refund_partial`，已受理的退款由 `payment-service` 继续走完。

联调：泳道 `test-refund`，`channel-gateway` 用测试渠道；准备订单 o1（两件商品）和一笔已整单退款的订单验证旧数据。

### 备选方案

本方案对应业界的幂等键加事务外发：Stripe 用请求头里的幂等键去重，这里改成数据库唯一键，因为退款单本来就要落库，不再另存一份请求记录。不选“`order-api` 直接调渠道”：那样退款状态会分散在两个仓库，回调和补偿都要两边改。按商品行退而不是按任意金额退，因为对账和商品状态清楚；差价补偿仍走客服。

## 风险

退款状态集中在 `payment-service`，以后加退运费、退差价都要改它的状态机。渠道回调晚到超过 3 天的比例上升时，要重看日报的重算窗口。

## 开发进展

阶段：联调中，退款主路径和日报通过，回调和补偿、页面还在开发。下一步：合入补偿查询后联调「24 小时没有回调」。

| 仓库 | 做什么 | 切片 | 依赖 | 验收命令 | MR/PR | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `idl` | 退款接口和事件定义 | 退款主路径 | 无依赖 | `make gen && make lint` | [idl!21](https://code.example.com/idl/merge_requests/21) | 已合入 |
| `payment-service` | 建单、状态机、回调、事件外发 | 退款主路径 | `idl` | `go test ./internal/refund/...` | [payment-service!87](https://code.example.com/payment-service/merge_requests/87) | 已合入 |
| `order-api` | 受理退款、消费事件 | 退款主路径 | `idl`、`payment-service` | `go test ./internal/refund/...` | [order-api!142](https://code.example.com/order-api/merge_requests/142) | 已合入 |
| `payment-service` | 补偿查询 | 回调和补偿 | 退款主路径 | `go test ./internal/refund/reconcile/...` | [payment-service!91](https://code.example.com/payment-service/merge_requests/91) | 评审中 |
| `finance-etl` | 日报扣减退款 | 日报 | `payment-service` 的事件 | `make test` | [finance-etl!33](https://code.example.com/finance-etl/merge_requests/33) | 已合入 |
| `web` | 勾选退款和退款列表 | 页面 | `order-api` | `pnpm test` | `feat/partial-refund`，基于 `main` | 开发中 |

## 联调进展

| 验收标准 | 切片 | 结果 | 证据 |
| --- | --- | --- | --- |
| 退 100 元的一件商品，订单详情显示成功 | 退款主路径 | 通过 | 请求 ID `req-9f1c`，`refunded_amount=10000` |
| 同一个幂等键重复提交只产生一笔 | 退款主路径 | 通过 | `TestCreateRefundIdempotent` |
| 再退已退或退款中的商品返回 409 | 退款主路径 | 通过 | `TestRefundRejectsRefundedLine` |
| 回调重复或晚到 2 天只计一次 | 日报 | 通过 | `data-checks.sql` 加总对账 `bad_rows=0` |
| 24 小时没有回调时主动查询 | 回调和补偿 | 未验证 | 补偿查询还在评审中 |

```text
$ curl -s https://order-test.example/orders/o1 -H "Authorization: Bearer $TOKEN" | jq '.refunded_amount, .refunds[0].status'
10000
"SUCCEEDED"
```

测试环境版本：泳道 `test-refund` 里部署的都是上表已合入的 MR，部署单见 [deploy-88213](https://code.example.com/deploy/88213)。代码评审结论见 `reviews/code-order-api.md` 和 `reviews/code-payment-service.md`。

## Todo

- [ ] 补偿查询合入后，联调「24 小时没有回调」那条验收。负责：自己，卡在 [payment-service!91](https://code.example.com/payment-service/merge_requests/91) 评审。
- [ ] 方案改动待你确认：`CreateRefund` 超时后改成由 `order-api` 自动重试一次，会改「用户退一件商品」的分支与异常和 order-api 那一节。负责：你；确认前 `order-api` 的重试改动暂停。
