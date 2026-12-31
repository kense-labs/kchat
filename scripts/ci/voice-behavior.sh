#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tool="${BOMBADIL:-tests/bombadil/node_modules/.bin/bombadil}"
if [[ ! -x "$tool" ]]; then tool=bombadil; fi
"$tool" --version
mkdir -p build/checks
run=$(mktemp -d build/checks/voice.XXXXXXXX)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 ZDOTDIR="$PWD/tests/interfaces/workspace/shell" HISTFILE=/dev/null
echo "Bombadil reports in $run"
"$tool" external test --exit-on-violation --time-limit 90s \
    --specification tests/bombadil/voice.spec.ts --output-path "$run/behavior.trace" \
    -- ./build/ui_test --bombadil-voice 2>&1 | tee "$run/behavior.log"
grep -q 'Exited as all properties are definite' "$run/behavior.log"
"$tool" external test --exit-on-violation --time-limit 90s \
    --specification tests/bombadil/voice.spec.ts --output-path "$run/replay.trace" \
    --reproduce "$run/behavior.trace" -- ./build/ui_test --bombadil-voice 2>&1 | tee "$run/replay.log"
grep -Eq 'Exited (after reproduction finished|as all properties are definite)' "$run/replay.log"
grep -F '{"Voice":' "$run/behavior.log" | cut -d ' ' -f 2- >"$run/actions"
grep -F '{"Voice":' "$run/replay.log" | cut -d ' ' -f 2- >"$run/replayed"
test "$(wc -l < "$run/actions")" -eq 14
cmp "$run/actions" "$run/replayed"
