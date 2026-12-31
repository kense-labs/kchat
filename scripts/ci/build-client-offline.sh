#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" == Darwin ]]; then
    export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-13.3}"
fi

# K's native wrapper creates a fresh hash directory for each graph. k-gfx uses
# CMake FetchContent with FETCHCONTENT_FULLY_DISCONNECTED, so the source trees
# must be present in that hash directory before CMake configures SDL and UI.
# The canonical sources are kept in the K build cache. They are never copied
# into this repository or a vendor directory.

ROOT_DIR=$(cd "$(dirname "$0")/../.." && pwd)
OUTPUT="$ROOT_DIR/build/kchat"
LOG="$ROOT_DIR/build/.kchat-offline-build.log"
entry=main.k
build_flags=(--debug -O0)
compiler=()
if [[ "${1:-}" == --target ]]; then
    entry="$2"
    OUTPUT="$ROOT_DIR/$3"
    LOG="$ROOT_DIR/build/.$(basename "$3")-offline-build.log"
    shift 3
    compiler=("$1")
    shift
    build_flags=("$@")
elif [[ "${1:-}" == --ui-test ]]; then
    shift
    entry=ui_test.k
    OUTPUT="$ROOT_DIR/build/ui_test"
    LOG="$ROOT_DIR/build/.ui-test-offline-build.log"
    build_flags=(--debug -O2 --cc "$ROOT_DIR/scripts/ci/ui-test-cc.sh")
elif [[ "${1:-}" == --release ]]; then
    shift
    OUTPUT="$ROOT_DIR/build/macos-arm64/bin/kchat"
    LOG="$ROOT_DIR/build/.kchat-arm64-build.log"
    build_flags=(-O2)
fi
if [[ ${#compiler[@]} -eq 0 ]]; then
    if [[ $# == 0 ]]; then set -- k; fi
    compiler=("$@")
fi
NATIVE_ROOT=${KLANG_NATIVE_ROOT:-"$HOME/.klang/build/native"}

mkdir -p "$(dirname "$OUTPUT")"

run_build() {
    env "${compiler[@]}" build --locked --offline "${build_flags[@]}" "$entry" -o "$OUTPUT" 2>&1 | tee "$LOG"
}

if run_build; then
    exit 0
fi

target=$(grep -Eo '/[^[:space:]]*/\.klang/build/native/v1-[^/[:space:]]*/dependencies' "$LOG" | tail -1 || true)
[[ "$target" == "$NATIVE_ROOT"/v1-*/dependencies ]] || exit 1
grep -Eq 'k_(sdl|nuklear)-src' "$LOG" || exit 1

source_dir=""
if [[ -n "$target" ]]; then
    while IFS= read -r candidate; do
        if [[ -d "$candidate/k_sdl-src/include/SDL3" && -f "$candidate/k_nuklear-src/clib.json" ]]; then
            source_dir="$candidate"
            break
        fi
    done < <(find "$NATIVE_ROOT" -maxdepth 2 -type d -name dependencies -print 2>/dev/null | sort -r)
fi

if [[ -z "$target" || -z "$source_dir" || "$target" == "$source_dir" ]]; then
    echo "offline k-gfx dependency recovery failed" >&2
    echo "expected cached k_sdl-src and k_nuklear-src under $NATIVE_ROOT" >&2
    exit 1
fi

mkdir -p "$target"
if [[ ! -e "$target/k_sdl-src" ]]; then
    ln -s "$source_dir/k_sdl-src" "$target/k_sdl-src"
fi
if [[ ! -e "$target/k_nuklear-src" ]]; then
    ln -s "$source_dir/k_nuklear-src" "$target/k_nuklear-src"
fi

echo "reusing offline k-gfx sources from $source_dir"
run_build
