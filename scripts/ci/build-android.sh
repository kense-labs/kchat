#!/usr/bin/env bash
# KChat Android Release Packaging Script (Pure-K via kmobile KMOB v3)
# Produces Desktop-version-aligned, signed, -O2 optimized Android release installers:
#   - dist/KChat-v<VERSION>-android-universal.apk  (arm64-v8a + x86_64)
#   - dist/KChat-v<VERSION>-android-arm64.apk      (arm64-v8a lean phone APK)
#   - dist/KChat-v<VERSION>-android.aab            (Google Play App Bundle)
#   - dist/KChat-v<VERSION>-android.sha256         (verified SHA-256 manifest)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
bash "$ROOT/scripts/ci/stage-kasr.sh" "$ROOT/build/kasr"
export KMOBILE_BUNDLE_FILE="$ROOT/build/kasr/zh.tzf"
VERSION="${VERSION:-0.2.32}"
K_BIN="${K_BIN:-$(if [ -x "$ROOT/../klang/build/k" ]; then echo "$ROOT/../klang/build/k"; else command -v k; fi)}"
KMOBILE_BIN="${KMOBILE_BIN:-$ROOT/../kmobile/build/kmobile}"
ANDROID_SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
BUILD_TOOLS_DIR="${ANDROID_BUILD_TOOLS:-$(ls -d "$ANDROID_SDK"/build-tools/* 2>/dev/null | sort -V | tail -n 1)}"
JDK21_HOME="${JDK21_HOME:-/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home}"

export PATH="$(dirname "$K_BIN"):/opt/homebrew/bin:$HOME/.local/bin:$PATH"
export K_BIN K_OFFLINE=1

cd "$ROOT"

# 1. Fail-closed version alignment guard against Desktop k.kcl, release_info.k & kmobile.kcl
KCL_VER="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/k.kcl" | head -n 1)"
APP_VER="$(sed -n 's/^const APP_VERSION[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/src/domain/release_info.k" | head -n 1)"
MOB_VER="$(sed -n 's/^[[:space:]]*version_name[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/kmobile.kcl" | head -n 1)"
MOB_CODE="$(sed -n 's/^[[:space:]]*version_code[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$ROOT/kmobile.kcl" | head -n 1)"

if [ "$KCL_VER" != "$VERSION" ] || [ "$APP_VER" != "$VERSION" ] || [ "$MOB_VER" != "$VERSION" ]; then
  echo "[android-release] ERROR: version mismatch! expected=$VERSION k.kcl=$KCL_VER release_info.k=$APP_VER kmobile.kcl=$MOB_VER" >&2
  exit 1
fi
[ -n "$MOB_CODE" ] || { echo "[android-release] ERROR: missing version_code in kmobile.kcl" >&2; exit 1; }
[ -x "$KMOBILE_BIN" ] || { echo "[android-release] ERROR: kmobile binary not found: $KMOBILE_BIN" >&2; exit 1; }
[ -d "$BUILD_TOOLS_DIR" ] || { echo "[android-release] ERROR: Android SDK build-tools not found under $ANDROID_SDK" >&2; exit 1; }
[ -d "$JDK21_HOME" ] || { echo "[android-release] ERROR: OpenJDK 21 not found at $JDK21_HOME" >&2; exit 1; }

echo "[android-release] KChat v${VERSION} (versionCode=${MOB_CODE}) | K=$("$K_BIN" --version 2>&1 | head -n 1)"

# 2. Persistent Kense Labs Android Release Keystore (stored strictly outside repo at ~/.config/kense-signing/)
SIGN_DIR="$HOME/.config/kense-signing"
KEYSTORE_PATH="${KMOBILE_KEYSTORE_PATH:-$SIGN_DIR/kchat-android-release.jks}"
KEY_ALIAS="${KMOBILE_KEY_ALIAS:-kchat-release}"
ANDROID_ENV="$SIGN_DIR/android-env.sh"

mkdir -p "$SIGN_DIR"
chmod 700 "$SIGN_DIR"

if [ -f "$ANDROID_ENV" ]; then
  # shellcheck disable=SC1090
  source "$ANDROID_ENV"
fi

if [ ! -f "$KEYSTORE_PATH" ]; then
  if [ -z "${KMOBILE_KEYSTORE_PASS:-}" ]; then
    KMOBILE_KEYSTORE_PASS="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
  fi
  KMOBILE_KEY_PASS="${KMOBILE_KEY_PASS:-$KMOBILE_KEYSTORE_PASS}"
  echo "[android-release] generating persistent RSA-4096 release keystore at $KEYSTORE_PATH ..."
  JAVA_HOME="$JDK21_HOME" "$JDK21_HOME/bin/keytool" -genkeypair -v \
    -keystore "$KEYSTORE_PATH" \
    -storetype PKCS12 \
    -alias "$KEY_ALIAS" \
    -keyalg RSA -keysize 4096 -sigalg SHA256withRSA \
    -validity 9125 \
    -storepass "$KMOBILE_KEYSTORE_PASS" \
    -keypass "$KMOBILE_KEY_PASS" \
    -dname "CN=KChat, OU=Kense Labs, O=Kense Labs, L=San Francisco, ST=CA, C=US" >/dev/null 2>&1
  chmod 600 "$KEYSTORE_PATH"
  cat > "$ANDROID_ENV" <<EOF
export KMOBILE_KEYSTORE_PATH="$KEYSTORE_PATH"
export KMOBILE_KEY_ALIAS="$KEY_ALIAS"
export KMOBILE_KEYSTORE_PASS="$KMOBILE_KEYSTORE_PASS"
export KMOBILE_KEY_PASS="$KMOBILE_KEY_PASS"
EOF
  chmod 600 "$ANDROID_ENV"
fi

export KMOBILE_KEYSTORE_PASS="${KMOBILE_KEYSTORE_PASS:?missing KMOBILE_KEYSTORE_PASS (set env or check $ANDROID_ENV)}"
export KMOBILE_KEY_PASS="${KMOBILE_KEY_PASS:-$KMOBILE_KEYSTORE_PASS}"

mkdir -p "$ROOT/dist"
T0=$(date +%s)

# 3. Build Universal Signed Release APK (arm64-v8a + x86_64, -O2)
echo "[android-release] [1/3] building universal release APK (arm64-v8a + x86_64, -O2)..."
env -u JAVA_HOME "$KMOBILE_BIN" build --dir "$ROOT" --target android-apk-release \
  --version "$VERSION" --version-code "$MOB_CODE" \
  --abis "arm64-v8a,x86_64" \
  --keystore "$KEYSTORE_PATH" --key-alias "$KEY_ALIAS"
UNIV_APK="$ROOT/dist/KChat-v${VERSION}-android-universal.apk"
cp -f "$ROOT/build/mobile/android/app/build/outputs/apk/release/app-release.apk" "$UNIV_APK"

# 4. Build Google Play Signed Release AAB (arm64-v8a + x86_64, -O2)
echo "[android-release] [2/3] building Google Play release AAB (arm64-v8a + x86_64, -O2)..."
env -u JAVA_HOME "$KMOBILE_BIN" build --dir "$ROOT" --target android-aab \
  --version "$VERSION" --version-code "$MOB_CODE" \
  --abis "arm64-v8a,x86_64" \
  --keystore "$KEYSTORE_PATH" --key-alias "$KEY_ALIAS"
REL_AAB="$ROOT/dist/KChat-v${VERSION}-android.aab"
cp -f "$ROOT/build/mobile/android/app/build/outputs/bundle/release/app-release.aab" "$REL_AAB"

# 5. Build Lean ARM64 Signed Release APK (arm64-v8a only for real Android phones, -O2)
echo "[android-release] [3/3] building lean arm64-v8a release APK (-O2)..."
env -u JAVA_HOME "$KMOBILE_BIN" build --dir "$ROOT" --target android-apk-release \
  --version "$VERSION" --version-code "$MOB_CODE" \
  --abis "arm64-v8a" \
  --keystore "$KEYSTORE_PATH" --key-alias "$KEY_ALIAS"
ARM64_APK="$ROOT/dist/KChat-v${VERSION}-android-arm64.apk"
cp -f "$ROOT/build/mobile/android/app/build/outputs/apk/release/app-release.apk" "$ARM64_APK"

python3 -B "$ROOT/scripts/ci/check-kasr.py" "$UNIV_APK" "$REL_AAB" "$ARM64_APK"

# 6. Fail-closed verification: aapt2 manifest metadata + apksigner + jarsigner + SHA256
verify_apk() {
  local apk="$1"
  local expected_abis="$2"
  echo "[android-release] verifying $(basename "$apk") ..."
  local badging
  badging="$("$BUILD_TOOLS_DIR/aapt2" dump badging "$apk")"
  printf '%s\n' "$badging" | grep -Fq "package: name='com.kense_labs.kchat' versionCode='${MOB_CODE}' versionName='${VERSION}'" || {
    echo "[android-release] ERROR: badging version mismatch in $apk" >&2
    printf '%s\n' "$badging" | head -n 5 >&2
    exit 1
  }
  printf '%s\n' "$badging" | grep -Fq "application-label:'KChat'" || {
    echo "[android-release] ERROR: missing application-label:'KChat' in $apk" >&2; exit 1;
  }
  printf '%s\n' "$badging" | grep -qE "(minSdkVersion|sdkVersion):'26'" || {
    echo "[android-release] ERROR: missing minSdkVersion:'26' in $apk" >&2; exit 1;
  }
  printf '%s\n' "$badging" | grep -Fq "targetSdkVersion:'35'" || {
    echo "[android-release] ERROR: missing targetSdkVersion:'35' in $apk" >&2; exit 1;
  }
  local native_line
  native_line="$(printf '%s\n' "$badging" | grep '^native-code:' || true)"
  for abi in $expected_abis; do
    printf '%s\n' "$native_line" | grep -Fq "'$abi'" || {
      echo "[android-release] ERROR: missing ABI '$abi' in $apk ($native_line)" >&2; exit 1;
    }
  done
  JAVA_HOME="$JDK21_HOME" "$BUILD_TOOLS_DIR/apksigner" verify --verbose --print-certs --min-sdk-version 26 "$apk" >/dev/null
}

verify_apk "$UNIV_APK" "arm64-v8a x86_64"
verify_apk "$ARM64_APK" "arm64-v8a"

echo "[android-release] verifying $(basename "$REL_AAB") ..."
JAVA_HOME="$JDK21_HOME" "$JDK21_HOME/bin/jarsigner" -J-Duser.language=en -verify "$REL_AAB" | grep -Fq "jar verified." || {
  echo "[android-release] ERROR: jarsigner verification failed for $REL_AAB" >&2
  exit 1
}

(
  cd "$ROOT/dist"
  shasum -a 256 \
    "KChat-v${VERSION}-android-universal.apk" \
    "KChat-v${VERSION}-android-arm64.apk" \
    "KChat-v${VERSION}-android.aab" > "KChat-v${VERSION}-android.sha256"
  shasum -a 256 -c "KChat-v${VERSION}-android.sha256"
)

T1=$(date +%s)
echo "[android-release] DONE v${VERSION} (versionCode=${MOB_CODE}) in $((T1 - T0))s:"
ls -lh "$UNIV_APK" "$ARM64_APK" "$REL_AAB" "$ROOT/dist/KChat-v${VERSION}-android.sha256"
