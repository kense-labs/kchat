#!/usr/bin/env bash
set -euo pipefail

HOME="${HOME:-/root}"
export HOME
if [ ! -f "$HOME/.cache/cargo-xwin/xwin/sdk/include/um/windows.h" ] && [ -f /home/roylin/.cache/cargo-xwin/xwin/sdk/include/um/windows.h ]; then
  HOME=/home/roylin
  export HOME
fi
ARCH="${1:?usage: build-windows.sh <arm64|x64>}"
STAGE="${KCHAT_STAGE:-$(if [ -d /kchat-cross ]; then printf '%s' /kchat-cross; else printf '%s' "$HOME/kchat-cross"; fi)}"
# shellcheck source=native-gfx.sh
source "$(dirname "$0")/native-gfx.sh"
gfx_require_stage "$STAGE"
LLVM="${LLVM_BIN:-/usr/lib/llvm-20/bin}"
XWIN="${XWIN_DIR:-$HOME/.cache/cargo-xwin/xwin}"
VERSION="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$STAGE/k.kcl" | head -n 1)"
VERSION="${VERSION:-0.2.33}"
OUT="$STAGE/win32-$ARCH"
DIST="$STAGE/dist"

mkdir -p "$STAGE/bin" "$OUT/cmake" "$OUT/bin" "$DIST"
KCHAT_KASR_MODEL="$(cd "$STAGE" && pwd -P)/assets/kasr/zh.tzf"
export KCHAT_KASR_MODEL
bash "$STAGE/scripts/stage-kasr.sh" "$OUT/bin/kasr"
ln -sf "$LLVM/clang" "$STAGE/bin/clang-cl"

if [ "$ARCH" = "x64" ]; then
  TRIPLE="x86_64-pc-windows-msvc"
  PROC="AMD64"
  XWIN_ARCH="x86_64"
  MACHINE="x64"
  EXPECT_FILE="x86-64"
  SQLITE_SHA3="5f7a30b2c16df8173222e9f2d32713ee894c0b8bc71e378d5880043ed3820a14"
elif [ "$ARCH" = "arm64" ]; then
  TRIPLE="aarch64-pc-windows-msvc"
  PROC="ARM64"
  XWIN_ARCH="aarch64"
  MACHINE="arm64"
  EXPECT_FILE="Aarch64"
  SQLITE_SHA3="510a8a4756e5978b0b62d45f82518fc2d7400ad360f9c0ccadc4a9fb7029c68f"
else
  echo "unsupported Windows arch: $ARCH" >&2
  exit 1
fi

if gfx_build_needed "$OUT/cmake" k_gfx.lib k_audio.lib k_ui.lib SDL/SDL3-static.lib; then
  gfx_reset_build "$OUT"
  cat > "$OUT/toolchain.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR ${PROC})
set(CMAKE_C_COMPILER ${STAGE}/bin/clang-cl)
set(CMAKE_CXX_COMPILER ${STAGE}/bin/clang-cl)
set(CMAKE_C_COMPILER_TARGET ${TRIPLE})
set(CMAKE_CXX_COMPILER_TARGET ${TRIPLE})
set(CMAKE_AR ${LLVM}/llvm-lib)
set(CMAKE_LINKER ${LLVM}/lld-link)
set(CMAKE_RC_COMPILER ${LLVM}/llvm-rc)
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
set(CMAKE_MSVC_RUNTIME_LIBRARY MultiThreaded)
add_compile_options(
  "SHELL:/imsvc ${XWIN}/crt/include"
  "SHELL:/imsvc ${XWIN}/sdk/include/ucrt"
  "SHELL:/imsvc ${XWIN}/sdk/include/um"
  "SHELL:/imsvc ${XWIN}/sdk/include/shared"
  "SHELL:/imsvc ${XWIN}/sdk/include/winrt"
  /MT
  -Wno-unused-command-line-argument
)
EOF
  export INCLUDE="${XWIN}/crt/include;${XWIN}/sdk/include/ucrt;${XWIN}/sdk/include/um;${XWIN}/sdk/include/shared;${XWIN}/sdk/include/winrt"
  export LIB="${XWIN}/crt/lib/${XWIN_ARCH};${XWIN}/sdk/lib/ucrt/${XWIN_ARCH};${XWIN}/sdk/lib/um/${XWIN_ARCH}"
  cmake -S "$STAGE/native/k-gfx" -B "$OUT/cmake" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$OUT/toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release \
    -DSDL_TEST_LIBRARY=OFF \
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

# The ARM64 MSVC CRT lacks __udivti3. Select the K runtime's portable
# division path for generated units, leaving native libraries unchanged.
runtime_flags=()
if [ "$ARCH" = "arm64" ]; then
  runtime_flags+=(-U__SIZEOF_INT128__)
fi

needs_compile() {
  [ "${FORCE_REBUILD:-0}" = "1" ] || [ ! -s "$2" ] || [ "$1" -nt "$2" ] || [ "${BASH_SOURCE[0]}" -nt "$2" ]
}

if needs_compile "$STAGE/src/kchat_server.c" "$OUT/bin/kchat-server.exe"; then
  ${CC_WRAP[@]+"${CC_WRAP[@]}"} "$LLVM/clang" --target="$TRIPLE" ${runtime_flags[@]+"${runtime_flags[@]}"} -O1 -w -D_CRT_SECURE_NO_WARNINGS -D_MT \
    -idirafter "$XWIN/crt/include" \
    -idirafter "$XWIN/sdk/include/ucrt" \
    -idirafter "$XWIN/sdk/include/um" \
    -idirafter "$XWIN/sdk/include/shared" \
    -c "$STAGE/src/kchat_server.c" -o "$OUT/kchat_server.obj"
  "$LLVM/lld-link" /nologo "/machine:$MACHINE" /subsystem:console \
    "/libpath:$XWIN/crt/lib/$XWIN_ARCH" \
    "/libpath:$XWIN/sdk/lib/ucrt/$XWIN_ARCH" \
    "/libpath:$XWIN/sdk/lib/um/$XWIN_ARCH" \
    libcmt.lib libvcruntime.lib libucrt.lib oldnames.lib \
    kernel32.lib ws2_32.lib bcrypt.lib advapi32.lib user32.lib \
    "$OUT/kchat_server.obj" "/out:$OUT/bin/kchat-server.exe"
fi

if ! gfx_stamp_matches "$OUT/bin" || needs_compile "$STAGE/src/kchat_client.c" "$OUT/bin/kchat.exe"; then
  printf '1 ICON "%s"\n' "$STAGE/assets/kchat.ico" > "$OUT/kchat.rc"
  "$LLVM/llvm-rc" /FO "$OUT/kchat.res" "$OUT/kchat.rc"
  ${CC_WRAP[@]+"${CC_WRAP[@]}"} "$LLVM/clang" --target="$TRIPLE" ${runtime_flags[@]+"${runtime_flags[@]}"} -O1 -w -D_CRT_SECURE_NO_WARNINGS -D_MT \
    -idirafter "$XWIN/crt/include" \
    -idirafter "$XWIN/sdk/include/ucrt" \
    -idirafter "$XWIN/sdk/include/um" \
    -idirafter "$XWIN/sdk/include/shared" \
    -idirafter "$XWIN/sdk/include/winrt" \
    -c "$STAGE/src/kchat_client.c" -o "$OUT/kchat_client.obj"
  "$LLVM/lld-link" /nologo "/machine:$MACHINE" /subsystem:windows /entry:mainCRTStartup \
    "/libpath:$XWIN/crt/lib/$XWIN_ARCH" \
    "/libpath:$XWIN/sdk/lib/ucrt/$XWIN_ARCH" \
    "/libpath:$XWIN/sdk/lib/um/$XWIN_ARCH" \
    "$OUT/kchat_client.obj" "$OUT/kchat.res" \
    "$OUT/cmake/k_gfx.lib" "$OUT/cmake/k_audio.lib" "$OUT/cmake/SDL/SDL3-static.lib" "$OUT/cmake/k_ui.lib" \
    libcmt.lib libvcruntime.lib libucrt.lib oldnames.lib \
    kernel32.lib user32.lib gdi32.lib winmm.lib imm32.lib ole32.lib oleaut32.lib \
    version.lib uuid.lib advapi32.lib setupapi.lib shell32.lib ws2_32.lib bcrypt.lib \
    cfgmgr32.lib dxguid.lib comdlg32.lib shlwapi.lib \
    "/out:$OUT/bin/kchat.exe"
  gfx_stamp "$OUT/bin"
fi

# The K runtime loads SQLite when the server starts, even for PostgreSQL.
# Verify the official archive against https://www.sqlite.org/download.html
# before extracting anything, including when the build runner has a warm cache.
SQLITE_ZIP="sqlite-dll-win-${ARCH}-3550000.zip"
mkdir -p "$STAGE/runtime-cache"
SQLITE_ARCHIVE="$STAGE/runtime-cache/$SQLITE_ZIP"
if [ ! -s "$SQLITE_ARCHIVE" ] && [ -s "/home/roylin/kchat-cross/runtime-cache/$SQLITE_ZIP" ]; then
  cp -f "/home/roylin/kchat-cross/runtime-cache/$SQLITE_ZIP" "$SQLITE_ARCHIVE"
fi
if [ ! -s "$SQLITE_ARCHIVE" ]; then
  download="$(mktemp "$STAGE/runtime-cache/.sqlite.XXXXXXXX")"
  trap 'rm -f "$download"' EXIT
  curl -fsSL --proto '=https' --retry 3 --max-time 120 \
    "https://www.sqlite.org/2026/$SQLITE_ZIP" -o "$download"
  test "$(openssl dgst -sha3-256 -r "$download" | cut -d' ' -f1)" = "$SQLITE_SHA3"
  mv "$download" "$SQLITE_ARCHIVE"
  trap - EXIT
else
  test "$(openssl dgst -sha3-256 -r "$SQLITE_ARCHIVE" | cut -d' ' -f1)" = "$SQLITE_SHA3"
fi
unzip -p "$SQLITE_ARCHIVE" sqlite3.dll > "$OUT/bin/sqlite3.dll"
"$LLVM/llvm-readobj" --coff-exports "$OUT/bin/sqlite3.dll" > "$OUT/sqlite.exports"
sed -n 's/^ *{ [0-9]*, "\(sqlite3_[a-z0-9_]*\)", (void \*\*).*/\1/p' "$STAGE/src/kchat_server.c" | sort -u > "$OUT/sqlite.required"
test -s "$OUT/sqlite.required"
while read -r symbol; do
  grep -Fqx "  Name: $symbol" "$OUT/sqlite.exports" || { echo "Missing SQLite export $symbol" >&2; exit 1; }
done < "$OUT/sqlite.required"

for exe in "$OUT/bin/kchat.exe" "$OUT/bin/kchat-server.exe" "$OUT/bin/sqlite3.dll"; do
  file "$exe"
  file "$exe" | grep -q "$EXPECT_FILE"
  IMPORTS="$("$LLVM/llvm-readobj" --coff-imports "$exe" | grep 'Name:' || true)"
  echo "$IMPORTS"
  if echo "$IMPORTS" | grep -qiE 'vcruntime|msvcp|ucrtbase'; then
    echo "FAIL: dynamic MSVC CRT dependency found in $exe" >&2
    exit 1
  fi
done

SETUP_PATH="$DIST/KChat-v${VERSION}-win32-${ARCH}-setup.exe"
ZIP_PATH="$DIST/KChat-v${VERSION}-win32-${ARCH}.zip"
rm -f "$SETUP_PATH" "$ZIP_PATH"

cat > "$OUT/installer.nsi" <<EOF
Unicode True
!include "MUI2.nsh"

Name "KChat v${VERSION} (${ARCH})"
OutFile "${SETUP_PATH}"
InstallDir "\$LOCALAPPDATA\\Programs\\KChat"
InstallDirRegKey HKCU "Software\\KenseLabs\\KChat" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!define MUI_ICON "${STAGE}/assets/kchat.ico"
!define MUI_UNICON "${STAGE}/assets/kchat.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "\$INSTDIR\\kchat.exe"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"

Section "KChat" SecMain
  SetOutPath "\$INSTDIR"
  File "${OUT}/bin/kchat.exe"
  File "${OUT}/bin/sqlite3.dll"
  File "${OUT}/bin/kchat-server.exe"
  File "${STAGE}/assets/kchat.ico"
  SetOutPath "\$INSTDIR\\kasr"
  File "${OUT}/bin/kasr/zh.tzf"
  SetOutPath "\$INSTDIR"

  WriteRegStr HKCU "Software\\KenseLabs\\KChat" "InstallDir" "\$INSTDIR"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\KChat" "DisplayName" "KChat"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\KChat" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\KChat" "Publisher" "Kense Labs"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\KChat" "DisplayIcon" "\$INSTDIR\\kchat.ico"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\KChat" "UninstallString" '"\$INSTDIR\\Uninstall.exe"'
  WriteUninstaller "\$INSTDIR\\Uninstall.exe"

  CreateDirectory "\$SMPROGRAMS\\KChat"
  CreateShortcut "\$SMPROGRAMS\\KChat\\KChat.lnk" "\$INSTDIR\\kchat.exe" "" "\$INSTDIR\\kchat.ico"
  CreateShortcut "\$SMPROGRAMS\\KChat\\Uninstall KChat.lnk" "\$INSTDIR\\Uninstall.exe" "" "\$INSTDIR\\kchat.ico"
  CreateShortcut "\$DESKTOP\\KChat.lnk" "\$INSTDIR\\kchat.exe" "" "\$INSTDIR\\kchat.ico"
SectionEnd

Section "Uninstall"
  Delete "\$DESKTOP\\KChat.lnk"
  Delete "\$SMPROGRAMS\\KChat\\KChat.lnk"
  Delete "\$SMPROGRAMS\\KChat\\Uninstall KChat.lnk"
  RMDir "\$SMPROGRAMS\\KChat"
  Delete "\$INSTDIR\\kchat.exe"
  Delete "\$INSTDIR\\kchat-server.exe"
  Delete "\$INSTDIR\\sqlite3.dll"
  Delete "\$INSTDIR\\kchat.ico"
  Delete "\$INSTDIR\\kasr\\zh.tzf"
  RMDir "\$INSTDIR\\kasr"
  Delete "\$INSTDIR\\Uninstall.exe"
  RMDir "\$INSTDIR"
  DeleteRegKey HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\KChat"
  DeleteRegKey HKCU "Software\\KenseLabs\\KChat"
SectionEnd
EOF

LC_ALL=C.UTF-8 makensis -V2 "$OUT/installer.nsi"

ZIP_STAGE="$OUT/zip-root"
rm -rf "$ZIP_STAGE"
mkdir -p "$ZIP_STAGE/KChat-v${VERSION}-win32-${ARCH}/kasr"
install -m 0644 "$OUT/bin/kasr/zh.tzf" "$ZIP_STAGE/KChat-v${VERSION}-win32-${ARCH}/kasr/zh.tzf"
cp -f "$OUT/bin/kchat.exe" "$OUT/bin/kchat-server.exe" "$OUT/bin/sqlite3.dll" "$STAGE/assets/kchat.ico" \
  "$ZIP_STAGE/KChat-v${VERSION}-win32-${ARCH}/"
(cd "$ZIP_STAGE" && 7z a -tzip -mx=7 "$ZIP_PATH" "KChat-v${VERSION}-win32-${ARCH}" >/dev/null)

echo "[win32-$ARCH] PASS:"
ls -lh "$SETUP_PATH" "$ZIP_PATH"
