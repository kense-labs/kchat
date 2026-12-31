#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../specs/tla"
jar="${TLA2TOOLS_JAR:-$HOME/.cache/model-check-design/tla2tools-1.7.4.jar}"
JAVA_BIN="${JAVA_BIN:-}"
if [ -z "$JAVA_BIN" ] || ! "$JAVA_BIN" -version >/dev/null 2>&1; then
    JAVA_BIN=""
    for cand in "$(command -v java || true)" /opt/homebrew/opt/openjdk@21/bin/java /opt/homebrew/opt/openjdk/bin/java /usr/local/opt/openjdk@21/bin/java; do
        if [ -n "$cand" ] && [ -x "$cand" ] && "$cand" -version >/dev/null 2>&1; then
            JAVA_BIN="$cand"
            break
        fi
    done
fi
if [ -z "$JAVA_BIN" ]; then
    echo "ERROR: java not found (install openjdk@21 or set JAVA_BIN)" >&2
    exit 1
fi
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
# TLC -continue explores the entire graph after a safety violation and may
# exit 0 even with counterexamples. Match diagnostics, trace and final queue.
run_model() {
    local fault=$1 cfg=$2 expected=$3 rc=0
    local output="$work/output" mode=''
    local workers=1
    if [ "$expected" = safety ]; then
        mode=-continue
        # Distribute the large group trace across workers. TLC 1.7.4 can
        # throw EOFException when rereading its single-worker trace file.
        if [ "$model" = KChatGroup ]; then workers=3; fi
    fi
    # TLC extracts standard modules here. Concurrent projects must not remove each other’s copies.
    "$JAVA_BIN" -Djava.io.tmpdir="$work" -XX:+UseParallelGC -cp "$jar" tlc2.TLC ${mode:+"$mode"} -workers "$workers" \
        -metadir "$work/states-$model-$fault" -config "$cfg" "$model" >"$output" 2>&1 || rc=$?
    if ! grep -Eq '^[0-9]+ states generated, [0-9]+ distinct states found, 0 states left on queue\.$' "$output"; then
        tail -n 60 "$output" >&2
        echo "FAIL incomplete search $model fault $fault" >&2
        exit 1
    fi
    if [ "$expected" = positive ]; then
        if [ "$rc" != 0 ] || grep -q '^Error:' "$output" ||
           ! grep -Fq 'Model checking completed. No error has been found.' "$output"; then
            tail -n 60 "$output" >&2
            exit 1
        fi
    elif [ "$expected" = safety ]; then
        if [ "$rc" != 0 ] || ! grep -Fxq "Error: Invariant $4 is violated." "$output" ||
           ! grep -Fq 'State 1: <Initial predicate>' "$output" ||
           grep '^Error:' "$output" | grep -Fxv -e "Error: Invariant $4 is violated." \
                -e 'Error: The behavior up to this point is:' >/dev/null; then
            tail -n 60 "$output" >&2
            exit 1
        fi
    elif [ "$expected" = liveness ]; then
        if [ "$rc" != 13 ] || ! grep -Fxq "PROPERTY $4" "$cfg" ||
           ! grep -Fxq 'Error: Temporal properties were violated.' "$output" ||
           ! grep -Fq 'State 1: <Initial predicate>' "$output" ||
           ! grep -Eq '(Stuttering|Back to state)' "$output"; then
            tail -n 60 "$output" >&2
            exit 1
        fi
    else
        exit 1
    fi
    printf 'PASS %s fault=%s %s %s ' "$model" "$fault" "$expected" "${4:-}"
    grep -E '^[0-9]+ states generated, [0-9]+ distinct states found, 0 states left on queue\.$' "$output"
}
check_model() {
    model=$1
    grep -Fxq 'CONSTANT Fault = 0' "$model.cfg"
    awk '/^(INVARIANTS?|PROPERT(Y|IES)) / {for(i=2;i<=NF;i++) print FILENAME, $i}' "$model.cfg" >>"$work/declared"
    run_model 0 "$model.cfg" positive
}
check_counterexample() {
    printf '%s %s\n' "$model.cfg" "$2" >>"$work/checked"
    sed "s/Fault = 0/Fault = $1/" "$model.cfg" >"$work/fault.cfg"
    run_model "$1" "$work/fault.cfg" "${3:-safety}" "$2"
}
check_model KChatPushDelivery
check_counterexample 1 AttemptBound
check_counterexample 2 EligibleDispatch
check_counterexample 3 CurrentLease
check_counterexample 4 Terminates liveness
check_model KChatFilePublication
check_counterexample 1 ImmutableObject
check_counterexample 2 SingleWinner
check_counterexample 3 ReadyOnly
check_counterexample 4 Recovery liveness
check_model KChatHistory
check_counterexample 1 PersonalHistory
check_counterexample 2 CurrentView
check_model KChatGroup
check_counterexample 1 AtomicEnrollment
check_counterexample 2 MembersInvite
check_counterexample 3 NoticeAuthority
check_counterexample 4 OwnerPresent
check_counterexample 5 ActiveAdmins
check_counterexample 6 OwnerNeverMuted
check_counterexample 7 MuteHierarchy
check_model KChatContacts
check_counterexample 1 RecipientConsent
check_counterexample 2 MutualContacts
check_counterexample 3 PrivateNotes
check_model KChatSearch
check_counterexample 1 LatestFilter
check_counterexample 2 VisibleContext
check_model KChatSession
check_counterexample 1 RevokedTokenRejected
check_counterexample 2 ExpiredTokenRejected
check_counterexample 3 OutboxIdempotentDelivery
check_model KChatRotation
check_counterexample 1 StaleTokenRejected
check_counterexample 2 OneRefreshWins
check_counterexample 3 InactiveTokenRejected
check_counterexample 4 SocketVersionCurrent
check_counterexample 5 NoLateWrite
check_counterexample 6 RefreshTerminates liveness
check_model KChatPluginDispatch
check_counterexample 1 ReactorNonBlocking
check_counterexample 2 NoBotSelfEcho
check_counterexample 3 BoundedRetries
check_counterexample 4 CardDeliveryAtMostOnce

# Reject untested properties, duplicated mutants and unregistered models.
sort "$work/declared" >"$work/expected"
sort "$work/checked" >"$work/observed"
diff -u "$work/expected" "$work/observed"
for spec in KChat*.tla; do
    grep -q "^${spec%.tla}.cfg " "$work/declared" || { echo "FAIL unregistered model $spec" >&2; exit 1; }
done
