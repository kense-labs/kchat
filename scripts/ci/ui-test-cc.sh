#!/bin/sh
# The UI test is a generated monolithic translation unit. Keep debug/runtime
# checks and skip whole-unit optimization so a fresh source build completes in
# bounded time on the desktop CI host.
# CMake exports the selected compiler as CC during ABI detection.
# Avoid recursively re-executing this wrapper on a cold native build.
case "${CC:-}" in
    */ui-test-cc.sh|ui-test-cc.sh) compiler=cc ;;
    *) compiler="${CC:-cc}" ;;
esac
exec "$compiler" "$@" -O0 -fno-vectorize -fno-slp-vectorize -fno-unroll-loops
