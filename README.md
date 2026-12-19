# KChat

Native GPUI desktop IM client built with **KUI** (`kense-kui`) for the pure-K [`im-server`](../im-server).

## Highlights

- **KUI Website Visual Language & Physics**: Pure B&W editorial surfaces (`ProPalette`), KUI 6-palette Accent Switcher (`Neutral / Blue / Violet / Teal / Rose / Amber`), Light/Dark mode, `Theme.reduced_motion`, sliding `pro_pill_indicator` tabs, `pro_view_transition_fill` directional settles, `pro_fold` / `pro_presence` drawers, `pro_popover_presence`, `pro_modal_appear`, `pro_rolling_number` unread counters, and `pro_switch` capsule toggles.
- **Full WebIM Feature Parity**:
  - Organization ID (`100001`) resolution, account login & registration (`/jim/serverinfos`, `/jim/login`, `/jim/register`, `/navigator/general`)
  - Real-time binary Protobuf3 + 8-byte XOR WebSocket (`/im`) with auto-reconnect and heartbeat
  - Private & group messaging, reply quotes, edit (`modify_msg`), recall (`recall_msg`), delete (`del_msg`), forward, copy, `@所有人`, emoji picker, emoji reactions (`msg_exset`), favorites (`add_favorite_msgs`), pinned messages (`set_top_msg`), read receipts & read detail (`mark_read`, `qry_read_detail`)
  - Native file/image picker upload (`/jim/file_cred` -> `/files/upload`) and one-click attachment download
  - Conversation pin (`top_convers`), mute (`undisturb_convers`), filter (`All / Unread / Groups / Pinned`), tags (`create_user_conver_tags` / `tag_add_convers`), clear history, delete conversation
  - Contacts directory: live online presence (`sub_user_status` / `jg:online`), friend search & add, remark aliases, remove friend, create/manage/mute/announce/admin/quit/dissolve groups
  - RTC voice/video call room signaling (`rtc_create`, `rtc_invite`, `rtc_qry`, `rtc_hangup`)
  - Workspace mini-app directory, saved favorites, feedback submission, `⌘K` Command Palette, and ZH/EN bilingual switch

## Quick Start

One command to auto-start `im-server` (via `kact`) and launch the KChat desktop app:

```bash
cd /Volumes/GXF-Q-8T/kense/kchat && k task dev
# (also works from ../im-server via `k task dev`, or `k task desktop` to launch the UI only)
```

Run tests & verification:

```bash
k task test && k task e2e && k task clippy
```
