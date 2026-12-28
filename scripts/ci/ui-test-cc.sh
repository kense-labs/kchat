#!/bin/sh
# The UI test is a generated monolithic translation unit. Keep debug/runtime
# checks and skip whole-unit optimization so a fresh source build completes in
# bounded time on the desktop CI host.
exec "${CC:-cc}" "$@" -O0 -fno-vectorize -fno-slp-vectorize -fno-unroll-loops
