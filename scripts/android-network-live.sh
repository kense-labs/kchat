#!/bin/bash
# Run on a dedicated, disposable, booted arm64 AVD with default network settings.
# Uses only the local gateway and a fresh KAct database. Never selects a phone.
set -euo pipefail
cd "$(dirname "$0")/.."
K="${K:-k}"
port="${KACT_PORT:-10481}"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export PATH="$sdk/platform-tools:$PATH"
ndk="${ANDROID_NDK_HOME:-$sdk/ndk/27.2.12479018}"
compiler="$ndk/toolchains/llvm/prebuilt/$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64/bin/aarch64-linux-android28-clang"
[[ "$(adb -e shell getprop ro.kernel.qemu)" == 1 && "$(adb -e shell getprop ro.product.cpu.abi)" == arm64-v8a ]]
[[ "$(adb -e shell cmd connectivity airplane-mode)" == disabled ]]
[[ "$(adb -e shell settings get global mobile_data)" == 1 ]]
wifi=$(adb -e shell settings get global wifi_on)
dir=build/android-live
mkdir -p "$dir"
"$K" verify --locked --offline android_live.k --solver builtin --stats >"$dir/verify.log"
"$K" --locked --offline --standalone --stack-reserve 64M -o "$dir/probe.c" android_live.k
"$compiler" -O1 -w "$dir/probe.c" -llog -lm -o "$dir/probe"
make K="$K" build
test_dir=$(mktemp -d "$dir/run.XXXXXXXX")
remote="/data/local/tmp/kchat-live-$$"
log="$dir/result.log"
: >"$log"
cleanup() {
    adb -e shell cmd connectivity airplane-mode disable || true
    adb -e emu network delay none || true
    if [[ "$wifi" == 1 ]]; then adb -e shell svc wifi enable || true; fi
    adb -e shell rm -f "$remote" || true
    if [[ -n "${probe_pid:-}" ]]; then kill "$probe_pid" 2>/dev/null || true; fi
    if kill -0 "$supervisor" 2>/dev/null; then kact down --port "$port" || kill "$supervisor" || true; fi
    wait "$supervisor" || true
    rm -r "$test_dir"
}
KCHAT_STORAGE_BACKEND=local KCHAT_DATABASE_URL="$test_dir/kchat.db" kact up --port "$port" --arg db_path="$test_dir/kchat.db" >"$dir/kact.log" 2>&1 &
supervisor=$!
trap cleanup EXIT
sleep 2
kill -0 "$supervisor"
kact wait --port "$port" --timeout 120
test -s "$test_dir/kchat.db"
adb -e push "$dir/probe" "$remote"
adb -e shell svc wifi disable
adb -e emu network delay 150:250
adb -e emu network status
sleep 3
adb -e shell "ulimit -s 65536 && $remote" >"$log" 2>&1 &
probe_pid=$!
await_stage() {
    for ((n=0; n<100; n++)); do
        if grep -q "$1" "$log"; then return 0; fi
        if ! kill -0 "$probe_pid" 2>/dev/null; then break; fi
        sleep 1
    done
    cat "$log"
    return 1
}
await_stage 'waiting for emulator network loss'
adb -e shell cmd connectivity airplane-mode enable
sleep 2
if adb -e shell ip route get 10.0.2.2; then echo "Emulator still has a route"; exit 1; fi
await_stage 'offline message queued'
sleep 4
adb -e shell cmd connectivity airplane-mode disable
await_stage 'android_live: PASS'
wait "$probe_pid"
probe_pid=
cat "$log"
