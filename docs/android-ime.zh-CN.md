# Android 聊天输入回归

## 重复字符

输入法可能先提交 `he`，再用 `setComposingRegion(0, 2)` 重新选中它，组合成 `hel` 并提交 `hello`。若一直追加，输入框会显示 `hehello`。KMobile 维护当前输入连接的可编辑缓冲区，按 Android 的 UTF-16 偏移找出被重新选中的后缀。KChat 只在该后缀与当前草稿的 UTF-8 字节完全相同时把它移回组合区。独立的两次 `commitText("a")` 必须保留为 `aa`。

发送和切换输入框会使旧候选词失效。KMOB 帧的标志位 8 只在需要重置输入上下文且键盘仍有焦点时发出一次。Android 宿主调用 `restartInput`，避免连续发送时把上一条消息的末尾带入新的候选词。需要同时使用支持该标志位和 IME 事件 7 的 KMobile 构建器。

## 回归步骤

1. 在简体中文的离线预览中打开 Bob，使用软键盘逐字输入 `hello aa`。发送后保持键盘打开，再输入 `hello`。检查输入框、候选栏和两条气泡。第二次输入的词不应带上第一条消息的 `aa`。
2. 使用 KMobile 的 `tests/android-ime` 探针运行默认场景。核对英文纠错、连续相同按键、中文组词、重复结束组合、两种表情删除和快速提交。检查输入框增长及其底部与系统键盘顶部的相对位置。
3. 单独运行 `-e messages true`。核对英波混输发送、编辑、搜索回应、置顶和取消删除。再运行 `-e links true`，核对 Android 收到的 URI。
4. 在本仓库运行 `k verify --locked --offline mobile_main.k --solver builtin --stats`，检查 `mobile_input::can_reopen`。运行 `k test --build --locked --offline --debug --timeout 900 mobile_test.k`，检查后缀匹配、重新组合、帧标志、键盘避让和重连退避。

原生契约覆盖后缀长度和状态条件。Android 输入法回调次序、具体字符、候选词及设备字体需要系统测试。当前仅支持重开末尾组合区，任意中间选区仍需单独实现。离线预览不会发送到真实会话。服务端回归使用 KAct 和 KFik 的 `k task e2e`，真机网络切换仍需独立验证。

## Android 弱网与已读回执回归

在专用的、已启动的 ARM64 Android 模拟器上，从 KChat 项目目录执行。使用初始网络配置，移动数据开启，飞行模式关闭，模拟器延迟为零。脚本会临时关闭模拟器 Wi-Fi、添加延迟并切换飞行模式。测试只选择模拟器。不要与同端口的 KAct 服务或其他网络测试并行。

```sh
K="$PWD/../klang/build/k" scripts/android-network-live.sh
```

脚本使用 ANDROID_HOME 下的 SDK 和 NDK 27.2.12479018，也可通过 ANDROID_NDK_HOME 指定 NDK。它在独立的临时数据库启动 KAct 与 KFik，编译纯 K 的 `android_live.k` 为 Android 原生程序。两个临时测试账号通过本地网关登录，使用同一套非阻塞 WebSocket、聊天状态、重连及离线发件箱代码。脚本检查飞行模式下到宿主网关的路由确实不可达。检查结果写入 `build/android-live/result.log`，成功标记为 `android_live: PASS`。

| 检查范围 | 通过条件 |
| --- | --- |
| Android 网络 | 延迟设为 150–250 毫秒，断网后进入离线状态。恢复网络后自动投递，手动重连时拒绝重复拨号 |
| 消息一致性 | 收件人只有一条消息，内容与消息 ID 和发件人一致。新草稿保留，过期翻译不能覆盖新草稿 |
| KAct 双端回执 | `k task e2e` 验证列表、后台、遮挡和历史浏览期间的服务端未读数及发送方已读数。回到底部后只提交一次 |
| 手机列表与转发 | `mobile_test.k` 验证一次收到 55 条消息后的锚点位置，以及会话重排时转发对象保持不变 |
| APK 操作 | KMobile 的 `-e messages true` 用例验证取消转给 Bob 后改选群聊，最终群聊显示相同的消息正文 |

网络程序不会驱动 Activity。APK 回归使用离线预览。上述用例均不需要已登录的个人账号。它们尚未覆盖真机后台进程被系统回收、跨运营商网络切换及第三方键盘的全部行为。
