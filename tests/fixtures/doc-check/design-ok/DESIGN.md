# 下单页显示预计送达时间

下单页在提交前显示预计送达时间，配送服务超时时照常下单、不显示这一行。改动涉及 `web`、`order-api` 和 `delivery-service` 三个仓库。

## 背景

下单页现在只显示金额，用户需要预计送达时间来决定是否下单。配送服务已经能算这个时间，订单接口还没有调用它。

## 目标

- 下单页在提交前显示预计送达时间。
- 不做：不改配送服务的计算逻辑。

验收标准：

- 当正常下单时，下单页应该显示预计送达时间，判定方式是接口返回 `estimated_delivery_at` 非空，由真实联调验证。
- 当配送服务超时时，下单应该成功且不返回该字段，判定方式是下单接口返回成功，由集成测试验证。

## 方案概览

![架构图](diagrams/architecture.svg)

`order-api` 到 `delivery-service` 的调用是这次新加的。样本是用户 u1 下的订单 o1。

## 用例一：下单时显示送达时间

用户 u1 在下单页点提交。

![主流程时序图](diagrams/sequence.svg)

使用示例：

```bash
curl -X POST /orders -d '{"user_id": "u1", "items": ["sku-1"]}'
```

```text
{"order_id": "o1", "estimated_delivery_at": "2026-11-24T18:30:00+08:00"}
```

### order-api：查送达时间并透传

```python
eta = delivery.QueryEta(order, timeout_ms=80)
resp = CreateOrderResp(order_id=order.id)
if eta is not None:
    resp.estimated_delivery_at = eta
return resp
```

```text
请求
POST /orders {"user_id": "u1", "items": ["sku-1"]}

响应
{"order_id": "o1", "estimated_delivery_at": "2026-11-24T18:30:00+08:00"}
```

### 不同情况

| 情况 | 请求或输入 | 响应或结果 |
| --- | --- | --- |
| 正常 | 用户 u1 下单 | 返回订单号和送达时间 |
| 配送服务超时 | `QueryEta` 超过 80 毫秒 | `{"order_id": "o1"}`，不带送达时间 |

## 各仓库改动

| 仓库 | 改什么 | 出现在 |
| --- | --- | --- |
| `order-api` | 下单时调用 `QueryEta` 并透传结果 | 用例一 · order-api |
| `delivery-service` | 新增 `QueryEta` 接口 | 用例一 · order-api |
| `web` | 有送达时间时显示 | 用例一 |

## 接口

| 接口 | 调用方 → 提供方 | 新增或改动 | 示例见 |
| --- | --- | --- | --- |
| `POST /orders` | web → order-api | 返回可选的送达时间 | 用例一 · order-api |
| `QueryEta` | order-api → delivery-service | 新接口 | 用例一 · order-api |
| `CreateOrderResp` | order-api → web | 增加送达时间 | 用例一 · order-api |

## 数据口径与不变量

只有上下游兼容一行要写：订单消息多了可选字段 `estimated_delivery_at`，统计任务按字段名解析，遇到新字段不报错。

不变量：

- 送达时间为空时下单照常成功：由 `order-api` 的单测 `test_create_order_without_eta` 检查。

## 兼容与上线

`estimated_delivery_at` 是可为空的字段，旧前端忽略它。依次部署 `delivery-service`、`order-api` 和 `web`，出问题时关掉 `order-api` 的调用开关。
