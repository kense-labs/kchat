#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STAGE="${KCHAT_STAGE:-$HOME/.cache/kchat-cross-stage}"
REMOTE_HOST="${KCHAT_LINUX_RUNNER:-krun-arm64}"
if [ -z "${KACT_BIN:-}" ]; then
  if [ -x "$ROOT/../kact/build/kact" ]; then
    KACT_BIN="$ROOT/../kact/build/kact"
  else
    KACT_BIN="$(command -v kact || echo /Volumes/GXF-Q-8T/kense/kact/build/kact)"
  fi
fi
REMOTE_MODE="ssh"

mkdir -p "$STAGE/src" "$STAGE/native/deps" "$STAGE/assets" "$STAGE/scripts"

need_emit_from() {
  local out="$1"; shift
  [ "${FORCE_STAGE:-0}" = "1" ] && return 0
  [ ! -s "$out" ] && return 0
  find "$@" -type f -newer "$out" 2>/dev/null | grep -q . && return 0
  return 1
}

K_BIN="${K_BIN:-}"
if [ -z "$K_BIN" ]; then
  if [ -x "$ROOT/../klang/build/k" ]; then
    K_BIN="$ROOT/../klang/build/k"
  else
    K_BIN="$(command -v k || echo k)"
  fi
fi
K_VER_STAMP="$("$K_BIN" --version 2>/dev/null || echo unknown)"
if [ ! -f "$STAGE/.k_bin_ver" ] || [ "$(cat "$STAGE/.k_bin_ver" 2>/dev/null || true)" != "$K_VER_STAMP" ]; then
  echo "[stage-c] compiler changed -> $K_VER_STAMP (forcing fresh standalone C emit)"
  FORCE_STAGE=1
fi
emit_if_changed() {
  local entry="$1" out="$2" label="$3"
  local tmp="${out}.tmp"
  echo "[stage-c] emitting standalone ${label} with ${K_BIN} (${K_VER_STAMP}) ..."
  "$K_BIN" --locked --offline -o "$tmp" --standalone -O2 "$entry"
  if [ -f "$out" ] && cmp -s "$tmp" "$out"; then
    rm -f "$tmp"
    echo "[stage-c] ${label} unchanged (preserving mtime to skip recompiles)"
  else
    mv -f "$tmp" "$out"
  fi
}

verify_win32_runtime() {
  local cf="$1" label="$2"
  if ! grep -q 'k_ws_fd_set_add' "$cf" || ! grep -q 'k_win_sspi_ensure_init' "$cf"; then
    echo "[stage-c] ERROR: ${label} lacks real Win32 Winsock2 (k_net_resolve/connect_ip) or Schannel TLS!" >&2
    echo "[stage-c]        Active K_BIN=${K_BIN} (${K_VER_STAMP}) appears to be an older runtime with Windows stubs." >&2
    exit 1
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

verify_win32_runtime "$STAGE/src/kchat_client.c" "kchat_client.c"
verify_win32_runtime "$STAGE/src/kchat_server.c" "kchat_server.c"
printf '%s\n' "$K_VER_STAMP" > "$STAGE/.k_bin_ver"

if [ ! -f "$STAGE/native/k-gfx/CMakeLists.txt" ] || [ ! -d "$STAGE/native/deps/k_sdl-src" ]; then
  KGFX_DIR="$(ls -td "$HOME/.klang/pkg/github.com/kense-labs/k-gfx"/* 2>/dev/null | grep -v '\.lock$' | head -n 1 || true)"
  SDL_DIR="$(find "$HOME/.klang" -maxdepth 5 -type d -name k_sdl-src 2>/dev/null | head -n 1 || true)"
  NK_DIR="$(find "$HOME/.klang" -maxdepth 5 -type d -name k_nuklear-src 2>/dev/null | head -n 1 || true)"
  if [ -n "$KGFX_DIR" ] && [ -n "$SDL_DIR" ] && [ -n "$NK_DIR" ]; then
    rsync -a --delete "$KGFX_DIR/" "$STAGE/native/k-gfx/"
    rsync -a --delete "$SDL_DIR/" "$STAGE/native/deps/k_sdl-src/"
    rsync -a --delete "$NK_DIR/" "$STAGE/native/deps/k_nuklear-src/"
  elif ssh -o BatchMode=yes -o ConnectTimeout=5 "$REMOTE_HOST" "test -f ~/kchat-cross/native/k-gfx/CMakeLists.txt && test -d ~/kchat-cross/native/deps/k_sdl-src"; then
    echo "[stage-c] hydrating persistent native cache from $REMOTE_HOST:~/kchat-cross/native/ ..."
    rsync -az "$REMOTE_HOST:~/kchat-cross/native/" "$STAGE/native/"
  elif "$KACT_BIN" vm ssh "$REMOTE_HOST" -- test -f /root/kchat-cross/native/k-gfx/CMakeLists.txt && \
       "$KACT_BIN" vm ssh "$REMOTE_HOST" -- test -d /root/kchat-cross/native/deps/k_sdl-src; then
    echo "[stage-c] hydrating persistent native cache through KAct VM transport ..."
    "$KACT_BIN" vm cp "$REMOTE_HOST:/root/kchat-cross/native/" "$STAGE/native/"
  elif "$KACT_BIN" vm ssh "$REMOTE_HOST" -- test -f /kchat-cross/native/k-gfx/CMakeLists.txt && \
       "$KACT_BIN" vm ssh "$REMOTE_HOST" -- test -d /kchat-cross/native/deps/k_sdl-src; then
    echo "[stage-c] hydrating persistent native cache through KAct VM transport ..."
    "$KACT_BIN" vm cp "$REMOTE_HOST:/kchat-cross/native/" "$STAGE/native/"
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

if [ "${STAGE_LOCAL_ONLY:-0}" = "1" ]; then
  echo "[stage-c] OK (local-only)"
  exit 0
fi

echo "[stage-c] syncing staged sources & scripts to $REMOTE_HOST:~/kchat-cross/ ..."
if ssh -o BatchMode=yes -o ConnectTimeout=5 "$REMOTE_HOST" "mkdir -p ~/kchat-cross/src ~/kchat-cross/native ~/kchat-cross/assets ~/kchat-cross/scripts ~/kchat-cross/dist"; then
  rsync -az "$STAGE/k.kcl" "$REMOTE_HOST:~/kchat-cross/k.kcl"
  rsync -az "$STAGE/src/" "$REMOTE_HOST:~/kchat-cross/src/"
  rsync -az "$STAGE/assets/" "$REMOTE_HOST:~/kchat-cross/assets/"
  rsync -az "$STAGE/scripts/" "$REMOTE_HOST:~/kchat-cross/scripts/"
  rsync -az "$STAGE/native/" "$REMOTE_HOST:~/kchat-cross/native/"
else
  REMOTE_MODE="kact"
  KACT_REMOTE_ROOT="/kchat-cross"
  "$KACT_BIN" vm ssh "$REMOTE_HOST" -- mkdir -p "$KACT_REMOTE_ROOT/src" "$KACT_REMOTE_ROOT/native" "$KACT_REMOTE_ROOT/assets" "$KACT_REMOTE_ROOT/scripts" "$KACT_REMOTE_ROOT/dist"
  "$KACT_BIN" vm cp "$STAGE/k.kcl" "$REMOTE_HOST:$KACT_REMOTE_ROOT/k.kcl"
  copy_tree_through_kact() {
    local local_dir="$1" remote_dir="$2" archive remote_archive
    archive="$(mktemp "${TMPDIR:-/tmp}/kchat-stage.XXXXXX")"
    remote_archive="$KACT_REMOTE_ROOT/.stage-$(basename "$remote_dir").tar"
    COPYFILE_DISABLE=1 tar -C "$local_dir" -czf "$archive" .
    split -b 8m "$archive" "${archive}.part."
    for part in "${archive}.part."*; do
      "$KACT_BIN" vm cp "$part" "$REMOTE_HOST:${remote_archive}.$(basename "$part")"
    done
    "$KACT_BIN" vm ssh "$REMOTE_HOST" -- "cat ${remote_archive}.* > ${remote_archive} && rm -f ${remote_archive}.*"
    "$KACT_BIN" vm ssh "$REMOTE_HOST" -- tar -xzf "$remote_archive" -C "$remote_dir" --no-same-owner
    rm -f "$archive" "${archive}.part."*
    "$KACT_BIN" vm ssh "$REMOTE_HOST" -- rm -f "$remote_archive"
  }
  copy_tree_through_kact "$STAGE/src" "$KACT_REMOTE_ROOT/src"
  copy_tree_through_kact "$STAGE/assets" "$KACT_REMOTE_ROOT/assets"
  copy_tree_through_kact "$STAGE/scripts" "$KACT_REMOTE_ROOT/scripts"
  copy_tree_through_kact "$STAGE/native" "$KACT_REMOTE_ROOT/native"
  "$KACT_BIN" vm ssh "$REMOTE_HOST" -- "mkdir -p /root/kchat-cross/scripts && cp -a $KACT_REMOTE_ROOT/scripts/. /root/kchat-cross/scripts/ && cp -a $KACT_REMOTE_ROOT/k.kcl /root/kchat-cross/k.kcl && cp -a $KACT_REMOTE_ROOT/src $KACT_REMOTE_ROOT/assets $KACT_REMOTE_ROOT/native /root/kchat-cross/"
fi
echo "[stage-c] OK"
