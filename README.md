# KChat

[简体中文](README.zh-CN.md) · [AGENTS.md](AGENTS.md) · [Gateway ACL](gateway/kchat.acl) · [Service Topology](kact.kcl)

KChat is a 100% self-contained Pure-K (`klang >= 0.8.3`) instant messaging platform built on **KBoot DDD microservices**, the **`kfik` unified edge gateway**, **`kact` local orchestration**, and a **native Metal GPUI desktop client (`kgpui`)**.

Attachments, avatars, and generic files use KFS's S3-compatible object storage by default. The server never silently falls back to local disk.

Zero Rust/Go/Node dependencies, zero `vendor/` copies, and zero cross-repo relative paths. Every K package dependency is declared in [`k.kcl`](k.kcl) and pinned in [`k.lock`](k.lock) from GitHub (`kense-labs/*`).

## 01 · Technical architecture

![KChat technical architecture](docs/kchat-architecture.png)

[Vector diagram](docs/kchat-architecture.svg)

All external HTTP and WebSocket traffic enters through `kfik` (`127.0.0.1:9000`, [`gateway/kchat.acl`](gateway/kchat.acl)). `kfik` routes client APIs (`/kchat/v1/*`), binary Protobuf3+XOR WebSockets (`/kchat/ws`, `/kchat/ws/bot`), file storage (`/kchat/files/*`), endpoint discovery (`/kchat/nav/*`), server-to-server APIs (`/kchat/api/*`), and admin management (`/admin`, `/admin/api/*`) to the four KBoot services (`kchat-connect`, `kchat-api`, `kchat-nav`, `kchat-admin`). Internal service-to-service endpoints (`/kchat/internal/*`) stay loopback-only on `:9003` and are never exposed on `kfik`.

## Admin console

Run `k task up` and open the [KChat console](http://127.0.0.1:9000/admin). The browser and CLI use `/admin/api/`. Expose admin paths over HTTPS only. Reloading the page requires signing in again.

Create an application or view its users from the application list. The application selector scopes users, groups, bots and sensitive words. Search, sorting and paging apply to the latest 100 records (200 sensitive words). Only superadmins can create or suspend administrators. The built-in and signed-in accounts are protected from suspension and deletion.

Superadmins can set the current application's policy in **System → Registration and login**. Existing applications default to open registration and login. Disabling login blocks new sign-ins and enrollment, leaving active sessions and console administrators unaffected. Closing registration alone still allows existing users to sign in.

With review enabled, verified wallets and signed API registrations create pending requests. Approval requires a new sign-in or registration attempt and never issues a session by itself. Pending and rejected requests remain blocked if direct registration is enabled. The review queue shows up to 100 requests, pending first.

Wallet identities remain scoped to the application and normalized Ethereum address. The server receives the signature and address, never the recovery phrase or private key.

For a fresh installation, inject `KCHAT_ADMIN_INITIAL_PASSWORD` from the deployment secret to provision `admin`. Restarts preserve changed passwords. To rotate, run `./build/kchat-server reset-admin` with the same database configuration and the new value in the environment. Update the deployment secret too. Keep passwords out of source control and command-line arguments.

## KChat Wallet and migration

### Desktop and Android

Select **Sign in with KChat Wallet**. Set and confirm a local password of at least 12 characters. Check the device address in both the app and approval page, then sign once with the original KChat Wallet address. The client signs in to the same user ID with existing contacts, groups and messages. After signing out, unlock directly in the app.

Each device creates and encrypts its own login key. Keep the original wallet available for new devices or cleared app data. Web backups apply only to the browser wallet. The original private key and assets stay in the original wallet.

### Web wallet (Other wallets or sign up)

1. Start wallet sign-in from KChat. Check the site and only approve requests you initiated.
2. Choose **First sign-in with KChat Wallet**, select your original address, and set a local wallet password of at least 12 characters. KChat generates and encrypts a new wallet in your browser. Check the application and both addresses, then sign once in KChat Wallet. KChat links and signs you in to the same account with all contacts, groups and messages.
3. Download the encrypted JSON backup and store the password separately. Next time, unlock the wallet directly in this browser without KChat Wallet. On a new device or after clearing site data, choose **Restore from backup**. Never share your recovery phrase, private key or backup password.
4. The original address retains access. Each account can have one additional web wallet. Existing accounts cannot be merged. Only choose **Register a separate account** if you want a different account. Login and ban controls apply to both wallets.

This is a sign-in wallet with no transfer UI. The key is generated in the browser and stored encrypted in origin-local storage. The server cannot reset the wallet password. Use HTTPS except for loopback development.

`make build-server` runs `scripts/prepare_wallet.py` to verify the pinned ethers distribution and extract the browser script and license to `build/wallet/`. For offline builds point `KCHAT_ETHERS_ARCHIVE` to a cached `ethers-6.18.0.tgz`. Deploy `build/kchat-server` together with `build/wallet/ethers.js` and `build/wallet/LICENSE.md`. Start from the project directory or mount these under `/app/build/`. The browser loads only the integrity-checked same-origin distribution.

## 02 · KBoot DDD layer boundaries

![KChat KBoot DDD layer boundaries](docs/kchat-ddd-layers.png)

[Vector diagram](docs/kchat-ddd-layers.svg) · [Diagram generator](docs/tools/architecture.py)

Both backend (`server/`) and desktop client (`src/`) enforce strict inward DDD dependencies verified automatically by [`scripts/check_layers.py`](scripts/check_layers.py):

| Layer | Server (`server/`) | Client (`src/`) | Boundary rule |
| :--- | :--- | :--- | :--- |
| `domain/` | `types.k`, `protocol.k`, `json_codec.k`, `token.k` | `json_codec.k`, `protocol.k`, `message.k` | Pure domain invariants & codecs; **zero I/O, zero `kboot_http`, zero `kboot_orm`, zero `kgpui`** |
| `infrastructure/` | `id_gen.k`, `schema.k`, `chat_repo.k`, `ext_repo.k`, `ws_hub.k` | `api_client.k`, `ws_client.k` | SQLite3 WAL persistence (`kboot_orm`) & transport (`net`, `http.client`, `kboot_realtime`); depends only on `domain/` |
| `application/` | `auth_service.k`, `messaging_service.k` | `chat_state.k` | Use-case orchestration; depends on `domain/` + `infrastructure/`; **zero `kboot_http` / `kgpui`** |
| `interfaces/` | `reactor.k`, `http_envelope.k`, `connect_gateway.k`, `api_gateway.k`, `nav_gateway.k`, `admin_gateway.k` | `theme.k`, `ui.k` | HTTP/WS gateways (`kboot_http`) & native Metal desktop UI (`kgpui`) |

## 03 · KChat protocol & service topology

- **Unified gateway**: `http://127.0.0.1:9000` (`ws://127.0.0.1:9000/kchat/ws`)
- **Routes**: `/kchat/ws`, `/kchat/ws/bot`, `/kchat/v1/*`, `/kchat/nav/*`, `/kchat/api/*`, `/admin`, `/admin/api/*`, `/kchat/files/*`
- **Headers**: `x-kchat-app`, `x-kchat-token`, `Authorization`, `x-kchat-nonce`, `x-kchat-timestamp`, `x-kchat-signature`, `x-kchat-request-id`
- **Wire protocol & message types**: `protoId = "kchat1v1"` (Protobuf3 + 8-byte XOR); `kchat:text`, `kchat:img`, `kchat:file`, `kchat:recall`, `kchat:recallinfo`, `kchat:stream`, `kchat:online`
- **Default local workspace**: `app_key = "kchat"`, `alias = "100001"`

| `kact` resource | Role | Port / Probe |
| :--- | :--- | :--- |
| `kchat-server-build` | Builds `build/kchat-server` (`--locked --offline -O2`) & initializes `./data/kchat.db` | build step |
| `kchat-client-build` | Builds native Pure-K desktop client `build/kchat` (`--locked --offline`) | build step |
| `kchat-connect` | KChat WebSocket (`/kchat/ws`), client API (`/kchat/v1/*`), files (`/kchat/files/*`) | `:9003/health` |
| `kchat-api` | KChat server-to-server API (`/kchat/api/*`) | `:9001/health` |
| `kchat-nav` | KChat endpoint navigator (`/kchat/nav/*`) | `:9002/health` |
| `kchat-admin` | KChat admin management API (`/admin`, `/admin/api/*`) | `:9004/health` |
| `kchat-gateway` | `kfik` unified edge gateway routing all external traffic (`gateway/kchat.acl`) | `:9000/health` |

## Dependencies (`k.kcl` / `k.lock`)

- `kgpui` (`kense-labs/kgpui`), `gfx` (`kense-labs/k-gfx`), `ui` (`kense-labs/k-ui`) — native Metal GPUI desktop framework & headless test driver
- `kboot_ddd`, `kboot_config`, `kboot_validation`, `kboot_http`, `kboot_orm`, `kboot_realtime` (`kense-labs/kboot-*`) — Pure-K DDD primitives, HTTP/1.1 reactor, SQLite3 WAL ORM, and WebSocket runtime

## KChat CLI

Use `k task cli` to build the pure-K command line client with `kcli` or `k task install-cli` to install it in `~/.local/bin`. Discover commands with `kchat schema`. See the [CLI guide in Chinese](docs/kchat-cli.md).

[Redis caching, K3s deployment and performance tests (Chinese)](docs/performance.zh-CN.md) · [KFS file storage (Chinese)](docs/kfs-storage.zh-CN.md)

The full test suite uses a K 1.0.1-rc.1 development build with `http::Loopback` and `provide` support. K 0.9.3 cannot parse these tests.

## Development

Install `k` (`>= 0.8.3`), `kact`, `kfik`, `make`, and `python3`.

```sh
git clone git@github.com:kense-labs/kchat.git
cd kchat
k lock

# Verify DDD layer boundaries, KChat branding, kfik ACL, and locked offline typechecks
k task check

# Run Pure-K unit tests, SQLite WAL integration checks and headless kgpui UI tests
k task test

# Start all KBoot services + kfik gateway via kact and launch the KChat desktop client
k task dev

# Run headless Metal GPU smoke check against live kact + kfik services
k task dev -- --smoke

# Test desktop and CLI workflows through kfik (:9000), then inject SQLite session write failures
k task e2e

# Run 6 TLC models and 23 counterexamples, plus 3 SQL proofs and 9 Z3 mutants
make check-models
```

## Session verification

HTTP, navigation and WebSocket authentication require a matching live session in SQLite. Service-issued tokens from older versions without a session ID must be reissued via the signed registration API. A successful refresh preserves the session ID, retires the old credential and disconnects its sockets. Reconnect with the new token.

Run `k task e2e` with local ports 9000–9004 and 10358 free. It starts a dedicated kact stack with a temporary database under `build/`. The session suite uses real SQLite triggers to reject writes and checks that no user, token or success response leaks across the rollback.

`make check-models` needs Z3, Java and the TLC tools JAR (set `TLA2TOOLS_JAR` if needed). The rotation model assumes a single connect reactor and fair handling of pending refreshes. The Z3 checks cover row eligibility for authentication, refresh and logout. After editing any of the three guarded functions, review its SQL and bindings, rerun the integration tests, then update the reviewed digest in `scripts/check_session_guards.py`.

## Desktop client

The login screen and **Reset default** use `https://212.74.39.37` (TLS on port 443, with desktop WebSocket upgraded to `wss://212.74.39.37`). Existing sessions on `http://212.74.39.37` upgrade seamlessly to HTTPS without signing out. On upgrade, clients using the former default `http://169.40.32.237:9000` clear the old local session and prompt for sign-in on the new gateway. Pending messages from the old gateway are archived in `outbox-retired.json` (timestamped if needed) and are never forwarded automatically. Other custom gateways and their sessions are preserved. Development mode defaults to `http://127.0.0.1:9000`. Set `KCHAT_SERVER_URL` to override the login address.

On macOS, run `make macos-app` to build the local client with its app icon at `build/KChat.app`. Start local services separately with `k task up`, or preview the client offline with `open build/KChat.app --args --demo`.

Use the arrow beside the scissors or right-click the scissors to start a screenshot with KChat visible or hidden. The scissors and keyboard shortcut reuse your last choice. Press Enter to add the selection to the active composer or Esc to cancel.

The update prompt and **About KChat** show scrollable Markdown release notes, including headings, lists, quotes, code, bold text and links. The desktop client keeps up to 8 KiB of UTF-8 text.

Under Contacts, search by account and send a request. New friends shows incoming and outgoing requests. Only the recipient can accept. Private names update direct chats. Removing a friend removes the relationship on both sides and preserves chat history.

Use + to name a group and select friends, or start a group from direct chat details with the current peer selected. Group details support invitations and notices. Owners and admins can publish notices. Use @ in the composer to select a member.

Screenshots, pasted photos, dropped files and files selected with the folder button appear in the current composer. Keep typing, add more items or remove individual items with ×. Each file must be nonempty, up to 8 MiB with a name of up to 128 bytes. A chat can hold nine items. All chats share a limit of 32 items and 64 MiB including thumbnails. Pending attachments stay in memory across chat switches and are cleared on exit or sign-out.

Send with the button or your configured shortcut. The client waits for each attachment receipt in order and then sends the text as a separate message. Edits made during upload stay in the draft for review. After a failure check history before retrying the unconfirmed items.

New photos appear inline in direct and group chats. Click to open the original. Older images without thumbnails still open from file cards. Change your profile photo in Settings. Only the centered square crop, at most 144 pixels across, is uploaded. Save to `~/Downloads/KChat` from the attachment card. New downloads require access to the original message. A forward creates an independent copy. Recall cannot remove previously saved copies.

Owners can assign or remove admins from the member list with confirmation. Owners and admins can mute ordinary members. Nonowners can leave with confirmation in chat details. Deleting a chat keeps group membership.

Group portraits combine up to nine members in the conversation list, contacts, group details and forwarding picker. Missing profile pictures use initials.

Use the magnifier or Cmd/Ctrl + F to search the current conversation by text, sender, direct contact alias or filename. Filter by photo, file or link. Photos are grouped by date. Select a thumbnail to locate the message. Local matches appear immediately. After a short pause a keyword or category also searches earlier visible history. Choose More matches for the next 30 results. Opening an older result fetches up to 25 nearby messages without marking the intervening history read. Use ↑ and ↓ to move through the results. Click a result or press Return to see it in context, then return to results or jump to the latest message. Clicking a quote or pin looks back up to five additional pages for the original. Click a bubble to copy text or forward to a recent chat, friend or joined group. Confirm the recipient before sending. Forwarding keeps your draft intact and strips reply and mention metadata. The desktop client has no voice or video calling controls.

Right-click a conversation to pin, mute or mark it read or unread without switching chats. Right-click a message for its actions. Select a member’s avatar to open their contact details, or their name to mention them. In a group, type @ and part of a name. Use ↑ and ↓ to select a member, Return to insert the mention and Esc to dismiss the list. Workspace lets you scroll through loaded favorites and remove saved items.

When a message arrives while the window is in the background, you are searching history or you have scrolled up, the unread count remains until you return to the latest messages. The new message button jumps to the end of the chat.

Cmd/Ctrl + K, the left rail magnifier and sidebar search use the same list. The All tab also searches visible message text and filenames across conversations, showing the most recent match in up to 50 chats. Choose a result to browse matches in that chat. Search by name, alias or account to find recent chats, contacts and joined groups. Use ↑ and ↓ to select a row. Return opens the selected row or the first match. Unread and pinned filters only show existing chats. Click a bubble to reply, react, save or pin. Return sends, Shift + Return adds a line break, and Esc dismisses a menu or cancels a reply. Click to place the caret, use Shift + ← or → to extend the selection, or use Cmd/Ctrl + A, C, X and V to select all, copy, cut and paste. Editing a mention removes its notification target.

Open Settings from the bottom-left menu. Profile contains the photo, nickname and sign-out controls. Security contains the password form. General contains dark mode, language, motion and accent colour. In Shortcuts, switch to Cmd/Ctrl + Enter to send and Enter to insert a new line. The desktop app stores these keyboard and appearance preferences in `~/.config/kchat/desktop.json` on this device.

### KCode 工作菜单

左侧 ActivityBar 的 **Work** 菜单进入内嵌的纯 K **KCode** 工作台。工作台提供 Chat、Workspace、Files、Git、Terminal、Preview、Plugins 和 Templates 分区，使用代码括号图标并运行在 KChat 桌面宿主内。


### Embedded KCode capabilities

The Work menu now uses the published [`kcode-core`](https://github.com/kense-labs/kcode-core) Pure-K package through the declarative `k.kcl` dependency. Calls are handled by the in-process stateful KCode dispatcher. Workspace file listing and writes use the bounded workspace file store, terminal open/write/status calls use the terminal session state, and **Start provider** accepts an executable path and space-separated arguments in the Work panel. These values may also be supplied by `KCODE_PROVIDER_EXECUTABLE` and `KCODE_PROVIDER_ARGS`, and are persisted in the existing `desktop.json` preferences file. The process path and arguments are validated, shell syntax is not accepted, and the panel shows Idle, Running, Failed, Output or Stopped state. Output opens an expanded viewer. Provider stdout and stderr are polled through the K OS process bridge and appended to a bounded 256 KiB history persisted atomically as `.kcode-provider.log` in the workspace. History can be viewed, searched with the Work-panel query field, or cleared from the panel. A failed provider receives one automatic restart per process session, with the failure and recovery marker retained in history. Failed providers can still be retried up to three times, while Restart performs a clean stop and fresh start with the saved configuration. Recover restarts a provider only after a detected non-zero exit. The command queue remains available for idempotent agent messages.

The integration test `kcode_bridge_test.k` exercises local-device RPC, PTY open/write/status, idempotent agent queueing, bounded workspace write/read/list, and cleanup through the same in-process bridge.
