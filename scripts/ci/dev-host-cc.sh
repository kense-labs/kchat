#!/bin/sh
# Link wrapper for dev_host.k: exports all k-gfx / k-ui / SDL3 symbols so
# hot-reloaded libkchat_app_<gen>.dylib resolves directly into the live host window.
case "${CC:-}" in
    */dev-host-cc.sh|dev-host-cc.sh) compiler=cc ;;
    *) compiler="${CC:-cc}" ;;
esac
is_compile=0
for arg in "$@"; do
    case "$arg" in
        -c|-E|-S) is_compile=1; break ;;
    esac
done
if [ "$is_compile" -eq 0 ] && [ "$(uname -s)" = Darwin ]; then
    exec "$compiler" "$@" -Wl,-export_dynamic -Wl,-all_load
fi
exec "$compiler" "$@"
