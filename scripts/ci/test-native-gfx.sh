#!/usr/bin/env bash
# Offline staging regression. Do not touch shared stage or target build caches.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=native-gfx.sh
source scripts/ci/native-gfx.sh
mkdir -p build
stage="$(mktemp -d "$PWD/build/gfx-stage.XXXXXXXX")"
trap 'rm -r -- "$stage"' EXIT
export KCHAT_STAGE="$stage" STAGE_LOCAL_ONLY=1

expect_rejection() {
  if "$@" >"$stage/rejected.log" 2>&1; then
    echo "unexpected cache acceptance: $*" >&2
    exit 1
  fi
}

bash scripts/ci/stage-c.sh
cmp k.lock "$stage/k.lock"
gfx_require_stage "$stage"
(
  # shellcheck source=native-gfx.sh
  source "$stage/scripts/native-gfx.sh"
  gfx_require_stage "$stage"
  mkdir "$stage/other"
  sed 's/kchat/kchat-other/' k.lock > "$stage/other/k.lock"
  expect_rejection gfx_require_stage "$stage/other"
  grep -Fq 'differs from the lock' "$stage/rejected.log"
)
sed 's@github.com/kense-labs/k-gfx@github.com/other/k-gfx@' k.lock > "$stage/wrong.lock"
expect_rejection gfx_load_lock "$stage/wrong.lock"
cat k.lock k.lock > "$stage/duplicate.lock"
expect_rejection gfx_load_lock "$stage/duplicate.lock"
GFX_DIGEST="$(printf '%064d' 0)" expect_rejection gfx_native_matches "$stage/native"

# A valid stage works without a local CMake checkout. A stale one must fail
# closed until the locked checkout and its matching dependencies are available.
KLANG_NATIVE_ROOT="$stage/missing" bash scripts/ci/stage-c.sh
printf '%040d\n' 0 > "$stage/native/.k-gfx-commit"
expect_rejection gfx_require_stage "$stage"
KLANG_NATIVE_ROOT="$stage/missing" expect_rejection bash scripts/ci/stage-c.sh
grep -Fq "missing verified k-gfx $GFX_COMMIT" "$stage/rejected.log"
bash scripts/ci/stage-c.sh
gfx_require_stage "$stage"

out="$stage/test-output"
mkdir -p "$out/cmake" "$out/bin"
for file in CMakeCache.txt libk_gfx.a libk_audio.a; do
  printf 'fixture\n' > "$out/cmake/$file"
done
gfx_build_needed "$out/cmake" libk_gfx.a libk_audio.a
gfx_stamp "$out/cmake"
gfx_stamp "$out/bin"
expect_rejection gfx_build_needed "$out/cmake" libk_gfx.a libk_audio.a
gfx_build_needed "$out/cmake" libk_gfx.a libk_audio.a libk_ui.a
FORCE_REBUILD=1 gfx_build_needed "$out/cmake" libk_gfx.a libk_audio.a
GFX_COMMIT="$(printf '%040d' 0)"
gfx_build_needed "$out/cmake" libk_gfx.a libk_audio.a
expect_rejection gfx_stamp_matches "$out/bin"
gfx_load_lock k.lock
gfx_reset_build "$out"
[[ ! -e "$out/cmake/CMakeCache.txt" && ! -e "$out/bin/.k-gfx-commit" ]]
echo "[gfx] offline stage and build cache checks passed"
