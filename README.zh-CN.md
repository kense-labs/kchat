# KChat

[English](README.md) · [AGENTS.md](AGENTS.md) · [网关路由配置](gateway/kchat.acl) · [服务编排拓扑](kact.kcl)

KChat 是一个 100% 自包含的纯 K 语言（`klang >= 0.9.3`）即时通讯平台，基于 **KBoot DDD 微服务**、**`kfik` 统一边缘网关**、**`kact` 本地编排** 与 **原生 Metal GPUI 桌面客户端（`kgpui`）** 构建。

附件、头像和通用文件默认写入 KFS 的 S3 兼容对象存储，服务端不会在未明确选择本地模式时静默落盘。

零 Rust / Go / Node 依赖，零 `vendor/` 拷贝，零跨仓相对路径。所有 K 包依赖均在 [`k.kcl`](k.kcl) 中声明并锁定于 [`k.lock`](k.lock)，直接从 GitHub（`kense-labs/*`）拉取。

## 桌面工作区

在 macOS 上点击左侧叠层图标或按 ⌘4 直接打开工作主页。可以先写消息，再通过侧栏的 **添加项目** 选择受信任的目录，确认后发送。通过左侧列表和顶部标签切换对话，在 **偏好设置 → 工作区** 调整默认智能体和发送快捷键。KChat 不导入 KWork 的项目、会话、配置或凭据。新对话的会话 ID、草稿和正文以明文保存在本机。

KUI 和 KGPUI 桌面工作区提供四个 UTF-8 编辑标签页（每个文件最大 1 MiB）、项目和目录搜索、重命名、文件复制、系统回收站、Markdown 和 Notebook 源码预览、双终端、Git 和 Codex / Claude CLI 面板。macOS 使用 zsh，Linux 使用 bash。Linux 已验证进程适配层。Android 只保留聊天。

保存前会比对磁盘原文，切换项目前需保存更改并停止工作区进程。Agent 仅在用户操作时运行，CLI 可能将提示词和项目上下文发送给配置的服务商。详见[工作区操作与迁移清单](docs/workspace.zh-CN.md)。

发送 `/plugin <plugin_id>` 可以调用已注册的聊天插件。仅指定的插件接收命令，并遵循应用和会话的启用设置。消息卡片只显示标题。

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

## 用已登录的手机登录桌面版

1. 在桌面版选择「扫码登录」。用手机拍下自己电脑上的二维码，保留完整的白色边框。
2. 在已登录的手机上打开 KChat，从聊天列表点「＋ → 扫一扫 → 从相册选择二维码图片」。支持 PNG 和基线 JPEG，文件不超过 20 MiB。
3. 核对设备名称、服务器地址和两端的六位核对码。一致时点「确认登录」。二维码两分钟后过期，可以在电脑上点「刷新二维码」重试。

请勿确认他人发送的登录二维码。手机会拒绝服务器地址不匹配的二维码。桌面版获得独立会话，可在手机的登录设备列表中单独下线。

自建服务请将 `KCHAT_PUBLIC_URL` 设为两端实际使用的公开地址，协议、主机和端口都要一致。请先升级服务端，再升级客户端。

## KChat 钱包

### 桌面端与 Android

使用至少 8 个字符的密码在本机创建或解锁 KChat 钱包。客户端在本地加密保存登录密钥（`key.v1`）。桌面端可在解锁页或「设置 → 安全与设备」导出 `.kcb` 备份，每次导出都会在 `~/Downloads/KChat` 下创建新目录。在登录页点「从 .kcb 备份恢复」，粘贴文件路径（macOS 和 Windows 也可选取文件），输入原钱包密码。恢复后请解锁登录。

恢复备份时请使用原服务器地址和相同的客户端平台。例如 Android 备份无法用于桌面端。恢复操作不能覆盖已有钱包。网页钱包单独使用 JSON 备份。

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
- 服务端默认使用 `app_key = "kchat"`。客户端只需配置服务器地址。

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

[优化计划与验收](docs/acceptance.zh-CN.md) · [离线推送](docs/offline-push.zh-CN.md)

完整测试需要支持原生合约证明、 `http::Loopback` 与 `provide`。K 0.9.3 无法解析相关测试。

## 快速开始

安装 `k`（`>= 0.9.3`）、`kact`、`kfik`、`make` 和 `python3`。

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

# 运行 9 个 TLC 模型和 35 项反例，以及 3 项 SQL 证明和 9 个 Z3 变异
make check-models
make check-proofs
make release-check
```

## 会话验证

HTTP、导航和 WebSocket 鉴权都要求 SQLite 中存在匹配且有效的会话。旧版服务端签发的无会话 ID 令牌需要通过带签名的注册 API 重新签发。刷新成功后会话 ID 保持不变，旧令牌失效，原连接断开。重连时请使用新令牌。

运行 `k task e2e` 前，请保证本机 9000–9005 和 10358 端口空闲。测试通过 kact 启动独立服务栈，在 `build/` 下创建临时数据库。会话测试使用真实 SQLite 触发器拒绝写入，检查回滚后不会遗留新增用户、签发无效令牌或错误返回成功。

`make check-models` 需要 Z3、Java 和 TLC 工具包，必要时设置 `TLA2TOOLS_JAR`。轮换模型假定由一个连接服务事件循环公平处理待完成的刷新请求。Z3 验证鉴权、刷新和退出登录时选择数据库行的条件。修改三个受检函数后需重新审查 SQL 与参数绑定，运行集成测试，再更新 `scripts/check_session_guards.py` 中的源码摘要。

## 桌面客户端

登录页的默认网关和「恢复默认」均使用 `https://212.74.39.37`（端口 443，HTTPS 与桌面端 `wss://` 加密连接）。已有 `http://212.74.39.37` 会话升级后会自动无感切换至 HTTPS，无需重新登录。仍使用旧默认地址 `http://169.40.32.237:9000` 的用户需在新网关重新登录。客户端会清除旧的本地登录凭据，将旧网关的待发队列归档为 `outbox-retired.json`（重名时追加时间戳），不会自动转发。已配置的其他自定义网关及其会话保留。开发模式默认连接 `http://127.0.0.1:9000`，可用 `KCHAT_SERVER_URL` 指定登录页地址。

在 macOS 13.3 或更高版本上运行 `make macos-app`，可生成带图标的本地客户端 `build/KChat.app`。应用包只包含客户端。连接本机服务前请运行 `k task up`，离线预览可运行 `open build/KChat.app --args --demo`。

在通讯录中按账号搜索并申请添加好友。「新的朋友」展示收到和发出的申请，只有接收方能确认。备注仅自己可见，并同步到单聊标题。删除好友会解除双方关系，保留聊天记录。

点击会话列表上方的加号，填写群名并勾选好友。单聊详情也可直接带上对方发起群聊。群聊详情支持邀请好友和查看公告，群主及管理员可发布公告。点击输入栏的 @ 选择群成员。

截图完成、粘贴图片、拖放文件或从文件夹选择文件时，附件会先进入当前会话的输入框。可继续写字、追加附件，也可以点每项的 × 移除。单个文件须非空且不超过 50 MiB，文件名最多 128 字节。每个会话最多 9 项，全部会话合计最多 32 项、64 MiB（含缩略图）。待发附件只保存在内存中，切换聊天时会保留并提示。若仍有待发附件，桌面端在退出应用、退出登录或更新重启前会请你确认是否丢弃。

桌面端和 CLI 仅在服务器、应用和账号都相同时共用文字草稿。未登录时，CLI 按服务器单独保存草稿。无法确定所属账号的旧版草稿保留在原 `drafts.json` 中，不会自动导入。桌面端确认退出登录后，会清除该账号在本机的待发文本、草稿和待发附件。

点「发送」或使用设置中的发送快捷键后，客户端按顺序发送附件，逐条收到服务器确认后再发送文字。发送时若改了文字，会保留新草稿供核对。失败时请先检查聊天记录，再重试未确认的部分。

新发图片在单聊和群聊中按比例显示，点击可查看原图。历史图片或缺少缩略图时仍可点击文件卡片。设置页可选择本地图片更换头像，居中裁剪后只上传最长边 144 像素的头像。点击图片或附件卡片，确认后保存到 `~/Downloads/KChat`。新附件按原消息的可见范围授权，转发会创建独立副本，撤回不会删除对方已保存的文件。

群成员列表标注群主和管理员。群主可以二次确认任免管理员，群主和管理员可以切换全员禁言。普通成员和管理员可在详情里二次确认退出群聊。删除会话仍保留群成员身份。

会话列表、通讯录、群详情和转发面板中的群头像最多展示九位群成员。未设置头像时显示名字首字。

点击聊天标题栏的放大镜或按 Cmd/Ctrl + F，可按内容、发送人、单聊备注或文件名查找当前会话，并按图片、文件或链接筛选。图片按日期排列，点击缩略图可定位原消息。先显示本地匹配，再自动查找有权查看的更早记录。点击「更多匹配记录」每次再取 30 条。打开较早的结果只读取附近最多 25 条消息，不会将中间的记录批量标为已读。按 ↑ 或 ↓ 选择结果，点击结果或按回车跳到原文，选择「返回搜索结果」或「回到最新」继续浏览。点击引用或置顶消息可定位原文，缺少原文时自动向前查找最多五页。点击消息气泡可复制文本或转发到最近会话、好友或已加入的群聊，选择目标后再确认。转发保留当前草稿，不携带原引用或提醒。客户端不提供语音或视频通话入口。

右键会话可置顶、设置免打扰、标为已读或未读，无需切换聊天。右键消息可打开操作菜单。群成员列表中点击头像可查看联系人或申请加好友，点击姓名可插入 @ 提醒。在群聊里也可以输入 @ 和部分名字，按 ↑ 或 ↓ 选择成员，回车插入，Esc 收起。

窗口在后台、查找聊天记录或上翻阅读时，收到新消息会保留未读数。回到最新消息后再发送已读回执。点击「新消息」可回到底部。

按 Cmd/Ctrl + K、点击左侧放大镜或左上角搜索框可打开搜索。「全部」还会搜索可见的消息正文和文件名，最多显示 50 个会话，每个会话显示最近的一条匹配。点击后可继续查看该会话的匹配记录。可按名称、备注或账号搜索已有会话、联系人和已加入的群聊。按 ↑ 或 ↓ 选择结果，回车打开所选项，未选择时打开首项。未读和置顶筛选只显示已有会话。点击消息气泡可展开回复、表态、收藏和置顶操作。按 Return 发送，Shift + Return 换行，Esc 关闭当前菜单或取消回复。点击文字可移动光标，按住 Shift 配合左右键可扩展选区。Cmd/Ctrl + A、C、X、V 分别用于全选、复制、剪切和粘贴。修改 @ 提醒中的名字后，原提醒对象会自动移除。

点击左下角菜单进入设置。在「账号与资料」里编辑昵称、头像，在「安全与设备」里查看会话、注销设备或退出登录。深色模式、动效和强调色在「外观」中调整，语言在「语言与翻译」中选择。「快捷键」支持将发送改为 Cmd/Ctrl + Enter，此时 Enter 换行。外观、语言和发送快捷键保存在本机的 `~/.config/kchat/desktop.json`，重启后继续生效。登录期间，桌面端会自动重试失败的设置同步，直到服务器确认最新更改或本次会话结束。

新版提示和「关于 KChat」使用相同的 Markdown 更新说明，支持标题、列表、引用、代码、加粗和链接。长说明可以滚动阅读，最多显示 8 KiB 的 UTF-8 文本。

### 截图与语音输入

点击输入栏剪刀旁的下拉箭头，或右键点击剪刀，选择「保留窗口截图」或「隐藏窗口截图」即可开始截图。剪刀和截图快捷键会沿用上次选择。首次截图时点击「继续」，按 macOS 提示授权。若此前拒绝过，请前往「系统设置 → 隐私与安全性 → 录屏与系统录音」启用 KChat，按系统提示重新打开应用。框选并标注后按 Enter 将截图放入当前会话的输入框，按 Esc 取消。复制、保存或贴图失败时会保留选区。

点击发送键左边的圆形声波图标，右侧出现录音条。点击绿色上箭头只发送这条语音，点击叉号取消。也可按住声波图标说话，在线时松开发送，上滑至波形变红后松开取消，滑回可继续录制。原有文字和附件留在草稿里。离线或录满 60 秒自动停止时也会保留为草稿。短于 0.6 秒的录音会丢弃。

长按空白输入区可听写，松开后文字进入草稿。也可点击剪刀右侧的麦克风开始或结束听写。首次使用时允许麦克风访问，再次点击开始。按 Esc 取消录音或转写。打开聊天记录或切换会话会取消当前识别。开发版通过 `k task dev` 启动，macOS 将它与发行版分开授权。

| 设置 → 语音与音频 | 识别方式 |
| --- | --- |
| KASR（默认） | 使用随应用提供的普通话模型在本机转写。无需安装其他模型、连接网络或配置密钥。 |
| 系统内置 | 仅在 macOS 上可用。需另外允许系统语音识别权限。 |
| 智谱 ASR | 仅在主动选择并配置服务后将录音发送至云端。 |

移动端长按录音后滑到转文字区域，使用同一套 KASR 在本机处理录音。识别结果进入当前会话草稿。自动翻译是单独的设置，启用后可能将文字发送给翻译服务。

### 构建语音资源

从源码构建需要 `kense-labs/kasr` 私有仓库的读取权限。先按锁文件准备依赖。把已获授权的普通话权重路径设为 `KCHAT_KASR_MODEL`，或放到 `build/kasr/zh.tzf`。运行 `make stage-kasr` 检查文件大小和 SHA-256。桌面客户端、CLI、Android 和 iOS 的打包目标会自动执行校验并包含该文件。终端用户无需单独安装。模型和录音不随源码提交。

用 `KASR_PUBLIC_WAV` 指向普通话测试样本。运行 `make test-dictation` 检查真实转写、静音和会话隔离，运行 `make test-desktop-dictation` 用虚拟麦克风检查窗口点击、取消与草稿写入。
