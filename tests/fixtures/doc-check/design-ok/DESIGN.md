# 下单页显示预计送达时间

下单页在提交前显示预计送达时间，配送服务超时时照常下单、不显示这一行。改动涉及 `web`、`order-api` 和 `delivery-service` 三个仓库。

## 背景

下单页现在只显示金额，用户需要预计送达时间来决定是否下单。配送服务已经能算这个时间，订单接口还没有调用它。

![现状调用链](diagrams/architecture.svg)

| 仓库 | 职责 | 本次角色 | 实际部署版本 | 启动和测试 |
| --- | --- | --- | --- | --- |
| `web` | 下单页 | 改 | `5.12.3` | `npm test` |
| `order-api` | 订单接口 | 改 | `3.4.1` | `go test ./...` |
| `delivery-service` | 配送时间计算 | 改 | `2.0.7` | `go test ./...` |

规模：下单接口峰值 1200 QPS，来源是订单接口监控大盘。

## 目标

- 下单页在提交前显示预计送达时间。
- 不做：不改配送服务的计算逻辑。

验收标准：

- 当正常下单时，下单页应该显示预计送达时间，判定方式是接口返回 `estimated_delivery_at` 非空，由真实联调验证。
- 当配送服务超时时，下单应该成功且不返回该字段，判定方式是下单接口返回成功，由集成测试验证。

## 方案设计

### 总览

![架构图](diagrams/architecture.svg)

`order-api` 到 `delivery-service` 的调用是这次新加的。样本是用户 u1 下的订单 o1。

### 关键场景

只有一个场景，覆盖目标里的两条验收。

#### 用户下单时看到送达时间

用户 u1 在下单页点提交。

![主流程时序图](diagrams/sequence.svg)

使用示例：

```bash
curl -X POST 'https://order-test.example/orders' -H 'Content-Type: application/json' -d '{"user_id": "u1", "items": ["sku-1"]}'
```

```jsonc
{"order_id": "o1", "estimated_delivery_at": "2026-11-24T18:30:00+08:00"}
```

分支与异常：

| 在哪一步 | 条件 | 系统怎么处理 |
| --- | --- | --- |
| `order-api` | `QueryEta` 超过 80 毫秒 | 返回 `{"order_id": "o1"}`，不带送达时间 |

### 各仓库改动

按下单的调用顺序排。

#### delivery-service

新增 `QueryEta`，按订单的地址和商品算送达时间。

- `QueryEta`【增】：新接口，返回 `estimated_delivery_at`。

```text
请求  QueryEta {"order_id": "o1"}
响应  {"estimated_delivery_at": "2026-11-24T18:30:00+08:00"}
```

#### order-api

下单时调用 `QueryEta`，有结果就放进响应，超时就不带。

- `POST /orders`【改】：返回可选的 `estimated_delivery_at`。
- `CreateOrderResp`【改】：增加送达时间字段。

```python
eta = delivery.QueryEta(order, timeout_ms=80)
resp = CreateOrderResp(order_id=order.id)
if eta is not None:
    resp.estimated_delivery_at = eta
```

#### web

响应里有送达时间时显示一行「预计 18:30 前送达」。

```text
POST /orders 响应带 estimated_delivery_at 时显示，不带时不显示
```

### 数据口径与不变量

只有上下游兼容一行要写：订单消息多了可选字段 `estimated_delivery_at`，统计任务按字段名解析，遇到新字段不报错。

### 上线与兼容

| 切片 | 完成时能看到什么 | 仓库 | 验收标准和命令 |
| --- | --- | --- | --- |
| 下单返回送达时间 | 测试环境下单接口带回送达时间 | `delivery-service`、`order-api` | 正常下单那条 |
| 页面展示 | 下单页显示送达时间 | `web` | 正常下单那条 |
| 超时兼容 | 配送服务超时照常下单 | `order-api` | 配送服务超时那条 |

`estimated_delivery_at` 是可为空的字段，旧前端忽略它。依次部署 `delivery-service`、`order-api` 和 `web`，出问题时关掉 `order-api` 的调用开关。

## 开发进展

阶段：开发中。下一步：做页面展示。

| 仓库 | 做什么 | 切片 | MR/PR | 状态 |
| --- | --- | --- | --- | --- |
| `delivery-service` | 新增 QueryEta | 下单返回送达时间 | [delivery-service!12](https://code.example.com/delivery-service/merge_requests/12) | 已合入 |
| `order-api` | 下单时透传送达时间 | 下单返回送达时间 | [order-api!34](https://code.example.com/order-api/merge_requests/34) | 评审中 |
| `web` | 显示送达时间 | 页面展示 | `feat/eta` | 未开始 |

## 联调进展

| 验收标准 | 切片 | 结果 | 证据 |
| --- | --- | --- | --- |
| 正常下单显示送达时间 | 下单返回送达时间 | 通过 | 请求 ID `req-1a2b`，已验证返回非空 |
| 配送服务超时照常下单 | 下单返回送达时间 | 未验证 | 测试环境还没有超时注入 |
| 旧前端忽略新字段 | 下单返回送达时间 | 通过 | 旧版 `web` 下单成功 |

## Todo

- [ ] 测试环境加超时注入。负责：自己，卡在环境权限。
