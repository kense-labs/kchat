# KChat Android 与桌面端功能核对

按用户能完成的操作核对。代码中存在按钮或动作常量，只能说明有入口。发送、修改和删除还需核对服务端状态、另一端看到的结果及失败后的界面。本表是分项检查记录，未覆盖的项目仍需审查。

## 已有可复查的测试

| 操作 | 证据 | 范围 |
| --- | --- | --- |
| 输入与发送 | KMobile EditorProbe 的 input 及 KChat android_ui_live.k | 组合输入、重复字母、旧连接迟到回调、实际软键盘边界、对端正文 |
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
| 图片查看 | 桌面可旋转与复制。Android 有保存和分享，但分享固定使用 PNG 名称与类型 | 横竖图、JPEG 与 PNG、旋转后重置、复制粘贴及分享接收方读取 |
| 截图 | 桌面有截图入口与隐藏窗口选项，移动端尚未核对等效路径 | 系统截图导入、预览、取消和发送，验证权限与隐私边界 |
| 发送失败和待发送 | 桌面 SendFailedRow 对 rejected 和 uncertain 都显示状态与重试，拒绝的文本可恢复草稿。Android 只对 rejected 显示重试，点击立即重发 | 分别制造服务端拒绝和离线排队，检查长按或点状态可选择操作。保留已有草稿、引用、正在编辑的消息和附件。恢复草稿不自动发送，重试不产生重复投递 |
