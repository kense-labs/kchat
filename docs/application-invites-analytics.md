# KChat 应用邀请与产品分析设计

## 目标

应用邀请用于把一个应用安全地加入工作区或组织。产品分析用于衡量邀请漏斗、激活、留存、功能使用和服务质量。两者分开建模，邀请令牌和分析事件不会进入聊天消息或通讯录数据。

## 邀请生命周期

`pending → opened → accepted` 是正常路径。邀请也可以进入 `expired` 或 `revoked`。接受动作必须重新完成会话认证，并检查工作区、角色和应用状态。

邀请记录保存 `invite_id`、`app_key`、`workspace_id`、`inviter_id`、角色、目标用户或邮箱、令牌哈希、有效期、最大使用次数、已使用次数、幂等键以及审计时间。数据库只保存令牌哈希。原始令牌只在创建时返回一次，并通过 HTTPS 深链或 Universal Link 传递。

## 用户流程

1. 管理员在应用详情中选择邀请对象和角色。
2. 创建页展示角色权限、有效期、使用次数和隐私提示。
3. 创建成功后只展示一次邀请链接，并提供复制和系统分享。
4. 受邀者先看到应用名称、发布方、权限摘要和有效期，再选择接受或拒绝。
5. 接受后进入应用授权页，完成最小权限授权并显示结果。
6. 管理员可以查看状态、撤销邀请和重新生成链接，已撤销令牌立即失效。

需要限速、幂等创建、角色白名单、通用错误文案、防止邮箱和用户枚举、审计日志以及工作区级邀请开关。邀请不能绕过封禁、组织边界或应用禁用状态。

## 接口

客户端接口使用以下资源

| 方法 | 路径 | 用途 |
| --- | --- | --- |
| POST | `/kchat/v1/applications/invites` | 创建邀请 |
| GET | `/kchat/v1/applications/invites` | 分页查看邀请 |
| POST | `/kchat/v1/applications/invites/{id}/accept` | 接受邀请 |
| POST | `/kchat/v1/applications/invites/{id}/revoke` | 撤销邀请 |
| GET | `/kchat/v1/applications/invites/{id}/preview` | 返回非敏感预览 |

创建和接受都支持 `Idempotency-Key`。列表接口使用游标分页，预览接口不泄露目标邮箱、令牌哈希或内部用户标识。

## 分析模型

分析事件使用版本化白名单字段。核心字段包含 `event_id`、`app_key`、匿名主体标识、会话哈希、事件名称、事件版本、发生时间、同意状态和有限属性。原始事件通过事务 outbox 异步写入分析存储，Redis 只保存短期计数器和限时去重键。

首批事件包括 `invite.created`、`invite.opened`、`invite.accepted`、`invite.revoked`、`app.activated`、`app.feature_used`、`api.request` 和 `api.error`。事件属性只允许预先定义的枚举、数量和时长，不记录消息正文、通讯录、令牌、原始 IP 或完整用户代理。

首批指标包括邀请发送数、打开率、接受率、接受耗时中位数、激活率、DAU、WAU、留存 cohort、功能使用次数、API p50、p95、错误率和按版本分布。控制台默认聚合到组织级别，用户级明细只授予 `analytics.read`，导出结果脱敏。

## 隐私和保留

用户和组织都可以退出产品分析。原始事件保留 90 天，日聚合保留 13 个月。所有查询按组织隔离，导出带审计记录。分析查询永远不能读取聊天正文或联系人关系表。

## DDD 落点

`ApplicationInvite` 和 `AnalyticsEvent` 放在 domain。创建、接受、撤销和分析查询放在 application。PostgreSQL 仓储、Redis TTL 计数器和事务 outbox 放在 infrastructure。HTTP 路由、深链预览和管理控制台放在 interfaces。邀请状态、令牌一次性使用、幂等、计数边界和保留策略写入 K 合约，并用真实 kact、kfik、PostgreSQL、Redis 端到端验证。
