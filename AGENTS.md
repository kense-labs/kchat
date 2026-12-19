# AGENTS.md — KChat Platform Guidelines

Operating manual for humans and coding agents working in `kense-labs/kchat`.

## Mandatory Rules

1. **100% Pure K (`klang >= 0.8.3`)**: Both KChat backend services (`KBoot`) and desktop client (`kgpui`) are written exclusively in Pure K. Never add Rust (`Cargo.toml` / `*.rs`), Go, Node.js, or `.c`/`.h`/`.cpp` files.
2. **No `vendor/` Directories (GitHub + `k.kcl` + `k.lock` Only)**: Never copy or inline K dependency packages into a local `vendor/` directory. Publish every shared K package to GitHub (`kense-labs/<repo>`) and declare it in `k.kcl` (`k lock` → `k.lock`). Use `--locked --offline` for builds and checks.
3. **KBoot + Strict DDD Layering**:
   - Both `server/` and `src/` strictly follow four DDD layers: `domain` → `infrastructure` → `application` → `interfaces`.
   - `domain/` must remain 100% pure (zero I/O, zero `os`, zero `net`, zero `http.client`, zero `kboot_orm`, zero `kboot_http`, zero `kgpui`).
   - `infrastructure/` implements persistence (`kboot_orm`) and transport (`net`, `http.client`, `kboot_realtime`) and must never import `application/`, `interfaces/`, `kboot_http`, or `kgpui`.
   - `application/` orchestrates domain use cases and must never import `interfaces/`, `kboot_http`, or `kgpui`.
   - `interfaces/` owns HTTP gateways (`kboot_http`) and desktop presentation (`kgpui`).
   - Always keep `python3 scripts/check_layers.py` green.
4. **Unified `kfik` Edge Gateway & `kact` Supervision**:
   - All external HTTP and WebSocket traffic enters through `kfik` (`gateway/kchat.acl` on `127.0.0.1:9000`). Internal service-to-service routes (`/kchat/internal/*`) stay loopback-only and must not be exposed on `kfik`.
   - All services (`kchat-connect`, `kchat-api`, `kchat-nav`, `kchat-admin`, `kchat-gateway`) are supervised self-contained via `kact.kcl`.
5. **100% KChat Branding (APIs, Protocol, Code, Docs)**:
   - Use KChat-branded routes (`/kchat/ws`, `/kchat/v1/*`, `/kchat/nav/*`, `/kchat/api/*`, `/kchat/admin/*`, `/kchat/files/*`), headers (`x-kchat-app`, `x-kchat-token`, `x-kchat-nonce`, `x-kchat-timestamp`, `x-kchat-signature`, `x-kchat-request-id`), message types (`kchat:text`, `kchat:img`, `kchat:file`, `kchat:recall`, `kchat:recallinfo`, `kchat:stream`, `kchat:online`), protocol ID (`kchat1v1`), and service names (`kchat-*`).
   - Never introduce third-party or legacy brand identifiers.
6. **Real End-to-End Verification**:
   - Never sign off on unit tests alone. Run `k task check` (DDD layers + `kfik validate` + typecheck), `k task test` (`pb_test.k` + headless `kgpui` `ui_test.k`), `k task dev -- --smoke`, and `k task e2e` (live 12-stage test through `kfik` `:9000` and `kact`-managed KBoot services).
