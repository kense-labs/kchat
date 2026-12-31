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
# shellcheck source=native-gfx.sh
source "$ROOT/scripts/ci/native-gfx.sh"
gfx_load_lock "$ROOT/k.lock"
[[ ! -L "$STAGE/native" ]] || { echo "[stage-c] expected a real native staging directory" >&2; exit 1; }
mkdir -p "$STAGE/src" "$STAGE/native/deps" "$STAGE/assets" "$STAGE/scripts"
STAGE="$(cd "$STAGE" && pwd -P)"
# The guest only receives staged files. Keep the verified model with the
# other assets, outside the input set that invalidates generated client C.
bash "$ROOT/scripts/ci/stage-kasr.sh" "$STAGE/assets/kasr"

need_emit_from() {
  local out="$1" newer; shift
  [ "${FORCE_STAGE:-0}" = "1" ] && return 0
  [ ! -s "$out" ] && return 0
  newer="$(find "$@" -type f -newer "$out" -print -quit)" || return 0
  [[ -n "$newer" ]]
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
if ! cmp -s "$ROOT/k.lock" "$STAGE/k.lock"; then FORCE_STAGE=1; fi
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

stage_local_native() {
  local dest="$1" home="${K_HOME:-$HOME/.klang}" pkg root cfg deps origin
  pkg="$home/pkg/github.com/kense-labs/k-gfx/${GFX_COMMIT:0:12}"
  root="${KLANG_NATIVE_ROOT:-$home/build/native}"
  [[ -d "$pkg/.git" ]] || return 1
  [[ "$(git --no-optional-locks -C "$pkg" rev-parse HEAD)" == "$GFX_COMMIT" ]] || return 1
  # K may create a detached checkout without a named origin.
  origin="$(git --no-optional-locks -C "$pkg" config --local --get remote.origin.url || true)"
  case "${origin%.git}" in
    ""|https://github.com/kense-labs/k-gfx|ssh://git@github.com/kense-labs/k-gfx|git@github.com:kense-labs/k-gfx) ;;
    *) echo "[stage-c] unexpected k-gfx origin in $pkg" >&2; return 1 ;;
  esac
  gfx_sources_match "$pkg" || return 1
  # Keep SDL and Nuklear together, from a K native configuration of this checkout.
  for cfg in "$root"/v1-*/output/cmake/CMakeCache.txt; do
    [[ -f "$cfg" ]] || continue
    grep -Fxq "k_gfx_package_SOURCE_DIR:STATIC=$pkg" "$cfg" || continue
    deps="${cfg%/output/cmake/CMakeCache.txt}/dependencies"
    gfx_deps_present "$deps" || continue
    mkdir -p "$dest/deps" || return 1
    rsync -a --exclude=/.git --exclude=/.k-state --exclude=/build --exclude=/k.lock "$pkg/" "$dest/k-gfx/" || return 1
    rsync -a "$deps/k_sdl-src/" "$dest/deps/k_sdl-src/" || return 1
    rsync -a "$deps/k_nuklear-src/" "$dest/deps/k_nuklear-src/" || return 1
    gfx_stamp "$dest" || return 1
    return 0
  done
  return 1
}

# kact vm cp transfers regular files only. Keep each RPC bounded as in verify-pull.sh.
recover_native_kact() (
  local remote_dir="$1" dest="$2" parts part
  remote_tmp="$("$KACT_BIN" vm ssh "$REMOTE_HOST" -- mktemp -d /tmp/kchat-gfx.XXXXXXXX)" || return 1
  [[ "$remote_tmp" =~ ^/tmp/kchat-gfx\.[A-Za-z0-9]{8}$ ]] || return 1
  trap '"$KACT_BIN" vm ssh "$REMOTE_HOST" -- cmake -E remove_directory "$remote_tmp"' EXIT
  parts="$("$KACT_BIN" vm ssh "$REMOTE_HOST" -- \
    "tar -C $remote_dir -czf $remote_tmp/native.tar.gz . && split -b 4m -d $remote_tmp/native.tar.gz $remote_tmp/part. && printf '%s\n' $remote_tmp/part.*")" || return 1
  while IFS= read -r part; do
    [[ "$part" == "$remote_tmp"/part.[0-9][0-9] ]] || return 1
    "$KACT_BIN" vm cp "$REMOTE_HOST:$part" "$dest.part" || return 1
    cat "$dest.part" >> "$dest.tar.gz" || return 1
  done <<<"$parts"
  mkdir -p "$dest" || return 1
  tar -xzf "$dest.tar.gz" -C "$dest"
)

stage_remote_native() {
  local dest="$1" remote_dir
  [[ "${STAGE_LOCAL_ONLY:-0}" != 1 ]] || return 1
  if ssh -o BatchMode=yes -o ConnectTimeout=5 "$REMOTE_HOST" \
      "grep -Fxq '$GFX_COMMIT' ~/kchat-cross/native/.k-gfx-commit"; then
    rsync -az --delete "$REMOTE_HOST:~/kchat-cross/native/" "$dest/"
    return
  fi
  for remote_dir in /kchat-cross/native /root/kchat-cross/native; do
    if "$KACT_BIN" vm ssh "$REMOTE_HOST" -- grep -Fxq "$GFX_COMMIT" "$remote_dir/.k-gfx-commit"; then
      recover_native_kact "$remote_dir" "$dest"
      return
    fi
  done
  return 1
}

echo "[stage-c] locked k-gfx $GFX_COMMIT"
if ! gfx_native_matches "$STAGE/native"; then
  scratch="$(mktemp -d "$STAGE/.gfx.XXXXXXXX")"
  trap 'rm -r -- "$scratch"' EXIT
  if ! stage_local_native "$scratch/local"; then
    if ! stage_remote_native "$scratch/remote"; then
      echo "[stage-c] missing verified k-gfx $GFX_COMMIT with matching SDL and Nuklear sources" >&2
      exit 1
    fi
    native="$scratch/remote"
  else
    native="$scratch/local"
  fi
  gfx_native_matches "$native" || { echo "[stage-c] inconsistent k-gfx cache" >&2; exit 1; }
  rsync -ac --delete "$native/" "$STAGE/native/"
fi

cp -f "$ROOT/assets/kchat.ico" "$STAGE/src/kchat.ico"
cp -f "$ROOT/assets/kchat.ico" "$STAGE/assets/kchat.ico"
cp -f "$ROOT/assets/kchat-flat-128.png" "$STAGE/assets/kchat-flat-128.png"
cp -f "$ROOT/k.kcl" "$STAGE/k.kcl"
cp -f "$ROOT/k.lock" "$STAGE/k.lock"
gfx_require_stage "$STAGE"
rsync -ac "$ROOT/scripts/ci/" "$STAGE/scripts/"
chmod +x "$STAGE/scripts/"*.sh

if [ "${STAGE_LOCAL_ONLY:-0}" = "1" ]; then
  echo "[stage-c] OK (local-only)"
  exit 0
fi

echo "[stage-c] syncing staged sources & scripts to $REMOTE_HOST:~/kchat-cross/ ..."
if ssh -o BatchMode=yes -o ConnectTimeout=5 "$REMOTE_HOST" "mkdir -p ~/kchat-cross/src ~/kchat-cross/native ~/kchat-cross/assets ~/kchat-cross/scripts ~/kchat-cross/dist"; then
  rsync -acz "$STAGE/k.kcl" "$STAGE/k.lock" "$REMOTE_HOST:~/kchat-cross/"
  rsync -az "$STAGE/src/" "$REMOTE_HOST:~/kchat-cross/src/"
  rsync -acz "$STAGE/assets/" "$REMOTE_HOST:~/kchat-cross/assets/"
  rsync -acz "$STAGE/scripts/" "$REMOTE_HOST:~/kchat-cross/scripts/"
  rsync -acz --delete "$STAGE/native/" "$REMOTE_HOST:~/kchat-cross/native/"
else
  KACT_REMOTE_ROOT="/kchat-cross"
  "$KACT_BIN" vm ssh "$REMOTE_HOST" -- mkdir -p "$KACT_REMOTE_ROOT/src" "$KACT_REMOTE_ROOT/native" "$KACT_REMOTE_ROOT/assets" "$KACT_REMOTE_ROOT/scripts" "$KACT_REMOTE_ROOT/dist"
  "$KACT_BIN" vm cp "$STAGE/k.kcl" "$REMOTE_HOST:$KACT_REMOTE_ROOT/k.kcl"
  "$KACT_BIN" vm cp "$STAGE/k.lock" "$REMOTE_HOST:$KACT_REMOTE_ROOT/k.lock"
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
    if [[ "$remote_dir" == "$KACT_REMOTE_ROOT/native" ]]; then
      "$KACT_BIN" vm ssh "$REMOTE_HOST" -- "cmake -E remove_directory $remote_dir && mkdir -p $remote_dir"
    fi
    "$KACT_BIN" vm ssh "$REMOTE_HOST" -- tar -xzf "$remote_archive" -C "$remote_dir" --no-same-owner
    rm -f "$archive" "${archive}.part."*
    "$KACT_BIN" vm ssh "$REMOTE_HOST" -- rm -f "$remote_archive"
  }
  copy_tree_through_kact "$STAGE/src" "$KACT_REMOTE_ROOT/src"
  copy_tree_through_kact "$STAGE/assets" "$KACT_REMOTE_ROOT/assets"
  copy_tree_through_kact "$STAGE/scripts" "$KACT_REMOTE_ROOT/scripts"
  copy_tree_through_kact "$STAGE/native" "$KACT_REMOTE_ROOT/native"
  "$KACT_BIN" vm ssh "$REMOTE_HOST" -- "mkdir -p /root/kchat-cross/scripts && cp -a $KACT_REMOTE_ROOT/scripts/. /root/kchat-cross/scripts/ && cmake -E remove_directory /root/kchat-cross/native && cp -a $KACT_REMOTE_ROOT/k.kcl $KACT_REMOTE_ROOT/k.lock $KACT_REMOTE_ROOT/src $KACT_REMOTE_ROOT/assets $KACT_REMOTE_ROOT/native /root/kchat-cross/"
fi
echo "[stage-c] OK"
