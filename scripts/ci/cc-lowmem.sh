#!/bin/sh
# Keep -O2 scalar/vector-independent optimization while bounding clang's
# peak memory on KChat's generated monolithic translation unit.
exec /usr/bin/cc "$@" -fno-vectorize -fno-slp-vectorize -fno-unroll-loops
