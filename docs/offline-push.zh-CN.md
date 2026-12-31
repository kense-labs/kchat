# KChat 离线消息推送

## 启用与停用

推送默认关闭。未设置提供方时，聊天、历史同步和 WebSocket 仍可用。新设备注册返回 HTTP 503 和业务码 `18000`。用户仍可通过已登录的会话解绑设备。

部署时为 connect、api 和 broker 配置同一个 Firebase 项目。broker 需要读取短期 OAuth 访问令牌，其余进程只检查配置是否存在。以下示例只包含占位项目和文件路径。

```sh
export KCHAT_FCM_PROJECT_ID=your-firebase-project
export KCHAT_FCM_ACCESS_TOKEN_FILE=/run/secrets/kchat/fcm-access-token
```

1. 在 Firebase 项目中启用 Cloud Messaging API。为签发令牌的服务身份授予 `cloudmessaging.messages.create`，使用 `https://www.googleapis.com/auth/firebase.messaging` 范围。详见 [FCM HTTP v1 发送接口](https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages/send)。
2. 由部署平台或单独的凭据代理在令牌到期前刷新，并原子替换文件。文件只写入单个短期访问令牌，末尾可有换行。限制读取权限，不要将服务账号密钥、完整 JSON 或访问令牌提交到仓库。broker 每次请求前重新读取。参见 [FCM 授权指南](https://firebase.google.com/docs/cloud-messaging/send/v1-api)。
3. 确保 broker 可访问本机 connect 服务和 `https://fcm.googleapis.com`。所有服务共享数据库和内部通信配置。修改环境变量后重启服务。仅轮换令牌文件无需重启。
4. 客户端需要配套 Firebase 配置、设备注册令牌和通知授权。请先在隔离项目与测试设备上确认接收、前后台行为、消息去重和退出。
5. 停用时移除上述两项配置并重启。新消息不再入队，旧任务暂停。再次启用后，broker 会重新检查待投递消息及其会话。停用不会自动删除所有设备绑定。

## Android 客户端

默认 APK 不打包 Firebase 组件。推送版需要支持 `KMOBILE_FCM_CONFIG` 的 KMobile 构建器、与 `com.kense_labs.kchat` 匹配的 Android 客户端配置、已缓存的 Gradle 依赖和同一项目的服务端配置。文件保存在项目外部。客户端只读 Android 配置，服务端身份和 OAuth 令牌仅供投递进程使用。

```sh
KMOBILE_FCM_CONFIG=/path/to/test-project/google-services.json make android-apk
```

首次登录后，用户在通知设置选择「离线通知（FCM）」并授予系统通知权限。权限拒绝、缺少 Play 服务或暂时无法注册会有不同提示。切换账号、关闭开关或开启全局免打扰会阻止展示。验收时应分别检查应用在前台、后台、进程被回收、设备断网再恢复、令牌轮换和退出登录时的实际投递。使用专门的测试项目和设备。测试项目配置与服务端令牌不得提交到仓库。

Android 本地提醒和 FCM 读取同一个通知偏好。免打扰时不展示，关闭声音时使用独立静音通道，开启声音时使用常规通道。系统通知权限和通道设置仍然有效。点击通知只打开 KChat，进入应用后按当前登录身份同步消息。验收时需要在前台和后台分别切换这三种模式，并检查系统禁用通知后不会出现新提示。

当前只有 Android 接入客户端接收服务。iOS 本地提醒遵循声音设置，未接入 APNs 远程投递。

## 设备授权与数据范围

客户端携带 `x-kchat-app` 和当前登录会话的 `Authorization` 请求 `/kchat/v1/push-tokens`。POST 的 JSON 对象包含 `provider`、`platform`、`token` 三个字段。提供方为 `fcm`，平台接受 `android` 和 `ios`，令牌最长 4096 字节。DELETE 不需要请求体，解绑当前会话。成功返回业务码 0。POST 成功时还返回 `data.registrationId`，为 24 位 ASCII 字母数字，客户端在提交绑定前需再次核对账号、当前令牌与授权。未登录返回 401，无效参数返回 400。重复注册同一令牌保留原绑定，轮换或重新绑定会使原任务失效。同一应用下，一个设备令牌只分配给一个会话。

聊天消息、收件会话及推送任务在同一事务中提交。仅为已注册且有效的收件会话创建私聊和群聊未读任务。发送者、免打扰会话和系统通知被排除。broker 逐会话检查在线状态，另一个终端在线不会阻止当前离线设备接收。已读、已隐藏、已撤回、已退群、已解绑、已撤销或过期的会话会被过滤。退出或远程撤销无法撤回已经提交给提供方的通知。

FCM 收到目标设备令牌和数据消息。应用数据包含 `kind=message`、字符串 `notificationId`、`registrationId` 和 `audience`，不包含聊天正文、联系人、会话令牌或用户标识。分类依据每条原消息和收件人计算。私聊为 `direct`，群内提及本人或所有人为 `mention`，普通群消息为 `group`。开启「仅 @我」时保留前两类提醒。未读列表中其他消息的提及状态不会改变本条的分类。

Android 收到推送后只展示与本地已授权绑定匹配的通知。旧注册、缺少注册编号、未知分类均忽略。切换账号和令牌轮换会清除旧绑定。换版先更新服务端和 broker，再更新构建器与客户端。旧格式消息可能不会提示，正常同步仍可收到聊天记录。远程撤销与本地设备获知撤销之间存在时间差。

Android 按账号范围和通知 ID 保存最近 256 条 FCM 回执，重启后继续去重。关闭通知卡片不会删除回执。超过上限的旧 ID 再次到达可能重新提示。回执先于系统通知写入，权限变化或展示抛出异常时尝试回滚。若进程在两者之间退出，可能漏掉一次提醒。此机制只覆盖 FCM 重投，在线本地提醒使用独立的事件序号。

消息详情通过正常鉴权同步获取。数据库的 `push_tokens` 存放提供方要求的设备令牌，限制表和备份的访问。任务表不复制令牌或正文，只记录关联标识、尝试次数、时间、状态及简短错误类别。

## 重试和诊断

broker 独立于接收消息的进程，每批最多领取 4 条任务。每次领取增加一次尝试，租期 30 秒。进程中断后可重新领取，旧租约的应答不能覆盖新状态。全程最多领取 5 次。普通失败按 10、20、40、80 秒退避，429 从 60 秒开始。以秒表示的 `Retry-After` 可延长等待，最长一天。可参考 [FCM 错误码](https://firebase.google.com/docs/cloud-messaging/error-codes)。

| push_outbox.status | 含义 | 排查方向 |
| --- | --- | --- |
| 0 | 等待或重试 | 查看 next_attempt_ms 和 last_error |
| 1 | 正在投递 | 超过租期仍未继续时检查 broker 及数据库 |
| 2 | FCM 返回有效消息名称 | 若设备未展示，检查通知权限和客户端去重 |
| 3 | 永久失败或次数耗尽 | 检查项目、授权、令牌刷新和网络 |
| 4 | 条件不再满足 | 检查在线、会话、免打扰和已读状态 |

可按应用聚合查看积压，避免导出设备信息。

```sql
SELECT app_key, status, last_error, COUNT(*) AS jobs, MIN(next_attempt_ms) AS first_due_ms
FROM push_outbox
GROUP BY app_key, status, last_error
ORDER BY app_key, status
```

`http_401` 常见于令牌过期，`http_403` 需检查项目权限，`provider_unavailable` 需检查凭据文件、网络和响应格式，`recipient_unavailable` 需检查 connect 或数据库。FCM 明确返回 `UNREGISTERED` 时只清理对应的旧绑定。HTTP 400、403、404 属于终态错误。服务端不记录提供方响应正文。若 FCM 已接受请求但本地未收到确认，重试可能再次抵达设备。

## 验证边界

`make test-push` 在 SQLite 和 PostgreSQL 16 上分别启动真实网关和回环接收器。先用合成令牌运行客户端的异步注册和解绑，核对本机文件、数据库与待译草稿，再逐条校验 7 次投递请求的注册编号、通知 ID 和消息分类。另可在断网 Android 模拟器检查系统通知。需要 API 33 或更高版本、飞行模式、关闭 WLAN 和蜂窝数据、预缓存 Gradle 与 Firebase 依赖，以及支持绑定编号的 KMobile。仅选择没有安装过 KChat 的可丢弃模拟器。将下例编号替换为测试实例。

```sh
KCHAT_TEST_EMULATOR=emulator-5554 KCHAT_DISPOSABLE_EMULATOR=1 make test-android-alerts
```

脚本用临时测试配置离线构建，通过 Firebase SDK 的消息对象调用接收服务，读取 Android 通知栏和通道，验证授权、权限撤销与恢复、重启重投、旧绑定晚到、切换账号和群提醒过滤。结束时卸载本次安装的两个测试包。用例不会向 Google 注册设备，未测试实际唤醒、点击和播放声音。

`push_test.k` 使用临时 SQLite 和注入式 HTTP，覆盖事务回滚、会话失效、令牌轮换、退避、失联和过期应答。运行 `scripts/test_push_delivery.py` 需要预先构建服务端、钱包和 `build/push_live`。脚本在独立的 kact、kfik 服务与回环 HTTP 接收器上检查注册、解绑、多设备在线判断、重复发送、503 重试以及退出和远程撤销。设置 `KCHAT_PUSH_TEST_POSTGRES=1` 可追加 PostgreSQL 16 验证。

测试专用配置 `KCHAT_PUSH_TEST` 和 `KCHAT_FCM_TEST_PORT` 不应出现在部署环境中。测试接收器不接收真实 OAuth 凭据。这些测试不调用 Google 的线上发送服务，无法证明真实设备的权限、后台唤醒、厂商投递和通知展示行为。
