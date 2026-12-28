# KChat Android 与桌面端功能核对

按用户能完成的操作核对。代码中存在按钮或动作常量，只能说明有入口。发送、修改和删除还需核对服务端状态、另一端看到的结果及失败后的界面。本表是分项检查记录，未覆盖的项目仍需审查。

## 已有可复查的测试

| 操作 | 证据 | 范围 |
| --- | --- | --- |
| 会话筛选与左滑 | EditorProbe 的 inbox、inbox_sync，mobile_test.k 与 android_ui_live.k | 全部、未读、群聊和置顶。手机设置手动未读、免打扰和置顶，另一端读回后依次清除，手机核对列表和操作文案。另测返回键和滚动后点击边界 |
| 其他设备删除消息 | e2e_live.k 第 68 阶段和 mobile_test.k | 第二台客户端处理真实同步事件，批量删除两条，保留第三条。发送者仍能查询原文。旧事件格式另由状态测试覆盖 |
| 收藏 | EditorProbe 的 favorites 和 favorite_live，独立测试库 | 离线预览中复制混排文字、转发至群、跳回消息、取消删除、确认移除。联网验证接收方新增收藏、定位原消息和取消收藏，检查数据库变化 |
| 输入与发送 | KMobile EditorProbe 的 input 及 KChat android_ui_live.k | 组合输入、重复字母、旧连接迟到回调、发送后 Gboard 连打 12 键、实际软键盘边界、对端正文 |
| 图片查看和导出 | EditorProbe 的 photos 和 keyboard_photo、独立测试接收页面 | PNG、JPEG、四次旋转、切图重置、只读分享、系统相册、复制、键盘贴图仅进入草稿 |
| 导入系统截图 | EditorProbe 的 screenshot、android_ui_live.k 和临时数据库 | Android 16 真实系统选择器导入与移除，另通过选择器测试替身重新选择并发送，接收端下载后比较摘要 |
| 发送失败和待发送 | EditorProbe 的 delivery、android_ui_live.k、android_live.k 和 mobile_test.k | 离线消息冷启动恢复、重连后关闭旧操作、拒收与取消、保护已有草稿、恢复文字、确认重发及数据库条数核对 |
| 禁言期间编辑与恢复发送 | EditorProbe 的 speech_limits、android_ui_live.k、mobile_test.k 和临时数据库 | 先起草文字，对端开启全员禁言再切换为个人禁言，两次键盘发送均保留草稿。继续编辑后解除禁言，接收端和数据库核对完整正文和单次写入。白名单与精确到期边界由 K 测试覆盖 |
| 群成员搜索与管理 | EditorProbe 的 member_management、android_ui_live.k、mobile_test.k 和临时数据库 | 搜索与清空、同名重排、取消移出、禁言和解除后的发言回执、设管理员失败重试、撤销管理员、转让后对端归还群主、移出成员 |
| 修改群名与全员禁言 | EditorProbe 的 group_management、android_ui_live.k、mobile_test.k 和临时数据库 | 群名非空与 64 字节限制、取消、改名保留头像、另一端改名同步。禁言取消、拒绝后重试和解除。普通成员分别尝试发言并核对服务端回执与实际写入。 |
| 群昵称与群公告 | EditorProbe 的 group_fields、android_ui_live.k、mobile_test.k 和临时数据库 | 预填、取消、超长限制、拒绝后保留、重开组词、保存与清空。另一成员核对原文，数据库核对四次变更。普通成员只读公告的权限另由单元测试覆盖 |
| 群聊提及 | EditorProbe 的 mentions、android_ui_live.k 和 mobile_test.k | 通知、最近一条未读提醒、取消重选、成员搜索、同名成员与草稿恢复、接收端逐字核对正文、成员 ID 和会话标记 |
| 首条未读与分隔线 | EditorProbe 的 unread_boundary、android_ui_live.k 和 mobile_test.k | 普通来信、@ 提醒和本人另一台设备的 105 条后续消息。验证先定位 @，回到最新后跨页找首条未读，分隔线与两条来信按顺序显示。覆盖系统消息、撤回、手动取消及旧会话回包 |
| 按住说话和播放 | EditorProbe 的 voice、android_ui_live.k 和 mobile_test.k | 两处入口均按住才录，短按拒发、滑动目标切换、取消、离线附件保留、保护文字草稿、收件方下载及播放停止重播。模拟音频不接通宿主麦克风 |
| 语音转文字与键盘切换 | EditorProbe 的 micDenied 和 mobile_test.k | 拒绝麦克风后切回键盘直接输入。模拟转写回包验证选区、重复结果、过期结果、草稿更新及跨会话隔离 |
| 返回会话的阅读位置 | EditorProbe 的 reading_position 和 mobile_test.k | 同一登录会话按聊天对象和频道保存第一条可见消息及其相对位置。群聊实测退出再入气泡坐标不变，回到最新后再入不恢复旧位置。另测离开时增加 60 条消息、原消息缺失、搜索和 @ 提醒优先 |
| 历史提醒定位 | EditorProbe 的 mention_history、临时数据库和 mobile_test.k | 105 条新消息覆盖、查找期间未读状态、回到最新、撤回、跨会话与过期回包。超过 4 个更早页面需手动继续 |
| 联系人资料 | EditorProbe 的 contacts 和 scripts/android-ui-live.sh | 复制好友 ID 和钱包地址，按临时数据库字段分别核验剪贴板摘要 |
| 输入框中间编辑 | EditorProbe 的 inline、mobile_test.k | 点按定位、表情和组词替换、剪贴板、撤销重做、反向选区、双向文字跨行替换、发送后迟到回调 |
| 组词删除与重新聚焦 | EditorProbe 的 composing、gboard | 与系统 BaseInputConnection 对照 UTF-16 删除，保留候选词，替换连接再按码点删除。Gboard 实际点按 5 轮，逐次核对输入连接和草稿 |
| 编辑与逐条转发 | scripts/android-ui-live.sh 和 android_ui_live.k | 发送后编辑、取消、按时间线转发、对端历史顺序 |
| 断线恢复 | scripts/android-network-live.sh | 模拟器原生网络探针、离线队列、恢复后的投递次数、草稿和已读状态 |
| 附件与头像 | scripts/android-ui-live.sh | 系统选择器测试替身、文件下载、个人和群头像裁剪与像素校验 |
| 行情图分享 | EditorProbe 的 trade 及 android_ui_live.k | 模拟行情、内置回测、分享卡片和 KStudio 链接，不含外部程序执行 |
| 左滑删除会话 | EditorProbe 的 chat_removal、android_ui_live.k 和 mobile_test.k | 取消与确认、列表重排、离线失败、另一个登录设备的通知与列表、历史保留和新消息恢复。写入时的版本检查需配套服务端 |
| 好友申请 | EditorProbe 的 contacts、android_ui_live.k 和 mobile_test.k | 搜索并发出申请、撤回前取消、验证消息、拒绝后再申请、接受后核对双方好友列表，角标只统计收到的申请 |
| 删除好友与黑名单 | 同上 | 二次确认、服务端拒绝后保留资料、解除屏蔽、重新删除和对端列表 |
| 退出登录 | EditorProbe 的 logout、android_ui_live.k、临时数据库和 mobile_test.k | 取消、系统返回、确认、两个账号的会话注销、同一联系人下的草稿隔离与重新登录恢复 |
| 消息行情符号 | EditorProbe 的 symbols、android_ui_live.k 和 mobile_test.k | 去重、网页链接与代码片段、长按、多个图表目标、撤回、多选、切换账号后重置缩放及指标，行情为模拟数据 |
| 聊天页顶部返回 | EditorProbe 的 chatUp、mentions、logout 与 mobile_test.k | 输入或组词时一次返回，保留当前会话草稿，拒绝旧连接，重新进入时没有残留面板。系统返回单独处理 |
| 登录设备 | EditorProbe 的 devices 结果和 android_ui_live.k | 识别 Android、取消、服务端拒绝、刷新、单台与批量下线，核对保留的会话 |

复现命令和 K 内置证明范围见 [Android 测试记录](android-ime.zh-CN.md)。

## 已查明的差异

桌面操作见 src/interfaces/ui.k，Android 分发见 mobile_main.k。以下各项需同时核对入口、状态变化、取消与失败恢复。

| 操作 | 当前差异 | 验收场景 |
| --- | --- | --- |
| 紧凑消息间距 | Android 通过「我 → 通用与外观」调整，登录后异步拉取桌面端的已同步外观和通知字段，变更通过后台队列推送 | 变更不阻塞渲染循环。服务端仍采用最后一次成功写入优先，离线期间保留本机设置 |
| 减少动效 | Android 设置页开关与系统动画倍率同步。系统关闭动画时保持开启，恢复后读取用户偏好 | Android 16 模拟器已验证倍率 0 和 1，仍需真机厂商设置验证 |
| 键盘重新弹出 | 已修复有焦点的输入框通过无障碍点按时不显示键盘。独立冷启动通过，并行负载下曾出现 23 秒显示延迟 | 在不同真机键盘上重复开合和输入，核对是否漏字 |
| 编辑交互 | 直接点按聊天框使用原生编辑器，其他字段仍使用兼容输入连接。模拟器通过程序建立跨行选区 | 真机长按拖动选区手柄、大字体、辅助功能和不同品牌键盘 |
| 截图交互 | Android 通过系统截图和相册导入。没有桌面端的应用内隐藏窗口截图模式 | 检查切换应用后返回聊天的草稿恢复，避免跨应用自动截屏 |
| 语音输入 | 模拟器已核对权限、录音收发、播放与模拟转写结果写入 | 真机检查录音音质、切后台、通话中断、蓝牙耳机和语音识别服务的返回结果 |
