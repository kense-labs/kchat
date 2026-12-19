# AGENTS.md — KChat Pure-K Desktop IM Client

## Mandatory Rules

1. **100% Pure K**: KChat is written exclusively in K (`klang >= 0.8.3`). Do not introduce Rust (`Cargo.toml` / `*.rs`), Go, or Node.js.
2. **No `vendor/` directories**: Never copy dependency packages into `vendor/`. Publish every required K dependency package to GitHub (`kense-labs/<repo>`) and manage all dependencies declaratively via `k.kcl` (`k add` + `k lock` -> `k.lock`).
3. **Real End-to-End Verification**: Verify changes with unit tests, headless `kgpui::TestDriver` UI tests, and live end-to-end tests against pure-K `im-server` (`../im-server`).
