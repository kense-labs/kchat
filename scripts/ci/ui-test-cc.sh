#!/bin/sh
# K 0.9.3 emits -O0 for debug C builds even with K -O2. Keep the K
# runtime checks and debug symbols while optimizing the timed native code.
exec "${CC:-cc}" "$@" -O2
