#!/usr/bin/env bash
set -euo pipefail

KCHAT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
IM_DIR="$(cd "$KCHAT_DIR/../im-server" && pwd)"

export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:/opt/homebrew/bin:$HOME/.local/bin:$PATH"
export RUSTUP_TOOLCHAIN="${RUSTUP_TOOLCHAIN:-1.100.0}"

STARTED_BACKEND=0
UP_PID=""
cleanup() {
    if [ "$STARTED_BACKEND" -eq 1 ]; then
        (cd "$IM_DIR" && kact down --port 10350 >/dev/null 2>&1 || true)
        [ -n "$UP_PID" ] && wait "$UP_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

# Auto-start pure-K im-server via kact if not already listening (unless --no-backend or --smoke).
WANT_BACKEND=1
for arg in "$@"; do
    case "$arg" in
        --no-backend|--smoke) WANT_BACKEND=0 ;;
    esac
done

if [ "$WANT_BACKEND" -eq 1 ] && [ -f "$IM_DIR/kact.kcl" ]; then
    if ! curl -sf http://127.0.0.1:9003/health >/dev/null 2>&1; then
        echo "[kchat:dev] starting pure-K im-server via kact..."
        (cd "$IM_DIR" && kact up --port 10350 >/tmp/kchat_im_dev.log 2>&1) &
        UP_PID=$!
        STARTED_BACKEND=1
        sleep 1
        (cd "$IM_DIR" && kact wait --port 10350 --timeout 60)
    fi
fi

# Strip --no-backend before forwarding arguments to KChat desktop binary.
APP_ARGS=()
for arg in "$@"; do
    [ "$arg" = "--no-backend" ] || APP_ARGS+=("$arg")
done

cd "$KCHAT_DIR"
cargo run --release -- ${APP_ARGS[@]+"${APP_ARGS[@]}"}
