# KChat

100% Pure-K native GPUI desktop IM client built with [`kgpui`](https://github.com/kense-labs/kgpui) for the pure-K [`im-server`](../im-server).

## Architecture & Dependencies

Zero Rust/Go/Node dependencies and zero `vendor/` copies. All dependencies are declared in [`k.kcl`](k.kcl) and pinned in [`k.lock`](k.lock):

- `kgpui` (`github.com/kense-labs/kgpui`) — pure-K GPUI layout, elements, state & test harness
- `gfx` (`github.com/kense-labs/k-gfx`) — SDL3 GPU / Metal & audio backend
- `ui` (`github.com/kense-labs/k-ui`) — immediate-mode UI bridge for `kgpui.desktop`
- K stdlib (`http.client`, `net`, `json`, `base64`, `time`, `os`) — native HTTP/HTTPS (TLS 1.2/1.3) and RFC 6455 binary WebSocket + Protobuf3/XOR client

## Highlights

- **Pure-K Full Stack**: `src/pb.k` (Protobuf3 + 8-byte XOR), `src/api.k` (HTTP/HTTPS client), `src/ws.k` (non-blocking RFC 6455 binary WS), `src/model.k` (domain state machine), `src/theme.k` (6 accent palettes + Light/Dark + ZH/EN), `src/ui.k` (declarative `kgpui::Elements` views), and `main.k` (`desktop::Host` Metal entry + `--smoke`).
- **Full `im-server` Feature Parity**:
  - Organization resolution (`100001`), registration, login, Navigator server discovery, profile & password update
  - Private & group messaging, reply quotes, edit, recall, delete, emoji reactions, favorites, pinned messages, read receipts & read detail, conversation pin/mute/tags/clear/delete
  - Contacts directory with online presence, user search & add/remove friend, group creation/invite/announcement/mute/admin
  - Native file upload (`/jim/file_cred` -> `/files/upload`) and feedback submission
  - RTC voice/video call room signaling (`rtc_create`, `rtc_invite`, `rtc_accept`, `rtc_qry`, `rtc_hangup`)

## Quick Start

```bash
# Resolve & verify locked GitHub dependencies
k lock

# Build & launch desktop client (auto-starts pure-K im-server via kact)
k task dev

# Run unit tests, headless UI tests, Metal GPU smoke, and live E2E tests
k task check
k task test
k task smoke
k task e2e
```
