#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
# Apple Silicon builds previously inherited the host SDK and stamped minos 27.2,
# which Launch Services rejects on earlier macOS with error -10825.
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-13.3}"
ARCH="${1:?usage: build-macos.sh <arm64|x64>}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [ -z "${K_BIN:-}" ]; then
  if [ -x "$ROOT/../klang/build/k" ]; then
    K_BIN="$ROOT/../klang/build/k"
  else
    K_BIN="k"
  fi
fi
STAGE="${KCHAT_STAGE:-$HOME/.cache/kchat-cross-stage}"
if [ -f "$HOME/.config/kense-signing/env.sh" ]; then
  # shellcheck disable=SC1091
  source "$HOME/.config/kense-signing/env.sh"
fi

VERSION="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/k.kcl" | head -n 1)"
VERSION="${VERSION:-0.2.35}"
DIST="$ROOT/dist"
SIGN_ID="${MACOS_SIGN_IDENTITY:-${APPLE_SIGNING_IDENTITY:-Developer ID Application: Lijin Zhu (5L9P7TS6DM)}}"
REQUIRE_SIGNED="${REQUIRE_MACOS_SIGNED:-1}"
DO_NOTARIZE="${MACOS_NOTARIZE:-1}"

mkdir -p "$DIST" "$ROOT/build/macos-$ARCH"
cd "$ROOT"

check_macos_minos() {
  local binary="$1"
  local minos
  minos="$(otool -l "$binary" | awk '/LC_BUILD_VERSION/{want=1} want && $1=="minos"{print $2; exit}')"
  if [ "$minos" != "$MACOSX_DEPLOYMENT_TARGET" ]; then
    echo "[macos-$ARCH] ERROR: $binary minos is ${minos:-missing}, expected $MACOSX_DEPLOYMENT_TARGET" >&2
    exit 1
  fi
  echo "[macos-$ARCH] $binary minos $minos"
}

OUT_BIN_DIR="$ROOT/build/macos-$ARCH/bin"
mkdir -p "$OUT_BIN_DIR"
if [ "$ARCH" = x64 ]; then
  export KCHAT_KASR_MODEL="$STAGE/assets/kasr/zh.tzf"
fi
bash scripts/ci/stage-kasr.sh "$OUT_BIN_DIR/kasr"

if [ "$ARCH" = "arm64" ]; then
  # A newer development executable may have been built with debug checks.
  # Let the compiler check its own cache for the requested release flags.
  bash scripts/ci/build-client-offline.sh --release "$K_BIN"
  "$K_BIN" build --locked --offline server_main.k -O2 -o "$OUT_BIN_DIR/kchat-server"
  for binary in "$OUT_BIN_DIR/kchat" "$OUT_BIN_DIR/kchat-server"; do
    file "$binary" | grep -q "arm64"
  done
  echo "[macos-arm64] running Metal GPU smoke test ..."
  "$OUT_BIN_DIR/kchat" --smoke
  check_macos_minos "$OUT_BIN_DIR/kchat"
  check_macos_minos "$OUT_BIN_DIR/kchat-server"
elif [ "$ARCH" = "x64" ]; then
  # shellcheck source=native-gfx.sh
  source "$ROOT/scripts/ci/native-gfx.sh"
  gfx_require_stage "$STAGE"
  XOUT="$STAGE/darwin-x64"
  mkdir -p "$XOUT/cmake" "$XOUT/bin"
  if gfx_build_needed "$XOUT/cmake" libk_gfx.a libk_audio.a libk_ui.a SDL/libSDL3.a; then
    gfx_reset_build "$XOUT"
    cmake -S "$STAGE/native/k-gfx" -B "$XOUT/cmake" -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_OSX_ARCHITECTURES=x86_64 \
      -DCMAKE_OSX_DEPLOYMENT_TARGET=13.3 \
      -DFETCHCONTENT_BASE_DIR="$STAGE/native/deps" \
      -DFETCHCONTENT_SOURCE_DIR_K_SDL="$STAGE/native/deps/k_sdl-src" \
      -DFETCHCONTENT_SOURCE_DIR_K_NUKLEAR="$STAGE/native/deps/k_nuklear-src" \
      -DFETCHCONTENT_FULLY_DISCONNECTED=ON
    cmake --build "$XOUT/cmake" --target k_gfx k_audio k_ui -j 8
    gfx_stamp "$XOUT/cmake"
  fi
  CC_WRAP=()
  if command -v ccache >/dev/null 2>&1; then
    CC_WRAP=(ccache)
  fi
  PID_SRV=""
  PID_CLI=""
  if [ "${FORCE_REBUILD:-0}" = "1" ] || [ ! -x "$XOUT/bin/kchat-server" ] || [ "$STAGE/src/kchat_server.c" -nt "$XOUT/bin/kchat-server" ]; then
    ${CC_WRAP[@]+"${CC_WRAP[@]}"} /usr/bin/cc -arch x86_64 -mmacosx-version-min=13.3 -O2 -w -Wno-int-conversion \
      "$STAGE/src/kchat_server.c" -o "$XOUT/bin/kchat-server" -lm -pthread &
    PID_SRV=$!
  fi
  if ! gfx_stamp_matches "$XOUT/bin" || [ ! -x "$XOUT/bin/kchat" ] || [ "$STAGE/src/kchat_client.c" -nt "$XOUT/bin/kchat" ]; then
    RT_C="$XOUT/k_runtime.c"
    "$K_BIN" --emit-runtime "$RT_C"
    if [ -f "$RT_C" ]; then
      "$K_BIN" --locked --offline -O2 -o "$XOUT/kchat_client_prog.c" "$ROOT/main.k"
      ${CC_WRAP[@]+"${CC_WRAP[@]}"} /usr/bin/cc -arch x86_64 -mmacosx-version-min=13.3 -O2 -w -c "$RT_C" -o "$XOUT/k_runtime.o"
      ${CC_WRAP[@]+"${CC_WRAP[@]}"} /usr/bin/cc -arch x86_64 -mmacosx-version-min=13.3 -O2 -w \
        "$XOUT/kchat_client_prog.c" "$XOUT/k_runtime.o" \
        "$XOUT/cmake/libk_gfx.a" "$XOUT/cmake/libk_audio.a" "$XOUT/cmake/SDL/libSDL3.a" "$XOUT/cmake/libk_ui.a" \
        -framework CoreMedia -framework CoreVideo -framework Cocoa \
        -Xlinker -weak_framework -Xlinker UniformTypeIdentifiers \
        -framework IOKit -framework ForceFeedback -framework Carbon \
        -framework CoreAudio -framework AudioToolbox -framework AVFoundation \
        -framework Foundation -framework GameController -framework Metal \
        -framework QuartzCore -Xlinker -weak_framework -Xlinker CoreHaptics \
        -lm -pthread -o "$XOUT/bin/kchat" &
      PID_CLI=$!
    else
      ${CC_WRAP[@]+"${CC_WRAP[@]}"} /usr/bin/cc -arch x86_64 -mmacosx-version-min=13.3 -O2 -w -Wno-int-conversion \
        "$STAGE/src/kchat_client.c" \
        "$XOUT/cmake/libk_gfx.a" "$XOUT/cmake/libk_audio.a" "$XOUT/cmake/SDL/libSDL3.a" "$XOUT/cmake/libk_ui.a" \
        -framework CoreMedia -framework CoreVideo -framework Cocoa \
        -Xlinker -weak_framework -Xlinker UniformTypeIdentifiers \
        -framework IOKit -framework ForceFeedback -framework Carbon \
        -framework CoreAudio -framework AudioToolbox -framework AVFoundation \
        -framework Foundation -framework GameController -framework Metal \
        -framework QuartzCore -Xlinker -weak_framework -Xlinker CoreHaptics \
        -lm -pthread -o "$XOUT/bin/kchat" &
      PID_CLI=$!
    fi
  fi
  [ -n "$PID_SRV" ] && wait "$PID_SRV"
  if [ -n "$PID_CLI" ]; then
    wait "$PID_CLI"
    gfx_stamp "$XOUT/bin"
  fi
  cp -f "$XOUT/bin/kchat" "$OUT_BIN_DIR/kchat"
  cp -f "$XOUT/bin/kchat-server" "$OUT_BIN_DIR/kchat-server"
  bash scripts/ci/stage-kasr.sh "$XOUT/bin/kasr"
  file "$OUT_BIN_DIR/kchat" "$OUT_BIN_DIR/kchat-server" | grep -q "x86_64"
  echo "[macos-x64] running Metal GPU smoke test under Rosetta 2 ..."
  arch -x86_64 "$OUT_BIN_DIR/kchat" --smoke
  check_macos_minos "$OUT_BIN_DIR/kchat"
  check_macos_minos "$OUT_BIN_DIR/kchat-server"
else
  echo "unsupported macOS arch: $ARCH" >&2
  exit 1
fi

APP_STAGE="$ROOT/build/macos-$ARCH/pkg"
rm -rf "$APP_STAGE"
mkdir -p "$APP_STAGE/KChat.app/Contents/MacOS" "$APP_STAGE/KChat.app/Contents/Resources"
cp -f "$OUT_BIN_DIR/kchat" "$APP_STAGE/KChat.app/Contents/MacOS/kchat"
cp -f "$OUT_BIN_DIR/kchat-server" "$APP_STAGE/KChat.app/Contents/MacOS/kchat-server"
cp -f "$ROOT/assets/KChat.icns" "$APP_STAGE/KChat.app/Contents/Resources/KChat.icns"
cp -f "$ROOT/assets/Info.plist" "$APP_STAGE/KChat.app/Contents/Info.plist"
cp -R "$ROOT/assets/zh-Hans.lproj" "$APP_STAGE/KChat.app/Contents/Resources/"
KCHAT_KASR_MODEL="$OUT_BIN_DIR/kasr/zh.tzf" bash scripts/ci/stage-kasr.sh "$APP_STAGE/KChat.app/Contents/Resources/kasr"
chmod +x "$APP_STAGE/KChat.app/Contents/MacOS/kchat" "$APP_STAGE/KChat.app/Contents/MacOS/kchat-server"
check_macos_minos "$APP_STAGE/KChat.app/Contents/MacOS/kchat"
check_macos_minos "$APP_STAGE/KChat.app/Contents/MacOS/kchat-server"
plist_min="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP_STAGE/KChat.app/Contents/Info.plist")"
if [ "$plist_min" != "$MACOSX_DEPLOYMENT_TARGET" ]; then
  echo "[macos-$ARCH] ERROR: Info.plist LSMinimumSystemVersion is ${plist_min:-missing}, expected $MACOSX_DEPLOYMENT_TARGET" >&2
  exit 1
fi

notary_submit() {
  local artifact="$1"
  if [ -n "${APPLE_API_KEY_PATH:-}" ] && [ -n "${APPLE_API_KEY_ID:-}" ] && [ -n "${APPLE_API_ISSUER_ID:-}" ]; then
    xcrun notarytool submit "$artifact" \
      --key "$APPLE_API_KEY_PATH" \
      --key-id "$APPLE_API_KEY_ID" \
      --issuer "$APPLE_API_ISSUER_ID" \
      --wait
  elif [ -n "${NOTARY_PROFILE:-${APPLE_NOTARY_KEYCHAIN_PROFILE:-}}" ]; then
    xcrun notarytool submit "$artifact" \
      --keychain-profile "${NOTARY_PROFILE:-$APPLE_NOTARY_KEYCHAIN_PROFILE}" \
      --wait
  else
    echo "[macos-$ARCH] ERROR: notarization requested but no Apple API key or keychain profile found" >&2
    return 1
  fi
}

SIGNED_MODE="ad-hoc"
if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$SIGN_ID"; then
  ENT_ARGS=()
  if [ -f "$ROOT/assets/entitlements.plist" ]; then
    ENT_ARGS=(--entitlements "$ROOT/assets/entitlements.plist")
  fi
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" \
    "$APP_STAGE/KChat.app/Contents/MacOS/kchat-server"
  codesign --force --options runtime --timestamp ${ENT_ARGS[@]+"${ENT_ARGS[@]}"} --sign "$SIGN_ID" \
    "$APP_STAGE/KChat.app/Contents/MacOS/kchat"
  codesign --force --options runtime --timestamp ${ENT_ARGS[@]+"${ENT_ARGS[@]}"} --sign "$SIGN_ID" \
    "$APP_STAGE/KChat.app"
  SIGNED_MODE="Developer ID ($SIGN_ID)"
elif [ "$REQUIRE_SIGNED" = "1" ]; then
  echo "[macos-$ARCH] ERROR: required Developer ID identity not found in keychain: $SIGN_ID" >&2
  exit 1
else
  codesign --force --deep --sign - "$APP_STAGE/KChat.app"
fi
codesign --verify --deep --strict --verbose=2 "$APP_STAGE/KChat.app"
echo "[macos-$ARCH] signed KChat.app: $SIGNED_MODE"

DMG_STAGE="$ROOT/build/macos-$ARCH/dmg"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
cp -R "$APP_STAGE/KChat.app" "$DMG_STAGE/KChat.app"
ln -s /Applications "$DMG_STAGE/Applications"

DMG_PATH="$DIST/KChat-v${VERSION}-darwin-${ARCH}.dmg"
TAR_PATH="$DIST/KChat-v${VERSION}-darwin-${ARCH}.tar.gz"
rm -f "$DMG_PATH" "$TAR_PATH"

hdiutil create -volname "KChat v${VERSION}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
if [ "$SIGNED_MODE" != "ad-hoc" ]; then
  codesign --force --timestamp --sign "$SIGN_ID" "$DMG_PATH"
  codesign --verify --verbose=2 "$DMG_PATH"
  if [ "$DO_NOTARIZE" = "1" ]; then
    # Single Apple Notary submission on the signed DMG notarizes BOTH the DMG and the nested KChat.app,
    # cutting macOS notarization wall-clock time in half while still stapling & validating both artifacts.
    echo "[macos-$ARCH] notarizing $(basename "$DMG_PATH") (covers DMG + nested KChat.app) ..."
    notary_submit "$DMG_PATH"
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
    spctl --assess --type open --context context:primary-signature -vv "$DMG_PATH"
    echo "[macos-$ARCH] $(basename "$DMG_PATH") notarized & stapled PASS"

    if ! xcrun stapler staple "$APP_STAGE/KChat.app" >/dev/null 2>&1; then
      # Defensive fallback: if Apple's ticket server hasn't indexed nested .app yet, submit zip directly
      APP_ZIP="$ROOT/build/macos-$ARCH/KChat-v${VERSION}-darwin-${ARCH}-app.zip"
      rm -f "$APP_ZIP"
      ditto -c -k --keepParent "$APP_STAGE/KChat.app" "$APP_ZIP"
      echo "[macos-$ARCH] fallback: notarizing KChat.app zip ..."
      notary_submit "$APP_ZIP"
      xcrun stapler staple "$APP_STAGE/KChat.app"
      rm -f "$APP_ZIP"
    fi
    xcrun stapler validate "$APP_STAGE/KChat.app"
    spctl --assess --type exec -vv "$APP_STAGE/KChat.app"
    echo "[macos-$ARCH] KChat.app notarized & stapled PASS"
  fi
fi
hdiutil verify "$DMG_PATH" >/dev/null

cp -f "$OUT_BIN_DIR/kchat-server" "$APP_STAGE/kchat-server"
if [ "$SIGNED_MODE" != "ad-hoc" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP_STAGE/kchat-server"
fi
tar -C "$APP_STAGE" -czf "$TAR_PATH" KChat.app kchat-server

echo "[macos-$ARCH] PASS:"
ls -lh "$DMG_PATH" "$TAR_PATH"
