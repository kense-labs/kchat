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

## 已登录 APK 与本地服务联测

在专用、未登录、简体中文的 Android 模拟器上安装同一版本的 KChat Debug APK 与 KMobile 的 `tests/android-ime` 测试 APK。先结束其他使用 9000 端口的本地服务和探针，再从 KChat 目录运行 `K=/path/to/k scripts/android-ui-live.sh`。脚本使用独立数据库和 adb reverse。测试结束后丢弃模拟器快照，避免下次使用已过期的测试会话。

探针通过登录页设置本机网关，拦截登录链接，由 `android_ui_live.k` 使用临时测试钱包完成本地登录。这个流程覆盖挑战签名、轮询与会话建立，不覆盖外部钱包应用。测试对端发送一条消息，APK 打开会话，重开英文组合区，发送 `hello aa`，追加 ` 你好` 后保存编辑。按逆序选中两条消息并点逐条转发。对端从历史记录核对四条正文、消息序号、发送人及首条已读计数。通过时 `build/android-ui-live/peer.log` 包含 `android_ui_live: PASS`。

逐条转发按会话时间线排队，最多 50 条。每条等待服务端确认后再处理下一条。超时、撤回或拒绝时停止队列并报告确认数量。确认超时不代表服务端未收到，请先检查目标会话。内置证明器检查数量、游标推进和超时边界。网络次序和实际发送内容由测试覆盖。

### 本次验证记录

使用 K `v0.9.5-1-g1a1df044-dirty`（runtime `25a5edaa6ce1`），对各入口分别运行 `k verify --locked --offline <入口> --solver builtin --stats`。各入口共用模块，统计不可相加。

| 入口 | 证明义务 | 编译器证明 | 内置 SMT | 外部函数假设 |
| --- | ---: | ---: | ---: | ---: |
| mobile_main.k | 3712 | 3411 | 301 | 107 |
| mobile_test.k | 2914 | 2586 | 328 | 85 |
| android_live.k | 1383 | 1146 | 237 | 38 |
| android_ui_live.k | 439 | 354 | 85 | 35 |
| e2e_live.k | 5205 | 4930 | 275 | 117 |
| main.k | 6916 | 6681 | 235 | 398 |

以上运行的 counterexamples、vacuous、weak_spec、unknown 和 failed 均为 0。生产代码检查了 `mobile_input::can_reopen` 与 `ordered_forward::valid_count`、`advance`、`expired` 的后置条件。游标推进前置条件还有运行时检查。证明未涵盖外部函数实现、网络活性或 Android 回调顺序。

Android 16 模拟器的 Gboard 实际按键场景中，先后使用聊天栏发送按钮和键盘发送键，气泡依次为 `hello aa` 和 `hello`。探针另行验证组合文本、表情删除和连续输入，输入框高度从 100 px 增至 215 px，底边位于 1486 px，系统键盘顶部位于 1517 px。具体数值随设备而变。

### 聊天记录与媒体

- 会话内的「＋ → 查聊天记录」和详情页的「查找聊天记录」都限定在当前会话。首页与通讯录的搜索入口继续使用全局范围。两端共用 `chat_state::history_match` 和 `history_excerpt`，查找文本、文件名及发送者，并在长消息中展示命中位置附近的摘要。
- 不输入文字也可浏览图片、文件或链接。切换分类时清除旧请求标记并回到顶部。图片按三列显示，点按结果定位原消息。清空输入框保留所选分类。
- `-e links true` 在离线会话验证链接跳转、分类隔离、大小写不敏感的搜索和清空后定位。`mobile_test.k` 另检查跨会话隔离、旧回包、键盘高度与从右至左排列的图片网格。
- `scripts/android-ui-live.sh` 使用测试对端发送项目内的橙色图片和两秒静音 WAV。探针检查缩略图与大图的实际像素，再从文件分类定位语音消息，检查播放状态及结束时间。没有录制麦克风或访问个人相册。
- `history_scope`、`history_category` 和 `can_export_photo` 的契约覆盖搜索范围、分类和图片导出条件。JNI、解码和播放器生命周期由设备测试补充。媒体导出条件的证明不包含系统分享目标及相册写入行为。

本次 APK 测试还覆盖了软键盘关闭动画期间打开「＋」菜单。连续三轮完成链接筛选、清空和返回原消息。联测中两秒静音样本的播放状态持续 2861 毫秒，包含异步准备和探针轮询时间。该数值不能作为音频延迟基准。

同一编译器验证了 KMobile 的 `kmobile.k`，共 3029 项义务（编译器 2789、内置 SMT 240、外部函数假设 147）。KMobile 的 `tests/verify_tla.sh` 通过三组模型的基础与扩大状态空间检查，11 个变异均被检测。模型覆盖会话和安装流程，未对 Android MediaPlayer 建模。
