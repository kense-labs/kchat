#!/usr/bin/env bash
# Shared by the staging host and the offline CMake builders.
gfx_load_lock() {
  local row
  row="$(awk -F '\t' '
    $1 == "git" && $2 == "gfx" {
      count++
      if (NF != 7 || $3 != "https://github.com/kense-labs/k-gfx") exit 1
      print $5, $6
    }
    END { if (count != 1) exit 1 }
  ' "$1")" || { echo "[gfx] missing or unexpected gfx source in $1" >&2; return 1; }
  read -r GFX_COMMIT GFX_DIGEST <<<"$row"
  if [[ ! "$GFX_COMMIT" =~ ^[0-9a-f]{40}$ || ! "$GFX_DIGEST" =~ ^[0-9a-f]{64}$ ]]; then
    echo "[gfx] invalid commit or content digest in $1" >&2
    return 1
  fi
}

gfx_stamp_matches() {
  [[ -s "$1/.k-gfx-commit" && ! -L "$1/.k-gfx-commit" ]] &&
    printf '%s\n' "$GFX_COMMIT" | cmp -s - "$1/.k-gfx-commit"
}

gfx_stamp() {
  local temp
  temp="$(mktemp "$1/.k-gfx-commit.XXXXXXXX")" || return 1
  printf '%s\n' "$GFX_COMMIT" > "$temp" && chmod 644 "$temp" && mv "$temp" "$1/.k-gfx-commit"
}

gfx_sources_match() {
  [[ -f "$1/CMakeLists.txt" && -f "$1/k.kcl" && ! -L "$1" ]] || return 1
  # Match klang's kp_content: breadth first, byte-sorted names, framed paths
  # and bytes. Staging strips Git metadata, so a stamp alone is insufficient.
  python3 - "$1" "$GFX_DIGEST" <<'PY'
import hashlib
import os
import sys
from pathlib import Path

root = Path(sys.argv[1])
directories = [root]
digest = hashlib.sha256()
for directory in directories:
    for path in sorted(directory.iterdir(), key=lambda item: os.fsencode(item.name)):
        if path.name == ".DS_Store" or (directory == root and path.name in {".git", ".k-state", "k.lock", "build"}):
            continue
        if path.is_symlink():
            sys.exit(f"[gfx] unsupported symlink: {path}")
        if path.is_dir():
            directories.append(path)
            continue
        if not path.is_file():
            sys.exit(f"[gfx] unsupported entry: {path}")
        relative = os.fsencode(path.relative_to(root))
        data = path.read_bytes()
        digest.update(b"%d#%s%d#" % (len(relative), relative, len(data)))
        digest.update(data)
if digest.hexdigest() != sys.argv[2]:
    sys.exit(f"[gfx] content differs from k.lock: {root}")
PY
}

gfx_deps_present() {
  [[ -f "$1/k_sdl-src/CMakeLists.txt" && -f "$1/k_sdl-src/include/SDL3/SDL.h" &&
     -f "$1/k_nuklear-src/nuklear.h" ]]
}

gfx_native_matches() {
  # A staged tree must be self-contained, including after remote recovery.
  [[ ! -L "$1" && ! -e "$1/k-gfx/.git" && ! -L "$1/deps" &&
     ! -L "$1/deps/k_sdl-src" && ! -L "$1/deps/k_nuklear-src" ]] || return 1
  gfx_stamp_matches "$1" && gfx_deps_present "$1/deps" && gfx_sources_match "$1/k-gfx"
}

gfx_require_stage() {
  # VM jobs may invoke ~/kchat-cross/scripts while building /kchat-cross.
  # An old second tree may be internally consistent but belong to another lock.
  local scripts expected
  scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" || return 1
  expected="$scripts/../k.lock"
  if [[ "$scripts" == */scripts/ci ]]; then expected="$scripts/../../k.lock"; fi
  if ! cmp -s "$expected" "$1/k.lock"; then
    echo "[gfx] $1/k.lock differs from the lock accompanying $scripts" >&2
    return 1
  fi
  gfx_load_lock "$1/k.lock" || return 1
  if ! gfx_native_matches "$1/native"; then
    echo "[gfx] expected k-gfx $GFX_COMMIT in $1/native, run stage-c.sh again" >&2
    return 1
  fi
}

gfx_build_needed() {
  local cmake_dir="$1" lib
  shift
  [[ "${FORCE_REBUILD:-0}" != 1 && -s "$cmake_dir/CMakeCache.txt" ]] || return 0
  gfx_stamp_matches "$cmake_dir" || return 0
  for lib in "$@"; do
    [[ -s "$cmake_dir/$lib" ]] || return 0
  done
  return 1
}

gfx_reset_build() {
  # Invalidate the link even if the build is interrupted between CMake and CC.
  echo "[gfx] configuring k-gfx $GFX_COMMIT in $1/cmake"
  cmake -E rm -f "$1/bin/.k-gfx-commit"
  cmake -E rm -rf "$1/cmake"
  mkdir -p "$1/cmake"
}
