# KChat 缓存与性能验证

## 服务端

PostgreSQL 是生产数据库。登录、令牌撤销、封禁、会话和消息可见性检查始终由服务端执行。Redis 仅在验证当前身份后缓存好友列表、好友申请、未搜索的群列表、应用列表。群搜索、聊天正文、附件和凭据不进入这个缓存。

每次读先查询组织的目录版本。键包含类型以及对组织、当前用户、版本的摘要，值包含键与响应正文的校验摘要。这个摘要用于检测内容损坏和错放，Redis 必须处于可信网络内。超过 1 MiB 的值不缓存。有效期为 120 秒，写操作不依赖 TTL 保证一致性。

用户资料、好友、申请、群、群成员和应用的目录变更通过触发器在写入事务中更新版本。回滚保留旧版本。即使 Redis 离线或旧请求延迟回填，下一次读取也会选择已提交的新版本。群公告、禁言等非目录字段不引发刷新。版本粒度为组织，同组织内频繁写目录会降低命中率并增加版本行的写入竞争。数据库恢复到旧备份或同一实例切换数据库时，使用新的缓存前缀。

Redis 认证、连接或读写失败时回源数据库。一个连接上的认证和单次操作共用超时预算，故障后退避 250 毫秒至 8 秒。缓存故障不影响主服务的健康检查。若进程启动时无法解析地址或安装触发器，修复配置或权限后需要重启 connect。

| 变量 | 行为 |
| --- | --- |
| `KCHAT_REDIS_HOST` | 缺省关闭缓存。建议使用固定地址，域名仅在启动时解析 |
| `KCHAT_REDIS_PORT` | 默认 6379，单节点示例使用 16389 |
| `KCHAT_REDIS_PASSWORD` | 部署时从 Secret 读取 |
| `KCHAT_REDIS_PREFIX` | 默认 `kchat:`，不同环境使用独立前缀 |
| `KCHAT_REDIS_TIMEOUT_MS` | 1 到 250 毫秒，默认 25 毫秒，单节点示例使用 15 毫秒 |

### 单节点 K3s

`deploy/k3s/redis.yaml` 用于 KChat 与 Redis 共享同一节点且启用 hostNetwork 的部署。仅监听回环地址，不创建公网 Service。内存上限 96 MiB，使用 allkeys-lru，关闭持久化。密码使用 32 个随机字节编码成十六进制，通过 Kubernetes Secret 同时注入两个部署。以下命令在已有 kchat 命名空间执行，已有 Secret 时复用。

```bash
set -euo pipefail
if ! kubectl -n kchat get secret kchat-redis >/dev/null 2>&1; then
  openssl rand -hex 32 | tr -d '\n' | kubectl -n kchat create secret generic kchat-redis --from-file=password=/dev/stdin
fi
kubectl apply -f deploy/k3s/redis.yaml
kubectl -n kchat rollout status deploy/kchat-redis
kubectl -n kchat exec deploy/kchat-redis -- redis-cli -p 16389 ping
```

先备份 PostgreSQL 和当前部署，确认新服务端已包含缓存代码。生产使用 PostgreSQL 16，安装角色需拥有目录表和建表、函数、触发器权限，其他写角色需有版本表的读写权限。以下补丁会重启服务，单副本有短暂中断。将相同环境变量配置保留在实际部署文件中。

```bash
kubectl -n kchat patch deploy kchat --type strategic --patch-file deploy/k3s/redis.patch.yaml
kubectl -n kchat rollout status deploy/kchat
kubectl -n kchat logs deploy/kchat | grep 'Redis directory cache configured'
kubectl -n kchat exec deploy/kchat-redis -- redis-cli -p 16389 info stats | grep keyspace
```

用已登录的测试账号重复运行 `kchat applications list`，检查返回值相同，观察 keyspace_hits 增长。若需回滚，恢复已备份的 Deployment 或运行 `kubectl -n kchat rollout undo deploy/kchat` 并确认五个健康检查。版本表和触发器可保留。无需清库。

### 复现

在装有 K、kact、kfik、Redis 和 PostgreSQL 16 的开发机执行。完整应用栈使用独立 SQLite 文件与临时 Redis，另行对临时 PostgreSQL 执行目录回归。端口 9000 到 9004 需要空闲。测试不会使用生产账号。

```bash
export K="$(command -v k)"
export K_BIN="$K"
k task check
k task test
make check-models
KCHAT_TEST_POSTGRES=1 KCHAT_TEST_STACK=1 make test-redis
KCHAT_REQUIRE_LIVE=1 k task dev -- --smoke
for entry in server_main.k main.k redis_client_test.k redis_directory_test.k server_perf_test.k perf_render_test.k perf_state_test.k async_net_test.k ui_test.k e2e_live.k; do
  k verify "$entry" --locked --offline --solver builtin --stats --timeout 30000
done
```

Redis 回归覆盖跨组织与跨用户隔离、损坏或错放的值、事务提交与回滚、掉线期间写入、超时退避、恢复重连、PostgreSQL 整表清空后的重新命中。完整栈还检查 Redis 的 SET 与命中计数均有增长。

## 本机测量

以下为开发机样本，计时范围限于对应函数。数据库测试不含公网、客户端启动与登录时间。

| PostgreSQL 16 操作 | 优化前或直接查询 | 优化后或缓存命中 |
| --- | ---: | ---: |
| 500 名好友 | 9.09 ms | 0.17 ms |
| 100 个群 | 4.73 ms | 0.12 ms |
| 100 条单聊历史 | 16.29 ms | 1.17 ms |
| 100 条群聊历史 | 24.32 ms | 5.28 ms |
| 100 条同步消息 | 24.67 ms | 5.92 ms |
| 100 个会话预览 | 46.82 ms | 4.44 ms |

目录取预热后 25 次读取的平均值，命中耗时含数据库版本查询与摘要校验。后四项由逐条补查改为按页批量查询，基线为 1d6230f，取三轮交叉测试中每轮 25 次平均值的中位数。SQLite 小数据集或机器负载高时，Redis 可能慢于直接查询，开发环境默认关闭。

桌面端按需重绘，缩略图最多并发 4 项，每帧先处理最多 2 项已完成或超时的旧请求。在线状态按每批最多 32 个账号订阅，1001 个账号需要 32 次请求，名单未变则跳过。Retina 2× 真实字体的 5 轮交叉测试中，输入从 19.39 降至 15.82 ms，表情面板从 23.81 降至 20.51 ms，历史弹窗从 37.28 降至 31.50 ms。无字体的 40 会话与 60 条富文本测试从 5.33 升至 5.55 ms/帧。测试已校验实际渲染的消息数量。

在相同 Mac 上，演示窗口启动 4 秒后每秒采样一次，共 12 次。进程 CPU 占用中位数由 8.5% 降到 5.2%，该短样本只反映空闲场景。Metal 冒烟测试完成 68 个画面和 RGBA 回读。

## 内置证明与回归记录

2026-12-26，使用 `k v1.0.1-rc.1-18-gc5224674-dirty (runtime 9e606fd4b61c)`。逐个入口执行 `k verify <entry.k> --locked --offline --solver builtin --stats --timeout 30000 --no-cache`。各入口的依赖可重叠。以下每项的反例、空洞证明、过弱规格、未知、失败和缓存复用均为 0。

| 入口 | 函数 | 证明义务 | 编译器证明 | 内置 SMT | 外部函数假设 |
|---|---:|---:|---:|---:|---:|
| `main.k` | 2736 | 5600 | 5497 | 103 | 366 |
| `server_main.k` | 1071 | 3022 | 2991 | 31 | 93 |
| `redis_client_test.k` | 17 | 42 | 33 | 9 | 13 |
| `redis_directory_test.k` | 886 | 538 | 522 | 16 | 54 |
| `server_perf_test.k` | 967 | 596 | 570 | 26 | 51 |
| `perf_render_test.k` | 1341 | 88 | 77 | 11 | 2 |
| `perf_state_test.k` | 511 | 157 | 96 | 61 | 4 |
| `async_net_test.k` | 262 | 668 | 640 | 28 | 73 |
| `ui_test.k` | 2559 | 4546 | 4451 | 95 | 112 |
| `e2e_live.k` | 2495 | 4675 | 4585 | 90 | 94 |
| `cli_main.k` | 822 | 1248 | 1139 | 109 | 83 |
| `cli_gateway_test.k` | 682 | 987 | 878 | 109 | 73 |
| `cli_live.k` | 736 | 1257 | 1148 | 109 | 70 |
| `session_live.k` | 932 | 643 | 631 | 12 | 58 |
| `voice_live.k` | 75 | 82 | 67 | 15 | 45 |
| `update_e2e.k` | 262 | 741 | 713 | 28 | 79 |

核对了生产代码中的证明条目。缓存的使用条件、载荷大小、有效期、超时和退避共 14 项内置 SMT 证明，分页边界、消息发送者判定和迭代推进共 11 项。桌面端验证了媒体缓冲区偏移、响应长度、超时、输入动画的时间分段、回复分类、在线状态订阅批次、会话排序和附件容量。

外部函数、数据库触发器的实际执行、缓存一致性、渲染性能和线程交错无法由这些逐函数合约单独保证。补充检查包括 12 项 Z3 等价与变异测试、29 项 TLC 状态空间及故障测试、独立的 Redis 与双数据库回归、队列压力测试、经 kact 与 kfik 运行的 75 阶段端到端测试、CLI 和会话测试。完整栈记录到 44 次 Redis SET 和 9 次命中。
