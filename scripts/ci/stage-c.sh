#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STAGE="${KCHAT_STAGE:-/tmp/kchat_cross_stage}"
REMOTE_HOST="${KCHAT_LINUX_RUNNER:-krun-arm64}"

mkdir -p "$STAGE/src" "$STAGE/native/deps" "$STAGE/assets" "$STAGE/scripts"

need_emit() {
  local out="$1"
  [ "${FORCE_STAGE:-0}" = "1" ] && return 0
  [ ! -s "$out" ] && return 0
  find "$ROOT/main.k" "$ROOT/server_main.k" "$ROOT/src" "$ROOT/server" "$ROOT/assets/kchat-flat-128.png" "$ROOT/assets/fonts" "$ROOT/k.kcl" "$ROOT/k.lock" \
    -type f -newer "$out" 2>/dev/null | grep -q . && return 0
  return 1
}

cd "$ROOT"
if need_emit "$STAGE/src/kchat_client.c"; then
  echo "[stage-c] emitting standalone kchat_client.c ..."
  k --locked --offline -o "$STAGE/src/kchat_client.c" --standalone -O2 main.k
else
  echo "[stage-c] reusing up-to-date $STAGE/src/kchat_client.c"
fi

if need_emit "$STAGE/src/kchat_server.c"; then
  echo "[stage-c] emitting standalone kchat_server.c ..."
  k --locked --offline -o "$STAGE/src/kchat_server.c" --standalone -O2 server_main.k
else
  echo "[stage-c] reusing up-to-date $STAGE/src/kchat_server.c"
fi

if [ ! -f "$STAGE/native/k-gfx/CMakeLists.txt" ]; then
  KGFX_DIR="$(ls -td "$HOME/.klang/pkg/github.com/kense-labs/k-gfx"/* 2>/dev/null | head -n 1)"
  SDL_DIR="$(find "$HOME/.klang/build/native" -maxdepth 3 -type d -name k_sdl-src 2>/dev/null | head -n 1)"
  NK_DIR="$(find "$HOME/.klang/build/native" -maxdepth 3 -type d -name k_nuklear-src 2>/dev/null | head -n 1)"
  [ -n "$KGFX_DIR" ] && [ -n "$SDL_DIR" ] && [ -n "$NK_DIR" ] || {
    echo "[stage-c] ERROR: missing cached k-gfx / k_sdl-src / k_nuklear-src in ~/.klang" >&2
    exit 1
  }
  rsync -a --delete "$KGFX_DIR/" "$STAGE/native/k-gfx/"
  rsync -a --delete "$SDL_DIR/" "$STAGE/native/deps/k_sdl-src/"
  rsync -a --delete "$NK_DIR/" "$STAGE/native/deps/k_nuklear-src/"
fi

cp -f "$ROOT/assets/kchat.ico" "$STAGE/src/kchat.ico"
cp -f "$ROOT/assets/kchat.ico" "$STAGE/assets/kchat.ico"
cp -f "$ROOT/assets/kchat-flat-128.png" "$STAGE/assets/kchat-flat-128.png"
cp -f "$ROOT/k.kcl" "$STAGE/k.kcl"
rsync -a "$ROOT/scripts/ci/" "$STAGE/scripts/"
chmod +x "$STAGE/scripts/"*.sh

echo "[stage-c] syncing staged sources & scripts to $REMOTE_HOST:~/kchat-cross/ ..."
ssh -o BatchMode=yes "$REMOTE_HOST" "mkdir -p ~/kchat-cross/src ~/kchat-cross/native ~/kchat-cross/assets ~/kchat-cross/scripts ~/kchat-cross/dist"
rsync -az "$STAGE/k.kcl" "$REMOTE_HOST:~/kchat-cross/k.kcl"
rsync -az "$STAGE/src/" "$REMOTE_HOST:~/kchat-cross/src/"
rsync -az "$STAGE/assets/" "$REMOTE_HOST:~/kchat-cross/assets/"
rsync -az "$STAGE/scripts/" "$REMOTE_HOST:~/kchat-cross/scripts/"
rsync -az "$STAGE/native/" "$REMOTE_HOST:~/kchat-cross/native/"
echo "[stage-c] OK"
