# KChat Android 与桌面端功能核对

按用户能完成的操作核对。代码中存在按钮或动作常量，只能说明有入口。发送、修改和删除还需核对服务端状态、另一端看到的结果及失败后的界面。本表是分项检查记录，未覆盖的项目仍需审查。

## 已有可复查的测试

| 操作 | 证据 | 范围 |
| --- | --- | --- |
| 输入与发送 | KMobile EditorProbe 的 input 及 KChat android_ui_live.k | 组合输入、重复字母、旧连接迟到回调、实际软键盘边界、对端正文 |
| 图片查看和导出 | EditorProbe 的 photos 和 keyboard_photo、独立测试接收页面 | PNG、JPEG、四次旋转、切图重置、只读分享、系统相册、复制、键盘贴图仅进入草稿 |
| 导入系统截图 | EditorProbe 的 screenshot、android_ui_live.k 和临时数据库 | Android 16 真实系统选择器导入与移除，另通过选择器测试替身重新选择并发送，接收端下载后比较摘要 |
| 发送失败和待发送 | EditorProbe 的 delivery、android_ui_live.k、android_live.k 和 mobile_test.k | 离线消息冷启动恢复、重连后关闭旧操作、拒收与取消、保护已有草稿、恢复文字、确认重发及数据库条数核对 |
| 编辑与逐条转发 | scripts/android-ui-live.sh 和 android_ui_live.k | 发送后编辑、取消、按时间线转发、对端历史顺序 |
| 断线恢复 | scripts/android-network-live.sh | 模拟器原生网络探针、离线队列、恢复后的投递次数、草稿和已读状态 |
| 附件与头像 | scripts/android-ui-live.sh | 系统选择器测试替身、文件下载、个人和群头像裁剪与像素校验 |
| 行情图分享 | EditorProbe 的 trade 及 android_ui_live.k | 模拟行情、内置回测、分享卡片和 KStudio 链接，不含外部程序执行 |
| 左滑删除会话 | EditorProbe 的 chat_removal、android_ui_live.k 和 mobile_test.k | 取消与确认、列表重排、离线失败、另一个登录设备的通知与列表、历史保留和新消息恢复。写入时的版本检查需配套服务端 |
| 好友申请 | EditorProbe 的 contacts、android_ui_live.k 和 mobile_test.k | 搜索并发出申请、撤回前取消、验证消息、拒绝后再申请、接受后核对双方好友列表，角标只统计收到的申请 |
| 删除好友与黑名单 | 同上 | 二次确认、服务端拒绝后保留资料、解除屏蔽、重新删除和对端列表 |
| 退出登录 | EditorProbe 的 logout、android_ui_live.k、临时数据库和 mobile_test.k | 取消、系统返回、确认、两个账号的会话注销、同一联系人下的草稿隔离与重新登录恢复 |
| 消息行情符号 | EditorProbe 的 symbols、android_ui_live.k 和 mobile_test.k | 去重、网页链接与代码片段、长按、多个图表目标、撤回、多选、切换账号后重置缩放及指标，行情为模拟数据 |
| 登录设备 | EditorProbe 的 devices 结果和 android_ui_live.k | 识别 Android、取消、服务端拒绝、刷新、单台与批量下线，核对保留的会话 |

复现命令和 K 内置证明范围见 [Android 测试记录](android-ime.zh-CN.md)。

## 已查明的差异

桌面操作见 src/interfaces/ui.k，Android 分发见 mobile_main.k。以下各项需同时核对入口、状态变化、取消与失败恢复。

| 操作 | 当前差异 | 验收场景 |
| --- | --- | --- |
| 群聊提及 | Android 的 ACT_PICK_MENTION 直接追加昵称。服务端消息的 mention_ids 从 st.mentions 生成，桌面通过 insert_mention 记录成员。现有横条只列出屏幕放得下的成员 | 同名成员、搜索、编辑删除、群昵称、非当前群、收到提及后定位。对端检查实际 ID 和通知 |
| 联系人资料 | 桌面可复制联系人 ID 与钱包地址。Android 资料页展示 ID，仅本人资料提供钱包复制入口 | 区分 ID 和钱包地址。测试切换联系人、无钱包、复制与提示 |
| 截图交互 | Android 通过系统截图和相册导入。没有桌面端的应用内隐藏窗口截图模式 | 检查切换应用后返回聊天的草稿恢复，避免跨应用自动截屏 |
