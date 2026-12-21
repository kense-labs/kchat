#!/usr/bin/env bash
set -euo pipefail

KCHAT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
KACT_PORT="${KACT_PORT:-10358}"

STARTED_KACT=0
UP_PID=""
cleanup() {
    if [ "$STARTED_KACT" -eq 1 ]; then
        (cd "$KCHAT_DIR" && kact down --port "$KACT_PORT" >/dev/null 2>&1 || true)
        [ -n "$UP_PID" ] && kill "$UP_PID" >/dev/null 2>&1 || true
        [ -n "$UP_PID" ] && wait "$UP_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

WANT_BACKEND=1
RUN_E2E=0
APP_ARGS=()
for arg in "$@"; do
    case "$arg" in
        --no-backend) WANT_BACKEND=0 ;;
        --e2e) RUN_E2E=1 ;;
        *) APP_ARGS+=("$arg") ;;
    esac
done

cd "$KCHAT_DIR"

if [ "$WANT_BACKEND" -eq 1 ]; then
    if ! curl -sf http://127.0.0.1:9000/health >/dev/null 2>&1; then
        echo "[kchat:dev] starting all self-contained KChat services + kfik gateway via kact (port=$KACT_PORT)..."
        kact up --port "$KACT_PORT" >/tmp/kchat_kact_dev.log 2>&1 &
        UP_PID=$!
        STARTED_KACT=1
        sleep 2
        kact wait --port "$KACT_PORT" --timeout 120
        kact get --port "$KACT_PORT" || true
    else
        echo "[kchat:dev] KChat kfik gateway already healthy on :9000"
    fi
fi

if [ "$RUN_E2E" -eq 1 ]; then
    KCHAT_LIVE_E2E=1 k --locked --offline --debug e2e_live.k
    exit 0
fi

if [ ! -x "$KCHAT_DIR/build/kchat" ] || [ -n "$(find "$KCHAT_DIR/main.k" "$KCHAT_DIR/src" "$KCHAT_DIR/assets" -type f -newer "$KCHAT_DIR/build/kchat" 2>/dev/null | head -n 1)" ]; then
    echo "[kchat:dev] building updated KChat client..."
    mkdir -p "$KCHAT_DIR/build"
    k build --locked --offline main.k -O2 -o build/kchat
fi

./build/kchat ${APP_ARGS[@]+"${APP_ARGS[@]}"}
