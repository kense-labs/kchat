#!/usr/bin/env bash
set -euo pipefail

KCHAT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
KACT_PORT="${KACT_PORT:-10358}"
if [ -z "${K_BIN:-}" ]; then
    if [ -x "$KCHAT_DIR/../klang/build/k" ]; then
        K_BIN="$KCHAT_DIR/../klang/build/k"
    else
        K_BIN="$(command -v k || echo k)"
    fi
fi

STARTED_KACT=0
UP_PID=""
WATCH_PID=""
cleanup() {
    [ -n "$WATCH_PID" ] && kill "$WATCH_PID" >/dev/null 2>&1 || true
    [ -n "$WATCH_PID" ] && wait "$WATCH_PID" >/dev/null 2>&1 || true
    if [ "$STARTED_KACT" -eq 1 ]; then
        (cd "$KCHAT_DIR" && kact down --port "$KACT_PORT" >/dev/null 2>&1 || true)
        [ -n "$UP_PID" ] && kill "$UP_PID" >/dev/null 2>&1 || true
        [ -n "$UP_PID" ] && wait "$UP_PID" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

WANT_BACKEND=1
RUN_E2E=0
DEBUG_MODE=0
HOT_RELOAD=0
DEMO_MODE=0
PAGE_ARG=""
MODAL_ARG=""
APP_ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --no-backend) WANT_BACKEND=0 ;;
        --e2e) RUN_E2E=1 ;;
        --debug) DEBUG_MODE=1; APP_ARGS+=("--debug") ;;
        --hot-reload|--watch) HOT_RELOAD=1; DEBUG_MODE=1; APP_ARGS+=("--debug" "--hot-reload") ;;
        --demo) DEMO_MODE=1; APP_ARGS+=("--demo") ;;
        --page)
            shift
            PAGE_ARG="${1:-}"
            APP_ARGS+=("--page" "$PAGE_ARG")
            ;;
        --modal)
            shift
            MODAL_ARG="${1:-}"
            APP_ARGS+=("--modal" "$MODAL_ARG")
            ;;
        *) APP_ARGS+=("$1") ;;
    esac
    shift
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
    KCHAT_LIVE_E2E=1 "$K_BIN" --locked --offline --debug e2e_live.k
    exit 0
fi

stage_macos_bundle() {
    local bin_src="$1"
    local bundle=build/dev/KChat.app
    local contents="$bundle/Contents"
    mkdir -p "$contents/MacOS" "$contents/Resources/zh-Hans.lproj"
    if [ ! -x "$contents/MacOS/kchat" ] || [ "$bin_src" -nt "$contents/MacOS/kchat" ] ||
       [ assets/Info.plist -nt "$contents/Info.plist" ] || [ assets/KChat.icns -nt "$contents/Resources/KChat.icns" ] ||
       [ assets/zh-Hans.lproj/InfoPlist.strings -nt "$contents/Resources/zh-Hans.lproj/InfoPlist.strings" ] ||
       [ -L "$contents/Resources/kasr/zh.tzf" ] || ! cmp -s build/kasr/zh.tzf "$contents/Resources/kasr/zh.tzf"; then
        cp -f "$bin_src" "$contents/MacOS/kchat"
        cp -f assets/Info.plist "$contents/Info.plist"
        plutil -replace CFBundleIdentifier -string com.kense-labs.kchat.dev "$contents/Info.plist"
        cp -f assets/KChat.icns "$contents/Resources/KChat.icns"
        cp -f assets/zh-Hans.lproj/InfoPlist.strings "$contents/Resources/zh-Hans.lproj/"
        KCHAT_KASR_MODEL="$KCHAT_DIR/build/kasr/zh.tzf" bash scripts/ci/stage-kasr.sh "$contents/Resources/kasr"
        codesign --force --sign - --entitlements assets/entitlements.plist "$bundle" >/dev/null 2>&1 || true
    fi
}

build_hot_dylib() {
    local out_dylib="$1"
    local tmp_c="$KCHAT_DIR/build/dev/kchat_app_hot.c"
    "$K_BIN" --locked --offline --debug -O0 --standalone -o "$tmp_c" main.k
    cat >> "$tmp_c" <<'EOF'

int32_t kchat_hot_entry(int32_t attach) {
    static char arg0[] = "kchat";
    char *argv[2] = { arg0, NULL };
    k_program_init(1, argv);
    int32_t rc = kchat_hot_run_g(attach, 0);
    k_rt_stop();
    return rc;
}
EOF
    cc -dynamiclib -O0 -w -Wno-int-conversion -undefined dynamic_lookup "$tmp_c" -o "$out_dylib" -lm -pthread -lsqlite3
}

if [ "$HOT_RELOAD" -eq 0 ]; then
    make K="$K_BIN" build-client
    client=./build/kchat
    if [ "$(uname -s)" = Darwin ]; then
        stage_macos_bundle build/kchat
        client="build/dev/KChat.app/Contents/MacOS/kchat"
    fi
    env KCHAT_DEV=1 KCHAT_DEBUG="$DEBUG_MODE" \
        ${KCHAT_SERVER_URL:+KCHAT_SERVER_URL="$KCHAT_SERVER_URL"} \
        "$client" --dev ${APP_ARGS[@]+"${APP_ARGS[@]}"}
    exit $?
fi

mkdir -p build/dev
rm -f build/dev/libkchat_app_*.dylib build/dev/hot_state.json

# Build persistent native window host once (holds OS window + Metal GPU swapchain).
if [ ! -x build/dev/kchat-dev-host ] || [ dev_host.k -nt build/dev/kchat-dev-host ] ||
   [ scripts/ci/dev-host-cc.sh -nt build/dev/kchat-dev-host ]; then
    echo "[kchat:hot-reload] building persistent dev host (build/dev/kchat-dev-host)..."
    bash scripts/ci/build-client-offline.sh --target dev_host.k build/dev/kchat-dev-host "$K_BIN" --debug -O0 --cc "$KCHAT_DIR/scripts/ci/dev-host-cc.sh"
fi

host_bin="$KCHAT_DIR/build/dev/kchat-dev-host"
if [ "$(uname -s)" = Darwin ]; then
    stage_macos_bundle build/dev/kchat-dev-host
    host_bin="$KCHAT_DIR/build/dev/KChat.app/Contents/MacOS/kchat"
fi

HOT_STATE="$KCHAT_DIR/build/dev/hot_state.json"
HOT_SIG="$KCHAT_DIR/build/dev/hot_reload.sig"
HOT_DYLIB_FILE="$KCHAT_DIR/build/dev/current_dylib.txt"
INITIAL_DYLIB="$KCHAT_DIR/build/dev/libkchat_app_0.dylib"

echo "[kchat:hot-reload] compiling initial hot-reloadable page module..."
build_hot_dylib "$INITIAL_DYLIB"
printf '%s\n' "$INITIAL_DYLIB" > "$HOT_DYLIB_FILE"
printf '0\n' > "$HOT_SIG"

source_stamp() {
    python3 - "$KCHAT_DIR" <<'PY'
import os, sys
root = sys.argv[1]
latest = 0.0
for rel in ("main.k", "k.kcl", "k.lock"):
    p = os.path.join(root, rel)
    if os.path.isfile(p):
        latest = max(latest, os.path.getmtime(p))
for d in ("src", "assets"):
    base = os.path.join(root, d)
    for cur, _, files in os.walk(base):
        for fn in files:
            if fn.endswith((".k", ".png", ".icns", ".plist", ".strings", ".ttf", ".otf")):
                latest = max(latest, os.path.getmtime(os.path.join(cur, fn)))
print(f"{latest:.6f}")
PY
}

# Background watcher: compiles libkchat_app_<gen>.dylib while the OS window stays live.
(
    last_ts="$(source_stamp)"
    gen=0
    while true; do
        sleep 0.5
        cur_ts="$(source_stamp)"
        if [ "$cur_ts" != "$last_ts" ]; then
            last_ts="$cur_ts"
            next_gen=$((gen + 1))
            next_dylib="$KCHAT_DIR/build/dev/libkchat_app_${next_gen}.dylib"
            echo "[kchat:hot-reload] source change detected, compiling module #${next_gen} (-O0)..."
            if build_hot_dylib "$next_dylib" >/tmp/kchat-hot-build.log 2>&1; then
                gen="$next_gen"
                printf '%s\n' "$next_dylib" > "$HOT_DYLIB_FILE"
                printf '%s\n' "$gen" > "$HOT_SIG"
                old_gen=$((gen - 3))
                if [ "$old_gen" -ge 0 ]; then
                    rm -f "$KCHAT_DIR/build/dev/libkchat_app_${old_gen}.dylib"
                fi
                echo "[kchat:hot-reload] module #${gen} ready -> hot-swapping in-process (zero restart)"
            else
                echo "[kchat:hot-reload] build failed (keeping current window live):" >&2
                tail -n 20 /tmp/kchat-hot-build.log >&2
            fi
        fi
    done
) &
WATCH_PID=$!

echo "[kchat:dev] debug + ZERO-RESTART in-process hot-reload active (watching main.k, src/, assets/; Cmd+Shift+R manual reload)"
KCHAT_HOT_DYLIB_FILE="$HOT_DYLIB_FILE" \
    KCHAT_DEV=1 KCHAT_DEBUG=1 KCHAT_HOT_RELOAD=1 \
    KCHAT_DEMO="$DEMO_MODE" \
    KCHAT_PAGE="$PAGE_ARG" \
    KCHAT_MODAL="$MODAL_ARG" \
    KCHAT_HOT_RELOAD_STATE="$HOT_STATE" \
    KCHAT_HOT_RELOAD_SIGNAL="$HOT_SIG" \
    ${KCHAT_SERVER_URL:+KCHAT_SERVER_URL="$KCHAT_SERVER_URL"} \
    "$host_bin"
