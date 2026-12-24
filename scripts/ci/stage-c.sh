#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STAGE="${KCHAT_STAGE:-$HOME/.cache/kchat-cross-stage}"
REMOTE_HOST="${KCHAT_LINUX_RUNNER:-krun-arm64}"

mkdir -p "$STAGE/src" "$STAGE/native/deps" "$STAGE/assets" "$STAGE/scripts"

need_emit_from() {
  local out="$1"; shift
  [ "${FORCE_STAGE:-0}" = "1" ] && return 0
  [ ! -s "$out" ] && return 0
  find "$@" -type f -newer "$out" 2>/dev/null | grep -q . && return 0
  return 1
}

K_BIN="${K_BIN:-k}"
emit_if_changed() {
  local entry="$1" out="$2" label="$3"
  local tmp="${out}.tmp"
  echo "[stage-c] emitting standalone ${label} ..."
  "$K_BIN" --locked --offline -o "$tmp" --standalone -O2 "$entry"
  if [ -f "$out" ] && cmp -s "$tmp" "$out"; then
    rm -f "$tmp"
    echo "[stage-c] ${label} unchanged (preserving mtime to skip recompiles)"
  else
    mv -f "$tmp" "$out"
  fi
}

cd "$ROOT"
if need_emit_from "$STAGE/src/kchat_client.c" "$ROOT/main.k" "$ROOT/src" "$ROOT/assets/kchat-flat-128.png" "$ROOT/assets/fonts" "$ROOT/k.kcl" "$ROOT/k.lock"; then
  emit_if_changed main.k "$STAGE/src/kchat_client.c" "kchat_client.c"
else
  echo "[stage-c] reusing up-to-date $STAGE/src/kchat_client.c"
fi

if need_emit_from "$STAGE/src/kchat_server.c" "$ROOT/server_main.k" "$ROOT/server" "$ROOT/k.kcl" "$ROOT/k.lock"; then
  emit_if_changed server_main.k "$STAGE/src/kchat_server.c" "kchat_server.c"
else
  echo "[stage-c] reusing up-to-date $STAGE/src/kchat_server.c"
fi

if [ ! -f "$STAGE/native/k-gfx/CMakeLists.txt" ] || [ ! -d "$STAGE/native/deps/k_sdl-src" ]; then
  KGFX_DIR="$(ls -td "$HOME/.klang/pkg/github.com/kense-labs/k-gfx"/* 2>/dev/null | grep -v '\.lock$' | head -n 1 || true)"
  SDL_DIR="$(find "$HOME/.klang" -maxdepth 5 -type d -name k_sdl-src 2>/dev/null | head -n 1 || true)"
  NK_DIR="$(find "$HOME/.klang" -maxdepth 5 -type d -name k_nuklear-src 2>/dev/null | head -n 1 || true)"
  if [ -n "$KGFX_DIR" ] && [ -n "$SDL_DIR" ] && [ -n "$NK_DIR" ]; then
    rsync -a --delete "$KGFX_DIR/" "$STAGE/native/k-gfx/"
    rsync -a --delete "$SDL_DIR/" "$STAGE/native/deps/k_sdl-src/"
    rsync -a --delete "$NK_DIR/" "$STAGE/native/deps/k_nuklear-src/"
  elif ssh -o BatchMode=yes "$REMOTE_HOST" "test -f ~/kchat-cross/native/k-gfx/CMakeLists.txt && test -d ~/kchat-cross/native/deps/k_sdl-src"; then
    echo "[stage-c] hydrating persistent native cache from $REMOTE_HOST:~/kchat-cross/native/ ..."
    rsync -az "$REMOTE_HOST:~/kchat-cross/native/" "$STAGE/native/"
  else
    echo "[stage-c] ERROR: missing cached k-gfx / k_sdl-src / k_nuklear-src locally and on $REMOTE_HOST" >&2
    exit 1
  fi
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
