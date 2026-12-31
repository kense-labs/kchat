#!/bin/bash
# Build and install the matching debug app and test APK on one disposable AVD.
set -euo pipefail
cd "$(dirname "$0")/.."

serial="${KCHAT_TEST_EMULATOR:-}"
if [[ ! "$serial" =~ ^emulator-[0-9]+$ || "${KCHAT_DISPOSABLE_EMULATOR:-}" != 1 ]]; then
    echo 'Set KCHAT_TEST_EMULATOR=emulator-PORT and KCHAT_DISPOSABLE_EMULATOR=1 for a fresh disposable Android emulator.' >&2
    exit 2
fi

if [[ -z "${ANDROID_HOME:-}" ]]; then
    ANDROID_HOME="${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}"
    if [[ ! -d "$ANDROID_HOME" && -d "$HOME/Android/Sdk" ]]; then ANDROID_HOME="$HOME/Android/Sdk"; fi
fi
export ANDROID_HOME
export PATH="$ANDROID_HOME/platform-tools:$PATH:$HOME/.local/bin:/opt/homebrew/bin"
if [[ -z "${JAVA_HOME:-}" && -x /opt/homebrew/opt/openjdk@21/bin/java ]]; then
    export JAVA_HOME=/opt/homebrew/opt/openjdk@21
fi
K_BIN="${K:-${K_BIN:-}}"
if [[ -z "$K_BIN" ]]; then
    if [[ -x ../klang/build/k ]]; then K_BIN=../klang/build/k; else K_BIN=k; fi
fi
KMOBILE="${KMOBILE:-../kmobile/build/kmobile}"
GRADLE="${GRADLE:-gradle}"
for exe in "$K_BIN" "$KMOBILE" "$GRADLE" python3 adb kact kfik; do
    command -v "$exe" >/dev/null || { echo "Required executable missing: $exe" >&2; exit 1; }
done
K_BIN=$(python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$(command -v "$K_BIN")")
export K_BIN K_OFFLINE=1
export K="$K_BIN"
# The default test uses the loopback gateway only. Never load a Firebase project.
unset KMOBILE_FCM_CONFIG
bash scripts/ci/stage-kasr.sh build/kasr
export KMOBILE_BUNDLE_FILE="$PWD/build/kasr/zh.tzf"
probe="$(cd ../kmobile/tests/android-ime && pwd)/probe.gradle"
test -f "$probe"

check_disposable_emulator() {
    local packages configuration
    if [[ "$(adb -s "$serial" shell getprop ro.kernel.qemu)" != 1 ||
          "$(adb -s "$serial" shell getprop sys.boot_completed)" != 1 ]]; then
        echo 'The selected target must be a booted Android emulator.' >&2
        exit 1
    fi
    # openInline checks the actual IME inset before editing a mention. A
    # physical keyboard can suppress Gboard even when text injection works.
    configuration=$(adb -s "$serial" shell cmd activity get-config)
    if [[ "$configuration" == *-keysexposed-qwerty-* || "$configuration" == *-keysexposed-12key-* ]]; then
        if [[ "$(adb -s "$serial" shell settings --user current get secure show_ime_with_hard_keyboard)" != 1 ]]; then
            echo "The inline editor test requires a visible on-screen keyboard on $serial." >&2
            echo "Enable 'Show on-screen keyboard' under Physical keyboard on this disposable emulator, or use an AVD without a hardware keyboard." >&2
            exit 1
        fi
    fi
    packages=$(adb -s "$serial" shell pm list packages com.kense_labs.kchat)
    if grep -Fxq 'package:com.kense_labs.kchat' <<<"$packages"; then
        if ! adb -s "$serial" shell "run-as com.kense_labs.kchat sh -c 'test ! -e files/wallets && test ! -s files/session.json'"; then
            echo 'Use a fresh emulator without a wallet, saved session or existing release app.' >&2
            exit 1
        fi
    fi
}

check_disposable_emulator
python3 -B scripts/check_e2e_ports.py "${KACT_PORT:-10482}"
# Generate the Gradle host and native libraries first, then assemble both APKs
# in one offline Gradle invocation. The musl CI fallback cannot run on Android.
mkdir -p build/android-ui-live
"$KMOBILE" build --dir . --target android-so | tee build/android-ui-live/native.log
grep -Fq 'Android NDK Bionic ABI' build/android-ui-live/native.log || {
    echo 'A runnable Android build requires the Android NDK.' >&2
    exit 1
}
project=build/mobile/android
"$GRADLE" --offline -p "$project" -I "$probe" assembleDebug assembleDebugAndroidTest
apk="$project/app/build/outputs/apk"
test -s "$apk/debug/app-debug.apk"
python3 -B scripts/ci/check-kasr.py "$apk/debug/app-debug.apk"
test -s "$apk/androidTest/debug/app-debug-androidTest.apk"
check_disposable_emulator
adb -s "$serial" install -r "$apk/debug/app-debug.apk"
adb -s "$serial" install -r -t "$apk/androidTest/debug/app-debug-androidTest.apk"
exec scripts/android-ui-live.sh
