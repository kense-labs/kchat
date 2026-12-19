# KChat

[简体中文](README.zh-CN.md) · [AGENTS.md](AGENTS.md) · [Gateway ACL](gateway/kchat.acl) · [Service Topology](kact.kcl)

KChat is a 100% self-contained Pure-K (`klang >= 0.8.3`) instant messaging platform built on **KBoot DDD microservices**, the **`kfik` unified edge gateway**, **`kact` local orchestration**, and a **native Metal GPUI desktop client (`kgpui`)**.

Zero Rust/Go/Node dependencies, zero `vendor/` copies, and zero cross-repo relative paths. Every K package dependency is declared in [`k.kcl`](k.kcl) and pinned in [`k.lock`](k.lock) from GitHub (`kense-labs/*`).

## 01 · Technical architecture

![KChat technical architecture](docs/kchat-architecture.png)

[Vector diagram](docs/kchat-architecture.svg)

All external HTTP and WebSocket traffic enters through `kfik` (`127.0.0.1:9000`, [`gateway/kchat.acl`](gateway/kchat.acl)). `kfik` routes client APIs (`/kchat/v1/*`), binary Protobuf3+XOR WebSockets (`/kchat/ws`, `/kchat/ws/bot`), file storage (`/kchat/files/*`), endpoint discovery (`/kchat/nav/*`), server-to-server APIs (`/kchat/api/*`), and admin management (`/kchat/admin/*`) to the four KBoot services (`kchat-connect`, `kchat-api`, `kchat-nav`, `kchat-admin`). Internal service-to-service endpoints (`/kchat/internal/*`) stay loopback-only on `:9003` and are never exposed on `kfik`.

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
- **Routes**: `/kchat/ws`, `/kchat/ws/bot`, `/kchat/v1/*`, `/kchat/nav/*`, `/kchat/api/*`, `/kchat/admin/*`, `/kchat/files/*`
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
| `kchat-admin` | KChat admin management API (`/kchat/admin/*`) | `:9004/health` |
| `kchat-gateway` | `kfik` unified edge gateway routing all external traffic (`gateway/kchat.acl`) | `:9000/health` |

## Dependencies (`k.kcl` / `k.lock`)

- `kgpui` (`kense-labs/kgpui`), `gfx` (`kense-labs/k-gfx`), `ui` (`kense-labs/k-ui`) — native Metal GPUI desktop framework & headless test driver
- `kboot_ddd`, `kboot_config`, `kboot_validation`, `kboot_http`, `kboot_orm`, `kboot_realtime` (`kense-labs/kboot-*`) — Pure-K DDD primitives, HTTP/1.1 reactor, SQLite3 WAL ORM, and WebSocket runtime

## Development

Install `k` (`>= 0.8.3`), `kact`, `kfik`, `make`, and `python3`.

```sh
git clone git@github.com:kense-labs/kchat.git
cd kchat
k lock

# Verify DDD layer boundaries, KChat branding, kfik ACL, and locked offline typechecks
k task check

# Run Pure-K unit tests & headless kgpui UI tests
k task test

# Start all KBoot services + kfik gateway via kact and launch the KChat desktop client
k task dev

# Run headless Metal GPU smoke check against live kact + kfik services
k task dev -- --smoke

# Run live 12-stage end-to-end test through kfik (:9000)
k task e2e
```
