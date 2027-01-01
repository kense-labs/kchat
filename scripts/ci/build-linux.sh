#!/usr/bin/env bash
set -euo pipefail

HOME="${HOME:-/root}"
export HOME
if [ ! -d "$HOME/sysroot/usr" ] && [ -d /home/roylin/sysroot/usr ]; then
  HOME=/home/roylin
  export HOME
fi
ARCH="${1:?usage: build-linux.sh <arm64|x64>}"
STAGE="${KCHAT_STAGE:-$(if [ -d /kchat-cross ]; then printf '%s' /kchat-cross; else printf '%s' "$HOME/kchat-cross"; fi)}"
# shellcheck source=native-gfx.sh
source "$(dirname "$0")/native-gfx.sh"
gfx_require_stage "$STAGE"
VERSION="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$STAGE/k.kcl" | head -n 1)"
VERSION="${VERSION:-0.2.33}"
OUT="$STAGE/linux-$ARCH"
DIST="$STAGE/dist"
mkdir -p "$OUT/cmake" "$OUT/bin" "$DIST"
KCHAT_KASR_MODEL="$(cd "$STAGE" && pwd -P)/assets/kasr/zh.tzf"
export KCHAT_KASR_MODEL
bash "$STAGE/scripts/stage-kasr.sh" "$OUT/bin/kasr"

if [ "$ARCH" = "arm64" ]; then
  DEB_ARCH="arm64"
  EXPECT_FILE="ARM aarch64"
  CC_BIN="clang"
  CMAKE_EXTRA=(
    -DCMAKE_C_COMPILER=clang
  )
elif [ "$ARCH" = "x64" ]; then
  DEB_ARCH="amd64"
  EXPECT_FILE="x86-64"
  CC_BIN="$HOME/tools/bin/x64cc"
  export PKG_CONFIG_SYSROOT_DIR="$HOME/sysroot"
  export PKG_CONFIG_LIBDIR="$HOME/sysroot/usr/lib/x86_64-linux-gnu/pkgconfig:$HOME/sysroot/usr/lib/pkgconfig:$HOME/sysroot/usr/share/pkgconfig"
  if [[ -f "$OUT/cmake/CMakeCache.txt" ]] &&
     { ! grep -Fq "$HOME/sysroot" "$OUT/cmake/CMakeCache.txt" ||
        grep -Fq "/usr/lib/aarch64-linux-gnu" "$OUT/cmake/CMakeCache.txt"; }; then
    FORCE_REBUILD=1
  fi
  CMAKE_EXTRA=(
    -DCMAKE_SYSTEM_NAME=Linux
    -DCMAKE_SYSTEM_PROCESSOR=x86_64
    -DCMAKE_C_COMPILER="$CC_BIN"
    -DCMAKE_FIND_ROOT_PATH="$HOME/sysroot"
    -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
    -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY
    -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY
    -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY
    -DSDL_DBUS=OFF
    -DSDL_IBUS=OFF
    -DSDL_LIBUDEV=OFF
  )
else
  echo "unsupported Linux arch: $ARCH" >&2
  exit 1
fi

if gfx_build_needed "$OUT/cmake" libk_gfx.a libk_audio.a libk_ui.a SDL/libSDL3.a; then
  gfx_reset_build "$OUT"
  cmake -S "$STAGE/native/k-gfx" -B "$OUT/cmake" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    "${CMAKE_EXTRA[@]}" \
    -DSDL_X11_XSCRNSAVER=OFF \
    -DSDL_X11_XTEST=OFF \
    -DSDL_WAYLAND_LIBDECOR=OFF \
    -DFETCHCONTENT_BASE_DIR="$STAGE/native/deps" \
    -DFETCHCONTENT_SOURCE_DIR_K_SDL="$STAGE/native/deps/k_sdl-src" \
    -DFETCHCONTENT_SOURCE_DIR_K_NUKLEAR="$STAGE/native/deps/k_nuklear-src" \
    -DFETCHCONTENT_FULLY_DISCONNECTED=ON
  cmake --build "$OUT/cmake" --target k_gfx k_audio k_ui -j 4
  gfx_stamp "$OUT/cmake"
fi

CC_WRAP=()
if command -v ccache >/dev/null 2>&1; then
  CC_WRAP=(ccache)
fi

if [ "${FORCE_REBUILD:-0}" = "1" ] || [ ! -x "$OUT/bin/kchat-server" ] || [ "$STAGE/src/kchat_server.c" -nt "$OUT/bin/kchat-server" ]; then
  ${CC_WRAP[@]+"${CC_WRAP[@]}"} "$CC_BIN" -O1 -w -Wno-int-conversion "$STAGE/src/kchat_server.c" -o "$OUT/bin/kchat-server" -lm -pthread -ldl
fi

if ! gfx_stamp_matches "$OUT/bin" || [ ! -x "$OUT/bin/kchat" ] || [ "$STAGE/src/kchat_client.c" -nt "$OUT/bin/kchat" ]; then
  ${CC_WRAP[@]+"${CC_WRAP[@]}"} "$CC_BIN" -O1 -w -Wno-int-conversion "$STAGE/src/kchat_client.c" \
    "$OUT/cmake/libk_gfx.a" "$OUT/cmake/libk_audio.a" "$OUT/cmake/SDL/libSDL3.a" "$OUT/cmake/libk_ui.a" \
    -lm -pthread -ldl -o "$OUT/bin/kchat"
  gfx_stamp "$OUT/bin"
fi

file "$OUT/bin/kchat" "$OUT/bin/kchat-server"
file "$OUT/bin/kchat" | grep -q "$EXPECT_FILE"
file "$OUT/bin/kchat-server" | grep -q "$EXPECT_FILE"

PKG="$OUT/deb-root"
rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" "$PKG/usr/bin" "$PKG/usr/share/applications" "$PKG/usr/share/icons/hicolor/128x128/apps"

install -m 0755 "$OUT/bin/kchat" "$PKG/usr/bin/kchat"
install -m 0755 "$OUT/bin/kchat-server" "$PKG/usr/bin/kchat-server"
mkdir -p "$PKG/usr/share/kchat/kasr"
install -m 0644 "$OUT/bin/kasr/zh.tzf" "$PKG/usr/share/kchat/kasr/zh.tzf"
install -m 0644 "$STAGE/assets/kchat-flat-128.png" "$PKG/usr/share/icons/hicolor/128x128/apps/kchat.png"

cat > "$PKG/usr/share/applications/kchat.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=KChat
GenericName=Team Messaging
Comment=KChat Pure-K Native Desktop Client
Exec=/usr/bin/kchat
Icon=kchat
Terminal=false
Categories=Network;InstantMessaging;Chat;
StartupWMClass=kchat
EOF

# Both programs ship in one package. Require the newest glibc symbol version
# referenced by either executable, including when cross-compiling for x64.
GLIBC_MIN="$(LC_ALL=C readelf --version-info "$PKG/usr/bin/kchat" "$PKG/usr/bin/kchat-server" \
  | grep -Eo 'GLIBC_[0-9]+(\.[0-9]+)+' | LC_ALL=C sort -Vu | tail -n 1)"
GLIBC_MIN="${GLIBC_MIN#GLIBC_}"
[[ "$GLIBC_MIN" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "Could not determine required glibc version" >&2; exit 1; }

# K opens SQLite, libssl and libcrypto at runtime. ELF NEEDED entries alone
# omit these libraries and the system trust store used by HTTPS and WSS.
DEB_DEPENDS="libc6 (>= ${GLIBC_MIN}), libsqlite3-0, libssl3 | libssl3t64 | libssl1.1, ca-certificates"
cat > "$PKG/DEBIAN/control" <<EOF
Package: kchat
Version: ${VERSION}
Section: net
Priority: optional
Architecture: ${DEB_ARCH}
Maintainer: Kense Labs <dev@kense.ai>
Depends: ${DEB_DEPENDS}
Recommends: libx11-6 | libwayland-client0
Description: KChat pure-K native desktop client and IM server
 Self-contained pure-K instant messaging desktop client (kgpui/SDL3 GPU)
 and SQLite/PostgreSQL backend server.
EOF

DEB_PATH="$DIST/kchat_${VERSION}_${DEB_ARCH}.deb"
TAR_PATH="$DIST/KChat-v${VERSION}-linux-${ARCH}.tar.gz"
rm -f "$DEB_PATH" "$TAR_PATH"

dpkg-deb --build --root-owner-group "$PKG" "$DEB_PATH" >/dev/null
dpkg-deb --info "$DEB_PATH" | grep -E "Package:|Version:|Architecture:|Depends:"
test "$(dpkg-deb --field "$DEB_PATH" Depends)" = "$DEB_DEPENDS"

# Offscreen rendering skips native window and input setup. Exercise the installed
# client on the native runner with a disposable display and no user session.
if [ "$ARCH" = arm64 ] && [ "$(uname -m)" = aarch64 ] && command -v xvfb-run >/dev/null; then
  (
    ui_dir=$(mktemp -d)
    trap 'rm -r -- "$ui_dir"' EXIT
    dpkg-deb -x "$DEB_PATH" "$ui_dir"
    mkdir -m 700 "$ui_dir/profile" "$ui_dir/runtime"
    export HOME="$ui_dir/profile" XDG_CONFIG_HOME="$ui_dir/profile/config" XDG_RUNTIME_DIR="$ui_dir/runtime"
    export KCHAT_DISABLE_AUTO_UPDATE=1 SDL_VIDEODRIVER=x11 LP_NUM_THREADS=2
    if [ -r /usr/share/vulkan/icd.d/lvp_icd.json ]; then
      export VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json
    fi
    cd "$ui_dir"
    timeout 120 xvfb-run -a -s "-screen 0 1920x1080x24" ./usr/bin/kchat --demo --navigation-smoke
  )
fi

TAR_STAGE="$OUT/tar-root"
rm -rf "$TAR_STAGE"
mkdir -p "$TAR_STAGE/kchat-v${VERSION}-linux-${ARCH}/kasr"
install -m 0644 "$OUT/bin/kasr/zh.tzf" "$TAR_STAGE/kchat-v${VERSION}-linux-${ARCH}/kasr/zh.tzf"
cp -f "$OUT/bin/kchat" "$OUT/bin/kchat-server" \
  "$PKG/usr/share/applications/kchat.desktop" \
  "$STAGE/assets/kchat-flat-128.png" \
  "$TAR_STAGE/kchat-v${VERSION}-linux-${ARCH}/"
tar -C "$TAR_STAGE" -czf "$TAR_PATH" "kchat-v${VERSION}-linux-${ARCH}"

echo "[linux-$ARCH] PASS:"
ls -lh "$DEB_PATH" "$TAR_PATH"
