# KChat

[English](README.md) · [AGENTS.md](AGENTS.md) · [网关路由配置](gateway/kchat.acl) · [服务编排拓扑](kact.kcl)

KChat 是一个 100% 自包含的纯 K 语言（`klang >= 0.8.3`）即时通讯平台，基于 **KBoot DDD 微服务**、**`kfik` 统一边缘网关**、**`kact` 本地编排** 与 **原生 Metal GPUI 桌面客户端（`kgpui`）** 构建。

附件、头像和通用文件默认写入 KFS 的 S3 兼容对象存储，服务端不会在未明确选择本地模式时静默落盘。

零 Rust / Go / Node 依赖，零 `vendor/` 拷贝，零跨仓相对路径。所有 K 包依赖均在 [`k.kcl`](k.kcl) 中声明并锁定于 [`k.lock`](k.lock)，直接从 GitHub（`kense-labs/*`）拉取。

## 01　技术架构

![KChat 技术架构](docs/kchat-architecture.png)

[查看矢量图](docs/kchat-architecture.svg)

全部外部 HTTP 与 WebSocket 流量统一经由 `kfik`（`127.0.0.1:9000`，[`gateway/kchat.acl`](gateway/kchat.acl)）进入。`kfik` 将客户端接口（`/kchat/v1/*`）、二进制 Protobuf3+XOR WebSocket（`/kchat/ws`、`/kchat/ws/bot`）、文件服务（`/kchat/files/*`）、节点导航（`/kchat/nav/*`）、服务端接口（`/kchat/api/*`）与管理接口（`/admin`、`/admin/api/*`）路由至后端四个 KBoot 服务（`kchat-connect`、`kchat-api`、`kchat-nav`、`kchat-admin`）。服务间内部调用（`/kchat/internal/*`）仅限本机回环 `:9003`，不通过 `kfik` 对外暴露。

## 管理后台

运行 `k task up` 后访问 [KChat 管理控制台](http://127.0.0.1:9000/admin)。网页与 CLI 均使用 `/admin/api/`，部署时只通过 HTTPS 开放管理路径。使用管理账号登录，刷新网页后需要重新登录。

在应用管理中创建应用或查看用户。顶部应用选择器用于切换用户、群组和敏感词的管理范围。搜索、排序和分页作用于接口返回的最近 100 条记录（敏感词为 200 条）。只有超级管理员可新增或停启管理账号，当前账号和内置账号不能被停用或删除。

超级管理员可在「系统 → 注册与登录」为当前应用设置访问策略。默认允许登录和直接注册。关闭登录会阻止新登录及首次注册，不会踢出已有会话。关闭注册时，已有用户仍可登录。策略不会影响后台管理账号。

开启审核后，钱包签名验证成功或服务端提交注册时会产生申请。通过后需重新登录或重试注册，批准本身不会创建账号或签发令牌。已在等待或已拒绝的申请不会因切换到直接注册而自动放行。审核列表优先展示待处理申请，最多 100 条。

钱包仍按应用和规范化后的以太坊地址匹配原有账号。后台仅接收签名和地址，不接收助记词或私钥。

首次启动前，从部署密钥注入 `KCHAT_ADMIN_INITIAL_PASSWORD` 以创建 `admin`。常规重启不覆盖已有密码。若需要轮换，使用相同的数据库配置和该环境变量执行 `./build/kchat-server reset-admin`，再同步更新部署密钥。请勿在命令行参数或版本库中填写密码。

## KChat 钱包

### 桌面端与 Android

使用至少 8 个字符的密码在本机创建或解锁 KChat 钱包。客户端在本地加密保存登录密钥（`key.v1`），并支持导出和导入加密备份文件（`.kcb`）。KChat 仅使用 KChat 钱包进行注册与登录。

### 网页钱包

1. 从 KChat 客户端发起钱包登录，仅批准本人发起的请求。
2. 设置至少 8 个字符的密码创建 KChat 钱包，或从加密 JSON 备份恢复已有钱包。
3. 妥善保存加密 JSON 备份并将密码分开保管，不要向任何人泄露私钥、助记词或备份密码。

此钱包用于身份授权，没有转账功能。私钥在浏览器内生成，加密后保存在当前站点的本地存储中。服务端无法重置钱包密码。客户端打开的授权页必须通过 HTTPS 提供，开发测试可使用回环地址。

`make build-server` 使用 `scripts/prepare_wallet.py` 校验 ethers 发行包，提取浏览器组件和许可证到 `build/wallet/`。离线构建可设置 `KCHAT_ETHERS_ARCHIVE` 指向已缓存的 `ethers-6.18.0.tgz`。部署时同时发布 `build/kchat-server` 和 `build/wallet/` 下的 `ethers.js`、`LICENSE.md`，从项目目录启动或挂载到 `/app/build/`。浏览器仅从本站加载经完整性校验的脚本。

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
- **接口路由**：`/kchat/ws`、`/kchat/ws/bot`、`/kchat/v1/*`、`/kchat/nav/*`、`/kchat/api/*`、`/admin`、`/admin/api/*`、`/kchat/files/*`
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
| `kchat-admin` | KChat 管理后台接口（`/admin`、`/admin/api/*`） | `:9004/health` |
| `kchat-gateway` | `kfik` 统一边缘网关，路由全部外部流量（`gateway/kchat.acl`） | `:9000/health` |

## 依赖声明（`k.kcl` / `k.lock`）

- `kgpui`（`kense-labs/kgpui`）、`gfx`（`kense-labs/k-gfx`）、`ui`（`kense-labs/k-ui`）— 纯 K Metal GPUI 桌面渲染框架与无头测试驱动
- `kboot_ddd`、`kboot_config`、`kboot_validation`、`kboot_http`、`kboot_orm`、`kboot_realtime`（`kense-labs/kboot-*`）— 纯 K DDD 基础原语、HTTP/1.1 Reactor、SQLite3 WAL ORM 与 WebSocket 运行时

## KChat CLI

用 `k task cli` 构建纯 K 命令行工具，用 `k task install-cli` 安装到 `~/.local/bin`。通过 `kchat schema` 查询命令和 JSON 输入结构。详见 [AI 与命令行使用指南](docs/kchat-cli.md)。

[Redis 缓存、K3s 部署与性能验证](docs/performance.zh-CN.md) · [KFS 文件存储](docs/kfs-storage.zh-CN.md)

完整测试使用 K 1.0.1-rc.1 的开发构建，需支持 `http::Loopback` 与 `provide`。K 0.9.3 无法解析相关测试。

## 快速开始

安装 `k`（`>= 0.8.3`）、`kact`、`kfik`、`make` 和 `python3`。

```sh
git clone git@github.com:kense-labs/kchat.git
cd kchat
k lock

# 校验 DDD 分层边界、KChat 品牌规范、kfik 路由配置及离线锁定类型检查
k task check

# 运行纯 K 单元测试、SQLite WAL 集成测试与无头 kgpui 界面测试
k task test

# 通过 kact 启动全部 KBoot 服务与 kfik 网关，并拉起 KChat 桌面客户端
k task dev

# 在实时 kact + kfik 环境下运行无头 Metal GPU 冒烟检查
k task dev -- --smoke

# 经由 kfik 网关（:9000）运行客户端及 CLI 端到端测试，再注入 SQLite 会话写入故障
k task e2e

# 运行 6 个 TLC 模型和 23 项反例，以及 3 项 SQL 证明和 9 个 Z3 变异
make check-models
```

## 会话验证

HTTP、导航和 WebSocket 鉴权都要求 SQLite 中存在匹配且有效的会话。旧版服务端签发的无会话 ID 令牌需要通过带签名的注册 API 重新签发。刷新成功后会话 ID 保持不变，旧令牌失效，原连接断开。重连时请使用新令牌。

运行 `k task e2e` 前，请保证本机 9000–9004 和 10358 端口空闲。测试通过 kact 启动独立服务栈，在 `build/` 下创建临时数据库。会话测试使用真实 SQLite 触发器拒绝写入，检查回滚后不会遗留新增用户、签发无效令牌或错误返回成功。

`make check-models` 需要 Z3、Java 和 TLC 工具包，必要时设置 `TLA2TOOLS_JAR`。轮换模型假定由一个连接服务事件循环公平处理待完成的刷新请求。Z3 验证鉴权、刷新和退出登录时选择数据库行的条件。修改三个受检函数后需重新审查 SQL 与参数绑定，运行集成测试，再更新 `scripts/check_session_guards.py` 中的源码摘要。

## 桌面客户端

登录页的默认网关和「恢复默认」均使用 `https://212.74.39.37`（端口 443，HTTPS 与桌面端 `wss://` 加密连接）。已有 `http://212.74.39.37` 会话升级后会自动无感切换至 HTTPS，无需重新登录。仍使用旧默认地址 `http://169.40.32.237:9000` 的用户需在新网关重新登录。客户端会清除旧的本地登录凭据，将旧网关的待发队列归档为 `outbox-retired.json`（重名时追加时间戳），不会自动转发。已配置的其他自定义网关及其会话保留。开发模式默认连接 `http://127.0.0.1:9000`，可用 `KCHAT_SERVER_URL` 指定登录页地址。

macOS 上运行 `make macos-app` 可生成带图标的本地客户端 `build/KChat.app`。应用包只包含客户端。连接本机服务前请运行 `k task up`，离线预览可运行 `open build/KChat.app --args --demo`。

在通讯录中按账号搜索并申请添加好友。「新的朋友」展示收到和发出的申请，只有接收方能确认。备注仅自己可见，并同步到单聊标题。删除好友会解除双方关系，保留聊天记录。

点击会话列表上方的加号，填写群名并勾选好友。单聊详情也可直接带上对方发起群聊。群聊详情支持邀请好友和查看公告，群主及管理员可发布公告。点击输入栏的 @ 选择群成员。

截图完成、粘贴图片、拖放文件或从文件夹选择文件时，附件会先进入当前会话的输入框。可继续写字、追加附件，也可以点每项的 × 移除。单个文件须非空且不超过 8 MiB，文件名最多 128 字节。每个会话最多 9 项，全部会话合计最多 32 项、64 MiB（含缩略图）。待发附件只保存在当前进程的内存中，切换聊天可保留，退出应用或注销会清除。

点「发送」或使用设置中的发送快捷键后，客户端按顺序发送附件，逐条收到服务器确认后再发送文字。发送时若改了文字，会保留新草稿供核对。失败时请先检查聊天记录，再重试未确认的部分。

新发图片在单聊和群聊中按比例显示，点击可查看原图。历史图片或缺少缩略图时仍可点击文件卡片。设置页可选择本地图片更换头像，居中裁剪后只上传最长边 144 像素的头像。点击图片或附件卡片，确认后保存到 `~/Downloads/KChat`。新附件按原消息的可见范围授权，转发会创建独立副本，撤回不会删除对方已保存的文件。

群成员列表标注群主和管理员。群主可以二次确认任免管理员，群主和管理员可以切换全员禁言。普通成员和管理员可在详情里二次确认退出群聊。删除会话仍保留群成员身份。

会话列表、通讯录、群详情和转发面板中的群头像最多展示九位群成员。未设置头像时显示名字首字。

点击聊天标题栏的放大镜或按 Cmd/Ctrl + F，可按内容、发送人、单聊备注或文件名查找当前会话，并按图片、文件或链接筛选。图片按日期排列，点击缩略图可定位原消息。先显示本地匹配，再自动查找有权查看的更早记录。点击「更多匹配记录」每次再取 30 条。打开较早的结果只读取附近最多 25 条消息，不会将中间的记录批量标为已读。按 ↑ 或 ↓ 选择结果，点击结果或按回车跳到原文，选择「返回搜索结果」或「回到最新」继续浏览。点击引用或置顶消息可定位原文，缺少原文时自动向前查找最多五页。点击消息气泡可复制文本或转发到最近会话、好友或已加入的群聊，选择目标后再确认。转发保留当前草稿，不携带原引用或提醒。客户端不提供语音或视频通话入口。

右键会话可置顶、设置免打扰、标为已读或未读，无需切换聊天。右键消息可打开操作菜单。群成员列表中点击头像可查看联系人或申请加好友，点击姓名可插入 @ 提醒。在群聊里也可以输入 @ 和部分名字，按 ↑ 或 ↓ 选择成员，回车插入，Esc 收起。在工作台中可以滚动浏览已加载的收藏，也可以取消收藏。

窗口在后台、查找聊天记录或上翻阅读时，收到新消息会保留未读数。回到最新消息后再发送已读回执。点击「新消息」可回到底部。

按 Cmd/Ctrl + K、点击左侧放大镜或左上角搜索框可打开搜索。「全部」还会搜索可见的消息正文和文件名，最多显示 50 个会话，每个会话显示最近的一条匹配。点击后可继续查看该会话的匹配记录。可按名称、备注或账号搜索已有会话、联系人和已加入的群聊。按 ↑ 或 ↓ 选择结果，回车打开所选项，未选择时打开首项。未读和置顶筛选只显示已有会话。点击消息气泡可展开回复、表态、收藏和置顶操作。按 Return 发送，Shift + Return 换行，Esc 关闭当前菜单或取消回复。点击文字可移动光标，按住 Shift 配合左右键可扩展选区。Cmd/Ctrl + A、C、X、V 分别用于全选、复制、剪切和粘贴。修改 @ 提醒中的名字后，原提醒对象会自动移除。

点击左下角菜单进入设置。在「个人信息」里编辑昵称、头像或退出登录，在「账号安全」里修改密码，在「通用」里切换深色模式、语言、动效和强调色。「快捷键」支持将发送改为 Cmd/Ctrl + Enter，此时 Enter 换行。外观、语言和发送快捷键保存在本机的 `~/.config/kchat/desktop.json`，重启后继续生效。

新版提示和「关于 KChat」使用相同的 Markdown 更新说明，支持标题、列表、引用、代码、加粗和链接。长说明可以滚动阅读，最多显示 8 KiB 的 UTF-8 文本。

### 截图与语音输入

点击输入栏剪刀旁的下拉箭头，或右键点击剪刀，选择「保留窗口截图」或「隐藏窗口截图」即可开始截图。剪刀和截图快捷键会沿用上次选择。首次截图时点击「继续」，按 macOS 提示授权。若此前拒绝过，请前往「系统设置 → 隐私与安全性 → 录屏与系统录音」启用 KChat，按系统提示重新打开应用。框选并标注后按 Enter 将截图放入当前会话的输入框，按 Esc 取消。复制、保存或贴图失败时会保留选区。

点击麦克风开始或结束输入，也可以按住 Fn 或 ⌘D（其他系统使用 Ctrl+D）说话，松开后转写。首次使用请按提示允许麦克风及相应的系统语音识别权限，授权后再次触发输入。按 Esc 取消录音或识别。开发版通过 `k task dev` 启动，macOS 将它与发行版分开授权。

| 设置 → 语音与音频 | 识别方式 |
| --- | --- |
| 自动 | 优先使用已安装的 whisper-cli 和所选模型，否则尝试系统识别。不会自动切换到云端。 |
| 系统内置 | 调用 macOS 的 Apple 语音识别服务，无需另下 Whisper 模型。 |
| 智谱 ASR | 录音发送至已配置的识别服务。请先在语言与翻译设置中配置密钥，或使用已有的 ASR 环境配置。 |

离线输入需要本地引擎和模型。在装有 Homebrew 的 Mac 上可执行 `brew install whisper.cpp` 后点击「重新检测」。自定义安装可将 `KCHAT_WHISPER_CLI` 设为可执行文件路径，重新启动后选择「自动」。下载 Tiny、Base 或 Small Q5 之一即可，文件通过大小和 SHA-256 校验后才可用。

运行 `k --locked --offline --debug voice_live.k` 可在临时目录测试下载中断、重试、完整性校验、截断检测和删除。此命令的编译依赖离线解析，测试本身需要联网下载约 74 MiB 的 Tiny 模型。

### KCode 工作页面

左侧 ActivityBar 的**工作（Work）**入口直接打开内嵌在 KChat 中的 100% 纯 K **KCode 极简对话优先智能体指挥台**（严格遵循 `domain / infrastructure / application / interfaces` DDD 四层架构）：

- **与 KChat 原生融合的界面体验与并发池**：左侧边栏紧贴 ActivityBar，复用 KChat 原生可拖动调宽分割线（`st.sidebar_width`）并支持一键折叠/展开（`◧`），沿用 KChat 熟悉的搜索+新建顶栏与「全部 / 运行中 / 归档」过滤条；右侧主区域保持 KChat 聊天界面风格（47dp 标题栏支持内联重命名、目标模式 Token 预算进度、对话分支 `Fork`、双栏分屏、实时 `/` 快捷命令与 `$` 战术技能补全、KChat 风格输入框），学习成本极低。支持最多 **6 个会话并发运行**与后台未读/审批/排队角标。
- **完整覆盖 KCode 7 大设置页（`⚙`）**：**通用设置**（⌘/Ctrl+Enter 发送、紧凑模式、Esc 停止、退出保持后台、Git 署名、通知/音效、自定义 Worktrees 目录）、**智能体与引擎**（本地 CLI 探测与重检、原生子智能体、代码模式、严格 KCode MCP、默认权限/推理强度/K-First 与自定义 CLI）、**7 岗位编排**（`O/B/R/M/S/I/D`，经 `k verify` 54/54 形式化证明）、**13 战术技能**、**MCP 服务**（内置 `klang` / Linear / Notion / Sentry / Supabase / Cloudflare / Vercel / Stripe 及自定义 Stdio/HTTP 服务，自动生成 `--mcp-config` 挂载）、**项目与工作树**以及**已归档对话**管理。
- **深度双向 Agent 能力**：纯 K 多线程安全 POSIX 管道驱动（`posix_spawnp` + `pipe` + `poll`）直连本地 **Claude Code** 双向协议（`--input-format stream-json` + `--permission-prompt-tool stdio`，支持实时**交互审批卡片**批准/拒绝、运行中实时**插话纠偏**、优雅中断与 `--resume` 多轮续聊）；同时实测打通 **Codex CLI**（`codex exec --json` + `codex exec resume` + 自动排队续发）、**OpenCode** 及自定义 CLI，支持本地原子持久化（`~/.kcode/kchat-workbench.json`）。
- **按需展开右侧检查器抽屉（默认收起，不喧宾夺主）**：点击右上角 `◫ 检查器` 或底部快捷入口，在对话旁按需滑出：
  - **变更与工作树**：`git status` 一键暂存/取消暂存、彩色统一 Diff、提交历史，以及结构化 Git Worktree 新建/切换工作区/移除；
  - **文件与搜索**：目录浏览、`rg`/`grep` 全文代码检索、带行号语法高亮查看与原子保存编辑；
  - **真实交互式 POSIX PTY 终端**：`openpty` + `posix_spawnp` + `__ioctl(TIOCSWINSZ)` 真实伪终端，ANSI 清洗、持久化 Shell 状态、Ctrl-C 中断与一键重启；
  - **K 工具链与 `k lsp`**：自动探测 `k` 与 `k lsp`，一键非阻塞运行 `k check`、`k verify --solver builtin --stats`、`k test`、`k build` 和 `k format`。
- **设置页（`⚙`）— 7 岗位编排与 13 战术技能**：4 层 7 岗位特种指挥编排拓扑（`O/B/R/M/S/I/D`，经 `k verify` 42/42 形式化证明）、13 个内置战术技能（亦可在输入框左侧 `+` 随时呼出）及自定义 CLI/模型配置。
