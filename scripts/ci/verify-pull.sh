#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
TARGET="${1:?usage: verify-pull.sh <linux-arm64|linux-x64|win32-arm64|win32-x64>}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VERSION="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/k.kcl" | head -n 1)"
VERSION="${VERSION:-0.2.34}"
REMOTE_HOST="${KCHAT_LINUX_RUNNER:-krun-arm64}"
if [ -z "${KACT_BIN:-}" ]; then
  if [ -x "$ROOT/../kact/build/kact" ]; then
    KACT_BIN="$ROOT/../kact/build/kact"
  else
    KACT_BIN="$(command -v kact || echo /Volumes/GXF-Q-8T/kense/kact/build/kact)"
  fi
fi
DIST="$ROOT/dist"
mkdir -p "$DIST"

pull_remote() {
  local remote_path="$1"
  local base remote_file prefix listing part
  base="$(basename "$remote_path")"
  remote_file="/kchat-cross/dist/$base"
  if rsync -az "$REMOTE_HOST:$remote_path" "$DIST/"; then
    return 0
  fi
  prefix="/tmp/kchat-pull-$base"
  "$KACT_BIN" vm ssh "$REMOTE_HOST" -- "rm -f ${prefix}.part.* && split -b 4m -d '$remote_file' '${prefix}.part.'"
  listing="$("$KACT_BIN" vm ssh "$REMOTE_HOST" -- "ls -1 ${prefix}.part.*")"
  rm -f "$DIST/$base"
  for part in $listing; do
    "$KACT_BIN" vm cp "$REMOTE_HOST:$part" "$DIST/$(basename "$part")"
    cat "$DIST/$(basename "$part")" >> "$DIST/$base"
    rm -f "$DIST/$(basename "$part")"
  done
  "$KACT_BIN" vm ssh "$REMOTE_HOST" -- "rm -f ${prefix}.part.*"
  test -s "$DIST/$base"
}

case "$TARGET" in
  linux-arm64)
    DEB="kchat_${VERSION}_arm64.deb"
    TAR="KChat-v${VERSION}-linux-arm64.tar.gz"
    pull_remote "~/kchat-cross/dist/$DEB"
    pull_remote "~/kchat-cross/dist/$TAR"
    ar t "$DIST/$DEB" | grep -q "data.tar"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat$"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat-server$"
    echo "[verify-pull] linux-arm64 PASS: $DEB, $TAR"
    ;;
  linux-x64)
    DEB="kchat_${VERSION}_amd64.deb"
    TAR="KChat-v${VERSION}-linux-x64.tar.gz"
    pull_remote "~/kchat-cross/dist/$DEB"
    pull_remote "~/kchat-cross/dist/$TAR"
    ar t "$DIST/$DEB" | grep -q "data.tar"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat$"
    tar -tzf "$DIST/$TAR" | grep -q "/kchat-server$"
    echo "[verify-pull] linux-x64 PASS: $DEB, $TAR"
    ;;
  win32-arm64|win32-x64)
    ARCH="${TARGET#win32-}"
    EXE="KChat-v${VERSION}-win32-${ARCH}-setup.exe"
    ZIP="KChat-v${VERSION}-win32-${ARCH}.zip"
    pull_remote "~/kchat-cross/dist/$EXE"
    pull_remote "~/kchat-cross/dist/$ZIP"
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
