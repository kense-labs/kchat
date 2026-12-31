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
        make build-server build-client
        kact up --port "$KACT_PORT" >build/kchat_kact_dev.log 2>&1 &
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

make build-client
client=./build/kchat
if [ "$(uname -s)" = Darwin ]; then
    # AVFoundation and Speech check the running bundle's purpose strings.
    bundle=build/dev/KChat.app
    contents="$bundle/Contents"
    mkdir -p "$contents/MacOS" "$contents/Resources/zh-Hans.lproj"
    if [ ! -x "$contents/MacOS/kchat" ] || [ build/kchat -nt "$contents/MacOS/kchat" ] ||
       [ assets/Info.plist -nt "$contents/Info.plist" ] || [ assets/KChat.icns -nt "$contents/Resources/KChat.icns" ] ||
       [ assets/zh-Hans.lproj/InfoPlist.strings -nt "$contents/Resources/zh-Hans.lproj/InfoPlist.strings" ] ||
       [ -L "$contents/Resources/kasr/zh.tzf" ] || ! cmp -s build/kasr/zh.tzf "$contents/Resources/kasr/zh.tzf"; then
        cp -f build/kchat "$contents/MacOS/kchat"
        cp -f assets/Info.plist "$contents/Info.plist"
        plutil -replace CFBundleIdentifier -string com.kense-labs.kchat.dev "$contents/Info.plist"
        cp -f assets/KChat.icns "$contents/Resources/KChat.icns"
        cp -f assets/zh-Hans.lproj/InfoPlist.strings "$contents/Resources/zh-Hans.lproj/"
        KCHAT_KASR_MODEL="$KCHAT_DIR/build/kasr/zh.tzf" bash scripts/ci/stage-kasr.sh "$contents/Resources/kasr"
        codesign --force --sign - --entitlements assets/entitlements.plist "$bundle"
    fi
    client="$contents/MacOS/kchat"
fi
KCHAT_DEV=1 KCHAT_SERVER_URL="${KCHAT_SERVER_URL:-http://127.0.0.1:9000}" "$client" --dev ${APP_ARGS[@]+"${APP_ARGS[@]}"}
