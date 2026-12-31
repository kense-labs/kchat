#!/bin/bash
# Run on a dedicated, disposable, booted arm64 AVD with default network settings.
# Uses only the local gateway and a fresh KAct database. Never selects a phone.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
K="${K:-k}"
port="${KACT_PORT:-10481}"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export PATH="$sdk/platform-tools:$PATH"
ndk="${ANDROID_NDK_HOME:-$sdk/ndk/27.2.12479018}"
compiler="$ndk/toolchains/llvm/prebuilt/$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64/bin/aarch64-linux-android28-clang"
# Pin setup, probes and cleanup to the same disposable emulator.
emulator_serial="${KCHAT_TEST_EMULATOR:-$(adb -e get-serialno)}"
[[ "$emulator_serial" =~ ^emulator-[0-9]+$ ]] || { echo "Select a disposable emulator with KCHAT_TEST_EMULATOR" >&2; exit 1; }
[[ "$(adb -s "$emulator_serial" shell getprop ro.kernel.qemu)" == 1 && "$(adb -s "$emulator_serial" shell getprop ro.product.cpu.abi)" == arm64-v8a ]]
[[ "$(adb -s "$emulator_serial" shell cmd connectivity airplane-mode)" == disabled ]]
[[ "$(adb -s "$emulator_serial" shell settings get global mobile_data)" == 1 ]]
wifi=$(adb -s "$emulator_serial" shell settings get global wifi_on)
dir=build/android-live
mkdir -p "$dir"
"$K" verify --locked --offline android_live.k --solver builtin --stats >"$dir/verify.log"
"$K" --locked --offline --standalone --stack-reserve 64M -o "$dir/probe.c" android_live.k
"$compiler" -O1 -w "$dir/probe.c" -llog -lm -o "$dir/probe"
make K="$K" build-server
python3 -B scripts/check_e2e_ports.py "$port"
test_dir=$(mktemp -d "$PWD/$dir/run.XXXXXXXX")
remote="/data/local/tmp/kchat-live-$$"
log="$dir/result.log"
: >"$log"
cleanup() {
    adb -s "$emulator_serial" shell cmd connectivity airplane-mode disable || true
    adb -s "$emulator_serial" emu network delay none || true
    if [[ "$wifi" == 1 ]]; then adb -s "$emulator_serial" shell svc wifi enable || true; fi
    adb -s "$emulator_serial" shell rm -f "$remote" || true
    if [[ -n "${probe_pid:-}" ]]; then kill "$probe_pid" 2>/dev/null || true; fi
    if kill -0 "$supervisor" 2>/dev/null; then (cd "$test_dir" && kact down --port "$port") || kill "$supervisor" || true; fi
    wait "$supervisor" || true
    rm -r "$test_dir"
}
mkdir "$test_dir/build"
for item in kact.kcl gateway build/kchat-server build/wallet; do
    ln -s "$PWD/$item" "$test_dir/$item"
done
(
    cd "$test_dir"
    export KCHAT_ADMIN_INITIAL_PASSWORD="$(python3 -c 'import secrets;print(secrets.token_urlsafe(24))')"
    export KCHAT_STORAGE_BACKEND=local KCHAT_DATABASE_URL="$test_dir/kchat.db" KCHAT_STORAGE_DIR="$test_dir/objects"
    exec kact up --port "$port" --arg db_path="$test_dir/kchat.db"
) >"$dir/kact.log" 2>&1 &
supervisor=$!
trap cleanup EXIT
sleep 2
kill -0 "$supervisor"
(cd "$test_dir" && kact wait --port "$port" --timeout 120)
test -s "$test_dir/kchat.db"
adb -s "$emulator_serial" push "$dir/probe" "$remote"
adb -s "$emulator_serial" shell svc wifi disable
adb -s "$emulator_serial" emu network delay 150:250
adb -s "$emulator_serial" emu network status
sleep 3
adb -s "$emulator_serial" shell "ulimit -s 65536 && $remote" >"$log" 2>&1 &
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
adb -s "$emulator_serial" shell cmd connectivity airplane-mode enable
sleep 2
if adb -s "$emulator_serial" shell ip route get 10.0.2.2; then echo "Emulator still has a route"; exit 1; fi
await_stage 'offline message queued'
sleep 4
adb -s "$emulator_serial" shell cmd connectivity airplane-mode disable
await_stage 'android_live: PASS'
wait "$probe_pid"
probe_pid=
cat "$log"
