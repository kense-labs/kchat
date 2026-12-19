# KChat

[English](README.md) · [AGENTS.md](AGENTS.md) · [网关路由配置](gateway/kchat.acl) · [服务编排拓扑](kact.kcl)

KChat 是一个 100% 自包含的纯 K 语言（`klang >= 0.8.3`）即时通讯平台，基于 **KBoot DDD 微服务**、**`kfik` 统一边缘网关**、**`kact` 本地编排** 与 **原生 Metal GPUI 桌面客户端（`kgpui`）** 构建。

零 Rust / Go / Node 依赖，零 `vendor/` 拷贝，零跨仓相对路径。所有 K 包依赖均在 [`k.kcl`](k.kcl) 中声明并锁定于 [`k.lock`](k.lock)，直接从 GitHub（`kense-labs/*`）拉取。

## 01　技术架构

![KChat 技术架构](docs/kchat-architecture.png)

[查看矢量图](docs/kchat-architecture.svg)

全部外部 HTTP 与 WebSocket 流量统一经由 `kfik`（`127.0.0.1:9000`，[`gateway/kchat.acl`](gateway/kchat.acl)）进入。`kfik` 将客户端接口（`/kchat/v1/*`）、二进制 Protobuf3+XOR WebSocket（`/kchat/ws`、`/kchat/ws/bot`）、文件服务（`/kchat/files/*`）、节点导航（`/kchat/nav/*`）、服务端接口（`/kchat/api/*`）与管理接口（`/kchat/admin/*`）路由至后端四个 KBoot 服务（`kchat-connect`、`kchat-api`、`kchat-nav`、`kchat-admin`）。服务间内部调用（`/kchat/internal/*`）仅限本机回环 `:9003`，不通过 `kfik` 对外暴露。

## 02　KBoot DDD 分层边界

![KChat KBoot DDD 分层边界](docs/kchat-ddd-layers.png)

[查看矢量图](docs/kchat-ddd-layers.svg) · [架构图生成器](docs/tools/architecture.py)

服务端（`server/`）与桌面端（`src/`）均遵循严格向内依赖的四层 DDD 架构，由 [`scripts/check_layers.py`](scripts/check_layers.py) 自动校验层边界与 KChat 品牌规范：

| 分层 | 服务端（`server/`） | 客户端（`src/`） | 边界约束 |
| :--- | :--- | :--- | :--- |
| `domain/` | `types.k`、`protocol.k`、`json_codec.k`、`token.k` | `json_codec.k`、`protocol.k`、`message.k` | 纯领域不变量与编解码；**零 I/O、零 `kboot_http`、零 `kboot_orm`、零 `kgpui`** |
| `infrastructure/` | `id_gen.k`、`schema.k`、`chat_repo.k`、`ext_repo.k`、`ws_hub.k` | `api_client.k`、`ws_client.k` | SQLite3 WAL 持久化（`kboot_orm`）与网络传输（`net`、`http.client`、`kboot_realtime`）；仅依赖 `domain/` |
| `application/` | `auth_service.k`、`messaging_service.k` | `chat_state.k` | 用例编排与状态流转；仅依赖 `domain/` + `infrastructure/`；**零 `kboot_http` / `kgpui`** |
| `interfaces/` | `reactor.k`、`http_envelope.k`、`connect_gateway.k`、`api_gateway.k`、`nav_gateway.k`、`admin_gateway.k` | `theme.k`、`ui.k` | HTTP / WebSocket 网关适配（`kboot_http`）与原生 Metal 桌面界面（`kgpui`） |

## 03　KChat 协议规范与服务拓扑

- **统一网关入口**：`http://127.0.0.1:9000`（`ws://127.0.0.1:9000/kchat/ws`）
- **接口路由**：`/kchat/ws`、`/kchat/ws/bot`、`/kchat/v1/*`、`/kchat/nav/*`、`/kchat/api/*`、`/kchat/admin/*`、`/kchat/files/*`
- **请求头**：`x-kchat-app`、`x-kchat-token`、`Authorization`、`x-kchat-nonce`、`x-kchat-timestamp`、`x-kchat-signature`、`x-kchat-request-id`
- **传输协议与消息类型**：`protoId = "kchat1v1"`（Protobuf3 + 8 字节 XOR）；`kchat:text`、`kchat:img`、`kchat:file`、`kchat:recall`、`kchat:recallinfo`、`kchat:stream`、`kchat:online`
- **默认本地工作区**：`app_key = "kchat"`，`alias = "100001"`

| `kact` 资源 | 职责 | 端口 / 探针 |
| :--- | :--- | :--- |
| `kchat-server-build` | 离线锁定编译 `build/kchat-server` 并初始化 `./data/kchat.db` | 构建步骤 |
| `kchat-client-build` | 离线锁定编译纯 K 桌面端 `build/kchat` | 构建步骤 |
| `kchat-connect` | KChat WebSocket（`/kchat/ws`）、客户端接口（`/kchat/v1/*`）、文件服务（`/kchat/files/*`） | `:9003/health` |
| `kchat-api` | KChat 服务端接口（`/kchat/api/*`） | `:9001/health` |
| `kchat-nav` | KChat 接入导航服务（`/kchat/nav/*`） | `:9002/health` |
| `kchat-admin` | KChat 管理后台接口（`/kchat/admin/*`） | `:9004/health` |
| `kchat-gateway` | `kfik` 统一边缘网关，路由全部外部流量（`gateway/kchat.acl`） | `:9000/health` |

## 依赖声明（`k.kcl` / `k.lock`）

- `kgpui`（`kense-labs/kgpui`）、`gfx`（`kense-labs/k-gfx`）、`ui`（`kense-labs/k-ui`）— 纯 K Metal GPUI 桌面渲染框架与无头测试驱动
- `kboot_ddd`、`kboot_config`、`kboot_validation`、`kboot_http`、`kboot_orm`、`kboot_realtime`（`kense-labs/kboot-*`）— 纯 K DDD 基础原语、HTTP/1.1 Reactor、SQLite3 WAL ORM 与 WebSocket 运行时

## 快速开始

安装 `k`（`>= 0.8.3`）、`kact`、`kfik`、`make` 和 `python3`。

```sh
git clone git@github.com:kense-labs/kchat.git
cd kchat
k lock

# 校验 DDD 分层边界、KChat 品牌规范、kfik 路由配置及离线锁定类型检查
k task check

# 运行纯 K 单元测试与无头 kgpui 界面测试
k task test

# 通过 kact 启动全部 KBoot 服务与 kfik 网关，并拉起 KChat 桌面客户端
k task dev

# 在实时 kact + kfik 环境下运行无头 Metal GPU 冒烟检查
k task dev -- --smoke

# 经由 kfik 网关（:9000）运行 12 阶段全链路端到端测试
k task e2e
```
