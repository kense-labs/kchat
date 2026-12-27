#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
TARGET="${1:?usage: verify-pull.sh <linux-arm64|linux-x64|win32-arm64|win32-x64>}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VERSION="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/k.kcl" | head -n 1)"
VERSION="${VERSION:-0.2.21}"
REMOTE_HOST="${KCHAT_LINUX_RUNNER:-krun-arm64}"
KACT_BIN="${KACT_BIN:-$(command -v kact || echo /Volumes/GXF-Q-8T/kense/kact/build/kact)}"
DIST="$ROOT/dist"
mkdir -p "$DIST"

case "$TARGET" in
  linux-arm64)
    DEB="kchat_${VERSION}_arm64.deb"
    TAR="KChat-v${VERSION}-linux-arm64.tar.gz"
    rsync -az "$REMOTE_HOST:~/kchat-cross/dist/$DEB" "$REMOTE_HOST:~/kchat-cross/dist/$TAR" "$DIST/"
    ar t "$DIST/$DEB" | grep -q "data.tar"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat$"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat-server$"
    echo "[verify-pull] linux-arm64 PASS: $DEB, $TAR"
    ;;
  linux-x64)
    DEB="kchat_${VERSION}_amd64.deb"
    TAR="KChat-v${VERSION}-linux-x64.tar.gz"
    rsync -az "$REMOTE_HOST:~/kchat-cross/dist/$DEB" "$REMOTE_HOST:~/kchat-cross/dist/$TAR" "$DIST/"
    ar t "$DIST/$DEB" | grep -q "data.tar"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat$"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat-server$"
    echo "[verify-pull] linux-x64 PASS: $DEB, $TAR"
    ;;
  win32-arm64|win32-x64)
    ARCH="${TARGET#win32-}"
    EXE="KChat-v${VERSION}-win32-${ARCH}-setup.exe"
    ZIP="KChat-v${VERSION}-win32-${ARCH}.zip"
    rsync -az "$REMOTE_HOST:~/kchat-cross/dist/$EXE" "$REMOTE_HOST:~/kchat-cross/dist/$ZIP" "$DIST/"
    unzip -t "$DIST/$ZIP" >/dev/null
    unzip -Z1 "$DIST/$ZIP" | grep -Fx "KChat-v${VERSION}-win32-${ARCH}/sqlite3.dll"
    if [ -x "$KACT_BIN" ]; then
      echo "[verify-pull] running kact vm verify-win-pe on $EXE ..."
      "$KACT_BIN" vm verify-win-pe "$DIST/$EXE"
      echo "[verify-pull] running kact vm verify-win-pe on $ZIP ..."
      "$KACT_BIN" vm verify-win-pe "$DIST/$ZIP"
    fi
    echo "[verify-pull] $TARGET PASS: $EXE, $ZIP"
    ;;
  *)
    echo "unknown target: $TARGET" >&2
    exit 1
    ;;
esac
