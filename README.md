# KChat

100% Self-Contained Pure-K IM Platform — **all backend services managed by `kact`** + **native Metal GPUI desktop client built with `kgpui`**.

Zero Rust/Go/Node dependencies, zero `vendor/` copies, and zero cross-repo relative paths. Every dependency is declared in [`k.kcl`](k.kcl) and pinned in [`k.lock`](k.lock) from GitHub (`kense-labs/*`).

## Self-Contained Services (`kact.kcl`)

All services are built and supervised inside this repository by [`kact.kcl`](kact.kcl):

| Resource | Role | Port / Probe |
| :--- | :--- | :--- |
| `kchat-server-build` | Builds `build/kchat-server` and initializes SQLite WAL `./data/kchat.db` | build step |
| `kchat-client-build` | Builds native pure-K desktop client `build/kchat` | build step |
| `connectmanager` | Binary Protobuf3+XOR WebSocket (`/im`), `/jim/*`, `/files/*` | `:9003/health` |
| `apigateway` | Server API Gateway (`/apigateway/*`) | `:9001/health` |
| `navigator` | IM Navigator (`/navigator/*`) | `:9002/health` |
| `admingateway` | Admin Gateway (`/admingateway/*`) | `:8090/health` |

## Dependencies (`k.kcl` / `k.lock`)

- `kgpui` (`github.com/kense-labs/kgpui`) — pure-K GPUI layout, elements, state & test harness
- `gfx` (`github.com/kense-labs/k-gfx`) & `ui` (`github.com/kense-labs/k-ui`) — SDL3 GPU/Metal & UI backend
- `kboot_ddd`, `kboot_config`, `kboot_validation`, `kboot_http`, `kboot_orm`, `kboot_realtime` (`github.com/kense-labs/kboot-*`) — pure-K HTTP/1.1 reactor, SQLite3 WAL ORM, and WebSocket runtime

## Quick Start

```bash
# Lock & verify GitHub dependencies
k lock

# Start all backend services via kact and launch the KChat desktop client
k task dev

# Run automated client smoke test with live kact services
k task dev -- --smoke

# Run live 12-stage end-to-end test against kact services
k task e2e

# Other tasks
k task check   # typecheck all client, server, and test modules
k task test    # unit + headless kgpui UI tests
k task up      # run kact supervisor in foreground
k task status  # show kact service readiness
k task down    # stop kact services
```
