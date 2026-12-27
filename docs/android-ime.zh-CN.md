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
